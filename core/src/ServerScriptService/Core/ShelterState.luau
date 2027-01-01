--!strict
-- Physical 3D Builder & 60-FPS Articulated Animation Engine for the 106-Level 8-Track Human-Engineered Stronghold
-- in Leo's Plaza (284, 1.76, 198) — Consistent with LeoCity urban concrete, brick, sandbags & gunmetal steel:
--   1. WallLevel (Lv.1-15): Sandbags -> Concrete Jersey Barriers -> Rolled Steel Armor Plates, Matte Yellow Caution Trim & I-Beam Buttresses (+25% Wall Shield at Lv.15 MAX!)
--   2. TurretLevel (Lv.0-15): Up to 8 Articulated Gunmetal/Olive .50-Cal & 20mm C-RAM Auto-Turrets (zero rainbow neon!)
--   3. TrapLevel (Lv.0-12): 360° Steel Spike Grate & Barbed-Wire Electrified Defense Trench
--   4. TowerLevel (Lv.0-12): 4 Concrete Corner Guard Pillboxes + Walkable Y=14.8 Structural Steel Sniper Overlook Deck with Stairs!
--   5. ShieldLevel (Lv.0-12): 4 Heavy Steel Courtyard Security Gates + Open-Air Structural Steel & Clear Armored Glass Blast Canopy (ZERO flickering ForceField!)
--   6. DroneLevel (Lv.0-12): Olive Twin Artillery Mortar Emplacement + 1..5 Patrolling Military Quad-Rotor Mini-Helicopters
--   7. CommandLevel (Lv.0-12): Spinning Military Lattice Radar Dish + 4..8 Steady Warm-White Halogen Stadium Floodlights
--   8. CoreLevel (Lv.1-16): Bolted Steel Generator Housing & Diamond-Plate Cable Conduits protecting 8 steady Power Crystals!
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
	RotorSpinPart: BasePart?,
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
	p.Reflectance = 0
	p.Anchored = true
	p.CanCollide = collide
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = trans or 0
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
							p.Reflectance = 0
							CollectionService:AddTag(p, "RayExclude")
						elseif p:IsA("Light") then
							p.Color = Color3.fromRGB(255, 224, 152)
							p.Brightness = 0.55
							p.Range = 9
						end
					end
					local restY = sock.Position.Y + 1.45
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

function ShelterState.getWallAttackSpot(dir: Config.AttackDirection, slotIndex: number, extraStandBack: number?): (Vector3, Vector3)
	local spread = ((slotIndex % 7) - 3) * 5.8
	local stopDist = WALL_HALF + 2.4 + (extraStandBack or 0)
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
		local clampedY = math.clamp(delta.Y, -flatMag * 0.92, flatMag * 0.75)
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
					local clampedY = math.clamp(delta.Y, -flatMag * 0.92, flatMag * 0.75)
					desiredDir = Vector3.new(delta.X, clampedY, delta.Z).Unit
				end
			else
				local sweepYaw = math.sin(animClock * 1.15 + rig.ScanPhase) * math.rad(42)
				local scanPitch = math.rad(-8 + math.sin(animClock * 0.75 + rig.ScanPhase) * 3)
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

	-- Steady rotation for military lattice radar dish (zero flickering lights!)
	if spinningRadarModel and spinningRadarModel.Parent then
		local p = spinningRadarModel:GetPivot().Position
		spinningRadarModel:PivotTo(CFrame.new(p) * CFrame.Angles(0, animClock * 1.1, 0))
	end

	-- Patrol military mini-helicopters around Stronghold perimeter
	for _, dr in orbitDrones do
		if dr.Model.Parent then
			local ang = animClock * 0.72 + dr.PhaseOffset
			local x = BASE_X + math.cos(ang) * dr.OrbitRadius
			local z = BASE_Z + math.sin(ang) * dr.OrbitRadius
			local y = dr.OrbitHeight + math.sin(animClock * 2.0 + dr.PhaseOffset) * 0.28
			local tangent = Vector3.new(-math.sin(ang), -0.06, math.cos(ang)).Unit
			local bodyCF = CFrame.lookAt(Vector3.new(x, y, z), Vector3.new(x, y, z) + tangent) * CFrame.Angles(0, 0, math.rad(-8))
			dr.Model:PivotTo(bodyCF)
			if dr.RotorSpinPart and dr.RotorSpinPart.Parent then
				dr.RotorSpinPart.CFrame = bodyCF * CFrame.new(0, 0.62, 0) * CFrame.Angles(0, animClock * 18, math.rad(90))
			end
		end
	end
end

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
			p.Color = Color3.fromRGB(255, 118, 92)
			p.Brightness = 1.2
			p.Range = 14
		end
	end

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
-- 8 HUMAN-ENGINEERED URBAN MILITARY STRONGHOLD BUILDERS (ZERO RAINBOW/FLICKERING NEON!)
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

-- Track 1: Reinforced Perimeter Barricades & Concrete/Steel Bastions (Lv. 1..15)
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
							p.Reflectance = 0
							p.Material = Enum.Material.Concrete
							p.Color = Color3.fromRGB(122, 120, 114)
							CollectionService:AddTag(p, "RayExclude")
						end
					end
					b.Parent = sideModel
				else
					makeSandbagCluster(sideModel, segCF, intact)
				end

				if wallLevel >= 6 then
					-- Rolled homogeneous military steel armor plating + matte painted road-yellow caution trim (NOT Neon!)
					local plateCol = if wallLevel >= 15
						then Color3.fromRGB(64, 72, 58)
						elseif wallLevel >= 11 then Color3.fromRGB(72, 80, 68)
						else Color3.fromRGB(62, 66, 70)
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
						Vector3.new(6.1, 0.26, 0.42),
						plate.CFrame * CFrame.new(0, 0.78, -0.02),
						Color3.fromRGB(198, 158, 52),
						Enum.Material.Concrete,
						false
					)
					makeArchPart(
						sideModel,
						"ArmorButtress",
						Vector3.new(0.58, 2.9, 1.35),
						segCF * CFrame.new(3.15, 1.45, -0.35) * CFrame.Angles(math.rad(14), 0, 0),
						Color3.fromRGB(48, 52, 56),
						Enum.Material.Metal,
						false
					)
				end
			end
		end

		-- Lv. 10+: Sloped Steel Ballistic Parapet Crest + Armored Viewing Slit (replaces sci-fi Neon EnergyShieldWall!)
		if wallLevel >= 10 then
			makeArchPart(
				sideModel,
				"BallisticSteelCrest",
				Vector3.new(47.2, 1.35, 0.42),
				basisCF * CFrame.new(0, 3.35, -0.32) * CFrame.Angles(math.rad(-12), 0, 0),
				if wallLevel >= 15 then Color3.fromRGB(78, 88, 68) else Color3.fromRGB(58, 62, 66),
				Enum.Material.Metal,
				false
			)
			if wallLevel >= 15 then
				-- Lv.15 MAX Extra Citadel I-Beam Top Coping
				makeArchPart(
					sideModel,
					"CitadelCopingBeam",
					Vector3.new(47.6, 0.36, 0.72),
					basisCF * CFrame.new(0, 4.08, -0.22),
					Color3.fromRGB(184, 148, 58),
					Enum.Material.Metal,
					false
				)
			end
		end
	end

	-- 4 Outer Corner Concrete & Steel Pillbox Turret Bastions (zero neon rings!)
	local towerTall = (turretLevel >= 5) or (wallLevel >= 8)
	local pHeight = if towerTall then 5.2 else 3.4
	for _, sx in { -WALL_HALF, WALL_HALF } do
		for _, sz in { -WALL_HALF, WALL_HALF } do
			local cx = BASE_X + sx
			local cz = BASE_Z + sz
			makeArchPart(
				dynamicFolder,
				"CornerBastionPylon",
				Vector3.new(if towerTall then 4.6 else 3.2, pHeight, if towerTall then 4.6 else 3.2),
				CFrame.new(cx, GROUND_Y + pHeight * 0.5, cz),
				Color3.fromRGB(112, 110, 104),
				Enum.Material.Concrete,
				true
			)
			if towerTall then
				makeArchPart(
					dynamicFolder,
					"CornerBastionCap",
					Vector3.new(0.48, 5.4, 5.4),
					CFrame.new(cx, GROUND_Y + pHeight + 0.24, cz) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(64, 68, 72),
					Enum.Material.DiamondPlate,
					true,
					0,
					Enum.PartType.Cylinder
				)
			end
		end
	end
end

-- Track 2: Up to 8 Articulated Military .50-Cal & 20mm C-RAM Auto-Turrets (zero neon!)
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

	local tierTint = if turretLevel >= 15
		then Color3.fromRGB(142, 122, 68) -- Max Lv.15 Brass/Olive Heavy C-RAM
		elseif turretLevel >= 9 then Color3.fromRGB(76, 86, 68) -- Olive Drab
		else Color3.fromRGB(84, 88, 92) -- Gunmetal Steel

	local mountCoords: { Vector3 } = {}
	local roofNames = { "TurretMount_NW", "TurretMount_NE", "TurretMount_SW", "TurretMount_SE" }
	for _, mName in roofNames do
		local m = shelterBase:FindFirstChild(mName) :: BasePart?
		if m then
			table.insert(mountCoords, m.Position + Vector3.new(0, m.Size.X * 0.5, 0))
		end
	end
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
				p.Reflectance = 0
				if p.Material == Enum.Material.Neon or p.Material == Enum.Material.ForceField then
					p.Material = Enum.Material.Metal
					p.Color = Color3.fromRGB(58, 62, 66)
				end
				if p.Name == "TurretHead" or p.Name == "TopArmorHood" then
					p.Material = Enum.Material.Metal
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

-- Track 3: 360° Human Steel Spike Grate & Barbed-Wire Electrified Defense Trench (Lv. 0..12 — zero neon slabs!)
local function build360SpikeWireTrench(trapLevel: number)
	if trapLevel <= 0 then
		return
	end
	local moatGroup = Instance.new("Model")
	moatGroup.Name = "SpikeWireTrench360"
	moatGroup.Parent = dynamicFolder

	local _, _, outerR = Config.getMoatStats(trapLevel, currentLevels.TechLevel)
	local stripWidth = outerR - Config.Fortress.MoatInnerRadius
	local midDist = (outerR + Config.Fortress.MoatInnerRadius) * 0.5
	local span = midDist * 2

	local strips = {
		{ Pos = Vector3.new(BASE_X, GROUND_Y + 0.06, BASE_Z - midDist), Size = Vector3.new(span, 0.12, stripWidth), AlongX = true },
		{ Pos = Vector3.new(BASE_X, GROUND_Y + 0.06, BASE_Z + midDist), Size = Vector3.new(span, 0.12, stripWidth), AlongX = true },
		{ Pos = Vector3.new(BASE_X - midDist, GROUND_Y + 0.06, BASE_Z), Size = Vector3.new(stripWidth, 0.12, span - stripWidth * 2), AlongX = false },
		{ Pos = Vector3.new(BASE_X + midDist, GROUND_Y + 0.06, BASE_Z), Size = Vector3.new(stripWidth, 0.12, span - stripWidth * 2), AlongX = false },
	}
	for idx, st in strips do
		-- Dark diamond-plate steel trench grate
		makeArchPart(moatGroup, "TrenchGrate_" .. tostring(idx), st.Size, CFrame.new(st.Pos), Color3.fromRGB(54, 58, 60), Enum.Material.DiamondPlate, false)
		-- Steel barbed-wire coil rods running along the trench centerline
		local coilLen = if st.AlongX then (st.Size.X - 2) else (st.Size.Z - 2)
		local coilCF = if st.AlongX
			then CFrame.new(st.Pos + Vector3.new(0, 0.45, 0)) * CFrame.Angles(0, 0, math.rad(90))
			else CFrame.new(st.Pos + Vector3.new(0, 0.45, 0)) * CFrame.Angles(math.rad(90), 0, 0)
		makeArchPart(moatGroup, "BarbedWireCoil_" .. tostring(idx), Vector3.new(coilLen, 0.78, 0.78), coilCF, Color3.fromRGB(88, 92, 96), Enum.Material.Metal, false, 0.35, Enum.PartType.Cylinder)
	end

	-- Sandbagged Field Transformer Posts at corners & midpoints
	local postCoords: { Vector3 } = {
		Vector3.new(BASE_X, GROUND_Y, BASE_Z - outerR),
		Vector3.new(BASE_X, GROUND_Y, BASE_Z + outerR),
		Vector3.new(BASE_X - outerR, GROUND_Y, BASE_Z),
		Vector3.new(BASE_X + outerR, GROUND_Y, BASE_Z),
	}
	if trapLevel >= 5 then
		table.insert(postCoords, Vector3.new(BASE_X - outerR, GROUND_Y, BASE_Z - outerR))
		table.insert(postCoords, Vector3.new(BASE_X + outerR, GROUND_Y, BASE_Z - outerR))
		table.insert(postCoords, Vector3.new(BASE_X - outerR, GROUND_Y, BASE_Z + outerR))
		table.insert(postCoords, Vector3.new(BASE_X + outerR, GROUND_Y, BASE_Z + outerR))
	end
	for idx, pPos in postCoords do
		makeArchPart(moatGroup, "WirePost_" .. tostring(idx), Vector3.new(0.45, 2.2, 0.45), CFrame.new(pPos + Vector3.new(0, 1.1, 0)), Color3.fromRGB(64, 72, 60), Enum.Material.Metal, false)
		makeArchPart(moatGroup, "PostBaseBag_" .. tostring(idx), Vector3.new(1.8, 0.65, 1.8), CFrame.new(pPos + Vector3.new(0, 0.32, 0)), Color3.fromRGB(158, 142, 106), Enum.Material.Sand, false)
	end
end

-- Track 4: Concrete Corner Guard Pillboxes + Walkable Y=14.8 Structural Steel Sniper Overlook Deck with Stairs!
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
					p.Reflectance = 0
					if p.Material == Enum.Material.Neon then
						p.Material = Enum.Material.Glass
						p.Color = Color3.fromRGB(184, 194, 200)
						p.Transparency = 0.45
					end
					CollectionService:AddTag(p, "RayExclude")
				end
			end
			c:PivotTo(CFrame.lookAt(sp + Vector3.new(0, sz.Y * 0.38, 0), sp + Vector3.new(0, sz.Y * 0.38, 0) + out))
			c.Parent = towerGroup
		end
	end

	-- Lv. 5+: Walkable 2nd-Story Y=14.8 Steel & Concrete Sniper Overlook Platform + Walk-Up Stairs!
	if towerLevel >= 5 then
		local colHeight = SNIPER_Y - DECK_Y
		for _, sx in { -5.6, 5.6 } do
			for _, sz in { -5.6, 5.6 } do
				makeArchPart(
					towerGroup,
					"SniperColumn",
					Vector3.new(0.95, colHeight, 0.95),
					CFrame.new(BASE_X + sx, DECK_Y + colHeight * 0.5, BASE_Z + sz),
					Color3.fromRGB(58, 62, 66),
					Enum.Material.Metal,
					true
				)
			end
		end

		makeArchPart(towerGroup, "SniperDeckN", Vector3.new(13.2, 0.45, 3.6), CFrame.new(BASE_X, SNIPER_Y, BASE_Z - 4.8), Color3.fromRGB(74, 78, 80), Enum.Material.DiamondPlate, true)
		makeArchPart(towerGroup, "SniperDeckS", Vector3.new(13.2, 0.45, 3.6), CFrame.new(BASE_X, SNIPER_Y, BASE_Z + 4.8), Color3.fromRGB(74, 78, 80), Enum.Material.DiamondPlate, true)
		makeArchPart(towerGroup, "SniperDeckW", Vector3.new(3.6, 0.45, 6.0), CFrame.new(BASE_X - 4.8, SNIPER_Y, BASE_Z), Color3.fromRGB(74, 78, 80), Enum.Material.DiamondPlate, true)
		makeArchPart(towerGroup, "SniperDeckE", Vector3.new(3.6, 0.45, 6.0), CFrame.new(BASE_X + 4.8, SNIPER_Y, BASE_Z), Color3.fromRGB(74, 78, 80), Enum.Material.DiamondPlate, true)
		makeArchPart(towerGroup, "SniperCenterGlass", Vector3.new(6.0, 0.35, 6.0), CFrame.new(BASE_X, SNIPER_Y, BASE_Z), Color3.fromRGB(178, 190, 198), Enum.Material.Glass, true, 0.55)

		-- Waist-high olive-steel & clear ballistic-glass sniper parapets (zero neon!)
		local parapetCol = if towerLevel >= 12 then Color3.fromRGB(78, 88, 68) else Color3.fromRGB(68, 72, 74)
		makeArchPart(towerGroup, "SniperParapetN", Vector3.new(12.8, 1.45, 0.32), CFrame.new(BASE_X, SNIPER_Y + 0.95, BASE_Z - 6.45), parapetCol, Enum.Material.Metal, false)
		makeArchPart(towerGroup, "SniperParapetW", Vector3.new(0.32, 1.45, 12.8), CFrame.new(BASE_X - 6.45, SNIPER_Y + 0.95, BASE_Z), parapetCol, Enum.Material.Metal, false)
		makeArchPart(towerGroup, "SniperParapetE", Vector3.new(0.32, 1.45, 12.8), CFrame.new(BASE_X + 6.45, SNIPER_Y + 0.95, BASE_Z), parapetCol, Enum.Material.Metal, false)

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
				Color3.fromRGB(82, 86, 88),
				Enum.Material.DiamondPlate,
				true
			)
		end
	end
end

-- Track 5: 4 Heavy Steel Courtyard Security Gates + Open-Air Structural Steel & Clear Skylight Blast Canopy (ZERO flickering ForceField!)
local function buildSteelGatesAndRoofCanopy(shieldLevel: number)
	if shieldLevel <= 0 then
		return
	end
	local shieldGroup = Instance.new("Model")
	shieldGroup.Name = "SteelGatesAndBlastCanopy"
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
			g.Name = "VaultSecurityGate_" .. tostring(idx)
			g.WorldPivot = CFrame.new(cf.Position)
			for _, p in g:GetDescendants() do
				if p:IsA("BasePart") then
					p.Anchored = true
					p.CanCollide = false
					p.CanQuery = false
					p.CanTouch = false
					p.Reflectance = 0
					if p.Material == Enum.Material.ForceField or p.Material == Enum.Material.Neon then
						p.Material = Enum.Material.Metal
						p.Color = Color3.fromRGB(72, 76, 80)
						p.Transparency = 0.25
					end
					CollectionService:AddTag(p, "RayExclude")
				end
			end
			g:PivotTo(CFrame.lookAt(gs.Pos + Vector3.new(0, sz.Y * 0.5, 0), gs.Pos + Vector3.new(0, sz.Y * 0.5, 0) + gs.Out))
			g.Parent = shieldGroup
		end
	end

	-- Lv. 6+: High-Clearance Open-Air Structural Steel Truss & Clear Armored Glass Blast Canopy (Y=22.6 — never blocks player view or flickers!)
	if shieldLevel >= 6 then
		local canopyY = DECK_Y + 12.4
		local colH = canopyY - DECK_Y
		for _, sx in { -11.8, 11.8 } do
			for _, sz in { -11.8, 11.8 } do
				makeArchPart(shieldGroup, "CanopySteelPillar", Vector3.new(0.75, colH, 0.75), CFrame.new(BASE_X + sx, DECK_Y + colH * 0.5, BASE_Z + sz), Color3.fromRGB(52, 56, 60), Enum.Material.Metal, false)
			end
		end
		-- Structural Steel Roof Frame Beams
		makeArchPart(shieldGroup, "CanopyBeamN", Vector3.new(25.0, 0.7, 0.75), CFrame.new(BASE_X, canopyY, BASE_Z - 11.8), Color3.fromRGB(52, 56, 60), Enum.Material.Metal, false)
		makeArchPart(shieldGroup, "CanopyBeamS", Vector3.new(25.0, 0.7, 0.75), CFrame.new(BASE_X, canopyY, BASE_Z + 11.8), Color3.fromRGB(52, 56, 60), Enum.Material.Metal, false)
		makeArchPart(shieldGroup, "CanopyBeamW", Vector3.new(0.75, 0.7, 25.0), CFrame.new(BASE_X - 11.8, canopyY, BASE_Z), Color3.fromRGB(52, 56, 60), Enum.Material.Metal, false)
		makeArchPart(shieldGroup, "CanopyBeamE", Vector3.new(0.75, 0.7, 25.0), CFrame.new(BASE_X + 11.8, canopyY, BASE_Z), Color3.fromRGB(52, 56, 60), Enum.Material.Metal, false)
		makeArchPart(shieldGroup, "CanopyCrossBeam", Vector3.new(24.4, 0.55, 0.55), CFrame.new(BASE_X, canopyY, BASE_Z), Color3.fromRGB(58, 62, 66), Enum.Material.Metal, false)
		-- Clear Armored Ballistic Glass Skylight Roof
		makeArchPart(shieldGroup, "BallisticGlassCanopy", Vector3.new(24.2, 0.25, 24.2), CFrame.new(BASE_X, canopyY + 0.35, BASE_Z), Color3.fromRGB(186, 198, 206), Enum.Material.Glass, false, 0.76)
	end
end

-- Track 6: Olive Twin Artillery Mortar Emplacement + 1..5 Patrolling Military Mini-Helicopters!
local function buildMortarAndCopters(droneLevel: number)
	orbitDrones = {}
	mortarModel = nil
	if droneLevel <= 0 then
		return
	end
	local droneGroup = Instance.new("Model")
	droneGroup.Name = "MortarAndPatrolCopters"
	droneGroup.Parent = dynamicFolder

	local mortarTemplate = shelterAssets:FindFirstChild("RailMortarDrone")
	if mortarTemplate and mortarTemplate:IsA("Model") then
		local cf, sz = mortarTemplate:GetBoundingBox()
		local m = mortarTemplate:Clone()
		m.Name = "RooftopArtilleryMortar"
		m.WorldPivot = CFrame.new(cf.Position)
		for _, p in m:GetDescendants() do
			if p:IsA("BasePart") then
				p.Anchored = true
				p.CanCollide = false
				p.CanQuery = false
				p.CanTouch = false
				p.Reflectance = 0
				if p.Material == Enum.Material.Neon then
					p.Material = Enum.Material.Metal
					p.Color = Color3.fromRGB(58, 62, 66)
				end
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
		d.Name = "PatrolGunshipCopter_" .. tostring(i)
		local hub = makeArchPart(d, "CopterFuselage", Vector3.new(1.3, 0.9, 2.4), CFrame.new(BASE_X, DECK_Y + 9, BASE_Z), Color3.fromRGB(72, 82, 66), Enum.Material.Metal, false)
		d.PrimaryPart = hub
		makeArchPart(d, "CockpitCanopy", Vector3.new(1.05, 0.55, 0.95), hub.CFrame * CFrame.new(0, 0.08, -0.82), Color3.fromRGB(168, 182, 192), Enum.Material.Glass, false, 0.28)
		makeArchPart(d, "TailBoom", Vector3.new(0.32, 0.32, 1.85), hub.CFrame * CFrame.new(0, 0.14, 1.85), Color3.fromRGB(58, 64, 54), Enum.Material.Metal, false)
		makeArchPart(d, "TailFin", Vector3.new(0.14, 0.78, 0.48), hub.CFrame * CFrame.new(0, 0.36, 2.65), Color3.fromRGB(186, 152, 54), Enum.Material.Metal, false)
		makeArchPart(d, "SkidL", Vector3.new(0.14, 0.14, 2.0), hub.CFrame * CFrame.new(-0.58, -0.62, 0), Color3.fromRGB(48, 52, 56), Enum.Material.Metal, false)
		makeArchPart(d, "SkidR", Vector3.new(0.14, 0.14, 2.0), hub.CFrame * CFrame.new(0.58, -0.62, 0), Color3.fromRGB(48, 52, 56), Enum.Material.Metal, false)
		local rotor = makeArchPart(d, "RotorBlurDisc", Vector3.new(0.08, 3.4, 3.4), hub.CFrame * CFrame.new(0, 0.62, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(42, 46, 50), Enum.Material.SmoothPlastic, false, 0.55, Enum.PartType.Cylinder)
		d.Parent = droneGroup
		table.insert(orbitDrones, {
			Model = d,
			RotorSpinPart = rotor,
			PhaseOffset = (i / droneCount) * math.pi * 2,
			OrbitRadius = 22.0 + (i % 2) * 3.2,
			OrbitHeight = DECK_Y + 8.2 + (i % 2) * 1.5,
		})
	end
end

-- Track 7: Military Lattice Radar Dish + Steady Warm-White Stadium Halogen Floodlights (zero glare/flicker!)
local function buildRadarAndFloodlights(commandLevel: number)
	spinningRadarModel = nil
	if commandLevel <= 0 then
		return
	end
	local cmdGroup = Instance.new("Model")
	cmdGroup.Name = "RadarAndFloodlights"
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
				p.Reflectance = 0
				if p.Material == Enum.Material.Neon then
					p.Material = Enum.Material.Metal
					p.Color = Color3.fromRGB(168, 138, 68)
				end
				CollectionService:AddTag(p, "RayExclude")
			end
		end
		r:PivotTo(CFrame.new(BASE_X + 6.4, DECK_Y + sz.Y * 0.46, 209.6))
		r.Parent = cmdGroup
		spinningRadarModel = r
	end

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
		makeArchPart(cmdGroup, "FloodlightMast_" .. idx, Vector3.new(0.45, 2.6, 0.45), CFrame.new(ls + Vector3.new(0, 1.3, 0)), Color3.fromRGB(54, 58, 62), Enum.Material.Metal, false)
		local hood = makeArchPart(
			cmdGroup,
			"FloodlightHood_" .. idx,
			Vector3.new(1.35, 0.80, 0.72),
			CFrame.lookAt(ls + Vector3.new(0, 2.65, 0), ls + Vector3.new(0, 2.65, 0) + out),
			Color3.fromRGB(48, 52, 56),
			Enum.Material.Metal,
			false
		)
		makeArchPart(
			cmdGroup,
			"FloodlightLens_" .. idx,
			Vector3.new(1.15, 0.62, 0.08),
			hood.CFrame * CFrame.new(0, 0, -0.35),
			Color3.fromRGB(246, 236, 212),
			Enum.Material.Glass,
			false,
			0.18
		)
		local sl = Instance.new("SpotLight")
		sl.Face = Enum.NormalId.Front
		sl.Angle = 54
		sl.Brightness = 1.25
		sl.Range = 52
		sl.Color = Color3.fromRGB(255, 240, 214)
		sl.Shadows = false
		sl.Parent = hood
	end
end

-- Track 8: Bolted Steel Power Generator Vault & Heavy Diamond-Plate Cable Trays (replaces spinning purple/cyan neon rings!)
local function buildPowerGeneratorVault(coreLevel: number)
	if coreLevel <= 1 then
		return
	end
	local coreGroup = Instance.new("Model")
	coreGroup.Name = "PowerGeneratorVaultAssembly"
	coreGroup.Parent = dynamicFolder

	local trimCol = if coreLevel >= 16 then Color3.fromRGB(198, 158, 58) else Color3.fromRGB(146, 126, 68)

	-- Armored Diamond-Plate Floor Cable Trays connecting Vault out to the 4 Perimeter Walls
	for _, rotDeg in { 0, 90 } do
		makeArchPart(
			coreGroup,
			"ArmoredCableTray",
			Vector3.new(1.15, 0.08, 46.0),
			CFrame.new(BASE_X, GROUND_Y + 0.07, BASE_Z) * CFrame.Angles(0, math.rad(rotDeg), 0),
			Color3.fromRGB(58, 62, 66),
			Enum.Material.DiamondPlate,
			false
		)
		makeArchPart(
			coreGroup,
			"CableCautionStripe",
			Vector3.new(0.24, 0.09, 46.0),
			CFrame.new(BASE_X, GROUND_Y + 0.075, BASE_Z) * CFrame.Angles(0, math.rad(rotDeg), 0),
			trimCol,
			Enum.Material.Concrete,
			false
		)
	end

	-- 4 Bolted Steel Protective Stanchion Ribs framing the Central 8-Crystal Generator Pad
	if coreLevel >= 5 then
		for _, sx in { -5.8, 5.8 } do
			for _, sz in { -5.8, 5.8 } do
				makeArchPart(
					coreGroup,
					"GeneratorStanchion",
					Vector3.new(0.65, 5.2, 0.65),
					CFrame.new(BASE_X + sx, GROUND_Y + 2.6, BASE_Z + sz),
					Color3.fromRGB(54, 58, 62),
					Enum.Material.Metal,
					false
				)
			end
		end
		makeArchPart(coreGroup, "VaultFrameN", Vector3.new(12.2, 0.45, 0.45), CFrame.new(BASE_X, GROUND_Y + 5.2, BASE_Z - 5.8), trimCol, Enum.Material.Metal, false)
		makeArchPart(coreGroup, "VaultFrameS", Vector3.new(12.2, 0.45, 0.45), CFrame.new(BASE_X, GROUND_Y + 5.2, BASE_Z + 5.8), trimCol, Enum.Material.Metal, false)
		makeArchPart(coreGroup, "VaultFrameW", Vector3.new(0.45, 0.45, 12.2), CFrame.new(BASE_X - 5.8, GROUND_Y + 5.2, BASE_Z), trimCol, Enum.Material.Metal, false)
		makeArchPart(coreGroup, "VaultFrameE", Vector3.new(0.45, 0.45, 12.2), CFrame.new(BASE_X + 5.8, GROUND_Y + 5.2, BASE_Z), trimCol, Enum.Material.Metal, false)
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
			if p.Name == "BallisticSteelCrest" or p.Name == "CitadelCopingBeam" or p.Name == "ArmorPlate" or p.Name == "HazardStripe" or p.Name == "ArmorButtress" then
				p.CanCollide = false
				p.Transparency = if breached then 0.78 else 0
			else
				p.CanCollide = not breached
				p.Transparency = if breached then 0.68 else 0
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
		if (sideHP[dir] or 0) <= 0 and playFlash and delta > 0 then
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
		build360SpikeWireTrench(best.TrapLevel)
		buildWatchtowersAndSniperDeck(best.TowerLevel)
		buildSteelGatesAndRoofCanopy(best.ShieldLevel)
		buildMortarAndCopters(best.DroneLevel)
		buildRadarAndFloodlights(best.CommandLevel)
		buildPowerGeneratorVault(best.CoreLevel)
	end

	ensureCrystalSlots(8, false)
	for _, dir in ALL_DIRS do
		applySideBreachVisual(dir)
	end
	syncAttributes()

	for _, p in Players:GetPlayers() do
		PlayerProfile.refreshEquippedToolBonuses(p)
	end
end

local wallShudderActive: { [string]: boolean } = {}

function ShelterState.damageSideWall(dir: Config.AttackDirection, amount: number, hitPos: Vector3?, isHeavySlam: boolean?)
	local cur = sideHP[dir] or 0
	if cur <= 0 or amount <= 0 then
		return
	end
	-- Apply WallLevel Lv.15 MAX Bonus: 25% Wall Damage Reduction!
	local dmgMult = Config.getWallDamageTakenMult(currentLevels.WallLevel)
	local reducedAmount = math.max(1, math.floor(amount * dmgMult + 0.5))
	local nextHP = math.max(0, cur - reducedAmount)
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
		local joltMag = if isHeavySlam then 0.30 else 0.15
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
		-- Subtle concrete dust & steel spark puff (NOT a giant bright neon flash ball!)
		local dustHost = Instance.new("Part")
		dustHost.Name = "WallImpactDust"
		dustHost.Size = Vector3.new(0.4, 0.4, 0.4)
		dustHost.Position = hitPos
		dustHost.Anchored = true
		dustHost.CanCollide = false
		dustHost.CanQuery = false
		dustHost.CanTouch = false
		dustHost.Transparency = 1
		CollectionService:AddTag(dustHost, "RayExclude")
		dustHost.Parent = Workspace

		local emitter = Instance.new("ParticleEmitter")
		emitter.Texture = "rbxasset://textures/particles/smoke_main.dds"
		emitter.Color = ColorSequence.new(Color3.fromRGB(148, 142, 132), Color3.fromRGB(88, 86, 82))
		emitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.38),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		emitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, if isHeavySlam then 1.4 else 0.75),
			NumberSequenceKeypoint.new(1, if isHeavySlam then 3.2 else 1.6),
		})
		emitter.Lifetime = NumberRange.new(0.25, 0.48)
		emitter.Speed = NumberRange.new(5, if isHeavySlam then 14 else 9)
		emitter.SpreadAngle = Vector2.new(140, 140)
		emitter.Rate = 0
		emitter.Parent = dustHost
		emitter:Emit(if isHeavySlam then 12 else 6)

		task.delay(0.55, function()
			if dustHost.Parent then
				dustHost:Destroy()
			end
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

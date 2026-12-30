--!strict
-- Shared server state & 3D physical builder for Workspace.Core.ShelterBase on Grand Avenue.
-- Builds Lv.1..4 3D Barricade Walls (Sandbags -> PBR Concrete Jersey Barriers -> Steel Bastion -> Cyan Forcefield),
-- Lv.1..3 Left & Right 3D Auto-Sentry Turrets, and Lv.1..3 Electric Shock Grid + Medic Beacon,
-- and tracks live ShelterHP / breach state for zombie siege combat.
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
local shelterAssets = ServerStorage:WaitForChild("ShelterAssets")

local ShelterState = {}

export type ActiveLevels = {
	WallLevel: number,
	LeftTurret: number,
	RightTurret: number,
	ShockTrap: number,
	TechLevel: number,
}

local currentLevels: ActiveLevels = {
	WallLevel = 1,
	LeftTurret = 0,
	RightTurret = 0,
	ShockTrap = 0,
	TechLevel = 0,
}

local maxHP = Config.ShelterWallHP[1]
local currentHP = maxHP
local builtSignature = ""

local leftTurretModel: Model? = nil
local rightTurretModel: Model? = nil

-- Barricade line is at Z = 299.2 across Grand Avenue (X = 337..367); Shelter interior is Z = 300..323
ShelterState.BARRICADE_Z = 299.2
ShelterState.ATTACK_STOP_Z = 296.6
ShelterState.SHOCK_MAX_Z = 298.8
ShelterState.SHOCK_MIN_Z = 291.5

local function syncAttributes()
	coreShared:SetAttribute("ShelterHP", math.max(0, math.floor(currentHP + 0.5)))
	coreShared:SetAttribute("ShelterMaxHP", math.max(1, math.floor(maxHP + 0.5)))
	coreShared:SetAttribute("ShelterWallLevel", currentLevels.WallLevel)
	coreShared:SetAttribute("ShelterLeftTurret", currentLevels.LeftTurret)
	coreShared:SetAttribute("ShelterRightTurret", currentLevels.RightTurret)
	coreShared:SetAttribute("ShelterShockTrap", currentLevels.ShockTrap)
	coreShared:SetAttribute("ShelterBreached", currentHP <= 0)
end

function ShelterState.getLevels(): ActiveLevels
	return currentLevels
end

function ShelterState.getHP(): (number, number)
	return currentHP, maxHP
end

function ShelterState.isBreached(): boolean
	return currentHP <= 0
end

function ShelterState.getTurretModels(): (Model?, Model?)
	return leftTurretModel, rightTurretModel
end

local function makeSandbagSegment(parent: Instance, centerCF: CFrame)
	for row = 0, 2 do
		for col = -1, 1 do
			local bag = Instance.new("Part")
			bag.Name = "Sandbag"
			bag.Size = Vector3.new(1.72, 0.76, 1.25)
			bag.Material = Enum.Material.Sand
			bag.Color = if (row + col) % 2 == 0 then Color3.fromRGB(168, 152, 114) else Color3.fromRGB(154, 140, 104)
			bag.Anchored = true
			bag.CanCollide = (currentHP > 0)
			bag.CanQuery = false -- defender bullets never clip friendly cover!
			bag.CanTouch = false
			local stagger = if row % 2 == 1 then 0.42 else 0
			bag.CFrame = centerCF * CFrame.new(col * 1.65 + stagger * 0.35, 0.38 + row * 0.70, 0) * CFrame.Angles(0, math.rad((row * 3) - 2), 0)
			CollectionService:AddTag(bag, "RayExclude")
			bag.Parent = parent

			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Brick
			mesh.Scale = Vector3.new(0.96, 0.88, 0.94)
			mesh.Parent = bag
		end
	end
end

local function buildBarricadeWall(wallLevel: number)
	local wallGroup = Instance.new("Model")
	wallGroup.Name = "BarricadeWall"
	wallGroup.Parent = dynamicFolder

	local xCenters = { 340.2, 346.1, 352.0, 357.9, 363.8 }
	local groundY = 1.12

	if wallLevel == 1 then
		for _, x in xCenters do
			makeSandbagSegment(wallGroup, CFrame.new(x, groundY, ShelterState.BARRICADE_Z))
		end
	else
		local barrierTemplate = shelterAssets:FindFirstChild("ConcreteBarrier")
		for idx, x in xCenters do
			if barrierTemplate and barrierTemplate:IsA("Model") then
				local b = barrierTemplate:Clone()
				b.Name = "JerseyBarrier_" .. tostring(idx)
				local cf, sz = b:GetBoundingBox()
				b.WorldPivot = CFrame.new(cf.Position)
				b:PivotTo(CFrame.new(x, groundY + sz.Y * 0.5, ShelterState.BARRICADE_Z))
				for _, p in b:GetDescendants() do
					if p:IsA("BasePart") then
						p.Anchored = true
						p.CanCollide = (currentHP > 0)
						p.CanQuery = false
						p.CanTouch = false
						CollectionService:AddTag(p, "RayExclude")
					end
				end
				b.Parent = wallGroup
			end

			if wallLevel >= 3 then
				-- Heavy angled steel armor plating + yellow hazard trim bolted across the front of the PBR barriers
				local plate = Instance.new("Part")
				plate.Name = "SteelBastionPlate"
				plate.Size = Vector3.new(5.55, 1.85, 0.32)
				plate.Material = Enum.Material.Metal
				plate.Color = Color3.fromRGB(54, 64, 80)
				plate.Anchored = true
				plate.CanCollide = false
				plate.CanQuery = false
				plate.CanTouch = false
				plate.CFrame = CFrame.new(x, groundY + 1.45, ShelterState.BARRICADE_Z - 0.85) * CFrame.Angles(math.rad(10), 0, 0)
				CollectionService:AddTag(plate, "RayExclude")
				plate.Parent = wallGroup

				local stripe = Instance.new("Part")
				stripe.Name = "BastionHazardStripe"
				stripe.Size = Vector3.new(5.45, 0.22, 0.35)
				stripe.Material = Enum.Material.SmoothPlastic
				stripe.Color = Color3.fromRGB(246, 196, 52)
				stripe.Anchored = true
				stripe.CanCollide = false
				stripe.CanQuery = false
				stripe.CanTouch = false
				stripe.CFrame = plate.CFrame * CFrame.new(0, 0.62, -0.02)
				CollectionService:AddTag(stripe, "RayExclude")
				stripe.Parent = wallGroup
			end
		end

		if wallLevel >= 4 then
			-- Translucent cyan plasma energy shield emitter spanning the bastion (one-way defender fire passes freely!)
			local shield = Instance.new("Part")
			shield.Name = "EnergyShieldWall"
			shield.Size = Vector3.new(29.2, 2.35, 0.22)
			shield.Material = Enum.Material.Neon
			shield.Color = Color3.fromRGB(64, 224, 255)
			shield.Transparency = 0.62
			shield.Anchored = true
			shield.CanCollide = false
			shield.CanQuery = false
			shield.CanTouch = false
			shield.Position = Vector3.new(352, groundY + 3.45, ShelterState.BARRICADE_Z - 0.35)
			CollectionService:AddTag(shield, "RayExclude")
			shield.Parent = wallGroup

			for _, px in { 337.3, 352.0, 366.7 } do
				local pylon = Instance.new("Part")
				pylon.Name = "ShieldPylon"
				pylon.Size = Vector3.new(0.65, 4.6, 0.65)
				pylon.Material = Enum.Material.Metal
				pylon.Color = Color3.fromRGB(46, 56, 72)
				pylon.Anchored = true
				pylon.CanCollide = false
				pylon.CanQuery = false
				pylon.CanTouch = false
				pylon.Position = Vector3.new(px, groundY + 2.3, ShelterState.BARRICADE_Z - 0.35)
				CollectionService:AddTag(pylon, "RayExclude")
				pylon.Parent = wallGroup
			end
		end
	end
end

local function buildTurretOnPedestal(pedestalName: string, level: number, accentColor: Color3): Model?
	if level <= 0 then
		return nil
	end
	local pedestal = shelterBase:FindFirstChild(pedestalName) :: BasePart?
	local template = shelterAssets:FindFirstChild("SentryTurret")
	if not pedestal or not template or not template:IsA("Model") then
		return nil
	end

	local turret = template:Clone()
	turret.Name = pedestalName .. "_Active"
	local cf, sz = turret:GetBoundingBox()
	turret.WorldPivot = CFrame.new(cf.Position)
	local basePos = pedestal.Position + Vector3.new(0, pedestal.Size.Y * 0.5 + sz.Y * 0.46, 0)
	turret:PivotTo(CFrame.lookAt(basePos, basePos + Vector3.new(0, 0, -1)))

	for _, p in turret:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			CollectionService:AddTag(p, "RayExclude")
		end
	end

	-- Tier 2/3 glowing barrel coil upgrades so players visually see every turret level upgrade!
	if level >= 2 then
		local ring = Instance.new("Part")
		ring.Name = "UpgradeCoil"
		ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.24, 1.35, 1.35)
		ring.Material = Enum.Material.Neon
		ring.Color = if level >= 3 then Color3.fromRGB(255, 208, 68) else accentColor
		ring.Anchored = true
		ring.CanCollide = false
		ring.CanQuery = false
		ring.CanTouch = false
		ring.CFrame = CFrame.new(basePos + Vector3.new(0, 0.55, -0.85)) * CFrame.Angles(0, math.rad(90), 0)
		CollectionService:AddTag(ring, "RayExclude")
		ring.Parent = turret
	end

	local tc, _ = turret:GetBoundingBox()
	turret.WorldPivot = CFrame.new(tc.Position)
	turret.Parent = dynamicFolder
	return turret
end

local function buildShockAndMedic(level: number)
	if level <= 0 then
		return
	end
	local group = Instance.new("Model")
	group.Name = "ShockAndMedicSystem"
	group.Parent = dynamicFolder

	local strip = Instance.new("Part")
	strip.Name = "ShockGridPlate"
	strip.Size = Vector3.new(26.5, 0.16, 4.2)
	strip.Material = Enum.Material.DiamondPlate
	strip.Color = Color3.fromRGB(48, 58, 74)
	strip.Anchored = true
	strip.CanCollide = false
	strip.CanQuery = false
	strip.CanTouch = false
	strip.Position = Vector3.new(352, 1.18, 295.4)
	CollectionService:AddTag(strip, "RayExclude")
	strip.Parent = group

	local barCount = 2 + level
	for i = 1, barCount do
		local rail = Instance.new("Part")
		rail.Name = "ElectricCoil_" .. tostring(i)
		rail.Size = Vector3.new(25.2, 0.12, 0.22)
		rail.Material = Enum.Material.Neon
		rail.Color = if level >= 3 then Color3.fromRGB(118, 248, 255) else Color3.fromRGB(68, 198, 255)
		rail.Anchored = true
		rail.CanCollide = false
		rail.CanQuery = false
		rail.CanTouch = false
		local zOff = -1.5 + (i - 1) * (3.0 / math.max(1, barCount - 1))
		rail.Position = Vector3.new(352, 1.26, 295.4 + zOff)
		CollectionService:AddTag(rail, "RayExclude")
		rail.Parent = group
	end

	-- Glowing green Medic Regen Beacon inside the shelter deck
	local beacon = Instance.new("Part")
	beacon.Name = "MedicBeaconRing"
	beacon.Shape = Enum.PartType.Cylinder
	beacon.Size = Vector3.new(0.14, 7.5, 7.5)
	beacon.Material = Enum.Material.Neon
	beacon.Color = Color3.fromRGB(98, 242, 142)
	beacon.Transparency = 0.35
	beacon.Anchored = true
	beacon.CanCollide = false
	beacon.CanQuery = false
	beacon.CanTouch = false
	beacon.CFrame = CFrame.new(352, 1.32, 312.5) * CFrame.Angles(0, 0, math.rad(90))
	CollectionService:AddTag(beacon, "RayExclude")
	beacon.Parent = group
end

local function applyBreachVisualState()
	local wallGroup = dynamicFolder:FindFirstChild("BarricadeWall")
	if not wallGroup then
		return
	end
	local breached = (currentHP <= 0)
	for _, p in wallGroup:GetDescendants() do
		if p:IsA("BasePart") then
			p.CanCollide = not breached
			if p.Name == "EnergyShieldWall" then
				p.Transparency = if breached then 0.92 else 0.62
			else
				p.Transparency = if breached then 0.58 else 0
			end
		end
	end
end

function ShelterState.rebuildFromPlayers(playFlash: boolean?)
	local best: ActiveLevels = {
		WallLevel = 1,
		LeftTurret = 0,
		RightTurret = 0,
		ShockTrap = 0,
		TechLevel = 0,
	}

	for player, prof in PlayerProfile.getAll() do
		if player.Parent then
			best.WallLevel = math.max(best.WallLevel, prof.Shelter.WallLevel or 1)
			best.LeftTurret = math.max(best.LeftTurret, prof.Shelter.LeftTurret or 0)
			best.RightTurret = math.max(best.RightTurret, prof.Shelter.RightTurret or 0)
			best.ShockTrap = math.max(best.ShockTrap, prof.Shelter.ShockTrap or 0)
			best.TechLevel = math.max(best.TechLevel, prof.Upgrades.ShelterCore or 0)
		end
	end

	local prevMax = maxHP
	currentLevels = best
	local baseWall = Config.ShelterWallHP[best.WallLevel] or 650
	maxHP = math.floor(baseWall * (1 + best.TechLevel * 0.25) + 0.5)
	if maxHP > prevMax then
		currentHP = math.min(maxHP, currentHP + (maxHP - prevMax))
	else
		currentHP = math.min(maxHP, currentHP)
	end
	if currentHP <= 0 and playFlash then
		currentHP = maxHP
	end

	local sig = string.format("%d_%d_%d_%d", best.WallLevel, best.LeftTurret, best.RightTurret, best.ShockTrap)
	if sig ~= builtSignature then
		builtSignature = sig
		for _, child in dynamicFolder:GetChildren() do
			child:Destroy()
		end
		leftTurretModel = nil
		rightTurretModel = nil

		buildBarricadeWall(best.WallLevel)
		leftTurretModel = buildTurretOnPedestal("LeftTurretPedestal", best.LeftTurret, Color3.fromRGB(72, 206, 255))
		rightTurretModel = buildTurretOnPedestal("RightTurretPedestal", best.RightTurret, Color3.fromRGB(255, 132, 92))
		buildShockAndMedic(best.ShockTrap)
	end

	applyBreachVisualState()
	syncAttributes()

	if playFlash then
		local pulse = Instance.new("Part")
		pulse.Shape = Enum.PartType.Cylinder
		pulse.Material = Enum.Material.Neon
		pulse.Color = Color3.fromRGB(255, 214, 78)
		pulse.Size = Vector3.new(0.35, 8, 8)
		pulse.CFrame = CFrame.new(352, 1.5, 304) * CFrame.Angles(0, 0, math.rad(90))
		pulse.Anchored = true
		pulse.CanCollide = false
		pulse.CanQuery = false
		pulse.CanTouch = false
		pulse.Transparency = 0.25
		CollectionService:AddTag(pulse, "RayExclude")
		pulse.Parent = Workspace
		TweenService:Create(pulse, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.35, 34, 34),
			Transparency = 1,
		}):Play()
		task.delay(0.5, function()
			pulse:Destroy()
		end)
	end
end

function ShelterState.damageWall(amount: number, hitPos: Vector3?)
	if currentHP <= 0 or amount <= 0 then
		return
	end
	local wasAlive = (currentHP > 0)
	currentHP = math.max(0, currentHP - amount)
	if wasAlive and currentHP <= 0 then
		applyBreachVisualState()
	end
	syncAttributes()

	if hitPos then
		local spark = Instance.new("Part")
		spark.Size = Vector3.new(0.7, 0.7, 0.7)
		spark.Shape = Enum.PartType.Ball
		spark.Material = Enum.Material.Neon
		spark.Color = Color3.fromRGB(255, 164, 72)
		spark.Position = hitPos
		spark.Anchored = true
		spark.CanCollide = false
		spark.CanQuery = false
		spark.CanTouch = false
		spark.Transparency = 0.2
		CollectionService:AddTag(spark, "RayExclude")
		spark.Parent = Workspace
		TweenService:Create(spark, TweenInfo.new(0.22), { Size = Vector3.new(2.2, 2.2, 2.2), Transparency = 1 }):Play()
		task.delay(0.25, function()
			spark:Destroy()
		end)
	end
end

function ShelterState.repairFull()
	currentHP = maxHP
	applyBreachVisualState()
	syncAttributes()
end

function ShelterState.restoreBetweenStages()
	if currentHP < maxHP * 0.6 then
		currentHP = math.floor(maxHP * 0.6 + 0.5)
	end
	applyBreachVisualState()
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

ShelterState.rebuildFromPlayers(false)

return ShelterState

--!strict
-- Manages (Cloud Version 21):
--   1. Walkable 3D Human Warehouse Defense Command Center:
--      - Instant Heartbeat-detected 4-Player Squad Bays (PodA & PodB, tactical foot-slot rings 1..4)
--      - Per-Squad Match Isolation via TeleportService:TeleportAsync (ShouldReserveServer = true) so only players
--        who entered the pod and started together share that match (plus strict local squad lock in Studio!)
--      - Walk-Up 3D Armory Booth Pad & 3D Fortifications Booth Pad (clean step-out hysteresis)
--   2. Elevated Rooftop Stronghold Consoles (RooftopUpgradeConsole ProximityPrompt) & Co-op 10s Downed Revive Ring
--   3. 60-FPS Articulated Panning, Pitching, Radar-Scanning & Barrel-Recoiling Auto-Turrets (up to 8 active turrets!)
--      with Warm Ballistic Muzzle Flashes, Brass/Amber Tracers, and 3D Spatial Autocannon Audio
--   4. Automated Twin-Tube Artillery Mortar + Patrolling Military Mini-Helicopter Gunships (DroneLevel > 0)
--   5. 360° Electrified Spike & Barbed-Wire Trench + Steel Courtyard Security Gates + 8-Crystal Generator Medic & Wall Auto-Regen
--   6. High-Impact 3D Parabolic Tactical Grenades (620 / 920 / 1,450+ base blast damage + weapon/command scaling!)
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local SoundService = game:GetService("SoundService")
local TeleportService = game:GetService("TeleportService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Core.Config)
local Remotes = require(ReplicatedStorage.Core.Remotes)
local PlayerProfile = require(script.Parent.PlayerProfile)
local ShelterState = require(script.Parent.ShelterState)

pcall(function()
	SoundService.DefaultListenerLocation = Enum.ListenerLocation.Camera
end)

local BASE_X = Config.Fortress.CenterX
local BASE_Z = Config.Fortress.CenterZ
local GROUND_Y = Config.Fortress.GroundY

-- Reserved (private) squad match server = launched from a lobby squad pod. In Studio, set the Workspace attribute
-- "DebugSimulateReservedMatch" = true before pressing Play to test the private-match arrival flow locally.
local isReservedMatchServer = (game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0)
	or (RunService:IsStudio() and Workspace:GetAttribute("DebugSimulateReservedMatch") == true)

local coreShared = ReplicatedStorage:WaitForChild("Core")
coreShared:SetAttribute("IsReservedMatchServer", isReservedMatchServer)
if coreShared:GetAttribute("Difficulty") == nil then
	coreShared:SetAttribute("Difficulty", Config.DefaultDifficulty)
end

local coreWorld = Workspace:WaitForChild("Core")
local hangarStage = coreWorld:WaitForChild("HangarStage")
local hangarSpawn = hangarStage:WaitForChild("HangarSpawn") :: BasePart
local podsFolder = hangarStage:WaitForChild("SquadPods") :: Folder
local shelterBase = coreWorld:WaitForChild("ShelterBase")
local cityDeploySpawn = coreWorld:WaitForChild("CityDeploySpawn") :: BasePart
local grenadeTemplates = ServerStorage:WaitForChild("GrenadeTemplates")

local deployCooldown: { [Player]: number } = {}
local grenadeCooldowns: { [Player]: number } = {}
local podLeaveSuppressionUntil: { [Player]: number } = {}
local boothActiveByPlayer: { [Player]: string? } = {}
local teleportingUntil: { [Player]: number } = {}
local squadRetry: { [Player]: { Code: string, Data: any, Tries: number } } = {}
local lobbyReturnTried: { [Player]: boolean } = {}
local reservedLobbyJobId = ""
local downSerial: { [Player]: number } = {}

-- Squad isolation tracking (both for Reserved Match Servers and Studio/local fallback)
local reservedMatchInitialized = false
local reservedRosterFromTeleport = false
local reservedMatchRoster: { [number]: boolean } = {}
local reservedMatchStage = 1
local reservedMatchDifficulty: Config.DifficultyId = Config.DefaultDifficulty
local reservedArrivalSlot = 0
local reservedDeployed: { [number]: boolean } = {}
local reservedFirstDeployAt: number? = nil
local SQUAD_ASSEMBLE_TIMEOUT = 15.0

if isReservedMatchServer then
	-- AlienService waits for the whole squad before Wave 1 starts.
	coreShared:SetAttribute("SquadAssembling", true)
end

local localSquadRoster: { [number]: boolean } = {}
local localSquadMaxPlayers = 4

local lastTurretAudioAt = 0
local lastDroneAudioAt = 0

local function emit3DSpatialAudio(
	worldPos: Vector3,
	assetId: string,
	volume: number,
	playbackSpeed: number,
	maxDistance: number,
	cleanupAfter: number
)
	if assetId == "" then
		return
	end
	local host = Instance.new("Part")
	host.Name = "TurretAudioNode"
	host.Size = Vector3.new(0.35, 0.35, 0.35)
	host.Position = worldPos
	host.Anchored = true
	host.CanCollide = false
	host.CanQuery = false
	host.CanTouch = false
	host.Transparency = 1
	CollectionService:AddTag(host, "RayExclude")
	host.Parent = Workspace

	local ap = Instance.new("AudioPlayer")
	ap.Asset = assetId
	ap.Volume = volume
	ap.PlaybackSpeed = playbackSpeed
	ap.Parent = host

	local ae = Instance.new("AudioEmitter")
	ae:SetDistanceAttenuation({
		[12] = 1.0,
		[math.max(24, math.floor(maxDistance * 0.40))] = 0.44,
		[maxDistance] = 0.0,
	})
	ae.Parent = host

	local wire = Instance.new("Wire")
	wire.SourceInstance = ap
	wire.TargetInstance = ae
	wire.Parent = host

	ap:Play()
	task.delay(cleanupAfter, function()
		if host.Parent then
			host:Destroy()
		end
	end)
end

local function getCityPlayers(includeDowned: boolean): { Player }
	local list = {}
	for _, p in Players:GetPlayers() do
		if (p:GetAttribute("Location") or "Hangar") == "City" then
			local c = p.Character
			local h = c and c:FindFirstChildOfClass("Humanoid")
			if h and h.Health > 0 then
				if includeDowned or p:GetAttribute("IsDowned") ~= true then
					table.insert(list, p)
				end
			end
		end
	end
	return list
end

local function refreshLocalSquadLockIfEmpty()
	if #getCityPlayers(true) == 0 then
		table.clear(localSquadRoster)
		localSquadMaxPlayers = 4
	end
end

local function clearDownedVisuals(character: Model?)
	if not character then
		return
	end
	local pr = character:FindFirstChild("TeammateRevivePrompt", true)
	if pr then
		pr:Destroy()
	end
	local rg = character:FindFirstChild("DownedReviveRing")
	if rg then
		rg:Destroy()
	end
end

local function sendToHangar(player: Player)
	-- In a private squad match server, returning to the lobby sends the player back to the lobby server
	-- the squad came from (so friends stay together), or any public lobby if that one is gone.
	if isReservedMatchServer and not RunService:IsStudio() then
		local now = os.clock()
		if (teleportingUntil[player] or 0) > now then
			return
		end
		teleportingUntil[player] = now + 12.0
		PlayerProfile.save(player, true)
		Remotes.Toast:FireClient(player, "RETURNING TO COMMAND LOBBY...", "Gold")
		local ok = false
		if reservedLobbyJobId ~= "" then
			lobbyReturnTried[player] = true
			local opts = Instance.new("TeleportOptions")
			opts.ServerInstanceId = reservedLobbyJobId
			ok = pcall(function()
				TeleportService:TeleportAsync(game.PlaceId, { player }, opts)
			end)
		end
		if not ok then
			ok = pcall(function()
				TeleportService:TeleportAsync(game.PlaceId, { player })
			end)
		end
		if not ok then
			-- Never drop the player into the empty lobby inside the private match server.
			teleportingUntil[player] = nil
			Remotes.Toast:FireClient(player, "LOBBY BUSY - PRESS LOBBY AGAIN!", "Red")
		end
		return
	end

	player:SetAttribute("IsDowned", false)
	player:SetAttribute("Location", "Hangar")
	boothActiveByPlayer[player] = nil
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	clearDownedVisuals(character)
	if character and humanoid and humanoid.Health > 0 then
		humanoid.Sit = false
		humanoid.Health = humanoid.MaxHealth
		local slot = (player.UserId % 4) - 1.5
		character:PivotTo(hangarSpawn.CFrame * CFrame.new(slot * 3.2, 3.2, 0))
	end
	PlayerProfile.applyCharacterLoadout(player)
	refreshLocalSquadLockIfEmpty()
end

local function deployPlayerToCity(
	player: Player,
	targetStage: number?,
	advanceNextStage: boolean,
	slotOffsetIndex: number?,
	rawDifficulty: any?
)
	local now = os.clock()
	if deployCooldown[player] and now - deployCooldown[player] < 0.30 then
		return
	end
	deployCooldown[player] = now

	local data = PlayerProfile.get(player)
	local chosenDiff = Config.normalizeDifficulty(
		if rawDifficulty ~= nil
			then rawDifficulty
			elseif data then data.PreferredDifficulty
			else player:GetAttribute("PreferredDifficulty")
	)

	if data then
		data.PreferredDifficulty = chosenDiff
		if type(targetStage) == "number" then
			local maxAllowed = math.max(1, data.HighestStage + 1)
			data.CurrentStage = math.clamp(math.floor(targetStage), 1, maxAllowed)
		elseif advanceNextStage and data.HighestStage >= data.CurrentStage then
			data.CurrentStage += 1
		end
		if data.TutorialStep < 1 then
			data.TutorialStep = 1
		end
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
	else
		player:SetAttribute("PreferredDifficulty", chosenDiff)
	end

	local startingFreshCityRun = true
	for _, other in getCityPlayers(true) do
		if other ~= player then
			startingFreshCityRun = false
			break
		end
	end
	if startingFreshCityRun then
		coreShared:SetAttribute("Difficulty", chosenDiff)
		ShelterState.resetForNewRun()
	else
		ShelterState.rebuildFromPlayers(false)
	end

	player:SetAttribute("IsDowned", false)
	player:SetAttribute("ActivePod", nil)
	player:SetAttribute("Location", "City")
	boothActiveByPlayer[player] = nil

	pcall(function()
		player:RequestStreamAroundAsync(cityDeploySpawn.Position, 3)
	end)

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	clearDownedVisuals(character)
	if character and humanoid and humanoid.Health > 0 then
		humanoid.Sit = false
		humanoid.Health = humanoid.MaxHealth
		local idx = if slotOffsetIndex then (slotOffsetIndex - 2.5) else ((player.UserId % 4) - 1.5)
		character:PivotTo(cityDeploySpawn.CFrame * CFrame.new(idx * 2.4, 0.5, 0))
	end
	PlayerProfile.applyCharacterLoadout(player)

	local activeDiffDef = Config.getDifficulty(coreShared:GetAttribute("Difficulty"))
	local diffTone = if activeDiffDef.Id == "Hard" then "Red" elseif activeDiffDef.Id == "Medium" then "Gold" else "Green"
	Remotes.Toast:FireClient(
		player,
		string.format("DIFFICULTY: %s (%s)!", activeDiffDef.Name, activeDiffDef.RewardTag),
		diffTone
	)
end

-- Launches an isolated squad match for 1..4 players who started together!
--   - In live Roblox servers: Reserves a dedicated private match server exclusively for this squad via TeleportAsync.
--   - In Roblox Studio / non-teleportable fallback: Locks the local City match exclusively to this squad's UserIds
--     so outside players in the Lobby can NEVER drop into an already-running wave!
local function launchIsolatedSquadMatch(
	rawPlayers: { Player },
	targetStage: number?,
	rawDifficulty: any?,
	maxPlayersAllowed: number?
)
	local now = os.clock()
	local validPlayers: { Player } = {}
	local seen: { [Player]: boolean } = {}
	for _, p in rawPlayers do
		if p and p.Parent and not seen[p] and (teleportingUntil[p] or 0) <= now then
			seen[p] = true
			table.insert(validPlayers, p)
		end
	end
	if #validPlayers == 0 then
		return
	end

	local leader = validPlayers[1]
	local leaderData = PlayerProfile.get(leader)
	local chosenDiff = Config.normalizeDifficulty(
		if rawDifficulty ~= nil
			then rawDifficulty
			elseif leaderData then leaderData.PreferredDifficulty
			else leader:GetAttribute("PreferredDifficulty")
	)
	local chosenStage = if type(targetStage) == "number"
		then math.max(1, math.floor(targetStage))
		elseif leaderData then math.max(1, leaderData.CurrentStage)
		else 1
	local squadCap = math.clamp(math.floor(maxPlayersAllowed or #validPlayers), 1, 4)

	-- Live Public/VIP Lobby Server -> Spin up an isolated Reserved Match Server strictly for this squad!
	if not RunService:IsStudio() and not isReservedMatchServer then
		local squadIds: { number } = {}
		-- Mark everyone as launching FIRST (saving yields), so the pod doesn't re-grab them meanwhile.
		for _, p in validPlayers do
			table.insert(squadIds, p.UserId)
			teleportingUntil[p] = now + 20.0
			p:SetAttribute("ActivePod", nil)
			Remotes.PodState:FireClient(p, { InPod = false })
			Remotes.Toast:FireClient(p, "LAUNCHING PRIVATE SQUAD MATCH...", "Green")
		end
		for _, p in validPlayers do
			local pData = PlayerProfile.get(p)
			if pData then
				pData.PreferredDifficulty = chosenDiff
				local maxAllowed = math.max(1, pData.HighestStage + 1)
				pData.CurrentStage = math.clamp(chosenStage, 1, maxAllowed)
				if pData.TutorialStep < 1 then
					pData.TutorialStep = 1
				end
				PlayerProfile.markDirty(p)
				PlayerProfile.syncAttributesAndClient(p)
				PlayerProfile.save(p, true)
			end
		end

		local tpData = {
			AutoDeployMatch = true,
			Stage = chosenStage,
			Difficulty = chosenDiff,
			MaxPlayers = squadCap,
			SquadUserIds = squadIds,
			LobbyJobId = game.JobId,
		}
		local tpOpts = Instance.new("TeleportOptions")
		tpOpts.ShouldReserveServer = true
		tpOpts:SetTeleportData(tpData)

		local ok, result = pcall(function()
			return TeleportService:TeleportAsync(game.PlaceId, validPlayers, tpOpts)
		end)
		if ok then
			-- Remember the private server code so a squad member whose teleport fails can rejoin the SAME match.
			local code = if typeof(result) == "Instance" then (result :: any).ReservedServerAccessCode else nil
			if type(code) == "string" and code ~= "" then
				for _, p in validPlayers do
					squadRetry[p] = { Code = code, Data = tpData, Tries = 0 }
				end
			end
			return
		end
		warn("[SquadMatch] TeleportAsync failed, using local match:", result)
		for _, p in validPlayers do
			teleportingUntil[p] = nil
		end
	end

	-- Studio / Local Server Fallback: Strictly enforce separate games per squad!
	refreshLocalSquadLockIfEmpty()
	local activeCity = getCityPlayers(true)
	if #activeCity > 0 then
		-- Only allow re-entry if this player was already part of the squad that started this active match
		local allAuthorized = true
		for _, p in validPlayers do
			if not localSquadRoster[p.UserId] then
				allAuthorized = false
				break
			end
		end
		if not allAuthorized or (#activeCity + #validPlayers) > localSquadMaxPlayers then
			for _, p in validPlayers do
				Remotes.Toast:FireClient(p, "SEPARATE MATCH IN PROGRESS — WAIT OR USE PUBLIC SERVER!", "Gold")
			end
			return
		end
	else
		table.clear(localSquadRoster)
		localSquadMaxPlayers = squadCap
		for _, p in validPlayers do
			localSquadRoster[p.UserId] = true
		end
	end

	for idx, p in validPlayers do
		if p.Parent and (p:GetAttribute("Location") or "Hangar") == "Hangar" then
			Remotes.PodState:FireClient(p, { InPod = false })
			deployPlayerToCity(p, chosenStage, false, idx, chosenDiff)
		end
	end
end

TeleportService.TeleportInitFailed:Connect(function(player: Player, teleportResult: Enum.TeleportResult, errorMessage: string)
	teleportingUntil[player] = nil
	warn("[SquadMatch] TeleportInitFailed:", player.Name, teleportResult.Name, errorMessage)
	if not player.Parent then
		return
	end

	-- Squad member whose teleport failed: retry into the SAME private match as their friends.
	local info = squadRetry[player]
	if info and info.Tries < 2 and not isReservedMatchServer then
		info.Tries += 1
		teleportingUntil[player] = os.clock() + 20
		Remotes.Toast:FireClient(player, "RECONNECTING TO YOUR SQUAD...", "Gold")
		task.delay(1.5, function()
			if not player.Parent then
				return
			end
			local opts = Instance.new("TeleportOptions")
			opts.ReservedServerAccessCode = info.Code
			opts:SetTeleportData(info.Data)
			local ok = pcall(function()
				TeleportService:TeleportAsync(game.PlaceId, { player }, opts)
			end)
			if not ok then
				teleportingUntil[player] = nil
			end
		end)
		return
	end
	squadRetry[player] = nil

	-- Returning to the lobby from a private match: if the original lobby is full/closed, try any lobby.
	if isReservedMatchServer then
		if lobbyReturnTried[player] then
			lobbyReturnTried[player] = nil
			teleportingUntil[player] = os.clock() + 12
			local ok = pcall(function()
				TeleportService:TeleportAsync(game.PlaceId, { player })
			end)
			if ok then
				return
			end
			teleportingUntil[player] = nil
		end
		Remotes.Toast:FireClient(player, "LOBBY BUSY - PRESS LOBBY AGAIN!", "Red")
	else
		Remotes.Toast:FireClient(player, "COULD NOT START - STEP IN THE BAY AGAIN!", "Red")
	end
end)

-- Hook RooftopUpgradeConsole ProximityPrompt on ShelterBase
do
	local upgConsole = shelterBase:FindFirstChild("RooftopUpgradeConsole")
	local upgPrompt = upgConsole and upgConsole:FindFirstChild("UpgradeStrongholdPrompt", true)
	if upgPrompt and upgPrompt:IsA("ProximityPrompt") then
		upgPrompt.Triggered:Connect(function(triggerPlayer: Player)
			if (triggerPlayer:GetAttribute("Location") or "Hangar") == "City" then
				Remotes.OpenModal:FireClient(triggerPlayer, "Base")
			end
		end)
	end
end

-- ============================================================================
-- WALK-UP 3D LOBBY BOOTH TRIGGER PADS (BoothPad_Armory & BoothPad_Stronghold)
-- ============================================================================
type BoothPadEntry = {
	Name: string,
	ModalName: string,
	Center: Vector3,
	Radius: number,
}

local boothPads: { BoothPadEntry } = {}
for _, d in hangarStage:GetDescendants() do
	if d:IsA("BasePart") then
		local modalAttr = d:GetAttribute("BoothModal")
		if type(modalAttr) == "string" and modalAttr ~= "" then
			table.insert(boothPads, {
				Name = d.Name,
				ModalName = modalAttr,
				Center = d.Position,
				Radius = tonumber(d:GetAttribute("TriggerRadius")) or 5.2,
			})
		end
	end
end

local lastBoothCheck = 0
local function updateLobbyBoothPads(now: number)
	if isReservedMatchServer or now - lastBoothCheck < 0.16 or #boothPads == 0 then
		return
	end
	lastBoothCheck = now

	for _, p in Players:GetPlayers() do
		if (p:GetAttribute("Location") or "Hangar") ~= "Hangar" then
			boothActiveByPlayer[p] = nil
			continue
		end
		local c = p.Character
		local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
		local h = c and c:FindFirstChildOfClass("Humanoid")
		if not r or not h or h.Health <= 0 then
			continue
		end

		local curActive = boothActiveByPlayer[p]
		local insidePad: BoothPadEntry? = nil
		for _, pad in boothPads do
			local flat = Vector3.new(r.Position.X - pad.Center.X, 0, r.Position.Z - pad.Center.Z).Magnitude
			if flat <= pad.Radius and math.abs(r.Position.Y - pad.Center.Y) <= 7 then
				insidePad = pad
				break
			end
		end

		if insidePad then
			if curActive ~= insidePad.Name then
				boothActiveByPlayer[p] = insidePad.Name
				Remotes.OpenModal:FireClient(p, insidePad.ModalName)
			end
		elseif curActive ~= nil then
			local stillNear = false
			for _, pad in boothPads do
				if pad.Name == curActive then
					local flat = Vector3.new(r.Position.X - pad.Center.X, 0, r.Position.Z - pad.Center.Z).Magnitude
					if flat < (pad.Radius + 1.4) then
						stillNear = true
					end
					break
				end
			end
			if not stillNear then
				boothActiveByPlayer[p] = nil
			end
		end
	end
end

-- ============================================================================
-- 4-PLAYER WALKABLE SQUAD DEPLOYMENT BAYS (PodA & PodB)
-- ============================================================================
type PodRuntime = {
	Id: string,
	Title: string,
	Model: Model,
	Center: Vector3,
	Radius: number,
	Occupants: { Player },
	HostPlayer: Player?,
	MaxPlayers: number,
	SelectedStage: number,
	SelectedDifficulty: Config.DifficultyId,
	CountdownStarted: boolean,
	CountdownEndsAt: number?,
}

local podFullToastUntil: { [Player]: number } = {}
local podRuntimes: { [string]: PodRuntime } = {}
for _, ch in podsFolder:GetChildren() do
	if ch:IsA("Model") and ch.PrimaryPart then
		podRuntimes[ch.Name] = {
			Id = ch.Name,
			Title = tostring(ch:GetAttribute("PodTitle") or ch.Name),
			Model = ch,
			Center = ch.PrimaryPart.Position,
			Radius = tonumber(ch:GetAttribute("Radius")) or 8.4,
			Occupants = {},
			HostPlayer = nil,
			MaxPlayers = 4,
			SelectedStage = 1,
			SelectedDifficulty = Config.DefaultDifficulty,
			CountdownStarted = false,
			CountdownEndsAt = nil,
		}
	end
end

local function stepPlayerOutsidePod(pod: PodRuntime, p: Player, reason: string?)
	podLeaveSuppressionUntil[p] = os.clock() + 1.8
	p:SetAttribute("ActivePod", nil)
	Remotes.PodState:FireClient(p, { InPod = false })
	local c = p.Character
	if c then
		c:PivotTo(CFrame.new(pod.Center + Vector3.new(0, 3.2, pod.Radius + 2.8)))
	end
	if reason and (podFullToastUntil[p] or 0) <= os.clock() then
		podFullToastUntil[p] = os.clock() + 2.0
		Remotes.Toast:FireClient(p, reason, "Gold")
	end
end

local function deployPodSquad(pod: PodRuntime)
	local squad = table.clone(pod.Occupants)
	local chosenStage = pod.SelectedStage
	local chosenDiff = pod.SelectedDifficulty
	local chosenMax = pod.MaxPlayers
	pod.Occupants = {}
	pod.HostPlayer = nil
	pod.MaxPlayers = 4
	pod.CountdownStarted = false
	pod.CountdownEndsAt = nil

	local readySquad: { Player } = {}
	for _, p in squad do
		if p.Parent and (p:GetAttribute("Location") or "Hangar") == "Hangar" then
			Remotes.PodState:FireClient(p, { InPod = false })
			table.insert(readySquad, p)
		end
	end
	if #readySquad > 0 then
		launchIsolatedSquadMatch(readySquad, chosenStage, chosenDiff, chosenMax)
	end
end

local lastPodTick = 0
local function updateSquadPods(now: number)
	if isReservedMatchServer or now - lastPodTick < 0.15 then
		return
	end
	lastPodTick = now

	for _, pod in podRuntimes do
		local prevCount = #pod.Occupants
		local prevSet: { [Player]: boolean } = {}
		for _, op in pod.Occupants do
			prevSet[op] = true
		end

		local physicallyInside: { [Player]: boolean } = {}
		for _, p in Players:GetPlayers() do
			if (p:GetAttribute("Location") or "Hangar") == "Hangar" and (teleportingUntil[p] or 0) <= now then
				if (podLeaveSuppressionUntil[p] or 0) <= now then
					local c = p.Character
					local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
					local h = c and c:FindFirstChildOfClass("Humanoid")
					if r and h and h.Health > 0 then
						local flat = Vector3.new(r.Position.X - pod.Center.X, 0, r.Position.Z - pod.Center.Z).Magnitude
						if flat <= pod.Radius and math.abs(r.Position.Y - pod.Center.Y) <= 8 then
							physicallyInside[p] = true
						end
					end
				end
			end
		end

		-- Preserve arrival order so Occupants[1] ALWAYS remains the Pod Host
		local nextOccupants: { Player } = {}
		for _, oldP in pod.Occupants do
			if physicallyInside[oldP] then
				if #nextOccupants < pod.MaxPlayers then
					table.insert(nextOccupants, oldP)
				else
					stepPlayerOutsidePod(
						pod,
						oldP,
						string.format("BAY SET TO MAX %d PLAYER%s!", pod.MaxPlayers, if pod.MaxPlayers == 1 then "" else "S")
					)
				end
				physicallyInside[oldP] = nil
			end
		end
		for p in physicallyInside do
			if #nextOccupants < pod.MaxPlayers then
				table.insert(nextOccupants, p)
			else
				stepPlayerOutsidePod(pod, p, string.format("BAY FULL (%d / %d PLAYERS)!", pod.MaxPlayers, pod.MaxPlayers))
			end
		end

		local maxUnlockedCP = 1
		for _, np in nextOccupants do
			local prof = PlayerProfile.get(np)
			if prof then
				local cp = Config.getCheckpointForHighestStage(prof.HighestStage)
				if cp > maxUnlockedCP then
					maxUnlockedCP = cp
				end
			end
		end

		for oldP in prevSet do
			local stillIn = false
			for _, np in nextOccupants do
				if np == oldP then
					stillIn = true
					break
				end
			end
			if not stillIn and oldP.Parent then
				oldP:SetAttribute("ActivePod", nil)
				Remotes.PodState:FireClient(oldP, { InPod = false })
			end
		end

		pod.Occupants = nextOccupants
		if #nextOccupants == 0 then
			pod.HostPlayer = nil
			pod.MaxPlayers = 4
			pod.SelectedStage = 1
			pod.SelectedDifficulty = Config.DefaultDifficulty
			pod.CountdownStarted = false
			pod.CountdownEndsAt = nil
		else
			pod.HostPlayer = nextOccupants[1]
			if prevCount == 0 then
				local leaderProf = PlayerProfile.get(nextOccupants[1])
				pod.MaxPlayers = 4
				pod.SelectedStage = if leaderProf then math.max(1, leaderProf.CurrentStage) else 1
				pod.SelectedDifficulty = if leaderProf
					then Config.normalizeDifficulty(leaderProf.PreferredDifficulty)
					else Config.DefaultDifficulty
				pod.CountdownStarted = false
				pod.CountdownEndsAt = nil
			end
		end

		-- Human Tactical Warehouse Foot-Slot Markers (SlotRing_1..4):
		--   Occupied = Military Olive Green | Open Allowed = Painted Safety Gold | Locked = Matte Charcoal
		for sIdx = 1, 4 do
			local slotPart = pod.Model:FindFirstChild("SlotRing_" .. tostring(sIdx)) :: BasePart?
			if slotPart then
				local defCol = slotPart:GetAttribute("DefaultColor")
				if sIdx <= #nextOccupants then
					slotPart.Color = Color3.fromRGB(112, 196, 88)
				elseif #nextOccupants > 0 and sIdx > pod.MaxPlayers then
					slotPart.Color = Color3.fromRGB(48, 52, 56)
				elseif typeof(defCol) == "Color3" then
					slotPart.Color = defCol
				else
					slotPart.Color = Color3.fromRGB(204, 164, 58)
				end
			end
		end

		local secsLeft = if pod.CountdownStarted and pod.CountdownEndsAt
			then math.max(0, math.ceil(pod.CountdownEndsAt - now))
			else 0
		local podDiffDef = Config.getDifficulty(pod.SelectedDifficulty)

		local archHeader = pod.Model:FindFirstChild("ArchHeader")
		local bb = archHeader and archHeader:FindFirstChild("PodBillboard")
		if bb then
			local tLbl = bb:FindFirstChild("TitleLabel", true) :: TextLabel?
			local sLbl = bb:FindFirstChild("StatusLabel", true) :: TextLabel?
			local signFrame = bb:FindFirstChild("SignFrame")
			local signStroke = signFrame and signFrame:FindFirstChildOfClass("UIStroke")
			if tLbl then
				local capShown = if #nextOccupants > 0 then pod.MaxPlayers else 4
				tLbl.Text = string.format("%s  (%d / %d)", pod.Title, #nextOccupants, capShown)
			end
			if sLbl then
				if #nextOccupants == 0 then
					sLbl.Text = "1-4 PLAYERS • STEP IN"
					sLbl.TextColor3 = Color3.fromRGB(224, 188, 86)
					if signStroke then
						signStroke.Color = Color3.fromRGB(204, 164, 58)
					end
				elseif not pod.CountdownStarted then
					sLbl.Text = string.format("%s  •  CHOOSING SETTINGS...", podDiffDef.Name)
					sLbl.TextColor3 = podDiffDef.Color
					if signStroke then
						signStroke.Color = podDiffDef.Color
					end
				else
					sLbl.Text = string.format("%s  •  WAVE %d  •  START IN %ds", podDiffDef.Name, pod.SelectedStage, secsLeft)
					sLbl.TextColor3 = podDiffDef.Color
					if signStroke then
						signStroke.Color = podDiffDef.Color
					end
				end
			end
		end

		if #nextOccupants > 0 then
			local names = {}
			for _, op in nextOccupants do
				table.insert(names, op.DisplayName)
			end
			local hostName = if pod.HostPlayer then pod.HostPlayer.DisplayName else "Host"
			local checkpoints = Config.getUnlockedCheckpoints(maxUnlockedCP)
			for _, op in nextOccupants do
				op:SetAttribute("ActivePod", pod.Id)
				Remotes.PodState:FireClient(op, {
					InPod = true,
					PodId = pod.Id,
					PodTitle = pod.Title,
					Count = #nextOccupants,
					Max = pod.MaxPlayers,
					IsHost = (op == pod.HostPlayer),
					HostName = hostName,
					CountdownStarted = pod.CountdownStarted,
					SecondsLeft = secsLeft,
					SelectedStage = pod.SelectedStage,
					SelectedDifficulty = pod.SelectedDifficulty,
					Checkpoints = checkpoints,
					PlayerNames = names,
				})
			end

			if pod.CountdownStarted and pod.CountdownEndsAt and now >= pod.CountdownEndsAt then
				deployPodSquad(pod)
			end
		end
	end
end

Remotes.SprintAction.OnServerEvent:Connect(function(player: Player, rawSprint: any)
	local wantSprint = (rawSprint == true) and (player:GetAttribute("IsDowned") ~= true)
	player:SetAttribute("IsSprinting", wantSprint)
	local c = player.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	if h and h.Health > 0 and player:GetAttribute("IsDowned") ~= true then
		h.WalkSpeed = PlayerProfile.getTargetWalkSpeed(player)
	end
end)

Remotes.StageAction.OnServerEvent:Connect(function(player: Player, action: any, arg1: any, arg2: any)
	if action == "Deploy" then
		if (player:GetAttribute("Location") or "Hangar") ~= "Hangar" then
			return -- already in a match (prevents free mid-wave wall/crystal refills)
		end
		local podIdNow = tostring(player:GetAttribute("ActivePod") or "")
		if podRuntimes[podIdNow] then
			Remotes.Toast:FireClient(player, "YOU ARE IN A SQUAD BAY - THE HOST PRESSES START!", "Gold")
			return
		end
		local st = if type(arg1) == "number" then arg1 else nil
		local diffArg = if type(arg2) == "string" then arg2 elseif type(arg1) == "string" then arg1 else nil
		launchIsolatedSquadMatch({ player }, st, diffArg, 1)
	elseif action == "NextStage" then
		if (player:GetAttribute("Location") or "Hangar") ~= "City" then
			launchIsolatedSquadMatch({ player }, nil, nil, 1)
		end
	elseif action == "ReturnHangar" then
		sendToHangar(player)
	elseif action == "StartPodCountdown" then
		local podId = tostring(player:GetAttribute("ActivePod") or "")
		local pod = podRuntimes[podId]
		if pod and #pod.Occupants > 0 and (pod.HostPlayer == player or pod.Occupants[1] == player) then
			if not pod.CountdownStarted then
				pod.CountdownStarted = true
				pod.CountdownEndsAt = os.clock() + 5.0
				updateSquadPods(os.clock() + 0.2)
			end
		end
	elseif action == "CancelPodCountdown" then
		local podId = tostring(player:GetAttribute("ActivePod") or "")
		local pod = podRuntimes[podId]
		if pod and (pod.HostPlayer == player or pod.Occupants[1] == player) then
			pod.CountdownStarted = false
			pod.CountdownEndsAt = nil
			updateSquadPods(os.clock() + 0.2)
		end
	elseif action == "SetPodMaxPlayers" then
		local podId = tostring(player:GetAttribute("ActivePod") or "")
		local pod = podRuntimes[podId]
		if pod and type(arg1) == "number" and (pod.HostPlayer == player or pod.Occupants[1] == player) then
			pod.MaxPlayers = math.clamp(math.floor(arg1), 1, 4)
			if pod.CountdownStarted then
				pod.CountdownEndsAt = os.clock() + 5.0
			end
			updateSquadPods(os.clock() + 0.2)
		end
	elseif action == "DeployPodNow" then
		local podId = tostring(player:GetAttribute("ActivePod") or "")
		local pod = podRuntimes[podId]
		if pod and #pod.Occupants > 0 then
			if not pod.CountdownStarted then
				if pod.HostPlayer == player or pod.Occupants[1] == player then
					pod.CountdownStarted = true
					pod.CountdownEndsAt = os.clock() + 5.0
					updateSquadPods(os.clock() + 0.2)
				end
			elseif pod.HostPlayer == player or pod.Occupants[1] == player then
				deployPodSquad(pod)
			end
		else
			if (player:GetAttribute("Location") or "Hangar") == "Hangar" then
				launchIsolatedSquadMatch({ player }, nil, nil, 1)
			end
		end
	elseif action == "SelectPodStage" then
		local podId = tostring(player:GetAttribute("ActivePod") or "")
		local pod = podRuntimes[podId]
		if pod and type(arg1) == "number" and (pod.HostPlayer == player or pod.Occupants[1] == player) then
			-- The bay offers checkpoints from the best-progressed squad member, so allow those.
			local maxAllowed = 1
			for _, op in pod.Occupants do
				local d = PlayerProfile.get(op)
				if d then
					maxAllowed = math.max(maxAllowed, d.HighestStage + 1)
				end
			end
			pod.SelectedStage = math.clamp(math.floor(arg1), 1, maxAllowed)
			if pod.CountdownStarted then
				pod.CountdownEndsAt = os.clock() + 5.0
			end
			updateSquadPods(os.clock() + 0.2)
		end
	elseif action == "SelectPodDifficulty" or action == "SelectDifficulty" then
		local chosenDiff = PlayerProfile.setPreferredDifficulty(player, arg1)
		local podId = tostring(player:GetAttribute("ActivePod") or "")
		local pod = podRuntimes[podId]
		if pod and (pod.HostPlayer == player or pod.Occupants[1] == player) then
			pod.SelectedDifficulty = chosenDiff
			if pod.CountdownStarted then
				pod.CountdownEndsAt = os.clock() + 5.0
			end
			updateSquadPods(os.clock() + 0.2)
		end
	elseif action == "LeavePod" then
		podLeaveSuppressionUntil[player] = os.clock() + 2.5
		player:SetAttribute("ActivePod", nil)
		Remotes.PodState:FireClient(player, { InPod = false })
		local c = player.Character
		if c then
			c:PivotTo(hangarSpawn.CFrame + Vector3.new(0, 3.2, 0))
		end
	end
end)

-- ============================================================================
-- CO-OP 10s DOWNED TEAMMATE REVIVE SYSTEM
-- ============================================================================
local function enterDownedState(player: Player, character: Model, humanoid: Humanoid)
	if player:GetAttribute("IsDowned") == true then
		return
	end
	player:SetAttribute("IsSprinting", false)
	downSerial[player] = (downSerial[player] or 0) + 1
	local mySerial = downSerial[player]
	local standingOthers = 0
	for _, other in getCityPlayers(false) do
		if other ~= player then
			standingOthers += 1
		end
	end
	if standingOthers == 0 then
		player:SetAttribute("IsDowned", true)
		humanoid.Health = math.max(5, humanoid.MaxHealth * 0.1)
		humanoid.WalkSpeed = 0
		return
	end

	player:SetAttribute("IsDowned", true)
	humanoid.Health = math.max(10, humanoid.MaxHealth * 0.15)
	humanoid.WalkSpeed = 2.5
	for _, ch in character:GetChildren() do
		if ch:IsA("Tool") then
			ch:Destroy()
		end
	end

	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		local ring = Instance.new("Part")
		ring.Name = "DownedReviveRing"
		ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.2, 7.2, 7.2)
		ring.Material = Enum.Material.Neon
		ring.Color = Color3.fromRGB(116, 214, 108)
		ring.Transparency = 0.35
		ring.Anchored = false
		ring.CanCollide = false
		ring.CanQuery = false
		ring.Massless = true
		local offset = CFrame.new(0, -2.6, 0) * CFrame.Angles(0, 0, math.rad(90))
		ring.CFrame = root.CFrame * offset
		ring.Parent = character
		local m = Instance.new("Motor6D")
		m.Part0 = root
		m.Part1 = ring
		m.C0 = offset
		m.Parent = ring

		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "TeammateRevivePrompt"
		prompt.ActionText = "Revive " .. player.DisplayName
		prompt.ObjectText = "Downed Defender"
		prompt.HoldDuration = 1.2
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = root

		prompt.Triggered:Connect(function(rescuer: Player)
			if rescuer == player or rescuer:GetAttribute("IsDowned") == true then
				return
			end
			if player:GetAttribute("IsDowned") == true then
				player:SetAttribute("IsDowned", false)
				clearDownedVisuals(character)
				humanoid.Health = math.max(humanoid.Health, math.floor(humanoid.MaxHealth * 0.7))
				PlayerProfile.applyCharacterLoadout(player)
				Remotes.Toast:FireClient(player, "REVIVED BY " .. string.upper(rescuer.DisplayName) .. "!", "Green")
				Remotes.Toast:FireClient(rescuer, "REVIVED " .. string.upper(player.DisplayName) .. "! +$50", "Green")
				PlayerProfile.awardRewards(rescuer, 50, 25, true)
			end
		end)
	end

	for _, p in getCityPlayers(true) do
		Remotes.Toast:FireClient(p, string.upper(player.DisplayName) .. " IS DOWN! REVIVE IN 10s!", "Red")
	end

	task.delay(10.0, function()
		if downSerial[player] ~= mySerial then
			return -- revived and downed again since then; that newer down has its own timer
		end
		if player.Parent and (player:GetAttribute("Location") or "Hangar") == "City" and player:GetAttribute("IsDowned") == true then
			if #getCityPlayers(false) > 0 and humanoid.Parent and humanoid.Health > 0 then
				player:SetAttribute("IsDowned", false)
				clearDownedVisuals(character)
				humanoid.Health = math.floor(humanoid.MaxHealth * 0.5)
				PlayerProfile.applyCharacterLoadout(player)
				Remotes.Toast:FireClient(player, "EMERGENCY SHIELD REBOOTED!", "Gold")
			end
		end
	end)
end

local function countRosterArrived(): (number, number)
	local expected, deployedCount = 0, 0
	for uid in reservedMatchRoster do
		expected += 1
		if reservedDeployed[uid] then
			deployedCount += 1
		end
	end
	return deployedCount, expected
end

local function refreshSquadAssembling()
	if not isReservedMatchServer or coreShared:GetAttribute("SquadAssembling") ~= true then
		return
	end
	local deployedCount, expected = countRosterArrived()
	local timedOut = reservedFirstDeployAt ~= nil and (os.clock() - reservedFirstDeployAt) >= SQUAD_ASSEMBLE_TIMEOUT
	if deployedCount > 0 and (deployedCount >= expected or timedOut) then
		coreShared:SetAttribute("SquadAssembling", false)
		for _, p in getCityPlayers(true) do
			Remotes.Toast:FireClient(p, "SQUAD READY - DEFEND THE CRYSTALS!", "Green")
		end
	elseif deployedCount > 0 then
		for _, p in getCityPlayers(true) do
			Remotes.Toast:FireClient(p, string.format("WAITING FOR SQUAD (%d / %d)...", deployedCount, expected), "Gold")
		end
	end
end

local function autoDeployReservedMatchPlayer(player: Player)
	local prof = PlayerProfile.waitFor(player)
	if not player.Parent then
		return
	end
	if not player.Character then
		player.CharacterAdded:Wait()
	end
	if not player.Parent then
		return
	end

	local tpData: any = nil
	pcall(function()
		local joinData = player:GetJoinData()
		if type(joinData) == "table" and type(joinData.TeleportData) == "table" then
			tpData = joinData.TeleportData
		end
	end)

	if not reservedMatchInitialized then
		reservedMatchInitialized = true
		if tpData then
			reservedMatchStage = math.max(1, tonumber(tpData.Stage) or (if prof then prof.CurrentStage else 1))
			reservedMatchDifficulty = Config.normalizeDifficulty(tpData.Difficulty or (if prof then prof.PreferredDifficulty else nil))
			if type(tpData.LobbyJobId) == "string" then
				reservedLobbyJobId = tpData.LobbyJobId
			end
		else
			reservedMatchStage = if prof then math.max(1, prof.CurrentStage) else 1
			reservedMatchDifficulty = if prof then Config.normalizeDifficulty(prof.PreferredDifficulty) else Config.DefaultDifficulty
		end
	end
	-- Merge the squad roster from every arriving member's teleport data (whoever arrives first fills it in).
	if tpData and type(tpData.SquadUserIds) == "table" then
		for _, uid in tpData.SquadUserIds do
			local n = tonumber(uid)
			if n then
				reservedMatchRoster[n] = true
				reservedRosterFromTeleport = true
			end
		end
	end

	-- Only someone who was NOT part of the squad that launched this match is sent back to the lobby.
	-- (The arriving player is never counted against the squad's own size.)
	local isSquadMember = (reservedMatchRoster[player.UserId] == true) or not reservedRosterFromTeleport
	local deployedCount = 0
	for _ in reservedDeployed do
		deployedCount += 1
	end
	if not isSquadMember or (not reservedDeployed[player.UserId] and deployedCount >= 4) then
		Remotes.Toast:FireClient(player, "THIS IS A PRIVATE SQUAD MATCH - RETURNING TO LOBBY...", "Gold")
		pcall(function()
			TeleportService:TeleportAsync(game.PlaceId, { player })
		end)
		return
	end
	reservedMatchRoster[player.UserId] = true

	reservedArrivalSlot += 1
	deployPlayerToCity(player, reservedMatchStage, false, ((reservedArrivalSlot - 1) % 4) + 1, reservedMatchDifficulty)
	reservedDeployed[player.UserId] = true
	if not reservedFirstDeployAt then
		reservedFirstDeployAt = os.clock()
		task.delay(SQUAD_ASSEMBLE_TIMEOUT + 0.1, refreshSquadAssembling)
	end
	refreshSquadAssembling()
end

local function hookPlayer(player: Player)
	if isReservedMatchServer then
		-- Arriving squad member: shown at the city spawn while the server finishes loading their profile.
		-- ("Deploying" is deliberately NOT "City", so they are not counted until actually deployed.)
		player:SetAttribute("Location", "Deploying")
	end

	player.CharacterAdded:Connect(function(character: Model)
		-- A fresh body is never "downed" (prevents respawning unarmed and unrevivable).
		player:SetAttribute("IsDowned", false)
		player:SetAttribute("IsSprinting", false)
		local humanoid = character:WaitForChild("Humanoid", 5) :: Humanoid?
		if not humanoid then
			return
		end
		humanoid.BreakJointsOnDeath = false
		task.defer(function()
			if (player:GetAttribute("Location") or "Hangar") == "Hangar" then
				local slot = (player.UserId % 4) - 1.5
				character:PivotTo(hangarSpawn.CFrame * CFrame.new(slot * 3.2, 3.2, 0))
			else
				character:PivotTo(cityDeploySpawn.CFrame + Vector3.new(0, 0.8, 0))
				if (player:GetAttribute("Location") or "Hangar") == "City" then
					PlayerProfile.applyCharacterLoadout(player)
				end
			end
		end)

		humanoid.HealthChanged:Connect(function(hp: number)
			if (player:GetAttribute("Location") or "Hangar") == "City" and hp <= 4 and humanoid.MaxHealth > 10 then
				if player:GetAttribute("IsDowned") ~= true then
					enterDownedState(player, character, humanoid)
				else
					humanoid.Health = 5
				end
			end
		end)

		humanoid.Died:Connect(function()
			if (player:GetAttribute("Location") or "Hangar") == "City" then
				player:SetAttribute("IsDowned", true)
			end
		end)
	end)

	if isReservedMatchServer then
		task.spawn(autoDeployReservedMatchPlayer, player)
	end
end

Players.PlayerAdded:Connect(hookPlayer)
for _, p in Players:GetPlayers() do
	hookPlayer(p)
end
Players.PlayerRemoving:Connect(function(p: Player)
	deployCooldown[p] = nil
	grenadeCooldowns[p] = nil
	podLeaveSuppressionUntil[p] = nil
	podFullToastUntil[p] = nil
	boothActiveByPlayer[p] = nil
	teleportingUntil[p] = nil
	squadRetry[p] = nil
	lobbyReturnTried[p] = nil
	downSerial[p] = nil
	reservedDeployed[p.UserId] = nil
	task.defer(refreshLocalSquadLockIfEmpty)
end)

-- ============================================================================
-- HIGH-IMPACT 3D PARABOLIC TACTICAL GRENADES
-- ============================================================================
local function detonateGrenade(player: Player, grenadeDef: Config.GrenadeDef, hitPos: Vector3, dmgMultiplier: number)
	local blastColor = if grenadeDef.Id == "CryoGrenade"
		then Color3.fromRGB(92, 214, 248)
		elseif grenadeDef.Id == "PlasmaGrenade" then Color3.fromRGB(255, 168, 64)
		else Color3.fromRGB(255, 134, 52)

	emit3DSpatialAudio(hitPos + Vector3.new(0, 1, 0), Config.Audio.AlienCoreExplosion, 1.95, 1.06, 225, 3.0)

	local sphere = Instance.new("Part")
	sphere.Name = "GrenadeBlast"
	sphere.Shape = Enum.PartType.Ball
	sphere.Material = Enum.Material.Neon
	sphere.Color = blastColor
	sphere.Size = Vector3.new(2.8, 2.8, 2.8)
	sphere.Position = hitPos + Vector3.new(0, 0.9, 0)
	sphere.Anchored = true
	sphere.CanCollide = false
	sphere.CanQuery = false
	sphere.CanTouch = false
	sphere.Transparency = 0.16
	CollectionService:AddTag(sphere, "RayExclude")
	sphere.Parent = Workspace

	local particles = Instance.new("ParticleEmitter")
	particles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	particles.Color = ColorSequence.new(blastColor, Color3.new(1, 1, 1))
	particles.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.3),
		NumberSequenceKeypoint.new(1, 0),
	})
	particles.Lifetime = NumberRange.new(0.38, 0.78)
	particles.Speed = NumberRange.new(18, 38)
	particles.SpreadAngle = Vector2.new(180, 180)
	particles.Rate = 0
	particles.Parent = sphere
	particles:Emit(44)

	local diam = grenadeDef.Radius * 1.75
	TweenService:Create(sphere, TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(diam, diam, diam),
		Transparency = 1,
	}):Play()
	task.delay(0.80, function()
		sphere:Destroy()
	end)

	local finalDamage = math.floor(grenadeDef.Damage * dmgMultiplier + 0.5)
	local bestHitDmg = 0
	local anyKilled = false
	local aliensFolder = Workspace:FindFirstChild("Aliens")
	if aliensFolder then
		local now = os.clock()
		for _, zombie in aliensFolder:GetChildren() do
			if not zombie:IsA("Model") then
				continue
			end
			local zHum = zombie:FindFirstChildOfClass("Humanoid")
			local zRoot = zombie:FindFirstChild("HumanoidRootPart") :: BasePart?
			if zHum and zRoot and zHum.Health > 0 then
				-- Measure distance horizontally + clamped Y so tall bosses & Godzilla Overlords take full splash!
				local flatDist = Vector3.new(zRoot.Position.X - hitPos.X, 0, zRoot.Position.Z - hitPos.Z).Magnitude
				local dist = math.min((zRoot.Position - hitPos).Magnitude, flatDist)
				local bonusReach = if zombie:GetAttribute("IsColossus") == true then 12.0 else 0.0
				if dist <= (grenadeDef.Radius + bonusReach) then
					local falloff = math.clamp(1.22 - (dist / ((grenadeDef.Radius + bonusReach) * 1.65)), 0.72, 1.0)
					local dealt = math.floor(finalDamage * falloff + 0.5)
					zombie:SetAttribute("LastDamagerUserId", player.UserId)
					zombie:SetAttribute("LastDamageOrigin", hitPos)
					zombie:SetAttribute("LastBlastKill", true)
					if grenadeDef.SlowPct > 0 and grenadeDef.SlowDuration > 0 then
						zombie:SetAttribute("SlowMult", math.clamp(1 - grenadeDef.SlowPct, 0.25, 1))
						zombie:SetAttribute("SlowUntil", now + grenadeDef.SlowDuration)
					end
					zHum:TakeDamage(dealt)
					if dealt > bestHitDmg then
						bestHitDmg = dealt
					end
					if zHum.Health <= 0 then
						anyKilled = true
					end
				end
			end
		end
	end

	if bestHitDmg > 0 and player.Parent then
		Remotes.HitFeedback:FireClient(player, bestHitDmg, false, anyKilled)
	end

	local prof = PlayerProfile.get(player)
	if prof and prof.TutorialStep < 2 then
		prof.TutorialStep = 2
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
	end

	if grenadeDef.ClusterCount > 0 then
		for i = 1, grenadeDef.ClusterCount do
			local angle = (i / grenadeDef.ClusterCount) * math.pi * 2
			local subPos = hitPos + Vector3.new(math.cos(angle) * 6.2, 0.5, math.sin(angle) * 6.2)
			task.delay(0.16 + i * 0.05, function()
				local spark = Instance.new("Part")
				spark.Shape = Enum.PartType.Ball
				spark.Material = Enum.Material.Neon
				spark.Color = Color3.fromRGB(255, 158, 62)
				spark.Size = Vector3.new(1.8, 1.8, 1.8)
				spark.Position = subPos
				spark.Anchored = true
				spark.CanCollide = false
				spark.CanQuery = false
				spark.CanTouch = false
				CollectionService:AddTag(spark, "RayExclude")
				spark.Parent = Workspace
				TweenService:Create(spark, TweenInfo.new(0.28), { Size = Vector3.new(12, 12, 12), Transparency = 1 }):Play()
				task.delay(0.32, function()
					spark:Destroy()
				end)

				local af = Workspace:FindFirstChild("Aliens")
				if af then
					local subDmg = math.floor(finalDamage * 0.50 + 0.5)
					for _, z in af:GetChildren() do
						local zh = z:IsA("Model") and z:FindFirstChildOfClass("Humanoid")
						local zr = z:IsA("Model") and z:FindFirstChild("HumanoidRootPart") :: BasePart?
						if zh and zr and zh.Health > 0 then
							local flatD = Vector3.new(zr.Position.X - subPos.X, 0, zr.Position.Z - subPos.Z).Magnitude
							local reach = if z:GetAttribute("IsColossus") == true then 20.0 else 10.5
							if flatD <= reach then
								z:SetAttribute("LastDamagerUserId", player.UserId)
								z:SetAttribute("LastDamageOrigin", subPos)
								z:SetAttribute("LastBlastKill", true)
								zh:TakeDamage(subDmg)
							end
						end
					end
				end
			end)
		end
	end
end

Remotes.GrenadeAction.OnServerEvent:Connect(function(player: Player, rawOrigin: any, rawDir: any)
	if (player:GetAttribute("Location") or "Hangar") ~= "City" or player:GetAttribute("IsDowned") == true then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not humanoid or not root or humanoid.Health <= 0 then
		return
	end

	local data = PlayerProfile.get(player)
	local grenadeId = if data then data.EquippedGrenade else "FragGrenade"
	local grenadeDef = Config.getGrenade(grenadeId) or Config.Grenades[1]
	local now = os.clock()
	local readyAt = grenadeCooldowns[player] or 0
	if now < readyAt - 0.15 then
		return
	end
	grenadeCooldowns[player] = now + grenadeDef.Cooldown
	player:SetAttribute("GrenadeReadyAt", Workspace:GetServerTimeNow() + grenadeDef.Cooldown)

	local startPos = root.Position + Vector3.new(0, 1.8, 0) + root.CFrame.LookVector * 1.4
	if typeof(rawOrigin) == "Vector3" and (rawOrigin - root.Position).Magnitude <= 12 then
		startPos = rawOrigin
	end
	local aimDir = root.CFrame.LookVector
	if typeof(rawDir) == "Vector3" and rawDir.Magnitude > 0.05 and rawDir.Magnitude < 1e4 then
		aimDir = rawDir.Unit
	end

	local template = grenadeTemplates:FindFirstChild(grenadeDef.Id) or grenadeTemplates:FindFirstChild("FragGrenade")
	if not template then
		return
	end
	local proj = template:Clone()
	proj.Name = "ActiveGrenade_" .. grenadeDef.Id
	local c, _ = proj:GetBoundingBox()
	proj.WorldPivot = CFrame.new(c.Position)
	proj:ScaleTo(proj:GetScale() * 1.25)
	for _, p in proj:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			CollectionService:AddTag(p, "RayExclude")
		end
	end
	proj:PivotTo(CFrame.new(startPos))
	proj.Parent = Workspace

	local pwrLv = if data then (data.Upgrades.BlasterPower or 0) else 0
	local eqWepLv = if data then (data.WeaponLevels[data.EquippedWeapon] or 1) else 1
	local cmdLv = tonumber(coreShared:GetAttribute("ShelterCommandLevel")) or 0
	local cmdMult, _ = Config.getCommandBonuses(cmdLv)
	local dmgMult = (1 + pwrLv * 0.25) * (1 + (eqWepLv - 1) * 0.10) * cmdMult

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { character, proj }

	task.spawn(function()
		local pos = startPos
		local vel = aimDir * 68 + Vector3.new(0, 15, 0)
		local gravity = Vector3.new(0, -92, 0)
		local elapsed = 0
		local spin = 0

		while elapsed < 1.35 and proj.Parent do
			local dt = RunService.Heartbeat:Wait()
			elapsed += dt
			spin += dt * 11
			vel += gravity * dt
			local step = vel * dt
			local hit = Workspace:Raycast(pos, step, rayParams)
			if hit then
				pos = hit.Position
				proj:PivotTo(CFrame.new(pos) * CFrame.Angles(spin, spin * 0.6, 0))
				break
			end
			pos += step
			proj:PivotTo(CFrame.new(pos) * CFrame.Angles(spin, spin * 0.6, 0))
		end

		if proj.Parent then
			proj:Destroy()
		end
		if player.Parent then
			detonateGrenade(player, grenadeDef, pos, dmgMult)
		end
	end)
end)

-- ============================================================================
-- 8 MOVING & BARREL-RECOILING AUTOCANNON TURRETS + ARTILLERY MORTAR + PATROL COPTERS + WIRE TRENCH
-- ============================================================================
local lastTurretShots: { [number]: number } = { 0, 0, 0, 0, 0, 0, 0, 0 }
local lastMortarShot = 0
local lastDroneBoltTick = 0
local lastAuraTick = 0

local function findBestAlienTarget(originPos: Vector3, maxRange: number): (Model?, Humanoid?, BasePart?)
	local aliensFolder = Workspace:FindFirstChild("Aliens")
	if not aliensFolder then
		return nil, nil, nil
	end

	local bestZombie: Model? = nil
	local bestHum: Humanoid? = nil
	local bestRoot: BasePart? = nil
	local bestScore = 1e9

	for _, z in aliensFolder:GetChildren() do
		if z:IsA("Model") and z:GetAttribute("TutorialTarget") ~= true then
			local zh = z:FindFirstChildOfClass("Humanoid")
			local zr = z:FindFirstChild("HumanoidRootPart") :: BasePart?
			if zh and zr and zh.Health > 0 then
				local aimPart = (if z:GetAttribute("IsColossus") == true
					then (z:FindFirstChild("UpperTorso") or zr)
					else zr) :: BasePart
				local d = (aimPart.Position - originPos).Magnitude
				if d <= maxRange then
					local carrying = (tonumber(z:GetAttribute("CarriedCrystalSocket")) or 0) > 0
					local score = if carrying then (d * 0.22) else d
					if score < bestScore then
						bestScore = score
						bestZombie = z
						bestHum = zh
						bestRoot = aimPart
					end
				end
			end
		end
	end
	return bestZombie, bestHum, bestRoot
end

local function fireRotaryTurret(
	turretIndex: number,
	turretModel: Model,
	dmg: number,
	maxRange: number,
	tracerColor: Color3,
	creditPlayer: Player?
): boolean
	local bestZombie, bestHum, bestRoot = findBestAlienTarget(turretModel:GetPivot().Position, maxRange)
	if not bestZombie or not bestHum or not bestRoot then
		return false
	end

	local targetHit = bestRoot.Position + Vector3.new(0, 0.75, 0)
	local muzzleOrigin = ShelterState.fireTurretVisual(turretIndex, targetHit)
	local dist = (targetHit - muzzleOrigin).Magnitude

	-- Warm Ballistic Muzzle Flash at the recoiling barrel tip
	local muzzleStar = Instance.new("Part")
	muzzleStar.Name = "TurretMuzzleFlash"
	muzzleStar.Shape = Enum.PartType.Ball
	muzzleStar.Material = Enum.Material.Neon
	muzzleStar.Color = Color3.fromRGB(255, 236, 182)
	muzzleStar.Size = Vector3.new(0.70, 0.70, 0.70)
	muzzleStar.Position = muzzleOrigin
	muzzleStar.Anchored = true
	muzzleStar.CanCollide = false
	muzzleStar.CanQuery = false
	muzzleStar.CanTouch = false
	CollectionService:AddTag(muzzleStar, "RayExclude")
	muzzleStar.Parent = Workspace
	task.delay(0.07, function()
		muzzleStar:Destroy()
	end)

	local tracerLen = math.min(dist, 22.0)
	local tracerMid = targetHit - (targetHit - muzzleOrigin).Unit * (tracerLen * 0.5)
	local beam = Instance.new("Part")
	beam.Name = "BallisticTracer"
	beam.Size = Vector3.new(0.14, 0.14, tracerLen)
	beam.Material = Enum.Material.Neon
	beam.Color = tracerColor
	beam.Transparency = 0.15
	beam.Anchored = true
	beam.CanCollide = false
	beam.CanQuery = false
	beam.CanTouch = false
	beam.CFrame = CFrame.lookAt(tracerMid, targetHit)
	CollectionService:AddTag(beam, "RayExclude")
	beam.Parent = Workspace

	task.delay(0.08, function()
		beam:Destroy()
	end)

	local now = os.clock()
	if now - lastTurretAudioAt >= 0.14 then
		lastTurretAudioAt = now
		emit3DSpatialAudio(muzzleOrigin, Config.Audio.TurretPlasmaShot, 0.85, 1.32 + (turretIndex % 3) * 0.06, 155, 1.4)
	end

	if creditPlayer then
		bestZombie:SetAttribute("LastDamagerUserId", creditPlayer.UserId)
	end
	bestZombie:SetAttribute("LastDamageOrigin", muzzleOrigin)
	bestZombie:SetAttribute("LastBlastKill", false)
	bestHum:TakeDamage(dmg)
	return true
end

local function fireRailMortarShell(muzzlePos: Vector3, splashDmg: number, creditPlayer: Player?)
	local _, _, targetRoot = findBestAlienTarget(muzzlePos, 138)
	if not targetRoot then
		return false
	end
	local landPos = Vector3.new(targetRoot.Position.X, GROUND_Y + 0.5, targetRoot.Position.Z)

	emit3DSpatialAudio(muzzlePos, Config.Audio.DronePlasmaBolt, 1.15, 0.88, 175, 1.5)

	local shell = Instance.new("Part")
	shell.Name = "ArtilleryMortarShell"
	shell.Shape = Enum.PartType.Ball
	shell.Material = Enum.Material.Metal
	shell.Color = Color3.fromRGB(224, 148, 64)
	shell.Size = Vector3.new(0.95, 0.95, 0.95)
	shell.Position = muzzlePos
	shell.Anchored = true
	shell.CanCollide = false
	shell.CanQuery = false
	shell.CanTouch = false
	CollectionService:AddTag(shell, "RayExclude")
	shell.Parent = Workspace

	task.spawn(function()
		local dur = 0.52
		local elapsed = 0
		while elapsed < dur and shell.Parent do
			local dt = RunService.Heartbeat:Wait()
			elapsed += dt
			local a = math.clamp(elapsed / dur, 0, 1)
			local p = muzzlePos:Lerp(landPos, a) + Vector3.new(0, 4 * 9.5 * a * (1 - a), 0)
			shell.Position = p
		end
		shell.Position = landPos
		shell.Material = Enum.Material.Neon
		shell.Color = Color3.fromRGB(255, 162, 68)
		TweenService:Create(shell, TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(15, 15, 15),
			Transparency = 1,
		}):Play()
		task.delay(0.28, function()
			if shell.Parent then
				shell:Destroy()
			end
		end)

		local af = Workspace:FindFirstChild("Aliens")
		if af then
			for _, z in af:GetChildren() do
				if z:IsA("Model") and z:GetAttribute("TutorialTarget") ~= true then
					local zh = z:FindFirstChildOfClass("Humanoid")
					local zr = z:FindFirstChild("HumanoidRootPart") :: BasePart?
					if zh and zr and zh.Health > 0 then
						local reach = if z:GetAttribute("IsColossus") == true then 22.0 else 10.5
						local flatD = Vector3.new(zr.Position.X - landPos.X, 0, zr.Position.Z - landPos.Z).Magnitude
						if flatD <= reach then
							if creditPlayer then
								z:SetAttribute("LastDamagerUserId", creditPlayer.UserId)
							end
							z:SetAttribute("LastDamageOrigin", landPos)
							z:SetAttribute("LastBlastKill", true)
							zh:TakeDamage(splashDmg)
						end
					end
				end
			end
		end
	end)
	return true
end

RunService.Heartbeat:Connect(function(dt: number)
	local now = os.clock()
	updateSquadPods(now)
	updateLobbyBoothPads(now)

	local cityPlayers = getCityPlayers(false)
	if #cityPlayers == 0 then
		return
	end

	ShelterState.stepAnimations(dt)

	local lvls = ShelterState.getLevels()
	if lvls.TurretLevel > 0 then
		local dmg, interval, maxRange = Config.getTurretStats(lvls.TurretLevel, lvls.TechLevel)
		local tracerColor = if lvls.TurretLevel >= 15
			then Color3.fromRGB(255, 186, 82)
			else Color3.fromRGB(255, 214, 128)

		local activeTurrets = ShelterState.getTurretModels()
		for idx, tModel in activeTurrets do
			if tModel and tModel.Parent then
				local lastShot = lastTurretShots[idx] or 0
				if now - lastShot >= interval then
					if fireRotaryTurret(idx, tModel, dmg, maxRange, tracerColor, nil) then
						lastTurretShots[idx] = now
					else
						lastTurretShots[idx] = now - interval * 0.65
					end
				end
			end
		end
	end

	-- Twin Artillery Mortar & Patrolling Military Quad-Rotor Gunships
	if lvls.DroneLevel > 0 then
		local _, mortarDmg, mortarInterval, droneBoltDmg = Config.getDroneStats(lvls.DroneLevel, lvls.TechLevel)
		if now - lastMortarShot >= mortarInterval then
			local mPos = ShelterState.getMortarMuzzlePosition()
			if mPos and fireRailMortarShell(mPos, mortarDmg, nil) then
				lastMortarShot = now
			else
				lastMortarShot = now - mortarInterval * 0.7
			end
		end

		if now - lastDroneBoltTick >= 0.70 then
			lastDroneBoltTick = now
			local dronePositions = ShelterState.getOrbitDronePositions()
			for dIdx, dPos in dronePositions do
				local bz, bh, br = findBestAlienTarget(dPos, 90)
				if bz and bh and br then
					local hitP = br.Position + Vector3.new(0, 0.8, 0)
					local dist = (hitP - dPos).Magnitude
					local tracerLen = math.min(dist, 20.0)
					local tracerMid = hitP - (hitP - dPos).Unit * (tracerLen * 0.5)
					local bolt = Instance.new("Part")
					bolt.Name = "GunshipTracer"
					bolt.Size = Vector3.new(0.12, 0.12, tracerLen)
					bolt.Material = Enum.Material.Neon
					bolt.Color = Color3.fromRGB(255, 204, 112)
					bolt.Transparency = 0.18
					bolt.Anchored = true
					bolt.CanCollide = false
					bolt.CanQuery = false
					bolt.CanTouch = false
					bolt.CFrame = CFrame.lookAt(tracerMid, hitP)
					CollectionService:AddTag(bolt, "RayExclude")
					bolt.Parent = Workspace
					task.delay(0.08, function()
						bolt:Destroy()
					end)

					if dIdx == 1 and (now - lastDroneAudioAt >= 0.35) then
						lastDroneAudioAt = now
						emit3DSpatialAudio(dPos, Config.Audio.DronePlasmaBolt, 0.72, 1.25, 130, 1.1)
					end

					bz:SetAttribute("LastDamageOrigin", dPos)
					bh:TakeDamage(droneBoltDmg)
				end
			end
		end
	end

	if now - lastAuraTick >= 0.5 then
		lastAuraTick = now

		local playerHealPerSec, wallRegenPerSec, _ = Config.getCoreBonuses(lvls.CoreLevel)
		if wallRegenPerSec > 0 then
			ShelterState.passiveRegenWalls(wallRegenPerSec * 0.5)
		end

		local healTick = playerHealPerSec * 0.5
		for _, p in cityPlayers do
			local c = p.Character
			local h = c and c:FindFirstChildOfClass("Humanoid")
			local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
			if h and r and h.Health > 0 and h.Health < h.MaxHealth then
				local dx = math.abs(r.Position.X - BASE_X)
				local dz = math.abs(r.Position.Z - BASE_Z)
				if dx <= 25 and dz <= 25 then
					h.Health = math.min(h.MaxHealth, h.Health + healTick)
				end
			end
		end

		local aliensFolder = Workspace:FindFirstChild("Aliens")
		if aliensFolder then
			-- 360° Spike & Barbed-Wire Perimeter Trench
			if lvls.TrapLevel > 0 then
				local dps, slowMult, outerR = Config.getMoatStats(lvls.TrapLevel, lvls.TechLevel)
				local innerR = Config.Fortress.MoatInnerRadius - 1.5
				local tickDmg = math.max(1, math.floor(dps * 0.5 + 0.5))
				for _, z in aliensFolder:GetChildren() do
					if z:IsA("Model") and z:GetAttribute("TutorialTarget") ~= true then
						local zh = z:FindFirstChildOfClass("Humanoid")
						local zr = z:FindFirstChild("HumanoidRootPart") :: BasePart?
						if zh and zr and zh.Health > 0 then
							local chebyshev = math.max(math.abs(zr.Position.X - BASE_X), math.abs(zr.Position.Z - BASE_Z))
							if chebyshev >= innerR and chebyshev <= outerR then
								z:SetAttribute("SlowMult", slowMult)
								z:SetAttribute("SlowUntil", now + 0.9)
								zh:TakeDamage(tickDmg)
							end
						end
					end
				end
			end

			-- Steel Courtyard Security Gates slowing & damaging Crystal Thieves entering inner courtyard
			if lvls.ShieldLevel > 0 then
				local _, innerSlow, innerDps = Config.getShieldBonuses(lvls.ShieldLevel, lvls.TechLevel)
				local gateDmg = math.max(1, math.floor(innerDps * 0.5 + 0.5))
				for _, z in aliensFolder:GetChildren() do
					if z:IsA("Model") and z:GetAttribute("TutorialTarget") ~= true then
						local zh = z:FindFirstChildOfClass("Humanoid")
						local zr = z:FindFirstChild("HumanoidRootPart") :: BasePart?
						if zh and zr and zh.Health > 0 then
							local chebyshev = math.max(math.abs(zr.Position.X - BASE_X), math.abs(zr.Position.Z - BASE_Z))
							if chebyshev <= 12.2 then
								z:SetAttribute("SlowMult", innerSlow)
								z:SetAttribute("SlowUntil", now + 0.9)
								zh:TakeDamage(gateDmg)
							end
						end
					end
				end
			end
		end
	end
end)

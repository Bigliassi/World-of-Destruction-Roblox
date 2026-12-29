--!strict
-- All gameplay tuning for the core rebuild lives here, in one small table.

local Config = {}

Config.Alien = {
	MaxHealth = 70,
	WalkSpeed = 11, -- players walk at 16, so a player can always back away
	AttackRange = 5.5,
	AttackHitRange = 7, -- a swipe still lands if the player stepped slightly away mid-swing
	AttackDamage = 10,
	AttackWindup = 0.35,
	AttackCooldown = 1.4,
	AggroRange = 260,
	DirectChaseRange = 70, -- within this distance and with line of sight, skip pathfinding
	RepathInterval = 0.6,
	HitReactCooldown = 0.35,
	CorpseTime = 2.4,
	FadeTime = 0.8,
}

Config.Waves = {
	FirstWaveDelay = 6,
	BreakBetweenWaves = 8,
	BaseCount = 3,
	ExtraPerWave = 2,
	MaxAlive = 8,
	SpawnInterval = 1.2,
}

Config.Player = {
	RespawnTime = 4,
	TeamName = "Defenders",
}

-- Generated with the Roblox animation generator for the alien (stalking walk, idle, claw swipe, flinch, death).
-- Default Roblox R15 walk/idle are kept as fallbacks: Idle 507766388, Walk 507777826.
Config.Animations = {
	Idle = "rbxassetid://114765919487108",
	Walk = "rbxassetid://137093818603746",
	Attack = "rbxassetid://108622448826675",
	Hit = "rbxassetid://85674196797870",
	Death = "rbxassetid://118842336357426",
}

return Config

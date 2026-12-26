--!strict
-- AvatarCatalog.luau
-- Shared catalog of Free, Cash, and Robux character customization items, presets, and 3D procedural attachment builder.

local AvatarCatalog = {}

export type CurrencyType = "Free" | "Cash" | "Robux"
export type CategoryName = "Outfit" | "Headgear" | "BackAccessory" | "HeldGear" | "AuraTrail" | "SkinTone"

export type AvatarItem = {
	Id: string,
	Name: string,
	Category: CategoryName,
	Currency: CurrencyType,
	Price: number,
	ProductId: number?,
	Rarity: string,
	PrimaryColor: Color3,
	AccentColor: Color3,
	Description: string,
	PerkLabel: string?,
	CashMultiplierBonus: number?,
	XPMultiplierBonus: number?,
	SprintBonus: number?,
	ChaosBonus: number?,
	Style: string?,        -- Outfit: Armor (default) | Winter | Santa | Elf | HiVis | Uniform | Scrubs | DJ | Varsity
	                       -- Headgear: Cap | Beanie | Ushanka | FlatCap | PoliceCap | NurseCap | SantaHat | ElfHat | Headphones | Earmuffs
	SecondaryColor: Color3?,
	Hidden: boolean?,      -- runtime-only variants (NPC role recolors) never listed in the shop
}

export type AvatarLoadout = {
	Outfit: string,
	Headgear: string,
	BackAccessory: string,
	HeldGear: string,
	AuraTrail: string,
	SkinTone: string,
}

AvatarCatalog.Categories = {
	{ Id = "Presets", Label = "Presets" },
	{ Id = "Outfit", Label = "Outfits" },
	{ Id = "Headgear", Label = "Headgear" },
	{ Id = "BackAccessory", Label = "Backpacks" },
	{ Id = "HeldGear", Label = "Held Gear" },
	{ Id = "AuraTrail", Label = "Auras" },
	{ Id = "SkinTone", Label = "Skin Tone" },
}

AvatarCatalog.VIPAvatarMegaBundle = {
	Id = "VIPAvatarMegaBundle",
	Name = "VIP All-Access Robux Mega Bundle",
	Currency = "Robux",
	Price = 599,
	ProductId = 0, -- 0 triggers Studio/Sandbox instant unlock or replaces with live GamePass/Product ID
	Description = "Instantly unlocks ALL Robux & Cash outfits, crowns, jetpacks, wings, hammers, and supernova auras!",
}

AvatarCatalog.Items = {
	-- ================= OUTFITS =================
	-- Default: the player's own Roblox avatar. Style "Native" = ApplyLoadoutToCharacter leaves limb colours,
	-- shirts, pants and accessories exactly as Roblox loaded them (no recolour, no welded clothing).
	MyRobloxLook = {
		Id = "MyRobloxLook", Name = "My Roblox Look", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Native",
		PrimaryColor = Color3.fromRGB(96, 110, 134), AccentColor = Color3.fromRGB(56, 189, 248),
		Description = "Your own Roblox avatar, clothes and all. Equip any outfit below to suit up.",
	},
	StreetRookieHoodie = {
		Id = "StreetRookieHoodie", Name = "Street Rookie Hoodie", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(45, 55, 72), AccentColor = Color3.fromRGB(56, 189, 248),
		Description = "Classic urban streetwear hoodie built for everyday drifting and smashing.",
	},
	LeoCreatorJacket = {
		Id = "LeoCreatorJacket", Name = "Leo Creator Jacket", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Rare",
		PrimaryColor = Color3.fromRGB(220, 38, 38), AccentColor = Color3.fromRGB(250, 204, 21),
		Description = "Signature Leo varsity stunt jacket with gold trim and reinforced shoulders.",
	},
	DemolitionJumpsuit = {
		Id = "DemolitionJumpsuit", Name = "Demolition Jumpsuit", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(234, 88, 12), AccentColor = Color3.fromRGB(30, 41, 59),
		Description = "High-visibility heavy crew jumpsuit with reflective hazard striping.",
	},
	AsphaltBikerLeather = {
		Id = "AsphaltBikerLeather", Name = "Asphalt Biker Leather", Category = "Outfit",
		Currency = "Cash", Price = 1500, Rarity = "Uncommon",
		PrimaryColor = Color3.fromRGB(24, 24, 27), AccentColor = Color3.fromRGB(161, 161, 170),
		Description = "Studded midnight leather jacket with chrome shoulder plates.",
	},
	TacticalSWATSet = {
		Id = "TacticalSWATSet", Name = "Alien Hunter Tactical Set", Category = "Outfit",
		Currency = "Cash", Price = 4500, Rarity = "Rare",
		PrimaryColor = Color3.fromRGB(30, 58, 138), AccentColor = Color3.fromRGB(96, 165, 250),
		Description = "Heavy armored tactical vest and knee guards built for Alien Hunter defense squads.",
	},
	NeonCyberSuit = {
		Id = "NeonCyberSuit", Name = "Neon Cyber Suit", Category = "Outfit",
		Currency = "Cash", Price = 9000, Rarity = "Epic",
		PrimaryColor = Color3.fromRGB(17, 24, 39), AccentColor = Color3.fromRGB(34, 211, 238),
		Description = "Glowing synthwave exosuit lined with pulsing cyan circuit plates.",
	},
	InfernoStuntSuit = {
		Id = "InfernoStuntSuit", Name = "Inferno Stunt Suit", Category = "Outfit",
		Currency = "Robux", Price = 99, ProductId = 0, Rarity = "Epic",
		PrimaryColor = Color3.fromRGB(153, 27, 27), AccentColor = Color3.fromRGB(251, 146, 60),
		Description = "Blazing daredevil racing suit with molten neon chest plates.",
	},
	GoldenSovereignArmor = {
		Id = "GoldenSovereignArmor", Name = "Golden Sovereign Armor", Category = "Outfit",
		Currency = "Robux", Price = 249, ProductId = 0, Rarity = "Legendary",
		PrimaryColor = Color3.fromRGB(234, 179, 8), AccentColor = Color3.fromRGB(254, 240, 138),
		Description = "Solid 24K gold battle armor worn by Leo City royalty.",
		PerkLabel = "+10% CASH", CashMultiplierBonus = 0.10,
	},

	-- ================= WINTER LEO'S CITY DEFENDER & STREET OUTFITS (free, part-based clothing) =================
	KidPufferJacket = {
		Id = "KidPufferJacket", Name = "Kid Puffer Jacket", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Winter",
		PrimaryColor = Color3.fromRGB(56, 170, 250), AccentColor = Color3.fromRGB(255, 95, 130), SecondaryColor = Color3.fromRGB(40, 48, 78),
		Description = "Bright puffer jacket, pink scarf and snow boots for a snow-day in Leo's City.",
	},
	TeenStripeHoodie = {
		Id = "TeenStripeHoodie", Name = "Teen Stripe Hoodie", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Winter",
		PrimaryColor = Color3.fromRGB(88, 60, 160), AccentColor = Color3.fromRGB(250, 230, 90), SecondaryColor = Color3.fromRGB(30, 34, 46),
		Description = "Oversized purple hoodie, yellow scarf and ripped black jeans.",
	},
	AdultWoolCoat = {
		Id = "AdultWoolCoat", Name = "Downtown Wool Coat", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Winter",
		PrimaryColor = Color3.fromRGB(62, 58, 70), AccentColor = Color3.fromRGB(190, 40, 48), SecondaryColor = Color3.fromRGB(36, 40, 52),
		Description = "Long charcoal wool coat with a red scarf for Grand Avenue commutes.",
	},
	ElderlyCardigan = {
		Id = "ElderlyCardigan", Name = "Grandparent Cardigan", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Winter",
		PrimaryColor = Color3.fromRGB(128, 104, 84), AccentColor = Color3.fromRGB(205, 210, 220), SecondaryColor = Color3.fromRGB(70, 62, 60),
		Description = "Cozy knitted cardigan, grey scarf and sensible corduroy trousers.",
	},
	TouristParka = {
		Id = "TouristParka", Name = "Tourist Parka", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Winter",
		PrimaryColor = Color3.fromRGB(230, 90, 40), AccentColor = Color3.fromRGB(60, 200, 190), SecondaryColor = Color3.fromRGB(44, 50, 70),
		Description = "Orange expedition parka with a camera strap. First time in Leo's City!",
	},
	IronhavenPDUniform = {
		Id = "IronhavenPDUniform", Name = "Leo's City Defender Uniform", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Uncommon", Style = "Uniform",
		PrimaryColor = Color3.fromRGB(28, 36, 60), AccentColor = Color3.fromRGB(250, 204, 21), SecondaryColor = Color3.fromRGB(22, 26, 40),
		Description = "Navy Leo's City Defender jacket with a gold shield badge, duty belt and radio.",
	},
	NurseScrubs = {
		Id = "NurseScrubs", Name = "Leo's City Medic Scrubs", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Scrubs",
		PrimaryColor = Color3.fromRGB(60, 150, 170), AccentColor = Color3.fromRGB(245, 248, 252), SecondaryColor = Color3.fromRGB(48, 118, 140),
		Description = "Teal scrubs, white lab coat sleeves and a stethoscope.",
	},
	StudentVarsity = {
		Id = "StudentVarsity", Name = "Leo's City U Varsity", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Varsity",
		PrimaryColor = Color3.fromRGB(165, 38, 48), AccentColor = Color3.fromRGB(245, 240, 230), SecondaryColor = Color3.fromRGB(34, 42, 62),
		Description = "Crimson varsity jacket with cream sleeves and a campus backpack strap.",
	},
	ConstructionHiVis = {
		Id = "ConstructionHiVis", Name = "Site Crew Hi-Vis", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "HiVis",
		PrimaryColor = Color3.fromRGB(255, 140, 20), AccentColor = Color3.fromRGB(230, 240, 90), SecondaryColor = Color3.fromRGB(48, 52, 62),
		Description = "Orange hi-vis vest with reflective stripes, work gloves and steel-toe boots.",
	},
	SantaSuit = {
		Id = "SantaSuit", Name = "Santa Suit", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Rare", Style = "Santa",
		PrimaryColor = Color3.fromRGB(200, 28, 36), AccentColor = Color3.fromRGB(250, 250, 252), SecondaryColor = Color3.fromRGB(200, 28, 36),
		Description = "Classic red suit with white fur trim, black belt and gold buckle.",
	},
	ElfTunic = {
		Id = "ElfTunic", Name = "Workshop Elf Tunic", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Rare", Style = "Elf",
		PrimaryColor = Color3.fromRGB(40, 160, 70), AccentColor = Color3.fromRGB(220, 40, 50), SecondaryColor = Color3.fromRGB(190, 30, 40),
		Description = "Green tunic with red trim, candy-stripe leggings and curled boots.",
	},
	DJBomber = {
		Id = "DJBomber", Name = "Rooftop DJ Bomber", Category = "Outfit",
		Currency = "Free", Price = 0, Rarity = "Uncommon", Style = "DJ",
		PrimaryColor = Color3.fromRGB(24, 24, 32), AccentColor = Color3.fromRGB(255, 65, 220), SecondaryColor = Color3.fromRGB(30, 30, 40),
		Description = "Black bomber jacket with a glowing magenta equalizer chest print.",
	},

	-- ================= HEADGEAR =================
	None = {
		Id = "None", Name = "None", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(100, 116, 139), AccentColor = Color3.fromRGB(148, 163, 184),
		Description = "Clean default look with no extra accessory.",
	},
	NoneHeadgear = {
		Id = "NoneHeadgear", Name = "No Headgear", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(100, 116, 139), AccentColor = Color3.fromRGB(148, 163, 184),
		Description = "Clean hair/head look with no helmet or hat.",
	},
	StreetSnapback = {
		Id = "StreetSnapback", Name = "Street Snapback", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(220, 38, 38), AccentColor = Color3.fromRGB(255, 255, 255),
		Description = "Forward-facing Leo City flat-brim snapback cap.",
	},
	HardHatYellow = {
		Id = "HardHatYellow", Name = "Site Boss Hard Hat", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(250, 204, 21), AccentColor = Color3.fromRGB(30, 41, 59),
		Description = "OSHA-approved demolition crew hard hat.",
	},
	StuntCrashHelmet = {
		Id = "StuntCrashHelmet", Name = "Stunt Crash Helmet", Category = "Headgear",
		Currency = "Cash", Price = 1200, Rarity = "Uncommon",
		PrimaryColor = Color3.fromRGB(248, 250, 252), AccentColor = Color3.fromRGB(239, 68, 68),
		Description = "Full-face racing helmet with tinted visor stripe.",
	},
	PoliceChiefCap = {
		Id = "PoliceChiefCap", Name = "Defender Commander Cap", Category = "Headgear",
		Currency = "Cash", Price = 3000, Rarity = "Rare",
		PrimaryColor = Color3.fromRGB(30, 41, 59), AccentColor = Color3.fromRGB(250, 204, 21),
		Description = "Gold-badged commander peaked cap worn by Leo's City Defenders.",
	},
	NeonVisorHelm = {
		Id = "NeonVisorHelm", Name = "Neon Visor Helm", Category = "Headgear",
		Currency = "Cash", Price = 6500, Rarity = "Epic",
		PrimaryColor = Color3.fromRGB(15, 23, 42), AccentColor = Color3.fromRGB(56, 189, 248),
		Description = "Futuristic cyber helmet with a holographic LED visor.",
	},
	CyberKitsuneMask = {
		Id = "CyberKitsuneMask", Name = "Cyber Kitsune Mask", Category = "Headgear",
		Currency = "Robux", Price = 125, ProductId = 0, Rarity = "Epic",
		PrimaryColor = Color3.fromRGB(24, 24, 27), AccentColor = Color3.fromRGB(236, 72, 153),
		Description = "Neon-eared cybernetic fox mask with glowing magenta eyes.",
	},
	CrownOfDestruction = {
		Id = "CrownOfDestruction", Name = "Crown of Destruction", Category = "Headgear",
		Currency = "Robux", Price = 299, ProductId = 0, Rarity = "Legendary",
		PrimaryColor = Color3.fromRGB(250, 204, 21), AccentColor = Color3.fromRGB(239, 68, 68),
		Description = "Jeweled golden sovereign crown forged from wrecked supercars.",
		PerkLabel = "+10% XP", XPMultiplierBonus = 0.10,
	},

	WinterBeanie = {
		Id = "WinterBeanie", Name = "Pom-Pom Beanie", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Beanie",
		PrimaryColor = Color3.fromRGB(255, 95, 130), AccentColor = Color3.fromRGB(250, 250, 252),
		Description = "Knitted winter beanie with a fluffy white pom-pom.",
	},
	PurpleBeanie = {
		Id = "PurpleBeanie", Name = "Slouch Beanie", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Beanie",
		PrimaryColor = Color3.fromRGB(70, 48, 130), AccentColor = Color3.fromRGB(250, 230, 90),
		Description = "Slouchy knit beanie with a yellow pom.",
	},
	FlatCapTweed = {
		Id = "FlatCapTweed", Name = "Tweed Flat Cap", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "FlatCap",
		PrimaryColor = Color3.fromRGB(92, 78, 64), AccentColor = Color3.fromRGB(60, 50, 42),
		Description = "Old-school tweed flat cap.",
	},
	GreyEarmuffs = {
		Id = "GreyEarmuffs", Name = "Fuzzy Earmuffs", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Earmuffs",
		PrimaryColor = Color3.fromRGB(215, 220, 230), AccentColor = Color3.fromRGB(90, 96, 110),
		Description = "Warm fuzzy earmuffs for the Frostpeak Park wind.",
	},
	TouristUshanka = {
		Id = "TouristUshanka", Name = "Fur Ushanka", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Ushanka",
		PrimaryColor = Color3.fromRGB(96, 72, 54), AccentColor = Color3.fromRGB(226, 220, 210),
		Description = "Fur-lined trapper hat with ear flaps.",
	},
	IronhavenPatrolCap = {
		Id = "IronhavenPatrolCap", Name = "City Defender Cap", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "PoliceCap",
		PrimaryColor = Color3.fromRGB(28, 36, 60), AccentColor = Color3.fromRGB(250, 204, 21),
		Description = "Standard Leo's City Defender eight-point cap with gold shield.",
	},
	NurseCapWhite = {
		Id = "NurseCapWhite", Name = "Nurse Cap", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "NurseCap",
		PrimaryColor = Color3.fromRGB(248, 250, 252), AccentColor = Color3.fromRGB(220, 40, 50),
		Description = "Crisp white nurse cap with a red cross.",
	},
	SantaHat = {
		Id = "SantaHat", Name = "Santa Hat", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Rare", Style = "SantaHat",
		PrimaryColor = Color3.fromRGB(200, 28, 36), AccentColor = Color3.fromRGB(250, 250, 252),
		Description = "Red Santa hat with white fur brim and pom.",
	},
	ElfHat = {
		Id = "ElfHat", Name = "Elf Hat", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Rare", Style = "ElfHat",
		PrimaryColor = Color3.fromRGB(40, 160, 70), AccentColor = Color3.fromRGB(250, 204, 21),
		Description = "Pointy green elf hat with a golden bell.",
	},
	DJHeadphones = {
		Id = "DJHeadphones", Name = "DJ Headphones", Category = "Headgear",
		Currency = "Free", Price = 0, Rarity = "Uncommon", Style = "Headphones",
		PrimaryColor = Color3.fromRGB(24, 24, 32), AccentColor = Color3.fromRGB(255, 65, 220),
		Description = "Over-ear DJ headphones with glowing magenta cups.",
	},

	-- ================= BACK ACCESSORIES =================
	NoneBack = {
		Id = "NoneBack", Name = "No Back Gear", Category = "BackAccessory",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(100, 116, 139), AccentColor = Color3.fromRGB(148, 163, 184),
		Description = "No backpack or wings equipped.",
	},
	WreckingToolPack = {
		Id = "WreckingToolPack", Name = "Wrecking Tool Pack", Category = "BackAccessory",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(71, 85, 105), AccentColor = Color3.fromRGB(249, 115, 22),
		Description = "Utility rig stocked with prybars, flares, and repair cells.",
	},
	BoomboxSpeaker = {
		Id = "BoomboxSpeaker", Name = "Street Bass Boombox", Category = "BackAccessory",
		Currency = "Cash", Price = 2500, Rarity = "Rare",
		PrimaryColor = Color3.fromRGB(30, 41, 59), AccentColor = Color3.fromRGB(34, 211, 238),
		Description = "Dual-subwoofer shoulder boombox with neon equalizer bars.",
	},
	GoldBullionDuffel = {
		Id = "GoldBullionDuffel", Name = "Gold Bullion Duffel", Category = "BackAccessory",
		Currency = "Cash", Price = 5500, Rarity = "Epic",
		PrimaryColor = Color3.fromRGB(20, 83, 45), AccentColor = Color3.fromRGB(250, 204, 21),
		Description = "Armored supply duffel bag overflowing with solid gold bars.",
	},
	NitroThrusterJetpack = {
		Id = "NitroThrusterJetpack", Name = "Nitro Thruster Jetpack", Category = "BackAccessory",
		Currency = "Robux", Price = 175, ProductId = 0, Rarity = "Legendary",
		PrimaryColor = Color3.fromRGB(30, 41, 59), AccentColor = Color3.fromRGB(249, 115, 22),
		Description = "Twin-turbine nitro booster pack with live exhaust flames.",
		PerkLabel = "+15% SPEED", SprintBonus = 0.15,
	},
	ArchangelChaosWings = {
		Id = "ArchangelChaosWings", Name = "Archangel Chaos Wings", Category = "BackAccessory",
		Currency = "Robux", Price = 349, ProductId = 0, Rarity = "Legendary",
		PrimaryColor = Color3.fromRGB(250, 204, 21), AccentColor = Color3.fromRGB(56, 189, 248),
		Description = "Massive articulated cyber-feathered wings that radiate light.",
	},

	HolidayShoppingBags = {
		Id = "HolidayShoppingBags", Name = "Holiday Shopping Bags", Category = "BackAccessory",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Bags",
		PrimaryColor = Color3.fromRGB(225, 38, 48), AccentColor = Color3.fromRGB(245, 195, 45),
		Description = "Red and gold Grand Avenue gift bags carried in both hands.",
	},
	SchoolBackpack = {
		Id = "SchoolBackpack", Name = "School Backpack", Category = "BackAccessory",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Backpack",
		PrimaryColor = Color3.fromRGB(255, 165, 35), AccentColor = Color3.fromRGB(56, 170, 250),
		Description = "Bright orange school backpack with blue zips.",
	},
	CampusBackpack = {
		Id = "CampusBackpack", Name = "Campus Backpack", Category = "BackAccessory",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Backpack",
		PrimaryColor = Color3.fromRGB(35, 45, 70), AccentColor = Color3.fromRGB(165, 38, 48),
		Description = "Navy campus backpack with crimson trim.",
	},
	SantaGiftSack = {
		Id = "SantaGiftSack", Name = "Santa Gift Sack", Category = "BackAccessory",
		Currency = "Free", Price = 0, Rarity = "Rare", Style = "Sack",
		PrimaryColor = Color3.fromRGB(120, 60, 30), AccentColor = Color3.fromRGB(250, 204, 21),
		Description = "Bulging brown gift sack slung over the shoulder.",
	},

	-- ================= HELD GEAR =================
	NoneHeld = {
		Id = "NoneHeld", Name = "Empty Hands", Category = "HeldGear",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(100, 116, 139), AccentColor = Color3.fromRGB(148, 163, 184),
		Description = "Keep hands free.",
	},
	NeonWrench = {
		Id = "NeonWrench", Name = "Neon Mechanic Wrench", Category = "HeldGear",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(148, 163, 184), AccentColor = Color3.fromRGB(56, 189, 248),
		Description = "Heavy torque wrench for tuning rides or bashing crates.",
	},
	DemolitionSledge = {
		Id = "DemolitionSledge", Name = "Demolition Sledge", Category = "HeldGear",
		Currency = "Cash", Price = 2000, Rarity = "Rare",
		PrimaryColor = Color3.fromRGB(51, 65, 85), AccentColor = Color3.fromRGB(239, 68, 68),
		Description = "Reinforced steel sledgehammer built for concrete barriers.",
	},
	PlasmaFlareTorch = {
		Id = "PlasmaFlareTorch", Name = "Plasma Flare Blade", Category = "HeldGear",
		Currency = "Cash", Price = 4000, Rarity = "Epic",
		PrimaryColor = Color3.fromRGB(15, 23, 42), AccentColor = Color3.fromRGB(168, 85, 247),
		Description = "Superheated plasma cutter that leaves violet light streaks.",
	},
	GoldenWreckingHammer = {
		Id = "GoldenWreckingHammer", Name = "Golden Wrecking Hammer", Category = "HeldGear",
		Currency = "Robux", Price = 149, ProductId = 0, Rarity = "Legendary",
		PrimaryColor = Color3.fromRGB(234, 179, 8), AccentColor = Color3.fromRGB(254, 240, 138),
		Description = "Colossal solid-gold warhammer of the Destruction King.",
	},

	WalkingCane = {
		Id = "WalkingCane", Name = "Wooden Walking Cane", Category = "HeldGear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Cane",
		PrimaryColor = Color3.fromRGB(115, 72, 38), AccentColor = Color3.fromRGB(215, 175, 65),
		Description = "Polished wooden cane with a brass handle.",
	},
	HotCoffeeCup = {
		Id = "HotCoffeeCup", Name = "Metro Coffee Cup", Category = "HeldGear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Coffee",
		PrimaryColor = Color3.fromRGB(245, 248, 252), AccentColor = Color3.fromRGB(40, 90, 200),
		Description = "Classic blue-and-white deli coffee cup. Steaming hot.",
	},
	TouristCamera = {
		Id = "TouristCamera", Name = "Tourist Camera", Category = "HeldGear",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Camera",
		PrimaryColor = Color3.fromRGB(30, 32, 40), AccentColor = Color3.fromRGB(200, 205, 215),
		Description = "Point-and-shoot camera for skyline selfies.",
	},

	-- ================= AURA TRAILS =================
	NoneAura = {
		Id = "NoneAura", Name = "No Aura", Category = "AuraTrail",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(100, 116, 139), AccentColor = Color3.fromRGB(148, 163, 184),
		Description = "Standard character appearance with no particle aura.",
	},
	TireSmokeTrail = {
		Id = "TireSmokeTrail", Name = "Burnout Drift Smoke", Category = "AuraTrail",
		Currency = "Cash", Price = 1800, Rarity = "Uncommon",
		PrimaryColor = Color3.fromRGB(203, 213, 225), AccentColor = Color3.fromRGB(249, 115, 22),
		Description = "Billowing burnout smoke and hot road embers at your feet.",
	},
	NeonVoltTrail = {
		Id = "NeonVoltTrail", Name = "Neon Volt Lightning", Category = "AuraTrail",
		Currency = "Cash", Price = 4800, Rarity = "Epic",
		PrimaryColor = Color3.fromRGB(34, 211, 238), AccentColor = Color3.fromRGB(168, 85, 247),
		Description = "Crackling high-voltage electric arcs surging around your body.",
	},
	CashShowerAura = {
		Id = "CashShowerAura", Name = "Tycoon Cash Shower", Category = "AuraTrail",
		Currency = "Robux", Price = 199, ProductId = 0, Rarity = "Epic",
		PrimaryColor = Color3.fromRGB(34, 197, 94), AccentColor = Color3.fromRGB(250, 204, 21),
		Description = "Swirling vortex of green bills and golden sparkles.",
	},
	SupernovaChaosAura = {
		Id = "SupernovaChaosAura", Name = "Supernova Chaos Aura", Category = "AuraTrail",
		Currency = "Robux", Price = 299, ProductId = 0, Rarity = "Legendary",
		PrimaryColor = Color3.fromRGB(249, 115, 22), AccentColor = Color3.fromRGB(250, 204, 21),
		Description = "Blazing solar flares and rising plasma rings.",
		PerkLabel = "+15% CHAOS", ChaosBonus = 0.15,
	},

	-- ================= SKIN TONES =================
	-- Default: keep the player's own Roblox body colours (Style "Native" = no head/hand recolour)
	SkinNative = {
		Id = "SkinNative", Name = "My Skin", Category = "SkinTone",
		Currency = "Free", Price = 0, Rarity = "Common", Style = "Native",
		PrimaryColor = Color3.fromRGB(217, 160, 115), AccentColor = Color3.fromRGB(217, 160, 115),
		Description = "Your own Roblox skin tone.",
	},
	SkinWarmTan = {
		Id = "SkinWarmTan", Name = "Warm Tan", Category = "SkinTone",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(217, 160, 115), AccentColor = Color3.fromRGB(217, 160, 115),
		Description = "Warm sun-kissed tone.",
	},
	SkinLightPeach = {
		Id = "SkinLightPeach", Name = "Light Peach", Category = "SkinTone",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(245, 205, 174), AccentColor = Color3.fromRGB(245, 205, 174),
		Description = "Light classic tone.",
	},
	SkinGoldenOlive = {
		Id = "SkinGoldenOlive", Name = "Golden Olive", Category = "SkinTone",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(198, 134, 66), AccentColor = Color3.fromRGB(198, 134, 66),
		Description = "Golden Mediterranean tone.",
	},
	SkinDeepBronze = {
		Id = "SkinDeepBronze", Name = "Deep Bronze", Category = "SkinTone",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(141, 85, 36), AccentColor = Color3.fromRGB(141, 85, 36),
		Description = "Rich deep bronze tone.",
	},
	SkinRichEbony = {
		Id = "SkinRichEbony", Name = "Rich Ebony", Category = "SkinTone",
		Currency = "Free", Price = 0, Rarity = "Common",
		PrimaryColor = Color3.fromRGB(78, 46, 28), AccentColor = Color3.fromRGB(78, 46, 28),
		Description = "Deep espresso tone.",
	},
	SkinRobotChrome = {
		Id = "SkinRobotChrome", Name = "Cyber Chrome", Category = "SkinTone",
		Currency = "Free", Price = 0, Rarity = "Rare",
		PrimaryColor = Color3.fromRGB(148, 163, 184), AccentColor = Color3.fromRGB(56, 189, 248),
		Description = "Synthetic metallic android chassis finish.",
	},
}

AvatarCatalog.Presets = {
	{
		Id = "LeoStar", Name = "Leo Star", Badge = "FREE STARTER",
		Loadout = {
			Outfit = "LeoCreatorJacket", Headgear = "StreetSnapback", BackAccessory = "WreckingToolPack",
			HeldGear = "NeonWrench", AuraTrail = "NoneAura", SkinTone = "SkinWarmTan",
		},
	},
	{
		Id = "StreetDrifter", Name = "Street Drifter", Badge = "STREET",
		Loadout = {
			Outfit = "AsphaltBikerLeather", Headgear = "StuntCrashHelmet", BackAccessory = "BoomboxSpeaker",
			HeldGear = "NeonWrench", AuraTrail = "TireSmokeTrail", SkinTone = "SkinLightPeach",
		},
	},
	{
		Id = "DemoMechanic", Name = "Demo Mechanic", Badge = "FREE CREW",
		Loadout = {
			Outfit = "DemolitionJumpsuit", Headgear = "HardHatYellow", BackAccessory = "WreckingToolPack",
			HeldGear = "NeonWrench", AuraTrail = "NoneAura", SkinTone = "SkinDeepBronze",
		},
	},
	{
		Id = "CyberRacer", Name = "Alien Hunter", Badge = "ALIEN HUNTER",
		Loadout = {
			Outfit = "NeonCyberSuit", Headgear = "NeonVisorHelm", BackAccessory = "BoomboxSpeaker",
			HeldGear = "PlasmaFlareTorch", AuraTrail = "NeonVoltTrail", SkinTone = "SkinRobotChrome",
		},
	},
	{
		Id = "GoldenVIP", Name = "Golden VIP", Badge = "ROBUX VIP",
		Loadout = {
			Outfit = "GoldenSovereignArmor", Headgear = "CrownOfDestruction", BackAccessory = "ArchangelChaosWings",
			HeldGear = "GoldenWreckingHammer", AuraTrail = "CashShowerAura", SkinTone = "SkinGoldenOlive",
		},
	},
	{
		Id = "InfernoKing", Name = "Inferno King", Badge = "ROBUX BOSS",
		Loadout = {
			Outfit = "InfernoStuntSuit", Headgear = "CyberKitsuneMask", BackAccessory = "NitroThrusterJetpack",
			HeldGear = "GoldenWreckingHammer", AuraTrail = "SupernovaChaosAura", SkinTone = "SkinWarmTan",
		},
	},
	-- ===== 12 FREE LEO'S CITY DEFENDER & CITIZEN PRESETS (all part-based clothing, visibly distinct) =====
	{
		Id = "SnowDayKid", Name = "Snow Day Kid", Badge = "FREE KID",
		Loadout = { Outfit = "KidPufferJacket", Headgear = "WinterBeanie", BackAccessory = "SchoolBackpack", HeldGear = "NoneHeld", AuraTrail = "NoneAura", SkinTone = "SkinLightPeach" },
	},
	{
		Id = "MetroTeen", Name = "Metro Teen", Badge = "FREE TEEN",
		Loadout = { Outfit = "TeenStripeHoodie", Headgear = "PurpleBeanie", BackAccessory = "NoneBack", HeldGear = "HotCoffeeCup", AuraTrail = "NoneAura", SkinTone = "SkinDeepBronze" },
	},
	{
		Id = "MidtownCommuter", Name = "Midtown Commuter", Badge = "FREE ADULT",
		Loadout = { Outfit = "AdultWoolCoat", Headgear = "GreyEarmuffs", BackAccessory = "NoneBack", HeldGear = "HotCoffeeCup", AuraTrail = "NoneAura", SkinTone = "SkinGoldenOlive" },
	},
	{
		Id = "UpperWestElder", Name = "Upper West Elder", Badge = "FREE ELDERLY",
		Loadout = { Outfit = "ElderlyCardigan", Headgear = "FlatCapTweed", BackAccessory = "NoneBack", HeldGear = "WalkingCane", AuraTrail = "NoneAura", SkinTone = "SkinWarmTan" },
	},
	{
		Id = "NeonPlazaTourist", Name = "Neon Plaza Tourist", Badge = "FREE TOURIST",
		Loadout = { Outfit = "TouristParka", Headgear = "TouristUshanka", BackAccessory = "HolidayShoppingBags", HeldGear = "TouristCamera", AuraTrail = "NoneAura", SkinTone = "SkinLightPeach" },
	},
	{
		Id = "IronhavenPDOfficer", Name = "Leo's City Defender", Badge = "DEFENDER",
		Loadout = { Outfit = "IronhavenPDUniform", Headgear = "IronhavenPatrolCap", BackAccessory = "NoneBack", HeldGear = "NoneHeld", AuraTrail = "NoneAura", SkinTone = "SkinRichEbony" },
	},
	{
		Id = "ERNurse", Name = "ER Nurse", Badge = "FREE NURSE",
		Loadout = { Outfit = "NurseScrubs", Headgear = "NurseCapWhite", BackAccessory = "NoneBack", HeldGear = "NoneHeld", AuraTrail = "NoneAura", SkinTone = "SkinWarmTan" },
	},
	{
		Id = "IronhavenUStudent", Name = "Leo's City U Student", Badge = "FREE STUDENT",
		Loadout = { Outfit = "StudentVarsity", Headgear = "NoneHeadgear", BackAccessory = "CampusBackpack", HeldGear = "HotCoffeeCup", AuraTrail = "NoneAura", SkinTone = "SkinGoldenOlive" },
	},
	{
		Id = "SiteCrewWorker", Name = "Site Crew Worker", Badge = "FREE BUILDER",
		Loadout = { Outfit = "ConstructionHiVis", Headgear = "HardHatYellow", BackAccessory = "WreckingToolPack", HeldGear = "NeonWrench", AuraTrail = "NoneAura", SkinTone = "SkinDeepBronze" },
	},
	{
		Id = "GrandAveSanta", Name = "Grand Ave Santa", Badge = "FREE HOLIDAY",
		Loadout = { Outfit = "SantaSuit", Headgear = "SantaHat", BackAccessory = "SantaGiftSack", HeldGear = "NoneHeld", AuraTrail = "NoneAura", SkinTone = "SkinLightPeach" },
	},
	{
		Id = "WorkshopElf", Name = "Workshop Elf", Badge = "FREE HOLIDAY",
		Loadout = { Outfit = "ElfTunic", Headgear = "ElfHat", BackAccessory = "HolidayShoppingBags", HeldGear = "NoneHeld", AuraTrail = "NoneAura", SkinTone = "SkinLightPeach" },
	},
	{
		Id = "RooftopDJ", Name = "Rooftop DJ", Badge = "FREE DJ",
		Loadout = { Outfit = "DJBomber", Headgear = "DJHeadphones", BackAccessory = "BoomboxSpeaker", HeldGear = "NoneHeld", AuraTrail = "NoneAura", SkinTone = "SkinRichEbony" },
	},
}

-- New players keep their own Roblox avatar (clothes, body colours, hats) clean by default -- no forced bulky
-- neon tool pack or wrench clipping through native outfits unless explicitly equipped in the Avatar Shop.
function AvatarCatalog.GetDefaultLoadout(): AvatarLoadout
	return {
		Outfit = "MyRobloxLook",
		Headgear = "NoneHeadgear",
		BackAccessory = "NoneBack",
		HeldGear = "NoneHeld",
		AuraTrail = "NoneAura",
		SkinTone = "SkinNative",
	}
end

-- True when the loadout asks us to leave the character's own look alone for that slot
function AvatarCatalog.IsNativeItem(itemId: string?): boolean
	local item = if itemId then AvatarCatalog.Items[itemId] else nil
	return item ~= nil and item.Style == "Native"
end

function AvatarCatalog.GetItemsByCategory(category: string): { AvatarItem }
	local list = {}
	for _, item in pairs(AvatarCatalog.Items) do
		if item.Category == category and not item.Hidden then
			table.insert(list, item)
		end
	end
	table.sort(list, function(a, b)
		local order = { Free = 1, Cash = 2, Robux = 3 }
		if order[a.Currency] ~= order[b.Currency] then
			return order[a.Currency] < order[b.Currency]
		end
		if a.Price ~= b.Price then
			return a.Price < b.Price
		end
		return a.Name < b.Name
	end)
	return list
end

function AvatarCatalog.ComputePerks(loadout: AvatarLoadout)
	local cashMult = 1.0
	local xpMult = 1.0
	local sprintMult = 1.0
	local chaosMult = 1.0
	for _, itemId in pairs(loadout :: any) do
		local item = AvatarCatalog.Items[itemId]
		if item then
			cashMult += (item.CashMultiplierBonus or 0)
			xpMult += (item.XPMultiplierBonus or 0)
			sprintMult += (item.SprintBonus or 0)
			chaosMult += (item.ChaosBonus or 0)
		end
	end
	return {
		CashMult = cashMult,
		XPMult = xpMult,
		SprintMult = sprintMult,
		ChaosMult = chaosMult,
	}
end

local function applyShapeOrEllipsoid(part: Part, size: Vector3, shape: Enum.PartType?)
	if not shape then
		return
	end
	if shape == Enum.PartType.Ball and (math.abs(size.X - size.Y) > 0.001 or math.abs(size.Y - size.Z) > 0.001) then
		-- Roblox PartType.Ball forces a uniform sphere of min(X, Y, Z); Block + SpecialMesh(Sphere) renders true ellipsoids
		part.Shape = Enum.PartType.Block
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = part
	else
		part.Shape = shape
	end
end

local function weldPart(
	parent: Instance,
	target: BasePart,
	name: string,
	size: Vector3,
	color: Color3,
	mat: Enum.Material,
	offset: CFrame,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = mat
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = false
	p.Massless = true
	p.Anchored = false
	applyShapeOrEllipsoid(p, size, shape)
	p.CFrame = target.CFrame * offset
	p:SetAttribute("AvatarCustomAccessory", true)
	p.Parent = parent
	-- Classic Weld (C0 = offset in the target's space) so the piece follows animated limbs rigidly
	local w = Instance.new("Weld")
	w.Name = name .. "_Weld"
	w.Part0 = target
	w.Part1 = p
	w.C0 = offset
	w.C1 = CFrame.identity
	w.Parent = p
	return p
end

-- Part-based winter street clothing (jackets, scarves, belts, boots, gloves) used by the free citizen outfits.
local function buildStreetClothing(
	folder: Folder,
	outfitItem: AvatarItem,
	torso: BasePart?,
	leftArm: BasePart?,
	rightArm: BasePart?,
	leftLeg: BasePart?,
	rightLeg: BasePart?,
	skinColor: Color3
)
	local style = outfitItem.Style or "Winter"
	local primary = outfitItem.PrimaryColor
	local accent = outfitItem.AccentColor
	local secondary = outfitItem.SecondaryColor or primary:Lerp(Color3.fromRGB(20, 24, 32), 0.35)
	local clothMat = Enum.Material.Fabric

	if torso then
		local tw = math.clamp(torso.Size.X, 1.6, 2.1)
		local th = math.clamp(torso.Size.Y, 1.4, 2.0)
		local td = math.clamp(torso.Size.Z, 0.85, 1.15)

		-- Jacket shell (front/back/side panels slightly proud of the torso so it reads as a coat)
		weldPart(folder, torso, "JacketFront", Vector3.new(tw * 1.02, th * 0.96, 0.14), primary, clothMat, CFrame.new(0, 0, -(td * 0.5 + 0.05)))
		weldPart(folder, torso, "JacketBack", Vector3.new(tw * 1.02, th * 0.96, 0.14), primary, clothMat, CFrame.new(0, 0, (td * 0.5 + 0.05)))
		for _, sx in ipairs({ -1, 1 }) do
			weldPart(folder, torso, if sx < 0 then "JacketSideL" else "JacketSideR", Vector3.new(0.12, th * 0.96, td * 1.08), primary, clothMat, CFrame.new(sx * (tw * 0.5 + 0.04), 0, 0))
		end
		-- Zip / button placket
		weldPart(folder, torso, "JacketZipper", Vector3.new(0.1, th * 0.9, 0.06), secondary, Enum.Material.SmoothPlastic, CFrame.new(0, 0, -(td * 0.5 + 0.13)))

		if style == "Winter" or style == "Varsity" or style == "DJ" or style == "Elf" then
			-- Chunky scarf wrapped around the neck with a hanging tail
			weldPart(folder, torso, "WinterScarf", Vector3.new(tw * 0.9, 0.3, td * 1.3), accent, clothMat, CFrame.new(0, th * 0.5 - 0.02, 0))
			weldPart(folder, torso, "WinterScarfTail", Vector3.new(0.4, th * 0.6, 0.14), accent, clothMat, CFrame.new(-tw * 0.22, th * 0.14, -(td * 0.5 + 0.2)))
		end
		if style == "Winter" then
			-- Fold-over collar + hood bump
			weldPart(folder, torso, "JacketCollar", Vector3.new(tw * 0.8, 0.22, td * 1.1), secondary, clothMat, CFrame.new(0, th * 0.42, td * 0.1))
			weldPart(folder, torso, "JacketHemBand", Vector3.new(tw * 1.06, 0.16, td * 1.12), secondary, clothMat, CFrame.new(0, -th * 0.46, 0))
		elseif style == "Santa" then
			weldPart(folder, torso, "SantaFurHem", Vector3.new(tw * 1.08, 0.22, td * 1.14), accent, clothMat, CFrame.new(0, -th * 0.46, 0))
			weldPart(folder, torso, "SantaFurCollar", Vector3.new(tw * 0.9, 0.24, td * 1.12), accent, clothMat, CFrame.new(0, th * 0.44, 0))
			weldPart(folder, torso, "SantaBelt", Vector3.new(tw * 1.1, 0.24, td * 1.16), Color3.fromRGB(16, 16, 20), Enum.Material.SmoothPlastic, CFrame.new(0, -th * 0.22, 0))
			weldPart(folder, torso, "SantaBuckle", Vector3.new(0.4, 0.34, 0.1), Color3.fromRGB(250, 204, 21), Enum.Material.Metal, CFrame.new(0, -th * 0.22, -(td * 0.5 + 0.12)))
		elseif style == "Elf" then
			weldPart(folder, torso, "ElfBelt", Vector3.new(tw * 1.1, 0.2, td * 1.16), Color3.fromRGB(16, 16, 20), Enum.Material.SmoothPlastic, CFrame.new(0, -th * 0.3, 0))
			weldPart(folder, torso, "ElfBuckle", Vector3.new(0.34, 0.3, 0.1), Color3.fromRGB(250, 204, 21), Enum.Material.Metal, CFrame.new(0, -th * 0.3, -(td * 0.5 + 0.12)))
			weldPart(folder, torso, "ElfCollar", Vector3.new(tw * 0.9, 0.2, td * 1.12), secondary, clothMat, CFrame.new(0, th * 0.44, 0))
		elseif style == "HiVis" then
			for _, sy in ipairs({ 0.18, -0.12 }) do
				weldPart(folder, torso, "HiVisStripe", Vector3.new(tw * 1.08, 0.14, td * 1.14), accent, Enum.Material.Neon, CFrame.new(0, th * sy, 0))
			end
			weldPart(folder, torso, "ToolBelt", Vector3.new(tw * 1.1, 0.22, td * 1.16), Color3.fromRGB(60, 50, 40), Enum.Material.SmoothPlastic, CFrame.new(0, -th * 0.44, 0))
		elseif style == "Uniform" then
			weldPart(folder, torso, "DutyBelt", Vector3.new(tw * 1.1, 0.24, td * 1.16), Color3.fromRGB(16, 16, 20), Enum.Material.SmoothPlastic, CFrame.new(0, -th * 0.42, 0))
			weldPart(folder, torso, "BadgeShield", Vector3.new(0.26, 0.3, 0.08), accent, Enum.Material.Metal, CFrame.new(-tw * 0.22, th * 0.2, -(td * 0.5 + 0.14)))
			weldPart(folder, torso, "RadioMic", Vector3.new(0.18, 0.26, 0.14), Color3.fromRGB(30, 32, 40), Enum.Material.SmoothPlastic, CFrame.new(tw * 0.26, th * 0.3, -(td * 0.5 + 0.14)))
			weldPart(folder, torso, "UniformTie", Vector3.new(0.16, th * 0.5, 0.06), Color3.fromRGB(14, 16, 24), clothMat, CFrame.new(0, th * 0.1, -(td * 0.5 + 0.13)))
		elseif style == "Scrubs" then
			weldPart(folder, torso, "Stethoscope", Vector3.new(tw * 0.7, 0.1, 0.1), Color3.fromRGB(40, 44, 54), Enum.Material.Metal, CFrame.new(0, th * 0.42, -(td * 0.5 + 0.08)))
			weldPart(folder, torso, "StethoscopeHead", Vector3.new(0.3, 0.3, 0.1), Color3.fromRGB(200, 205, 215), Enum.Material.Metal, CFrame.new(tw * 0.2, -th * 0.05, -(td * 0.5 + 0.14)))
			weldPart(folder, torso, "IDBadge", Vector3.new(0.3, 0.36, 0.06), accent, Enum.Material.SmoothPlastic, CFrame.new(-tw * 0.26, th * 0.12, -(td * 0.5 + 0.14)))
		elseif style == "Varsity" then
			weldPart(folder, torso, "VarsityLetter", Vector3.new(0.5, 0.55, 0.06), accent, Enum.Material.SmoothPlastic, CFrame.new(-tw * 0.22, th * 0.12, -(td * 0.5 + 0.14)))
			weldPart(folder, torso, "VarsityHem", Vector3.new(tw * 1.06, 0.18, td * 1.12), accent, clothMat, CFrame.new(0, -th * 0.46, 0))
		elseif style == "DJ" then
			weldPart(folder, torso, "EqualizerPrint", Vector3.new(tw * 0.6, 0.12, 0.06), accent, Enum.Material.Neon, CFrame.new(0, th * 0.05, -(td * 0.5 + 0.14)))
			weldPart(folder, torso, "EqualizerPrint2", Vector3.new(tw * 0.42, 0.12, 0.06), accent, Enum.Material.Neon, CFrame.new(0, th * 0.22, -(td * 0.5 + 0.14)))
			weldPart(folder, torso, "EqualizerPrint3", Vector3.new(tw * 0.3, 0.12, 0.06), accent, Enum.Material.Neon, CFrame.new(0, -th * 0.12, -(td * 0.5 + 0.14)))
			weldPart(folder, torso, "BomberHem", Vector3.new(tw * 1.06, 0.18, td * 1.12), secondary, clothMat, CFrame.new(0, -th * 0.46, 0))
		end
	end

	-- Sleeves cuffs + gloves (hands stay skin for scrubs/varsity, gloves otherwise)
	local gloveColor = if style == "Santa" or style == "Elf" then Color3.fromRGB(250, 250, 252) elseif style == "HiVis" then Color3.fromRGB(230, 200, 90) else secondary
	for _, armPart in ipairs({ leftArm, rightArm }) do
		if armPart then
			local sleeveColor = if style == "Varsity" then outfitItem.AccentColor else primary
			weldPart(folder, armPart, "SleeveShell", Vector3.new(armPart.Size.X + 0.12, armPart.Size.Y * 0.9, armPart.Size.Z + 0.12), sleeveColor, clothMat, CFrame.new(0, 0, 0))
			weldPart(folder, armPart, "SleeveCuff", Vector3.new(armPart.Size.X + 0.16, 0.2, armPart.Size.Z + 0.16), if style == "Santa" then outfitItem.AccentColor else secondary, clothMat, CFrame.new(0, -armPart.Size.Y * 0.42, 0))
			if style ~= "Scrubs" and style ~= "Varsity" then
				weldPart(folder, armPart, "WinterGlove", Vector3.new(armPart.Size.X + 0.1, 0.34, armPart.Size.Z + 0.1), gloveColor, clothMat, CFrame.new(0, -armPart.Size.Y * 0.5 - 0.1, 0))
			end
		end
	end

	-- Winter boots on the lower legs
	local bootColor = if style == "Elf" then outfitItem.AccentColor elseif style == "HiVis" then Color3.fromRGB(90, 66, 40) else Color3.fromRGB(28, 26, 30)
	for _, legPart in ipairs({ leftLeg, rightLeg }) do
		if legPart then
			weldPart(folder, legPart, "WinterBoot", Vector3.new(legPart.Size.X + 0.14, legPart.Size.Y * 0.55, legPart.Size.Z + 0.16), bootColor, if style == "HiVis" then Enum.Material.SmoothPlastic else clothMat, CFrame.new(0, -legPart.Size.Y * 0.2, 0))
			weldPart(folder, legPart, "BootCuff", Vector3.new(legPart.Size.X + 0.18, 0.16, legPart.Size.Z + 0.2), if style == "Santa" or style == "Elf" then Color3.fromRGB(250, 250, 252) else secondary, clothMat, CFrame.new(0, legPart.Size.Y * 0.08, 0))
		end
	end
	local _ = skinColor
end

function AvatarCatalog.ApplyLoadoutToCharacter(
	character: Model,
	loadout: AvatarLoadout,
	itemOverrides: { [string]: AvatarItem }?
)
	if not character then return end
	local oldFolder = character:FindFirstChild("WODAvatarAttachments")
	if oldFolder then
		oldFolder:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "WODAvatarAttachments"
	folder.Parent = character

	local function resolveItem(id: string?): AvatarItem?
		if not id then
			return nil
		end
		if itemOverrides and itemOverrides[id] then
			return itemOverrides[id]
		end
		return AvatarCatalog.Items[id]
	end

	local torso = (character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso") or character:FindFirstChild("HumanoidRootPart")) :: BasePart?
	local head = character:FindFirstChild("Head") :: BasePart?
	local rightHand = (character:FindFirstChild("RightHand") or character:FindFirstChild("RightLowerArm") or character:FindFirstChild("Right Arm")) :: BasePart?
	local leftArm = (character:FindFirstChild("LeftUpperArm") or character:FindFirstChild("Left Arm")) :: BasePart?
	local rightArm = (character:FindFirstChild("RightUpperArm") or character:FindFirstChild("Right Arm")) :: BasePart?
	local leftLeg = (character:FindFirstChild("LeftLowerLeg") or character:FindFirstChild("Left Leg")) :: BasePart?
	local rightLeg = (character:FindFirstChild("RightLowerLeg") or character:FindFirstChild("Right Leg")) :: BasePart?

	local skinItem = resolveItem(loadout.SkinTone or "SkinNative") or AvatarCatalog.Items.SkinNative
	local outfitItem = resolveItem(loadout.Outfit or "MyRobloxLook") or AvatarCatalog.Items.MyRobloxLook
	local nativeSkin = skinItem.Style == "Native"
	local nativeOutfit = outfitItem.Style == "Native"

	-- Recolour limbs ONLY for slots the player actually equipped. "Native" slots keep the Roblox avatar's own
	-- body colours; shirts / pants / accessories are never touched by this function in either case.
	if not (nativeSkin and nativeOutfit) then
		for _, child in ipairs(character:GetChildren()) do
			if child:IsA("BasePart") and child.Name ~= "HumanoidRootPart" then
				local n = child.Name
				if n == "Head" or n:find("Hand") then
					if not nativeSkin then
						child.Color = skinItem.PrimaryColor
					end
				elseif n:find("Torso") or n:find("Arm") then
					if not nativeOutfit then
						child.Color = outfitItem.PrimaryColor
					end
				elseif n:find("Leg") or n:find("Foot") then
					if not nativeOutfit then
						child.Color = outfitItem.SecondaryColor or outfitItem.PrimaryColor:Lerp(Color3.fromRGB(20, 24, 32), 0.35)
					end
				end
			end
		end
	end

	-- Make sure every head has a face (procedural mannequins and failed avatar loads otherwise show a blank grey block)
	if head and not head:FindFirstChildOfClass("Decal") then
		local face = Instance.new("Decal")
		face.Name = "face"
		face.Face = Enum.NormalId.Front
		face.Texture = "rbxasset://textures/face.png"
		face.Parent = head
	end

	local outfitStyle = outfitItem.Style or "Armor"
	if outfitStyle == "Native" then
		-- Player's own Roblox clothing stays visible: no armour plates, no welded jacket panels
	elseif outfitStyle ~= "Armor" then
		buildStreetClothing(folder, outfitItem, torso, leftArm, rightArm, leftLeg, rightLeg, skinItem.PrimaryColor)
	else
		-- 1. Dramatic 3D Chest Cuirass Armor, Glowing Reactor Core, Shoulder Pauldrons & Limb Armor
		if torso then
			local tw = math.clamp(torso.Size.X, 1.6, 2.1)
			local th = math.clamp(torso.Size.Y, 1.4, 2.0)
			local td = math.clamp(torso.Size.Z, 0.85, 1.15)
			local armorMat = if outfitItem.Id == "GoldenSovereignArmor" or outfitItem.Id == "TacticalSWATSet" or outfitItem.Id == "NeonCyberSuit"
				then Enum.Material.Metal
				else Enum.Material.SmoothPlastic

			-- Contoured 3D Front & Back Armor Chestplate
			weldPart(
				folder,
				torso,
				"ChestArmorFront",
				Vector3.new(tw * 0.94, th * 0.82, 0.16),
				outfitItem.PrimaryColor,
				armorMat,
				CFrame.new(0, 0.06, -(td * 0.5 + 0.06))
			)
			weldPart(
				folder,
				torso,
				"ChestArmorCore",
				Vector3.new(0.46, 0.46, 0.22),
				outfitItem.AccentColor,
				Enum.Material.Neon,
				CFrame.new(0, th * 0.14, -(td * 0.5 + 0.09)) * CFrame.Angles(0, 0, math.rad(45))
			)
			weldPart(
				folder,
				torso,
				"ChestStripe",
				Vector3.new(tw * 0.88, 0.16, 0.18),
				outfitItem.AccentColor,
				Enum.Material.Neon,
				CFrame.new(0, th * 0.14, -(td * 0.5 + 0.07))
			)
			weldPart(
				folder,
				torso,
				"UtilityBelt",
				Vector3.new(tw * 1.04, 0.24, td * 1.06),
				outfitItem.AccentColor,
				Enum.Material.Metal,
				CFrame.new(0, -th * 0.42, 0)
			)

			-- Dramatic 3D Shoulder Pauldrons & Raised Collar Trim
			for _, sx in ipairs({ -1, 1 }) do
				weldPart(
					folder,
					torso,
					if sx < 0 then "CollarTrimL" else "CollarTrimR",
					Vector3.new(0.18, 0.28, td * 0.82),
					outfitItem.AccentColor,
					Enum.Material.Neon,
					CFrame.new(sx * (tw * 0.30), th * 0.52, 0) * CFrame.Angles(0, 0, math.rad(-sx * 14))
				)
				weldPart(
					folder,
					torso,
					if sx < 0 then "LeftPauldron" else "RightPauldron",
					Vector3.new(0.68, 0.36, td * 1.08),
					outfitItem.PrimaryColor,
					Enum.Material.Metal,
					CFrame.new(sx * (tw * 0.58), th * 0.46, 0) * CFrame.Angles(0, 0, math.rad(-sx * 15))
				)
				weldPart(
					folder,
					torso,
					if sx < 0 then "LeftPauldronTrim" else "RightPauldronTrim",
					Vector3.new(0.72, 0.14, td * 1.12),
					outfitItem.AccentColor,
					Enum.Material.Neon,
					CFrame.new(sx * (tw * 0.60), th * 0.56, 0) * CFrame.Angles(0, 0, math.rad(-sx * 15))
				)
			end
		end

		-- 3D Arm Gauntlets & Shin Greaves so equipping any outfit visibly transforms the entire body!
		for _, armPart in ipairs({ leftArm, rightArm }) do
			if armPart then
				weldPart(
					folder,
					armPart,
					"ArmGauntlet",
					Vector3.new(armPart.Size.X + 0.14, 0.42, armPart.Size.Z + 0.14),
					outfitItem.AccentColor,
					Enum.Material.Metal,
					CFrame.new(0, -0.15, 0)
				)
			end
		end
		for _, legPart in ipairs({ leftLeg, rightLeg }) do
			if legPart then
				weldPart(
					folder,
					legPart,
					"ShinGreave",
					Vector3.new(legPart.Size.X + 0.12, 0.55, legPart.Size.Z + 0.14),
					outfitItem.AccentColor,
					Enum.Material.Metal,
					CFrame.new(0, 0, -0.04)
				)
			end
		end
	end

	-- 2. Properly Scaled Headgear on Head
	local headItem = resolveItem(loadout.Headgear or "NoneHeadgear")
	if head and headItem and headItem.Id ~= "NoneHeadgear" and headItem.Id ~= "None" then
		if headItem.Id == "CrownOfDestruction" then
			weldPart(
				folder,
				head,
				"CrownBand",
				Vector3.new(1.08, 0.24, 1.08),
				headItem.PrimaryColor,
				Enum.Material.Metal,
				CFrame.new(0, 0.56, 0)
			)
			for i = 0, 3 do
				local angle = math.rad(i * 90)
				weldPart(
					folder,
					head,
					"CrownSpire_" .. tostring(i),
					Vector3.new(0.20, 0.30, 0.12),
					headItem.PrimaryColor,
					Enum.Material.Metal,
					CFrame.Angles(0, angle, 0) * CFrame.new(0, 0.72, -0.48)
				)
				weldPart(
					folder,
					head,
					"CrownGem_" .. tostring(i),
					Vector3.new(0.14, 0.14, 0.14),
					headItem.AccentColor,
					Enum.Material.Neon,
					CFrame.Angles(0, angle, 0) * CFrame.new(0, 0.62, -0.53)
				)
			end
		elseif headItem.Id == "CyberKitsuneMask" then
			weldPart(
				folder,
				head,
				"MaskPlate",
				Vector3.new(1.06, 0.88, 0.22),
				headItem.PrimaryColor,
				Enum.Material.SmoothPlastic,
				CFrame.new(0, 0.04, -0.52)
			)
			weldPart(
				folder,
				head,
				"MaskVisorEyes",
				Vector3.new(0.88, 0.20, 0.08),
				headItem.AccentColor,
				Enum.Material.Neon,
				CFrame.new(0, 0.12, -0.62)
			)
			for _, sx in ipairs({ -1, 1 }) do
				weldPart(
					folder,
					head,
					if sx < 0 then "KitsuneEarL" else "KitsuneEarR",
					Vector3.new(0.22, 0.42, 0.16),
					headItem.AccentColor,
					Enum.Material.Neon,
					CFrame.new(sx * 0.38, 0.64, -0.25) * CFrame.Angles(math.rad(-10), 0, math.rad(-sx * 16))
				)
			end
		elseif headItem.Id == "NeonVisorHelm" or headItem.Id == "StuntCrashHelmet" then
			weldPart(
				folder,
				head,
				"HelmShell",
				Vector3.new(1.22, 1.16, 1.24),
				headItem.PrimaryColor,
				Enum.Material.SmoothPlastic,
				CFrame.new(0, 0.06, 0)
			)
			weldPart(
				folder,
				head,
				"HelmCrest",
				Vector3.new(0.22, 0.14, 1.12),
				headItem.AccentColor,
				Enum.Material.Metal,
				CFrame.new(0, 0.64, 0)
			)
			weldPart(
				folder,
				head,
				"HelmVisor",
				Vector3.new(1.06, 0.32, 0.14),
				headItem.AccentColor,
				Enum.Material.Neon,
				CFrame.new(0, 0.10, -0.58)
			)
		elseif headItem.Style == "Beanie" then
			weldPart(folder, head, "BeanieDome", Vector3.new(1.22, 0.7, 1.22), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0, 0.42, 0))
			weldPart(folder, head, "BeanieFold", Vector3.new(1.3, 0.26, 1.3), headItem.PrimaryColor:Lerp(Color3.fromRGB(0, 0, 0), 0.2), Enum.Material.Fabric, CFrame.new(0, 0.18, 0))
			weldPart(folder, head, "BeaniePom", Vector3.new(0.42, 0.42, 0.42), headItem.AccentColor, Enum.Material.Fabric, CFrame.new(0, 0.9, 0), Enum.PartType.Ball)
		elseif headItem.Style == "Ushanka" then
			weldPart(folder, head, "UshankaDome", Vector3.new(1.26, 0.6, 1.26), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0, 0.48, 0))
			weldPart(folder, head, "UshankaFurBand", Vector3.new(1.34, 0.26, 1.34), headItem.AccentColor, Enum.Material.Fabric, CFrame.new(0, 0.26, 0))
			for _, sx in ipairs({ -1, 1 }) do
				weldPart(folder, head, if sx < 0 then "UshankaFlapL" else "UshankaFlapR", Vector3.new(0.22, 0.7, 0.6), headItem.AccentColor, Enum.Material.Fabric, CFrame.new(sx * 0.64, -0.1, 0))
			end
		elseif headItem.Style == "FlatCap" then
			weldPart(folder, head, "FlatCapCrown", Vector3.new(1.22, 0.26, 1.2), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0, 0.5, 0.05))
			weldPart(folder, head, "FlatCapBrim", Vector3.new(1.0, 0.08, 0.5), headItem.AccentColor, Enum.Material.Fabric, CFrame.new(0, 0.4, -0.72) * CFrame.Angles(math.rad(8), 0, 0))
		elseif headItem.Style == "Earmuffs" then
			weldPart(folder, head, "EarmuffBand", Vector3.new(1.3, 0.1, 0.14), headItem.AccentColor, Enum.Material.SmoothPlastic, CFrame.new(0, 0.55, 0))
			for _, sx in ipairs({ -1, 1 }) do
				weldPart(folder, head, if sx < 0 then "EarmuffL" else "EarmuffR", Vector3.new(0.3, 0.5, 0.5), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(sx * 0.66, 0.02, 0), Enum.PartType.Ball)
			end
		elseif headItem.Style == "PoliceCap" then
			weldPart(folder, head, "PatrolCapCrown", Vector3.new(1.2, 0.34, 1.2), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0, 0.5, 0))
			weldPart(folder, head, "PatrolCapTop", Vector3.new(1.3, 0.1, 1.3), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0, 0.7, -0.05))
			weldPart(folder, head, "PatrolCapVisor", Vector3.new(1.0, 0.08, 0.5), Color3.fromRGB(14, 14, 18), Enum.Material.SmoothPlastic, CFrame.new(0, 0.34, -0.72))
			weldPart(folder, head, "PatrolCapShield", Vector3.new(0.26, 0.28, 0.06), headItem.AccentColor, Enum.Material.Metal, CFrame.new(0, 0.5, -0.62))
		elseif headItem.Style == "NurseCap" then
			weldPart(folder, head, "NurseCapBase", Vector3.new(1.0, 0.3, 0.7), headItem.PrimaryColor, Enum.Material.SmoothPlastic, CFrame.new(0, 0.62, 0.1))
			weldPart(folder, head, "NurseCapCrossV", Vector3.new(0.12, 0.3, 0.06), headItem.AccentColor, Enum.Material.SmoothPlastic, CFrame.new(0, 0.63, -0.26))
			weldPart(folder, head, "NurseCapCrossH", Vector3.new(0.3, 0.12, 0.06), headItem.AccentColor, Enum.Material.SmoothPlastic, CFrame.new(0, 0.63, -0.26))
		elseif headItem.Style == "SantaHat" then
			weldPart(folder, head, "SantaHatBrim", Vector3.new(1.34, 0.28, 1.34), headItem.AccentColor, Enum.Material.Fabric, CFrame.new(0, 0.3, 0))
			weldPart(folder, head, "SantaHatCone", Vector3.new(1.1, 0.7, 1.1), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0, 0.7, 0))
			weldPart(folder, head, "SantaHatTip", Vector3.new(0.6, 0.6, 0.6), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0.3, 1.1, 0.25) * CFrame.Angles(0, 0, math.rad(-35)))
			weldPart(folder, head, "SantaHatPom", Vector3.new(0.4, 0.4, 0.4), headItem.AccentColor, Enum.Material.Fabric, CFrame.new(0.62, 1.18, 0.45), Enum.PartType.Ball)
		elseif headItem.Style == "ElfHat" then
			weldPart(folder, head, "ElfHatBrim", Vector3.new(1.3, 0.2, 1.3), Color3.fromRGB(190, 30, 40), Enum.Material.Fabric, CFrame.new(0, 0.3, 0))
			weldPart(folder, head, "ElfHatCone", Vector3.new(1.0, 0.8, 1.0), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0, 0.72, 0))
			weldPart(folder, head, "ElfHatTip", Vector3.new(0.5, 0.7, 0.5), headItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(-0.25, 1.3, 0.2) * CFrame.Angles(0, 0, math.rad(30)))
			weldPart(folder, head, "ElfHatBell", Vector3.new(0.3, 0.3, 0.3), headItem.AccentColor, Enum.Material.Metal, CFrame.new(-0.5, 1.6, 0.35), Enum.PartType.Ball)
		elseif headItem.Style == "Headphones" then
			weldPart(folder, head, "HeadphoneBand", Vector3.new(1.3, 0.12, 0.2), headItem.PrimaryColor, Enum.Material.SmoothPlastic, CFrame.new(0, 0.6, 0))
			for _, sx in ipairs({ -1, 1 }) do
				weldPart(folder, head, if sx < 0 then "HeadphoneCupL" else "HeadphoneCupR", Vector3.new(0.26, 0.56, 0.56), headItem.PrimaryColor, Enum.Material.SmoothPlastic, CFrame.new(sx * 0.66, 0.0, 0), Enum.PartType.Cylinder)
				weldPart(folder, head, if sx < 0 then "HeadphoneGlowL" else "HeadphoneGlowR", Vector3.new(0.08, 0.36, 0.36), headItem.AccentColor, Enum.Material.Neon, CFrame.new(sx * 0.82, 0.0, 0), Enum.PartType.Cylinder)
			end
		else
			-- Cap / HardHat
			weldPart(
				folder,
				head,
				"HatDome",
				Vector3.new(1.14, 0.42, 1.14),
				headItem.PrimaryColor,
				Enum.Material.SmoothPlastic,
				CFrame.new(0, 0.48, 0)
			)
			weldPart(
				folder,
				head,
				"HatBrim",
				Vector3.new(1.10, 0.10, 0.65),
				headItem.AccentColor,
				Enum.Material.SmoothPlastic,
				CFrame.new(0, 0.32, -0.62) * CFrame.Angles(math.rad(6), 0, 0)
			)
		end
	end

	-- 3. Compact Twin-Thruster Jetpack, Angled Cyber Wings & Sleek Backpacks on UpperTorso
	local backItem = resolveItem(loadout.BackAccessory or "NoneBack")
	if torso and backItem and backItem.Id ~= "NoneBack" and backItem.Id ~= "None" then
		local td = math.clamp(torso.Size.Z, 0.85, 1.15)
		local backZ = td * 0.5 + 0.22

		if backItem.Id == "ArchangelChaosWings" then
			weldPart(
				folder,
				torso,
				"WingCore",
				Vector3.new(0.55, 0.78, 0.24),
				backItem.PrimaryColor,
				Enum.Material.Metal,
				CFrame.new(0, 0.15, backZ)
			)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				weldPart(
					folder,
					torso,
					"UpperWing_" .. sideTag,
					Vector3.new(1.65, 0.42, 0.10),
					backItem.PrimaryColor,
					Enum.Material.Metal,
					CFrame.new(sx * 0.95, 0.42, backZ + 0.10)
						* CFrame.Angles(0, math.rad(sx * 16), math.rad(sx * 22))
				)
				weldPart(
					folder,
					torso,
					"WingBladePrimary_" .. sideTag,
					Vector3.new(1.55, 0.24, 0.08),
					backItem.AccentColor,
					Enum.Material.Neon,
					CFrame.new(sx * 1.05, 0.16, backZ + 0.14)
						* CFrame.Angles(0, math.rad(sx * 16), math.rad(sx * 8))
				)
				weldPart(
					folder,
					torso,
					"WingBladeLower_" .. sideTag,
					Vector3.new(1.20, 0.20, 0.08),
					backItem.AccentColor,
					Enum.Material.Neon,
					CFrame.new(sx * 0.85, -0.12, backZ + 0.14)
						* CFrame.Angles(0, math.rad(sx * 16), math.rad(-sx * 8))
				)
			end
		elseif backItem.Id == "NitroThrusterJetpack" then
			weldPart(
				folder,
				torso,
				"JetCore",
				Vector3.new(0.95, 1.05, 0.36),
				backItem.PrimaryColor,
				Enum.Material.Metal,
				CFrame.new(0, 0.08, backZ)
			)
			weldPart(
				folder,
				torso,
				"JetCoreVents",
				Vector3.new(0.52, 0.65, 0.40),
				backItem.AccentColor,
				Enum.Material.Neon,
				CFrame.new(0, 0.12, backZ + 0.02)
			)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local thruster = weldPart(
					folder,
					torso,
					"Thruster" .. sideTag,
					Vector3.new(1.12, 0.34, 0.34),
					backItem.PrimaryColor,
					Enum.Material.Metal,
					CFrame.new(sx * 0.36, 0.04, backZ + 0.12) * CFrame.Angles(0, 0, math.rad(90)),
					Enum.PartType.Cylinder
				)
				local nozzle = weldPart(
					folder,
					torso,
					"ThrusterNozzle" .. sideTag,
					Vector3.new(0.22, 0.28, 0.28),
					backItem.AccentColor,
					Enum.Material.Neon,
					CFrame.new(sx * 0.36, -0.56, backZ + 0.12) * CFrame.Angles(0, 0, math.rad(90)),
					Enum.PartType.Cylinder
				)
				local fire = Instance.new("ParticleEmitter")
				fire.Color = ColorSequence.new(backItem.AccentColor, Color3.fromRGB(255, 255, 255))
				fire.LightEmission = 1
				fire.Rate = 22
				fire.Speed = NumberRange.new(2.5, 5)
				fire.Lifetime = NumberRange.new(0.2, 0.4)
				fire.Size = NumberSequence.new(0.28, 0)
				fire.EmissionDirection = Enum.NormalId.Bottom
				fire.Parent = nozzle
				local _ = thruster
			end
		elseif backItem.Style == "Bags" then
			-- Shopping bags hang from both hands (fall back to torso sides if no arms)
			local bagTargets = { { part = leftArm, x = -0.1 }, { part = rightArm, x = 0.1 } }
			for i, bt in ipairs(bagTargets) do
				local target = bt.part or torso
				if target then
					local col = if i == 1 then backItem.PrimaryColor else backItem.AccentColor
					local off = if bt.part then CFrame.new(bt.x, -(target.Size.Y * 0.5 + 0.55), 0) else CFrame.new(bt.x * 12, -0.9, 0)
					weldPart(folder, target, "GiftBag_" .. tostring(i), Vector3.new(0.5, 0.95, 0.85), col, Enum.Material.SmoothPlastic, off)
					weldPart(folder, target, "GiftBagHandle_" .. tostring(i), Vector3.new(0.08, 0.5, 0.5), Color3.fromRGB(240, 240, 245), Enum.Material.SmoothPlastic, off * CFrame.new(0, 0.55, 0))
					weldPart(folder, target, "GiftBagTissue_" .. tostring(i), Vector3.new(0.4, 0.3, 0.7), Color3.fromRGB(250, 250, 252), Enum.Material.Fabric, off * CFrame.new(0, 0.52, 0))
				end
			end
		elseif backItem.Style == "Sack" then
			weldPart(folder, torso, "GiftSack", Vector3.new(1.4, 1.5, 1.1), backItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0.35, 0.3, backZ + 0.45) * CFrame.Angles(0, 0, math.rad(-12)), Enum.PartType.Ball)
			weldPart(folder, torso, "GiftSackNeck", Vector3.new(0.5, 0.5, 0.5), backItem.PrimaryColor, Enum.Material.Fabric, CFrame.new(0.05, 0.95, backZ + 0.1))
			weldPart(folder, torso, "GiftSackTie", Vector3.new(0.56, 0.12, 0.56), backItem.AccentColor, Enum.Material.SmoothPlastic, CFrame.new(0.05, 0.85, backZ + 0.1))
			weldPart(folder, torso, "SackGiftBox", Vector3.new(0.5, 0.5, 0.5), Color3.fromRGB(220, 40, 50), Enum.Material.SmoothPlastic, CFrame.new(0.1, 1.3, backZ + 0.2) * CFrame.Angles(0, math.rad(30), 0))
		else
			-- Compact Tactical Pack / Boombox / Duffel
			weldPart(
				folder,
				torso,
				"BackpackMain",
				Vector3.new(1.08, 1.12, 0.42),
				backItem.PrimaryColor,
				Enum.Material.SmoothPlastic,
				CFrame.new(0, 0.06, backZ)
			)
			weldPart(
				folder,
				torso,
				"BackpackTrim",
				Vector3.new(1.12, 0.20, 0.45),
				backItem.AccentColor,
				Enum.Material.Neon,
				CFrame.new(0, 0.22, backZ + 0.02)
			)
		end
	end

	-- 4. Sleek Proportioned Tools in RightHand
	local heldItem = resolveItem(loadout.HeldGear or "NoneHeld")
	if rightHand and heldItem and heldItem.Style == "Cane" then
		weldPart(folder, rightHand, "CaneShaft", Vector3.new(0.16, 2.4, 0.16), heldItem.PrimaryColor, Enum.Material.Wood, CFrame.new(0, -1.1, -0.1))
		weldPart(folder, rightHand, "CaneHandle", Vector3.new(0.2, 0.2, 0.6), heldItem.AccentColor, Enum.Material.Metal, CFrame.new(0, 0.0, -0.3))
		weldPart(folder, rightHand, "CaneTip", Vector3.new(0.22, 0.14, 0.22), Color3.fromRGB(20, 20, 24), Enum.Material.SmoothPlastic, CFrame.new(0, -2.3, -0.1))
	elseif rightHand and heldItem and heldItem.Style == "Coffee" then
		weldPart(folder, rightHand, "CoffeeCup", Vector3.new(0.4, 0.5, 0.4), heldItem.PrimaryColor, Enum.Material.SmoothPlastic, CFrame.new(0, -0.1, -0.2), Enum.PartType.Cylinder)
		local cup = folder:FindFirstChild("CoffeeCup") :: BasePart?
		if cup then
			local weld = cup:FindFirstChildOfClass("Weld")
			if weld then
				weld.C0 = CFrame.new(0, -0.1, -0.2) * CFrame.Angles(0, 0, math.rad(90))
			end
		end
		weldPart(folder, rightHand, "CoffeeCupBand", Vector3.new(0.44, 0.16, 0.44), heldItem.AccentColor, Enum.Material.SmoothPlastic, CFrame.new(0, -0.1, -0.2) * CFrame.Angles(0, 0, math.rad(90)), Enum.PartType.Cylinder)
		weldPart(folder, rightHand, "CoffeeLid", Vector3.new(0.08, 0.42, 0.42), Color3.fromRGB(245, 245, 248), Enum.Material.SmoothPlastic, CFrame.new(0, 0.16, -0.2) * CFrame.Angles(0, 0, math.rad(90)), Enum.PartType.Cylinder)
	elseif rightHand and heldItem and heldItem.Style == "Camera" then
		weldPart(folder, rightHand, "CameraBody", Vector3.new(0.7, 0.45, 0.3), heldItem.PrimaryColor, Enum.Material.SmoothPlastic, CFrame.new(0, 0.05, -0.35))
		weldPart(folder, rightHand, "CameraLens", Vector3.new(0.2, 0.3, 0.3), heldItem.AccentColor, Enum.Material.Metal, CFrame.new(0, 0.05, -0.6) * CFrame.Angles(0, math.rad(90), 0), Enum.PartType.Cylinder)
		weldPart(folder, rightHand, "CameraFlash", Vector3.new(0.18, 0.1, 0.1), Color3.fromRGB(255, 255, 255), Enum.Material.Neon, CFrame.new(0.22, 0.32, -0.35))
	elseif rightHand and heldItem and heldItem.Id ~= "NoneHeld" and heldItem.Id ~= "None" then
		-- Grip handle aligned cleanly in the hand extending forward (-Z)
		weldPart(
			folder,
			rightHand,
			"GearHandle",
			Vector3.new(0.14, 0.14, 1.55),
			heldItem.PrimaryColor,
			Enum.Material.Metal,
			CFrame.new(0, -0.12, -0.55)
		)
		weldPart(
			folder,
			rightHand,
			"GearPommel",
			Vector3.new(0.20, 0.20, 0.18),
			heldItem.AccentColor,
			Enum.Material.Metal,
			CFrame.new(0, -0.12, 0.24)
		)
		if heldItem.Id == "PlasmaFlareTorch" then
			weldPart(
				folder,
				rightHand,
				"GearBlade",
				Vector3.new(0.10, 0.24, 1.15),
				heldItem.AccentColor,
				Enum.Material.Neon,
				CFrame.new(0, -0.12, -1.55)
			)
		elseif heldItem.Id == "NeonWrench" then
			weldPart(
				folder,
				rightHand,
				"GearHead",
				Vector3.new(0.38, 0.16, 0.42),
				heldItem.AccentColor,
				Enum.Material.Neon,
				CFrame.new(0, -0.12, -1.35)
			)
		else
			-- DemolitionSledge or GoldenWreckingHammer
			weldPart(
				folder,
				rightHand,
				"GearHead",
				Vector3.new(0.58, 0.34, 0.36),
				heldItem.AccentColor,
				Enum.Material.Metal,
				CFrame.new(0, -0.12, -1.35)
			)
			weldPart(
				folder,
				rightHand,
				"GearHeadTrim",
				Vector3.new(0.62, 0.14, 0.16),
				heldItem.PrimaryColor,
				Enum.Material.Neon,
				CFrame.new(0, -0.12, -1.35)
			)
		end
	end

	-- 5. 3D Orbiting Aura Rings, Floating Shards & Particle Trail
	local auraItem = resolveItem(loadout.AuraTrail or "NoneAura")
	if torso and auraItem and auraItem.Id ~= "NoneAura" and auraItem.Id ~= "None" then
		-- 3D Neon Halo Rings & Floating Energy Shards around the character (renders cleanly inside ViewportFrames too!)
		local ringLower = weldPart(
			folder,
			torso,
			"WODAura3D_LowerRing",
			Vector3.new(0.16, 3.6, 3.6),
			auraItem.PrimaryColor,
			Enum.Material.Neon,
			CFrame.new(0, -1.6, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Enum.PartType.Cylinder
		)
		ringLower.Transparency = 0.45

		local ringMid = weldPart(
			folder,
			torso,
			"WODAura3D_OrbitRing",
			Vector3.new(0.12, 3.1, 3.1),
			auraItem.AccentColor,
			Enum.Material.Neon,
			CFrame.new(0, 0.1, 0) * CFrame.Angles(math.rad(22), 0, math.rad(72)),
			Enum.PartType.Cylinder
		)
		ringMid.Transparency = 0.35

		for idx = 1, 4 do
			local ang = math.rad(idx * 90)
			weldPart(
				folder,
				torso,
				"WODAura3D_Shard_" .. tostring(idx),
				Vector3.new(0.24, 0.58, 0.24),
				if idx % 2 == 0 then auraItem.PrimaryColor else auraItem.AccentColor,
				Enum.Material.Neon,
				CFrame.Angles(0, ang, 0) * CFrame.new(0, 0.3 + (idx % 2) * 0.4, -1.65) * CFrame.Angles(math.rad(18), 0, math.rad(25))
			)
		end

		local emitter = Instance.new("ParticleEmitter")
		emitter.Name = "WODAuraEmitter"
		emitter.Color = ColorSequence.new(auraItem.PrimaryColor, auraItem.AccentColor)
		emitter.LightEmission = 0.85
		emitter.Rate = 24
		emitter.Lifetime = NumberRange.new(0.55, 1.0)
		emitter.Speed = NumberRange.new(1.5, 3.8)
		emitter.SpreadAngle = Vector2.new(180, 180)
		emitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.42),
			NumberSequenceKeypoint.new(1, 0),
		})
		emitter.Parent = torso
	end
end

-- Builds a standalone 3D Model preview for any AvatarItem or Preset to display inside an item card's ViewportFrame!
function AvatarCatalog.BuildItemPreviewModel(itemIdOrPresetId: string): Model
	local m = Instance.new("Model")
	m.Name = "Preview_" .. tostring(itemIdOrPresetId)

	local function makeAnchoredPart(name: string, size: Vector3, cf: CFrame, col: Color3, mat: Enum.Material, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cf
		p.Color = col
		p.Material = mat
		p.Anchored = true
		p.CanCollide = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		applyShapeOrEllipsoid(p, size, shape)
		p.Parent = m
		return p
	end

	-- Check if it's a Preset first
	for _, preset in ipairs(AvatarCatalog.Presets) do
		if preset.Id == itemIdOrPresetId then
			local torso = makeAnchoredPart("UpperTorso", Vector3.new(1.6, 1.4, 0.85), CFrame.new(0, 0, 0), Color3.fromRGB(45, 55, 72), Enum.Material.SmoothPlastic, nil)
			makeAnchoredPart("Head", Vector3.new(1.1, 1.1, 1.1), CFrame.new(0, 1.35, 0), Color3.fromRGB(217, 160, 115), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
			makeAnchoredPart("LeftUpperArm", Vector3.new(0.55, 1.2, 0.55), CFrame.new(-1.15, 0.05, 0), Color3.fromRGB(45, 55, 72), Enum.Material.SmoothPlastic, nil)
			makeAnchoredPart("RightUpperArm", Vector3.new(0.55, 1.2, 0.55), CFrame.new(1.15, 0.05, 0), Color3.fromRGB(45, 55, 72), Enum.Material.SmoothPlastic, nil)
			makeAnchoredPart("RightHand", Vector3.new(0.45, 0.45, 0.45), CFrame.new(1.15, -0.65, -0.2), Color3.fromRGB(217, 160, 115), Enum.Material.SmoothPlastic, nil)
			m.PrimaryPart = torso
			AvatarCatalog.ApplyLoadoutToCharacter(m, preset.Loadout)
			for _, d in ipairs(m:GetDescendants()) do
				if d:IsA("BasePart") then
					d.Anchored = true
				end
			end
			return m
		end
	end

	local item = AvatarCatalog.Items[itemIdOrPresetId]
	if not item then
		local fallback = makeAnchoredPart("Core", Vector3.new(1.4, 1.4, 1.4), CFrame.new(0, 0, 0), Color3.fromRGB(56, 189, 248), Enum.Material.Neon, Enum.PartType.Ball)
		m.PrimaryPart = fallback
		return m
	end

	local loadout = AvatarCatalog.GetDefaultLoadout()
	loadout.Headgear = "NoneHeadgear"
	loadout.BackAccessory = "NoneBack"
	loadout.HeldGear = "NoneHeld"
	loadout.AuraTrail = "NoneAura"
	(loadout :: any)[item.Category] = item.Id

	if item.Category == "Headgear" then
		local head = makeAnchoredPart("Head", Vector3.new(1.15, 1.15, 1.15), CFrame.new(0, -0.2, 0), Color3.fromRGB(70, 80, 98), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		m.PrimaryPart = head
		AvatarCatalog.ApplyLoadoutToCharacter(m, loadout)
	elseif item.Category == "BackAccessory" then
		local torso = makeAnchoredPart("UpperTorso", Vector3.new(1.4, 1.3, 0.75), CFrame.new(0, 0, 0) * CFrame.Angles(0, math.rad(180), 0), Color3.fromRGB(38, 46, 62), Enum.Material.SmoothPlastic, nil)
		torso.Transparency = 0.55
		m.PrimaryPart = torso
		AvatarCatalog.ApplyLoadoutToCharacter(m, loadout)
	elseif item.Category == "HeldGear" then
		local hand = makeAnchoredPart("RightHand", Vector3.new(0.4, 0.4, 0.4), CFrame.new(0, 0.1, 0.65) * CFrame.Angles(math.rad(-35), math.rad(35), 0), Color3.fromRGB(60, 70, 88), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		hand.Transparency = 0.65
		m.PrimaryPart = hand
		AvatarCatalog.ApplyLoadoutToCharacter(m, loadout)
	else
		-- Outfit, AuraTrail, or SkinTone: build 3D upper mannequin bust
		local torso = makeAnchoredPart("UpperTorso", Vector3.new(1.65, 1.45, 0.85), CFrame.new(0, 0, 0), item.PrimaryColor, Enum.Material.SmoothPlastic, nil)
		makeAnchoredPart("Head", Vector3.new(1.05, 1.05, 1.05), CFrame.new(0, 1.32, 0), Color3.fromRGB(217, 160, 115), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		makeAnchoredPart("LeftUpperArm", Vector3.new(0.56, 1.2, 0.56), CFrame.new(-1.18, 0.05, 0), item.PrimaryColor, Enum.Material.SmoothPlastic, nil)
		makeAnchoredPart("RightUpperArm", Vector3.new(0.56, 1.2, 0.56), CFrame.new(1.18, 0.05, 0), item.PrimaryColor, Enum.Material.SmoothPlastic, nil)
		m.PrimaryPart = torso
		AvatarCatalog.ApplyLoadoutToCharacter(m, loadout)
	end

	for _, d in ipairs(m:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	return m
end

return AvatarCatalog

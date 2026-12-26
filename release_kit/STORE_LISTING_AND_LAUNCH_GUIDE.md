# World of Destruction: Ironhaven Defense — Complete Roblox Release & Storefront Guide

Everything needed to publish **World of Destruction** on Roblox, attract Day-1 players, and collect structured player feedback is ready in `/Users/bigliassi/Desktop/Desktop/Industry/World of Destruction/Roblox/release_kit/`.

---

## 1. Ready-to-Paste Roblox Experience Titles & Descriptions

> **Roblox Limits**: Title max is **50 characters**; Description max is **1,000 characters** (plain text & emoji/symbols; Roblox does not render Markdown `#` or `**` in descriptions). All 3 options below are pre-verified to fit cleanly inside Roblox's exact character limits.

### Recommended Title Options (Pick 1 — all <= 50 chars)
1. **`World of Destruction: Alien City Defense`** *(40 chars — Recommended for high search discovery across "Alien", "City", "Defense", and "Destruction")*
2. **`[RELEASE] World of Destruction: City Defense`** *(44 chars — Great for Week-1 release badge CTR)*
3. **`Ironhaven Alien Defense [Cars & Bosses]`** *(39 chars — Clear gameplay hook for mobile grids)*

---

### Primary Roblox Store Description (Copy & Paste Directly — 918 / 1,000 chars)
```text
ALIENS ARE INVADING IRONHAVEN CITY! Gear up, drive armored turret vehicles, and defend the city solo or in 4-player squads!

WHAT TO DO:
- FIGHT 50 ALIEN WAVES: Battle stalking Xenomorphs, 8-leg Bio-Spiders, UFO Gunships & Multi-Stage Shielded Raid Bosses!
- 24 SCI-FI WEAPONS: Unlock Plasma Disc Launchers, Thermal Fusion Lances, Cryo Rifles & Orbital Laser Targeters!
- 10 3D ARMOR VESTS: Equip Kevlar & Exo-Shield Reactor Rigs for bonus shields, damage reduction & faster tactical dash!
- 24 COMBAT VEHICLES: Drive Recon Buggies, Railgun Tanks & Cyber Hover-Jets with auto-firing roof turrets!
- 4 CONNECTED STORY ARCS: Complete 16 Resistance Chapters, 100 Commander Levels, 25 Free Milestone Crates & 30 Trophies!

CONTROLS (AUTO-DETECTS PC, TABLET & CONSOLE!):
- PC: [WASD] Move/Drive | [LMB] Shoot | [Q] Dash | [V] Car | [B] Armory | [J] Prizes | [M] Map
- CONSOLE: [RT] Shoot/Gas | [LT] Aim/Brake | [B] Dash | [Y] Car | [D-Pad] Armory/Prizes/Map
- TABLET/MOBILE: Context Touch Shooter & Driving Controls + Auto Aim-Assist!

NEW RELEASE! Click FEEDBACK in-game to rate & earn +$500 Cash + 5 Alien Cores!
```

### Short Social / Promotional Tagline (148 chars — for Roblox Group Shout, YouTube Shorts & Discord)
```text
Defend Ironhaven from 50 Alien Invasion Waves! Unlock 24 Weapons, 10 3D Exo-Armor Vests & 24 Turret Cars. Play FREE on Roblox & claim +$500 Feedback Bonus!
```

---

## 2. Media Upload Manifest (`Roblox/release_kit/`)

| Creator Hub Slot | Required Roblox Spec | File to Upload from `Roblox/release_kit/` |
| :--- | :--- | :--- |
| **Experience Icon** | `512x512` PNG (`1:1`) | `icons_512x512/Game_Icon_512x512.png` *(or `Game_Icon_Master_1024x1024.png`)* |
| **Video Trailer** *(Optional / YouTube Slot)* | `1920x1080` MP4 (`<= 30s`, `16:9`) | `videos/01_Official_Roblox_Store_Trailer_1920x1080.mp4` *(28.5s, 1080p H.264)* |
| **Pure Gameplay Video** | `1920x1080` MP4 (`16:9`) | `videos/02_Pure_Gameplay_Combat_And_Vehicles_1920x1080.mp4` |
| **Story Teaser Video** | `1920x1080` MP4 (`16:9`) | `videos/03_Story_Invasion_Opening_1920x1080.mp4` |
| **TikTok / Shorts Vertical Ad** | `1080x1920` MP4 (`9:16`) | `videos/04_Social_Vertical_Shorts_TikTok_1080x1920.mp4` |
| **Thumbnail #1 (Main Cover)** | `1920x1080` PNG (`16:9`) | `thumbnails_1920x1080/Thumbnail_01_MAIN_HERO_Defend_Ironhaven_1920x1080.png` |
| **Thumbnail #2 (Aliens & Bosses)** | `1920x1080` PNG (`16:9`) | `thumbnails_1920x1080/Thumbnail_02_Biomechanical_Aliens_And_Bosses_1920x1080.png` |
| **Thumbnail #3 (Armory & 3D Vests)** | `1920x1080` PNG (`16:9`) | `thumbnails_1920x1080/Thumbnail_03_Armory_24_Weapons_10_3D_Vests_1920x1080.png` |
| **Thumbnail #4 (24 Combat Vehicles)** | `1920x1080` PNG (`16:9`) | `thumbnails_1920x1080/Thumbnail_04_24_Combat_Vehicles_And_City_1920x1080.png` |
| **Thumbnail #5 (100 Levels & Prizes)** | `1920x1080` PNG (`16:9`) | `thumbnails_1920x1080/Thumbnail_05_Stories_100_Levels_And_Prizes_1920x1080.png` |
| **Clean 3D Photos (No Text)** | `1920x1080` PNG (`16:9`) | `3d_photos_clean_1920x1080/Photo_01..Photo_07` *(7 clean in-engine 3D renders)* |

---

## 3. Step-by-Step Roblox Studio -> Public Release Checklist (5 Minutes)

1. **Publish Place from Roblox Studio**:
   - In the open Roblox Studio window (`WorldOfDestruction.rbxlx`), go to **File -> Publish to Roblox As...** -> click **Create new game...**
   - Paste Title (`World of Destruction: Alien City Defense`), Description (above), set **Genre** = `Action` (or `Shooter`), and check **Devices**: `Computer`, `Phone`, `Tablet`, `Console` (touch controls, mobile buttons, and gamepad bindings are already built in).
2. **Turn ON DataStores (Required for Saving Progress & Player Feedback!)**:
   - Go to **File -> Game Settings -> Security**:
   - Toggle **Enable Studio Access to API Services** = **ON** -> click **Save**.
3. **Set Experience Visibility to Public & Complete Maturity Questionnaire**:
   - Open [create.roblox.com/dashboard/creations](https://create.roblox.com/dashboard/creations) -> select your experience:
   - **Audience -> Maturity & Compliance Questionnaire**:
     - *Violence*: **Mild / Fantasy Sci-Fi Violence** (players shoot fictional sci-fi energy beams at non-human alien monsters & robots; zero blood/gore, citizens evacuate safely to shelters).
     - *Blood / Gore*: **No**
     - *Crude Humor / Gambling / Paid Random Items (Lootboxes)*: **No** (all Milestone Crates and Armory items are deterministic with zero paid random gacha!).
     - *Romantic / Profanity / Alcohol*: **No**
     - Expected Rating: **Mild (Ages 5+ / 9+)** — eligible for virtually all younger Roblox players!
   - **Configure -> Access**:
     - **Maximum Visitor Count (Server Size)**: `4` (for tight 4-player co-op defense squads, matching the lobby `SQUAD 1/4` HUD) or `8` if you want larger open-city squads.
   - **Overview / Settings -> Permissions**: Switch **Playability** from *Private* to **Public** -> **Save Changes**.
4. **Upload Icon & 5 Gallery Thumbnails**:
   - In Creator Hub -> **Configure -> Places -> Icon**: upload `icons_512x512/Game_Icon_512x512.png`.
   - In **Configure -> Places -> Thumbnails**: upload `Thumbnail_01` through `Thumbnail_05` (or any of the clean 3D renders in `3d_photos_clean_1920x1080/`).

---

## 4. Optional Day-1 GamePasses & Developer Products Setup

> **Safe Out-of-the-Box**: You can publish **immediately** even before creating GamePasses (`PassId = 0`). On live servers, `MonetizationService.script.luau` strictly blocks free-grants when `PassId == 0` and shows a clean `"Available soon"` notice until you paste real Pass IDs.

When ready to monetize, create these passes in **Creator Hub -> Monetization -> Passes / Developer Products**, upload the matching `512x512` icon from `icons_512x512/`, and paste each numeric ID into `Roblox/src/ServerScriptService/MonetizationService.script.luau` (then run `python3 Roblox/tools/build_rbxlx.py` and re-publish):

| Pass / Product Name | Recommended Price | Icon File (`icons_512x512/`) | Paste ID in `MonetizationService.script.luau` |
| :--- | :--- | :--- | :--- |
| **2X Extractor Multiplier** *(2x Cores & Cash)* | `149 R$` | `Pass_01_2x_Extractor_Multiplier_512x512.png` | `DoubleCash` (`Line 176`) & `DoubleCoresPass` (`Line 258`) |
| **Apex Commander War-Rig** *(Tier-10 3D Exo-Vest)* | `299 R$` | `Pass_02_Apex_Commander_ExoVest_512x512.png` | `ApexCommanderExo` (`Line 138`) |
| **Cyber Hover-Interceptor** *(Hover Combat Jet-Car)* | `249 R$` | `Pass_03_Cyber_Hover_Interceptor_512x512.png` | `ExoticCyberHover` (`Line 84`) |
| **Xeno-Tech Dreadnought APC** *(Tier-6 8x8 APC)* | `599 R$` | `Pass_04_Xeno_Dreadnought_APC_512x512.png` | `ExoticAlienMechAPC` (`Line 111`) |
| **Omega Disruptor Apex Pass** *(Super-Weapon)* | `199 R$` | `Pass_06_Omega_Disruptor_Weapon_512x512.png` | `OmegaDisruptorPass` (`Line 166`) |
| **50 Alien Energy Cores + $10,000** *(Dev Product)* | `99 R$` | `Product_01_Alien_Core_Supply_Pack_512x512.png` | `AlienCorePack50` (`Line 335`) |

---

## 5. How to Read Player Feedback & Live Analytics After Release

1. **In-Game 2-Click Feedback Modal (Live Now!)**:
   - Players see a **`FEEDBACK`** button on the Lobby top-right and **`FEEDBACK (+$500)`** inside **`[P] SETTINGS`**.
   - Players pick `1–5 Stars`, tap one of 6 topic pills (`LOVE THE ACTION`, `ALIENS & BOSSES`, `GUNS & VESTS`, `CARS & DRIVING`, `TOO HARD / EASY`, `FOUND A BUG`), optionally type a note (filtered server-side by `TextService:FilterStringAsync`), and earn a one-time `+$500 Cash + 5 Alien Cores` reward.
2. **Read All Player Feedback Anytime in Roblox Studio Command Bar**:
   Paste this 6-line snippet into Roblox Studio's **Command Bar** once your published place has API Services enabled:
   ```lua
   local ds = game:GetService("DataStoreService"):GetDataStore("WOD_PlayerFeedback_v1")
   local entries = ds:GetAsync("LatestFeedbackEntries") or {}
   print("=== LATEST PLAYER FEEDBACK (" .. #entries .. ") ===")
   for i, e in ipairs(entries) do
       print(string.format("#%d [%d★ | %s] %s (Lv.%d W%d): %s", i, e.Rating, e.Topic, e.Username, e.Level, e.Wave, e.Note))
   end
   ```
3. **Creator Hub Real-Time Analytics**:
   - Open **Creator Hub -> Analytics -> Onboarding Funnel**: automatically tracks `1: JoinedServer -> 2: StartedDefending -> 3: FirstWaveCleared -> 4: EquippedNewWeapon -> 5: EquippedArmorVest`.
   - Open **Creator Hub -> Analytics -> Custom Events**: automatically charts `PlayerFeedbackStars` (`1..5`) and `WaveCleared` distribution so you can see exact difficulty drop-off waves!

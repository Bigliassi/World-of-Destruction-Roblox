# World of Destruction: Alien City Defense (Roblox Studio)

> **Idealized by:** Leo Bigliassi  
> **Developed by:** Marcelo Bigliassi  
> **Live Roblox Experience:** [World of Destruction: Alien City Defense](https://www.roblox.com/games/128291983319158)

A cross-platform **First- & Third-Person Shooter + Armored Turret Vehicle Alien-Invasion Defense** experience built in strict Luau for **Tablets, Consoles (PS5 / Xbox), and PC**.

---

## Opening, Building & Verifying

1. Open **`WorldOfDestruction.rbxlx`** in **Roblox Studio** (or open the cloud place directly from Roblox Studio).
2. Press **Play (`F5`)** -> step into a **Sky Command Lobby Squad Pod** (`1–4` players with live launch countdown) or click **DEPLOY**.

```bash
# Rebuild WorldOfDestruction.rbxlx from src/ + assets/ and run all 7 zero-tolerance verification gates:
python3 tools/build_rbxlx.py && python3 tools/verify_v1.py

# Save & push all wave changes to https://github.com/Bigliassi/World-of-Destruction-Roblox:
bash tools/sync_github.sh "feat(wave): summary of changes"
```

---

## Cross-Platform Controls

| Action | Keyboard & Mouse | Console / PS5 Gamepad | Tablet / Touch |
| :--- | :--- | :--- | :--- |
| **Fire Weapon / ADS Aim** | `Left Click` / `Right Click` | `R2` / `L2` | `FIRE` (drag-aim supported) / `AIM` |
| **Move / Sprint / Drive** | `WASD` / `Left Shift` | Left Stick / `R2` Gas, `L2` Rev | Left Thumbstick + `GAS` / `REV` Pedals |
| **3rd-Person Camera Zoom** | Mouse Wheel *(3rd Person)* | Right Stick | Two-Finger Pinch *(3rd Person)* |
| **Switch 1st / 3rd Person** | Settings Menu (`P`) / View Pill | Settings Menu | `1ST VIEW` / `3RD VIEW` HUD Toggle |
| **Tactical Evade Dash** | `Q` or `C` *(on foot)* | `Button B / Circle` | `DASH` Button |
| **Enter / Exit Vehicle** | `V` *(or `E` near car)* | `DPad Left` | `DRIVE` / `CAR` Button |
| **Armory, Vehicles, Armor & VIP** | `B` | `DPad Up` + Virtual Cursor | `WEAPONS` / `VEHICLES` / `ARMOR` / `VIP` |
| **City Defense & Story Map** | `M` | `Touchpad / Share` | `MAP` Dock Button |

---

## Core Gameplay & Progression Systems

- **Cinematic Family Invasion Story & New-Alien Arrival Cameras:** Starts with Dad (bald, bearded, tattooed), Mom (golden blonde), Leo, and his blonde little sister having Sunday lunch when breaking news interrupts and the Alien Mothership descends over Leo's City, followed by grounded street evacuation and `FOV 70` unobstructed alien arrival framing.
- **Sky Command Lobby & `1–4` Player Squad Pods:** Walk into any Squad Pod to choose party size (`1`, `2`, `3`, or `4` Defenders) with a live countdown (`START NOW` or `LEAVE`), plus physical **Weapons**, **Vehicles**, **Armor/Upgrades**, and **VIP** showroom booths.
- **Biomechanical 3D Aliens, Organic Locomotion & UFO Light-Beam Abduction:** Sculpted 3D dorsal spines, twin mandibles, glowing chest bio-ribs, forearm scythes, 8-legged bio-spiders, and hovering UFOs whose downward tractor beams abduct players walking directly underneath **on foot** (shoot the UFO to break free; driving vehicles is 100% immune), plus dramatic street knockdowns and bio-plasma ground explosions on defeat.
- **50-Wave 5-Act Campaign, Multi-Objective Missions & 16-Chapter Connected Side Stories:** Simple beginner-friendly Waves 1–2 followed in Waves 3+ by multi-step interactive missions—talking to waving 3D district NPCs, picking up encrypted data drives / power cells / cryo cylinders, activating shield & EMP relays, rescuing stranded survivors, and battling raid bosses.
- **Deep Arsenal & Vehicle Garage:**
  - **24 Distinct 3D Weapons** & **10 3D Armor Vests**
  - **24 Buildable Vehicles** (14 cash progression tiers + 10 special/exotic combat rigs) with 16 paints, 4 finishes, 6 rims, and underglows
  - **16 Upgrade Tracks x 30 Levels (`480` upgrade tiers)** + **6 Tactical Gadgets**, **25 Milestones**, and **30 Trophies**
- **Full Persistent Save & World-Location Resume:** Saves currencies, level/XP, wave & mission progress, side-story chapters, all owned weapons/vests/cars/customizations/upgrades, and live street world coordinates (`DataStoreService`) so returning players resume right where they left off.

---

## Repository Layout

- `src/` — 40 strict-Luau shared modules, server services, client controllers, and responsive cross-platform UI scripts
- `WorldOfDestruction.rbxlx` — Self-contained Roblox Studio XML place file synced with `src/` and `assets/`
- `assets/wod_studio_assets.xml` — 110+ cloud-published 3D `MeshPart` templates & PBR `MaterialVariant` definitions
- `release_kit/` — Store listing guide, `512x512` / `1024x1024` icons, `1920x1080` thumbnails, 3D showcase renders, and gameplay/story trailers
- `tools/` — `build_rbxlx.py`, `verify_v1.py`, and `sync_github.sh`
- `tests/` — `run_all_tests.py`, `test_core_headless.luau`, and `test_world_and_ux_simulation.luau`

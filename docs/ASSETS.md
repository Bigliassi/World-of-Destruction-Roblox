# World of Destruction — Asset ID register

Every external asset reference used by the game, who uses it, and why it is safe to ship.
Rule: **no asset ID goes into a script unless it is listed here** with its licence basis.

## Policy

* Prefer `rbxasset://` paths. These are Roblox-owned files shipped with the engine / served from the
  Roblox CDN for every client, need no moderation review, cost nothing and cannot be taken down by a
  third-party uploader.
* Creator Store numeric IDs (`rbxassetid://…`) are only allowed when the uploader is Roblox itself
  (APM / "Roblox" account) **and** the ID has been verified to load in Studio on this project. As of
  Round 2 none could be verified offline from the build Mac, so none are used. An unverified ID only
  produces `Failed to load sound` in the log and silence; it is not worth the risk.
* No `collide.wav` anywhere (legacy, banned by the hard rules).

## Audio

### Round 2 ambient bed + engine (`StarterPlayerScripts/AmbientAudioController.client.luau`)

Each layer has a candidate list; the first that reports `AssetFetchStatus.Success` from
`ContentProvider:PreloadAsync` is used, so a missing legacy file degrades to a sibling sample instead of silence.

| Layer | Asset | Basis | Processing (procedural synthesis) |
|---|---|---|---|
| Wind bed (2D loop) | `rbxasset://sounds/Rocket whoosh_01.wav` | Roblox legacy built-in (classic RocketLauncher gear) | Looped, PlaybackSpeed 0.32, EQ Low +3 / Mid −6 / High −16, Volume 0.14 with 6–14 s gusts driven by `Workspace.WindX/WindZ` |
| Wind bed fallback | `rbxasset://sounds/impact_water.mp3` | Shipped in `RobloxStudio.app/Contents/Resources/content/sounds` | PlaybackSpeed 0.25, same EQ |
| Distant traffic (2D loop) | `rbxasset://sounds/impact_explosion_03.mp3` | Shipped in Studio `content/sounds` | Looped, PlaybackSpeed 0.14 (long low rumble), EQ Low +4 / High −18, Volume 0.07, swells; fades toward the city edge |
| Distant traffic fallback | `rbxasset://sounds/bass.mp3` | Already loads in this project (CameraAndFXController explosions) | PlaybackSpeed 0.40 |
| Distant siren (3D, every 35–75 s) | `rbxasset://sounds/electronicpingshort.wav` | Already loads in this project (coin chime, tutorial) | Looped tone on an invisible part 220–380 studs away drifting past at 70 studs/s; PlaybackSpeed sweeps 0.78 → 1.26 → 0.78 (wail) 4–6 times; RollOffMax 600 |
| Holiday music box (3D at the plaza tree) | `rbxasset://sounds/electronicpingshort.wav` | Same | "Jingle Bells" chorus (public domain, 1857) played as pitched notes `PlaybackSpeed = 2^(semitone/12)`, 152 BPM, 4-voice pool, `InverseTapered` RollOffMin 24 / Max 120 → audible within ~120 studs of `RockefellerPlazaChristmasTree` (fallback `CentralParkChristmasTree`), silent beyond |
| Engine loop (2D while seated) | `rbxasset://sounds/action_footsteps_plastic.mp3` | Shipped in Studio `content/sounds` | Looped, PlaybackSpeed 0.5 × (1 + 1.4 × speedRatio) → 0.5–1.2, EQ Low +8 / High −18, Volume 0.10 idle → 0.24 at 90 mph; speedRatio = `LocalPlayer.VehicleSpeedMPH / 90`. Bounded ratio = low chug, never a rising whine |
| Engine loop fallback | `rbxasset://sounds/bass.mp3` | As above | PlaybackSpeed 0.6 base |

Settings hooks (LocalPlayer attributes): `SFXVolume` (existing mute toggle; 0 silences everything),
`AmbientVolume`, `MusicVolume`, `EngineVolume` (0–1, default 1). `SoundService.AmbientReverb = City`.

### Existing one-shot foley (`CameraAndFXController.client.luau`, `DestructionService`, `DestructionSmashClient`, `OnboardingTutorialUI`)

| Asset | Used for |
|---|---|
| `rbxasset://sounds/electronicpingshort.wav` | Casino coin chime, tutorial step ding |
| `rbxasset://sounds/snap.mp3` | Wood / crate crack |
| `rbxasset://sounds/clickfast.wav` | Glass tick layer |
| `rbxasset://sounds/metal.ogg` | Metal clatter, tier-resistance clink |
| `rbxasset://sounds/switch.wav` | Thud layers |
| `rbxasset://sounds/action_swim.mp3` | Hydrant / water splash |
| `rbxasset://sounds/bass.mp3` | Explosion body |

All are Roblox legacy built-ins; the 2026-11-08 Studio logs show zero `Failed to load sound` lines for them.

### Round 3 per-material smash foley (`DestructionService.spawnFamilyVfx`, server-side 3D, `InverseTapered` 12/110 studs)

Only IDs already in the table above are used — no new assets. Family comes from `MaterialPalette.dominantFamily`.

| Family | Sound(s) | Processing |
|---|---|---|
| Glass | `rbxasset://sounds/clickfast.wav` ×3 | PlaybackSpeed 1.55 → 1.8 → 2.05 at 0 / 70 / 150 ms, Volume 0.28 → 0.20 (rising tinkle) |
| Metal | `rbxasset://sounds/metal.ogg` | PlaybackSpeed 0.8, Volume 0.30 (clang; the attacker also hears the client MetalClatter layer) |
| Snow | `rbxasset://sounds/switch.wav` | PlaybackSpeed 0.45, Volume 0.22 (soft whump) |
| Concrete | `rbxasset://sounds/switch.wav` | PlaybackSpeed 0.55, Volume 0.30 (thud) |
| Neon | `rbxasset://sounds/electronicpingshort.wav` ×3 then `rbxasset://sounds/switch.wav` | 0.55 / 0.50 / 0.60 at 0 / 130 / 260 ms (buzz) → 0.7 at 400 ms (pop) |
| Wood | — | server adds none; the client `WoodSnap` layer (`snap.mp3` + `clickfast.wav`) already plays for the attacker |
| Other | — | puff only |

`DestructionOccurred` payload now carries `materialFamily` so `CameraAndFXController` can switch its 2D layer on it
instead of the prop-name heuristic (today a smashed snowman still gets the client MetalClatter).

## Textures / images / materials

None of our own. As of Round 4 no script references an image / decal / texture ID
(`rg 'rbxassetid://|rbxasset://textures'` over `Roblox/src` returns nothing). If NPC faces move to
`rbxasset://textures/face.png` (Roblox built-in), add it here.

No skybox textures are used: the overcast sky is Atmosphere + volumetric `Clouds` (see
`GraphicsAndAtmosphereService`), so there are no external sky IDs to license or moderate.

### Round 4 (D1) — MaterialVariant skipped; Use2022Materials on

**Decision: do not add `MaterialVariant` instances.** A MaterialVariant needs ColorMap / NormalMap /
RoughnessMap / MetalnessMap content IDs. We have no licensed, Studio-verified PBR IDs for this project
(Creator Store IDs were not loadable offline on the build Mac in Round 2, and an unverified ID is a
`Failed to load` in the log with a pink/black material — worse than the built-in look). Lighting is
`Technology=Future` (XML token 4), which already samples the engine's built-in 2022 material pack when
`MaterialService.Use2022Materials` is true.

What shipped instead (0 new asset IDs, 0 part-budget cost):

* `MaterialService.Use2022Materials = true` in `tools/build_rbxlx.py` (`build_material_service_xml`) so
  Edit mode has the pack, and the same assignment inside a `pcall` in
  `GraphicsAndAtmosphereService` so a stale place file cannot leave the 2019 flat materials on.
* Palette tints in `MaterialPalette` tuned for that pack: Snow `(240,244,250)` so the sparkle grain
  survives dusk, WetAsphalt `(14,16,21)` so 2022 aggregate stays near-black, SidewalkConcrete
  `(90,92,98)` so wet-cement grain reads. These are Color tints, not replacement albedos.
* No `MaterialVariant` children under MaterialService. No Lighting writes outside
  `GraphicsAndAtmosphereService`.

If a licensed Roblox-uploaded PBR set is later verified in Studio (`ContentProvider:PreloadAsync`
Success + this register), a MaterialVariant can be added then. Until that ID is in this file, do not.

## Verification checklist for new IDs

1. Add the ID here first with its basis.
2. In Studio Output after a Play session: `rg "Failed to load" <latest Studio log>` must return nothing.
3. If it is a Creator Store ID: confirm the uploader is Roblox (APM) on the asset page and record the URL.

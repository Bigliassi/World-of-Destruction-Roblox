# StreamingEnabled — v1 recommendation (Round 4, D2)

**v1 ships with streaming OFF.** Default `python3 tools/build_rbxlx.py` keeps the legacy
`<token name="StreamingEnabled">1</token>` (engine treats the wrong XML type as a no-op → streaming stays
the engine default, **off**). `python3 tools/build_rbxlx.py --streaming` remains the A/B place only.

Do not flip the default this release. Reasoning is in §6. The `--streaming` flag and the owner one-liners
in §4 stay so a post-v1 flip is a one-line XML change plus the listed ModelStreamingMode sets.

## 1. Build flag

| Build | Workspace XML written | Meaning |
|---|---|---|
| `python3 tools/build_rbxlx.py` | `<token name="StreamingEnabled">1</token>` (legacy line, byte-for-byte) | **Unchanged.** Note: `StreamingEnabled` is a `bool` in the Roblox API; a `token` element is the wrong XML type. Roblox's XML loader skips a property whose element type does not match, so this line is almost certainly a no-op and the default build runs with streaming **off** (the engine default). Nobody has confirmed this in Studio yet — the tester should read `workspace.StreamingEnabled` in the command bar on the default build and write the answer here. |
| `python3 tools/build_rbxlx.py --streaming` | `<bool name="StreamingEnabled">true</bool>` `<int name="StreamingMinRadius">256</int>` `<int name="StreamingTargetRadius">1024</int>` | Streaming on. 256 studs always resident around the character/camera (1.4 blocks at 180 studs/block), target 1024 (5.7 blocks). `StreamingIntegrityMode` left at the engine default (Disabled) so a stalled stream never freezes the car. |

Both variants are validated as well-formed XML by the build; `ast.parse` of the script is clean.

## 2. How streaming changes what a client script can see

* Only `BasePart`s (and `Model`s that contain them) stream. `Folder`s, `Attribute`s on Folders, `RemoteEvent`s,
  `Terrain` properties and `Lighting` replicate at join as before. `Workspace.LeoCity` (Folder) and its `Roads` /
  `Buildings` / `DestructibleProps` / `TrafficLights` / `InteractiveZones` folders always exist on the client; their
  **parts** may be missing beyond the stream radius.
* `ModelStreamingMode`:
  * `Default` (== `Nonatomic`): the Model object and its non-spatial descendants are sent at join; its parts stream
    in/out individually. `model.PrimaryPart` / `model:FindFirstChild("Chassis")` can be **nil** on a far model.
  * `Atomic`: whole model in or out together (parts never half-present).
  * `Persistent`: sent at join, never streamed out. Use for anything a client script animates / reads every frame
    regardless of distance.
* `CollectionService:GetTagged(...)` on the client only returns streamed-in instances; `GetInstanceAddedSignal`
  fires as they arrive (the map's `registerDestructible` already handles both — see §3).
* Terrain streams too, but the region around the character/camera is always resident, so the hover raycast
  (`VehicleClientController`, Exclude filter, Terrain not excluded) always has snow/asphalt under the car.

## 3. Client audit — every `LeoCity` / city-folder lookup in `StarterGui` + `StarterPlayerScripts`

| Script | Lookup | Streaming verdict |
|---|---|---|
| `AmbientAudioController` | `Workspace:FindFirstChild("LeoCity") or WaitForChild("LeoCity", 15)` then `FindFirstChild("RockefellerPlazaChristmasTree", true)` every 3 s for ≤ 90 s | **OK.** Timeout on the folder so a late WorldBuilder cannot Infinite-yield. Spawn is 50 studs from the tree (inside 256). The music-box host part is client-created and parented to `Workspace`, so it keeps playing when the tree streams out. |
| `GameHUD` | `Workspace:FindFirstChild("LeoCity")` → `ManhattanMissionZones:GetChildren()` for blips | **OK** (folder-level; zone positions come from attributes / zone CFrames read when present; blips simply hide for zones that are not streamed). |
| `DestructionSmashClient` | `LeoCity:FindFirstChild("DestructibleProps")` / `TrafficLights` to resolve the hit prop's root | **OK** — only runs on parts the car touched (streamed in by definition). |
| `MissionMapAndVisualGuideUI` | `GetTagged("Destructible")` + `GetInstanceAddedSignal/RemovedSignal` into the spatial grid; `GetTagged("GaragePad")` / `"SpeedShopPad"` | **OK** — add/remove signals keep the grid in sync as props stream. **Watch:** the garage-pad lookup is a one-shot; with streaming the pad (Neon part, far from spawn) may not exist yet → the guide arrow has no target until it streams in. Recommend `GetInstanceAddedSignal("GaragePad")` fallback (Engineer C). |
| `OnboardingTutorialUI` | crate ring / highlight positions from server attributes | **OK** (crates are 25 studs from spawn). |
| `VehicleClientController` | `Workspace:FindFirstChild("Vehicles")` / `ParkedVehicles` for the raycast Exclude list; `GetTagged("AITrafficVehicle")` for dusk headlight SpotLights; `GetTagged("Vehicle")` | **OK** for the filter (folders). Headlights: only near AI cars are streamed, which is exactly the set that gets client SpotLights. Far AI cars have no parts → `model.PrimaryPart` nil → guard already present (`if root then`). |
| `PedestrianAnimClient` (B2) | `GetTagged("NPCPedestrian")` each tick | **OK by construction** (only streamed-in peds animate). Needs the `GetInstanceAddedSignal` path if it caches the list — Engineer B to confirm. |
| `OnFootController`, `CrossPlatformController` | `GetTagged("Vehicle")` nearest-car for the enter prompt | **OK** — nearest car is near. |
| `CameraAndFXController` | `Workspace:WaitForChild("WoDDriveCoins", 30)` (Folder created by C1); camera occlusion ignore list by name (`Baseplate`, `Terrain`, `LeoCity`) | **OK** — folder, not a part. |
| `ClientWeatherAndQualityController` | `Workspace.Terrain:FindFirstChildOfClass("Clouds")` | **OK** — Clouds is a Terrain child, not streamed. |
| `CharacterCreatorAndWardrobeUI`, `ViralRewardsAndRebirthUI`, `SpeedShopUI`, `HomeMenuAndSettingsUI`, `TutorialAndGuideUI` | Remotes / PlayerGui only | **N/A.** |

No client script does `WaitForChild("<part name>")` on a `LeoCity` descendant, so the `--streaming` build should log
**zero** `Infinite yield possible` lines from our code.

Server-side passes (`WeatherTimeService` wet-street + window pass, `DestructionService` sweeps, `OnboardingTutorialService`
crate Highlights) see the whole world and are unaffected.

## 4. `ModelStreamingMode` — where to set it (owners)

Engineer D creates none of these models and **does not set `ModelStreamingMode` in anyone else's files**.
One line after each `Instance.new("Model")` (owners apply; current line numbers as of Round 4):

| Model | Created in | Why Persistent |
|---|---|---|
| Player cars (`model.Name = cfg.Id`) | `ReplicatedStorage/Shared/VehicleCatalog.luau:1308` (`BuildVehicle`) — parented by `VehicleService` into `Workspace.Vehicles` | The client controller drives it every frame and the chase camera targets `PrimaryPart`; must never half-stream. |
| AI traffic (`"AI_" .. vehicleType`) | `ServerScriptService/TrafficAndNPCAIService.script.luau:283` → `Workspace.AITraffic` | Server moves them with `CFrame` writes; `Atomic` first (150 cars). `Persistent` only if Atomic pops at 256 studs. |
| Pedestrians (`"Citizen_" .. role`, near/far rigs `FarRig`) | `TrafficAndNPCAIService.script.luau:1088` (far rig), `:1269` (citizen model), `NPCAppearanceFactory.luau:219` (near rig) → `Workspace.AIPedestrians` | Client anim keys on the `NPCPedestrian` tag; `Atomic` so a ped never appears as a floating head. |
| Showroom display cars | `WorldBuilderService.script.luau` `buildShowroomCar` (~1365, after `model.Parent = sr.folder`) | Visible from spawn; `Persistent` so the gold Highlight never vanishes while the player watches from the road. |
| Speed shop + garage pad | `WorldBuilderService.script.luau:1767` (`buildSpeedShop`) | Pad is the purchase gate; `Persistent` so the map arrow / OnGaragePad test never miss it. |
| Tier gates | `WorldBuilderService.script.luau:1581` (`buildTierGate`) | Client bounce + padlock key off the tagged barrier; `Persistent`. |
| Harbor boats (`"AIHarborBoat_" .. idx`) | `TrafficAndNPCAIService.script.luau:817` | `Atomic`; far from spawn, fine to stream. |
| Concert dancers / partygoers | `TrafficAndNPCAIService.script.luau:1554` | `Atomic`. |

Parked cars, props, facades, skyline backdrop, street furniture: leave `Default` — that is where the memory saving comes from.

## 5. Tester A/B procedure

1. `python3 tools/build_rbxlx.py --streaming` → open the place → F5 → PLAY. In the command bar: `print(workspace.StreamingEnabled, workspace.StreamingMinRadius, workspace.StreamingTargetRadius)` → expect `true 256 1024`.
2. Drive 2 minutes: plaza → Grand Central Ave north → Central Park (snow terrain) → harbor (river water) → back.
3. Grep the log for `Infinite yield`, `is not a valid member`, `attempt to index nil` — all must be zero. Record `[WorldBuilder] parts=` (unchanged by streaming) and client memory (`Stats:GetTotalMemoryUsageMb()` or the F9 Memory tab) against the default build.
4. Watch for: a green/red Highlight on nothing (prop streamed out while highlighted), a pedestrian with missing limbs (needs `Atomic`), headlights on an invisible car, the guide arrow pointing at nothing (garage pad not yet streamed), terrain snow popping in at the park edge (raise `StreamingMinRadius` to 320 if visible from the road).
5. Repeat the same route on the default build; the two builds must look identical within 256 studs.

Rebuild without the flag afterwards so the committed `WorldOfDestruction.rbxlx` stays the default build.

## 6. v1 recommendation: **SHIP OFF**

Studio A/B (2 min `--streaming` vs default, memory via `Stats:GetTotalMemoryUsageMb`) has **not** been run —
the Mac has been on the lock screen for three rounds, and no tester clip of the 13:56 build exists. Memory
numbers are therefore unknown. That alone is enough to keep the default off, and there are three code reasons
not to flip without the owner one-liners in §4 landing first:

1. **Player cars are still `Default`/`Nonatomic`.** The chase camera and `VehicleClientController` write
   `PrimaryPart` every frame. Streaming the local car's body parts out (or in half) is an `Infinite yield` /
   nil-chassis crash. `Persistent` is a one-liner in `VehicleCatalog.luau:1308` (Engineer B) and is not in yet.
2. **Garage pad lookup is still a one-shot `GetTagged` on the client** (`MissionMapAndVisualGuideUI`). With
   streaming the Neon pad can be missing at join if the player spawns anywhere but the plaza; the guide arrow
   has no target. Engineer C: `CollectionService:GetInstanceAddedSignal("GaragePad")` fallback.
3. **Highlight budget is already tight** (pad glow, mission outlines ≤ 8, showroom gold, glass-flash now
   capped at 4). A streamed-out Adornee leaves a Highlight on nothing — the tester's plaza-frame count is
   the gate for turning streaming on, and that frame has not been captured.

What D did own and changed for streaming-readiness:

* `AmbientAudioController`: `Workspace:WaitForChild("LeoCity", 15)` so a late folder cannot Infinite-yield
  (the tree search already timed out at 90 s; this closes the folder itself).
* `ClientWeatherAndQualityController`: `WaitForChild("PlayerGui", 15)` (not a LeoCity part; same timeout
  hygiene). No LeoCity part WaitForChild exists in D's client scripts.
* `ModelStreamingMode` is **not** set in Graphics / MaterialPalette / WeatherTime / ClientWeather /
  DestructionService / `build_rbxlx.py`. Those files create no city Models.

### One-line changes for other owners (copy-paste)

Engineer B, `VehicleCatalog.luau` immediately after `local model = Instance.new("Model")` (~1308):

```lua
pcall(function() (model :: any).ModelStreamingMode = Enum.ModelStreamingMode.Persistent end)
```

Engineer A, `TrafficAndNPCAIService.script.luau` after each `Instance.new("Model")` for AI cars (283),
harbor boats (817), far rigs (1088), citizens (1269), dancers (1554), and `NPCAppearanceFactory.luau:219`:

```lua
pcall(function() (m :: any).ModelStreamingMode = Enum.ModelStreamingMode.Atomic end)
```

Engineer A, `WorldBuilderService.script.luau` after parenting a showroom car (~1365), after
`m.Name = "SpeedShop"` (1768), and after `m.Name = "TierGate"..` (1583):

```lua
pcall(function() (m :: any).ModelStreamingMode = Enum.ModelStreamingMode.Persistent end)
```

Engineer C, `MissionMapAndVisualGuideUI`: if `GetTagged("GaragePad")` is empty, also listen to
`CollectionService:GetInstanceAddedSignal("GaragePad")` so the guide arrow survives a streamed join.

Flip the default in `build_rbxlx.py` (`workspace_streaming_xml` / argparse default) only after those
one-liners land **and** the tester records 2 min `--streaming` with 0 `Infinite yield` and a client-memory
number at or below the default build. Until then v1 stays off.

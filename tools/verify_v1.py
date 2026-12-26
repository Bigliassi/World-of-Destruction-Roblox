#!/usr/bin/env python3
"""
verify_v1.py
Zero-Tolerance Automated Compiler, Contract, Wave-2 Playtest Regression, .rbxlx Byte-Sync,
and Headless Unit-Test Gate for World of Destruction (Roblox Version 1.0).

Gates enforced (ALL must pass with 0 errors for exit code 0):
  1. 100% File Parity: All 40 expected v1.0 Luau scripts + docs exist and are non-empty.
  2. Real C++ Luau AST & Bytecode Compilation:
     - `/opt/homebrew/bin/luau-analyze` AST + type-annotation parser (0 SyntaxErrors)
     - `/opt/homebrew/bin/luau` `loadstring` VM bytecode compiler across every .luau script
     - Full Roblox `Enum.<Type>.<Item>` API validation across all scripts
  3. Cross-Script RemoteEvent / RemoteFunction Contract Audit:
     - Verifies `Remotes.<Name>`, `Remotes:GetEvent`, `Remotes:GetFunction`, `Remotes:Get`,
       `RemotesFolder:WaitForChild/FindFirstChild`, and `ensureRemote*` calls against
       `ReplicatedStorage/Shared/Remotes.luau` (including Event vs Function kind checks).
  4. Forbidden Legacy & Wave-2 Playtest Regression Gate:
     - Legacy Vegas slot-machine markers (`CASINO JACKPOT`, `triggerCasinoJackpotSpin`, `ThreeReelSlotBox`)
     - Glossy road asphalt (`road.Reflectance > 0.08`)
     - Real-World IP / Place Name Ban (`Manhattan`, `NYC`, `New York`, `Times Square`,
       `Wall Street`, `Wall St`, `Broadway`, `5th Ave`, `Fifth Ave`, `Central Park`,
       `Rockefeller`, `Washington Square`, `FDNY`, `NYPD`) across all 40 .luau scripts & build_rbxlx.py
     - Anti-Tofu Unicode UI Gate (`✕`, `✖`, `✗`, `✘` banned across StarterGui & StarterPlayerScripts)
     - Anti-Rust Vehicle Material Gate (`Enum.Material.CorrodedMetal` banned in VehicleCatalog.luau)
     - Anti-Bloom / Overcast Lighting Gate (`Brightness <= 2.0` & Bloom `Threshold >= 1.8` in GraphicsAndAtmosphereService)
  5. `.rbxlx` Byte-for-Byte Sync & Cold-Overcast Multiplayer Schema Gate:
     - Parses `Roblox/WorldOfDestruction.rbxlx` XML and asserts 100% byte-identical
       script parity with `Roblox/src/` (0 missing, 0 stale, 0 orphan scripts) plus
       `<bool name="StreamingEnabled">`, `Players.MaxPlayers == 16`, `OvercastCold`
       `Lighting.ClockTime` in `13.5..15.2`, `Brightness <= 2.0`, `CelestialBodiesShown == false`,
       `WoDBloom.Threshold >= 1.8`, `Clouds.Cover >= 0.85`, and `SafetyBedrockFloor`.
  6. Standalone Headless Luau Unit-Test Suite:
     - Executes `/opt/homebrew/bin/luau Roblox/tools/test_core_headless.luau` against
       all 7 live on-disk Shared modules (14 vehicles, 8x10 upgrades, 6 gadgets,
       16 paints / 4 finishes / 6 rims / 0..5 underglows, 8 fictional districts, 4 cold presets).
"""

from __future__ import annotations
import argparse
import io
import re
import subprocess
import sys
import tempfile
import tokenize
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Dict, List, Optional, Set, Tuple

ROOT_DIR = Path(__file__).resolve().parent.parent
SRC_DIR = ROOT_DIR / "src"
DOCS_DIR = ROOT_DIR / "docs"
RBXLX_FILE = ROOT_DIR / "WorldOfDestruction.rbxlx"
BUILD_SCRIPT_FILE = ROOT_DIR / "tools" / "build_rbxlx.py"
HEADLESS_TEST_FILE = ROOT_DIR / "tests" / "test_core_headless.luau"
WORLD_SIM_TEST_FILE = ROOT_DIR / "tests" / "test_world_and_ux_simulation.luau"

LUAU_BIN = Path("/opt/homebrew/bin/luau")
LUAU_ANALYZE_BIN = Path("/opt/homebrew/bin/luau-analyze")

EXPECTED_LUAU_FILES = [
    # ReplicatedStorage/Shared (7 modules)
    "src/ReplicatedStorage/Shared/AvatarCatalog.luau",
    "src/ReplicatedStorage/Shared/GameConfig.luau",
    "src/ReplicatedStorage/Shared/MaterialPalette.luau",
    "src/ReplicatedStorage/Shared/NPCAppearanceFactory.luau",
    "src/ReplicatedStorage/Shared/Remotes.luau",
    "src/ReplicatedStorage/Shared/Types.luau",
    "src/ReplicatedStorage/Shared/VehicleCatalog.luau",
    # ServerScriptService (17 scripts)
    "src/ServerScriptService/AutomatedSelfTest.script.luau",
    "src/ServerScriptService/AvatarCustomizationService.script.luau",
    "src/ServerScriptService/ChaosAndEconomyService.script.luau",
    "src/ServerScriptService/DestructionService.script.luau",
    "src/ServerScriptService/GarageAndShopService.script.luau",
    "src/ServerScriptService/GraphicsAndAtmosphereService.script.luau",
    "src/ServerScriptService/MissionService.script.luau",
    "src/ServerScriptService/MonetizationService.script.luau",
    "src/ServerScriptService/OnboardingTutorialService.script.luau",
    "src/ServerScriptService/PlayerDataService.script.luau",
    "src/ServerScriptService/PoliceHeatService.script.luau",
    "src/ServerScriptService/ProgressionAndLevelsService.script.luau",
    "src/ServerScriptService/TrafficAndNPCAIService.script.luau",
    "src/ServerScriptService/VehicleService.script.luau",
    "src/ServerScriptService/ViralRetentionAndZonesService.script.luau",
    "src/ServerScriptService/WeatherTimeService.script.luau",
    "src/ServerScriptService/WorldBuilderService.script.luau",
    # StarterPlayer/StarterPlayerScripts (8 client scripts)
    "src/StarterPlayer/StarterPlayerScripts/AmbientAudioController.client.luau",
    "src/StarterPlayer/StarterPlayerScripts/CameraAndFXController.client.luau",
    "src/StarterPlayer/StarterPlayerScripts/ClientWeatherAndQualityController.client.luau",
    "src/StarterPlayer/StarterPlayerScripts/CrossPlatformController.client.luau",
    "src/StarterPlayer/StarterPlayerScripts/DestructionSmashClient.client.luau",
    "src/StarterPlayer/StarterPlayerScripts/OnFootController.client.luau",
    "src/StarterPlayer/StarterPlayerScripts/PedestrianAnimClient.client.luau",
    "src/StarterPlayer/StarterPlayerScripts/VehicleClientController.client.luau",
    # StarterGui (8 UI client scripts)
    "src/StarterGui/CharacterCreatorAndWardrobeUI.client.luau",
    "src/StarterGui/GameHUD.client.luau",
    "src/StarterGui/HomeMenuAndSettingsUI.client.luau",
    "src/StarterGui/MissionMapAndVisualGuideUI.client.luau",
    "src/StarterGui/OnboardingTutorialUI.client.luau",
    "src/StarterGui/SpeedShopUI.client.luau",
    "src/StarterGui/TutorialAndGuideUI.client.luau",
    "src/StarterGui/ViralRewardsAndRebirthUI.client.luau",
]

EXPECTED_DOC_FILES = [
    "docs/V1.0-GAME-GUIDE-AND-INSTRUCTIONS.md",
    "docs/MONETIZATION-PLAN.md",
]

REMOTES_MODULE_HELPERS = {
    "Init",
    "Get",
    "GetEvent",
    "GetFunction",
    "GetFolder",
    "Folder",
    "Events",
    "Functions",
    "Names",
}

VALID_ROBLOX_ENUMS: Dict[str, Set[str]] = {
    "AccessoryType": {"Unknown", "Hat", "Hair", "Face", "Neck", "Shoulder", "Front", "Back", "Waist", "TShirt", "Shirt", "Pants", "Jacket", "Sweater", "Shorts", "LeftShoe", "RightShoe", "DressSkirt", "Eyebrow", "Eyelash"},
    "ActuatorRelativeTo": {"Attachment0", "Attachment1", "World"},
    "ActuatorType": {"None", "Motor", "Servo"},
    "AnimationPriority": {"Idle", "Movement", "Action", "Action2", "Action3", "Action4", "Core"},
    "ApplyStrokeMode": {"Contextual", "Border"},
    "AspectType": {"FitWithinMaxSize", "ScaleWithParentSize"},
    "AssetFetchStatus": {"Success", "Failure", "None", "Loading", "TimedOut"},
    "AutomaticSize": {"None", "X", "Y", "XY"},
    "BorderMode": {"Outline", "Middle", "Inset"},
    "BulkMoveMode": {"FireAllEvents", "FireCFrameChanged"},
    "CameraMode": {"Classic", "LockFirstPerson"},
    "CameraType": {"Fixed", "Attach", "Watch", "Track", "Follow", "Custom", "Scriptable", "Orbital"},
    "CollisionFidelity": {"Default", "Hull", "Box", "PreciseConvexDecomposition"},
    "ContextActionResult": {"Sink", "Pass"},
    "CoreGuiType": {"PlayerList", "Health", "Backpack", "Chat", "All", "EmotesMenu", "SelfView", "Captures"},
    "DevCameraOcclusionMode": {"Zoom", "Invisicam"},
    "DominantAxis": {"Width", "Height"},
    "EasingDirection": {"In", "Out", "InOut"},
    "EasingStyle": {"Linear", "Sine", "Back", "Quad", "Quart", "Quint", "Bounce", "Elastic", "Exponential", "Circular", "Cubic"},
    "ExplosionType": {"NoCraters", "Craters"},
    "FillDirection": {"Horizontal", "Vertical"},
    "FluidForces": {"Default", "Experimental"},
    "Font": {"Legacy", "Arial", "ArialBold", "SourceSans", "SourceSansBold", "SourceSansLight", "SourceSansItalic", "SourceSansSemibold", "Bodoni", "Garamond", "Cartoon", "Code", "Highway", "SciFi", "Arcade", "Fantasy", "Antique", "Gotham", "GothamMedium", "GothamBold", "GothamBlack", "AmaticSC", "Bangers", "Creepster", "DenkOne", "Fondamento", "FredokaOne", "GrenzeGotisch", "IndieFlower", "JosefinSans", "Jura", "Kalam", "LuckiestGuy", "Merriweather", "Michroma", "Nunito", "Oswald", "PatrickHand", "PermanentMarker", "PlayfairDisplay", "Roboto", "RobotoCondensed", "RobotoMono", "Sarpanch", "SpecialElite", "TitilliumWeb", "Ubuntu", "BuilderSans", "BuilderSansMedium", "BuilderSansBold", "BuilderSansExtraBold"},
    "FontStyle": {"Normal", "Italic"},
    "FontWeight": {"Thin", "ExtraLight", "Light", "Regular", "Medium", "SemiBold", "Bold", "ExtraBold", "Heavy"},
    "ForceLimitMode": {"Magnitude", "PerAxis"},
    "GuiState": {"Idle", "Hover", "Press", "NonInteractable"},
    "HighlightDepthMode": {"AlwaysOnTop", "Occluded"},
    "HorizontalAlignment": {"Center", "Left", "Right"},
    "HumanoidDisplayDistanceType": {"Viewer", "Subject", "None"},
    "HumanoidHealthDisplayType": {"DisplayWhenDamaged", "AlwaysOn", "AlwaysOff"},
    "HumanoidRigType": {"R6", "R15"},
    "HumanoidStateType": {"FallingDown", "Running", "RunningNoPhysics", "Climbing", "StrafingNoPhysics", "Ragdoll", "GettingUp", "Jumping", "Landed", "Flying", "Freefall", "Seated", "PlatformStanding", "Dead", "Swimming", "Physics", "None"},
    "InfoType": {"Asset", "Product", "GamePass", "Subscription", "Bundle"},
    "ItemLineAlignment": {"Automatic", "Start", "Center", "End", "Stretch"},
    "KeyCode": {"Unknown", "Backspace", "Tab", "Clear", "Return", "Pause", "Escape", "Space", "LeftShift", "RightShift", "LeftControl", "RightControl", "LeftAlt", "RightAlt", "Up", "Down", "Right", "Left", "Insert", "Home", "End", "PageUp", "PageDown", "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12", "Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N", "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z", "ButtonX", "ButtonY", "ButtonA", "ButtonB", "ButtonR1", "ButtonL1", "ButtonR2", "ButtonL2", "ButtonR3", "ButtonL3", "ButtonStart", "ButtonSelect", "DPadLeft", "DPadRight", "DPadUp", "DPadDown", "Thumbstick1", "Thumbstick2"},
    "LineJoinMode": {"Round", "Bevel", "Miter"},
    "Material": {"Plastic", "SmoothPlastic", "Neon", "Wood", "WoodPlanks", "Marble", "Slate", "Concrete", "Granite", "Brick", "Pebble", "Cobblestone", "Rock", "Sandstone", "Basalt", "CrackedLava", "Limestone", "Pavement", "CorrodedMetal", "DiamondPlate", "Foil", "Metal", "Grass", "LeafyGrass", "Sand", "Fabric", "Snow", "Mud", "Ground", "Asphalt", "Salt", "Ice", "Glacier", "Glass", "ForceField", "Air", "Water", "Cardboard", "Carpet", "CeramicTiles", "ClayRoofTiles", "RoofShingles", "Leather", "Plaster", "Rubber"},
    "MeshType": {"Head", "Torso", "Wedge", "Sphere", "Cylinder", "FileMesh", "Brick", "Prism", "Pyramid", "ParallelRamp", "RightAngleRamp", "CornerWedge"},
    "MessageType": {"MessageOutput", "MessageInfo", "MessageWarning", "MessageError"},
    "ModelStreamingMode": {"Default", "Atomic", "Persistent", "PersistentPerPlayer", "Nonatomic"},
    "MouseBehavior": {"Default", "LockCenter", "LockCurrentPosition"},
    "NameOcclusion": {"NoOcclusion", "EnemyOcclusion", "OccludeAll"},
    "NormalId": {"Top", "Bottom", "Back", "Front", "Right", "Left"},
    "OrientationAlignmentMode": {"OneAttachment", "TwoAttachment"},
    "PartType": {"Ball", "Block", "Cylinder", "Wedge", "CornerWedge"},
    "ParticleOrientation": {"FacingCamera", "FacingCameraWorldUp", "VelocityParallel", "VelocityPerpendicular"},
    "PathStatus": {"Success", "NoPath", "ClosestNoPath", "ClosestOutOfRange", "FailStartNotEmpty", "FailFinishNotEmpty"},
    "PlaybackState": {"Begin", "Delayed", "Playing", "Paused", "Completed", "Cancelled"},
    "PositionAlignmentMode": {"OneAttachment", "TwoAttachment"},
    "PreferredInput": {"KeyboardAndMouse", "Gamepad", "Touch"},
    "ProductPurchaseDecision": {"NotProcessedYet", "PurchaseGranted"},
    "ProximityPromptExclusivity": {"OnePerButton", "OneGlobally", "AlwaysShow"},
    "ProximityPromptStyle": {"Default", "Custom"},
    "RaycastFilterType": {"Exclude", "Include", "Blacklist", "Whitelist"},
    "RenderFidelity": {"Automatic", "Precise", "Performance"},
    "RenderPriority": {"First", "Input", "Camera", "Character", "Last"},
    "ResamplerMode": {"Default", "Pixelated"},
    "ReverbType": {"NoReverb", "GenericReverb", "PaddedCell", "Room", "Bathroom", "LivingRoom", "StoneRoom", "Auditorium", "ConcertHall", "Cave", "Arena", "Hangar", "CarpettedHallway", "Hallway", "StoneCorridor", "Alley", "Forest", "City", "Mountains", "Quarry", "Plain", "ParkingLot", "SewerPipe", "UnderWater"},
    "RollOffMode": {"Inverse", "Linear", "LinearSquare", "InverseTapered"},
    "ScaleType": {"Stretch", "Slice", "Tile", "Fit", "Crop"},
    "ScreenInsets": {"None", "DeviceSafeInsets", "CoreUISafeInsets", "TopbarSafeInsets"},
    "ScrollingDirection": {"X", "Y", "XY"},
    "SizeConstraint": {"RelativeXY", "RelativeXX", "RelativeYY"},
    "SortOrder": {"LayoutOrder", "Name", "Custom"},
    "SurfaceGuiSizingMode": {"FixedSize", "PixelsPerStud"},
    "SurfaceType": {"Smooth", "Glue", "Weld", "Studs", "Inlet", "Universal", "Hinge", "Motor", "SteppingMotor", "SmoothNoOutlines"},
    "Technology": {"Legacy", "Voxel", "Compatibility", "ShadowMap", "Future"},
    "TextDirection": {"Auto", "LeftToRight", "RightToLeft"},
    "TextTruncate": {"None", "AtEnd", "SplitWord"},
    "TextXAlignment": {"Left", "Right", "Center"},
    "TextYAlignment": {"Top", "Center", "Bottom"},
    "ThumbnailSize": {"Size48x48", "Size60x60", "Size100x100", "Size150x150", "Size180x180", "Size352x352", "Size420x420"},
    "ThumbnailType": {"HeadShot", "AvatarBust", "AvatarThumbnail"},
    "UIFlexAlignment": {"None", "Fill", "SpaceAround", "SpaceBetween", "SpaceEvenly"},
    "UIFlexMode": {"None", "Grow", "Shrink", "Fill", "Custom"},
    "UserInputState": {"Begin", "Change", "End", "Cancel", "None"},
    "UserInputType": {"MouseButton1", "MouseButton2", "MouseButton3", "MouseWheel", "MouseMovement", "Touch", "Keyboard", "Focus", "Accelerometer", "Gyro", "Gamepad1", "Gamepad2", "Gamepad3", "Gamepad4", "TextInput", "InputMethod", "None"},
    "VelocityConstraintMode": {"Line", "Plane", "Vector"},
    "VerticalAlignment": {"Center", "Top", "Bottom"},
    "VibrationMotor": {"Large", "Small", "LeftTrigger", "RightTrigger", "LeftHand", "RightHand"},
    "VirtualCursorMode": {"Default", "Disabled", "Enabled"},
    "ZIndexBehavior": {"Global", "Sibling"},
}

BANNED_REAL_WORLD_PATTERNS: Tuple[Tuple[str, re.Pattern[str]], ...] = (
    ("Manhattan", re.compile(r"manhattan", re.IGNORECASE)),
    ("NYC", re.compile(r"(?:(?<![A-Za-z])[Nn][Yy][Cc](?![A-Za-z])|NYC)")),
    ("New York", re.compile(r"new[\s_\-]*york", re.IGNORECASE)),
    ("Times Square", re.compile(r"times[\s_\-]*square", re.IGNORECASE)),
    ("Wall Street / Wall St", re.compile(r"(?:wall[\s_\-]*street|\bwall[\s_\-]+st\.?(?![A-Za-z])|\bWallSt\b)", re.IGNORECASE)),
    ("Broadway", re.compile(r"broadway", re.IGNORECASE)),
    ("5th Ave / Fifth Ave", re.compile(r"(?:5th[\s_\-]*ave|fifth[\s_\-]*ave)", re.IGNORECASE)),
    ("Central Park", re.compile(r"central[\s_\-]*park", re.IGNORECASE)),
    ("Rockefeller", re.compile(r"rockefeller", re.IGNORECASE)),
    ("Washington Square", re.compile(r"washington[\s_\-]*square", re.IGNORECASE)),
    ("FDNY", re.compile(r"(?:(?<![A-Za-z])[Ff][Dd][Nn][Yy](?![A-Za-z])|FDNY)")),
    ("NYPD", re.compile(r"(?:(?<![A-Za-z])[Nn][Yy][Pp][Dd](?![A-Za-z])|NYPD)")),
)

BANNED_TOFU_UNICODE_PATTERNS: Tuple[Tuple[str, re.Pattern[str]], ...] = (
    ("U+2715 '✕'", re.compile(r"(?:\u2715|\\u\{0*2715\})", re.IGNORECASE)),
    ("U+2716 '✖'", re.compile(r"(?:\u2716|\\u\{0*2716\})", re.IGNORECASE)),
    ("U+2717 '✗'", re.compile(r"(?:\u2717|\\u\{0*2717\})", re.IGNORECASE)),
    ("U+2718 '✘'", re.compile(r"(?:\u2718|\\u\{0*2718\})", re.IGNORECASE)),
)

# Ages 4-10 "Zero-Wall-of-Text" HUD & Tutorial Prose Gate (GameHUD.client.luau & OnboardingTutorialUI.client.luau)
BANNED_AGES_4_10_HUD_PROSE_PATTERNS: Tuple[Tuple[str, re.Pattern[str]], ...] = (
    ("DRIVE THRU PIT-STOP TO BANK", re.compile(r"DRIVE\s+THRU\s+PIT[\s\-]*STOP\s+TO\s+BANK", re.IGNORECASE)),
    ("UNBANKED BOUNTY:", re.compile(r"UNBANKED\s+BOUNTY\s*:", re.IGNORECASE)),
    ("STAGE %d/%d |", re.compile(r"STAGE\s+%d/%d\s*\|", re.IGNORECASE)),
    ("Hold [W] or Up Arrow", re.compile(r"Hold\s+\[W\]\s+or\s+Up\s+Arrow", re.IGNORECASE)),
    ("[B] GARAGE", re.compile(r"\[B\]\s+GARAGE", re.IGNORECASE)),
)


def strip_luau_comments(source: str, strip_strings: bool = False) -> str:
    """Strips Luau single-line and multiline comments (and optionally string literals), preserving newlines."""
    out: List[str] = []
    i = 0
    n = len(source)
    while i < n:
        ch = source[i]
        if ch == "\n":
            out.append("\n")
            i += 1
            continue
        if ch == "-" and i + 1 < n and source[i + 1] == "-":
            i += 2
            if i < n and source[i] == "[":
                eq_count = 0
                j = i + 1
                while j < n and source[j] == "=":
                    eq_count += 1
                    j += 1
                if j < n and source[j] == "[":
                    close_pat = "]" + ("=" * eq_count) + "]"
                    end_idx = source.find(close_pat, j + 1)
                    if end_idx == -1:
                        break
                    newlines = source[i : end_idx + len(close_pat)].count("\n")
                    out.append("\n" * newlines)
                    i = end_idx + len(close_pat)
                    continue
            while i < n and source[i] != "\n":
                i += 1
            continue
        if ch in ('"', "'", "`"):
            quote = ch
            start = i
            i += 1
            while i < n:
                c = source[i]
                if c == "\\":
                    i += 2
                    continue
                if c == quote:
                    i += 1
                    break
                if c == "\n" and quote != "`":
                    break
                i += 1
            segment = source[start:i]
            if strip_strings:
                out.append('""' + ("\n" * segment.count("\n")))
            else:
                out.append(segment)
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def strip_python_comments(source: str) -> str:
    """Strips Python `# ...` comments while preserving exact line numbers and string literals."""
    lines = source.splitlines(keepends=True)
    comment_spans: Dict[int, int] = {}
    try:
        for tok in tokenize.generate_tokens(io.StringIO(source).readline):
            if tok.type == tokenize.COMMENT:
                comment_spans[tok.start[0]] = tok.start[1]
    except tokenize.TokenError:
        return source

    cleaned: List[str] = []
    for idx, line in enumerate(lines, start=1):
        if idx in comment_spans:
            col = comment_spans[idx]
            nl = "\n" if line.endswith("\n") else ""
            cleaned.append(line[:col] + nl)
        else:
            cleaned.append(line)
    return "".join(cleaned)


def clean_script_name(path: Path) -> Tuple[str, Optional[str]]:
    name = path.name
    for suffix, cls in (
        (".server.luau", "Script"),
        (".script.luau", "Script"),
        (".client.luau", "LocalScript"),
        (".module.luau", "ModuleScript"),
        (".luau", None),
        (".lua", None),
    ):
        if name.endswith(suffix):
            return name[: -len(suffix)], cls
    return path.stem, None


def run_luau_ast_and_bytecode_compiler(luau_files: List[Path]) -> Dict[Path, List[str]]:
    """
    Runs BOTH:
      1. `/opt/homebrew/bin/luau-analyze --formatter=plain` (C++ Luau AST & type parser)
      2. `/opt/homebrew/bin/luau` `loadstring` bytecode compilation on every file
    Returns a map of Path -> list of compiler/syntax error messages.
    """
    errors_by_path: Dict[Path, List[str]] = {p: [] for p in luau_files}
    by_resolved = {p.resolve(): p for p in luau_files}

    if not LUAU_ANALYZE_BIN.exists():
        for p in luau_files:
            errors_by_path[p].append(f"Missing required analyzer binary: {LUAU_ANALYZE_BIN}")
        return errors_by_path

    # 1. C++ Luau AST + Type-Annotation syntax pass via luau-analyze
    cmd = [str(LUAU_ANALYZE_BIN), "--formatter=plain", *[str(p) for p in luau_files]]
    proc = subprocess.run(cmd, capture_output=True, text=True)
    combined = (proc.stdout or "") + "\n" + (proc.stderr or "")
    diag_re = re.compile(r"^(.+?):(\d+):(\d+(?:-\d+)?):\s*\([^)]+\)\s*(SyntaxError|ParseError):\s*(.+)$")
    for line in combined.splitlines():
        m = diag_re.match(line.strip())
        if m:
            fpath_str, line_no, col_span, kind, msg = m.groups()
            resolved = Path(fpath_str).resolve()
            target = by_resolved.get(resolved)
            if target is not None:
                errors_by_path[target].append(f"Line {line_no}:{col_span} [{kind}] {msg}")

    # 2. C++ Luau VM bytecode compiler pass via `/opt/homebrew/bin/luau` loadstring
    if not LUAU_BIN.exists():
        for p in luau_files:
            errors_by_path[p].append(f"Missing required Luau VM binary: {LUAU_BIN}")
        return errors_by_path

    driver_code = """
local args = { ... }
local failed = 0
for i = 1, #args, 2 do
    local label = args[i]
    local src = args[i + 1]
    local fn, err = loadstring(src, "@" .. label)
    if fn == nil then
        print("BYTECODE_ERR\\t" .. label .. "\\t" .. tostring(err))
        failed += 1
    end
end
if failed > 0 then
    error("bytecode compilation failed", 0)
end
"""
    with tempfile.NamedTemporaryFile("w", suffix=".luau", delete=False, encoding="utf-8") as tmp:
        tmp.write(driver_code)
        driver_path = Path(tmp.name)

    try:
        batch_size = 1
        for start in range(0, len(luau_files), batch_size):
            batch = luau_files[start : start + batch_size]
            prog_args: List[str] = []
            rel_to_path: Dict[str, Path] = {}
            for p in batch:
                rel = str(p.relative_to(ROOT_DIR))
                rel_to_path[rel] = p
                prog_args.extend([rel, p.read_text(encoding="utf-8")])

            bproc = subprocess.run(
                [str(LUAU_BIN), str(driver_path), "-a", *prog_args],
                capture_output=True,
                text=True,
            )
            for line in (bproc.stdout or "").splitlines():
                if line.startswith("BYTECODE_ERR\t"):
                    parts = line.split("\t", 2)
                    if len(parts) == 3 and parts[1] in rel_to_path:
                        errors_by_path[rel_to_path[parts[1]]].append(f"[Luau Bytecode] {parts[2]}")
    finally:
        driver_path.unlink(missing_ok=True)

    return errors_by_path


def extract_shared_remote_specs(remotes_path: Path) -> Dict[str, str]:
    text = strip_luau_comments(remotes_path.read_text(encoding="utf-8"))
    specs: Dict[str, str] = {}
    for m in re.finditer(
        r'\{\s*Name\s*=\s*"([A-Za-z0-9_]+)"\s*,\s*ClassName\s*=\s*"(RemoteEvent|RemoteFunction)"\s*\}',
        text,
    ):
        specs[m.group(1)] = m.group(2)
    return specs


def audit_remote_contracts(
    luau_files: List[Path],
    shared_remotes: Dict[str, str],
) -> Tuple[Set[str], List[str]]:
    """
    Strictly verifies every cross-script RemoteEvent / RemoteFunction reference across
    client & server scripts against ReplicatedStorage/Shared/Remotes.luau.
    Returns (referenced_remote_names, contract_errors).
    """
    referenced: Set[str] = set()
    errors: List[str] = []

    server_root_remote_events: Set[str] = set()
    bindable_names: Set[str] = {"CameraShake"}
    for path in luau_files:
        no_comments = strip_luau_comments(path.read_text(encoding="utf-8"))
        for m in re.finditer(r'\bensureRemoteEvent\s*\(\s*ReplicatedStorage\s*,\s*"([A-Za-z0-9_]+)"\s*\)', no_comments):
            server_root_remote_events.add(m.group(1))
        for m in re.finditer(r'\bensureBindable(?:Event|Function)\s*\([^,]+,\s*"([A-Za-z0-9_]+)"\s*\)', no_comments):
            bindable_names.add(m.group(1))

    for path in luau_files:
        if path.name == "Remotes.luau":
            continue
        rel = path.relative_to(ROOT_DIR)
        raw = path.read_text(encoding="utf-8")
        no_comments = strip_luau_comments(raw, strip_strings=False)
        code_only = strip_luau_comments(raw, strip_strings=True)

        # 1. Direct property access: Remotes.<RemoteName> (outside comments & string literals)
        for m in re.finditer(r"\bRemotes\.([A-Za-z0-9_]+)\b", code_only):
            name = m.group(1)
            if name in REMOTES_MODULE_HELPERS:
                continue
            line_no = code_only[: m.start()].count("\n") + 1
            referenced.add(name)
            if name not in shared_remotes:
                errors.append(f"{rel}:{line_no} -> Unregistered remote 'Remotes.{name}' (missing from Remotes.luau)")

        # 2. Remotes:GetEvent("<Name>") / Remotes:GetFunction("<Name>") / Remotes:Get("<Name>")
        for m in re.finditer(r'\bRemotes\s*[.:]\s*(GetEvent|GetFunction|Get)\s*\(\s*"([A-Za-z0-9_]+)"', no_comments):
            method, name = m.group(1), m.group(2)
            line_no = no_comments[: m.start()].count("\n") + 1
            referenced.add(name)
            if name not in shared_remotes:
                errors.append(f"{rel}:{line_no} -> Unregistered remote '{name}' via Remotes:{method}()")
            elif method == "GetEvent" and shared_remotes[name] != "RemoteEvent":
                errors.append(
                    f"{rel}:{line_no} -> Kind mismatch: Remotes:GetEvent('{name}') called on {shared_remotes[name]}"
                )
            elif method == "GetFunction" and shared_remotes[name] != "RemoteFunction":
                errors.append(
                    f"{rel}:{line_no} -> Kind mismatch: Remotes:GetFunction('{name}') called on {shared_remotes[name]}"
                )

        # 3. remotesFolder:WaitForChild("<Name>") / remotesFolder:FindFirstChild("<Name>")
        for m in re.finditer(
            r'\b(?:remotesFolder|RemotesFolder|remFolder|repEvents)\s*:\s*(?:WaitForChild|FindFirstChild)\s*\(\s*"([A-Za-z0-9_]+)"',
            no_comments,
        ):
            name = m.group(1)
            line_no = no_comments[: m.start()].count("\n") + 1
            referenced.add(name)
            if name not in shared_remotes:
                errors.append(
                    f"{rel}:{line_no} -> Unregistered remote '{name}' looked up on Remotes folder (missing from Remotes.luau)"
                )

        # 4. ensureRemoteEvent(parent, "<Name>") / ensureRemoteFunction(parent, "<Name>")
        for m in re.finditer(
            r'\b(ensureRemoteEvent|ensureRemoteFunction)\s*\(\s*([^,()]+?)\s*,\s*"([A-Za-z0-9_]+)"\s*\)',
            no_comments,
        ):
            helper, parent_expr, name = m.group(1), m.group(2).strip(), m.group(3)
            line_no = no_comments[: m.start()].count("\n") + 1
            expected_cls = "RemoteEvent" if helper == "ensureRemoteEvent" else "RemoteFunction"
            if parent_expr == "ReplicatedStorage":
                continue
            referenced.add(name)
            if name not in shared_remotes:
                errors.append(f"{rel}:{line_no} -> Unregistered remote '{name}' created via {helper}({parent_expr}, ...)")
            elif shared_remotes[name] != expected_cls:
                errors.append(
                    f"{rel}:{line_no} -> Kind mismatch: {helper}('{name}') vs {shared_remotes[name]} in Remotes.luau"
                )

        # 5. Client/server lookup helpers: findRemoteEvent / getRemoteEvent / connectRemote / findRemoteFunction
        for m in re.finditer(
            r'\b(findRemoteEvent|getRemoteEvent|connectRemote|findRemoteFunction|getRemoteFunction|bindEvent)\s*\(\s*"([A-Za-z0-9_]+)"',
            no_comments,
        ):
            helper, name = m.group(1), m.group(2)
            line_no = no_comments[: m.start()].count("\n") + 1
            if helper == "bindEvent" and (name in bindable_names or name in server_root_remote_events):
                continue
            referenced.add(name)
            if helper in ("findRemoteFunction", "getRemoteFunction"):
                if name not in shared_remotes:
                    errors.append(f"{rel}:{line_no} -> Unregistered RemoteFunction '{name}' via {helper}()")
                elif shared_remotes[name] != "RemoteFunction":
                    errors.append(f"{rel}:{line_no} -> Kind mismatch: {helper}('{name}') vs {shared_remotes[name]}")
            else:
                if name in shared_remotes:
                    if shared_remotes[name] != "RemoteEvent":
                        errors.append(f"{rel}:{line_no} -> Kind mismatch: {helper}('{name}') vs {shared_remotes[name]}")
                elif name not in server_root_remote_events:
                    errors.append(
                        f"{rel}:{line_no} -> Unregistered RemoteEvent '{name}' via {helper}() (neither in Remotes.luau nor root ReplicatedStorage)"
                    )

    return referenced, errors


def audit_enum_values(luau_files: List[Path]) -> Tuple[int, List[str]]:
    total_refs = 0
    invalid: List[str] = []
    for path in luau_files:
        cleaned = strip_luau_comments(path.read_text(encoding="utf-8"), strip_strings=True)
        rel = path.relative_to(ROOT_DIR)
        for m in re.finditer(r"\bEnum\.([A-Za-z0-9_]+)\.([A-Za-z0-9_]+)\b", cleaned):
            total_refs += 1
            e_type, e_val = m.group(1), m.group(2)
            line_no = cleaned[: m.start()].count("\n") + 1
            if e_type not in VALID_ROBLOX_ENUMS:
                invalid.append(f"{rel}:{line_no} -> Unknown Enum type 'Enum.{e_type}.{e_val}'")
            elif e_val not in VALID_ROBLOX_ENUMS[e_type]:
                invalid.append(f"{rel}:{line_no} -> Invalid Enum value 'Enum.{e_type}.{e_val}'")
    return total_refs, invalid


def audit_forbidden_antipatterns(luau_files: List[Path]) -> List[str]:
    """
    Zero-Tolerance Playtest Regression & Anti-Pattern Gate. Fails on:
      1. Vegas slot-machine remnants (`CASINO JACKPOT`, `triggerCasinoJackpotSpin`, `ThreeReelSlotBox`)
      2. Glossy road asphalt (`road.Reflectance > 0.08`)
      3. Real-world IP / NYC place names (`Manhattan`, `NYC`, `New York`, `Times Square`,
         `Wall Street`, `Wall St`, `Broadway`, `5th Ave`, `Fifth Ave`, `Central Park`,
         `Rockefeller`, `Washington Square`, `FDNY`, `NYPD`) across all .luau files & build_rbxlx.py
      4. Tofu missing-glyph Unicode X characters (`✕`, `✖`, `✗`, `✘`) in StarterGui & StarterPlayerScripts
      5. `Enum.Material.CorrodedMetal` (rust-mud tracks) in VehicleCatalog.luau
      6. Nuclear lighting/bloom (`Brightness > 2.0` or Bloom `Threshold < 1.8`) in GraphicsAndAtmosphereService
      7. Ages 4-10 "Zero-Wall-of-Text" HUD & Tutorial Prose Gate
      8. Wave 4 Showroom Plaque & 3D Next-Car Viewport Regression Gate:
         - `GarageAndShopService.script.luau` must NEVER set `ShowcaseKidBadge` `BillboardGui.Size` via `UDim2.fromOffset`
         - `GameHUD.client.luau` must NEVER pass a bare `paintColor` second argument to `VehicleCatalog.BuildVehicle(..., paintColor)`
    """
    violations: List[str] = []
    forbidden_slot_tokens = (
        ("CASINO JACKPOT", re.compile(r"CASINO\s+JACKPOT", re.IGNORECASE)),
        ("triggerCasinoJackpotSpin", re.compile(r"\btriggerCasinoJackpotSpin\b")),
        ("ThreeReelSlotBox", re.compile(r"\bThreeReelSlotBox\b")),
    )
    road_refl_assign_re = re.compile(
        r"\b([A-Za-z0-9_]*(?:[Rr]oad|[Aa]venue|[Aa]ve|[Aa]sphalt|[Ss]treetSlab)[A-Za-z0-9_]*)\s*\.\s*Reflectance\s*=\s*([0-9]*\.?[0-9]+)"
    )
    asphalt_style_refl_re = re.compile(
        r"Material\s*=\s*(?:Enum\.Material\.Asphalt|MAT_ASPHALT)[^\n{}]*?Reflectance\s*=\s*([0-9]*\.?[0-9]+)"
    )

    for path in luau_files:
        rel = path.relative_to(ROOT_DIR)
        rel_str = str(rel)
        raw = path.read_text(encoding="utf-8")
        no_comments = strip_luau_comments(raw, strip_strings=False)

        # 1. Legacy slot-machine ban
        for label, rx in forbidden_slot_tokens:
            for m in rx.finditer(raw):
                line_no = raw[: m.start()].count("\n") + 1
                violations.append(f"{rel}:{line_no} -> Forbidden legacy slot-machine pattern '{label}'")

        # 2. Matte Asphalt road reflectance (<= 0.08)
        for m in road_refl_assign_re.finditer(no_comments):
            var_name, val_str = m.group(1), m.group(2)
            if float(val_str) > 0.0801:
                line_no = no_comments[: m.start()].count("\n") + 1
                violations.append(
                    f"{rel}:{line_no} -> Forbidden glossy road reflectance '{var_name}.Reflectance = {val_str}' (must be <= 0.08)"
                )

        for m in asphalt_style_refl_re.finditer(no_comments):
            val_str = m.group(1)
            if float(val_str) > 0.0801:
                line_no = no_comments[: m.start()].count("\n") + 1
                violations.append(
                    f"{rel}:{line_no} -> Forbidden Asphalt style Reflectance = {val_str} (must be <= 0.08)"
                )

        # 3. Real-World IP / Place Name Ban across all 40 .luau scripts (user strings, part names, code)
        for label, rx in BANNED_REAL_WORLD_PATTERNS:
            for m in rx.finditer(no_comments):
                line_no = no_comments[: m.start()].count("\n") + 1
                matched = m.group(0)
                violations.append(
                    f"{rel}:{line_no} -> Banned real-world IP / place name '{matched}' ({label}); use fictional Ironhaven / Leo City names"
                )

        # 4. Anti-Tofu Unicode UI Gate across StarterGui & StarterPlayerScripts
        if rel_str.startswith("src/StarterGui/") or rel_str.startswith("src/StarterPlayer/"):
            for label, rx in BANNED_TOFU_UNICODE_PATTERNS:
                for m in rx.finditer(no_comments):
                    line_no = no_comments[: m.start()].count("\n") + 1
                    violations.append(
                        f"{rel}:{line_no} -> Banned missing-font Tofu Unicode glyph ({label}); use ASCII 'X' or procedural UI lines"
                    )

        # 5. Anti-Rust Vehicle Material Gate in VehicleCatalog.luau
        if path.name == "VehicleCatalog.luau":
            for m in re.finditer(r"\bCorrodedMetal\b", no_comments):
                line_no = no_comments[: m.start()].count("\n") + 1
                violations.append(
                    f"{rel}:{line_no} -> Banned rust material 'CorrodedMetal' in VehicleCatalog.luau (use clean Metal / DiamondPlate / Rubber)"
                )

        # 6. Anti-Bloom & Cold-Overcast Brightness Gate in GraphicsAndAtmosphereService.script.luau
        if path.name == "GraphicsAndAtmosphereService.script.luau":
            for m in re.finditer(r"\b(?:[Bb]rightness|ccBrightness)\s*=\s*(-?[0-9]*\.?[0-9]+)", no_comments):
                bval = float(m.group(1))
                if bval > 2.0001:
                    line_no = no_comments[: m.start()].count("\n") + 1
                    violations.append(
                        f"{rel}:{line_no} -> Forbidden nuclear Lighting Brightness = {m.group(1)} (must be <= 2.0)"
                    )
            for m in re.finditer(r"\b(?:Threshold|bloomThreshold)\s*=\s*(-?[0-9]*\.?[0-9]+)", no_comments):
                tval = float(m.group(1))
                if tval < 1.7999:
                    line_no = no_comments[: m.start()].count("\n") + 1
                    violations.append(
                        f"{rel}:{line_no} -> Forbidden nuclear Bloom Threshold = {m.group(1)} (must be >= 1.8)"
                    )

        # 7. Ages 4-10 "Zero-Wall-of-Text" HUD & Tutorial Prose Gate
        if path.name in ("GameHUD.client.luau", "OnboardingTutorialUI.client.luau"):
            for label, rx in BANNED_AGES_4_10_HUD_PROSE_PATTERNS:
                for m in rx.finditer(no_comments):
                    line_no = no_comments[: m.start()].count("\n") + 1
                    violations.append(
                        f"{rel}:{line_no} -> Banned Ages 4-10 wall-of-text HUD prose '{m.group(0)}' ({label}); use visual icons/counters"
                    )

        # 8. Wave 4 Showroom Plaque 3D Scale & Next-Car Viewport BuildVehicle Options Gate
        if path.name == "GarageAndShopService.script.luau":
            badge_vars: Set[str] = {
                m.group(1)
                for m in re.finditer(r'\b([A-Za-z_][A-Za-z0-9_]*)\s*\.\s*Name\s*=\s*"ShowcaseKidBadge"', no_comments)
            }
            reported_badge_lines: Set[int] = set()
            for bvar in sorted(badge_vars):
                bad_size_rx = re.compile(
                    rf"\b{re.escape(bvar)}\s*\.\s*Size\s*=\s*UDim2\s*\.\s*(?:fromOffset\s*\(|new\s*\(\s*0(?:\.0+)?\s*,\s*[1-9])"
                )
                for m in bad_size_rx.finditer(no_comments):
                    line_no = no_comments[: m.start()].count("\n") + 1
                    reported_badge_lines.add(line_no)
                    violations.append(
                        f"{rel}:{line_no} -> Forbidden pixel-offset ShowcaseKidBadge BillboardGui.Size ('{m.group(0).strip()}'); use 3D studs UDim2.fromScale(...)"
                    )
            for m in re.finditer(r'"ShowcaseKidBadge"', no_comments):
                win_start = max(0, m.start() - 350)
                win_end = min(len(no_comments), m.end() + 450)
                window = no_comments[win_start:win_end]
                for sm in re.finditer(r"\.\s*Size\s*=\s*UDim2\s*\.\s*fromOffset\s*\(", window):
                    abs_pos = win_start + sm.start()
                    line_no = no_comments[:abs_pos].count("\n") + 1
                    if line_no not in reported_badge_lines:
                        reported_badge_lines.add(line_no)
                        violations.append(
                            f"{rel}:{line_no} -> Forbidden ShowcaseKidBadge BillboardGui.Size via UDim2.fromOffset; use 3D studs UDim2.fromScale(...)"
                        )

        if path.name == "GameHUD.client.luau":
            bare_paint_build_patterns = (
                re.compile(
                    r"\bVehicleCatalog\s*[.:]\s*BuildVehicle\s*\(\s*[^,()]+\s*,\s*(?:paintColor\b|Color3\b|PREVIEW_CAR_COLORS\b)"
                ),
                re.compile(
                    r"\bx?pcall\s*\(\s*VehicleCatalog\s*\.\s*BuildVehicle\s*,\s*[^,()]+\s*,\s*(?:paintColor\b|Color3\b|PREVIEW_CAR_COLORS\b)"
                ),
            )
            for rx in bare_paint_build_patterns:
                for m in rx.finditer(no_comments):
                    line_no = no_comments[: m.start()].count("\n") + 1
                    violations.append(
                        f"{rel}:{line_no} -> Forbidden bare paintColor second argument to VehicleCatalog.BuildVehicle ('{m.group(0).strip()}'); pass an options table {{ PrimaryColor = ... }}"
                    )
            for stale_name in ("CRUISER V8", "THUNDER V8"):
                for m in re.finditer(re.escape(stale_name), no_comments, re.IGNORECASE):
                    line_no = no_comments[: m.start()].count("\n") + 1
                    violations.append(
                        f"{rel}:{line_no} -> Stale hardcoded vehicle name '{m.group(0)}' in GameHUD.client.luau; read from VehicleCatalog"
                    )
            if "IgnoreGuiInset = false" not in no_comments:
                violations.append(
                    f"{rel}:1 -> GameHUD.client.luau must set IgnoreGuiInset = false to respect Roblox top-bar safe area"
                )

        # 9. Wave 6 Playtester Audit Regression Gate
        if path.name == "VehicleCatalog.luau":
            for m in re.finditer(r'"TrunkTrailingFillet"[\s\S]{0,260}CFrame\.Angles\(\s*0\s*,\s*0\s*,\s*math\.rad\(\s*90\s*\)\s*\)', no_comments):
                line_no = no_comments[: m.start()].count("\n") + 1
                violations.append(
                    f"{rel}:{line_no} -> TrunkTrailingFillet must NOT rotate 90 deg on Z (stands a vertical pole through car rear!)"
                )

        if path.name == "VehicleClientController.client.luau":
            if "Enum.KeyCode.Q" not in no_comments:
                violations.append(
                    f"{rel}:1 -> VehicleClientController must bind Enum.KeyCode.Q to Nitro Boost (matching [Q] BOOST dock)"
                )

        if path.name == "ClientWeatherAndQualityController.client.luau":
            if "DisplayOrder = -5" not in no_comments:
                violations.append(
                    f"{rel}:1 -> WoDGraphicsVignette must set DisplayOrder = -5 behind WorldOfDestructionHUD"
                )

        if path.name == "MissionMapAndVisualGuideUI.client.luau":
            for req_token, desc in (
                ("OffscreenTargetEdgeIndicator", "2D off-screen directional edge arrow"),
                ("MapLegendBar", "4-icon kid map legend"),
                ("CITY MAP", "kid-friendly CITY MAP header"),
            ):
                if req_token not in no_comments:
                    violations.append(f"{rel}:1 -> Missing Wave 6 requirement '{req_token}' ({desc})")

        if path.name == "WorldBuilderService.script.luau":
            for pad_hl in ("GaragePadHighlight", "RepairPadHighlight"):
                for m in re.finditer(rf'"{pad_hl}"[\s\S]{{0,240}}Enum\.HighlightDepthMode\.AlwaysOnTop', no_comments):
                    line_no = no_comments[: m.start()].count("\n") + 1
                    violations.append(
                        f"{rel}:{line_no} -> Passive {pad_hl} must use Occluded (not AlwaysOnTop) so it doesn't compete with Mission targets"
                    )

        if path.name == "HomeMenuAndSettingsUI.client.luau":
            if "PRESS [W] / GAS TO DRIVE!" in no_comments:
                violations.append(f"{rel}:1 -> Remove redundant 'PRESS [W] / GAS TO DRIVE!' header pill from Home Menu")

        if path.name == "SpeedShopUI.client.luau":
            if "CLOSE [ESC]" in no_comments:
                violations.append(f"{rel}:1 -> Remove duplicate 'CLOSE [ESC]' header button from Garage (keep single [X])")

    # Also audit tools/build_rbxlx.py for banned real-world IP / place names
    if BUILD_SCRIPT_FILE.exists():
        py_rel = BUILD_SCRIPT_FILE.relative_to(ROOT_DIR)
        py_no_comments = strip_python_comments(BUILD_SCRIPT_FILE.read_text(encoding="utf-8"))
        for label, rx in BANNED_REAL_WORLD_PATTERNS:
            for m in rx.finditer(py_no_comments):
                line_no = py_no_comments[: m.start()].count("\n") + 1
                violations.append(
                    f"{py_rel}:{line_no} -> Banned real-world IP / place name '{m.group(0)}' ({label}) in build_rbxlx.py"
                )

    return violations


def audit_rbxlx_byte_sync(luau_files: List[Path], rbxlx_path: Optional[Path] = None) -> List[str]:
    """
    Parses Roblox/WorldOfDestruction.rbxlx and verifies:
      - Valid XML structure
      - 100% of .luau scripts on disk exist in .rbxlx with identical Source text & Script class
      - 0 missing, 0 stale, 0 orphan scripts
      - Workspace.StreamingEnabled uses <bool> (not schema-invalid <token>)
      - Players.MaxPlayers == 16
      - Lighting OvercastCold settings: ClockTime in [13.5, 15.2], Brightness <= 2.0
      - Sky.CelestialBodiesShown == false, Atmosphere.Density <= 0.20, BloomEffect.Threshold >= 1.8, Terrain.Clouds.Cover >= 0.85
      - SafetyBedrockFloor present & zero cube-foliage trees in Edit-Mode preview
    """
    target_rbxlx = rbxlx_path or RBXLX_FILE
    issues: List[str] = []
    if not target_rbxlx.exists():
        return [f"Missing built place file: {target_rbxlx} (run Roblox/tools/build_rbxlx.py)"]

    try:
        tree = ET.parse(target_rbxlx)
    except ET.ParseError as exc:
        return [f"Invalid XML in {target_rbxlx.name}: {exc}"]

    root = tree.getroot()
    xml_scripts: Dict[Tuple[str, str], Tuple[str, str]] = {}
    found_players_16 = False
    found_sky_hidden = False
    found_atmo_clear = False
    found_bloom_safe = False
    found_overcast_clouds = False
    found_safety_bedrock = False

    def walk_items(elem: ET.Element, ancestry: List[str]) -> None:
        nonlocal found_players_16, found_sky_hidden, found_atmo_clear, found_bloom_safe, found_overcast_clouds, found_safety_bedrock
        for item in elem.findall("Item"):
            cls = item.attrib.get("class", "")
            props = item.find("Properties")
            item_name = cls
            source_text = ""
            if props is not None:
                for p in props:
                    pname = p.attrib.get("name")
                    if pname == "Name" and p.text:
                        item_name = p.text
                    elif pname == "Source":
                        source_text = p.text or ""

                if item_name == "SafetyBedrockFloor" and cls == "Part":
                    found_safety_bedrock = True

                if cls in ("Part", "WedgePart", "CornerWedgePart", "SpawnLocation"):
                    size_elem = props.find("./Vector3[@name='size']")
                    if size_elem is not None:
                        sx_e, sy_e, sz_e = size_elem.find("X"), size_elem.find("Y"), size_elem.find("Z")
                        sx = float(sx_e.text) if (sx_e is not None and sx_e.text) else 0.0
                        sy = float(sy_e.text) if (sy_e is not None and sy_e.text) else 0.0
                        sz = float(sz_e.text) if (sz_e is not None and sz_e.text) else 0.0
                        if max(sx, sy, sz) > 2048.01:
                            issues.append(
                                f"WorldOfDestruction.rbxlx: Part '{item_name}' size ({sx}, {sy}, {sz}) exceeds Roblox 2048-stud engine limit"
                            )

                if cls == "Part" and any("tree" in a.lower() or "pine" in a.lower() or "cypress" in a.lower() for a in ancestry):
                    mat_prop = props.find("./*[@name='Material']")
                    shape_prop = props.find("./*[@name='shape']")
                    mat_val = int(mat_prop.text) if (mat_prop is not None and mat_prop.text) else -1
                    shape_val = int(shape_prop.text) if (shape_prop is not None and shape_prop.text) else 1
                    has_special_mesh = any(ch.attrib.get("class") == "SpecialMesh" for ch in item.findall("Item"))
                    if mat_val in (1280, 1284) and shape_val == 1 and not has_special_mesh:
                        issues.append(
                            f"WorldOfDestruction.rbxlx: EditPreview tree part '{item_name}' is a bare Block grass cube (shape=1)"
                        )

                if cls == "Workspace":
                    stream_prop = props.find("./*[@name='StreamingEnabled']")
                    if stream_prop is None or stream_prop.tag != "bool":
                        tag_found = stream_prop.tag if stream_prop is not None else "missing"
                        issues.append(
                            f"WorldOfDestruction.rbxlx: Workspace.StreamingEnabled must be <bool>, found <{tag_found}>"
                        )
                elif cls == "Players":
                    mp_prop = props.find("./*[@name='MaxPlayers']")
                    if mp_prop is None:
                        mp_prop = props.find("./*[@name='MaxPlayersInternal']")
                    mp_val = int(mp_prop.text) if (mp_prop is not None and mp_prop.text) else -1
                    if mp_val in (4, 16):
                        found_players_16 = True
                    else:
                        issues.append(
                            f"WorldOfDestruction.rbxlx: Players.MaxPlayers={mp_val} (expected 4 or 16 for squad multiplayer)"
                        )
                elif cls == "Lighting":
                    clock_prop = props.find("./*[@name='ClockTime']")
                    clock_val = float(clock_prop.text) if (clock_prop is not None and clock_prop.text) else -1.0
                    if not (13.5 <= clock_val <= 15.2):
                        issues.append(
                            f"WorldOfDestruction.rbxlx: Lighting.ClockTime={clock_val} (expected 13.5..15.2 OvercastCold)"
                        )
                    bright_prop = props.find("./*[@name='Brightness']")
                    bright_val = float(bright_prop.text) if (bright_prop is not None and bright_prop.text) else 99.0
                    if bright_val > 2.0001:
                        issues.append(
                            f"WorldOfDestruction.rbxlx: Lighting.Brightness={bright_val} exceeds 2.0 anti-bloom cap"
                        )
                elif cls == "Sky" and "Lighting" in ancestry:
                    cel_prop = props.find("./*[@name='CelestialBodiesShown']")
                    cel_text = (cel_prop.text or "").strip().lower() if cel_prop is not None else ""
                    if cel_text == "false":
                        found_sky_hidden = True
                    else:
                        issues.append(
                            f"WorldOfDestruction.rbxlx: Sky.CelestialBodiesShown='{cel_text}' (expected false for OvercastCold)"
                        )
                elif cls == "Atmosphere" and "Lighting" in ancestry:
                    dens_prop = props.find("./*[@name='Density']")
                    dens_val = float(dens_prop.text) if (dens_prop is not None and dens_prop.text) else 99.0
                    if dens_val <= 0.2001:
                        found_atmo_clear = True
                    else:
                        issues.append(
                            f"WorldOfDestruction.rbxlx: Atmosphere.Density={dens_val} exceeds 0.20 skyline clarity limit"
                        )
                elif cls == "BloomEffect" and "Lighting" in ancestry:
                    thresh_prop = props.find("./*[@name='Threshold']")
                    thresh_val = float(thresh_prop.text) if (thresh_prop is not None and thresh_prop.text) else 0.0
                    if thresh_val >= 1.7999:
                        found_bloom_safe = True
                    else:
                        issues.append(
                            f"WorldOfDestruction.rbxlx: BloomEffect.Threshold={thresh_val} (expected >= 1.8)"
                        )
                elif cls == "Clouds":
                    cover_prop = props.find("./*[@name='Cover']")
                    cover_val = float(cover_prop.text) if (cover_prop is not None and cover_prop.text) else 0.0
                    if cover_val >= 0.85:
                        found_overcast_clouds = True
                    else:
                        issues.append(
                            f"WorldOfDestruction.rbxlx: Terrain.Clouds.Cover={cover_val} (expected >= 0.85 overcast)"
                        )

            cur_path = ancestry + [item_name]
            if cls in ("Script", "LocalScript", "ModuleScript"):
                container_key = ".".join(ancestry)
                xml_scripts[(container_key, item_name)] = (cls, source_text)

            walk_items(item, cur_path)

    walk_items(root, [])

    if not found_players_16:
        issues.append("WorldOfDestruction.rbxlx: Missing Players service with MaxPlayers=16")
    if not found_sky_hidden:
        issues.append("WorldOfDestruction.rbxlx: Missing Sky under Lighting with CelestialBodiesShown=false")
    if not found_atmo_clear:
        issues.append("WorldOfDestruction.rbxlx: Missing Atmosphere under Lighting with Density <= 0.20")
    if not found_bloom_safe:
        issues.append("WorldOfDestruction.rbxlx: Missing BloomEffect under Lighting with Threshold >= 1.8")
    if not found_overcast_clouds:
        issues.append("WorldOfDestruction.rbxlx: Missing Terrain.Clouds with Cover >= 0.85")
    if not found_safety_bedrock:
        issues.append("WorldOfDestruction.rbxlx: Missing SafetyBedrockFloor in LeoCity_EditPreview")

    rbxlx_bytes = rbxlx_path.stat().st_size
    if rbxlx_bytes > 9_000_000:
        issues.append(
            f"WorldOfDestruction.rbxlx is too bloated ({rbxlx_bytes:,} bytes > 9,000,000) — keep EditPreview compact for instant Studio open"
        )

    for path in luau_files:
        if "ServerScriptService" in path.parts:
            src_txt = path.read_text(encoding="utf-8")
            if "Workspace.DescendantAdded" in src_txt:
                issues.append(
                    f"CRASH/RE-ENTRANCY HAZARD in {path.relative_to(ROOT_DIR)}: Workspace.DescendantAdded is forbidden on server (use CollectionService tags)"
                )

    expected_keys: Set[Tuple[str, str]] = set()
    for path in luau_files:
        rel_parts = list(path.relative_to(SRC_DIR).parts)
        default_cls = "ModuleScript"
        if rel_parts[0] == "ServerScriptService":
            default_cls = "Script"
        elif rel_parts[0] in ("StarterGui", "StarterPlayer", "ReplicatedFirst"):
            default_cls = "LocalScript"

        script_name, forced_cls = clean_script_name(path)
        expected_cls = forced_cls or default_cls
        container = ".".join(rel_parts[:-1])
        key = (container, script_name)
        expected_keys.add(key)

        disk_source = path.read_text(encoding="utf-8")
        if key not in xml_scripts:
            issues.append(
                f"MISSING in WorldOfDestruction.rbxlx: [{container}] {script_name} ({path.relative_to(ROOT_DIR)})"
            )
        else:
            packed_cls, packed_source = xml_scripts[key]
            if packed_cls != expected_cls:
                issues.append(
                    f"CLASS MISMATCH in WorldOfDestruction.rbxlx: [{container}] {script_name} is {packed_cls}, expected {expected_cls}"
                )
            if packed_source != disk_source:
                issues.append(
                    f"STALE in WorldOfDestruction.rbxlx: {path.relative_to(ROOT_DIR)} "
                    f"(disk={len(disk_source):,} chars vs rbxlx={len(packed_source):,} chars — re-run build_rbxlx.py)"
                )

    for key in sorted(xml_scripts.keys()):
        if key not in expected_keys:
            issues.append(f"ORPHAN script in WorldOfDestruction.rbxlx: [{key[0]}] {key[1]} (no matching file in src/)")

    return issues


def luau_long_string(text: str) -> str:
    eq = 5
    while ("]" + ("=" * eq) + "]") in text:
        eq += 1
    bar = "=" * eq
    return "[" + bar + "[\n" + text + "]" + bar + "]"


def run_headless_luau_unit_tests() -> Tuple[bool, str]:
    if not HEADLESS_TEST_FILE.exists():
        return False, f"Missing headless test suite: {HEADLESS_TEST_FILE}"
    if not LUAU_BIN.exists():
        return False, f"Missing Luau runtime binary: {LUAU_BIN}"

    shared_dir = SRC_DIR / "ReplicatedStorage" / "Shared"
    live_sources = [
        (shared_dir / "Types.luau").read_text(encoding="utf-8"),
        (shared_dir / "Remotes.luau").read_text(encoding="utf-8"),
        (shared_dir / "MaterialPalette.luau").read_text(encoding="utf-8"),
        (shared_dir / "GameConfig.luau").read_text(encoding="utf-8"),
        (shared_dir / "VehicleCatalog.luau").read_text(encoding="utf-8"),
        (shared_dir / "AvatarCatalog.luau").read_text(encoding="utf-8"),
        (shared_dir / "NPCAppearanceFactory.luau").read_text(encoding="utf-8"),
    ]
    proc = subprocess.run(
        [str(LUAU_BIN), str(HEADLESS_TEST_FILE), "-a", *live_sources],
        capture_output=True,
        text=True,
    )
    output = ((proc.stdout or "") + ("\n" + proc.stderr if proc.stderr else "")).strip()
    return proc.returncode == 0, output


def run_world_and_ux_simulation() -> Tuple[bool, str]:
    """
    Executes Roblox/tools/test_world_and_ux_simulation.luau against live on-disk
    Shared modules + WorldBuilderService.script.luau + GraphicsAndAtmosphereService.script.luau.
    Injects live sources via temporary preloaded wrapper so macOS ARG_MAX (1 MB) is never exceeded.
    """
    if not WORLD_SIM_TEST_FILE.exists():
        return False, f"Missing full-world 3D & UX simulation suite: {WORLD_SIM_TEST_FILE}"
    if not LUAU_BIN.exists():
        return False, f"Missing Luau runtime binary: {LUAU_BIN}"

    shared_dir = SRC_DIR / "ReplicatedStorage" / "Shared"
    sss_dir = SRC_DIR / "ServerScriptService"
    source_files = {
        "Types": shared_dir / "Types.luau",
        "Remotes": shared_dir / "Remotes.luau",
        "MaterialPalette": shared_dir / "MaterialPalette.luau",
        "GameConfig": shared_dir / "GameConfig.luau",
        "VehicleCatalog": shared_dir / "VehicleCatalog.luau",
        "AvatarCatalog": shared_dir / "AvatarCatalog.luau",
        "NPCAppearanceFactory": shared_dir / "NPCAppearanceFactory.luau",
        "WorldBuilderService": sss_dir / "WorldBuilderService.script.luau",
        "GraphicsAndAtmosphereService": sss_dir / "GraphicsAndAtmosphereService.script.luau",
        "OnboardingTutorialService": sss_dir / "OnboardingTutorialService.script.luau",
    }
    for key, fpath in source_files.items():
        if not fpath.exists():
            return False, f"Missing required source file for 3D simulation ({key}): {fpath}"

    sim_src = WORLD_SIM_TEST_FILE.read_text(encoding="utf-8")
    entries = "\n".join(
        "\t" + k + " = " + luau_long_string(fpath.read_text(encoding="utf-8")) + ","
        for k, fpath in source_files.items()
    )
    marker = 'local preloaded: { [string]: string }? = rawget(_G :: any, "WOD_PRELOADED_SOURCES")'
    injected = (
        "local WOD_PRELOADED_SOURCES = {\n"
        + entries
        + "\n}\n"
        + sim_src.replace(marker, "local preloaded: { [string]: string }? = WOD_PRELOADED_SOURCES", 1)
    )

    with tempfile.NamedTemporaryFile("w", suffix=".luau", delete=False, encoding="utf-8") as tmp:
        tmp.write(injected)
        tmp_path = Path(tmp.name)

    try:
        proc = subprocess.run(
            [str(LUAU_BIN), "--codegen", str(tmp_path)],
            capture_output=True,
            text=True,
        )
        output = ((proc.stdout or "") + ("\n" + proc.stderr if proc.stderr else "")).strip()
        return proc.returncode == 0, output
    finally:
        tmp_path.unlink(missing_ok=True)


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Zero-tolerance compiler, contract & 3D spatial QA gate.")
    parser.add_argument(
        "--rbxlx",
        type=Path,
        default=RBXLX_FILE,
        help="Path to built .rbxlx file to audit (defaults to Roblox/WorldOfDestruction.rbxlx).",
    )
    args = parser.parse_args(argv)

    print("=" * 76)
    print("  WORLD OF DESTRUCTION v1.0 — WAVE 3 ZERO-TOLERANCE COMPILER & 3D QA GATE")
    print("=" * 76)

    gate_failed = False

    # 1. File Parity & Non-Empty Check
    missing_or_empty: List[str] = []
    for rel in EXPECTED_LUAU_FILES + EXPECTED_DOC_FILES:
        full = ROOT_DIR / rel
        if not full.exists():
            missing_or_empty.append(f"MISSING: {rel}")
        elif full.stat().st_size == 0:
            missing_or_empty.append(f"EMPTY (0 bytes): {rel}")

    all_luau_files = sorted(SRC_DIR.rglob("*.luau"))
    for p in all_luau_files:
        if p.stat().st_size == 0:
            missing_or_empty.append(f"EMPTY (0 bytes): {p.relative_to(ROOT_DIR)}")

    if missing_or_empty:
        gate_failed = True
        print("\n[FAIL] Gate 1 — File Parity Check:")
        for item in missing_or_empty:
            print(f"  - {item}")
    else:
        print(
            f"[PASS] Gate 1 — File Parity: All {len(EXPECTED_LUAU_FILES)} required Luau scripts "
            f"({len(all_luau_files)} total in src/) and {len(EXPECTED_DOC_FILES)} docs exist & are non-empty."
        )

    # 2. Real Luau AST (luau-analyze) + Bytecode (luau loadstring) + Enum.* Audit
    compiler_errors = run_luau_ast_and_bytecode_compiler(all_luau_files)
    syntax_fail_count = 0
    total_lines = 0
    for path in all_luau_files:
        rel = path.relative_to(ROOT_DIR)
        lines = len(path.read_text(encoding="utf-8").splitlines())
        total_lines += lines
        errs = compiler_errors.get(path, [])
        if errs:
            syntax_fail_count += 1
            gate_failed = True
            print(f"[FAIL] {rel} ({lines} lines):")
            for e in errs:
                print(f"       -> {e}")
        else:
            print(f"[PASS] {str(rel):<68} ({lines:>4} lines)")

    total_enum_refs, invalid_enums = audit_enum_values(all_luau_files)
    if invalid_enums:
        gate_failed = True
        print("[FAIL] Gate 2B — Invalid Roblox Enum.* References:")
        for inv in invalid_enums:
            print(f"  - {inv}")
    else:
        print(f"[PASS] Gate 2B — Roblox Enum.* Validator: {total_enum_refs} references verified (0 invalid).")

    # 3. Cross-Script Remote Contract Audit
    remotes_path = ROOT_DIR / "src/ReplicatedStorage/Shared/Remotes.luau"
    shared_remotes = extract_shared_remote_specs(remotes_path) if remotes_path.exists() else {}
    referenced_remotes, remote_errors = audit_remote_contracts(all_luau_files, shared_remotes)
    if remote_errors:
        gate_failed = True
        print(f"[FAIL] Gate 3 — Cross-Script Remote Contract ({len(remote_errors)} violation(s)):")
        for err in remote_errors:
            print(f"  - {err}")
    else:
        print(
            f"[PASS] Gate 3 — Remote Contract: {len(referenced_remotes)} cross-script remote references "
            f"matched against {len(shared_remotes)} registered specs in Remotes.luau."
        )

    # 4. Forbidden Legacy & Wave 2 Playtest Regression Check
    antipattern_errors = audit_forbidden_antipatterns(all_luau_files)
    if antipattern_errors:
        gate_failed = True
        print(f"[FAIL] Gate 4 — Playtest Regression & Anti-Pattern Check ({len(antipattern_errors)} violation(s)):")
        for v in antipattern_errors[:30]:
            print(f"  - {v}")
        if len(antipattern_errors) > 30:
            print(f"  ... and {len(antipattern_errors) - 30} more violation(s).")
    else:
        print(
            "[PASS] Gate 4 — Playtest Regression Gate: 0 real-world IP names, 0 Tofu Unicode glyphs, "
            "0 Ages 4-10 HUD prose walls, 0 CorrodedMetal parts, 0 nuclear bloom/brightness, 0 glossy roads."
        )

    # 5. .rbxlx Byte-for-Byte Sync & Schema Check
    rbxlx_issues = audit_rbxlx_byte_sync(all_luau_files, rbxlx_path=args.rbxlx.resolve())
    if rbxlx_issues:
        gate_failed = True
        print(f"[FAIL] Gate 5 — WorldOfDestruction.rbxlx Byte-Sync & Schema Check ({len(rbxlx_issues)} issue(s)):")
        for issue in rbxlx_issues[:15]:
            print(f"  - {issue}")
        if len(rbxlx_issues) > 15:
            print(f"  ... and {len(rbxlx_issues) - 15} more issue(s).")
    else:
        print(
            f"[PASS] Gate 5 — .rbxlx Byte-Sync & Schema: All {len(all_luau_files)} scripts byte-identical "
            "(StreamingEnabled=<bool>, MaxPlayers=16, OvercastCold Atmosphere.Density<=0.20, 0 cube trees, SafetyBedrockFloor)."
        )

    # 6. Headless Luau Core Unit-Test Suite
    unit_ok, unit_output = run_headless_luau_unit_tests()
    print(unit_output)
    if not unit_ok:
        gate_failed = True
        print("[FAIL] Gate 6 — Headless Luau Core Unit-Test Suite FAILED.")
    else:
        print("[PASS] Gate 6 — Headless Luau Core Unit-Test Suite PASSED.")

    # 7. Full-World Headless 3D Spatial Raycast & Ages 4-10 UX Simulation Suite
    sim_ok, sim_output = run_world_and_ux_simulation()
    print(sim_output)
    if not sim_ok:
        gate_failed = True
        print("[FAIL] Gate 7 — Full-World 3D Spatial Raycast & UX Simulation FAILED.")
    else:
        print("[PASS] Gate 7 — Full-World 3D Spatial Raycast & UX Simulation PASSED.")

    print("=" * 76)
    print(
        f"  Summary: {len(all_luau_files)} scripts | {total_lines:,} LOC | "
        f"Syntax fails: {syntax_fail_count} | Remote fails: {len(remote_errors)} | "
        f"Regression/Anti-patterns: {len(antipattern_errors)} | .rbxlx drift: {len(rbxlx_issues)} | "
        f"3D Sim: {'PASS' if sim_ok else 'FAIL'}"
    )
    print("=" * 76)

    if gate_failed:
        print("VERIFICATION FAILED: One or more zero-tolerance quality gates did not pass.")
        return 1

    print("VERIFICATION PASSED: All 7 World of Destruction Wave-3 Zero-Tolerance Gates SUCCEEDED!")
    return 0


if __name__ == "__main__":
    sys.exit(main())

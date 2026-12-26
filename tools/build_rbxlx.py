#!/usr/bin/env python3
"""
build_rbxlx.py
Discovers all .luau scripts under Roblox/src/ (preserving nested Folder and Rojo init.*.luau
hierarchies), configures 16-player multiplayer (Players.MaxPlayers = 16), pre-bakes the
Skyline-Clear Cold Grey & Cloudy Overcast atmosphere (OvercastCold: ClockTime = 14.3,
Brightness = 1.90, ExposureCompensation = 0.10, WoDAtmosphere.Density = 0.145, CelestialBodiesShown = false,
Clouds.Cover = 0.92, anti-bloom Threshold = 2.25) and a void-proof fictional Ironhaven /
LeoCity_EditPreview (2x2 tiled <=2048 SafetyBedrockFloor at Y = -6, perimeter highway crash
barriers, matte Asphalt roads with zero Z-fighting intersections, high-contrast terracotta
brick / deep blue-glass / crisp limestone towers, multi-sphere organic trees with zero cube
foliage, Spawn Runway Gauntlet & 3D VehicleShowcasePad dealership turntables), and writes
a complete, valid Roblox XML place file at Roblox/WorldOfDestruction.rbxlx.
"""

from __future__ import annotations
import argparse
import html
import math
import re
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import List, Optional, Tuple

ROOT_DIR = Path(__file__).resolve().parent.parent
SRC_DIR = ROOT_DIR / "src"
OUTPUT_FILE = ROOT_DIR / "WorldOfDestruction.rbxlx"
STUDIO_ASSETS_FILE = ROOT_DIR / "assets" / "wod_studio_assets.xml"
HEADLESS_TEST_FILE = ROOT_DIR / "tests" / "test_core_headless.luau"
WORLD_SIM_TEST_FILE = ROOT_DIR / "tests" / "test_world_and_ux_simulation.luau"

# Roblox Enum.Material numeric token values
MAT_PLASTIC = 256
MAT_SMOOTH_PLASTIC = 272
MAT_NEON = 288
MAT_WOOD = 512
MAT_WOOD_PLANKS = 528
MAT_MARBLE = 784
MAT_SLATE = 800
MAT_CONCRETE = 816
MAT_GRANITE = 832
MAT_BRICK = 848
MAT_LIMESTONE = 880
MAT_SANDSTONE = 896
MAT_METAL = 1088
MAT_GRASS = 1280
MAT_LEAFY_GRASS = 1284
MAT_SAND = 1296
MAT_ASPHALT = 1376
MAT_GLASS = 1568

# Roblox Enum.NormalId numeric token values
FACE_BACK = 2
FACE_FRONT = 5

# StreamingEnabled A/B radii (documented in Roblox/docs/STREAMING.md)
STREAMING_MIN_RADIUS = 256
STREAMING_TARGET_RADIUS = 1024

SCRIPT_SUFFIXES: Tuple[Tuple[str, Optional[str]], ...] = (
    (".server.luau", "Script"),
    (".script.luau", "Script"),
    (".client.luau", "LocalScript"),
    (".module.luau", "ModuleScript"),
    (".luau", None),
    (".lua", None),
)

INIT_FILENAMES = {
    "init.server.luau": "Script",
    "init.script.luau": "Script",
    "init.client.luau": "LocalScript",
    "init.module.luau": "ModuleScript",
    "init.luau": None,
    "init.lua": None,
}


class RefGen:
    def __init__(self) -> None:
        self._counter = 0

    def next(self) -> str:
        self._counter += 1
        return f"RBX{self._counter:08X}"


def xml_escape(text: str) -> str:
    return html.escape(text, quote=True)


def cdata_wrap(code: str) -> str:
    safe = code.replace("]]>", "]]]]><![CDATA[>")
    return f"<![CDATA[{safe}]]>"


def classify_script(path: Path, default_class: str) -> Tuple[str, str]:
    name = path.name
    for suffix, forced_cls in SCRIPT_SUFFIXES:
        if name.endswith(suffix):
            return (forced_cls or default_class, name[: -len(suffix)])
    return (default_class, path.stem)


def color_xml(r: int, g: int, b: int, indent: int) -> str:
    pad = "\t" * indent
    rf, gf, bf = r / 255.0, g / 255.0, b / 255.0
    uint_val = 0xFF000000 | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF)
    return (
        f'{pad}<Color3 name="Color"><R>{rf:.4f}</R><G>{gf:.4f}</G><B>{bf:.4f}</B></Color3>\n'
        f'{pad}<Color3uint8 name="Color3uint8">{uint_val}</Color3uint8>'
    )


def cframe_yaw_xml(
    x: float,
    y: float,
    z: float,
    yaw_deg: float = 0.0,
    indent: int = 4,
    name: str = "CFrame",
    roll_deg: float = 0.0,
) -> str:
    pad = "\t" * indent
    ry = math.radians(yaw_deg)
    rz = math.radians(roll_deg)
    cy, sy = math.cos(ry), math.sin(ry)
    cz, sz = math.cos(rz), math.sin(rz)
    r00, r01, r02 = cy * cz, -cy * sz, sy
    r10, r11, r12 = sz, cz, 0.0
    r20, r21, r22 = -sy * cz, sy * sz, cy
    return (
        f'{pad}<CoordinateFrame name="{name}">\n'
        f"{pad}\t<X>{x:.3f}</X><Y>{y:.3f}</Y><Z>{z:.3f}</Z>\n"
        f"{pad}\t<R00>{r00:.6f}</R00><R01>{r01:.6f}</R01><R02>{r02:.6f}</R02>\n"
        f"{pad}\t<R10>{r10:.6f}</R10><R11>{r11:.6f}</R11><R12>{r12:.6f}</R12>\n"
        f"{pad}\t<R20>{r20:.6f}</R20><R21>{r21:.6f}</R21><R22>{r22:.6f}</R22>\n"
        f"{pad}</CoordinateFrame>"
    )


def cframe_look_at_xml(
    eye: Tuple[float, float, float],
    target: Tuple[float, float, float],
    indent: int = 4,
    name: str = "CFrame",
) -> str:
    pad = "\t" * indent
    ex, ey, ez = eye
    tx, ty, tz = target
    bx, by, bz = ex - tx, ey - ty, ez - tz
    blen = math.sqrt(bx * bx + by * by + bz * bz) or 1.0
    bx, by, bz = bx / blen, by / blen, bz / blen

    rx, ry, rz = bz, 0.0, -bx
    rlen = math.sqrt(rx * rx + ry * ry + rz * rz) or 1.0
    rx, ry, rz = rx / rlen, ry / rlen, rz / rlen

    ux = by * rz - bz * ry
    uy = bz * rx - bx * rz
    uz = bx * ry - by * rx

    return (
        f'{pad}<CoordinateFrame name="{name}">\n'
        f"{pad}\t<X>{ex:.3f}</X><Y>{ey:.3f}</Y><Z>{ez:.3f}</Z>\n"
        f"{pad}\t<R00>{rx:.6f}</R00><R01>{ux:.6f}</R01><R02>{bx:.6f}</R02>\n"
        f"{pad}\t<R10>{ry:.6f}</R10><R11>{uy:.6f}</R11><R12>{by:.6f}</R12>\n"
        f"{pad}\t<R20>{rz:.6f}</R20><R21>{uz:.6f}</R21><R22>{bz:.6f}</R22>\n"
        f"{pad}</CoordinateFrame>"
    )


def rotate_offset(
    origin: Tuple[float, float, float],
    yaw_deg: float,
    local_offset: Tuple[float, float, float],
) -> Tuple[float, float, float]:
    rad = math.radians(yaw_deg)
    c = math.cos(rad)
    s = math.sin(rad)
    lx, ly, lz = local_offset
    wx = origin[0] + lx * c + lz * s
    wy = origin[1] + ly
    wz = origin[2] - lx * s + lz * c
    return (wx, wy, wz)


def make_surface_sign_xml(
    ref: RefGen,
    text: str,
    text_rgb: Tuple[int, int, int],
    face: int = FACE_FRONT,
    indent: int = 4,
) -> str:
    pad = "\t" * indent
    tr, tg, tb = text_rgb[0] / 255.0, text_rgb[1] / 255.0, text_rgb[2] / 255.0
    return (
        f'{pad}<Item class="SurfaceGui" referent="{ref.next()}">\n'
        f"{pad}\t<Properties>\n"
        f'{pad}\t\t<string name="Name">SignGui</string>\n'
        f'{pad}\t\t<token name="Face">{face}</token>\n'
        f'{pad}\t\t<token name="SizingMode">1</token>\n'
        f'{pad}\t\t<float name="PixelsPerStud">24</float>\n'
        f'{pad}\t\t<float name="LightInfluence">0</float>\n'
        f"{pad}\t</Properties>\n"
        f'{pad}\t<Item class="TextLabel" referent="{ref.next()}">\n'
        f"{pad}\t\t<Properties>\n"
        f'{pad}\t\t\t<string name="Name">SignLabel</string>\n'
        f'{pad}\t\t\t<UDim2 name="Size"><XS>1</XS><XO>0</XO><YS>1</YS><YO>0</YO></UDim2>\n'
        f'{pad}\t\t\t<float name="BackgroundTransparency">1</float>\n'
        f'{pad}\t\t\t<string name="Text">{xml_escape(text)}</string>\n'
        f'{pad}\t\t\t<Color3 name="TextColor3"><R>{tr:.4f}</R><G>{tg:.4f}</G><B>{tb:.4f}</B></Color3>\n'
        f'{pad}\t\t\t<bool name="TextScaled">true</bool>\n'
        f'{pad}\t\t\t<token name="Font">18</token>\n'
        f'{pad}\t\t\t<float name="TextStrokeTransparency">0.2</float>\n'
        f"{pad}\t\t</Properties>\n"
        f"{pad}\t</Item>\n"
        f"{pad}</Item>"
    )


def make_part_xml(
    ref: RefGen,
    name: str,
    size: Tuple[float, float, float],
    pos: Tuple[float, float, float],
    rgb: Tuple[int, int, int],
    material: int = MAT_CONCRETE,
    yaw_deg: float = 0.0,
    transparency: float = 0.0,
    reflectance: float = 0.0,
    can_collide: bool = True,
    class_name: str = "Part",
    shape_token: int = 1,
    children_xml: Optional[List[str]] = None,
    indent: int = 4,
    roll_deg: float = 0.0,
    can_query: bool = True,
) -> str:
    pad = "\t" * indent
    sx, sy, sz = size
    px, py, pz = pos
    r, g, b = rgb
    if children_xml:
        inner = "\n" + "\n".join(children_xml) + "\n" + pad
    else:
        inner = "\n" + pad
    shape_line = f'{pad}\t\t<token name="shape">{shape_token}</token>\n' if class_name == "Part" else ""
    query_line = "" if can_query else f'{pad}\t\t<bool name="CanQuery">false</bool>\n{pad}\t\t<bool name="CanTouch">false</bool>\n'
    return (
        f'{pad}<Item class="{class_name}" referent="{ref.next()}">\n'
        f"{pad}\t<Properties>\n"
        f'{pad}\t\t<string name="Name">{xml_escape(name)}</string>\n'
        f'{pad}\t\t<bool name="Anchored">true</bool>\n'
        f'{pad}\t\t<bool name="CanCollide">{"true" if can_collide else "false"}</bool>\n'
        f"{query_line}"
        f'{pad}\t\t<float name="Transparency">{transparency:.2f}</float>\n'
        f'{pad}\t\t<float name="Reflectance">{reflectance:.3f}</float>\n'
        f'{pad}\t\t<token name="Material">{material}</token>\n'
        f'{pad}\t\t<token name="TopSurface">0</token>\n'
        f'{pad}\t\t<token name="BottomSurface">0</token>\n'
        f"{shape_line}"
        f'{pad}\t\t<Vector3 name="size"><X>{sx:.2f}</X><Y>{sy:.2f}</Y><Z>{sz:.2f}</Z></Vector3>\n'
        f"{color_xml(r, g, b, indent + 2)}\n"
        f"{cframe_yaw_xml(px, py, pz, yaw_deg, indent + 2, roll_deg=roll_deg)}\n"
        f"{pad}\t</Properties>{inner}"
        f"</Item>"
    )


def make_model_xml(ref: RefGen, name: str, children_xml: List[str], indent: int = 3) -> str:
    pad = "\t" * indent
    inner = "\n" + "\n".join(children_xml) + "\n" if children_xml else "\n"
    return (
        f'{pad}<Item class="Model" referent="{ref.next()}">\n'
        f"{pad}\t<Properties>\n"
        f'{pad}\t\t<string name="Name">{xml_escape(name)}</string>\n'
        f"{pad}\t</Properties>{inner}"
        f"{pad}</Item>"
    )


def make_script_item(
    ref: RefGen,
    class_name: str,
    name: str,
    source: str,
    indent: int = 2,
    children_xml: Optional[List[str]] = None,
) -> str:
    pad = "\t" * indent
    inner = "\n" + "\n".join(children_xml) + "\n" + pad if children_xml else "\n" + pad
    return (
        f'{pad}<Item class="{class_name}" referent="{ref.next()}">\n'
        f"{pad}\t<Properties>\n"
        f'{pad}\t\t<bool name="Disabled">false</bool>\n'
        f'{pad}\t\t<string name="Name">{xml_escape(name)}</string>\n'
        f'{pad}\t\t<ProtectedString name="Source">{cdata_wrap(source)}</ProtectedString>\n'
        f"{pad}\t</Properties>{inner}"
        f"</Item>"
    )


def make_folder_item(ref: RefGen, name: str, children_xml: List[str], indent: int = 2) -> str:
    pad = "\t" * indent
    inner = "\n".join(children_xml)
    if inner:
        inner = "\n" + inner + "\n"
    else:
        inner = "\n"
    return (
        f'{pad}<Item class="Folder" referent="{ref.next()}">\n'
        f"{pad}\t<Properties>\n"
        f'{pad}\t\t<string name="Name">{xml_escape(name)}</string>\n'
        f"{pad}\t</Properties>{inner}"
        f"{pad}</Item>"
    )


def build_script_tree_xml(
    ref: RefGen,
    directory: Path,
    default_class: str,
    container_label: str,
    indent: int,
    manifest: List[Tuple[str, str, Path]],
) -> List[str]:
    """
    Recursively discovers .luau/.lua files and subdirectories under `directory`,
    preserving nested Folder hierarchies and Rojo `init.*.luau` conventions instead
    of flattening everything into the service root.
    """
    if not directory.exists():
        return []

    items_xml: List[str] = []
    for entry in sorted(directory.iterdir(), key=lambda p: p.name):
        if entry.name.startswith("."):
            continue

        if entry.is_dir():
            init_file: Optional[Path] = None
            init_cls: Optional[str] = None
            for cand_name, cand_cls in INIT_FILENAMES.items():
                cand = entry / cand_name
                if cand.is_file():
                    init_file = cand
                    init_cls = cand_cls or default_class
                    break

            sub_label = f"{container_label}.{entry.name}"
            if init_file is not None and init_cls is not None:
                child_items: List[str] = []
                for sub in sorted(entry.iterdir(), key=lambda p: p.name):
                    if sub.name.startswith(".") or sub == init_file:
                        continue
                    if sub.is_dir():
                        child_items.extend(
                            build_script_tree_xml(ref, sub, default_class, f"{sub_label}.{sub.name}", indent + 2, manifest)
                        )
                    elif sub.is_file() and (sub.name.endswith(".luau") or sub.name.endswith(".lua")):
                        cls, script_name = classify_script(sub, default_class)
                        code = sub.read_text(encoding="utf-8")
                        child_items.append(make_script_item(ref, cls, script_name, code, indent=indent + 1))
                        manifest.append((sub_label, script_name, sub))

                code = init_file.read_text(encoding="utf-8")
                manifest.append((container_label, entry.name, init_file))
                items_xml.append(
                    make_script_item(ref, init_cls, entry.name, code, indent=indent, children_xml=child_items)
                )
            else:
                nested_xml = build_script_tree_xml(ref, entry, default_class, sub_label, indent + 1, manifest)
                if nested_xml:
                    items_xml.append(make_folder_item(ref, entry.name, nested_xml, indent=indent))

        elif entry.is_file() and (entry.name.endswith(".luau") or entry.name.endswith(".lua")):
            cls, script_name = classify_script(entry, default_class)
            code = entry.read_text(encoding="utf-8")
            items_xml.append(make_script_item(ref, cls, script_name, code, indent=indent))
            manifest.append((container_label, script_name, entry))

    return items_xml


def build_stunt_ramp_preview(
    ref: RefGen,
    pos: Tuple[float, float, float],
    yaw_deg: float,
    width: float,
    height: float,
    length: float,
    label_text: str,
    indent: int = 4,
) -> str:
    """Seamless 1-piece low-angle steel stunt ramp."""
    ramp_width = max(width, 26.0)
    total_len = max(length, 38.0)
    ramp_h = min(max(height, 5.5), 7.2)
    y0 = -0.15

    parts: List[str] = [
        make_part_xml(
            ref,
            "RampDeckWedge",
            (ramp_width, ramp_h, total_len),
            rotate_offset(pos, yaw_deg, (0.0, y0 + ramp_h * 0.5, 0.0)),
            (46, 52, 64),
            MAT_METAL,
            yaw_deg,
            reflectance=0.06,
            class_name="WedgePart",
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "ApproachTransitionPlate",
            (ramp_width, 0.25, 4.0),
            rotate_offset(pos, yaw_deg, (0.0, 0.05, total_len * 0.5 + 1.8)),
            (58, 64, 76),
            MAT_METAL,
            yaw_deg,
            reflectance=0.05,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "LeftEdgeTrim",
            (0.55, 0.45, total_len),
            rotate_offset(pos, yaw_deg, (-ramp_width * 0.5 + 0.28, ramp_h * 0.48, 0.0)),
            (255, 195, 45),
            MAT_NEON,
            yaw_deg,
            can_collide=False,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "RightEdgeTrim",
            (0.55, 0.45, total_len),
            rotate_offset(pos, yaw_deg, (ramp_width * 0.5 - 0.28, ramp_h * 0.48, 0.0)),
            (255, 195, 45),
            MAT_NEON,
            yaw_deg,
            can_collide=False,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "LaunchLipStrip",
            (ramp_width - 1.2, 0.35, 1.4),
            rotate_offset(pos, yaw_deg, (0.0, ramp_h - 0.1, -total_len * 0.5 + 0.7)),
            (65, 225, 255),
            MAT_NEON,
            yaw_deg,
            can_collide=False,
            indent=indent + 1,
        ),
    ]
    return make_model_xml(ref, label_text, parts, indent=indent)


def build_speed_shop_preview(
    ref: RefGen,
    pos: Tuple[float, float, float],
    yaw_deg: float,
    name: str = "SpeedShop",
    indent: int = 4,
) -> str:
    base_pos = (pos[0], 0.0, pos[2])
    parts: List[str] = [
        make_part_xml(
            ref,
            "ShowroomFloor",
            (44.0, 0.40, 36.0),
            rotate_offset(base_pos, yaw_deg, (0.0, 0.26, 0.0)),
            (42, 46, 56),
            MAT_CONCRETE,
            yaw_deg,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "BackWall",
            (42.0, 22.0, 2.0),
            rotate_offset(base_pos, yaw_deg, (0.0, 11.4, 14.0)),
            (32, 38, 50),
            MAT_METAL,
            yaw_deg,
            reflectance=0.06,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "LeftWall",
            (2.0, 22.0, 26.0),
            rotate_offset(base_pos, yaw_deg, (-20.0, 11.4, 2.0)),
            (32, 38, 50),
            MAT_METAL,
            yaw_deg,
            reflectance=0.06,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "RightWall",
            (2.0, 22.0, 26.0),
            rotate_offset(base_pos, yaw_deg, (20.0, 11.4, 2.0)),
            (32, 38, 50),
            MAT_METAL,
            yaw_deg,
            reflectance=0.06,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "Roof",
            (44.0, 1.6, 30.0),
            rotate_offset(base_pos, yaw_deg, (0.0, 22.8, 2.0)),
            (24, 28, 38),
            MAT_METAL,
            yaw_deg,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "ShowroomGlass",
            (38.0, 16.0, 0.6),
            rotate_offset(base_pos, yaw_deg, (0.0, 8.8, -10.4)),
            (110, 215, 255),
            MAT_GLASS,
            yaw_deg,
            transparency=0.45,
            reflectance=0.24,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "SignBoard",
            (34.8, 6.0, 1.5),
            rotate_offset(base_pos, yaw_deg, (0.0, 26.8, -9.5)),
            (16, 24, 24),
            MAT_METAL,
            yaw_deg,
            children_xml=[
                make_surface_sign_xml(ref, "GREEN SAFE BAY  •  GARAGE, UPGRADES & BANK", (64, 238, 168), FACE_FRONT, indent + 2),
                make_surface_sign_xml(ref, "GREEN SAFE BAY  •  GARAGE, UPGRADES & BANK", (64, 238, 168), FACE_BACK, indent + 2),
            ],
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "SpeedShopPad",
            (18.0, 0.24, 14.0),
            rotate_offset(base_pos, yaw_deg, (0.0, 0.58, -16.0)),
            (52, 226, 158),
            MAT_SMOOTH_PLASTIC,
            yaw_deg,
            transparency=0.18,
            can_collide=False,
            indent=indent + 1,
        ),
    ]
    return make_model_xml(ref, name, parts, indent=indent)


def build_mechanic_bay_preview(
    ref: RefGen,
    pos: Tuple[float, float, float],
    yaw_deg: float,
    name: str = "MechanicRepairBay",
    indent: int = 4,
) -> str:
    base_pos = (pos[0], 0.0, pos[2])
    parts: List[str] = [
        make_part_xml(
            ref,
            "BayFloor",
            (32.0, 0.40, 32.0),
            rotate_offset(base_pos, yaw_deg, (0.0, 0.26, 0.0)),
            (46, 50, 58),
            MAT_CONCRETE,
            yaw_deg,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "LeftWall",
            (2.0, 16.0, 26.0),
            rotate_offset(base_pos, yaw_deg, (-13.0, 8.4, 0.0)),
            (64, 70, 80),
            MAT_CONCRETE,
            yaw_deg,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "RightWall",
            (2.0, 16.0, 26.0),
            rotate_offset(base_pos, yaw_deg, (13.0, 8.4, 0.0)),
            (64, 70, 80),
            MAT_CONCRETE,
            yaw_deg,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "Roof",
            (30.0, 1.5, 28.0),
            rotate_offset(base_pos, yaw_deg, (0.0, 16.8, 0.0)),
            (36, 40, 48),
            MAT_METAL,
            yaw_deg,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "MechanicSign",
            (34.0, 5.0, 1.4),
            rotate_offset(base_pos, yaw_deg, (0.0, 20.1, -12.0)),
            (16, 26, 22),
            MAT_METAL,
            yaw_deg,
            children_xml=[
                make_surface_sign_xml(ref, "GREEN SAFE BAY  •  BANK CASH & REPAIR", (58, 232, 128), FACE_FRONT, indent + 2),
                make_surface_sign_xml(ref, "GREEN SAFE BAY  •  BANK CASH & REPAIR", (58, 232, 128), FACE_BACK, indent + 2),
            ],
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "RepairPad",
            (18.0, 0.24, 20.0),
            rotate_offset(base_pos, yaw_deg, (0.0, 0.58, 0.0)),
            (58, 232, 128),
            MAT_SMOOTH_PLASTIC,
            yaw_deg,
            transparency=0.20,
            can_collide=False,
            indent=indent + 1,
        ),
    ]
    return make_model_xml(ref, name, parts, indent=indent)


def build_skyscraper_preview(
    ref: RefGen,
    center: Tuple[float, float, float],
    width: float,
    depth: float,
    height: float,
    tint: Tuple[int, int, int],
    name: str,
    is_leo_tower: bool = False,
    facade_material: int = MAT_LIMESTONE,
    indent: int = 4,
) -> str:
    """
    Cold-Overcast Ironhaven Art Deco stepped setback tower with architectural stone piers,
    explicit 4-sided glass window bays (North, South, East, West), steel/bronze cornices,
    and rooftop mechanical penthouse.
    """
    cx, cy, cz = center
    lower_h = height * 0.72
    mid_h = height * 0.28
    pier_col = (max(24, tint[0] - 14), max(24, tint[1] - 14), max(28, tint[2] - 12))
    trim_col = (192, 156, 86) if is_leo_tower else (112, 118, 128)
    glass_overcast = (96, 120, 146)
    glass_interior = (158, 182, 206)

    parts: List[str] = [
        # Main Art Deco Shaft
        make_part_xml(
            ref,
            "Shaft",
            (width, lower_h, depth),
            (cx, cy + lower_h * 0.5, cz),
            tint,
            facade_material,
            indent=indent + 1,
        ),
        # Upper Setback Tier
        make_part_xml(
            ref,
            "MidTierSetback",
            (width * 0.80, mid_h, depth * 0.80),
            (cx, cy + lower_h + mid_h * 0.5, cz),
            pier_col,
            facade_material,
            indent=indent + 1,
        ),
        # Architectural Cornice Ledge
        make_part_xml(
            ref,
            "ArtDecoCornice",
            (width + 1.4, 1.4, depth + 1.4),
            (cx, cy + lower_h, cz),
            trim_col,
            MAT_METAL,
            reflectance=0.10,
            indent=indent + 1,
        ),
        # 4-Sided Ground Glass Storefront Lobby
        make_part_xml(
            ref,
            "GlassLobbyNS",
            (width * 0.82, 13.0, depth + 0.36),
            (cx, cy + 6.5, cz),
            glass_interior,
            MAT_GLASS,
            transparency=0.22,
            reflectance=0.18,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "GlassLobbyEW",
            (width + 0.36, 13.0, depth * 0.82),
            (cx, cy + 6.5, cz),
            glass_interior,
            MAT_GLASS,
            transparency=0.22,
            reflectance=0.18,
            indent=indent + 1,
        ),
    ]

    # Clean 4-sided window ribbons across North, South, East, and West facades (compact XML for instant Studio open!)
    floors = max(3, min(6, int((height - 18.0) // 28)))
    for f in range(1, floors + 1):
        y = cy + 16.0 + (f - 0.5) * ((height - 20.0) / floors)
        in_setback = (y - cy) > lower_h
        tier_w = width * (0.80 if in_setback else 1.0)
        tier_d = depth * (0.80 if in_setback else 1.0)
        win_col = glass_interior if (f + int(abs(cx + cz))) % 3 == 0 else glass_overcast

        parts.append(
            make_part_xml(
                ref,
                "WindowRibbon4S",
                (tier_w + 0.18, 3.2, tier_d + 0.18),
                (cx, y, cz),
                win_col,
                MAT_GLASS,
                transparency=0.10,
                reflectance=0.26,
                can_collide=False,
                indent=indent + 1,
            )
        )

    crown_h = max(10.0, height * 0.14)
    crown_children: List[str] = []
    if is_leo_tower:
        crown_children = [
            make_surface_sign_xml(ref, "LEO TOWER", (255, 220, 75), FACE_FRONT, indent + 2),
            make_surface_sign_xml(ref, "LEO TOWER", (255, 220, 75), FACE_BACK, indent + 2),
        ]
    parts.append(
        make_part_xml(
            ref,
            "CrownPenthouse",
            (width * 0.62, crown_h, depth * 0.62),
            (cx, cy + height + crown_h * 0.5, cz),
            trim_col,
            MAT_METAL if is_leo_tower else facade_material,
            reflectance=0.14 if is_leo_tower else 0.02,
            children_xml=crown_children,
            indent=indent + 1,
        )
    )

    if is_leo_tower:
        parts.append(
            make_part_xml(
                ref,
                "LeoSpire",
                (3.0, 36.0, 3.0),
                (cx, cy + height + crown_h + 18.0, cz),
                (255, 215, 75),
                MAT_METAL,
                reflectance=0.35,
                can_collide=False,
                indent=indent + 1,
            )
        )

    return make_model_xml(ref, name, parts, indent=indent)


def build_park_tree_preview(
    ref: RefGen,
    pos: Tuple[float, float, float],
    height: float = 20.0,
    name: str = "EmeraldCommonsTree",
    indent: int = 4,
) -> str:
    """Multi-sphere organic park tree (cylindrical wood trunk + 5 overlapping sphere canopy clusters, ZERO Block cubes!)."""
    px, py, pz = pos
    scale = height / 20.0
    trunk_h = 7.4 * scale
    trunk_d = 1.65 * scale
    parts: List[str] = [
        make_part_xml(
            ref,
            "Trunk",
            (trunk_h, trunk_d, trunk_d),
            (px, py + trunk_h * 0.5, pz),
            (102, 70, 46),
            MAT_WOOD,
            shape_token=2,
            roll_deg=90.0,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "CanopyCoreSphere",
            (9.6 * scale, 9.6 * scale, 9.6 * scale),
            (px, py + 10.6 * scale, pz),
            (54, 144, 62),
            MAT_LEAFY_GRASS,
            can_collide=False,
            shape_token=0,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "CanopyClusterWest",
            (7.4 * scale, 7.4 * scale, 7.4 * scale),
            (px - 2.6 * scale, py + 9.4 * scale, pz + 1.1 * scale),
            (46, 128, 56),
            MAT_LEAFY_GRASS,
            can_collide=False,
            shape_token=0,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "CanopyClusterEast",
            (7.2 * scale, 7.2 * scale, 7.2 * scale),
            (px + 2.5 * scale, py + 9.8 * scale, pz - 1.2 * scale),
            (66, 156, 68),
            MAT_LEAFY_GRASS,
            can_collide=False,
            shape_token=0,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "CanopyClusterNorth",
            (6.8 * scale, 6.8 * scale, 6.8 * scale),
            (px + 0.5 * scale, py + 10.2 * scale, pz - 2.4 * scale),
            (58, 148, 64),
            MAT_LEAFY_GRASS,
            can_collide=False,
            shape_token=0,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "CanopyCrownSphere",
            (6.6 * scale, 6.6 * scale, 6.6 * scale),
            (px + 0.3 * scale, py + 14.2 * scale, pz - 0.2 * scale),
            (82, 174, 76),
            MAT_LEAFY_GRASS,
            can_collide=False,
            shape_token=0,
            indent=indent + 1,
        ),
    ]
    return make_model_xml(ref, name, parts, indent=indent)


def build_contoured_showcase_car_preview(
    ref: RefGen,
    pos: Tuple[float, float, float],
    yaw_deg: float,
    paint_rgb: Tuple[int, int, int],
    name: str,
    indent: int = 5,
) -> str:
    """Contoured preview vehicle with wedge windshield/fastback, cylindrical roof/bumper fillets & 4 cylindrical wheels."""
    base = pos
    glass = (34, 48, 64)
    tire = (26, 28, 34)
    parts: List[str] = [
        make_part_xml(ref, "LowerHull", (5.4, 1.35, 11.4), rotate_offset(base, yaw_deg, (0.0, 1.45, 0.0)), paint_rgb, MAT_SMOOTH_PLASTIC, yaw_deg, reflectance=0.18, indent=indent + 1),
        make_part_xml(ref, "NoseWedge", (5.2, 0.72, 2.4), rotate_offset(base, yaw_deg, (0.0, 1.78, -4.4)), paint_rgb, MAT_SMOOTH_PLASTIC, yaw_deg, reflectance=0.18, class_name="WedgePart", indent=indent + 1),
        make_part_xml(ref, "WindshieldWedge", (4.5, 1.25, 1.85), rotate_offset(base, yaw_deg, (0.0, 2.74, -2.35)), glass, MAT_GLASS, yaw_deg, transparency=0.20, reflectance=0.26, class_name="WedgePart", indent=indent + 1),
        make_part_xml(ref, "CabinGreenhouse", (4.45, 1.22, 3.3), rotate_offset(base, yaw_deg, (0.0, 2.73, 0.20)), glass, MAT_GLASS, yaw_deg, transparency=0.22, reflectance=0.24, indent=indent + 1),
        make_part_xml(ref, "FastbackRearGlass", (4.45, 1.22, 1.95), rotate_offset(base, yaw_deg, (0.0, 2.73, 2.82)), glass, MAT_GLASS, yaw_deg + 180.0, transparency=0.22, reflectance=0.24, class_name="WedgePart", indent=indent + 1),
        make_part_xml(ref, "RoofCap", (4.2, 0.24, 3.2), rotate_offset(base, yaw_deg, (0.0, 3.42, 0.20)), paint_rgb, MAT_SMOOTH_PLASTIC, yaw_deg, reflectance=0.20, indent=indent + 1),
        make_part_xml(ref, "RoofFilletL", (3.2, 0.36, 0.36), rotate_offset(base, yaw_deg, (-2.1, 3.34, 0.20)), paint_rgb, MAT_SMOOTH_PLASTIC, yaw_deg + 90.0, reflectance=0.18, shape_token=2, indent=indent + 1),
        make_part_xml(ref, "RoofFilletR", (3.2, 0.36, 0.36), rotate_offset(base, yaw_deg, (2.1, 3.34, 0.20)), paint_rgb, MAT_SMOOTH_PLASTIC, yaw_deg + 90.0, reflectance=0.18, shape_token=2, indent=indent + 1),
    ]
    for w_name, wx, wz in (("WheelFL", -2.55, -3.55), ("WheelFR", 2.55, -3.55), ("WheelRL", -2.55, 3.55), ("WheelRR", 2.55, 3.55)):
        parts.append(
            make_part_xml(
                ref,
                w_name,
                (0.92, 2.16, 2.16),
                rotate_offset(base, yaw_deg, (wx, 1.08, wz)),
                tire,
                MAT_SMOOTH_PLASTIC,
                yaw_deg,
                shape_token=2,
                indent=indent + 1,
            )
        )
    return make_model_xml(ref, name, parts, indent=indent)


def build_vehicle_showcase_pad_preview(
    ref: RefGen,
    pos: Tuple[float, float, float],
    car_yaw_deg: float,
    car_rgb: Tuple[int, int, int],
    ring_rgb: Tuple[int, int, int],
    pad_name: str,
    indent: int = 4,
) -> str:
    """3D Dealership Turntable (`VehicleShowcasePad`) in Off-Road HQ Showroom Court."""
    px, py, pz = pos
    parts: List[str] = [
        make_part_xml(
            ref,
            "TurntablePedestal",
            (0.24, 12.2, 12.2),
            (px, py + 0.12, pz),
            (38, 44, 56),
            MAT_METAL,
            reflectance=0.08,
            can_collide=False,
            shape_token=2,
            roll_deg=90.0,
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "ShowcaseProgressRing",
            (0.08, 16.8, 16.8),
            (px, py + 0.04, pz),
            ring_rgb,
            MAT_SMOOTH_PLASTIC,
            transparency=0.14,
            can_collide=False,
            shape_token=2,
            roll_deg=90.0,
            indent=indent + 1,
        ),
        build_contoured_showcase_car_preview(
            ref,
            (px, py + 0.28, pz),
            car_yaw_deg,
            car_rgb,
            "ShowcaseVehiclePreview",
            indent=indent + 1,
        ),
    ]
    return make_model_xml(ref, pad_name, parts, indent=indent)


def make_two_line_banner_xml(
    ref: RefGen,
    title_text: str,
    title_rgb: Tuple[int, int, int],
    sub_text: str,
    face: int = FACE_FRONT,
    indent: int = 5,
) -> str:
    pad = "\t" * indent
    tr, tg, tb = title_rgb[0] / 255.0, title_rgb[1] / 255.0, title_rgb[2] / 255.0
    name = "BannerFront" if face == FACE_FRONT else "BannerBack"
    return (
        f'{pad}<Item class="SurfaceGui" referent="{ref.next()}">\n'
        f"{pad}\t<Properties>\n"
        f'{pad}\t\t<string name="Name">{name}</string>\n'
        f'{pad}\t\t<token name="Face">{face}</token>\n'
        f'{pad}\t\t<token name="SizingMode">1</token>\n'
        f'{pad}\t\t<float name="PixelsPerStud">28</float>\n'
        f'{pad}\t\t<float name="LightInfluence">0</float>\n'
        f"{pad}\t</Properties>\n"
        f'{pad}\t<Item class="TextLabel" referent="{ref.next()}">\n'
        f"{pad}\t\t<Properties>\n"
        f'{pad}\t\t\t<string name="Name">TitleLabel</string>\n'
        f'{pad}\t\t\t<UDim2 name="Position"><XS>0.03</XS><XO>0</XO><YS>0.06</YS><YO>0</YO></UDim2>\n'
        f'{pad}\t\t\t<UDim2 name="Size"><XS>0.94</XS><XO>0</XO><YS>0.52</YS><YO>0</YO></UDim2>\n'
        f'{pad}\t\t\t<float name="BackgroundTransparency">1</float>\n'
        f'{pad}\t\t\t<string name="Text">{xml_escape(title_text)}</string>\n'
        f'{pad}\t\t\t<Color3 name="TextColor3"><R>{tr:.4f}</R><G>{tg:.4f}</G><B>{tb:.4f}</B></Color3>\n'
        f'{pad}\t\t\t<bool name="TextScaled">true</bool>\n'
        f'{pad}\t\t\t<token name="Font">18</token>\n'
        f'{pad}\t\t\t<float name="TextStrokeTransparency">0.18</float>\n'
        f"{pad}\t\t</Properties>\n"
        f"{pad}\t</Item>\n"
        f'{pad}\t<Item class="TextLabel" referent="{ref.next()}">\n'
        f"{pad}\t\t<Properties>\n"
        f'{pad}\t\t\t<string name="Name">SubLabel</string>\n'
        f'{pad}\t\t\t<UDim2 name="Position"><XS>0.04</XS><XO>0</XO><YS>0.60</YS><YO>0</YO></UDim2>\n'
        f'{pad}\t\t\t<UDim2 name="Size"><XS>0.92</XS><XO>0</XO><YS>0.34</YS><YO>0</YO></UDim2>\n'
        f'{pad}\t\t\t<float name="BackgroundTransparency">1</float>\n'
        f'{pad}\t\t\t<string name="Text">{xml_escape(sub_text)}</string>\n'
        f'{pad}\t\t\t<Color3 name="TextColor3"><R>0.9647</R><G>0.9765</G><B>1.0000</B></Color3>\n'
        f'{pad}\t\t\t<bool name="TextScaled">true</bool>\n'
        f'{pad}\t\t\t<token name="Font">17</token>\n'
        f'{pad}\t\t\t<float name="TextStrokeTransparency">0.24</float>\n'
        f"{pad}\t\t</Properties>\n"
        f"{pad}\t</Item>\n"
        f"{pad}</Item>"
    )


def build_zone_archway_preview(
    ref: RefGen,
    pos: Tuple[float, float, float],
    yaw_deg: float,
    title_text: str,
    sub_text: str,
    accent_rgb: Tuple[int, int, int],
    indent: int = 4,
) -> str:
    """Non-colliding color-coded ZoneArchway aligned 1-to-1 with the 10-Mission Campaign."""
    base = (pos[0], 0.0, pos[2])
    dark_steel = (22, 26, 36)
    sign_steel = (16, 20, 28)
    parts: List[str] = []
    for sx in (-1.0, 1.0):
        px = sx * 21.5
        parts.append(
            make_part_xml(
                ref,
                "ZonePillarColumn",
                (2.3, 19.6, 2.6),
                rotate_offset(base, yaw_deg, (px, 10.5, 0.0)),
                dark_steel,
                MAT_METAL,
                yaw_deg,
                can_collide=False,
                can_query=False,
                indent=indent + 1,
            )
        )
        parts.append(
            make_part_xml(
                ref,
                "ZonePillarStripe",
                (0.42, 15.2, 2.74),
                rotate_offset(base, yaw_deg, (px, 10.5, 0.0)),
                accent_rgb,
                MAT_SMOOTH_PLASTIC,
                yaw_deg,
                can_collide=False,
                can_query=False,
                indent=indent + 1,
            )
        )
    parts.append(
        make_part_xml(
            ref,
            "ZoneOverheadBeam",
            (46.2, 4.0, 3.0),
            rotate_offset(base, yaw_deg, (0.0, 21.5, 0.0)),
            sign_steel,
            MAT_METAL,
            yaw_deg,
            can_collide=False,
            can_query=False,
            children_xml=[
                make_two_line_banner_xml(ref, title_text, accent_rgb, sub_text, FACE_FRONT, indent + 2),
                make_two_line_banner_xml(ref, title_text, accent_rgb, sub_text, FACE_BACK, indent + 2),
            ],
            indent=indent + 1,
        )
    )
    parts.append(
        make_part_xml(
            ref,
            "ZoneBeamTopTrim",
            (46.6, 0.36, 3.24),
            rotate_offset(base, yaw_deg, (0.0, 23.52, 0.0)),
            accent_rgb,
            MAT_SMOOTH_PLASTIC,
            yaw_deg,
            can_collide=False,
            can_query=False,
            indent=indent + 1,
        )
    )
    parts.append(
        make_part_xml(
            ref,
            "ZoneBeamBottomTrim",
            (45.8, 0.30, 3.16),
            rotate_offset(base, yaw_deg, (0.0, 19.48, 0.0)),
            accent_rgb,
            MAT_SMOOTH_PLASTIC,
            yaw_deg,
            can_collide=False,
            can_query=False,
            indent=indent + 1,
        )
    )
    return make_model_xml(ref, "ZoneArchway", parts, indent=indent)


def build_spawn_runway_gauntlet_preview(ref: RefGen, indent: int = 4) -> List[str]:
    """
    Enclosed HQ Crash-Test Launch Chute (100% inside block (0,0), Z = +34 .. -68) + Off-Road Showcase Courts:
      - HQ Chute Guide Walls along X = -16.5 & +16.5 (Z = +26 .. -58, flaring 30 deg to Z = -66) + Portal Arch at Z = -66
      - Flush floor chevrons at Z = +8, -2, -20, -36, -54
      - Beat 1 (Z = -10.5..-14): 3 cones + 4 Emerald/Gold StarterSmashCrates
      - Beat 2 (Z = -30): Ice-Blue StarterGlassDisplayBarrier + 2 flanking BonusSmashCrates
      - Beat 3 (Z = -46): Gentle 16x2.5x16 Emerald Booster Ramp
      - 4 Off-Road VehicleShowcasePad turntables (< 85 studs of (0, y, 20)) + BlueArmoredCashSafe at (36, 0.30, -42)
    """
    items: List[str] = []
    road_y = 0.16
    chute_steel = (28, 34, 44)
    gold_rgb = (238, 192, 54)
    emerald_rgb = (48, 192, 92)
    portal_emerald = (52, 214, 118)

    # HQ Launch Chute Guide Walls + 30-deg outward flare wings
    flare_dz = 8.0
    flare_rad = math.radians(30.0)
    flare_len = flare_dz / math.cos(flare_rad)
    flare_dx = flare_dz * math.tan(flare_rad)
    for sx in (-1.0, 1.0):
        wx = sx * 16.5
        items.append(
            make_part_xml(ref, "HQChuteGuideWall", (1.0, 3.2, 84.0), (wx, road_y + 1.6, -16.0), chute_steel, MAT_METAL, indent=indent)
        )
        items.append(
            make_part_xml(
                ref,
                "HQChuteSafetyTrim",
                (1.10, 0.35, 84.0),
                (wx, road_y + 3.375, -16.0),
                gold_rgb,
                MAT_SMOOTH_PLASTIC,
                can_collide=False,
                indent=indent,
            )
        )
        fmx = sx * (16.5 + flare_dx * 0.5)
        fmz = -58.0 - flare_dz * 0.5
        fyaw = -sx * 30.0
        items.append(
            make_part_xml(
                ref, "HQChuteFlareWall", (1.0, 3.2, flare_len), (fmx, road_y + 1.6, fmz), chute_steel, MAT_METAL, yaw_deg=fyaw, indent=indent
            )
        )
        items.append(
            make_part_xml(
                ref,
                "HQChuteFlareTrim",
                (1.10, 0.35, flare_len),
                (fmx, road_y + 3.375, fmz),
                gold_rgb,
                MAT_SMOOTH_PLASTIC,
                yaw_deg=fyaw,
                can_collide=False,
                indent=indent,
            )
        )

    # Grand Overhead Non-Colliding HQ Launch Portal Arch at Z = -66
    portal_parts: List[str] = [
        make_part_xml(ref, "PortalPillarW", (2.6, 19.6, 3.0), (-17.8, road_y + 9.8, -66.0), chute_steel, MAT_METAL, can_collide=False, can_query=False, indent=indent + 1),
        make_part_xml(ref, "PortalPillarE", (2.6, 19.6, 3.0), (17.8, road_y + 9.8, -66.0), chute_steel, MAT_METAL, can_collide=False, can_query=False, indent=indent + 1),
        make_part_xml(
            ref,
            "PortalHeaderBeam",
            (39.4, 3.6, 3.4),
            (0.0, road_y + 19.8, -66.0),
            (18, 22, 30),
            MAT_METAL,
            can_collide=False,
            can_query=False,
            children_xml=[
                make_two_line_banner_xml(
                    ref,
                    "MISSION 1  •  HQ PROVING CHUTE",
                    portal_emerald,
                    "1. TARGETS  ->  2. BOSS CHEST  ->  3. GREEN BAY",
                    FACE_BACK,
                    indent + 2,
                ),
                make_two_line_banner_xml(
                    ref,
                    "MISSION 1  •  HQ PROVING CHUTE",
                    portal_emerald,
                    "1. TARGETS  ->  2. BOSS CHEST  ->  3. GREEN BAY",
                    FACE_FRONT,
                    indent + 2,
                ),
            ],
            indent=indent + 1,
        ),
        make_part_xml(
            ref, "PortalTopStripe", (39.8, 0.36, 3.6), (0.0, road_y + 21.65, -66.0), portal_emerald, MAT_SMOOTH_PLASTIC, can_collide=False, can_query=False, indent=indent + 1
        ),
    ]
    items.append(make_model_xml(ref, "HQLaunchPortalArch", portal_parts, indent=indent))

    # Flush floor guide chevrons at Z = +8, -2, -20, -36, -54
    chevron_cols = ((58, 214, 108), (72, 206, 236), (238, 186, 48))
    for ci, cz in enumerate((8.0, -2.0, -20.0, -36.0, -54.0)):
        ccol = chevron_cols[ci % len(chevron_cols)]
        for sx in (-1.0, 1.0):
            items.append(
                make_part_xml(
                    ref,
                    "RunwayGuideChevron",
                    (4.6, 0.03, 0.95),
                    (sx * 1.85, 0.18, cz),
                    ccol,
                    MAT_SMOOTH_PLASTIC,
                    yaw_deg=sx * -32.0,
                    can_collide=False,
                    indent=indent,
                )
            )

    # Beat 1 (Z = -10.5..-14): 3 Traffic Cones + 4 Emerald/Gold StarterSmashCrates
    for cname, cpos in (
        ("TrafficCone_1", (-2.6, road_y + 0.95, -10.5)),
        ("TrafficCone_2", (0.0, road_y + 0.95, -11.4)),
        ("TrafficCone_3", (2.6, road_y + 0.95, -10.5)),
    ):
        items.append(make_part_xml(ref, cname, (1.4, 1.9, 1.4), cpos, (236, 124, 28), MAT_SMOOTH_PLASTIC, indent=indent))

    for idx, cx in enumerate((-5.1, -1.7, 1.7, 5.1), start=1):
        items.append(
            make_part_xml(ref, f"StarterSmashCrate_{idx}", (2.9, 2.9, 2.9), (cx, road_y + 1.45, -14.0), emerald_rgb, MAT_SMOOTH_PLASTIC, indent=indent)
        )

    # Beat 2 (Z = -30): Ice-Blue StarterGlassDisplayBarrier + 2 flanking BonusSmashCrates
    items.append(
        make_part_xml(
            ref,
            "StarterGlassDisplayBarrier",
            (8.2, 4.2, 0.5),
            (0.0, road_y + 2.1, -30.0),
            (96, 198, 244),
            MAT_GLASS,
            transparency=0.26,
            reflectance=0.24,
            indent=indent,
        )
    )
    for idx, bx_off in enumerate((-6.2, 6.2), start=1):
        items.append(
            make_part_xml(ref, f"BonusSmashCrate_{idx}", (3.1, 3.1, 3.1), (bx_off, road_y + 1.55, -30.0), gold_rgb, MAT_METAL, reflectance=0.18, indent=indent)
        )

    # Beat 3 (Z = -46): Gentle 16x2.5x16 Emerald Booster Ramp (yaw 180 on WedgePart so low toe is at +Z facing spawn!)
    booster_parts = [
        make_part_xml(
            ref,
            "RampDeckWedge",
            (16.0, 2.5, 16.0),
            (0.0, road_y + 1.25, -46.0),
            (42, 46, 56),
            MAT_ASPHALT,
            yaw_deg=180.0,
            reflectance=0.04,
            class_name="WedgePart",
            indent=indent + 1,
        ),
        make_part_xml(
            ref,
            "LaunchLipStrip",
            (16.0, 0.32, 0.65),
            (0.0, road_y + 2.4, -53.7),
            emerald_rgb,
            MAT_SMOOTH_PLASTIC,
            can_collide=False,
            indent=indent + 1,
        ),
    ]
    items.append(make_model_xml(ref, "SpawnRunwayStuntRamp", booster_parts, indent=indent))

    # Tier-2 BlueArmoredCashSafe at (36, 0.30, -42)
    items.append(
        make_part_xml(
            ref,
            "BlueArmoredCashSafe",
            (5.8, 5.6, 5.0),
            (36.0, 3.10, -42.0),
            (36, 114, 232),
            MAT_METAL,
            yaw_deg=-52.0,
            reflectance=0.18,
            indent=indent,
        )
    )

    # 4 Off-Road HQ Dealership Turntables ("VehicleShowcasePad")
    items.append(
        build_vehicle_showcase_pad_preview(
            ref, (28.0, 0.30, -60.0), -38.0, (236, 242, 250), (42, 134, 238), "VehicleShowcasePad_Sedan", indent=indent
        )
    )
    items.append(
        build_vehicle_showcase_pad_preview(
            ref, (-28.0, 0.30, -60.0), 38.0, (38, 210, 238), (234, 114, 32), "VehicleShowcasePad_Muscle", indent=indent
        )
    )
    items.append(
        build_vehicle_showcase_pad_preview(
            ref, (48.0, 0.30, 4.0), -90.0, (24, 178, 118), (242, 184, 42), "VehicleShowcasePad_SUV", indent=indent
        )
    )
    items.append(
        build_vehicle_showcase_pad_preview(
            ref, (-48.0, 0.30, 4.0), 90.0, (92, 232, 58), (238, 108, 38), "VehicleShowcasePad_MonsterTruck", indent=indent
        )
    )
    return items


def build_triumphal_arch_preview(
    ref: RefGen,
    pos: Tuple[float, float, float],
    indent: int = 4,
) -> str:
    """Sculpted limestone Triumphal Arch framing Grand Apex Avenue."""
    px, py, pz = pos
    limestone = (212, 214, 218)
    carved_trim = (188, 192, 198)
    bronze_gold = (186, 152, 82)
    span_half = 23.0  # clears 38-stud 4-lane Grand Apex Ave cleanly

    parts: List[str] = [
        make_part_xml(ref, "PierPlinthL", (11.0, 3.2, 13.0), (px - span_half, py + 1.6, pz), carved_trim, MAT_LIMESTONE, indent=indent + 1),
        make_part_xml(ref, "PierPlinthR", (11.0, 3.2, 13.0), (px + span_half, py + 1.6, pz), carved_trim, MAT_LIMESTONE, indent=indent + 1),
        make_part_xml(ref, "LeftPier", (9.2, 28.0, 11.0), (px - span_half, py + 17.2, pz), limestone, MAT_LIMESTONE, indent=indent + 1),
        make_part_xml(ref, "RightPier", (9.2, 28.0, 11.0), (px + span_half, py + 17.2, pz), limestone, MAT_LIMESTONE, indent=indent + 1),
        make_part_xml(ref, "ArchSoffitL", (7.0, 5.0, 10.2), (px - span_half + 6.4, py + 28.2, pz), carved_trim, MAT_LIMESTONE, indent=indent + 1),
        make_part_xml(ref, "ArchSoffitR", (7.0, 5.0, 10.2), (px + span_half - 6.4, py + 28.2, pz), carved_trim, MAT_LIMESTONE, indent=indent + 1),
        make_part_xml(ref, "ArchKeystone", (5.4, 6.4, 11.8), (px, py + 31.6, pz), bronze_gold, MAT_MARBLE, reflectance=0.08, indent=indent + 1),
        make_part_xml(
            ref,
            "EntablatureFrieze",
            (span_half * 2.0 + 12.0, 6.4, 12.4),
            (px, py + 34.4, pz),
            limestone,
            MAT_LIMESTONE,
            children_xml=[
                make_surface_sign_xml(ref, "IRONHAVEN TRIUMPHAL ARCH", (128, 96, 44), FACE_FRONT, indent + 2),
                make_surface_sign_xml(ref, "IRONHAVEN TRIUMPHAL ARCH", (128, 96, 44), FACE_BACK, indent + 2),
            ],
            indent=indent + 1,
        ),
        make_part_xml(ref, "AtticCornice", (span_half * 2.0 + 14.4, 2.4, 14.0), (px, py + 38.8, pz), carved_trim, MAT_MARBLE, indent=indent + 1),
        make_part_xml(ref, "AtticCrest", (34.0, 4.4, 9.6), (px, py + 42.0, pz), limestone, MAT_LIMESTONE, indent=indent + 1),
    ]
    return make_model_xml(ref, "IronhavenTriumphalArch", parts, indent=indent)


def build_fountain_preview(
    ref: RefGen,
    pos: Tuple[float, float, float],
    indent: int = 4,
) -> str:
    """Multi-tier sculpted white marble plaza fountain with sunlit sapphire water."""
    px, py, pz = pos
    marble = (238, 234, 226)
    water = (56, 168, 232)
    bronze = (176, 138, 76)
    parts: List[str] = [
        make_part_xml(ref, "FountainOuterBasin", (20.0, 2.2, 20.0), (px, py + 1.1, pz), marble, MAT_MARBLE, reflectance=0.06, indent=indent + 1),
        make_part_xml(ref, "FountainWaterLower", (17.2, 1.5, 17.2), (px, py + 1.7, pz), water, MAT_GLASS, transparency=0.22, reflectance=0.24, indent=indent + 1),
        make_part_xml(ref, "FountainCenterPedestal", (5.4, 5.6, 5.4), (px, py + 4.2, pz), marble, MAT_MARBLE, reflectance=0.06, indent=indent + 1),
        make_part_xml(ref, "FountainUpperBowl", (10.4, 1.4, 10.4), (px, py + 7.2, pz), marble, MAT_MARBLE, reflectance=0.06, indent=indent + 1),
        make_part_xml(ref, "FountainWaterUpper", (8.8, 0.9, 8.8), (px, py + 7.7, pz), water, MAT_GLASS, transparency=0.20, reflectance=0.24, can_collide=False, indent=indent + 1),
        make_part_xml(ref, "FountainCrownFinial", (2.2, 4.2, 2.2), (px, py + 10.2, pz), bronze, MAT_METAL, reflectance=0.22, indent=indent + 1),
        make_part_xml(ref, "FountainCascadeJet", (1.2, 5.8, 1.2), (px, py + 14.2, pz), (190, 238, 255), MAT_GLASS, transparency=0.28, can_collide=False, indent=indent + 1),
    ]
    return make_model_xml(ref, "LeoPlazaMarbleFountain", parts, indent=indent)


def build_charging_bull_preview(
    ref: RefGen,
    pos: Tuple[float, float, float],
    yaw_deg: float = -25.0,
    indent: int = 4,
) -> str:
    """Sculpted Financial-District Charging Bronze Bull on a dark granite plinth."""
    base = (pos[0], pos[1], pos[2])
    bronze = (168, 122, 58)
    horn_gold = (224, 192, 118)
    granite = (58, 60, 66)
    parts: List[str] = [
        make_part_xml(ref, "BullPlinth", (8.4, 1.6, 14.2), rotate_offset(base, yaw_deg, (0.0, 0.8, 0.0)), granite, MAT_GRANITE, yaw_deg, reflectance=0.04, indent=indent + 1),
        make_part_xml(ref, "BullTorso", (4.2, 3.8, 7.6), rotate_offset(base, yaw_deg, (0.0, 4.5, 0.4)), bronze, MAT_METAL, yaw_deg, reflectance=0.24, indent=indent + 1),
        make_part_xml(ref, "BullShoulders", (4.8, 4.4, 3.8), rotate_offset(base, yaw_deg, (0.0, 5.0, -2.4)), bronze, MAT_METAL, yaw_deg, reflectance=0.26, indent=indent + 1),
        make_part_xml(ref, "BullHead", (3.0, 2.8, 3.2), rotate_offset(base, yaw_deg, (0.0, 4.3, -4.8)), bronze, MAT_METAL, yaw_deg, reflectance=0.26, indent=indent + 1),
        make_part_xml(ref, "BullHornL", (0.45, 1.8, 0.45), rotate_offset(base, yaw_deg, (-1.65, 5.4, -5.2)), horn_gold, MAT_METAL, yaw_deg, reflectance=0.32, can_collide=False, indent=indent + 1),
        make_part_xml(ref, "BullHornR", (0.45, 1.8, 0.45), rotate_offset(base, yaw_deg, (1.65, 5.4, -5.2)), horn_gold, MAT_METAL, yaw_deg, reflectance=0.32, can_collide=False, indent=indent + 1),
        make_part_xml(ref, "BullLegFL", (1.0, 2.8, 1.0), rotate_offset(base, yaw_deg, (-1.4, 2.6, -2.8)), bronze, MAT_METAL, yaw_deg, reflectance=0.22, indent=indent + 1),
        make_part_xml(ref, "BullLegFR", (1.0, 2.8, 1.0), rotate_offset(base, yaw_deg, (1.4, 2.6, -2.2)), bronze, MAT_METAL, yaw_deg, reflectance=0.22, indent=indent + 1),
        make_part_xml(ref, "BullLegRL", (1.1, 2.8, 1.1), rotate_offset(base, yaw_deg, (-1.4, 2.6, 3.0)), bronze, MAT_METAL, yaw_deg, reflectance=0.22, indent=indent + 1),
        make_part_xml(ref, "BullLegRR", (1.1, 2.8, 1.1), rotate_offset(base, yaw_deg, (1.4, 2.6, 2.6)), bronze, MAT_METAL, yaw_deg, reflectance=0.22, indent=indent + 1),
    ]
    return make_model_xml(ref, "ChargingBronzeBull", parts, indent=indent)


def is_emerald_park_block(bx: int, bz: int) -> bool:
    return (bx == -1 and bz == 0) or (bx <= -1 and bz >= 1)


def build_leo_city_edit_preview_xml(ref: RefGen) -> str:
    """
    Builds Workspace.LeoCity_EditPreview so opening WorldOfDestruction.rbxlx in Roblox Studio
    Edit Mode immediately showcases the Cold-Overcast Fictional Ironhaven / Leo City:
      - Void-proof SafetyBedrockFloor at Y = -6 + enclosed outer PerimeterHighwayBarriers
      - Matte Asphalt roads (Reflectance = 0.04 <= 0.08) with ZERO Z-fighting intersections
        (East-West cross-streets segmented cleanly between continuous North-South avenues)
      - 4-sided windowed skyscrapers in cool overcast stone, slate & steel-blue glass
      - Unified Emerald Stunt Commons meadow with zero concrete curb borders
      - Sculpted Ironhaven Triumphal Arch, Multi-Tier Marble Fountain, and Charging Bronze Bull
      - ZERO real-world IP / place names anywhere
    Replaced cleanly at runtime by WorldBuilderService.script.luau.
    """
    block_size = 180.0
    road_width = 38.0
    grid_radius = 2
    usable = block_size - road_width
    total_span = (grid_radius * 2 + 1) * block_size + 280.0
    grid_extent = (grid_radius + 1) * block_size
    bedrock_tile = 2048.0  # Strictly <= 2048-stud Roblox BasePart.Size engine limit (2x2 tiles = 4096x4096)

    ground_items: List[str] = [
        make_part_xml(
            ref,
            "SafetyBedrockFloor",
            (bedrock_tile, 8.0, bedrock_tile),
            (-bedrock_tile * 0.5, -6.0, -bedrock_tile * 0.5),
            (40, 44, 52),
            MAT_SLATE,
            reflectance=0.0,
            indent=4,
        ),
        make_part_xml(
            ref,
            "SafetyBedrockFloor",
            (bedrock_tile, 8.0, bedrock_tile),
            (bedrock_tile * 0.5, -6.0, -bedrock_tile * 0.5),
            (40, 44, 52),
            MAT_SLATE,
            reflectance=0.0,
            indent=4,
        ),
        make_part_xml(
            ref,
            "SafetyBedrockFloor",
            (bedrock_tile, 8.0, bedrock_tile),
            (-bedrock_tile * 0.5, -6.0, bedrock_tile * 0.5),
            (40, 44, 52),
            MAT_SLATE,
            reflectance=0.0,
            indent=4,
        ),
        make_part_xml(
            ref,
            "SafetyBedrockFloor",
            (bedrock_tile, 8.0, bedrock_tile),
            (bedrock_tile * 0.5, -6.0, bedrock_tile * 0.5),
            (40, 44, 52),
            MAT_SLATE,
            reflectance=0.0,
            indent=4,
        ),
        make_part_xml(
            ref,
            "CityBaseplate",
            (total_span, 4.0, total_span),
            (0.0, -2.16, 0.0),
            (50, 56, 64),
            MAT_CONCRETE,
            reflectance=0.0,
            indent=4,
        ),
        make_part_xml(
            ref,
            "IronhavenHarborWater",
            (380.0, 3.6, total_span),
            ((grid_radius + 1.2) * block_size, -1.8, 0.0),
            (46, 86, 118),
            MAT_GLASS,
            transparency=0.14,
            reflectance=0.18,
            indent=4,
        ),
    ]

    # Void-proof Perimeter Highway Crash Barriers enclosing the outer ring
    barrier_offset = grid_extent + 6.0
    barrier_span = barrier_offset * 2.0 + 8.0
    barrier_h = 9.0
    for b_name, b_size, b_pos in (
        ("PerimeterBarrierNorth", (barrier_span, barrier_h, 6.0), (0.0, barrier_h * 0.5, -barrier_offset)),
        ("PerimeterBarrierSouth", (barrier_span, barrier_h, 6.0), (0.0, barrier_h * 0.5, barrier_offset)),
        ("PerimeterBarrierWest", (6.0, barrier_h, barrier_span), (-barrier_offset, barrier_h * 0.5, 0.0)),
        ("PerimeterBarrierEast", (6.0, barrier_h, barrier_span), (barrier_offset, barrier_h * 0.5, 0.0)),
    ):
        ground_items.append(
            make_part_xml(
                ref,
                b_name,
                b_size,
                b_pos,
                (64, 70, 82),
                MAT_CONCRETE,
                reflectance=0.02,
                indent=4,
            )
        )

    roads_items: List[str] = []
    buildings_items: List[str] = []
    landmarks_items: List[str] = []
    zones_items: List[str] = []

    # Continuous North-South avenues (including GrandApexAveNS at x = 0.0), all matte Asphalt (Reflectance = 0.04 <= 0.08)
    ns_avenues = sorted([0.0] + [(i + 0.5) * block_size for i in range(-grid_radius - 1, grid_radius + 1)])
    ew_streets = sorted([(i + 0.5) * block_size for i in range(-grid_radius - 1, grid_radius + 1)])

    for rx in ns_avenues:
        road_name = "GrandApexAveNS" if abs(rx) < 0.01 else "RoadNS"
        roads_items.append(
            make_part_xml(
                ref,
                road_name,
                (road_width, 0.32, grid_extent * 2.0),
                (rx, 0.0, 0.0),
                (34, 36, 42),
                MAT_ASPHALT,
                reflectance=0.04,
                indent=4,
            )
        )
        for z in range(int(-grid_extent + 24), int(grid_extent - 24) + 1, 56):
            # Skip lane dashes inside EW intersections so markings stay crisp
            if any(abs(z - rz) < (road_width * 0.5 + 6.0) for rz in ew_streets):
                continue
            roads_items.append(
                make_part_xml(
                    ref,
                    "LaneDashNS",
                    (0.8, 0.04, 12.0),
                    (rx, 0.18, float(z)),
                    (224, 184, 64),
                    MAT_SMOOTH_PLASTIC,
                    reflectance=0.02,
                    can_collide=False,
                    indent=4,
                )
            )

    # Segmented East-West cross-streets: stop flush at every NS avenue edge (ZERO Z-fighting overlaps!)
    ew_x_stops = [-grid_extent] + ns_avenues + [grid_extent]
    for rz in ew_streets:
        for seg_idx in range(len(ew_x_stops) - 1):
            left_center = ew_x_stops[seg_idx]
            right_center = ew_x_stops[seg_idx + 1]
            x_min = left_center + (road_width * 0.5 if seg_idx > 0 else 0.0)
            x_max = right_center - (road_width * 0.5 if seg_idx < len(ew_x_stops) - 2 else 0.0)
            seg_len = x_max - x_min
            if seg_len <= 1.0:
                continue
            # Do not cut asphalt streets through the interior of the unified Emerald Stunt Commons meadow
            seg_mid_x = (x_min + x_max) * 0.5
            if seg_mid_x < -block_size * 0.5 and rz > block_size * 0.6 and rz < grid_extent - block_size * 0.4:
                continue

            roads_items.append(
                make_part_xml(
                    ref,
                    "RoadEW",
                    (seg_len, 0.32, road_width),
                    (seg_mid_x, 0.0, rz),
                    (34, 36, 42),
                    MAT_ASPHALT,
                    reflectance=0.04,
                    indent=4,
                )
            )
            dash_x = x_min + 14.0
            while dash_x <= x_max - 14.0:
                roads_items.append(
                    make_part_xml(
                        ref,
                        "LaneDashEW",
                        (11.0, 0.04, 0.8),
                        (dash_x, 0.18, rz),
                        (224, 184, 64),
                        MAT_SMOOTH_PLASTIC,
                        reflectance=0.02,
                        can_collide=False,
                        indent=4,
                    )
                )
                dash_x += 48.0

    # Crosswalks around central Downtown & Leo Plaza intersections
    for rx in (-270.0, -90.0, 0.0, 90.0, 270.0):
        for rz in (-270.0, -90.0, 90.0, 270.0):
            for s in (-2, -1, 1, 2):
                roads_items.append(
                    make_part_xml(
                        ref,
                        "CrosswalkN",
                        (3.0, 0.04, 1.4),
                        (rx + s * 5.2, 0.18, rz - road_width * 0.5 - 2.2),
                        (218, 222, 228),
                        MAT_SMOOTH_PLASTIC,
                        reflectance=0.02,
                        can_collide=False,
                        indent=4,
                    )
                )

    # Unified continuous Emerald Stunt Commons meadow covering bx in [-grid_radius..-1], bz in [1..grid_radius]
    park_x_min = -grid_radius * block_size - usable * 0.5
    park_x_max = -1 * block_size + usable * 0.5
    park_z_min = 1 * block_size - usable * 0.5
    park_z_max = grid_radius * block_size + usable * 0.5
    ground_items.append(
        make_part_xml(
            ref,
            "UnifiedEmeraldCommonsMeadow",
            (park_x_max - park_x_min, 0.28, park_z_max - park_z_min),
            ((park_x_min + park_x_max) * 0.5, 0.22, (park_z_min + park_z_max) * 0.5),
            (68, 146, 72),
            MAT_GRASS,
            reflectance=0.0,
            indent=4,
        )
    )

    # Sculpted Ironhaven Triumphal Arch in Emerald Monument Commons (-180, 0.34, 146) + 6 Color-Coded Mission Archways
    landmarks_items.append(build_triumphal_arch_preview(ref, (-180.0, 0.34, 146.0), indent=4))
    for z_pos, z_yaw, z_title, z_sub, z_rgb in (
        ((0.0, 0.0, -114.0), 0.0, "MISSION 2  •  NEON ARCADE", "TIER 1+  •  FOLLOW GOLD ARROW", (52, 214, 118)),
        ((114.0, 0.0, 0.0), 90.0, "MISSION 3  •  GOLD BANK HEIST", "TIER 2 CAR  •  SMASH VAULT & ESCAPE", (48, 138, 248)),
        ((-114.0, 0.0, 180.0), -90.0, "MISSION 4  •  SCRAPYARD FOUNDRY", "TIER 2+ CAR  •  FOUNDRY SMELTER", (244, 184, 38)),
        ((0.0, 0.0, -354.0), 0.0, "MISSION 5  •  FUEL CONVOY", "TIER 3 CAR  •  EXPLOSIVE TANKERS", (244, 132, 36)),
        ((0.0, 0.0, -534.0), 0.0, "MISSION 7  •  DIAMOND FORTRESS", "TIER 4 MONSTER  •  HEAVY VAULTS", (242, 84, 42)),
        ((294.0, 0.0, -180.0), 90.0, "MISSION 10  •  SKYSCRAPER COLLAPSE", "TIER 5+ DOZER  •  TOWER DEMOLITION", (168, 82, 246)),
    ):
        zones_items.append(build_zone_archway_preview(ref, z_pos, z_yaw, z_title, z_sub, z_rgb, indent=4))

    facade_materials = (MAT_LIMESTONE, MAT_SLATE, MAT_BRICK, MAT_GRANITE)

    # City blocks, plazas, landmarks, parks, and 4-sided cold-overcast skyscrapers
    for bx in range(-grid_radius, grid_radius + 1):
        for bz in range(-grid_radius, grid_radius + 1):
            ox, oz = bx * block_size, bz * block_size
            in_park = is_emerald_park_block(bx, bz)

            # Park blocks have NO concrete sidewalk/curb border slabs!
            if not in_park:
                if bx != 0:
                    ground_items.append(
                        make_part_xml(
                            ref,
                            "SidewalkBlock",
                            (usable, 0.20, usable),
                            (ox, 0.20, oz),
                            (138, 142, 148),
                            MAT_CONCRETE,
                            reflectance=0.02,
                            indent=4,
                        )
                    )
                else:
                    side_w = (usable - road_width) * 0.5
                    ground_items.append(
                        make_part_xml(
                            ref,
                            "SidewalkBlockW",
                            (side_w, 0.20, usable),
                            (ox - (road_width * 0.5 + side_w * 0.5), 0.20, oz),
                            (144, 148, 154),
                            MAT_CONCRETE,
                            reflectance=0.02,
                            indent=4,
                        )
                    )
                    ground_items.append(
                        make_part_xml(
                            ref,
                            "SidewalkBlockE",
                            (side_w, 0.20, usable),
                            (ox + (road_width * 0.5 + side_w * 0.5), 0.20, oz),
                            (144, 148, 154),
                            MAT_CONCRETE,
                            reflectance=0.02,
                            indent=4,
                        )
                    )

            if bx == 0 and bz == 0:
                # Leo Plaza Demolition HQ: Enclosed Launch Chute, 4 Off-Road VehicleShowcasePad Turntables, Fountain, Bull, Speed Shop & Mechanic Bay
                zones_items.extend(build_spawn_runway_gauntlet_preview(ref, indent=4))
                landmarks_items.append(build_fountain_preview(ref, (ox - 34.0, 0.30, oz + 52.0), indent=4))
                landmarks_items.append(build_charging_bull_preview(ref, (ox + 42.0, 0.30, oz + 34.0), yaw_deg=-25.0, indent=4))
                landmarks_items.append(
                    make_part_xml(
                        ref,
                        "ArmoredCashTruck",
                        (6.8, 4.4, 15.6),
                        (ox + 44.0, 2.5, oz + 58.0),
                        (42, 50, 64),
                        MAT_METAL,
                        reflectance=0.08,
                        indent=4,
                    )
                )
                landmarks_items.append(
                    make_part_xml(
                        ref,
                        "MegaCorpBankVault",
                        (10.5, 8.2, 7.6),
                        (ox + 58.0, 4.4, oz + 56.0),
                        (218, 174, 48),
                        MAT_METAL,
                        reflectance=0.14,
                        indent=4,
                    )
                )
                zones_items.append(
                    build_speed_shop_preview(ref, (ox + 52.0, 0.0, oz - 28.0), -90.0, "PlazaSpeedShop", indent=4)
                )
                zones_items.append(
                    build_mechanic_bay_preview(ref, (ox - 52.0, 0.0, oz - 28.0), 90.0, "PlazaMechanicRepairBay", indent=4)
                )
            elif bx == 1 and bz == 0:
                zones_items.append(build_speed_shop_preview(ref, (ox, 0.0, oz - 24.0), -90.0, "SpeedShop", indent=4))
                buildings_items.append(
                    build_skyscraper_preview(
                        ref,
                        (ox - 36.0, 0.3, oz + 34.0),
                        34.0,
                        34.0,
                        195.0,
                        (222, 214, 198),
                        "ApexAveEastTowerA",
                        facade_material=MAT_LIMESTONE,
                        indent=4,
                    )
                )
                buildings_items.append(
                    build_skyscraper_preview(
                        ref,
                        (ox + 36.0, 0.3, oz + 34.0),
                        34.0,
                        34.0,
                        235.0,
                        (44, 86, 138),
                        "ApexAveEastTowerB",
                        facade_material=MAT_GLASS,
                        indent=4,
                    )
                )
            elif in_park:
                if bx == -1 and bz == 0:
                    ground_items.append(
                        make_part_xml(
                            ref,
                            "WestCommonsMeadowParcel",
                            (usable, 0.28, usable),
                            (ox, 0.22, oz),
                            (72, 152, 76),
                            MAT_GRASS,
                            reflectance=0.0,
                            indent=4,
                        )
                    )
                    zones_items.append(
                        build_mechanic_bay_preview(ref, (ox + 38.0, 0.0, oz - 36.0), 90.0, "MechanicRepairBay", indent=4)
                    )
                else:
                    if bx == -2 and bz == 2:
                        ground_items.append(
                            make_part_xml(
                                ref,
                                "EmeraldCommonsPond",
                                (78.0, 0.26, 58.0),
                                (ox, 0.30, oz),
                                (54, 118, 162),
                                MAT_GLASS,
                                transparency=0.14,
                                reflectance=0.18,
                                indent=4,
                            )
                        )
                    zones_items.append(
                        build_stunt_ramp_preview(
                            ref, (ox - 14.0, 0.36, oz - 24.0), 180.0, 26.0, 6.2, 38.0, "EmeraldLakeMegaJump", indent=4
                        )
                    )
                for tx_off, tz_off, th in ((-36.0, 32.0, 22.0), (34.0, 28.0, 19.0), (28.0, -30.0, 24.0)):
                    landmarks_items.append(
                        build_park_tree_preview(ref, (ox + tx_off, 0.34, oz + tz_off), height=th, indent=4)
                    )
            elif bx == 0 and bz != 0:
                is_leo_block = bz == -1
                seed = abs(bz * 19)
                h_nw = 310.0 if is_leo_block else float(185 + (seed % 95))
                h_ne = 265.0 if is_leo_block else float(170 + ((seed + 37) % 105))
                h_sw = 240.0 if is_leo_block else float(160 + ((seed + 61) % 110))
                h_se = 280.0 if is_leo_block else float(195 + ((seed + 83) % 95))
                buildings_items.append(
                    build_skyscraper_preview(
                        ref,
                        (ox - 44.0, 0.3, oz - 32.0),
                        36.0,
                        36.0,
                        h_nw,
                        (228, 222, 208) if is_leo_block else (216, 208, 194),
                        "LeoTower" if is_leo_block else "ApexAveTowerNW",
                        is_leo_tower=is_leo_block,
                        facade_material=MAT_LIMESTONE,
                        indent=4,
                    )
                )
                buildings_items.append(
                    build_skyscraper_preview(
                        ref,
                        (ox + 44.0, 0.3, oz - 32.0),
                        36.0,
                        36.0,
                        h_ne,
                        (42, 84, 136),
                        "ApexAveTowerNE",
                        facade_material=MAT_GLASS,
                        indent=4,
                    )
                )
                buildings_items.append(
                    build_skyscraper_preview(
                        ref,
                        (ox - 44.0, 0.3, oz + 32.0),
                        36.0,
                        36.0,
                        h_sw,
                        (172, 74, 56),
                        "ApexAveTowerSW",
                        facade_material=MAT_BRICK,
                        indent=4,
                    )
                )
                buildings_items.append(
                    build_skyscraper_preview(
                        ref,
                        (ox + 44.0, 0.3, oz + 32.0),
                        36.0,
                        36.0,
                        h_se,
                        (58, 66, 78),
                        "ApexAveTowerSE",
                        facade_material=MAT_GRANITE,
                        indent=4,
                    )
                )
                if is_leo_block:
                    zones_items.append(
                        build_stunt_ramp_preview(
                            ref,
                            (ox - 44.0, 0.3 + h_nw, oz - 32.0 - 36.0 * 0.3),
                            0.0,
                            26.0,
                            6.5,
                            38.0,
                            "RooftopMegaJump",
                            indent=4,
                        )
                    )
                elif bz == -2:
                    zones_items.append(
                        build_mechanic_bay_preview(ref, (ox - 44.0, 0.0, oz), 90.0, "NorthMechanicRepairBay", indent=4)
                    )
            elif bx == 2 and bz == 2:
                zones_items.append(build_speed_shop_preview(ref, (ox, 0.0, oz), 180.0, "EastSpeedShop", indent=4))
            elif bx == grid_radius:
                ground_items.append(
                    make_part_xml(
                        ref,
                        "IronhavenPierDeck",
                        (usable, 0.24, usable),
                        (ox, 0.24, oz),
                        (138, 142, 148),
                        MAT_CONCRETE,
                        indent=4,
                    )
                )
                ground_items.append(
                    make_part_xml(
                        ref,
                        "HarborBoardwalkDeck",
                        (26.0, 0.24, usable),
                        (ox - 26.0, 0.34, oz),
                        (124, 92, 66),
                        MAT_WOOD_PLANKS,
                        indent=4,
                    )
                )
                zones_items.append(
                    build_stunt_ramp_preview(ref, (ox + 8.0, 0.36, oz), 0.0, 26.0, 6.5, 38.0, "HarborPierStuntJump", indent=4)
                )
            elif bx == -2 and bz == -2:
                buildings_items.append(
                    make_part_xml(ref, "ShippingContainerRed", (8.4, 8.6, 22.0), (ox + 13.4, 4.6, oz + 14.0), (205, 56, 44), MAT_METAL, reflectance=0.06, indent=4)
                )
                buildings_items.append(
                    make_part_xml(ref, "ShippingContainerBlue", (8.4, 8.6, 22.0), (ox + 22.6, 4.6, oz + 14.0), (42, 112, 196), MAT_METAL, reflectance=0.06, indent=4)
                )
                buildings_items.append(
                    make_part_xml(ref, "ShippingContainerGold", (8.4, 8.6, 22.0), (ox + 13.4, 13.4, oz + 14.0), (236, 172, 38), MAT_METAL, reflectance=0.06, indent=4)
                )
                buildings_items.append(
                    make_part_xml(ref, "OctaneForgeCanopy", (44.0, 2.2, 28.0), (ox - 24.0, 18.6, oz - 18.0), (210, 48, 42), MAT_METAL, reflectance=0.06, indent=4)
                )
            else:
                seed = abs(bx * 5 + bz * 11)
                high_contrast_palettes = (
                    ((220, 212, 196), MAT_LIMESTONE),
                    ((168, 76, 58), MAT_BRICK),
                    ((40, 82, 134), MAT_GLASS),
                    ((62, 68, 80), MAT_GRANITE),
                )
                p0 = high_contrast_palettes[seed % 4]
                p1 = high_contrast_palettes[(seed + 1) % 4]
                p2 = high_contrast_palettes[(seed + 2) % 4]
                p3 = high_contrast_palettes[(seed + 3) % 4]
                quads = [
                    (-34.0, -34.0, 36.0, 36.0, 145.0 + float((seed * 13) % 75), p0[0], p0[1]),
                    (34.0, -34.0, 34.0, 34.0, 175.0 + float((seed * 17) % 85), p1[0], p1[1]),
                    (-34.0, 34.0, 34.0, 34.0, 195.0 + float((seed * 23) % 75), p2[0], p2[1]),
                    (34.0, 34.0, 36.0, 36.0, 215.0 + float((seed * 29) % 70), p3[0], p3[1]),
                ]
                for q_idx, (qx, qz, qw, qd, qh, qtint, qmat) in enumerate(quads, start=1):
                    buildings_items.append(
                        build_skyscraper_preview(
                            ref,
                            (ox + qx, 0.3, oz + qz),
                            qw,
                            qd,
                            qh,
                            qtint,
                            f"IronhavenTower_{q_idx}",
                            is_leo_tower=False,
                            facade_material=qmat,
                            indent=4,
                        )
                    )

    subfolders = [
        make_folder_item(ref, "Ground", ground_items, indent=3),
        make_folder_item(ref, "Roads", roads_items, indent=3),
        make_folder_item(ref, "Landmarks", landmarks_items, indent=3),
        make_folder_item(ref, "InteractiveZones", zones_items, indent=3),
        make_folder_item(ref, "Buildings", buildings_items, indent=3),
    ]
    return make_model_xml(ref, "LeoCity_EditPreview", subfolders, indent=2)


def workspace_streaming_xml(streaming: bool) -> str:
    if not streaming:
        return '\t\t\t<bool name="StreamingEnabled">false</bool>'
    return (
        '\t\t\t<bool name="StreamingEnabled">true</bool>\n'
        f'\t\t\t<int name="StreamingMinRadius">{STREAMING_MIN_RADIUS}</int>\n'
        f'\t\t\t<int name="StreamingTargetRadius">{STREAMING_TARGET_RADIUS}</int>'
    )


def build_workspace_xml(ref: RefGen, streaming: bool = False) -> str:
    ws_ref = ref.next()
    cam_ref = ref.next()
    terrain_ref = ref.next()
    spawn_ref = ref.next()

    cam_cframe_xml = cframe_look_at_xml((0.0, 48.0, 92.0), (0.0, 14.0, -24.0), indent=4, name="CFrame")
    cam_focus_xml = cframe_yaw_xml(0.0, 14.0, -24.0, 0.0, indent=4, name="Focus")
    edit_preview_xml = build_leo_city_edit_preview_xml(ref)
    spawn_color_xml = color_xml(64, 72, 86, indent=4)
    streaming_xml = workspace_streaming_xml(streaming)

    return f"""\t<Item class="Workspace" referent="{ws_ref}">
\t\t<Properties>
\t\t\t<string name="Name">Workspace</string>
\t\t\t<Ref name="CurrentCamera">{cam_ref}</Ref>
\t\t\t<float name="Gravity">196.2</float>
\t\t\t<float name="FallenPartsDestroyHeight">-250</float>
\t\t\t<bool name="FilteringEnabled">true</bool>
{streaming_xml}
\t\t</Properties>
\t\t<Item class="Camera" referent="{cam_ref}">
\t\t\t<Properties>
\t\t\t\t<string name="Name">Camera</string>
\t\t\t\t<token name="CameraType">0</token>
\t\t\t\t<float name="FieldOfView">70</float>
{cam_cframe_xml}
{cam_focus_xml}
\t\t\t</Properties>
\t\t</Item>
\t\t<Item class="Terrain" referent="{terrain_ref}">
\t\t\t<Properties>
\t\t\t\t<string name="Name">Terrain</string>
\t\t\t\t<Color3 name="WaterColor"><R>0.1333</R><G>0.3843</G><B>0.5490</B></Color3>
\t\t\t\t<float name="WaterReflectance">0.75</float>
\t\t\t\t<float name="WaterTransparency">0.15</float>
\t\t\t\t<float name="WaterWaveSize">0.12</float>
\t\t\t\t<float name="WaterWaveSpeed">8</float>
\t\t\t</Properties>
\t\t\t<Item class="Clouds" referent="{ref.next()}">
\t\t\t\t<Properties>
\t\t\t\t\t<string name="Name">Clouds</string>
\t\t\t\t\t<float name="Cover">0.92</float>
\t\t\t\t\t<float name="Density">0.72</float>
\t\t\t\t\t<Color3 name="Color"><R>0.6196</R><G>0.6588</G><B>0.7137</B></Color3>
\t\t\t\t\t<bool name="Enabled">true</bool>
\t\t\t\t</Properties>
\t\t\t</Item>
\t\t</Item>
\t\t<Item class="SpawnLocation" referent="{spawn_ref}">
\t\t\t<Properties>
\t\t\t\t<string name="Name">SpawnLocation</string>
\t\t\t\t<bool name="Anchored">true</bool>
\t\t\t\t<bool name="CanCollide">true</bool>
\t\t\t\t<bool name="Neutral">true</bool>
\t\t\t\t<float name="Transparency">0</float>
\t\t\t\t<token name="Material">{MAT_CONCRETE}</token>
\t\t\t\t<token name="TopSurface">0</token>
\t\t\t\t<token name="BottomSurface">0</token>
\t\t\t\t<Vector3 name="size">
\t\t\t\t\t<X>16</X>
\t\t\t\t\t<Y>1</Y>
\t\t\t\t\t<Z>16</Z>
\t\t\t\t</Vector3>
{spawn_color_xml}
{cframe_yaw_xml(0.0, 0.5, 20.0, 0.0, indent=4)}
\t\t\t</Properties>
\t\t</Item>
{edit_preview_xml}
\t</Item>"""


def _load_studio_asset_bundle(ref: RefGen) -> Tuple[Optional[str], Optional[str]]:
    """
    Loads Roblox/assets/wod_studio_assets.xml (containing Studio-generated MaterialService
    PBR MaterialVariants and ReplicatedStorage.WODMeshTemplates 3D MeshParts) and rewrites
    every Item referent via `ref.next()` so referent IDs never collide.
    Returns (material_service_xml, wod_mesh_templates_folder_xml).
    """
    if not STUDIO_ASSETS_FILE.exists():
        return None, None
    try:
        tree = ET.parse(STUDIO_ASSETS_FILE)
    except ET.ParseError:
        return None, None
    bundle_root = tree.getroot()

    STRIP_PROP_TAGS = {"SharedString", "UniqueId", "SecurityCapabilities"}
    STRIP_PROP_NAMES = {"DefinesCapabilities", "SerializedOverrides", "HistoryId", "UniqueId", "SourceAssetId"}

    ref_map: dict[str, str] = {}

    def map_referents_and_sanitize(elem: ET.Element) -> None:
        if elem.tag == "Item" and "referent" in elem.attrib:
            old_ref = elem.attrib["referent"]
            new_ref = ref.next()
            ref_map[old_ref] = new_ref
            elem.attrib["referent"] = new_ref
        elif elem.tag == "Properties":
            for prop in list(elem):
                if prop.tag in STRIP_PROP_TAGS or prop.attrib.get("name", "") in STRIP_PROP_NAMES:
                    elem.remove(prop)
        for ch in elem:
            map_referents_and_sanitize(ch)

    def remap_internal_refs(elem: ET.Element) -> None:
        if elem.tag == "Ref" and elem.text and elem.text in ref_map:
            elem.text = ref_map[elem.text]
        for ch in elem:
            remap_internal_refs(ch)

    mat_xml: Optional[str] = None
    mesh_xml: Optional[str] = None
    items = bundle_root.findall("Item")
    for item in items:
        map_referents_and_sanitize(item)
    for item in items:
        remap_internal_refs(item)
        cls = item.attrib.get("class", "")
        raw = ET.tostring(item, encoding="unicode").strip()
        if cls == "MaterialService":
            mat_xml = "\t" + raw
        elif cls == "Folder":
            mesh_xml = "\t\t" + raw
    return mat_xml, mesh_xml


def build_material_service_xml(ref: RefGen, studio_mat_xml: Optional[str] = None) -> str:
    if studio_mat_xml:
        return studio_mat_xml
    return (
        f'\t<Item class="MaterialService" referent="{ref.next()}">\n'
        f"\t\t<Properties>\n"
        f'\t\t\t<string name="Name">MaterialService</string>\n'
        f'\t\t\t<bool name="Use2022Materials">true</bool>\n'
        f"\t\t</Properties>\n"
        f"\t</Item>"
    )


def build_lighting_xml(ref: RefGen) -> str:
    """
    Cold Grey & Cloudy Overcast Atmosphere ("OvercastCold" canonical default):
      ClockTime = 14.3 (14:18:00), Brightness = 1.90 (<= 2.0), ExposureCompensation = 0.10,
      Atmosphere.Density = 0.145 (<= 0.20), Technology = Future (token 4), CelestialBodiesShown = false,
      SunAngularSize = 0, SunRays.Enabled = false, anti-bloom Threshold = 2.25 / Intensity = 0.10 / Size = 18,
      Ambient = RGB(96, 104, 118), OutdoorAmbient = RGB(124, 134, 148).
      Synced 1:1 with Roblox/default.project.json and GraphicsAndAtmosphereService.
    """
    return f"""\t<Item class="Lighting" referent="{ref.next()}">
\t\t<Properties>
\t\t\t<string name="Name">Lighting</string>
\t\t\t<token name="Technology">4</token>
\t\t\t<float name="Brightness">1.48</float>
\t\t\t<float name="ClockTime">14.3</float>
\t\t\t<string name="TimeOfDay">14:18:00</string>
\t\t\t<float name="ExposureCompensation">-0.03</float>
\t\t\t<float name="EnvironmentDiffuseScale">0.95</float>
\t\t\t<float name="EnvironmentSpecularScale">0.95</float>
\t\t\t<float name="GeographicLatitude">41.5</float>
\t\t\t<bool name="GlobalShadows">true</bool>
\t\t\t<float name="ShadowSoftness">0.24</float>
\t\t\t<Color3 name="Ambient"><R>0.3765</R><G>0.4078</G><B>0.4627</B></Color3>
\t\t\t<Color3 name="OutdoorAmbient"><R>0.4863</R><G>0.5255</G><B>0.5804</B></Color3>
\t\t\t<Color3 name="ColorShift_Top"><R>0.7294</R><G>0.7686</G><B>0.8235</B></Color3>
\t\t\t<Color3 name="ColorShift_Bottom"><R>0.3451</R><G>0.3843</G><B>0.4471</B></Color3>
\t\t\t<Color3 name="FogColor"><R>0.6118</R><G>0.6510</G><B>0.7059</B></Color3>
\t\t\t<float name="FogStart">750</float>
\t\t\t<float name="FogEnd">3200</float>
\t\t</Properties>
\t\t<Item class="Sky" referent="{ref.next()}">
\t\t\t<Properties>
\t\t\t\t<string name="Name">WoDSky</string>
\t\t\t\t<bool name="CelestialBodiesShown">false</bool>
\t\t\t\t<int name="StarCount">0</int>
\t\t\t\t<float name="SunAngularSize">0</float>
\t\t\t\t<float name="MoonAngularSize">0</float>
\t\t\t</Properties>
\t\t</Item>
\t\t<Item class="Atmosphere" referent="{ref.next()}">
\t\t\t<Properties>
\t\t\t\t<string name="Name">WoDAtmosphere</string>
\t\t\t\t<float name="Density">0.145</float>
\t\t\t\t<float name="Offset">0.16</float>
\t\t\t\t<float name="Haze">1.15</float>
\t\t\t\t<float name="Glare">0</float>
\t\t\t\t<Color3 name="Color"><R>0.6118</R><G>0.6510</G><B>0.7059</B></Color3>
\t\t\t\t<Color3 name="Decay"><R>0.4392</R><G>0.4784</G><B>0.5412</B></Color3>
\t\t\t</Properties>
\t\t</Item>
\t\t<Item class="BloomEffect" referent="{ref.next()}">
\t\t\t<Properties>
\t\t\t\t<string name="Name">WoDBloom</string>
\t\t\t\t<bool name="Enabled">true</bool>
\t\t\t\t<float name="Intensity">0.1</float>
\t\t\t\t<float name="Size">18</float>
\t\t\t\t<float name="Threshold">2.25</float>
\t\t\t</Properties>
\t\t</Item>
\t\t<Item class="ColorCorrectionEffect" referent="{ref.next()}">
\t\t\t<Properties>
\t\t\t\t<string name="Name">WoDColorCorrection</string>
\t\t\t\t<bool name="Enabled">true</bool>
\t\t\t\t<float name="Brightness">0</float>
\t\t\t\t<float name="Contrast">0.14</float>
\t\t\t\t<float name="Saturation">-0.06</float>
\t\t\t\t<Color3 name="TintColor"><R>0.9255</R><G>0.9490</G><B>0.9804</B></Color3>
\t\t\t</Properties>
\t\t</Item>
\t\t<Item class="SunRaysEffect" referent="{ref.next()}">
\t\t\t<Properties>
\t\t\t\t<string name="Name">WoDSunRays</string>
\t\t\t\t<bool name="Enabled">false</bool>
\t\t\t\t<float name="Intensity">0</float>
\t\t\t\t<float name="Spread">0.5</float>
\t\t\t</Properties>
\t\t</Item>
\t\t<Item class="DepthOfFieldEffect" referent="{ref.next()}">
\t\t\t<Properties>
\t\t\t\t<string name="Name">WoDDepthOfField</string>
\t\t\t\t<bool name="Enabled">false</bool>
\t\t\t\t<float name="FarIntensity">0</float>
\t\t\t\t<float name="FocusDistance">40</float>
\t\t\t\t<float name="InFocusRadius">150</float>
\t\t\t\t<float name="NearIntensity">0</float>
\t\t\t</Properties>
\t\t</Item>
\t</Item>"""


def build_place_xml(streaming: bool = False) -> Tuple[str, List[Tuple[str, str, Path]]]:
    ref = RefGen()
    manifest: List[Tuple[str, str, Path]] = []
    studio_mat_xml, studio_mesh_xml = _load_studio_asset_bundle(ref)

    # 1. ReplicatedStorage -> preserves Shared + nested subfolders + Remotes folder + WODMeshTemplates
    rep_dir = SRC_DIR / "ReplicatedStorage"
    rep_children = build_script_tree_xml(ref, rep_dir, "ModuleScript", "ReplicatedStorage", 2, manifest)
    if not any('<string name="Name">Remotes</string>' in item for item in rep_children):
        rep_children.append(make_folder_item(ref, "Remotes", [], indent=2))
    if studio_mesh_xml:
        rep_children.append(studio_mesh_xml)
    rep_inner = "\n" + "\n".join(rep_children) + "\n" if rep_children else "\n"
    replicated_storage_xml = (
        f'\t<Item class="ReplicatedStorage" referent="{ref.next()}">\n'
        f"\t\t<Properties>\n"
        f'\t\t\t<string name="Name">ReplicatedStorage</string>\n'
        f"\t\t</Properties>{rep_inner}"
        f"\t</Item>"
    )

    # 2. ServerScriptService -> Scripts + nested subfolders
    server_items = build_script_tree_xml(
        ref, SRC_DIR / "ServerScriptService", "Script", "ServerScriptService", 2, manifest
    )
    server_inner = "\n" + "\n".join(server_items) + "\n" if server_items else "\n"
    server_script_service_xml = (
        f'\t<Item class="ServerScriptService" referent="{ref.next()}">\n'
        f"\t\t<Properties>\n"
        f'\t\t\t<string name="Name">ServerScriptService</string>\n'
        f"\t\t</Properties>{server_inner}"
        f"\t</Item>"
    )

    # 3. StarterGui -> LocalScripts + nested subfolders
    gui_items = build_script_tree_xml(ref, SRC_DIR / "StarterGui", "LocalScript", "StarterGui", 2, manifest)
    gui_inner = "\n" + "\n".join(gui_items) + "\n" if gui_items else "\n"
    starter_gui_xml = (
        f'\t<Item class="StarterGui" referent="{ref.next()}">\n'
        f"\t\t<Properties>\n"
        f'\t\t\t<string name="Name">StarterGui</string>\n'
        f'\t\t\t<bool name="ResetPlayerGuiOnSpawn">false</bool>\n'
        f'\t\t\t<token name="VirtualCursorMode">2</token>\n'
        f"\t\t</Properties>{gui_inner}"
        f"\t</Item>"
    )

    # 4. StarterPlayer -> properties + StarterPlayerScripts & StarterCharacterScripts (preserving nested folders)
    sps_items = build_script_tree_xml(
        ref,
        SRC_DIR / "StarterPlayer" / "StarterPlayerScripts",
        "LocalScript",
        "StarterPlayer.StarterPlayerScripts",
        3,
        manifest,
    )
    scs_items = build_script_tree_xml(
        ref,
        SRC_DIR / "StarterPlayer" / "StarterCharacterScripts",
        "LocalScript",
        "StarterPlayer.StarterCharacterScripts",
        3,
        manifest,
    )
    sps_inner = "\n" + "\n".join(sps_items) + "\n" if sps_items else "\n"
    scs_inner = "\n" + "\n".join(scs_items) + "\n" if scs_items else "\n"

    starter_player_xml = (
        f'\t<Item class="StarterPlayer" referent="{ref.next()}">\n'
        f"\t\t<Properties>\n"
        f'\t\t\t<string name="Name">StarterPlayer</string>\n'
        f'\t\t\t<float name="CameraMaxZoomDistance">80</float>\n'
        f'\t\t\t<float name="CameraMinZoomDistance">8</float>\n'
        f'\t\t\t<float name="CharacterWalkSpeed">18</float>\n'
        f'\t\t\t<float name="CharacterJumpPower">50</float>\n'
        f"\t\t</Properties>\n"
        f'\t\t<Item class="StarterPlayerScripts" referent="{ref.next()}">\n'
        f"\t\t\t<Properties>\n"
        f'\t\t\t\t<string name="Name">StarterPlayerScripts</string>\n'
        f"\t\t\t</Properties>{sps_inner}"
        f"\t\t</Item>\n"
        f'\t\t<Item class="StarterCharacterScripts" referent="{ref.next()}">\n'
        f"\t\t\t<Properties>\n"
        f'\t\t\t\t<string name="Name">StarterCharacterScripts</string>\n'
        f"\t\t\t</Properties>{scs_inner}"
        f"\t\t</Item>\n"
        f"\t</Item>"
    )

    players_xml = (
        f'\t<Item class="Players" referent="{ref.next()}">\n'
        f"\t\t<Properties>\n"
        f'\t\t\t<string name="Name">Players</string>\n'
        f'\t\t\t<bool name="CharacterAutoLoads">true</bool>\n'
        f'\t\t\t<int name="MaxPlayers">16</int>\n'
        f'\t\t\t<int name="MaxPlayersInternal">16</int>\n'
        f'\t\t\t<int name="PreferredPlayers">4</int>\n'
        f'\t\t\t<int name="PreferredPlayersInternal">4</int>\n'
        f"\t\t</Properties>\n"
        f"\t</Item>"
    )

    services_xml = [
        build_workspace_xml(ref, streaming=streaming),
        players_xml,
        build_lighting_xml(ref),
        build_material_service_xml(ref, studio_mat_xml),
        replicated_storage_xml,
        server_script_service_xml,
        starter_gui_xml,
        starter_player_xml,
        (
            f'\t<Item class="SoundService" referent="{ref.next()}">\n'
            f"\t\t<Properties>\n"
            f'\t\t\t<string name="Name">SoundService</string>\n'
            f'\t\t\t<bool name="RespectFilteringEnabled">true</bool>\n'
            f"\t\t</Properties>\n"
            f"\t</Item>"
        ),
    ]

    # Optional additional services if ever added under Roblox/src/
    for extra_service, default_cls in (("ReplicatedFirst", "LocalScript"), ("ServerStorage", "ModuleScript")):
        extra_dir = SRC_DIR / extra_service
        if extra_dir.exists():
            extra_items = build_script_tree_xml(ref, extra_dir, default_cls, extra_service, 2, manifest)
            extra_inner = "\n" + "\n".join(extra_items) + "\n" if extra_items else "\n"
            services_xml.append(
                f'\t<Item class="{extra_service}" referent="{ref.next()}">\n'
                f"\t\t<Properties>\n"
                f'\t\t\t<string name="Name">{extra_service}</string>\n'
                f"\t\t</Properties>{extra_inner}"
                f"\t</Item>"
            )

    full_xml = (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" '
        'xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">\n'
        "\t<External>null</External>\n"
        "\t<External>nil</External>\n"
        + "\n".join(services_xml)
        + "\n</roblox>\n"
    )
    return full_xml, manifest


def luau_long_string(text: str) -> str:
    eq = 4
    while f"]{'=' * eq}]" in text:
        eq += 1
    bar = "=" * eq
    return f"[{bar}[\n{text}]{bar}]"


def sync_headless_test_snapshot() -> None:
    """
    Updates the embedded fallback snapshots inside Roblox/tools/test_core_headless.luau
    and Roblox/tools/test_world_and_ux_simulation.luau so standalone `/opt/homebrew/bin/luau`
    invocations (with zero CLI flags) always load the exact current modules on disk.
    """
    shared_dir = SRC_DIR / "ReplicatedStorage" / "Shared"
    sss_dir = SRC_DIR / "ServerScriptService"
    module_names = (
        "Types",
        "Remotes",
        "MaterialPalette",
        "GameConfig",
        "VehicleCatalog",
        "AvatarCatalog",
        "NPCAppearanceFactory",
    )
    entries: List[str] = []
    for mod in module_names:
        mod_path = shared_dir / f"{mod}.luau"
        if not mod_path.exists():
            return
        entries.append(f"\t{mod} = {luau_long_string(mod_path.read_text(encoding='utf-8'))},")

    if HEADLESS_TEST_FILE.exists():
        block = (
            "-- [[BEGIN_EMBEDDED_SNAPSHOT]]\n"
            "FALLBACK_SHARED_SOURCES = {\n"
            + "\n".join(entries)
            + "\n}\n"
            "-- [[END_EMBEDDED_SNAPSHOT]]"
        )
        current = HEADLESS_TEST_FILE.read_text(encoding="utf-8")
        pattern = re.compile(r"-- \[\[BEGIN_EMBEDDED_SNAPSHOT\]\].*?-- \[\[END_EMBEDDED_SNAPSHOT\]\]", re.DOTALL)
        if pattern.search(current):
            updated = pattern.sub(lambda _: block, current, count=1)
            if updated != current:
                HEADLESS_TEST_FILE.write_text(updated, encoding="utf-8")

    if WORLD_SIM_TEST_FILE.exists():
        world_entries = list(entries)
        for svc_name in ("WorldBuilderService", "GraphicsAndAtmosphereService", "OnboardingTutorialService"):
            svc_path = sss_dir / f"{svc_name}.script.luau"
            if not svc_path.exists():
                return
            world_entries.append(f"\t{svc_name} = {luau_long_string(svc_path.read_text(encoding='utf-8'))},")

        world_block = (
            "-- [[BEGIN_EMBEDDED_WORLD_SNAPSHOT]]\n"
            "FALLBACK_SOURCES = {\n"
            + "\n".join(world_entries)
            + "\n}\n"
            "-- [[END_EMBEDDED_WORLD_SNAPSHOT]]"
        )
        current_sim = WORLD_SIM_TEST_FILE.read_text(encoding="utf-8")
        sim_pattern = re.compile(
            r"-- \[\[BEGIN_EMBEDDED_WORLD_SNAPSHOT\]\].*?-- \[\[END_EMBEDDED_WORLD_SNAPSHOT\]\]",
            re.DOTALL,
        )
        if sim_pattern.search(current_sim):
            updated_sim = sim_pattern.sub(lambda _: world_block, current_sim, count=1)
            if updated_sim != current_sim:
                WORLD_SIM_TEST_FILE.write_text(updated_sim, encoding="utf-8")


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Build Roblox/WorldOfDestruction.rbxlx from Roblox/src.")
    parser.add_argument(
        "--streaming",
        action="store_true",
        help=(
            "A/B build: write Workspace.StreamingEnabled=true with StreamingMinRadius "
            f"{STREAMING_MIN_RADIUS} / StreamingTargetRadius {STREAMING_TARGET_RADIUS} (see docs/STREAMING.md)."
        ),
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=OUTPUT_FILE,
        help="Output .rbxlx path (defaults to Roblox/WorldOfDestruction.rbxlx).",
    )
    return parser.parse_args(argv)


def main(argv: Optional[List[str]] = None) -> None:
    args = parse_args(argv)
    out_path: Path = args.output.resolve()
    xml_content, manifest = build_place_xml(streaming=args.streaming)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(xml_content, encoding="utf-8")

    if out_path == OUTPUT_FILE.resolve():
        sync_headless_test_snapshot()

    print(f"Built Roblox XML place: {out_path}")
    if args.streaming:
        print(
            f"StreamingEnabled=true (MinRadius {STREAMING_MIN_RADIUS}, TargetRadius {STREAMING_TARGET_RADIUS}) "
            "-- A/B build, see docs/STREAMING.md"
        )
    else:
        print("StreamingEnabled=false (canonical boolean XML property)")
    print(
        "Pre-baked OvercastCold Lighting (ClockTime=14.3, Brightness=1.90, ExposureCompensation=0.10, Atmosphere.Density=0.145, Clouds.Cover=0.92) "
        "+ Players.MaxPlayers=16 + Wave-3 Workspace.LeoCity_EditPreview (Organic Trees, High-Contrast Towers & Spawn Runway)"
    )
    print(f"Packed {len(manifest)} Luau scripts:")
    for container, name, path in manifest:
        rel = path.relative_to(ROOT_DIR)
        print(f"  - [{container}] {name}  ({rel})")
    print(f"Total file size: {out_path.stat().st_size:,} bytes")


if __name__ == "__main__":
    main()

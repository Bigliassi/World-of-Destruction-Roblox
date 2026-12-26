#!/usr/bin/env python3
"""
Unified Build & Verification Runner for World of Destruction: Defend Leo's City.

Usage:
  python3 Roblox/tests/run_all_tests.py           # Rebuilds WorldOfDestruction.rbxlx & runs all 7 verification gates
  python3 Roblox/tests/run_all_tests.py --verify  # Runs all 7 verification gates without rebuilding
"""
from __future__ import annotations
import argparse
import subprocess
import sys
from pathlib import Path

ROBLOX_ROOT = Path(__file__).resolve().parent.parent
BUILD_SCRIPT = ROBLOX_ROOT / "tools" / "build_rbxlx.py"
VERIFY_SCRIPT = ROBLOX_ROOT / "tools" / "verify_v1.py"
PLACE_FILE = ROBLOX_ROOT / "WorldOfDestruction.rbxlx"


def main() -> int:
    parser = argparse.ArgumentParser(description="World of Destruction unified build & test runner.")
    parser.add_argument("--verify", action="store_true", help="Skip rebuild and run all 7 verification gates.")
    args = parser.parse_args()

    if not args.verify:
        print("=== [1/2] Rebuilding Roblox/WorldOfDestruction.rbxlx ===")
        res = subprocess.run([sys.executable, str(BUILD_SCRIPT)], cwd=str(ROBLOX_ROOT))
        if res.returncode != 0:
            return res.returncode
        PLACE_FILE.chmod(0o644)

    print("=== [2/2] Running 7-Gate Compiler, Unit & 3D World Verification Suite ===")
    res = subprocess.run([sys.executable, str(VERIFY_SCRIPT)], cwd=str(ROBLOX_ROOT))
    return res.returncode


if __name__ == "__main__":
    raise SystemExit(main())

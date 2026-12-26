# World of Destruction: Alien City Defense — Repository Rules

## Mandatory Post-Wave GitHub Sync (`Bigliassi/World-of-Destruction-Roblox`)

After **every** wave, feature, bugfix, or Cloud Version update:

1. Rebuild `WorldOfDestruction.rbxlx` and pass all 7 verification gates:
   ```bash
   python3 tools/build_rbxlx.py && python3 tools/verify_v1.py
   ```
2. Sync and save the updated place in Roblox Studio (`save_place`), when Studio is connected.
3. **Always commit and push all files** (`src/`, `WorldOfDestruction.rbxlx`, `assets/`, `default.project.json`, `docs/`, `release_kit/`, `tests/`, `tools/`, `README.md`) to **`https://github.com/Bigliassi/World-of-Destruction-Roblox`** (`main` branch):
   ```bash
   bash tools/sync_github.sh "feat(cloud-vX): <concise summary of wave changes>"
   ```

> **Important:** If working from the parent `World of Destruction/` folder on macOS iCloud Drive, always scope Git commands to `Roblox/` (`git -C Roblox ...` or `bash Roblox/tools/sync_github.sh`) rather than the parent folder's archived iOS `.git/`.

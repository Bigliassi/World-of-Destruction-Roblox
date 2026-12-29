#!/usr/bin/env bash
set -euo pipefail

# Syncs all files in Roblox/ to https://github.com/Bigliassi/World-of-Destruction-Roblox (branch: main).
# Always operates exclusively on Roblox/.git (never the parent workspace .git).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROBLOX_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_URL="https://github.com/Bigliassi/World-of-Destruction-Roblox.git"
COMMIT_MSG="${1:-chore(sync): save latest wave changes and WorldOfDestruction.rbxlx}"

if [[ ! -d "${ROBLOX_DIR}/.git" ]]; then
  echo "ERROR: Missing ${ROBLOX_DIR}/.git" >&2
  exit 1
fi

CURRENT_REMOTE="$(git -C "${ROBLOX_DIR}" remote get-url origin 2>/dev/null || true)"
if [[ "${CURRENT_REMOTE}" != "${REPO_URL}" ]]; then
  git -C "${ROBLOX_DIR}" remote set-url origin "${REPO_URL}"
fi

# Ensure large binary packs (place XML, 3D photos, trailer videos) push cleanly over HTTPS
git -C "${ROBLOX_DIR}" config http.postBuffer 524288000

# Refresh compressed backup of core/WorldOfDestructionCore.rbxlx (raw XML is >240 MB, exceeding GitHub's 100 MB file limit)
if [[ -f "${ROBLOX_DIR}/core/WorldOfDestructionCore.rbxlx" ]]; then
  gzip -c "${ROBLOX_DIR}/core/WorldOfDestructionCore.rbxlx" > "${ROBLOX_DIR}/core/WorldOfDestructionCore.rbxlx.gz"
fi

# Stage all modifications, new files, and deletions inside Roblox/
git -C "${ROBLOX_DIR}" add -A

if [[ -n "$(git -C "${ROBLOX_DIR}" status --porcelain)" ]]; then
  git -C "${ROBLOX_DIR}" commit -m "${COMMIT_MSG}"
else
  echo "Working tree inside Roblox/ already committed."
fi

git -C "${ROBLOX_DIR}" push origin main

HEAD_SHA="$(git -C "${ROBLOX_DIR}" rev-parse --short HEAD)"
echo "Synced to https://github.com/Bigliassi/World-of-Destruction-Roblox (main @ ${HEAD_SHA})"

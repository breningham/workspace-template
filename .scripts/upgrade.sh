#!/bin/bash
# Upgrades the workspace tools, then commits the refreshed mise.lock and any
# .mise/locks sidecars.
set -euo pipefail

mise upgrade "$@"

LOCK_PATHS=(mise.lock)
[ -d .mise/locks ] && LOCK_PATHS+=(.mise/locks)

if git diff --quiet -- "${LOCK_PATHS[@]}" \
    && [ -z "$(git ls-files --others --exclude-standard -- "${LOCK_PATHS[@]}")" ]; then
    echo "✅ mise.lock unchanged; nothing to commit."
    exit 0
fi

git add -A -- "${LOCK_PATHS[@]}"
git commit -m "Upgrade the workspace tools" -- "${LOCK_PATHS[@]}"
echo "✅ Committed the refreshed lock files."

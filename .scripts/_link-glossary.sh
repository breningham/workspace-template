#!/bin/bash
# Links the workspace GLOSSARY.md, when one exists, into the current checkout
# and hides it from git through the clone's local exclude file, so child repos
# never track it.
# Run from a checkout by repos.yaml's global setup_commands.
set -euo pipefail

WORKSPACE_ROOT="$1"
SOURCE="$WORKSPACE_ROOT/GLOSSARY.md"

if [ ! -f "$SOURCE" ]; then
    echo "skipped: the workspace has no GLOSSARY.md"
    exit 0
fi

if [ -e GLOSSARY.md ] && [ ! -L GLOSSARY.md ]; then
    echo "skipped: repo has its own GLOSSARY.md"
    exit 0
fi

ln -sfn "$SOURCE" GLOSSARY.md

EXCLUDE_FILE=$(git rev-parse --path-format=absolute --git-path info/exclude)
mkdir -p "$(dirname "$EXCLUDE_FILE")"
grep -qxF '/GLOSSARY.md' "$EXCLUDE_FILE" 2>/dev/null || printf '\n/GLOSSARY.md\n' >> "$EXCLUDE_FILE"

echo "linked"

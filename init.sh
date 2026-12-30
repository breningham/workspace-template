#!/bin/bash
# One-shot initializer: turn a clone of this template into a fresh workspace.
# Run once, immediately after cloning. It self-destructs at the end.
set -euo pipefail

echo "Converting template to usable workspace..."

# 1. Activate the .gitignore.
if [ -f .gitignore.example ]; then
    mv .gitignore.example .gitignore
    echo "✅ .gitignore configured."
else
    echo "⚠️ .gitignore.example not found (already initialized?)."
fi

# 2. The agent instruction files are committed in the template: CLAUDE.md
#    imports AGENTS.md and adds Claude routing; GEMINI.md and
#    .github/copilot-instructions.md are symlinks to AGENTS.md. There's nothing
#    to generate here — just edit AGENTS.md for your workspace.

# 3. Reset Git history for the new project.
if [ -d .git ]; then
    rm -rf .git
    git init -q
    echo "✅ Initialized fresh Git repository."
fi

# 4. Self-destruct.
echo "✅ Initialization complete."
echo "ℹ️  Next: mise trust && mise install, edit repos.yaml, then run 'mise run setup'."
rm -- "$0"

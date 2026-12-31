#!/bin/bash
# Validate the workspace shell itself: repos.yaml, the scripts, the generated
# agent definitions, the docs, and the tools the tasks depend on.
#
#   mise run check
#
# Errors fail the run; warnings are reported and do not.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

ERRORS=0
WARNINGS=0
err()  { echo "  ❌ $1"; ERRORS=$((ERRORS + 1)); }
warn() { echo "  ⚠️  $1"; WARNINGS=$((WARNINGS + 1)); }
ok()   { echo "  ✅ $1"; }

echo "▸ repos.yaml"
if ! yq -e '.' repos.yaml >/dev/null 2>&1; then
    err "repos.yaml is not valid YAML"
else
    DUPES=$(yq '.repos[].name' repos.yaml | sort | uniq -d)
    [ -n "$DUPES" ] && err "duplicate repo names: $(echo "$DUPES" | tr '\n' ' ')"

    while read -r entry; do
        [ -z "$entry" ] && continue
        NAME=$(echo "$entry" | yq '.name')
        URL=$(echo "$entry" | yq '.url')
        [ "$NAME" = "null" ] && { err "a repos.yaml entry has no name"; continue; }
        [ "$URL" = "null" ] && err "$NAME: no url"
        [ "$(echo "$entry" | yq 'has("strategy")')" = "true" ] \
            && err "$NAME: strategy is no longer supported"
        [ "$(echo "$entry" | yq 'has("worktrees")')" = "true" ] \
            && err "$NAME: worktrees belong in the local checkout, not repos.yaml"
        CHECKOUT=$(echo "$entry" | yq '.checkout')
        case "$CHECKOUT" in
            true|false|null) ;;
            *) err "$NAME: checkout must be true or false, got '$CHECKOUT'";;
        esac
        [ "$(echo "$entry" | yq '.tags // "null"')" = "null" ] && warn "$NAME: no tags"
        [ "$(echo "$entry" | yq '.description // "null"')" = "null" ] && [ "$CHECKOUT" != "false" ] \
            && warn "$NAME: no description"
    done < <(yq -o=j -I=0 '.repos[]' repos.yaml)
    [ "$ERRORS" -eq 0 ] && ok "$(yq '.repos | length' repos.yaml) entries valid"
fi

echo "▸ scripts"
SYNTAX_BAD=0
for f in .scripts/*.sh; do
    bash -n "$f" 2>/dev/null || { err "$f: syntax error"; SYNTAX_BAD=1; }
done
for f in .scripts/*.fish; do
    fish --no-execute "$f" 2>/dev/null || { err "$f: syntax error"; SYNTAX_BAD=1; }
done
[ "$SYNTAX_BAD" -eq 0 ] && ok "$(ls .scripts/*.sh .scripts/*.fish | wc -l | tr -d ' ') scripts parse"
if command -v shellcheck >/dev/null 2>&1; then
    shellcheck -S warning .scripts/*.sh >/dev/null 2>&1 \
        && ok "shellcheck clean" \
        || warn "shellcheck reports issues — run: shellcheck -S warning .scripts/*.sh"
else
    warn "shellcheck not installed — skipping lint"
fi

echo "▸ generated definitions"
if ./.scripts/agents.sh --check; then
    ok "inlined bodies match their sources"
else
    err "generated agent/skill files are stale"
fi
if python3 ./.scripts/mcp.py --check; then
    ok "MCP configs match .agents/mcp.yaml"
else
    err "generated MCP configs are stale"
fi

echo "▸ formatting"
if prettier --check . >/dev/null 2>&1; then
    ok "prettier clean"
else
    err "formatting drift — run: mise run format"
fi

echo "▸ docs"
TASKS=$(mise tasks --no-header 2>/dev/null | awk '{print $1}')
DOC_FILES="README.md AGENTS.md"
for t in $(grep -rhoE "mise run [a-z:-]+" $DOC_FILES docs/*.md 2>/dev/null | awk '{print $3}' | sort -u); do
    grep -qx "$t" <<< "$TASKS" || err "documented task does not exist: mise run $t"
done
for t in $TASKS; do
    grep -q "mise run $t" README.md || warn "task not documented in README: $t"
done
for link in GEMINI.md .github/copilot-instructions.md; do
    [ -e "$link" ] || err "$link is a broken symlink"
done
[ "$ERRORS" -eq 0 ] && ok "task references and instruction symlinks resolve"

echo "▸ skills"
SKILL_STATUS=0
SKILL_REPORT=$(mise run skills-check) || SKILL_STATUS=$?
printf '%s\n' "$SKILL_REPORT"
[ "$SKILL_STATUS" -eq 0 ] || err "skill metadata validation failed"
if grep -q '^  Warning:' <<< "$SKILL_REPORT"; then
    warn "skill catalog has warnings (see diagnostics above)"
fi
LOCKED_SKILLS=$(yq -p json -o=t '.skills | keys | .[]' skills-lock.json 2>/dev/null)
MISSING_SKILLS=""
for name in $LOCKED_SKILLS; do
    [ -f ".agents/skills/$name/SKILL.md" ] || MISSING_SKILLS="$MISSING_SKILLS $name"
done
if [ -n "$MISSING_SKILLS" ]; then
    warn "locked skills not installed:$MISSING_SKILLS — run: mise run skills"
else
    ok "all locked skills present"
fi

for dir in .agents/skills/* .claude/skills/*; do
    if [ -L "$dir" ] && [ ! -e "$dir" ]; then
        err "$dir is a broken skill symlink — run: mise run skills"
        continue
    fi
    [ -d "$dir" ] || continue
    [ -f "$dir/SKILL.md" ] || err "$dir has no SKILL.md entrypoint"
done
for name in $LOCKED_SKILLS; do
    [ -f ".claude/skills/$name/SKILL.md" ] || err "Claude skill $name is unavailable — run: mise run skills"
done

# A skill on disk that is neither pinned in skills-lock.json nor tracked in git
# will silently vanish on a fresh clone — usually a forgotten .gitignore
# whitelist exception for a hand-written skill.
ORPHANS=""
for dir in .agents/skills/* .claude/skills/*; do
    [ -e "$dir" ] || continue
    name=$(basename "$dir")
    grep -qx "$name" <<< "$LOCKED_SKILLS" && continue
    git ls-files --error-unmatch "$dir" >/dev/null 2>&1 && continue
    ORPHANS="$ORPHANS $name"
done
ORPHANS=$(printf '%s\n' $ORPHANS | sort -u | tr '\n' ' ' | sed 's/ $//')
if [ -n "$ORPHANS" ]; then
    warn "skills neither pinned in skills-lock.json nor tracked in git:$ORPHANS — commit them (add a .gitignore exception) or pin them with the skills CLI"
else
    ok "no orphaned skills"
fi

# Nothing tracked in git should still match .gitignore.
IGNORED_TRACKED=$(git ls-files -i -c --exclude-standard 2>/dev/null)
if [ -n "$IGNORED_TRACKED" ]; then
    warn "tracked files match .gitignore (stale exceptions?): $(echo "$IGNORED_TRACKED" | tr '\n' ' ')"
fi

echo "▸ tools"
for bin in git yq prettier skills fish gum; do
    command -v "$bin" >/dev/null 2>&1 || err "$bin not on PATH"
done
for bin in codebase-memory-mcp gh jq; do
    command -v "$bin" >/dev/null 2>&1 || warn "$bin not on PATH — some tasks will degrade"
done
[ -f mise.lock ] || warn "mise.lock missing — the toolchain is unpinned"

echo
if [ "$ERRORS" -gt 0 ]; then
    echo "❌ $ERRORS error(s), $WARNINGS warning(s)."
    exit 1
fi
echo "✅ Workspace healthy ($WARNINGS warning(s))."

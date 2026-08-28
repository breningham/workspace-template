#!/bin/bash
# Runs repos.yaml's global.setup_commands for a single checkout.
# This is the piece of _run-commands.sh's step 0 that also needs to run for
# repos that already existed on disk before a given global command was added —
# setup.sh calls this directly for "already exists" checkouts, since it must
# NOT also replay each repo's own (possibly non-idempotent) setup_command(s).
REPO_NAME=$1
TARGET_DIR=$2
YAML_FILE=$3

if [ -z "$REPO_NAME" ] || [ -z "$TARGET_DIR" ] || [ -z "$YAML_FILE" ]; then
    echo "  ❌ Internal Error: Missing arguments in global setup_commands runner."
    exit 1
fi

pushd "$TARGET_DIR" > /dev/null || exit 1

export REPO_NAME
_git_dir=$(git rev-parse --path-format=absolute --git-dir 2>/dev/null || true)
_common_dir=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)
[ -n "$_git_dir" ] && [ "$_git_dir" != "$_common_dir" ] \
    && export IS_PRIMARY_CHECKOUT=0 \
    || export IS_PRIMARY_CHECKOUT=1

if yq ".global | has(\"setup_commands\")" "$YAML_FILE" 2>/dev/null | grep -q "true"; then
    # Each entry can be a bare command string, or {alias, command} for a
    # cleaner log line than dumping the raw shell one-liner. Extracted with
    # yq's default (unwrapScalar) output, NOT -o=j: JSON mode requires
    # re-unescaping (which a plain `sed 's/^"//;s/"$//'` doesn't do — it only
    # strips the outer quotes, leaving inner \" sequences intact), which
    # silently corrupts any command containing a literal double quote. Default
    # output hands back the raw value byte-for-byte with no extra step needed.
    ALIAS_LIST=$(mktemp)
    CMD_LIST=$(mktemp)
    yq '.global.setup_commands[] | (.alias // "")' "$YAML_FILE" 2>/dev/null > "$ALIAS_LIST"
    yq '.global.setup_commands[] | (.command // .)' "$YAML_FILE" 2>/dev/null > "$CMD_LIST"

    exec 3< "$ALIAS_LIST"
    exec 4< "$CMD_LIST"
    while read -r -u3 cmd_alias && read -r -u4 cmd; do
        [ -z "$cmd" ] && continue
        [ "$cmd" = "null" ] && continue
        label="${cmd_alias:-$cmd}"

        echo "  ⚙️ [global] Executing: $label"
        if ! eval "$cmd"; then
            echo "  ❌ Error: global setup_command failed -> '$label'"
            exec 3<&- 4<&-
            rm -f "$ALIAS_LIST" "$CMD_LIST"
            popd > /dev/null || exit 1
            exit 1
        fi
    done
    exec 3<&- 4<&-
    rm -f "$ALIAS_LIST" "$CMD_LIST"
fi

popd > /dev/null || exit 1

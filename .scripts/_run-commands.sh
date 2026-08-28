#!/bin/bash
REPO_NAME=$1
TARGET_DIR=$2
YAML_FILE=$3
# Resolved before the pushd: $0 is usually a path relative to the workspace
# root, which stops resolving once the CWD is the child repo.
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)

if [ -z "$REPO_NAME" ] || [ -z "$TARGET_DIR" ] || [ -z "$YAML_FILE" ]; then
    echo "  ❌ Internal Error: Missing arguments in shared executor."
    exit 1
fi

pushd "$TARGET_DIR" > /dev/null || exit 1
echo "  ⚡ Running post-setup automation..."

export REPO_NAME

# 0. global.setup_commands — run in every repo, before its own commands. Shared
#    with setup.sh (which calls _run-global-setup-commands.sh directly for repos
#    that already existed on disk), so the loop logic lives in one place.
if ! "$SCRIPT_DIR/_run-global-setup-commands.sh" "$REPO_NAME" . "$YAML_FILE"; then
    popd > /dev/null || exit 1
    exit 1
fi

# 1. Single setup_command string. Plain (unwrapScalar) yq output, not `-o=j`
#    plus `tr -d '"'` — the latter deletes every literal quote in the command,
#    not just YAML's own wrapping ones, corrupting any command that legitimately
#    quotes an argument.
SETUP_CMD=$(yq ".repos[] | select(.name == \"$REPO_NAME\") | .setup_command" "$YAML_FILE" | grep -vx "null")
if [ -n "$SETUP_CMD" ]; then
    echo "  ⚙️ Executing: $SETUP_CMD"
    if ! eval "$SETUP_CMD"; then
        echo "  ❌ Error: setup_command failed."
        popd > /dev/null || exit 1
        exit 1
    fi
fi

# 2. setup_commands array. Plain (unwrapScalar) yq output, not `-o=j -I=0` plus
#    a quote-stripping sed — sed only strips the outer JSON quotes, it doesn't
#    unescape inner \" sequences, silently corrupting any command containing a
#    literal double quote (see _run-global-setup-commands.sh for the full story).
if yq ".repos[] | select(.name == \"$REPO_NAME\") | has(\"setup_commands\")" "$YAML_FILE" | grep -q "true"; then
    CMD_LIST=$(mktemp)
    yq ".repos[] | select(.name == \"$REPO_NAME\") | .setup_commands[]" "$YAML_FILE" 2>/dev/null > "$CMD_LIST"

    while read -r cmd; do
        [ -z "$cmd" ] && continue
        [ "$cmd" = "null" ] && continue

        echo "  ⚙️ Executing: $cmd"
        if ! eval "$cmd"; then
            echo "  ❌ Error: Command failed -> '$cmd'"
            rm -f "$CMD_LIST"
            popd > /dev/null || exit 1
            exit 1
        fi
    done < "$CMD_LIST"
    rm -f "$CMD_LIST"
fi

popd > /dev/null || exit 1

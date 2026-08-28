#!/bin/bash
# Shared guards for the destructive workspace tasks (rm and wt rm).
# Source it; don't run it.

# Echo one line per reason a checkout is unsafe to delete. Silence means safe.
# Scope "head" only counts commits on the checked-out branch, which is what a
# single worktree owns; "all" counts every local branch, for a whole checkout.
repo_risks() { # $1 = worktree path, $2 = head|all (default head)
    local path="$1" scope="${2:-head}" range out
    git -C "$path" rev-parse --git-dir >/dev/null 2>&1 || return 0
    [ "$scope" = "all" ] && range="--branches" || range="HEAD"

    out=$(git -C "$path" status --porcelain 2>/dev/null)
    [ -n "$out" ] && echo "uncommitted changes ($(echo "$out" | wc -l | tr -d ' ') files)"

    out=$(git -C "$path" stash list 2>/dev/null)
    [ -n "$out" ] && echo "stashed work ($(echo "$out" | wc -l | tr -d ' ') entries)"

    out=$(git -C "$path" log "$range" --not --remotes --oneline 2>/dev/null)
    [ -n "$out" ] && echo "unpushed commits ($(echo "$out" | wc -l | tr -d ' '))"
}

worktree_risks() {
    local path="$1" out
    git -C "$path" rev-parse --git-dir >/dev/null 2>&1 || return 0
    out=$(git -C "$path" status --porcelain 2>/dev/null)
    [ -n "$out" ] && echo "uncommitted changes ($(echo "$out" | wc -l | tr -d ' ') files)"
    out=$(git -C "$path" log HEAD --not --remotes --oneline 2>/dev/null)
    [ -n "$out" ] && echo "unpushed commits ($(echo "$out" | wc -l | tr -d ' '))"
}

# Abort unless the risks are empty or the caller passed --force.
require_safe() { # $1 = label, $2 = force flag (0|1), $3.. = risk lines
    local label="$1" force="$2"; shift 2
    [ -z "$*" ] && return 0
    echo "⚠️  '$label' holds work that is not on a remote:"
    printf '   • %s\n' "$@"
    if [ "$force" -eq 1 ]; then
        echo "   Proceeding anyway (--force)."
        return 0
    fi
    echo "❌ Refusing to delete it. Push or discard the work, or pass --force."
    exit 1
}

# Prompt when a terminal is attached; require an explicit --yes when one isn't.
require_confirmation() { # $1 = prompt, $2 = assume-yes flag (0|1)
    local prompt="$1" assume_yes="$2" reply
    [ "$assume_yes" -eq 1 ] && return 0
    if [ ! -t 0 ]; then
        echo "❌ No terminal to confirm on. Re-run with --yes if you meant it."
        exit 1
    fi
    read -r -p "$prompt [y/N]: " reply </dev/tty || true
    case "$reply" in y|Y|yes|Yes) ;; *) echo "Aborted."; exit 0;; esac
}

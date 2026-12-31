#!/usr/bin/env bash
# PreToolUse hook (Bash matcher): deny a forced git push to a long-lived branch
# (develop, staging, master, main). AGENTS.md forbids rewriting their history;
# a reset the user approves runs from their own shell with the `!` prefix.
set -euo pipefail

input=$(cat)
HOOK_INPUT="$input" python3 - <<'PY'
import json
import os
import re
import shlex
import subprocess
import sys

LONG_LIVED = {"develop", "staging", "master", "main"}
GIT_OPTS_WITH_ARG = {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--super-prefix", "--config-env"}
PUSH_OPTS_WITH_ARG = {"--repo", "--receive-pack", "--exec", "-o", "--push-option"}

data = json.loads(os.environ.get("HOOK_INPUT") or "{}")
cmd = (data.get("tool_input") or {}).get("command") or ""
cwd = data.get("cwd") or ""
if not cmd:
    sys.exit(0)


def split_segments(command: str):
    segments, buf = [], []
    quote = None
    escape = False
    i = 0
    while i < len(command):
        ch = command[i]
        if escape:
            buf.append(ch)
            escape = False
            i += 1
            continue
        if quote:
            buf.append(ch)
            if ch == "\\" and quote == '"':
                escape = True
            elif ch == quote:
                quote = None
            i += 1
            continue
        if ch == "\\":
            buf.append(ch)
            escape = True
            i += 1
            continue
        if ch in ("'", '"'):
            buf.append(ch)
            quote = ch
            i += 1
            continue
        if command[i:i + 2] in ("&&", "||"):
            segments.append("".join(buf))
            buf = []
            i += 2
            continue
        if ch in (";", "|", "\n"):
            segments.append("".join(buf))
            buf = []
            i += 1
            continue
        buf.append(ch)
        i += 1
    if buf:
        segments.append("".join(buf))
    return segments


def strip_env_prefix(tokens):
    i = 0
    while i < len(tokens) and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", tokens[i]):
        i += 1
    return tokens[i:]


def current_branch(repo_dir: str) -> str:
    if not repo_dir:
        return ""
    res = subprocess.run(
        ["git", "-C", repo_dir, "branch", "--show-current"],
        capture_output=True,
        text=True,
        check=False,
    )
    return res.stdout.strip() if res.returncode == 0 else ""


def is_blocked(tokens):
    tokens = strip_env_prefix(tokens)
    if not tokens or tokens[0].rsplit("/", 1)[-1] != "git":
        return False

    target_dir = cwd
    i = 1
    while i < len(tokens):
        tok = tokens[i]
        if tok == "--":
            i += 1
            break
        if tok == "-C" and i + 1 < len(tokens):
            arg = tokens[i + 1]
            target_dir = os.path.normpath(os.path.join(target_dir, arg)) if target_dir and not os.path.isabs(arg) else arg
            i += 2
            continue
        if tok.startswith("-C") and len(tok) > 2:
            arg = tok[2:]
            target_dir = os.path.normpath(os.path.join(target_dir, arg)) if target_dir and not os.path.isabs(arg) else arg
            i += 1
            continue
        if tok in GIT_OPTS_WITH_ARG and i + 1 < len(tokens):
            i += 2
            continue
        if tok.startswith("-"):
            i += 1
            continue
        break

    if i >= len(tokens) or tokens[i] != "push":
        return False

    forced = False
    mirror = False
    push_all = False
    positionals = []
    after_double_dash = False
    j = i + 1
    while j < len(tokens):
        tok = tokens[j]
        if not after_double_dash and tok == "--":
            after_double_dash = True
            j += 1
            continue
        if not after_double_dash and tok.startswith("-"):
            if tok == "--mirror":
                mirror = True
                forced = True
            elif tok == "--all":
                push_all = True
            elif tok in ("--force", "--force-if-includes") or tok.startswith("--force-with-lease"):
                forced = True
            elif tok in PUSH_OPTS_WITH_ARG:
                j += 2
                continue
            elif tok.startswith("-") and not tok.startswith("--") and "f" in tok[1:]:
                forced = True
            j += 1
            continue
        positionals.append(tok)
        j += 1

    if mirror or (forced and push_all):
        return True

    refspecs = positionals[1:] if len(positionals) >= 2 else []
    plus_refspecs = [r for r in refspecs if r.startswith("+")]
    if plus_refspecs:
        forced = True
    if not forced:
        return False

    if not refspecs:
        return current_branch(target_dir) in LONG_LIVED

    for spec in refspecs:
        raw = spec.lstrip("+")
        dst = raw.split(":", 1)[1] if ":" in raw else raw
        dst = dst.removeprefix("refs/heads/")
        if dst in LONG_LIVED:
            return True
        if dst == "HEAD" and current_branch(target_dir) in LONG_LIVED:
            return True
    return False


blocked = False
for seg in split_segments(cmd):
    seg = seg.strip()
    if not seg:
        continue
    try:
        toks = shlex.split(seg, comments=True)
    except ValueError:
        continue
    if is_blocked(toks):
        blocked = True
        break

if blocked:
    print(json.dumps({
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": "Blocked: forced push to a long-lived branch (develop, staging, master, main). AGENTS.md forbids rewriting their history. Merge a newer base in instead; if the user explicitly wants a reset, give them the exact command to run themselves with the ! prefix."
        }
    }))
PY

#!/usr/bin/env python3
"""Generate per-harness MCP configs from .agents/mcp.yaml.

Targets:
  - .mcp.json                 (Claude Code & Copilot CLI)
  - .codex/config.toml        (Codex CLI)
  - .agents/mcp_config.json   (Antigravity, git-ignored)
  - .claude/settings.json     (managed MCP allow/deny permissions)

Usage:
  mise run mcp
  mise run mcp --check
  mise run mcp --sync-repos
  python3 .scripts/mcp.py --only antigravity
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import tomllib
from pathlib import Path

WORKSPACE_ROOT = Path(__file__).resolve().parent.parent
MANIFEST_PATH = WORKSPACE_ROOT / ".agents" / "mcp.yaml"
MCP_JSON_PATH = WORKSPACE_ROOT / ".mcp.json"
CODEX_TOML_PATH = WORKSPACE_ROOT / ".codex" / "config.toml"
ANTIGRAVITY_JSON_PATH = WORKSPACE_ROOT / ".agents" / "mcp_config.json"
CLAUDE_SETTINGS_PATH = WORKSPACE_ROOT / ".claude" / "settings.json"
ANTIGRAVITY_LAUNCHER = WORKSPACE_ROOT / ".scripts" / "_antigravity-mcp.sh"

ALL_TARGETS = ("claude", "codex", "antigravity", "claude-settings")


def load_manifest() -> dict:
    raw = subprocess.check_output(
        ["yq", "-o=json", ".", str(MANIFEST_PATH)],
        text=True,
    )
    data = json.loads(raw)
    if not isinstance(data, dict) or not isinstance(data.get("servers"), dict):
        raise SystemExit(f"{MANIFEST_PATH}: expected top-level 'servers' mapping")
    return data


def applies_to(spec: dict, harness: str) -> bool:
    if "only" in spec:
        return harness in spec["only"]
    if "exclude" in spec:
        return harness not in spec["exclude"]
    return True


def merged_literal_env(spec: dict) -> dict[str, str]:
    env: dict[str, str] = {}
    for key, value in (spec.get("env") or {}).items():
        env[key] = str(value)
    for key, items in (spec.get("env_lists") or {}).items():
        env[key] = " ".join(str(item) for item in items)
    return env


def format_json(obj: object) -> str:
    raw = json.dumps(obj, indent=2) + "\n"
    if shutil.which("prettier"):
        result = subprocess.run(
            ["prettier", "--parser", "json"],
            input=raw,
            text=True,
            capture_output=True,
            check=True,
        )
        return result.stdout
    return raw


def render_mcp_json(manifest: dict) -> str:
    mcp_servers: dict[str, dict] = {}
    for name, spec in manifest["servers"].items():
        if not applies_to(spec, "claude"):
            continue
        server_type = spec["type"]
        if server_type == "http":
            entry: dict[str, object] = {"type": "http", "url": spec["url"]}
            token_var = spec.get("bearer_token_env_var")
            if token_var:
                entry["headers"] = {"Authorization": f"Bearer ${{{token_var}}}"}
                entry["env"] = {token_var: f"${{{token_var}}}"}
            mcp_servers[name] = entry
        elif server_type == "stdio":
            entry = {
                "command": spec["command"],
                "args": list(spec.get("args") or []),
                "type": "stdio",
            }
            env = merged_literal_env(spec)
            for secret in spec.get("secret_env") or []:
                env[secret] = f"${{{secret}}}"
            if env:
                entry["env"] = env
            mcp_servers[name] = entry
        else:
            raise SystemExit(f"{MANIFEST_PATH}: unsupported type '{server_type}' for '{name}'")
    return format_json({"mcpServers": mcp_servers})


def toml_literal(value: object) -> str:
    return json.dumps(value)


def render_codex_toml(manifest: dict) -> str:
    blocks: list[str] = [
        "# Generated from .agents/mcp.yaml by `mise run mcp` — edit the source, not this file.",
    ]
    for name, spec in manifest["servers"].items():
        if not applies_to(spec, "codex"):
            continue
        lines = [f"[mcp_servers.{name}]"]
        server_type = spec["type"]
        if server_type == "http":
            lines.append(f"url = {toml_literal(spec['url'])}")
            token_var = spec.get("bearer_token_env_var")
            if token_var:
                lines.append(f"bearer_token_env_var = {toml_literal(token_var)}")
        elif server_type == "stdio":
            lines.append(f"command = {toml_literal(spec['command'])}")
            lines.append(f"args = {toml_literal(list(spec.get('args') or []))}")
            secret_env = list(spec.get("secret_env") or [])
            if secret_env:
                lines.append(f"env_vars = {toml_literal(secret_env)}")
        else:
            raise SystemExit(f"{MANIFEST_PATH}: unsupported type '{server_type}' for '{name}'")

        codex_cfg = spec.get("codex") or {}
        if "default_tools_approval_mode" in codex_cfg:
            lines.append(
                f"default_tools_approval_mode = {toml_literal(codex_cfg['default_tools_approval_mode'])}"
            )
        disabled = list(spec.get("disabled_tools") or [])
        if disabled:
            lines.append(f"disabled_tools = {toml_literal(disabled)}")

        blocks.append("\n".join(lines))

        literal_env = merged_literal_env(spec)
        if literal_env:
            env_lines = [f"[mcp_servers.{name}.env]"]
            for key, value in literal_env.items():
                env_lines.append(f"{key} = {toml_literal(value)}")
            blocks.append("\n".join(env_lines))

        approve_tools: list[str] = []
        for tool in list(spec.get("auto_approve_tools") or []) + list(codex_cfg.get("approve_tools") or []):
            if tool not in approve_tools:
                approve_tools.append(tool)
        for tool in approve_tools:
            blocks.append(f"[mcp_servers.{name}.tools.{tool}]\napproval_mode = \"approve\"")

    rendered = "\n\n".join(blocks) + "\n"
    tomllib.loads(rendered)
    return rendered


def render_antigravity_json(manifest: dict) -> str:
    mcp_remote = (manifest.get("antigravity") or {}).get("mcp_remote_package", "mcp-remote@0.16.0")
    launcher = str(ANTIGRAVITY_LAUNCHER)
    mcp_servers: dict[str, dict] = {}
    for name, spec in manifest["servers"].items():
        if not applies_to(spec, "antigravity"):
            continue
        server_type = spec["type"]
        if server_type == "http":
            token_var = spec.get("bearer_token_env_var")
            if token_var:
                mcp_servers[name] = {
                    "command": launcher,
                    "args": [
                        "npx",
                        "-y",
                        mcp_remote,
                        spec["url"],
                        "--header",
                        f"Authorization: Bearer ${{{token_var}}}",
                    ],
                }
            else:
                mcp_servers[name] = {"serverUrl": spec["url"]}
        elif server_type == "stdio":
            entry: dict[str, object] = {
                "command": launcher,
                "args": [spec["command"], *list(spec.get("args") or [])],
            }
            literal_env = merged_literal_env(spec)
            if literal_env:
                entry["env"] = literal_env
            mcp_servers[name] = entry
        else:
            raise SystemExit(f"{MANIFEST_PATH}: unsupported type '{server_type}' for '{name}'")
    return json.dumps({"mcpServers": mcp_servers}, indent=2) + "\n"


def render_claude_settings(manifest: dict) -> str:
    settings = json.loads(CLAUDE_SETTINGS_PATH.read_text())
    managed_prefixes = tuple(
        f"mcp__{name}__"
        for name, spec in manifest["servers"].items()
        if applies_to(spec, "claude")
    )

    def is_managed(entry: str) -> bool:
        return entry.startswith(managed_prefixes)

    permissions = settings.setdefault("permissions", {})
    kept_allow = [entry for entry in permissions.get("allow", []) if not is_managed(entry)]
    kept_deny = [entry for entry in permissions.get("deny", []) if not is_managed(entry)]

    managed_allow: list[str] = []
    managed_deny: list[str] = []
    for name, spec in manifest["servers"].items():
        if not applies_to(spec, "claude"):
            continue
        for tool in spec.get("auto_approve_tools") or []:
            managed_allow.append(f"mcp__{name}__{tool}")
        for tool in spec.get("disabled_tools") or []:
            managed_deny.append(f"mcp__{name}__{tool}")

    permissions["allow"] = kept_allow + managed_allow
    permissions["deny"] = kept_deny + managed_deny
    return format_json(settings)


def write_or_check(path: Path, expected: str, *, check: bool, optional_if_missing: bool = False) -> bool:
    rel = path.relative_to(WORKSPACE_ROOT)
    exists = path.exists()
    if check and optional_if_missing and not exists:
        return True
    current = path.read_text() if exists else None
    if current == expected:
        if not check:
            print(f"✨ {rel} up to date")
        return True
    if check:
        print(f"❌ {rel} is stale — run: mise run mcp")
        return False
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(expected)
    print(f"✅ {rel} regenerated")
    return True


def sync_child_repos(manifest: dict) -> None:
    server_names = [
        name for name, spec in manifest["servers"].items() if applies_to(spec, "claude")
    ]
    mcp_target = MCP_JSON_PATH.resolve()
    updated = 0
    seen: set[Path] = set()

    def maybe_sync(repo_dir: Path) -> None:
        nonlocal updated
        resolved_dir = repo_dir.resolve()
        if resolved_dir in seen:
            return
        seen.add(resolved_dir)
        link = repo_dir / ".mcp.json"
        if not link.is_symlink():
            return
        try:
            if link.resolve() != mcp_target:
                return
        except OSError:
            return
        settings_path = repo_dir / ".claude" / "settings.local.json"
        settings_path.parent.mkdir(parents=True, exist_ok=True)
        data = json.loads(settings_path.read_text()) if settings_path.exists() else {}
        existing = list(data.get("enabledMcpjsonServers") or [])
        merged = sorted(set(existing) | set(server_names))
        if merged == existing:
            return
        data["enabledMcpjsonServers"] = merged
        settings_path.write_text(json.dumps(data, indent=2) + "\n")
        updated += 1

    for child in sorted(WORKSPACE_ROOT.iterdir()):
        if not child.is_dir() or child.name.startswith(".") or not (child / ".git").exists():
            continue
        result = subprocess.run(
            ["git", "-C", str(child), "worktree", "list", "--porcelain"],
            text=True,
            capture_output=True,
        )
        if result.returncode == 0:
            for line in result.stdout.splitlines():
                if line.startswith("worktree "):
                    maybe_sync(Path(line.removeprefix("worktree ")))
        else:
            maybe_sync(child)

    print(f"🔄 synced enabledMcpjsonServers across {updated} checkout(s)")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Generate per-harness MCP configs from .agents/mcp.yaml")
    parser.add_argument("--check", action="store_true", help="Report drift without writing")
    parser.add_argument("--sync-repos", action="store_true", help="Refresh enabledMcpjsonServers in child checkouts")
    parser.add_argument(
        "--only",
        choices=ALL_TARGETS,
        help="Only generate/check one target",
    )
    args = parser.parse_args()
    if os.environ.get("usage_check") == "true":
        args.check = True
    if os.environ.get("usage_sync_repos") == "true":
        args.sync_repos = True
    if not args.only and os.environ.get("usage_only"):
        args.only = os.environ["usage_only"]
    return args


def main() -> int:
    args = parse_args()
    manifest = load_manifest()
    targets = (args.only,) if args.only else ALL_TARGETS

    ok = True
    if "claude" in targets:
        ok &= write_or_check(MCP_JSON_PATH, render_mcp_json(manifest), check=args.check)
    if "codex" in targets:
        ok &= write_or_check(CODEX_TOML_PATH, render_codex_toml(manifest), check=args.check)
    if "antigravity" in targets:
        ok &= write_or_check(
            ANTIGRAVITY_JSON_PATH,
            render_antigravity_json(manifest),
            check=args.check,
            optional_if_missing=True,
        )
    if "claude-settings" in targets:
        ok &= write_or_check(CLAUDE_SETTINGS_PATH, render_claude_settings(manifest), check=args.check)

    if args.sync_repos and not args.check:
        sync_child_repos(manifest)

    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())

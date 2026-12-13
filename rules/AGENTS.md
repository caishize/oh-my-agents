---
trigger: always_on
description: Core oh-my-agents harness rules, architecture layer boundaries, and verification gates
---

# oh-my-agents — Antigravity Harness Rules

## Architecture & Layer Dependency Order

Enforce strict unidirectional dependencies across the 6 canonical layers:
`Types (0) -> Config (1) -> Repo (2) -> Service (3) -> Runtime (4) -> UI (5)`

- A module at layer `N` may only import from layers `<= N`.
- Cross-cutting concerns (auth, logging, telemetry, feature flags) enter through the single `Providers` interface configured in `.claude/harness.json`.

## Antigravity CLI Tool Mapping & Slash Skills

- **Skills** are invoked directly as `/<skill-name>` in Antigravity CLI (Claude Code: `/oh-my-agents:verify` avoids built-in `/verify` clash):
  `/harness-init`, `/legibility-score`, `/spec-to-task`, `/verify`, `/encode-mistake`, `/arch-guard`, `/entropy-sweep`, `/harness-review`, `/harness-dashboard`, `/gstack-sync`, `/lifecycle`.
- **Native Tools**:
  - File inspection: `read_file` / `view_file`, `grep_search`, `find_by_name`
  - File edits (guarded by coalesced `PreToolUse` and recorded by `PostToolUse`): `write_file`, `edit_file`, `write_to_file`, `replace_file_content`, `multi_replace_file_content`
  - Shell execution (guarded by `PreToolUse`): `run_command`
  - Subagent delegation: `invoke_subagent` (`research` for read-only blind review/audit; `browser` for optional live UI/E2E smoke when no fresh `.gstack/e2e.json` exists)
- **Plugin & Project Root Resolution**: Antigravity exports `PLUGIN_ROOT` to plugin hooks, not necessarily to `run_command`. Skill shell snippets always probe `${PLUGIN_ROOT:-}`, `${CLAUDE_PLUGIN_ROOT:-}`, `${AGY_PLUGIN_ROOT:-}`, workspace `.agents/plugins/oh-my-agents`, and `~/.gemini/.../plugins/oh-my-agents` (failing closed if absent) and anchor state writes via `ROOT=$(harness_root) && ensure_harness_dir "$ROOT" ...`.

## Gate API & Safety Invariants

- Never hardcode credentials, tokens, passwords, or private keys in file edits or `run_command` calls.
- Never bypass or auto-approve permission gates (`auto_approve` and `permissionOverrides` are prohibited).
- Decision signals live under `.claude/signals/{verify,review}-latest.json` (`schema_version: 1`, default-deny when absent, unknown schema, or stale commit/worktree); turn-end summaries render via `PostInvocation` `systemMessage` (no `metadata`, never `force_continue`).
- `workflows/harness-audit.js` is a Claude Code Dynamic Workflow (not an Antigravity CLI slash workflow); in Antigravity CLI, run `/harness-review` (fan-out read-only `research` subagents when auditing all pillars) and persist only via `docs/SIGNALS.md`.

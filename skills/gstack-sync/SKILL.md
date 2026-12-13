---
name: gstack-sync
description: "Detect gstack (Core-10 & packs), configure read-only bridges, check contract drift. Aliases: gstack同步, 插件同步"
user-invocable: true
disable-model-invocation: true
argument-hint: "[--status] [--setup] [--contract-check]"
allowed-tools: Read, Write, Edit, Glob, Grep, Bash, write_file, edit_file, view_file, write_to_file, replace_file_content, multi_replace_file_content, find_by_name, grep_search, run_command
---

# gstack-sync — Plugin Integration Hub

Detect, configure, and maintain the bridge between oh-my-agents (quality enforcement)
and gstack (delivery acceleration).

**Composition principle**: this skill never wraps gstack commands. It only **discovers
artifacts** (glob), probes installed packs (`gstack_has_skill`), and **reports integration
health**. gstack version drift is expected — match loosely, degrade gracefully.

## Task

`$ARGUMENTS`: `--status` (default), `--setup`, or `--contract-check`
(`--metrics` / `integrated-report.json` were deleted in v3.10.0 — everything wanted lives in `/harness-dashboard`)

### Step 0: Detect gstack (cross-host: Antigravity `--host agy`, Gemini, workspace `.agents`, Claude)

```bash
_t=$(git rev-parse --show-toplevel 2>/dev/null || echo ""); _r=""; for _p in "${PLUGIN_ROOT:-}" "${CLAUDE_PLUGIN_ROOT:-}" "${AGY_PLUGIN_ROOT:-}" "$_t" "${_t:+$_t/.agents/plugins/oh-my-agents}" . .agents/plugins/oh-my-agents .. ../.agents/plugins/oh-my-agents "${HOME:+$HOME/.gemini/config/plugins/oh-my-agents}" "${HOME:+$HOME/.gemini/antigravity-cli/config/plugins/oh-my-agents}"; do [ -n "$_p" ] && [ "$_p" != "/" ] && [ -f "$_p/hooks/lib/common.sh" ] && { _r="$_p"; break; }; done; [ -n "$_r" ] && source "$_r/hooks/lib/common.sh" || { echo "ERROR: oh-my-agents common.sh not found" >&2; exit 1; }
gstack_detect || true
[ -z "$GSTACK_PATH" ] && echo "NOT_FOUND (install gstack for Antigravity with: ./setup --host agy)" && exit 0
GSTACK_VERSION=$(cat "$GSTACK_PATH/VERSION" 2>/dev/null || echo "unknown")
GSTACK_MAJOR_MINOR=$(echo "$GSTACK_VERSION" | cut -d. -f1-2)
echo "GSTACK_PATH: $GSTACK_PATH"
echo "GSTACK_VERSION: $GSTACK_VERSION (major.minor: $GSTACK_MAJOR_MINOR)"
echo "PROJECT_SLUG: $SLUG"
```

If not found, suggest installation (`./setup --host agy` on Antigravity), list benefits, then stop. Do NOT hard-fail.

### Step 1: Detect gstack capabilities (Core-10 vs opt-in packs + artifact presence)

Probe the artifact & installed-skill surface — NOT version strings.

```bash
ROOT=$(harness_root)
GSTACK_HOME_DIR=$(gstack_home)
PROJ_DIR="$GSTACK_PROJECTS"
LLMS_TXT=$(find "$GSTACK_PATH" "$ROOT/.claude/gstack-rendered" -name 'llms.txt' 2>/dev/null | head -1)
PACKS_JSON=$([ -f "$GSTACK_PATH/packs/skill-packs.json" ] && echo "$GSTACK_PATH/packs/skill-packs.json" || echo "")
INGEST_BIN=$([ -x "$GSTACK_PATH/bin/gstack-memory-ingest" ] && echo "$GSTACK_PATH/bin/gstack-memory-ingest" || echo "")
REVIEW_READ_BIN=$([ -x "$GSTACK_PATH/bin/gstack-review-read" ] && echo "$GSTACK_PATH/bin/gstack-review-read" || echo "")
GBRAIN_DOCTOR=$( { command -v gbrain >/dev/null 2>&1 && gbrain doctor >/dev/null 2>&1; } && echo "ok" || echo "")

# Pack-aware installed-skill inventory (local FS probe, zero network)
CORE_ACTIVE=""; OPTIN_ACTIVE=""; OPTIN_MISSING=""
for s in office-hours autoplan plan-ceo-review plan-eng-review review qa ship careful freeze unfreeze; do
  gstack_has_skill "$s" && CORE_ACTIVE="${CORE_ACTIVE:+$CORE_ACTIVE }/$s"
done
for s in spec codex design-review devex-review digital-twin guard qa-only retro land-and-deploy canary document-release; do
  if gstack_has_skill "$s"; then OPTIN_ACTIVE="${OPTIN_ACTIVE:+$OPTIN_ACTIVE }/$s"; else OPTIN_MISSING="${OPTIN_MISSING:+$OPTIN_MISSING }/$s"; fi
done

DECISIONS_LOG=$([ -f "$PROJ_DIR/decisions.jsonl" ] && echo 1 || echo 0)
DECISIONS_ACTIVE=$([ -f "$PROJ_DIR/decisions.active.json" ] && echo 1 || echo 0)
HEALTH_HISTORY=$([ -f "$PROJ_DIR/health-history.jsonl" ] && echo 1 || echo 0)
SPEC_ARCHIVE=$(grep -l "^spec_branch: $(git -C "$ROOT" branch --show-current 2>/dev/null)$" "$PROJ_DIR"/specs/*.md 2>/dev/null | head -1)
E2E_RECEIPT=$([ -f "$ROOT/.gstack/e2e.json" ] && echo present || echo absent)
CAP_TIMELINE=$([ -f "$GSTACK_TIMELINE" ] && echo present || echo absent)
CAP_CONDUCTOR=$([ -f "$ROOT/conductor.json" ] && echo 1 || echo 0)
CAP_WORKTREES=$([ -d "$ROOT/.gstack-worktrees" ] && ls -1 "$ROOT/.gstack-worktrees" | wc -l || echo 0)
CAP_CONDUCTOR_WS=$([ -d "$HOME/conductor/workspaces" ] && echo 1 || echo 0)
CAP_GBRAIN_POLICY=$([ -f "$GSTACK_HOME_DIR/gbrain-repo-policy.json" ] && echo 1 || echo 0)
```

**Lightweight contract drift check** (auto-run on every `--status`):

```bash
_t=$(git rev-parse --show-toplevel 2>/dev/null || echo ""); _r=""; for _p in "${PLUGIN_ROOT:-}" "${CLAUDE_PLUGIN_ROOT:-}" "${AGY_PLUGIN_ROOT:-}" "$_t" "${_t:+$_t/.agents/plugins/oh-my-agents}" . .agents/plugins/oh-my-agents .. ../.agents/plugins/oh-my-agents "${HOME:+$HOME/.gemini/config/plugins/oh-my-agents}" "${HOME:+$HOME/.gemini/antigravity-cli/config/plugins/oh-my-agents}"; do [ -n "$_p" ] && [ "$_p" != "/" ] && [ -f "$_p/hooks/lib/common.sh" ] && { _r="$_p"; break; }; done; [ -n "$_r" ] && source "$_r/hooks/lib/common.sh" || { echo "ERROR: oh-my-agents common.sh not found" >&2; exit 1; }
ROOT=$(harness_root) || exit 1
MIN_SUPPORTED=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]+"/.claude/integration.json"))["gstack"]["min_supported"])' "$ROOT" 2>/dev/null)
ver_lt() { [ "$(printf '%s\n%s' "$1" "$2" | sort -V | head -1)" = "$1" ] && [ "$1" != "$2" ]; }
[ -n "$MIN_SUPPORTED" ] && ver_lt "$GSTACK_VERSION" "$MIN_SUPPORTED" && \
  echo "DRIFT: gstack v$GSTACK_VERSION below min_supported v$MIN_SUPPORTED" || true
REC_Q=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]+"/.claude/integration.json"))["policies"].get("review_contract_quarter",""))' "$ROOT" 2>/dev/null)
NOW_Q=$(date -u +%Y)-Q$(( ($(date -u +%-m) - 1) / 3 + 1 ))
[ -n "$REC_Q" ] && [ "$REC_Q" \< "$NOW_Q" ] && \
  echo "CONTRACT-CHECK OVERDUE: last recorded $REC_Q, now $NOW_Q — next: /gstack-sync --contract-check" || true
```

### Step 2: Status Report (default)

Output this structure (Markdown):

```
## gstack ↔ oh-my-agents Integration Status

**Plugins**: oh-my-agents v{harness.version}  ·  gstack v{version} ({loose-match: ok/warn})
**Project slug**: {slug}  ·  **Worktree**: {single | N parallel worktrees}

### Installed gstack Packs (probed via gstack_has_skill)
- Core-10 active : {CORE_ACTIVE}
- Opt-in active  : {OPTIN_ACTIVE or "none (Core-10 default)"}
- Opt-in absent  : {OPTIN_MISSING}  ← skipped gracefully by /lifecycle and /harness-review

### Artifact bridges (resolved paths + presence; counts live in /harness-dashboard)
- project dir: {$GSTACK_PROJECTS}        - /spec archive (this branch): {path | "—"}
- timeline.jsonl: {present|absent}       - .gstack/e2e.json receipt: {present|absent}
- conductor.json: {present|absent}       - .gstack-worktrees/: {N parallel}

### GBrain & Decision Layer (read-only)
- worktree: {$GBRAIN_WT or "—"}          - gbrain CLI / doctor: {$GBRAIN_CLI | "none"} ({ok|n/a})
- bin/gstack-review-read: {present|absent} (preferred verdict reader; fallback *-reviews.jsonl)
- llms.txt / skill-packs.json: {paths | "absent"}
- decisions.jsonl: {present|absent}      - decisions.active.json: {present|absent} (presence only)

### Composition (who-owns-what)
- Delivery & QA (Core-10) → gstack /office-hours, /autoplan, /review, /qa, /gstack-ship
- Opt-in packs (when installed) → /codex, /spec, /digital-twin, /design-review, /retro, /land-and-deploy, /canary
- Security audit          → harness safety hooks + /harness-review plain security lens + gstack /review / native /security-review
- Architecture / entropy  → harness arch-guard, hooks, entropy-sweep, encode-mistake (TASTE-NNN)
- Decision signals        → harness Gate API (.claude/signals/{verify,review}-latest.json)

### Ship gate (our-side convention — honest labeling)
- gate_status: {VERIFIED | ASSERTED} (our pre-ship APPROVE rung gates /gstack-ship; never assume gstack reads signals)

### Integration contract
- Read-only bridge: enforced · min_supported: {value} · next contract check: {review_contract_quarter}

### Recommended next action
- {context-aware next step}
```

### Step 3: Setup (--setup)

1. Ensure `$ROOT/.claude/integration.json` exists. When absent, copy the plugin's own manifest as
   template (`ensure_harness_dir "$ROOT" && cp "${PLUGIN_ROOT:-$CLAUDE_PLUGIN_ROOT}/.claude/integration.json" "$ROOT/.claude/integration.json"`).
   Keep `{SLUG}` placeholders unbaked; if older, migrate.
2. Update CLAUDE.md workflow section if it lacks current gstack lifecycle commands (`/gstack-ship`).
3. Add to `.gitignore` if missing: `.gstack/`, `.gstack-worktrees/`, `conductor.json`,
   `.claude/signals/`, `.claude/metrics/`, `.claude/gstack-rendered/`.
4. Create signals directory at project root: `ROOT=$(harness_root) && ensure_harness_dir "$ROOT" signals`.
5. Print summary; never modify gstack files.

### Step 4: Contract Check (--contract-check)

Quarterly governance gate:
1. List integration contract assumptions from this file + `.claude/integration.json`.
2. Probe each bridge and installed pack (`gstack_has_skill`).
3. **Reconcile command bindings against the ordered capability oracle** (`integration.json policies.capability_oracle`):
   (a) `$GSTACK_PATH/VERSION`, (b) `llms.txt` + `$GSTACK_PATH/packs/skill-packs.json`,
   (c) `gstack_has_skill()` filesystem probe, (d) raw GitHub VERSION+CHANGELOG fetch LAST.
   Diff every slash-command in `integration.json.composition` against the oracle; report missing bindings as drift.
4. **Ship-gate probe (read-only)**: glob `$GSTACK_PATH/**/*.md` + `$ROOT/.claude/gstack-rendered/**`
   for `.claude/signals` / `verify-latest`. Report `VERIFIED` if found, else `ASSERTED`.
   (Verified against gstack v1.111.0.0: `/gstack-ship` reads nothing of ours; bilateral surface is
   `bin/gstack-verify-gate` reading `<!-- gstack:verify: cmd -->`.)
5. Output a remediation checklist; do NOT auto-modify `integration.json`.
6. **Record the check** by asking the human to confirm bumping `policies.review_contract_quarter` to the current quarter.

## Rules

- Never modify gstack files or `~/.gstack/` state (`read-only-bridge`)
- Graceful degradation when gstack or any opt-in pack is absent
- **Glob over exact path** & **loose version match** (`min_supported` floor)
- **Worktree-aware**: never operate across `.gstack-worktrees/` siblings
- **No orchestration**: discovers and reports; never executes gstack workflows
- **gbrain paths**: `~/.gstack-brain-worktree` (env `GSTACK_BRAIN_WORKTREE`) via `gbrain_detect()`; brain-remote and artifacts-remote are distinct
- Quarterly contract check is nudged mechanically on `--status`; bumped by a human after `--contract-check`


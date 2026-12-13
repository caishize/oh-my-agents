---
name: lifecycle
description: "Lifecycle ROUTER (never executes) — reads decision signals, names next installed skill across phases. Aliases: 生命周期, 全流程"
user-invocable: true
argument-hint: "<phase> [--from-design <path>] [--plan <plan-id>] [--auto] [--ux|--no-ux] [--with-codex]"
allowed-tools: Read, Glob, Grep, Bash, view_file, find_by_name, grep_search, run_command
---

# Lifecycle — Lifecycle Router (NOT an Orchestrator)

> **Anti-bloat anchor (v3.4+)**: this skill is a **router and reporter**, not an
> *executor* of workflow logic. gstack owns lifecycle orchestration (Core-10: `/office-hours`,
> `/autoplan`, `/review`, `/qa`, `/gstack-ship`; opt-in packs: `/land-and-deploy`, `/canary`,
> `/retro`). We probe installed skills via `gstack_has_skill`, name them, and route on our
> decision signals; we never re-implement a phase.

Routes through the complete lifecycle: reads decision signals, reports the next phase, and
names the **exact installed remediation skill** when a gate fails — so AI-driven flow doesn't
stall or hit uninstalled opt-in packs. It never invokes a delivery skill or advances a phase.

```
IDEATE → PLAN → DECOMPOSE → EXECUTE → VERIFY → REVIEW → SHIP → [DEPLOY → CANARY] → RETRO → IMPROVE
(gstk)   (gstk)  (harness)   (hooks)  (harness)  (both)  (gstk)     (opt-in)       (both)  (harness)
```

## Task

Phase from `$ARGUMENTS`: `ideate`, `plan`, `decompose`, `execute`, `verify`, `review`,
`ship`, `deploy`, `canary`, `retro`, `improve`, `status`, `next`, `recover`

- `next` — Detect state, read fresh decision signals, and NAME the next phase + exact installed
  skill. **Router only — never invokes the skill.**
- `next --auto` — Project the remaining gated path (read-only); mark a STOP at the first
  RED / YELLOW / NEEDS_HUMAN gate with the exact remediation skill. Names, never invokes.
- `recover` — Diagnose and recover from failed mid-lifecycle state.

## Step 0: Detect Environment (worktree-aware & pack-aware)

```bash
_t=$(git rev-parse --show-toplevel 2>/dev/null || echo ""); _r=""; for _p in "${PLUGIN_ROOT:-}" "${CLAUDE_PLUGIN_ROOT:-}" "${AGY_PLUGIN_ROOT:-}" "$_t" "${_t:+$_t/.agents/plugins/oh-my-agents}" . .agents/plugins/oh-my-agents .. ../.agents/plugins/oh-my-agents "${HOME:+$HOME/.gemini/config/plugins/oh-my-agents}" "${HOME:+$HOME/.gemini/antigravity-cli/config/plugins/oh-my-agents}"; do [ -n "$_p" ] && [ "$_p" != "/" ] && [ -f "$_p/hooks/lib/common.sh" ] && { _r="$_p"; break; }; done; [ -n "$_r" ] && source "$_r/hooks/lib/common.sh" || { echo "ERROR: oh-my-agents common.sh not found" >&2; exit 1; }
gstack_detect || true
HARNESS_JSON=""
[ -f ".claude/harness.json" ] && HARNESS_JSON=".claude/harness.json"
BRANCH=$(git branch --show-current 2>/dev/null || echo "unknown")
ACTIVE_PLANS=$(ls docs/exec-plans/active/*.json 2>/dev/null | wc -l | tr -d ' ')
WORKTREE_ROOT=$(git rev-parse --show-toplevel 2>/dev/null)
PARALLEL_WT=0
[ -d ".gstack-worktrees" ] && PARALLEL_WT=$(ls -1 .gstack-worktrees 2>/dev/null | wc -l | tr -d ' ')
UI_TOUCHED=$(git diff --name-only 2>/dev/null | grep -Eic '\.(tsx|jsx|vue|svelte|css|html)$' || echo 0)
PACKS=""
for s in ship gstack-ship qa codex design-review devex-review digital-twin land-and-deploy canary retro; do
  gstack_has_skill "$s" && PACKS="${PACKS:+$PACKS,}$s"
done
echo "GSTACK: ${GSTACK_PATH:-none} | INSTALLED: ${PACKS:-none} | HARNESS: ${HARNESS_JSON:-none} | PLANS: $ACTIVE_PLANS | WT: $WORKTREE_ROOT | PARALLEL: $PARALLEL_WT | UI: $UI_TOUCHED"
```

If `PARALLEL_WT > 0`, scope all subsequent verify/review/ship operations to **current
worktree only**; never cross-fire into sibling sprints.

## Phase Router

### `status` — Show lifecycle state and next phase

Show progress per phase based on artifact detection (design docs, plans, verify results,
review logs, `.gstack/e2e.json`, ship/deploy/canary reports). Recommend next installed phase.

### `next` — Report the next phase (router only)

Detection logic (in order) — output the FIRST match as the recommended next step and STOP.
Opt-in pack phases (steps 8–10) are named ONLY when `gstack_has_skill` confirms installation;
otherwise skip transparently to the next available stage (zero dead-end commands on Core-10):
1. No design doc + `gstack_has_skill office-hours` → next: `/office-hours` (ideate)
2. No design doc + no gstack → next: `/spec-to-task` (decompose)
3. Design doc, no plan → next: `/spec-to-task` (decompose; auto-imports the design doc)
4. Plan with incomplete tasks → next: continue execution (show the next task)
5. All tasks done, no fresh verify signal → next: `/verify`
6. Fresh verify GREEN, no fresh review → next: `/harness-review`
7. Fresh verify GREEN + review APPROVE (clean tree) + gstack → next: `/gstack-ship` (else create PR)
8. Shipped, no deploy report + `gstack_has_skill land-and-deploy` → next: `/land-and-deploy`
9. Deployed, no canary report + `gstack_has_skill canary` → next: `/canary`
10. Post-ship/canary GREEN → next: `/retro` (if `gstack_has_skill retro`) + `/harness-dashboard`

With `--auto`: project the remaining path through the gates (read-only); **stop the
projection at the first RED/YELLOW/NEEDS_HUMAN gate** and print the **exact remediation
skill** (see Gate Failure Routing). It never advances delivery itself.

**Router invariant: `/lifecycle` NAMES the next skill and reads its decision signal; it
never invokes a delivery skill, mutates source, or advances a phase (rule `no-orchestration`).**
`next` ends with the human-readable `next: /skill args (gates: …)` line.

### `ideate` / `plan` → gstack `/office-hours` / `/autoplan`; `decompose` → `/spec-to-task`

Find most recent design doc from `~/.gstack/projects/{SLUG}/`, extract feature description,
technical decisions, and scope. Recommend `/spec-to-task` with that context.

### `execute` — Guide through task execution from active plan

### `verify` — Recommend `/verify --plan {plan-id}`, then read its signal

`/verify` owns the decision and writes `.claude/signals/verify-latest.json` (docs/SIGNALS.md).
Route on fresh `signal_fresh` result:
- `GREEN` → proceed.
- `RED` → stop; route per Gate Failure table (3 consecutive RED with same key ⇒ escalate).
- `YELLOW` → ask user (can mean contract-unmet: an `acceptance` command unconfirmed).
- missing / malformed / unknown `schema_version` / stale (`stale:commit`, `stale:wtree`,
  `stale:dirty` under `--auto`) → **default-deny**: re-run `/verify`, never advance.

### `review` — Pack-aware composition; reads decision signal

Recommend `/harness-review --plan {plan-id}`. Then conditionally (ONLY if installed):
- If `UI_TOUCHED > 0` and not `--no-ux`: recommend `/design-review` if `gstack_has_skill design-review`, else Core-10 `/qa` (if installed) or Antigravity `browser` smoke
- If `--with-codex` and `gstack_has_skill codex` → recommend `/codex` for cross-model audit
- Merge findings via `/harness-review`'s dedup tags

After `/harness-review` has run, read `.claude/signals/review-latest.json` (default-deny on
missing/malformed/unknown `schema_version` or failing `signal_fresh`):

```bash
SIGNAL=".claude/signals/review-latest.json"
KNOWN_SCHEMA=1
DECISION="NEEDS_HUMAN"
if [ -f "$SIGNAL" ]; then
  DECISION=$(python3 -c "import json,sys; s=json.load(open('$SIGNAL')); sys.exit(1) if s.get('schema_version')!=$KNOWN_SCHEMA else print(s['decision'])" 2>/dev/null) || DECISION="NEEDS_HUMAN"
fi
echo "review-decision: $DECISION"
```

**Routing rules:**
- `APPROVE` → projected next step is `ship` (gstack `/gstack-ship`, only when `signal_fresh verify-latest.json GREEN --advance && signal_fresh review-latest.json APPROVE --advance`).
- `REQUEST_CHANGES` → **end projection**; surface typed `findings[]` from `.claude/metrics/reviews.jsonl` (`fingerprint` · `severity` · `fix`) for next execute turn.
- `NEEDS_HUMAN` → branch on `needs_human_kind` (docs/SIGNALS.md):
  - `composition-skipped` → **auto-recoverable**: re-run skipped installed composition (`/review` or installed `/codex`).
  - `arch-ambiguity` | `judgment-slop` (or kind absent) → **hard halt**; yield to human.

### `ship` — Requires gstack → `/gstack-ship` (or guide manual PR)

The pre-ship check IS the gate ladder's APPROVE rung (`hooks/doc-drift-check.sh`):
`signal_fresh verify-latest.json GREEN --advance && signal_fresh review-latest.json APPROVE
--advance` ⇒ `SHIP GATE: pass`. Name `/gstack-ship` only on that line. gstack `/gstack-ship`
adds `Closes #N` from the `/spec` archive (`spec_branch` frontmatter); whether gstack reads
OUR signals stays `ASSERTED` — never assumed.

### `deploy` / `canary` / `retro` — Pack-gated

- `deploy` → `/land-and-deploy` only if `gstack_has_skill land-and-deploy` (else skip with note)
- `canary` → `/canary` only if `gstack_has_skill canary` (else skip with note)
- `retro` → `/retro` (if `gstack_has_skill retro`) + `/harness-dashboard`

### `improve` — Guide through feedback encoding

Build the unencoded-candidate queue from gstack's DURABLE observation artifacts (read-only globs):

```bash
_t=$(git rev-parse --show-toplevel 2>/dev/null || echo ""); _r=""; for _p in "${PLUGIN_ROOT:-}" "${CLAUDE_PLUGIN_ROOT:-}" "${AGY_PLUGIN_ROOT:-}" "$_t" "${_t:+$_t/.agents/plugins/oh-my-agents}" . .agents/plugins/oh-my-agents .. ../.agents/plugins/oh-my-agents "${HOME:+$HOME/.gemini/config/plugins/oh-my-agents}" "${HOME:+$HOME/.gemini/antigravity-cli/config/plugins/oh-my-agents}"; do [ -n "$_p" ] && [ "$_p" != "/" ] && [ -f "$_p/hooks/lib/common.sh" ] && { _r="$_p"; break; }; done; [ -n "$_r" ] && source "$_r/hooks/lib/common.sh" || { echo "ERROR: oh-my-agents common.sh not found" >&2; exit 1; }
gstack_detect || true   # sets GBRAIN_WT, GBRAIN_LEARNINGS
ls $GBRAIN_LEARNINGS "$GSTACK_PROJECTS"/decisions.jsonl 2>/dev/null
```

Parse `decisions.jsonl` schema-tolerantly (on parse failure degrade loud to `gbrain-only candidates`);
cross-reference against `docs/LINTING.md` to propose unencoded candidates via `/encode-mistake --from-gbrain`
(human-gated, always). Graceful skip when gbrain/gstack absent.

### `recover` — Diagnose failed state (always safe)

Check for orphaned VERSION bumps, uncommitted changes, failed verify signal, stalled plans
(7+ days), worktree drift. On a RED verify the retry target is `failures[].task_id` from
`verify.jsonl` (docs/SIGNALS.md), falling back to `reason`. Never destructive.

## Gate Failure Routing (flow-efficiency table)

| Failed gate | Symptom | Remediation skill |
|---|---|---|
| verify (lint) | lint errors | run formatter; if recurring → `/encode-mistake` |
| verify (build) | build broken | fix root cause; if recurring → `/encode-mistake` |
| verify (test) | test red | fix; if runtime/UI → `/qa` (Core-10); if flaky → `/encode-mistake` |
| verify (arch) | layer violation | refactor per `/arch-guard` output |
| verify (no decision) | missing / malformed / stale signal | default-deny: re-run `/verify` (docs/SIGNALS.md) |
| review (slop) | duplicates / over-engineering | refactor; if pattern → `/encode-mistake --proactive` |
| review (security) | secrets / auth / injection | run `/review` security lens or native `/security-review`; fix root cause |
| review (UX) | UI quality flag | run `/design-review` (if installed) or Core-10 `/qa` / `browser` |
| review (cross-model) | `/codex` disagrees | reconcile; track recurring mismatches in `/harness-dashboard` |
| ship (CI red) | PR build failed | isolate failing check & fix; re-`/verify` |
| deploy / canary | smoke or regression | rollback decision; `/qa` + `/encode-mistake` to prevent recurrence |
| any (unknown) | unreadable / contradictory state | halt projection; report what was probed — never guess |
| review (no decision) | missing / malformed / stale signal | default-deny: hard `NEEDS_HUMAN` halt (docs/SIGNALS.md) |
| review (`composition-skipped`) | installed `/review` or `/codex` skipped | auto-recoverable: re-run skipped installed composition |
| review (`arch-ambiguity` / `judgment-slop`) | true human call | halt; surface verbose `reviews.jsonl` for user |

## Rules

- Phase ordering is advisory; artifact handoffs are automatic; both plugins optional
- **Pack-aware**: never route to an uninstalled opt-in gstack skill — probe with `gstack_has_skill`
- **NAME, don't invoke** (`no-orchestration`): router only; never execute delivery skills
- `--auto` projects read-only and stops on the first RED/YELLOW/NEEDS_HUMAN
- **Worktree-aware**: never operate across `.gstack-worktrees/` siblings
- **Freshness & default-deny**: every signal read uses `signal_fresh` (docs/SIGNALS.md)


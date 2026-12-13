---
name: spec-to-task
description: "Convert specs/design docs into layer-aware JSON exec plans with runnable behavior acceptance. Aliases: 需求拆分, 任务分解"
user-invocable: true
argument-hint: "<spec-description or issue-url> [--continue <plan-id>] [--status]"
allowed-tools: Read, Write, Edit, Glob, Grep, Bash, write_file, edit_file, view_file, write_to_file, replace_file_content, multi_replace_file_content, find_by_name, grep_search, run_command
---

# Spec to Task v2.1

Decompose specifications into agent-executable tasks with full lifecycle management.
Based on OpenAI's finding that **planning before execution** prevents wasted agent effort.

> "Agents have no tacit knowledge; until it is made explicit, it doesn't exist."

## Key Principles

1. **Separate planning and execution** — specify tasks with explicit context and runnable behavior/contract acceptance before coding
2. **JSON > Markdown for progress tracking** — JSON execution plans enable clean cross-session shift handoffs
3. **Layer-aware decomposition** — respect `Types -> Config -> Repo -> Service -> Runtime -> UI`
4. **Behavior-first contracts** — every task carries a runnable `acceptance` command (contract/invariant test, CLI smoke, or `gstack-e2e-receipt`); `failing_tests[]` is required for `feature` code tasks and optional for `bugfix`/`refactor`/`chore`/`docs`/`config`/`types`
5. **Four pillars alignment** — Architecture, Documentation, Observability, Entropy

## Task

Take a feature spec, design doc, or bug/refactor scope (from `$ARGUMENTS`) and produce a managed execution plan.

### Step 1: Analyze the Specification

1. Read `$ARGUMENTS` (spec, issue URL, or inline description).
2. **Probe gstack upstream artifacts** (Core-10 `/office-hours`, `/autoplan`, `/plan-eng-review`, plus opt-in `/spec` archives — glob; absence degrades gracefully):
   ```bash
   _t=$(git rev-parse --show-toplevel 2>/dev/null || echo ""); _r=""; for _p in "${PLUGIN_ROOT:-}" "${CLAUDE_PLUGIN_ROOT:-}" "${AGY_PLUGIN_ROOT:-}" "$_t" "${_t:+$_t/.agents/plugins/oh-my-agents}" . .agents/plugins/oh-my-agents .. ../.agents/plugins/oh-my-agents "${HOME:+$HOME/.gemini/config/plugins/oh-my-agents}" "${HOME:+$HOME/.gemini/antigravity-cli/config/plugins/oh-my-agents}"; do [ -n "$_p" ] && [ "$_p" != "/" ] && [ -f "$_p/hooks/lib/common.sh" ] && { _r="$_p"; break; }; done; [ -n "$_r" ] && source "$_r/hooks/lib/common.sh" || { echo "ERROR: oh-my-agents common.sh not found" >&2; exit 1; }
   gstack_detect || true
   BRANCH=$(git branch --show-current 2>/dev/null)
   # /spec archives to projects/<slug>/specs/<ts>-<pid>-<title>.md with spec_branch frontmatter (same rule /gstack-ship uses).
   SPEC=$(grep -l "^spec_branch: $BRANCH$" "$GSTACK_PROJECTS"/specs/*.md 2>/dev/null | xargs -r ls -t | head -1)
   [ -z "$SPEC" ] && SPEC=$(ls -t "$GSTACK_PROJECTS"/specs/*.md 2>/dev/null | head -1) && [ -n "$SPEC" ] && echo "NOTE: no /spec archive for branch $BRANCH — newest archive used: $SPEC"
   echo "=== gstack /spec archive ==="; [ -n "$SPEC" ] && sed -n '1,12p' "$SPEC"
   echo "=== gstack Design Docs ===";  ls -lt "$GSTACK_PROJECTS/"*-design-*.md 2>/dev/null | head -5
   echo "=== gstack Test Plans ===";   ls -lt "$GSTACK_PROJECTS/"*-test-plan-*.md 2>/dev/null | head -5
   ```
   Extract scope, technical decisions, test requirements, review constraints, and `/autoplan` consensus tables. Record `spec_source` (`spec_issue_url` or archive path) and optional read-only `gstack_design_doc`.
3. Analyze codebase: read `CLAUDE.md`, `docs/ARCHITECTURE.md`, `docs/CONVENTIONS.md`, and `.claude/harness.json`.
4. **No duplicate scoping interview**: when an upstream gstack `/spec` archive OR a Core-10 `/office-hours` + `/autoplan` / `/plan-eng-review` design doc already resolved scope and decisions, trust it and proceed — ask clarifying questions ONLY for genuinely unspecified interface/acceptance gaps. Otherwise (bare inline spec), resolve ambiguities before decomposing.

### Step 2: Check for Existing Plans

Check `docs/exec-plans/active/`:
- `--status`: list active plans (flagging `stalled` if untouched ≥ 7 days) and completed plans, then stop.
- `--continue <plan-id>`: load plan, show next actionable task(s), update `updated`.
- Active plans present & no flags: when `$ARGUMENTS` is non-empty (spec given), default to creating a new plan with a one-line notice of active plans; only when `$ARGUMENTS` is empty ask whether to continue, create new, or view status.

**Plan lifecycle states**: `active` → `completing` (all tasks done, awaiting final `/verify`) → `completed` (moved to `docs/exec-plans/completed/`); or `stalled` / `abandoned`.

### Step 3: Define Behavior-First Contracts & Verification Plan

Before implementation, define observable contracts and invariants (avoid coverage-percentage theater):
- **Feature code tasks (`repo`/`service`/`runtime`/`ui`)**: specify `failing_tests[]` that fail first (RED → GREEN), plus a runnable `acceptance` command.
- **Bugfix / refactor / chore / docs / config / types tasks**: set `kind: "bugfix" | "refactor" | "chore"` — a runnable reproduction/contract `acceptance` command suffices (`failing_tests[]` is optional; empirical evals showed universal fix-it-test-first adds overhead without gain).
- **`runtime` / `ui` layers**: prefer behavior-first runnable `acceptance` commands (API contract test, CLI smoke command, or `gstack-e2e-receipt verify` when `/digital-twin` is installed) over mocked internal unit assertions.
- **Structural invariants**: naming conventions, layer boundaries, file size limits, no forbidden imports.

### Step 4: Decompose by Architecture Layer

Map each task to its layer and dependency phase:
```
Phase 1: types, config        (parallelizable, no deps)
Phase 2: repo                 (depends on types)
Phase 3: service              (depends on repo + types)
Phase 4: runtime              (depends on service)
Phase 5: ui                   (depends on runtime)
Phase 6: cross-cutting        (tests, docs, observability, structural checks)
```

### Step 5: Write Execution Plan JSON

Write to `docs/exec-plans/active/{plan-id}.json` (`plan-YYYYMMDD-feature-name`).
**Schema SSOT**: `templates/execution-plan.json` — read it once and conform exactly.

Top-level fields: `$schema: "execution-plan-v2"`, `id`, `feature`, `status`, `kind` (optional: `feature|bugfix|refactor|chore`), `created`, `updated`, `author`, `pillar`, `spec_source`, optional `gstack_design_doc`, `tasks[]`, `metrics` (`{ tasks_total, tasks_done, tasks_blocked }`), optional `constraints[]`, `golden_principles[]`.
(Overview, risks, decisions, and test plan live in the companion markdown, Step 6 — not as top-level JSON keys.)

Each task object:
```
{ id, title, status, kind?, layer, phase, files[], depends_on[], acceptance, context_files[], failing_tests[]?, constraints[], notes }
```
- `status`: `pending` → `in-progress` → `done` (or `blocked` / `skipped`)
- `acceptance`: RUNNABLE behavior/contract command or named test, never prose (`/verify` runs it; unconfirmed acceptance caps verify at `YELLOW`)
- `context_files[]`: files Generator MUST read first (distinct from `files[]` created/modified)
- `constraints[]`: what NOT to do (per-layer cheatsheet: `types`/`config` no upward imports; `repo` no business logic; `service` use repo + Providers; `runtime` delegate to service; `cross-cutting` never weaken lint/tests)
- `phase` + `depends_on[]`: executors derive parallelism directly at run time (typed Planner artifact in Anthropic's Planner→Generator→Evaluator topology; retry targets come from `verify.jsonl` `failures[].task_id`)

### Step 6: Generate Human-Readable Markdown Summary

Create `docs/exec-plans/active/{plan-id}.md` alongside the JSON plan:

```markdown
# Execution Plan: [Feature Name]

**Plan ID**: `plan-YYYYMMDD-feature-name` · **Status**: active · **Kind**: feature|bugfix|refactor · **Created**: YYYY-MM-DD
**Spec Source**: [issue URL, gstack archive/design doc, or inline]

## Overview
[1-2 sentences]

## Risks & Decisions
| ID | Topic / Risk | Decision / Mitigation | Status |
|---|---|---|---|
| D1 | [question or risk] | [decision or mitigation] | accepted / open |

## Verification & Behavior Contracts
- **Unit / Invariant**: `test_[feature]_...`
- **Contract / E2E**: `[API/CLI contract command or gstack-e2e-receipt]`
- **Structural**: naming, layer boundaries, file size limits

## Tasks (ordered by phase & dependency)
- [ ] **Phase 1 (`types`/`config`)**: Task 1 — ...
- [ ] **Phase 2 (`repo`)**: Task 2 — ...
- [ ] **Phase 3 (`service`)**: Task 3 — ...
- [ ] **Phase 4 (`runtime`)**: Task 4 — ...
- [ ] **Phase 5 (`ui`)**: Task 5 — ...
- [ ] **Phase 6 (`cross-cutting`)**: Task 6 — tests, docs, observability

## Progress
Tasks: 0/[N] done · 0 blocked · Last updated: [date]
```

### Step 7: Plan Lifecycle Summary

Report the created JSON + markdown paths, explain `active → completing → completed`, and show `/spec-to-task --continue <id>` and `/spec-to-task --status`.

## Rules

- **Behavior-first contracts** — every task needs a runnable `acceptance` command; `failing_tests[]` is required for `feature` code tasks and optional for `bugfix`/`refactor`/`chore`
- **No tacit knowledge** — put required files in `context_files[]` and guardrails in `constraints[]`
- **Layer-aware & small tasks** — respect `Types -> Config -> Repo -> Service -> Runtime -> UI`
- **JSON is SSOT** — stored under `docs/exec-plans/active/`, never `.claude/plans/`
- **gstack upstream artifacts are first-class input** — import `/spec` archives and Core-10 `/office-hours` / `/autoplan` / `/plan-eng-review` design docs without re-interviewing already-decided questions; turn eng-review risks into task `constraints[]`
- **Stale plans flagged** — 7+ days untouched ⇒ `stalled`


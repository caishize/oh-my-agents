# gstack ↔ oh-my-agents Integration Guide

## Philosophy

**gstack** accelerates delivery: design → ship → deploy → monitor.
**oh-my-agents** enforces quality: architecture → entropy → observability → documentation.

Together they form a complete AI engineering stack. Neither plugin modifies the other's
files or state — integration happens through structured artifact consumption and shared
metric namespaces.

## Complementary Strengths (v1.46+ floor, v1.111.0.0 current — Core-10 + opt-in packs)

> **Anchor docs**:
> [TEAM-DISCUSSION-2026-04.md](TEAM-DISCUSSION-2026-04.md) (composition v1),
> [TEAM-DISCUSSION-2026-04-30.md](TEAM-DISCUSSION-2026-04-30.md) (v1.21 alignment),
> [TEAM-DISCUSSION-2026-05-08.md](TEAM-DISCUSSION-2026-05-08.md) (v1.28 + dual-value
> paths + decision-signal flow), [TEAM-DISCUSSION-2026-05-23.md](TEAM-DISCUSSION-2026-05-23.md)
> (verify-signal contract + native Agent Teams + llms.txt oracle),
> [TEAM-DISCUSSION-2026-06-06.md](TEAM-DISCUSSION-2026-06-06.md) (gstack v1.56 reground +
> native Dynamic Workflows + signals → versioned Gate API + legacy sunset),
> [TEAM-DISCUSSION-2026-06-25.md](TEAM-DISCUSSION-2026-06-25.md) (v3.8 verdict reconciliation),
> [TEAM-DISCUSSION-2026-08-13.md](TEAM-DISCUSSION-2026-08-13.md) (v3.9 push nudges + freshness),
> [TEAM-DISCUSSION-2026-09-04.md](TEAM-DISCUSSION-2026-09-04.md) (v3.10 harness-fusion v3:
> source-verified gstack v1.79 resync, advisory channel, SessionStart gate state, Q4 cut),
> [TEAM-DISCUSSION-2026-09-11.md](TEAM-DISCUSSION-2026-09-11.md) (v3.11 harness-fusion v4:
> hook timeouts are seconds, Stop never continues, workflow at plugin root, CI runs,
> `signal_fresh` with `wtree`, gate ladder as pre-ship check, typed `failures[]`, computed
> review decision, `/spec` archive bridge, six retirements), and
> **[TEAM-DISCUSSION-2026-12-13.md](TEAM-DISCUSSION-2026-12-13.md) (v3.12 Antigravity-first
> optimization: gstack v1.111.0.0 Core-10 vs opt-in pack detection, `--host agy` / `--host
> gemini` cross-host symlink discovery, `/gstack-ship`, `.gstack/e2e.json` +
> `bin/gstack-review-read` read-only bridges, zero-Python `PreInvocation` fast-path +
> coalesced `PreToolUse`, passive frontmatter cap ≤2,400 B, gate-ladder precedence fix +
> typed 3-RED sensor, behavior-first plan `kind`, retired `/cso`, `/investigate`,
> `investigations.jsonl`, `confusion.jsonl`, Check 5, dead Antigravity `Stop`)**.
> Quarterly contract review is nudged mechanically on every `/gstack-sync --status`
> (`CONTRACT-CHECK OVERDUE` when the recorded quarter is behind the clock).

## Differentiation Anchor (where oh-my-agents is irreplaceable)

With Anthropic Managed Agents at $0.08/session-hour and OpenAI Agents SDK shipping
a model-native harness, generic *workflow orchestration* is now commoditized.
oh-my-agents must explicitly anchor its differentiation. **Locked decisions:**

| Concern | Owner | Rationale |
|---------|-------|-----------|
| Mechanical quality constraints (hooks + arch-guard + TASTE) | **oh-my-agents** | Repo-local enforcement; Managed Agents cannot replicate without source access |
| Two-layer model: observation → enforcement | **oh-my-agents** | ETH Zurich + Osmani back the human-gated TASTE layer |
| Anti-slop / anti-entropy long-horizon view | **oh-my-agents** | Chroma context-rot evidence; needs persistent project memory |
| Workflow orchestration (ideate → plan → ship → deploy) | **gstack** | Already commoditized; we *route* via `/lifecycle`, never *execute* |
| Generic harness runtime | **Managed Agents / Agents SDK** | Don't compete; consume |
| Auto-generated rules from learnings | **NEVER** | ETH Zurich: −20% tokens, lower performance |

| Dimension | gstack (Core-10 default vs opt-in packs) | oh-my-agents | Combined |
|-----------|------------------------------------------|--------------|----------|
| Ideation | `/office-hours` (Core-10) | — | Design doc → execution plan |
| Planning | `/autoplan`, `/plan-ceo-review`, `/plan-eng-review` (Core-10) | — | Consensus tables → plan constraints |
| Decomposition | — | `/spec-to-task` (layer-aware, behavior-first `kind`) | Design doc auto-imported; skips duplicate interview |
| Execution | `/careful`, `/freeze`, `/unfreeze` (Core-10); `/guard` (opt-in) | hooks (arch/safety/metrics) | Dual hook systems coexist |
| Verification | `bin/gstack-verify-gate` (Stop hook; reads `<!-- gstack:verify: cmd -->` from PROJECT CLAUDE.md, opt-in, `--trust` gated) + `.gstack/e2e.json` | `/verify` (lint→build→test→arch) | **Emits `.claude/signals/verify-latest.json`** — checked pre-`/gstack-ship` by our-side convention (`SIGNALS.md`); `/harness-init` EXPORTS the marker |
| Review (structural) | `/review` (Core-10) + `bin/gstack-review-read` | — | Reconciled read-only by `/harness-review`, tag `[STRUCTURAL]` |
| Review (architecture/entropy) | — | `/harness-review` (strictly static blind judge) | Owns four-pillar + dedup + computed decision |
| Review (cross-model) | `/codex` (opt-in pack) | — | Composed when installed & `--with-codex`, tag `[CROSS-MODEL]` |
| Review (security) | — (`/cso` cut upstream 2026-11-25) | safety hooks (secrets/bash) + static trust-boundary checks | Hooks block at edit-time; `/harness-review` static pillar covers security boundaries |
| Review (UX/DX) | `/design-review` + `/devex-review` (opt-in packs) | — | Auto-suggested on UI diffs when installed, tag `[UX]` |
| Shipping | `/gstack-ship` (Core-10; renamed from `/ship` in v1.104.0.0) | — | Our-side pre-ship convention checks both signals (`SIGNALS.md`); gstack-side read is `ASSERTED` (verified zero refs at v1.111.0.0) |
| Deployment | `/land-and-deploy` (opt-in pack) | — | Readiness gates include harness data |
| Monitoring | `/canary` (opt-in pack) | — | Health report → `/harness-dashboard` quality trend |
| Multi-session | `conductor.json` + `.gstack-worktrees/` | **worktree-aware** verify/hooks | No cross-fire across sibling sprints |
| **Usage / lifecycle coverage** | `projects/<slug>/timeline.jsonl` (always-on; `skill-usage.jsonl` telemetry-gated, default off) | `/harness-dashboard` (read-only) | Which phases ran, from data that exists |
| **Spawned subagents** | `GSTACK_SESSION_KIND=spawned` (env, inherited) | `emit_advisory` + root `hooks.json` shell fast-path | Advisory nudges & turn-end hooks stay silent inside gstack-spawned subagents; PreToolUse blocking gates remain active |
| **Observation layer (v1.9+, ingest v1.26+)** | GBrain memory (`learnings`, `eureka`, `retro`, `timeline` via `gbrain put`) | `/encode-mistake --from-gbrain [type]` | Observations → TASTE rules (enforcement); two layers, single direction; human-gated |
| **Cross-machine memory** | `~/.gstack-brain-worktree/` (env `GSTACK_BRAIN_WORKTREE`) | `/gstack-sync` + `/harness-dashboard` (read-only via `gbrain_detect()`) | Agent learning persists across machines |
| **Deploy metrics** | `.gstack/deploy-reports/*.md` + `.gstack/canary-reports/*.md` | `/harness-dashboard` DORA proxy | `deployment_frequency` + `change_failure_rate` as `[proxy]` file counts |
| **Workspace-aware ship (v1.11+)** | `bin/gstack-next-version` + `version-gate.yml` | `/verify` (no-op; gstack handles parallel-PR safety) | We do not compete with version allocation |
| **Conductor workspaces (v1.11+)** | `~/conductor/workspaces/` | hooks + verify (presence detection only) | Coexists with `.gstack-worktrees/`; both honored |
| Documentation | `/document-release` (opt-in pack) | `doc-drift-check` hook | Auto-sync + drift detection |
| Retrospective (velocity) | `/retro` (opt-in pack) | — | — |
| Retrospective (governance) | — | `/harness-dashboard` | DORA-proxy + dual-review rate + `.gstack/e2e.json` receipt |
| Debugging & encoding | — (`/investigate` cut upstream 2026-11-07) | 3-RED non-convergence sensor + `/encode-mistake` | Fresh-context root-cause isolation → permanent rule |
| Quality | `/qa` (Core-10) + `/design-review` (opt-in) | `/entropy-sweep` + `/encode-mistake --proactive` | QA / browser findings → encoded rules |
| Performance | `/benchmark` + `/canary` (opt-in packs) | — | Baseline tracking + monitoring |

## Artifact Flow

```
/office-hours ──────────→ design doc (Core-10)
                             │ (~/.gstack/projects/$SLUG/*-design-*.md)
                             ↓
/autoplan ──────────────→ consensus tables + test plan (Core-10)
                             │ (~/.gstack/projects/$SLUG/*-test-plan-*.md)
                             ↓ (auto-discovered by /spec-to-task)
/spec-to-task ──────────→ exec plan + companion MD
                             │ (docs/exec-plans/active/*.json)
                             ↓ (guides development)
[develop] + hooks ──────→ session metrics
                             │ (.claude/metrics/*.jsonl)
                             ↓ (verified)
/verify ────────────────→ verify report + readiness signal
                             │ (.claude/signals/verify-latest.json + verify.jsonl)
                             ↓ (reviewed; reads .gstack/e2e.json + bin/gstack-review-read)
/harness-review ────────→ dual findings + review signal
                             │ (.claude/signals/review-latest.json + reviews.jsonl)
                             │ (~/.gstack/projects/$SLUG/*-reviews.jsonl)
                             ↓ (our-side pre-ship gate: SHIP GATE: pass)
/gstack-ship ───────────→ VERSION + CHANGELOG + PR (Core-10)
                             │
                             ↓ (deployed, opt-in pack)
/land-and-deploy ───────→ deploy report
                             │ (.gstack/deploy-reports/)
                             ↓ (monitored, opt-in pack)
/canary ────────────────→ health report
                             │ (.gstack/canary-reports/)
                             ↓ (retrospected)
/retro + /harness-dashboard → unified metrics
                             │
                             ↓ (improved)
/encode-mistake + /entropy-sweep → permanent guardrails
```

## Artifact Bridges (v1.9 manifest)

All bridges are **read-only**, **glob-based**, and **gracefully degrade** when absent.
See `.claude/integration.json` for the canonical list.

| Source | Artifact | Location | Consumer |
|--------|----------|----------|----------|
| `/spec` (opt-in) | Spec ARCHIVE (always written, local) | `~/.gstack/projects/$SLUG/specs/*.md` (`spec_branch` / `spec_issue_url` frontmatter) | `/spec-to-task` (auto, selected by branch) |
| `/office-hours` (Core-10) | Design doc | `~/.gstack/projects/$SLUG/*-design-*.md` | `/spec-to-task` (auto) |
| `/plan-eng-review` (Core-10) | Test plan | `~/.gstack/projects/$SLUG/*-test-plan-*.md` | `/spec-to-task` (auto) |
| `/autoplan` (Core-10) | Consensus tables | In plan file | `/spec-to-task` (extracted) |
| `/spec-to-task` | Exec plan JSON | `docs/exec-plans/active/*.json` | `/verify --plan` |
| `/verify` | Results JSONL (+ typed `failures[]`) | `.claude/metrics/verify.jsonl` | gate ladder RED rung (first ≤3 ids), `/lifecycle recover` (`task_id`), `/verify` recurring-failure jq, `/harness-dashboard` velocity, SessionStart/Stop/PostInvocation 3-RED non-convergence sensor (typed key `failures[0].id // reason`) |
| `/verify` | **Readiness signal** | `.claude/signals/verify-latest.json` | gate ladder (`SessionStart`/`Stop`/`PostInvocation`), `/lifecycle`, the pre-ship APPROVE rung, user-opt-in `TaskCompleted` gate (`SIGNALS.md § Native consumers`; gstack-side read VERIFIED-no at v1.111.0.0 ⇒ `ASSERTED`) |
| `/harness-review` | Findings JSONL (+ typed `findings[]`) | `.claude/metrics/reviews.jsonl` | gate ladder `REQUEST_CHANGES` rung (first ≤2 `fingerprint (fix)` pairs), `/lifecycle` work list, `/harness-dashboard` |
| `/harness-init` | **gstack verify marker** (DERIVED EXPORT ours→gstack) | `CLAUDE.md` `<!-- gstack:verify: cmd -->` | gstack `bin/gstack-verify-gate`; `/verify` reads the commands table as primary |
| `gstack-skill-start/-end` | Usage timeline (always-on) | `~/.gstack/projects/$SLUG/timeline.jsonl` | `/harness-dashboard`, `/gstack-sync` |
| `/review` (Core-10) | Review log + read-only reader | `~/.gstack/projects/$SLUG/*-reviews.jsonl` + `<gstack_root>/bin/gstack-review-read` | `/gstack-ship`, `/harness-review` (verdict reconciliation + dedup) |
| `/qa` (Core-10) | E2E receipt (read-only) | `.gstack/e2e.json` (`gstack_e2e_receipt`) | `/verify`, `/harness-review`, `/harness-dashboard` |
| `/codex` (opt-in) | Cross-model report | `~/.gstack/projects/$SLUG/*-codex-*.md` | `/harness-review` (`[CROSS-MODEL]`) |
| `/design-review` (opt-in) | UX report | `~/.gstack/projects/$SLUG/*-design-review-*.md` | `/harness-review` (`[UX]`) |
| `/qa` (Core-10) | Test outcome | `~/.gstack/projects/$SLUG/*-test-outcome-*.md` | `/harness-dashboard` |
| `/canary` (opt-in) | Health report | `.gstack/canary-reports/*.md` (never `.json`) | `/harness-dashboard` (quality trend) |
| `/land-and-deploy` (opt-in) | Deploy report | `.gstack/deploy-reports/*.md` (never `.json`) | `/harness-dashboard` (DORA proxy) |
| `conductor` (v0.16+) | Multi-session state | `conductor.json` | `/verify`, hooks (worktree-aware) |
| worktrees | Parallel sprint dirs | `.gstack-worktrees/` | `/verify`, hooks (scope guard) |
| `session-metrics.sh` | Per-edit LAYER (`{ts,tool,file,layer}`, Edit\|Write only) | `.claude/metrics/session-*.jsonl` (project root; one ledger) | `/harness-dashboard` layer-balance (tool-level telemetry is native OTel's) |
| gstack analytics | Skill usage | `~/.gstack/analytics/skill-usage.jsonl` | none — telemetry-gated (default off); `timeline.jsonl` is the source |
| gstack analytics | Eureka moments | `~/.gstack/analytics/eureka.jsonl` | `/harness-dashboard` |
| **GBrain** | Federation worktree | `~/.gstack-brain-worktree/` (env `GSTACK_BRAIN_WORKTREE`; resolved by `gbrain_detect()`) | `/gstack-sync`, `/harness-dashboard` |
| **GBrain** | Learnings log | `~/.gstack/projects/$SLUG/*learnings*.jsonl` (ONE file, `learnings.jsonl`) | **`/encode-mistake --from-gbrain learning`**, `/lifecycle improve` |
| **GBrain (v1.9+)** | Timeline log | `${GBRAIN_WT}/timeline-*.jsonl` | `/harness-dashboard` |
| **GBrain (v1.9+)** | Review log | `${GBRAIN_WT}/review-*.jsonl` | `/harness-dashboard` |
| **GBrain (v1.9+)** | Developer profile | `${GBRAIN_WT}/developer-profile-*.json` | `/harness-dashboard` |
| **GBrain (v1.12+)** | Repo policy | `~/.gstack/gbrain-repo-policy.json` | `/gstack-sync` |
| **gbrain CLI (v1.26+)** | Memory federation queries | `command -v gbrain` | `/encode-mistake` (`gbrain search --type {learning|eureka|retro}`) |
| **llms.txt index (v1.28+)** | Authoritative skill/command index | `<gstack_root>/**/llms.txt` + `<gstack_root>/packs/skill-packs.json` | `/gstack-sync` (ordered capability oracle: local `VERSION` → `llms.txt` / `skill-packs.json` → skill index → raw CHANGELOG fetch) |
| **gstack-rendered enclave (v1.57.9+)** | Rendered skill docs gstack writes into OUR namespace | `.claude/gstack-rendered/` | none — gstack-OWNED: gitignored, excluded from `entropy-sweep` + `doc-drift-check`, never flagged |
| **memory-ingest binary (v1.26+)** | Internal gstack ingest tool | `<gstack_root>/bin/gstack-memory-ingest` | presence probe only — we never invoke |
| **review decision signal (v3.4+)** | Decision tag from `/harness-review` | `.claude/signals/review-latest.json` | `/lifecycle next` (routes — NAMES the next skill, never advances), `SessionStart`/`Stop`/`PostInvocation` gate-state nudge |
| **/landing-report (v1.11+)** | Post-ship metrics (project) | `~/.gstack/projects/$SLUG/*-landing-*.md` | `/harness-dashboard` |
| **Conductor workspaces (v1.11+)** | Parallel sprint dirs | `~/conductor/workspaces/` | hooks (presence only) |

## Setup

### First-time integration

```bash
# 1. Install both plugins
# gstack (Antigravity): ./setup --host agy   (installs Core-10 into ~/.gemini/antigravity-cli/skills/gstack)
# gstack (Gemini CLI):  ./setup --host gemini (installs into ~/.gemini/skills/gstack)
# oh-my-agents (gemini branch): agy plugin install .

# 2. Initialize harness (detects gstack automatically across hosts)
/harness-init --quick

# 3. Configure integration bridges
/gstack-sync --setup
```

### Verify integration

```bash
/gstack-sync --status    # Shows Core-10 vs opt-in pack status + bridge health
```

## Workflow Modes

### Full Lifecycle (both installed)

```
/lifecycle next    # Auto-guided through all phases (pack-aware via gstack_has_skill)
```

Or manually:
```
/office-hours → /autoplan → /spec-to-task → [develop] → /verify → /harness-review → /gstack-ship → [/land-and-deploy] → [/retro +] /harness-dashboard → /encode-mistake
```

### oh-my-agents Only

```
/spec-to-task → [develop] → /verify → /harness-review → /encode-mistake
```

### gstack Only (Core-10)

```
/office-hours → /autoplan → [develop] → /review → /qa → /gstack-ship
```

## Hook Coexistence

Both hook systems run independently and check different dimensions:

Canonical hook lists: root [`hooks.json`](../hooks.json) (Antigravity CLI — coalesced
single `PreToolUse` edit handler + zero-Python `PreInvocation` fast-path + `PostInvocation`
gate summary, dead `Stop` dropped) and [`.claude-plugin/hooks.json`](../.claude-plugin/hooks.json)
(Claude Code — 6 scripts, 7 registrations). Coexistence summary — gstack's
`check-freeze.sh`/`check-careful.sh` check different dimensions than our
`arch-check`/`safety-check`/`plan-validation-check`/`bash-safety-check` (`PreToolUse`),
`session-metrics` (`PostToolUse` Edit|Write), and `doc-drift-check` (`SessionStart`: the
gate ladder into the model's context; Claude `Stop` / Antigravity `PostInvocation`: the
same ladder for the human via `systemMessage` only — never `additionalContext` at Stop and
no `metadata` in Antigravity — plus drift + the typed 3-RED non-convergence sensor; zero
bytes on a `stop_hook_active` re-entry, which belongs to gstack's verify-gate). When
`GSTACK_SESSION_KIND=spawned`, advisory and turn-end hooks short-circuit to `{}` while
`PreToolUse` blocking gates remain active. Same-event hooks run in parallel, so latency is
`max()`, not `sum()`. No conflicts.

## Key Integration Loops

### Design → Plan → Execute Loop
```
/office-hours → design doc → /spec-to-task auto-imports (no duplicate interview) → exec plan → [develop with hooks]
```

### Verify → Review → Ship Loop
```
/verify (readiness signal) → /harness-review (blind static judge + gstack read-only verdict) → SHIP GATE: pass (our-side pre-ship check) → /gstack-ship
```

### Failure → Root Cause → Encode Loop
```
3-RED non-convergence sensor / repeated failure → fresh-context root-cause isolation → fix → /encode-mistake (permanent guardrail created)
```

### QA → Taste Loop
```
/qa (Core-10 UI bug found, .gstack/e2e.json) → [/design-review if installed] → /encode-mistake --proactive (rule encoded)
```

### Retro → Improve Loop
```
[/retro if installed] + /harness-dashboard (metrics analysis) → /entropy-sweep (cleanup) → /encode-mistake (rules)
```

## Composition Principles & Skill Ownership

Decided in [Team Discussion 2026-04](TEAM-DISCUSSION-2026-04.md) and updated in
[Team Discussion 2026-12-13](TEAM-DISCUSSION-2026-12-13.md). The core rule:
**composition over duplication**. oh-my-agents does only what gstack cannot, and
defers cross-cutting concerns that gstack already owns.

| Capability | Owner | Composer behavior |
|------------|-------|-------------------|
| Layer / arch enforcement | oh-my-agents (hooks + arch-guard) | always-on |
| Secrets / bash safety | oh-my-agents (hooks) | edit-time blocking |
| Entropy & encode rules | oh-my-agents (entropy-sweep + encode-mistake) | weekly + on-demand |
| Doc drift | oh-my-agents (doc-drift-check) | turn/session end |
| Legibility scoring | oh-my-agents (legibility-score) | on-demand |
| Lifecycle orchestration | gstack | oh-my-agents `/lifecycle` only routes & reports gates (pack-aware) |
| Structural PR review | **gstack Core-10 `/review`** | `/harness-review` reads `bin/gstack-review-read` / `gstack-review-log` read-only |
| Slop / cross-model deep-check | **gstack opt-in `/codex`** | `/harness-review` delegates when installed, never duplicates |
| Security audit | oh-my-agents safety hooks + static pillar | hooks block secrets at edit-time; static trust-boundary checks in `/harness-review` (`/cso` retired upstream 2026-11-25) |
| UX / DX audit | **gstack opt-in `/design-review` + `/devex-review`** + Antigravity `browser` | `/harness-review` auto-suggests on UI diffs when installed |
| Ship (Core-10) / Deploy / Canary (opt-in) | gstack | our-side pre-ship convention checks our signals; gstack reads none of them (VERIFIED at v1.111.0.0) |
| Velocity retro | gstack opt-in `/retro` | — |
| Governance retro | oh-my-agents `/harness-dashboard` | DORA proxy + dual-review rate + `.gstack/e2e.json` receipt |

## Anti-Bloat Constraints

*Hard rules (current through v3.12.0). Stable anchor — linked from CLAUDE.md.*
***Cite rules by their kebab-case NAME*** *(renumber-proof — numbers below are layout,
not identity; a "rule N" citation anywhere is drift).*

1. **`no-new-skills`** — no new skills for integration purposes; modify existing skills only.
2. **`skill-line-cap`** — `SKILL.md ≤ 400` lines per skill; **root `CLAUDE.md ≤ 60` lines**;
   **per-skill `description:` ≤ 220 bytes**, **aggregate passive frontmatter across all 11
   skills ≤ 2,400 bytes**, and **`rules/AGENTS.md ≤ 3,500 bytes`** (v3.12.0: Antigravity
   ignores `disable-model-invocation: true` and injects all skill descriptions every turn;
   evidence: ETH Zurich arXiv 2602.11988, HumanLayer <60). Enforced in `tests/test-skills.sh`.
3. **`glob-over-exact-path`** — glob for every gstack bridge; gstack reorganizes
   frequently (~daily releases).
4. **`loose-version-match`** — probe artifact presence (and `gstack_has_skill()` for
   Core-10 vs opt-in packs), not version strings.
5. **`read-only-bridge`** — never write to `~/.gstack/` (or `$GSTACK_HOME`), `.gstack/`,
   or `~/.gstack-brain-worktree/` (memory worktree; env `GSTACK_BRAIN_WORKTREE`) —
   read-only, always.
6. **`lightweight-drift-check`** — on every `/gstack-sync --status`; deep contract
   review still quarterly (`--contract-check`).
7. **`capability-floor`** — `min_supported` tracks gstack's major capability milestones,
   not minor versions. Current floor: **v1.46.0.0** (eval-first floor + on-demand content
   loading; matches `integration.json`).
8. **`two-layer-model`** — two-layer enforcement, never collapse:
   - gstack writes **observations** (`learnings-log`, `timeline-log`, `review-log`,
     `eureka`, `retro`, `builder-profile` via `gbrain put`)
   - oh-my-agents writes **mechanical enforcement** (TASTE rules, hook patterns)
   - Bridge is one-direction: observation → enforcement, via `/encode-mistake --from-gbrain`
   - **"taste" naming hazard**: gstack's `gstack-taste-update` learns *soft, decaying*
     design preferences (the observation layer); the harness `TASTE-NNN` rule is a
     *permanent, human-gated, mechanical* guardrail (the enforcement layer). Same word,
     opposite half-life. The collision *reinforces* the two-layer model when named
     precisely — gstack-taste is a candidate **feed** for a harness TASTE-NNN rule —
     but the two must never be equated in logs, prompts, or prose.
9. **`success-silence`** — Osmani principle for review output: *success silence, failure
   verbosity*. Passing checks collapse to one line; failures stay verbose.
10. **`survives-next-release`** — every integration rule must answer: *"Will this still
    hold after gstack's next release?"* If no — replace with capability detection.
11. **`transient-dual-value`** — bridge dual-value is TRANSIENT, not permanent: a gstack rename is probed at both
    the legacy and current paths *only until* `min_supported` clears the rename floor, then
    the legacy path is dropped (see `legacy-sunset`). Both absent ⇒ graceful degrade.
    **Corrected v3.10.0:** the v3.6.0 sunset dropped the WRONG side — gstack's memory
    worktree is `~/.gstack-brain-worktree`; `gstack-artifacts-worktree` never existed at
    v1.79. Single-path probes only, via `gbrain_detect()`; the dead name is CI-grepped.
    **FIRED v3.11.0:** the `in_progress` plan-reader tolerance (ACTIVE = `in-progress` +
    `done` only; the enum GUIDE keeps a misspelling loud at authoring time).
12. **`milestone-floor`** — `min_supported` bumps at major capability surfaces
    (e.g. Memory Ingest v1 = v1.26; eval-first = v1.46), not at minor releases.
13. **`no-orchestration`** — `/lifecycle` is router + reporter, never executor.
    Workflow orchestration belongs to gstack; if any skill in this plugin starts
    *implementing* a phase rather than *invoking* it, that logic is removed. Push nudges
    in hooks NAME the next skill, never invoke it.
14. **`human-gated-encoding`** — no auto-generated rules (ETH Zurich 2026):
    `/encode-mistake` candidates surfaced from gbrain are always human-gated.
    Auto-writing TASTE-NNN entries is forbidden.
15. **`capability-oracle`** — ORDERED succession (v3.9): local `<gstack_path>/VERSION`
    first, `llms.txt` via glob + `packs/skill-packs.json`, generated skill index, raw
    VERSION+CHANGELOG fetch from GitHub LAST (network; the quarterly check must not
    acquire a hard network dependency). Hand-maintained command names in
    `integration.json.composition` are **capability bindings, not pins**;
    `/gstack-sync --contract-check` reconciles them against the oracle.
16. **`legacy-sunset`** — sunset legacy dual-value paths on schedule (v3.5; FIRED v3.6.0) —
    in v3.6.0 `min_supported` rose to **1.46**, so every `*_legacy` bridge was DROPPED and
    `*_current` keys renamed to plain names. `legacy_sunset` reads `FIRED@1.46.0.0`.
17. **`single-workflow`** — workflows ≤ 1, read-only, audit-only (NEW v3.6) — native
    Dynamic Workflows REINFORCE "never orchestrate" for the *delivery lifecycle* and open
    exactly ONE narrow exception: oh-my-agents MAY ship **at most one** plugin-root
    `workflows/*.js` that fans out its OWN read-only audit skills at repo scale and
    **terminates in a decision signal**. It may NEVER advance a delivery phase, mutate
    source, commit, open a PR, or call a gstack lifecycle skill (`/gstack-ship`,
    `/land-and-deploy`, `/canary`).
    - **Bright-line test (council canon):** does the artifact end in a **SIGNAL** or a
      **DEPLOYED ARTIFACT**? Signal = ours, allowed. Artifact = gstack's, forbidden.
    - **Distribution vs capability:** a saved workflow is a *distribution* primitive, not a
      *capability* primitive.
    - **Structural read-only, mechanically:** every audit/verify `agent()` uses
      `agentType:'Explore'`, which cannot Write/Edit/NotebookEdit.
    - **Accountable-writer principle (v3.7.0):** the workflow RETURNS a
      `review-latest.json`-shaped decision; it does NOT relay-write the signal. The
      accountable invoker persists it via the recipe in `docs/SIGNALS.md`.
    - **Status: ONE shipped — `workflows/harness-audit.js` (v3.7.0; moved to plugin root
      in v3.11.0).** Use it for governance/release audits in Claude Code; use `/harness-review`
      (with Antigravity `research` subagent) for PR/hotfix validation.
    - **Corollary:** `/lifecycle` is NEVER reimplemented as a workflow.
    - **Distribution (VERIFIED v3.11.0):** plugins ship workflows from plugin-root
      `workflows/`; CI asserts `.claude/workflows/` stays absent.
18. **`hook-latency-budget`** — hook `timeout` is in **SECONDS** (default 600). Every
    timeout in root `hooks.json` and `.claude-plugin/hooks.json` MUST be ≤ its event's
    ceiling in `.claude/integration.json` (`PreToolUse_s: 10`, `PostToolUse_s: 5`,
    `PreInvocation_s: 5`, `PostInvocation_s: 10`, `Stop_s: 8`, `SessionStart_s: 5`) and ≤ 60
    (CI-asserted dynamically from `.claude/integration.json`). In Antigravity, root
    `hooks.json` coalesces the three edit checks into ONE `PreToolUse` handler and uses a
    zero-Python `PreInvocation` fast-path. Blocking gates carry no `git`/`find` and finish
    a 100 KB input in `< 2 s` (CI-asserted).
19. **`declared-artifact`** — every `.claude/metrics/*` / `.claude/signals/*` basename a
    hook or skill writes must appear in this file's bridge table or in
    `.claude/integration.json` `bridges` (or in the test's `WRITE_ONLY_BY_DESIGN` list with a
    reason). CI fails otherwise.
20. **`ablate-per-model`** — every hook and rule names the model/platform failure it
    compensates for; at each major model bump, remove ONE component at a time and measure
    (Anthropic: "every component in a harness encodes an assumption about what the model
    can't do … those assumptions go stale").

    **Hook retirement ledger (6 active hooks, audited v3.12.0):**

    | Hook | Model / Platform Failure Compensated | Retirement Trigger |
    |------|--------------------------------------|--------------------|
    | `arch-check.sh` | Cross-layer imports escaping prose rules | 2 consecutive quarters with 0 real blocks across projects |
    | `safety-check.sh` | Hardcoded API keys / tokens written to source | Platform-native edit-time secret scanner ships enabled by default |
    | `bash-safety-check.sh` | Credential leaks / unsafe pipes in shell commands | Platform-native command secret guard covers env/curl/echo leaks |
    | `plan-validation-check.sh` | Malformed exec-plan status/schema & forgotten verify | Native structured plan schema enforcement in host CLI |
    | `session-metrics.sh` | No per-edit architectural layer breakdown in OTel | Native OTel emits custom repo-layer attribute per edit |
    | `doc-drift-check.sh` | Stale gate handoff across turns/sessions & doc drift | Native host surfaces signal gate ladder on SessionStart + turn-end |

    **Recorded retirements:** context-reset shift-handoff (`session-observer`, v3.10.0),
    heavy self-verify (v3.10.0), **self-verify-check (v3.11.0, Fable 5.1)** (re-add trigger:
    syntax-class first-pass RED rising in `verify.jsonl` `failures[]`, backed by an `evals/`
    case + `claude plugin eval --ablation with-without` delta), and **v3.12.0**: dead
    gstack `/cso` & `/investigate` bindings, `investigations.jsonl` (`--from-investigation`),
    `confusion.jsonl`, `doc-drift-check.sh` Check 5 ("Modified file X referenced in active
    plan Y"), and dead no-op Antigravity `Stop` hook spawn.
    Evidence instruments (never dependencies): `/skill-doctor` (per-skill token cost and
    invocation frequency — the skill-retirement gauge) and `claude plugin eval`
    (hook/behaviour ablation).

## Foundational Principles

1. **Read-only bridge** — oh-my-agents reads gstack artifacts but never writes to gstack paths
2. **Graceful degradation** — all features work when either plugin is absent
3. **No duplicate data** — reference original files, don't copy metrics
4. **Conversation + artifacts** — within a session, context flows naturally;
   across sessions, structured artifacts provide continuity
5. **Rippable integration** — if either plugin updates, the bridge adapts; no tight coupling
6. **Composition over duplication** — defer to gstack when gstack already covers the concern
7. **Capability detection over version pinning** — probe artifact surface, not version numbers
8. **Worktree awareness** — never operate across `.gstack-worktrees/` siblings

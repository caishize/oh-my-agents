# oh-my-agents `v3.12.0`

Lean **Antigravity CLI** (`agy` `1.4.12` verified) and **Claude Code** plugin implementing
**Harness Engineering** — the discipline of designing environments, constraints, and
feedback loops that make AI coding agents work reliably at scale. **Composition-based**
integration with [gstack](https://github.com/garrytan/gstack.git) (v1.46+ floor, v1.111.0.0
current — Core-10 + opt-in packs, source-verified) for full-lifecycle coverage (structural
PR review, `/qa` + `.gstack/e2e.json`, opt-in `/codex` and `/design-review` delegated to
gstack; GBrain memory + always-on `timeline.jsonl` consumed read-only; gstack's
content-addressed review verdicts **reconciled** read-only via `bin/gstack-review-read`;
architecture, entropy, legibility, and the **decision-signal Gate API** owned by
oh-my-agents).

**Differentiation anchor**: with Managed Agents, the OpenAI Agents SDK, native **Agent
Teams**, and native **Dynamic Workflows** all commoditizing generic orchestration, this
plugin doubles down on what is *irreplaceable* — repo-local mechanical constraints (hooks
+ arch-guard + TASTE rules) and a **versioned decision-signal Gate API**
([docs/SIGNALS.md](docs/SIGNALS.md)) that every executor gates on. We **never** orchestrate
delivery; gstack does that. `/lifecycle` NAMES the next skill, never invokes it.

> **11 skills · 6 hooks · 0 agents · 1 audit workflow** — minimal passive context-window footprint (≤2.4 KB frontmatter across all 11 skills); a Gate API, not an orchestrator.

## The Four Pillars

| Pillar | What It Means | This Plugin |
|--------|---------------|-------------|
| **Architecture as Guardrails** | Mechanical layer enforcement + Providers pattern | `arch-guard`, `encode-mistake`, hooks |
| **Documentation as System of Record** | Everything agents need lives in the repo | `harness-init`, `legibility-score`, `spec-to-task` |
| **Observability & Legibility** | Agents and humans can see what happened | `verify`, `harness-dashboard`, session metrics |
| **Entropy Management** | Continuous resistance to codebase degradation | `entropy-sweep`, `harness-review`, `encode-mistake` |

## Installation

### Antigravity CLI (`gemini` branch — tested on `agy 1.4.12`)

> **Important**: Always clone or check out the **`gemini`** branch when installing for Antigravity CLI so you do not accidentally install `main`.

```bash
# 1. Clone the gemini branch explicitly
git clone -b gemini https://github.com/caishize/oh-my-agents.git
cd oh-my-agents

# 2. Validate strict Antigravity plugin compatibility (0 errors, 0 warnings)
agy plugin validate . --strict --json

# 3. Install into Antigravity CLI (~/.gemini/config/plugins/oh-my-agents)
agy plugin install .
agy plugin list --json

# Optional: pair with gstack Core-10 for Antigravity
# git clone https://github.com/garrytan/gstack.git ~/.gstack-src && ~/.gstack-src/setup --host agy

# Alternative: workspace-scoped plugin discovery
mkdir -p /path/to/your-project/.agents/plugins
cp -R . /path/to/your-project/.agents/plugins/oh-my-agents
```

### Claude Code

```bash
# Via plugin system
/plugin marketplace add caishize/oh-my-agents
/plugin install oh-my-agents

# Note: on Claude Code with built-in /verify, invoke /oh-my-agents:verify to run our Gate API verifier.

# Manual
git clone https://github.com/caishize/oh-my-agents.git ~/.claude/skills/oh-my-agents
```

### Compatibility Verification

```bash
bash tests/test-hooks.sh
bash tests/test-skills.sh
bash tests/test-antigravity.sh
node --check workflows/harness-audit.js
agy plugin validate . --strict --json
```

### Antigravity CLI Runtime Contract & Limitations (`agy 1.4.12`)

- **Slash Skills**: Invoked directly as `/<skill-name>` (e.g., `/harness-init`, `/verify`, `/harness-review`, `/lifecycle`), not automatically namespaced as `/oh-my-agents:<skill-name>`. All 11 skill descriptions stay ≤220 B each (≤2.4 KB aggregate, CI-enforced) because Antigravity injects all skill descriptions passively every turn.
- **Plugin Root `hooks.json` & Fast-Paths**: Antigravity CLI loads plugin hooks strictly from root [`hooks.json`](hooks.json) using `${PLUGIN_ROOT}`. [`hooks/antigravity-adapter.py`](hooks/antigravity-adapter.py) coalesces the three edit checks (`arch-check`, `safety-check`, `plan-validation-check`) into **one** `PreToolUse` process (fast-skipping `plan-validation-check` for non-plan files), bridges native CLI tools (`write_file`, `edit_file`, `run_command`) plus documented variants, and uses a **zero-Python POSIX fast-path** on `PreInvocation` when no advisory is queued.
- **Fail-Closed & Redacted PreToolUse**: Malformed payloads, oversized inputs (`> 8 MiB`), paths outside `workspacePaths`, or ambiguous execution-plan edits fail closed (`{"decision": "deny", ...}`). Matched secret literals from `safety-check.sh` / `bash-safety-check.sh` are stripped from `reason` and never echoed. Never emits `auto_approve` or `permissionOverrides`.
- **SessionStart, PreInvocation & PostInvocation (no dead `Stop`)**: `SessionStart` and `PreInvocation` inject advisory/gate context via `injectSteps.systemMessage` (replacing deprecated `ephemeralMessage`, and omitting `metadata` for `agy 1.4.12` `ScrubInternalFields` safety). Turn-end gate/drift/3-RED summaries render via `PostInvocation` `systemMessage` (never forcing turn continuation); the dead no-op `Stop` registration is dropped from root `hooks.json`. Spawned gstack subagents (`GSTACK_SESSION_KIND=spawned`) short-circuit advisory/turn-end hooks to `{}` while keeping `PreToolUse` blocking gates enforced.
- **Rules**: Shipped in [`rules/AGENTS.md`](rules/AGENTS.md) (≤3.5 KB, CI-enforced) with `trigger: always_on` YAML frontmatter.
- **Governance Audit (`harness-audit`)**: [`workflows/harness-audit.js`](workflows/harness-audit.js) is a Claude Code Dynamic Workflow and is **not** loaded as a native Antigravity CLI slash workflow. In Antigravity CLI, run `/harness-review` (uses read-only `research` subagent for blind static review; delegates live UI verification to `browser` subagent / gstack `/qa`) and persist verdicts only via the accountable-writer recipe in [`docs/SIGNALS.md`](docs/SIGNALS.md).

## Quick Start

```
/harness-init --quick     # All-in-one: init + score + arch-guard
/gstack-sync --setup      # Configure gstack integration (if installed)
```

## Skills

| Skill | Pillar | Purpose |
|-------|--------|---------|
| `/harness-init` | All | Initialize harness: CLAUDE.md, docs/, bootstrap, config |
| `/legibility-score` | All | 10-metric Agent Legibility Score (0-30) |
| `/spec-to-task` | Documentation | Convert specs to layer-aware, behavior-first execution plans (`kind`) |
| `/verify` | Architecture | Build + test + lint + arch check → decision signal + typed `failures[]`; confirms `done` for tasks whose acceptance ran green |
| `/encode-mistake` | Entropy | Mistakes or taste → permanent guardrails (TASTE-NNN) |
| `/arch-guard` | Architecture | Set up layer enforcement + Providers pattern |
| `/entropy-sweep` | Entropy | Scan for slop, drift, violations, dead code |
| `/harness-review` | Entropy | Strictly static four-pillar review by a separate `research`/`Explore` judge, decision computed from typed `findings[]`; reconciles read-only with gstack `bin/gstack-review-read`, `.gstack/e2e.json`, opt-in `/codex` & `/design-review` |
| `/harness-dashboard` | Observability | Layer balance, velocity, entropy/legibility trends, DORA-proxy + `.gstack/e2e.json` + `--query` deep-dives (every row names a file source) |
| `/gstack-sync` | Integration | Detect gstack across hosts (`--host agy`/`gemini`/Claude), Core-10 vs opt-in pack status, lightweight drift check on `--status`, `--contract-check` for quarterly deep audit |
| `/lifecycle` | Integration | Pack-aware lifecycle **router** — detects state, reads decision signals, NAMES the next phase + remediation skill (never invokes); worktree-aware |

## Agents

None (since v3.10.0). `session-observer-agent` was retired under its own binding
consume-or-cut (zero mechanical triggers, zero readers of its memory): shift-handoff is
the decision signals plus the **SessionStart** hook injecting gate state + active plan into
the model's context at session open. `doc-gardening-agent` was retired in v3.6.0 (covered
by `doc-drift-check` + `/entropy-sweep`). Where a fresh-context, read-only judge is needed,
the built-in `research` (Antigravity) / `Explore` (Claude Code) subagent is used — no agent
file of ours to maintain.

## Hooks

**Canonical list: [`hooks.json`](hooks.json) (Antigravity) & [`.claude-plugin/hooks.json`](.claude-plugin/hooks.json) (Claude Code)** (6 scripts). One
line each: `arch-check` (blocks layer violations) · `safety-check` (blocks secrets) ·
`plan-validation-check` (exec-plan GUIDE + status-enum + commit-aware completion nudge) ·
`bash-safety-check` (blocks credential leaks) · `session-metrics` (per-edit layer ledger,
Edit|Write) · `doc-drift-check` (**SessionStart**: the gate ladder + active plan injected
into the model's context — also after resume/compact/fork; **Claude `Stop` / Antigravity
`PostInvocation`**: the same ladder for the human, doc drift, typed 3-RED non-convergence
sensor). `self-verify-check` was retired in v3.11.0 (rule `ablate-per-model`, with a
6-row hook retirement ledger in `docs/INTEGRATION.md`).

**Gate ladder + channels (v3.12.0)** — ONE mapping, two renderings: typed 3-RED
non-convergence (both `SessionStart` and `Stop`/`PostInvocation`) → fresh `verify RED` →
stale `verify` WARN → `composition-skipped` → **APPROVE = the pre-ship check** (`verify
GREEN` + `review APPROVE` at HEAD on a clean tree ⇒ `SHIP GATE: pass — next: gstack
/gstack-ship`; APPROVE alone never names `/gstack-ship`) → `REQUEST_CHANGES` (first ≤2
`fingerprint (fix)` pairs) → hard `NEEDS_HUMAN` → fresh `verify YELLOW` → fresh `verify
GREEN` (supersedes any older stale review) → stale `review` WARN → active plan changed
since last verify. Advisory hooks emit ONE JSON envelope via `emit_advisory`; Antigravity
translates to `injectSteps.systemMessage` (`SessionStart`/`PreInvocation`) and
`systemMessage` (`PostInvocation`, no `metadata`). Invariants: zero bytes when silent,
≤400 chars, silent inside `GSTACK_SESSION_KIND=spawned`, never `permissionDecision`. Hook
`timeout` is in **seconds** (rule `hook-latency-budget`, dynamically verified against
`.claude/integration.json`).

**Addressing (v3.9.1)** — every hook resolves the project root through
`get_project_dir()` in [`hooks/lib/common.sh`](hooks/lib/common.sh), in one fixed order:
`$CLAUDE_PROJECT_DIR` → git toplevel of the input's `.cwd` → a VCS/`.claude`/build-manifest
walk up from the edited file → **empty**. Never the raw `.cwd` (which is only "wherever the
last `cd` left the session") and never `$(pwd)`. On empty a hook says so and exits 0 — a
check that established nothing must not read as a check that passed. Creating
`.claude/metrics` follows from *knowing* the root: an existing ledger is always appended to,
a missing one is created only under an authoritative root, so the ledger cannot fork
per-directory. Skills that write into `.claude/` (signals, metrics) anchor on the same
lib's `harness_root()` for the same reason — a signal written to `backend/.claude/signals/`
is one no consumer looks for, and under the Gate API's default-deny rule that reads as
*absent*, not as *OK*.

## Dynamic Workflows

| Workflow | Purpose |
|----------|---------|
| `/oh-my-agents:harness-audit` | Read-only four-pillar **governance audit** — fan-out `Explore` agents (cannot write) + adversarial verification; **returns** a `review-latest.json`-shaped decision (the accountable invoker persists it — never a relay write). Use for release/quarterly audits in Claude Code (the A/B spike found 3× the recall of a single pass, zero overlap); use `/harness-review` for PR validation and in Antigravity CLI. Shipped from the plugin root `workflows/` (v3.11.0). |

Governed by anti-bloat rule **`single-workflow`** (≤1 workflow, read-only, audit-only, returns — never writes — the signal; SIGNAL-not-ARTIFACT bright line). See [docs/TEAM-DISCUSSION-2026-06-06.md](docs/TEAM-DISCUSSION-2026-06-06.md) (§ spike addendum) for the evidence.

## Workflow

### Full Lifecycle (with [gstack](https://github.com/garrytan/gstack))

```
/lifecycle next                   # Auto-guided, pack-aware (recommended)
# OR manually:
/office-hours → /autoplan → /spec-to-task → develop → /verify → /harness-review → /gstack-ship
```

### Daily (oh-my-agents only)

```
/spec-to-task <feature-spec>      # Behavior-first plan (feature|bugfix|refactor|chore)
# ... agent implements tasks ...
/verify                            # Structured pass/fail + typed failures[]
/harness-review                    # Blind static judge — Say No to Slop
```

### When Agents Make Mistakes

```
/encode-mistake "agent imported from wrong layer again"
# → permanent hook or lint rule (TASTE-NNN), documented in docs/LINTING.md

/encode-mistake --proactive "all API responses must use ResponseEnvelope<T>"
# → encode expert taste without waiting for a failure
```

### Weekly

```
/entropy-sweep                     # Codebase garbage collection
/harness-dashboard                 # Health overview
/harness-dashboard --query trends  # Deep-dive metric analysis
/skill-doctor                      # Platform gauge: per-skill token cost + use (retirement evidence)
```

## gstack Integration

oh-my-agents and gstack are complementary:
- **gstack** accelerates delivery: ideation → planning → review → QA → shipping → deployment → monitoring (v1.111.0.0 Core-10 default + opt-in packs; supports `--host agy` & `--host gemini`)
- **oh-my-agents** enforces quality: architecture → entropy → observability → documentation

Key handoffs (composition-based, read-only, glob-based; **single-path since the v3.6.0
legacy sunset** — cross-host symlink discovery + Core-10/opt-in pack detection via
`detect_gstack()` & `gstack_has_skill()`):
- Design docs from `/office-hours` and specs from `/spec` → `/spec-to-task` (auto-imported; skips duplicate interview)
- **Decision-signal Gate API (v3.6, versioned; v3.9 commit-freshness)** — full contract
  in [docs/SIGNALS.md](docs/SIGNALS.md). Both signals carry `schema_version` (+ optional
  `commit`/`wtree`); consumers default-deny anything missing/malformed/unknown-version/stale.
  Consumed by `/lifecycle`, **Dynamic Workflow stages**, and **Agent Teams**. The
  pre-`/gstack-ship` gate is an **our-side convention** (docs/SIGNALS.md pre-ship check) —
  re-verified against gstack v1.111.0.0: `/gstack-ship` reads zero of our signals (`ASSERTED`).
- **`/verify`** → `.claude/signals/verify-latest.json` (`GREEN | YELLOW | RED`) + `.claude/metrics/verify.jsonl` (`failures[]`); surfaces `.gstack/e2e.json` read-only.
- **`/harness-review`** → `.claude/signals/review-latest.json` (`APPROVE | REQUEST_CHANGES | NEEDS_HUMAN`) + `.claude/metrics/reviews.jsonl` (`findings[]`). Separate blind static judge (`research`/`Explore`) computes the decision from `findings[]`, reconciles read-only with gstack `bin/gstack-review-read` (fallback: `gstack-review-log`) + `.gstack/e2e.json`, and composes installed opt-in `/codex` or `/design-review`.
- **One freshness predicate — `signal_fresh` (v3.11+)** — `commit == HEAD` (plus clean tree
  at ADVANCE points) OR `wtree` matches `gstack_wtree_stamp()` (`bin/gstack-wtree` gated by
  `git check-ignore`).
- **Typed 3-RED non-convergence sensor (v3.12.0)** — three consecutive `RED` verify records
  sharing the same typed key `(.failures[0].id // .reason)` trigger a ≤220-char alert on
  both `SessionStart` and `Stop`/`PostInvocation` directing fresh-context root-cause
  isolation or `/encode-mistake` (never another `/verify`).
- **GBrain memory** → `/encode-mistake --from-gbrain [learning|eureka|retro|all]` — uses
  `gbrain` CLI when present, else `~/.gstack-brain-worktree/` (env `GSTACK_BRAIN_WORKTREE`),
  else `projects/<slug>/learnings.jsonl` — one detection (`gbrain_detect()`). Always
  **human-gated** (ETH Zurich 2026: auto-generated rules hurt).
- **gstack `timeline.jsonl` (always-on) + `.gstack/e2e.json` + `.gstack/{deploy,canary}-reports/*.md` →
  `/harness-dashboard`** — lifecycle coverage and DORA `[proxy]` rows from data that exists.
- **gstack `bin/gstack-verify-gate` ← our CLAUDE.md** — `/harness-init` exports
  `<!-- gstack:verify: <confirmed test cmd> -->` (ours→gstack; opt-in, `--trust`-gated on
  gstack's side).
- `/lifecycle` is a pack-aware **router** with Gate Failure Routing — names the exact
  remediation skill on every failed gate; never re-implements a phase.
- Worktree-aware: honors both `.gstack-worktrees/` and `~/conductor/workspaces/` (v1.11+).
- Lightweight contract drift check on every `/gstack-sync --status`, plus a mechanical
  `CONTRACT-CHECK OVERDUE` nudge when the recorded quarter is behind the clock.
- **Capability oracle (ordered succession, v3.9+)** — local `VERSION` → `llms.txt` +
  `packs/skill-packs.json` → skill index → raw CHANGELOG fetch (network last).
- `.claude/gstack-rendered/` is a **gstack-owned enclave** (v1.57.9+) — gitignored,
  excluded from entropy scans, never flagged.

See [docs/INTEGRATION.md](docs/INTEGRATION.md) for the full bridge manifest and council
records (`docs/TEAM-DISCUSSION-*.md`), including the latest
[docs/TEAM-DISCUSSION-2026-12-13.md](docs/TEAM-DISCUSSION-2026-12-13.md) (v3.12.0
Antigravity-first + gstack v1.111.0.0 Core-10 + passive context & latency optimization).

## Project Structure

```
plugin.json                        # Antigravity CLI plugin manifest (v3.12.0)
hooks.json                         # Antigravity CLI hook bindings (${PLUGIN_ROOT}, coalesced PreToolUse + zero-Python PreInvocation fast-path)
rules/AGENTS.md                    # Antigravity CLI plugin rule (trigger: always_on, ≤3.5 KB)
.claude-plugin/plugin.json         # Claude Code plugin manifest (v3.12.0)
.claude-plugin/hooks.json          # Claude Code hook event bindings
skills/                            # 11 user-invocable slash commands (passive frontmatter ≤2.4 KB total)
├── harness-init/                  # Init (progressive disclosure refs)
│   ├── SKILL.md
│   ├── arch-test-python.md        # Python test skeleton
│   └── arch-test-typescript.md    # TypeScript test skeleton
├── harness-review/
│   ├── SKILL.md
│   └── references/output-template.md  # On-demand report template
├── harness-dashboard/
│   ├── SKILL.md
│   └── DEEP-DIVE.md              # Query format reference
├── <other-skills>/SKILL.md        # One dir per skill
hooks/                             # 6 event-driven shell scripts + Antigravity adapter
├── antigravity-adapter.py         # Thin Antigravity CLI hook payload/response adapter
├── lib/common.sh                  # Shared utilities (PLUGIN_ROOT, detect_gstack, gstack_has_skill, gstack_wtree_stamp, gbrain_detect, emit_advisory, signal_fresh, append_history_record)
workflows/harness-audit.js         # 1 Claude Code Dynamic Workflow (rule `single-workflow`; in Antigravity use /harness-review)
.github/workflows/ci.yml           # Runs tests/*.sh, node --check, and strict plugin validation on [main, gemini]
docs/                              # Progressive disclosure references (SIGNALS.md = the Gate API)
templates/                         # Config templates
tests/                             # Plugin self-tests (test-hooks.sh, test-skills.sh, test-antigravity.sh)
```

## Configuration (`.claude/harness.json`)

| Field | Default | Description |
|-------|---------|-------------|
| `layers` | `["types","config","repo","service","runtime","ui"]` | Layer order |
| `layer_dirs` | `{...}` | Directory-to-layer mappings |
| `sibling_layers` | `[]` | Pairs that can import each other |
| `file_size_limit` | `300` | Max lines per source file |

## Key Principles

- **"Say No to Slop"** — never lower review standards
- **"Every agent mistake is an encoding opportunity"** — Mitchell Hashimoto
- **Progressive disclosure** — CLAUDE.md is the TOC, docs/ is the encyclopedia
- **Error messages are context** — must include WHAT, WHERE, HOW, REF

## References

- [OpenAI: Harness Engineering](https://openai.com/index/harness-engineering/)
- [Anthropic: Harness design for long-running application development](https://www.anthropic.com/engineering/harness-design-long-running-apps) — the Planner / Generator / Evaluator loop and "delete what the model obsoleted"
- [gstack](https://github.com/garrytan/gstack) — complementary workflow plugin
- [Martin Fowler: Harness Engineering](https://martinfowler.com/articles/exploring-gen-ai/harness-engineering.html)
- [ETH Zurich, arXiv 2602.11988](https://arxiv.org/abs/2602.11988) — LLM-generated context files: +20–23 % cost, ≤0 gain (why CLAUDE.md stays ≤60 lines and task-specific)
- [Claude Code docs: hooks](https://code.claude.com/docs/en/hooks) · [plugins](https://code.claude.com/docs/en/plugins-reference) · [workflows](https://code.claude.com/docs/en/workflows)

## License

MIT

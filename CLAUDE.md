# Oh-My-Agents — Harness Engineering Plugin (Antigravity CLI & Claude Code)

**v3.12.0** — Mechanical quality constraints + entropy management for AI-driven dev.
**Composition-based** integration with [gstack](https://github.com/garrytan/gstack.git)
(v1.46+ floor, **v1.111.0.0** Core-10 + opt-in packs, `--host agy` verified 2026-12-13); we own
*architecture / entropy / observability* and **never orchestrate delivery**. Coordination is native
(Antigravity `research`/`browser` subagents, Agent Teams, Dynamic Workflows); our durable anchor is
the read-only audit + versioned decision-signal **Gate API** ([docs/SIGNALS.md](docs/SIGNALS.md)).

## Differentiation anchor

| oh-my-agents owns | gstack owns (Core-10 + opt-in) | Don't reinvent |
|---|---|---|
| hooks, arch-guard, TASTE rules, entropy-sweep | `/office-hours` `/autoplan` `/gstack-ship` `/qa` `/review` | Managed Agents / Agents SDK runtime |
| verify + review **decision signals**, gate ladder, legibility | opt-in packs: `/codex` `/spec` `/digital-twin` `/design-review` `/retro` | native `/code-review` `/security-review` |
| two-layer model: observation → mechanical enforcement | observation layer (GBrain memory + `.gstack/e2e.json`) | auto-generated rules (ETH Zurich 2026) |

## Surface

11 user-invocable skills ([docs/WORKFLOW.md](docs/WORKFLOW.md)): `harness-init`, `legibility-score`,
`spec-to-task`, `verify` (Claude Code: `/oh-my-agents:verify`), `encode-mistake`, `arch-guard`,
`entropy-sweep`, `harness-review`, `harness-dashboard`, `gstack-sync`, `lifecycle` (`harness-init`
+ `gstack-sync` are human-typed: `disable-model-invocation`). 6 hooks (root `hooks.json` via
`hooks/antigravity-adapter.py` + `.claude-plugin/hooks.json`; coalesced PreToolUse, zero-Python
PreInvocation fast-path, `systemMessage` on PostInvocation/Stop, timeouts in SECONDS matching
`integration.json`). 0 agents. 1 Claude workflow (`workflows/harness-audit.js`). CI: `.github/workflows/ci.yml`.

## Workflow (TL;DR)

- One-time: `/harness-init --quick` + `/gstack-sync --setup` (gstack: `./setup --host agy`)
- Daily: `/lifecycle next` (router-only; NAMES installed skills via `gstack_has_skill`); gate ladder
  (SessionStart → model, PostInvocation/Stop → human) routes fresh signals (RED beats stale review)
- Mistake → guardrail: root-cause fix / `/qa` → `/encode-mistake --from-gbrain` (human-gated)
- Weekly: `/entropy-sweep` → `/harness-dashboard`; `/skill-doctor` before any retirement

Bridge manifest: [docs/INTEGRATION.md](docs/INTEGRATION.md) · Architecture: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
· Decision record: [docs/TEAM-DISCUSSION-2026-12-13.md](docs/TEAM-DISCUSSION-2026-12-13.md).

## gstack integration — what's wired (v1.111.0.0, verified 2026-12-13)

- **Discovery & Identity**: `detect_gstack()` probes `~/.gemini/antigravity-cli/skills`, `.agents/skills`,
  `~/.gemini/skills`, `.claude/{skills,plugins}` (symlinks + root validation); `gstack_has_skill`
  separates Core-10 from opt-in packs; slug = `owner-repo`; `$GSTACK_HOME` honored.
- **Gate API**: `/verify` + `/harness-review` write commit-stamped signals (+ `gstack_wtree_stamp`);
  `signal_fresh` = ONE predicate; APPROVE rung = pre-ship check (`next: gstack /gstack-ship`;
  `/gstack-ship` reads none of our signals — VERIFIED). Bilateral surface: `<!-- gstack:verify: cmd -->`.
- **Hand-offs**: `/spec` archive (`projects/<slug>/specs/*.md`) + Core-10 `/office-hours`/`/autoplan` →
  `/spec-to-task`; `failures[]`/`findings[]` → next turn; `bin/gstack-review-read` (read-only, `baseMergeOnly`)
  + `.gstack/e2e.json` (read-only advisory) reconciled without ever writing gstack paths.
- **Sensors**: `timeline.jsonl`, `.gstack/*-reports/*.md`, `.gstack/e2e.json`; `GSTACK_SESSION_KIND=spawned` silences us.

## Anti-bloat (hard rules — cite by kebab-case NAME, never by number)

`no-new-skills` · `skill-line-cap` (SKILL.md ≤ 400, root CLAUDE.md ≤ 60, passive frontmatter ≤ 2,400 B — CI) ·
`glob-over-exact-path` · `read-only-bridge` · `no-orchestration` · `human-gated-encoding` ·
`single-workflow` · `hook-latency-budget` (SSOT in `integration.json`) · `declared-artifact` · `ablate-per-model`.
Full list: [Anti-Bloat Constraints](docs/INTEGRATION.md#anti-bloat-constraints).

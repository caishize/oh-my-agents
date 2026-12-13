# Team Discussion — 2026-12-13 · Harness-Fusion Council v5 (→ v3.12.0, `gemini` branch)

**Topic:** Three months after v3.11.0 (2026-09-11), the ecosystem moved significantly on all
four fronts: **gstack** jumped v1.84.1.0 → **v1.111.0.0** (released 2026-12-12, with native
`--host agy` / `--host gemini` installs, Core-10 default packs + 52 opt-in pack skills,
`/ship` → `/gstack-ship`, empirical deletions of `/cso` and `/investigate` under
`docs/cut-skills.md`, `bin/gstack-review-read`, `/digital-twin` + `.gstack/e2e.json`, and
`docs/context-bill.md`), **Claude Code** shipped built-in `/ship` & `/verify` plus mature
Dynamic Workflows and Super-Agent attention-budget patterns, **Anthropic Labs**'s 3-agent
Planner/Generator/Evaluator lessons converged on v2 end-of-run skeptical evaluation + removing
obsolete scaffolding, and **Antigravity CLI** (`agy 1.4.12`) formalized plugin `PLUGIN_ROOT`,
deprecated `ephemeralMessage`, and documented `PreInvocation` per-model-call firing cadence.

**Mechanism:** Two-round open Dynamic Workflow council with 4 specialized read-only subagent
experts (**Antigravity Skill Expert**, **Harness Engineering Expert**, **Software R&D Efficiency
Expert**, **System R&D Architect**). Grounded on live GitHub API source verification of
`garrytan/gstack` v1.111.0.0, `/opt/antigravity/builtin/skills/agy-customizations/docs/`, and
every file on the `gemini` branch.
- **Round 1**: 25 independent file-verified proposals (`ASE-1..6`, `HEE-1..6`, `REE-1..6`, `SAR-1..7`).
- **Round 2**: Synthesized into 12 clusters (`C1`–`C12`) + 7 explicit design tensions; every
  expert cast `APPROVE / REVISE / KILL` votes (≥2 KILLs kills a cluster) and audited blind spots.
- **Result**: All 12 clusters approved (0 KILLs); all 7 tensions resolved cleanly; 8 blind spots
  caught and folded into implementation.

## Grounding facts verified on disk & source (2026-12-13)

1. **`detect_gstack()` was completely blind on Antigravity `--host agy`**: `hooks/lib/common.sh`
   only probed `.claude/{skills,plugins}` and missed `~/.gemini/antigravity-cli/skills/gstack`,
   `~/.gemini/skills/gstack`, and `.agents/skills`. Furthermore, `find -type d -name 'gstack*'`
   both missed symlinks created by `./setup` AND risked selecting prefixed skill dirs like
   `gstack-ship/` over the actual `gstack/` root in inode order.
2. **gstack v1.111.0.0 empirical ablations (`docs/cut-skills.md`)**:
   - `/cso` deleted 2026-11-25 (v1.104.0.0): plain security prompts beat `/cso` by +7.8 to +11.5pp.
   - `/investigate` deleted 2026-11-07: no clear gain, +43% cost.
   - `fix-it-test-first` bugfix rule dropped 2026-11-17; behavior-first contract testing adopted.
   - `/ship` renamed to `/gstack-ship` (v1.104.0.0) due to Claude Code's built-in `/ship` clash.
   - Default `./setup` installs **Core-10** only (~2,180 passive frontmatter tokens, −75% vs all
     62 skills); `/codex`, `/spec`, `/design-review`, `/devex-review`, `/digital-twin`, `/retro`,
     `/land-and-deploy`, `/canary`, `/document-release`, `/guard` are opt-in packs.
   - `/gstack-ship` still reads zero `.claude/signals/*` files (GitHub code search = 0 hits).
3. **Antigravity hook runtime & latency defects on disk**:
   - `hooks/antigravity-adapter.py` emitted deprecated `ephemeralMessage` in `PreInvocation`.
   - Root `hooks.json` spawned 3 separate Python processes per edit in `PreToolUse`, spawned
     Python on every single model call in `PreInvocation`, and spawned Python on `Stop` for a
     guaranteed `{}` no-op.
   - Timeouts in both `hooks.json` and `.claude-plugin/hooks.json` drifted above
     `.claude/integration.json`'s declared `hook_latency_budget`, masked by a hardcoded looser
     dict in `tests/test-hooks.sh`.
4. **Live gate-ladder precedence bug in `hooks/doc-drift-check.sh`**:
   - Stale `review-latest.json` was evaluated *before* fresh `verify RED` and fresh `verify GREEN`,
     misrouting agents to `/harness-review` on broken RED code or warning about stale reviews
     after a fresh GREEN verify.
   - The 3-RED termination sensor only ran on `Stop` (not `SessionStart`) and matched raw prose
     `.reason` instead of typed `(.failures[0].id // .reason)`.
   - Check 5 warned on every edit to a file listed in an active plan (pure execution noise).
5. **Passive context bill on Antigravity**: Antigravity injects all 11 skill descriptions
   regardless of `disable-model-invocation`. Our 11 descriptions totaled ~3.4 KB (~1,100 tokens).

## Council Decisions (`C1`–`C12` → v3.12.0)

| Cluster | Priority | Decision & Scope |
|---|---|---|
| `C1` | P0 | Cross-host `detect_gstack()` (Antigravity/Gemini/workspace `.agents`/Claude + symlinks + `VERSION`/`bin`/`llms.txt` root validation), `PLUGIN_ROOT` support in `common.sh`/adapter/snippets, unified `gstack_wtree_stamp()` helper |
| `C2` | P0 | Purge dead `/cso`, `/investigate`, `confusion.jsonl`, `--from-investigation`, `investigations.jsonl` (unanimous 4–0), fix `decisions.active.json` drift in `workflows/harness-audit.js` & `integration.json`, rename `/ship` → `/gstack-ship`, re-pin gstack `1.111.0.0` / `2026-Q4` |
| `C3` | P0 | Local-FS `gstack_has_skill()` helper (~12 lines) separating Core-10 from opt-in packs; recalibrate `composition-skipped` (never halt on uninstalled opt-in packs); whitelist read-only `bin/gstack-review-read` (`timeout 2`, `baseMergeOnly`, `rulingGap`) |
| `C4` | P0 | Coalesce `PreToolUse` edit hooks (3→1 Python spawn) + fast-skip `plan-validation-check.sh` on non-plan edits; migrate `ephemeralMessage` → `systemMessage` (no `metadata` for agy 1.4.12); zero-Python `PreInvocation` fast-path with stdin drain; shell `GSTACK_SESSION_KIND=spawned` short-circuit; drop dead `Stop` entry from root `hooks.json`; unify `hook_latency_budget` SSOT dynamically in `tests/test-hooks.sh` |
| `C5` | P1 | Fix gate-ladder precedence (3-RED → fresh RED → stale verify → composition-skipped → APPROVE → REQUEST_CHANGES with `fingerprint (fix)` → NEEDS_HUMAN → YELLOW → fresh GREEN → stale review → plan); run typed 3-RED sensor on `SessionStart` + `Stop` (≤220 chars); delete noisy Check 5; check `commit == HEAD` in `plan-validation-check.sh` Section 3 (git fallback to mtime) |
| `C6` | P1 | Passive context-bill diet: all 11 skill descriptions ≤220 B (aggregate ~1.65 KB, ≤2,400 B CI cap, −52% passive overhead), `rules/AGENTS.md` ≤3.5 KB, `CLAUDE.md` ≤60 lines; keep `disable-model-invocation: true` at 2 (`harness-init`, `gstack-sync`) so natural queries & `--quick` chaining work; add missing `write_file, edit_file` to 5 edit skills |
| `C7` | P1 | Progressive disclosure: `harness-review/SKILL.md` 391L → ~195L (static template extracted to `references/output-template.md`); `spec-to-task/SKILL.md` 348L → ~170L |
| `C8` | P1 | Read-only `.gstack/e2e.json` bridge (`gstack_e2e_receipt`) surfaced as advisory context in `/verify`, `/harness-review`, `/harness-dashboard` (`schema_version` stays `1`, never folded into verify `decision`); keep `/harness-review` strictly static (`research` blind judge + hint Core-10 `/qa` or Antigravity `browser`) |
| `C9` | P1 | Behavior-first contracts: optional `kind: feature\|bugfix\|refactor\|chore` in `templates/execution-plan.json` & `plan-validation-check.sh` (mandatory `failing_tests` only for `feature` code layers); replace coverage boilerplate in `docs/TESTING.md`; skip duplicate scoping interview on Core-10 `/office-hours` + `/autoplan` design docs |
| `C10` | P1 | Option A (unanimous 4–0): keep `/verify` on `gemini` branch (zero breaking churn on Antigravity; document `/oh-my-agents:verify` for Claude Code) |
| `C11` | P1 | CI hardening: negative greps (`/cso`, `/investigate`, `confusion`, `investigations.jsonl`, bare `gstack /ship`, `ephemeralMessage`, stale `hooks/hooks.json`), dual-manifest version parity, cross-host `detect_gstack` / `gstack_has_skill` / `gstack_wtree_stamp` tests, `<2s` coalesced adapter latency benchmark, 6-row `ablate-per-model` hook retirement table in `docs/INTEGRATION.md` |
| `C12` | P1 | Sync manifests, `CLAUDE.md`, `README.md`, `rules/AGENTS.md`, `docs/{SIGNALS,INTEGRATION,WORKFLOW,ARCHITECTURE,TESTING}.md` to v3.12.0 + gstack v1.111.0.0 + `agy 1.4.12` |

## Do-NOT-Do (confirmed by council)

- Do NOT add a 12th skill, custom `agents/` files, or replacement wrappers for deleted `/cso` or `/investigate`.
- Do NOT bump Gate API `schema_version` to `2` or mirror `.gstack/e2e.json` into `.claude/signals/`.
- Do NOT run live browser/dev-server execution inside static blind `/harness-review`.
- Do NOT emit `systemMessage.metadata` on Antigravity until `agy` fixes `ScrubInternalFields`.
- Do NOT omit fallback roots from skill `run_command` snippets (`PLUGIN_ROOT` is guaranteed for hooks/MCP, not interactive shell commands).
- Do NOT disable model invocation on `legibility-score`, `arch-guard`, or `harness-dashboard`.

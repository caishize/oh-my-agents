---
name: harness-review
description: "Four-pillar review by a separate research/Explore judge; computes decision signal, reconciles gstack read-only. Aliases: harness审查, 四支柱审查"
user-invocable: true
argument-hint: "[PR-number or file-path] [--plan <plan-id>] [--no-gstack] [--no-codex] [--ux]"
allowed-tools: Read, Glob, Grep, Bash, view_file, find_by_name, grep_search, run_command, invoke_subagent
---

# Harness Review

Four-pillar per-PR / pre-ship code review:
1. **Architecture as Guardrails** — layers, Providers, mechanical enforcement
2. **Documentation as System of Record** — CLAUDE.md, docs/, nested CLAUDE.md
3. **Observability & Legibility** — actionable errors, clear state
4. **Entropy Management** — Say No to Slop (bad patterns multiply across every future agent PR)

**Scope vs related skills**: `/harness-review` is the **per-PR / pre-ship** gate writing
`review-latest.json`; `/entropy-sweep` is weekly GC; `/harness-audit` is release governance.
Canonical moments table: [docs/ARCHITECTURE.md](../../docs/ARCHITECTURE.md#three-reviewaudit-moments).

## Task

Review current changes (staged/unstaged diff, or PR via `$ARGUMENTS`).

### Blind evaluation protocol (SEPARATE skeptical judge; MANDATORY)

Reviews 1–5 ALWAYS run in a fresh read-only subagent: Antigravity's native `research` subagent
via `invoke_subagent` (or Claude Code's built-in `Explore` subagent — no agent file of ours).
Hand it ONLY: the `git diff` text, the plan's acceptance criteria, the `docs/LINTING.md` rubric,
and the FRESH `verify-latest.json` + last `verify.jsonl` `failures[]` (tests already ran — the
judge stays static and never re-runs code). It returns `findings[]` in the Review 8 shape plus
optional per-finding `needs_human: arch-ambiguity|judgment-slop`. Never hand it this session's
reasoning or self-assessment (Anthropic harness-design 2026-03: separating generator from
skeptical evaluator is the core lever). In-session code may only APPEND gstack-sourced findings
(Review 7) — never add, drop, or re-grade the judge's findings. On Antigravity CLI, multi-pillar
governance audits fan out read-only `research` subagents across the 6 dimensions in
`workflows/harness-audit.js`.

### Review 1: Say No to Slop

Priority #1. Classify findings against the **canonical slop taxonomy** in
[docs/LINTING.md](../../docs/LINTING.md#slop-taxonomy-canonical) — duplicate logic · pattern
inconsistency · copy-paste artifacts · over-engineering · inconsistent naming · security slop ·
missing taste. Note the **agent replication risk** for every slop finding.

### Review 2: Risk & Safety (P0)

Plain security lens inside the blind judge (gstack empirically deleted its standalone security
wrapper in v1.104.0.0 after plain security prompts outperformed it +7.8 to +11.5pp):
- **Secrets in diff** — API keys, tokens, connection strings, `.env`, hardcoded passwords
- **Auth/authz & trust boundaries** — missing permission checks, tenant isolation, SSRF/path traversal
- **Injection & unsafe patterns** — SQL/command injection, `eval()`, unsafe deserialization, XSS
- **New external dependencies** — flag unaudited/unmaintained packages for human review

Tag security findings `[SECURITY]`. Delegate deep multi-pass security sweeps to gstack Core-10
`/review` (security specialist) or native `/security-review` when available; never duplicate them.

### Review 3: Architectural Compliance

1. **Layer violations** — imports respect `Types -> Config -> Repo -> Service -> Runtime -> UI`
2. **Provider bypass** — direct auth/telemetry/feature-flag access instead of Providers (skip when `providers_path` is null in `.claude/harness.json`)
3. **Module boundaries** — no internal detail leaks; justified cross-module dependencies
4. **Direct instantiation** — flag `new XService()` in routes/controllers as P1

### Review 4: Execution Plan Alignment

If `docs/exec-plans/active/` exists, check plan consistency, scope creep, and unplanned work.
If absent and changes are non-trivial, note the gap and suggest `/spec-to-task`.

### Review 5: Harness Impact

1. **Docs & nested CLAUDE.md** — root/module doc drift; new 5+ file module needs nested CLAUDE.md
2. **Enforcement** — unjustified `eslint-disable`/`noqa`/`nolint`; missing TASTE rules (`/encode-mistake --proactive`)
3. **Behavior-first tests** — new paths covered by contract/invariant tests; structural tests pass
4. **Context quality** — non-obvious decisions explain "why"; error messages include remediation

### Review 6: Generic Code Quality — DELEGATED

Logic errors, N+1s, race conditions, and maintainability belong to gstack Core-10 `/review`
and native `/code-review` (the user invokes `/code-review` by that name — its `/review` alias
collides with gstack's). Read their output; do not re-run them. Severity ladder: **P0** blocks
merge · **P1** should fix · **P2** consider.

### Review 7: gstack Composition & Read-Only Reconciliation (Core-10 + opt-in packs)

Unless `--no-gstack` is passed, probe gstack and installed packs via `gstack_detect` + `gstack_has_skill`:

```bash
_t=$(git rev-parse --show-toplevel 2>/dev/null || echo ""); _r=""; for _p in "${PLUGIN_ROOT:-}" "${CLAUDE_PLUGIN_ROOT:-}" "${AGY_PLUGIN_ROOT:-}" "$_t" "${_t:+$_t/.agents/plugins/oh-my-agents}" . .agents/plugins/oh-my-agents .. ../.agents/plugins/oh-my-agents "${HOME:+$HOME/.gemini/config/plugins/oh-my-agents}" "${HOME:+$HOME/.gemini/antigravity-cli/config/plugins/oh-my-agents}"; do [ -n "$_p" ] && [ "$_p" != "/" ] && [ -f "$_p/hooks/lib/common.sh" ] && { _r="$_p"; break; }; done; [ -n "$_r" ] && source "$_r/hooks/lib/common.sh" || { echo "ERROR: oh-my-agents common.sh not found" >&2; exit 1; }
ROOT=$(harness_root) || exit 1
gstack_detect || true
HAS_REVIEW=$(gstack_has_skill review && echo yes || echo no)
HAS_CODEX=$(gstack_has_skill codex && echo yes || echo no)
HAS_DESIGN=$(gstack_has_skill design-review && echo yes || echo no)
HAS_QA=$(gstack_has_skill qa && echo yes || echo no)
UI_TOUCHED=$(git -C "$ROOT" diff --name-only 2>/dev/null | grep -Eic '\.(tsx|jsx|vue|svelte|css|html)$' || true)
E2E_RECEIPT=$([ -f "$ROOT/.gstack/e2e.json" ] && echo present || echo absent)
echo "GSTACK=${GSTACK_PATH:-none} review=$HAS_REVIEW codex=$HAS_CODEX design=$HAS_DESIGN qa=$HAS_QA ui=$UI_TOUCHED e2e=$E2E_RECEIPT"
```

**Composition matrix (pack-aware — never nudge or halt on uninstalled opt-in packs):**

| Skill | Pack | When to delegate | Tag | Skip flag |
|---|---|---|---|---|
| `/review` | Core-10 | structural & security specialist review | `[STRUCTURAL]` | `--no-gstack` |
| `/codex` | opt-in (`dev-tools`) | cross-model adversarial review (only if `HAS_CODEX=yes`) | `[CROSS-MODEL]` | `--no-codex` |
| `/design-review` | opt-in (`design`) | UI quality when `UI_TOUCHED>0` and `HAS_DESIGN=yes` | `[UX]` | omit `--ux` |

Cross-validated findings (flagged by ≥2 systems) escalate one severity level and get `[BOTH+]`.
If `UI_TOUCHED > 0` and `E2E_RECEIPT=absent`, surface a read-only hint to run Core-10 `/qa` (if
installed) or Antigravity's `browser` subagent — keep `/harness-review` itself strictly static.
If `$ROOT/.gstack/e2e.json` is present, read its status/receipt summary as advisory context only.

**gstack verdict reconciliation (READ-ONLY — prefer `bin/gstack-review-read`, fallback `*-reviews.jsonl`)**:

```bash
GD="$GSTACK_PROJECTS"
GSTACK_VERDICT_CURRENCY="unknown"
GSTACK_REVIEW_STATUS=""
LAST_REVIEW=""
if [ -n "${GSTACK_PATH:-}" ] && [ -x "$GSTACK_PATH/bin/gstack-review-read" ]; then
  RR_OUT=$(cd "$ROOT" && timeout 2 "$GSTACK_PATH/bin/gstack-review-read" 2>/dev/null || echo "")
  LAST_REVIEW=$(printf '%s\n' "$RR_OUT" | sed '/^---/,$d' | tail -1)
fi
[ -z "$LAST_REVIEW" ] && LAST_REVIEW=$(ls -t "$GD"/*-reviews.jsonl 2>/dev/null | head -1 | xargs -I{} tail -1 {} 2>/dev/null || echo "")
GSTACK_REVIEW_STATUS=$(printf '%s' "$LAST_REVIEW" | python3 -c "
import sys, json, re
raw = sys.stdin.read().strip()
if not raw: print(''); raise SystemExit
try:
    d = json.loads(raw)
    fresh = str(d.get('review_freshness', '')).upper()
    if fresh and fresh != 'CURRENT':
        print('verdict-stale (' + fresh.lower() + ')')
    else:
        print(d.get('status', 'verdict-unparsed'))
except Exception:
    m = re.search(r'\b(clean|issues_found)\b', raw)
    print(m.group(1) if m else 'verdict-unparsed')
" 2>/dev/null || echo "verdict-unparsed")
if printf '%s' "$GSTACK_REVIEW_STATUS" | grep -q '^verdict-stale'; then
  GSTACK_VERDICT_CURRENCY="stale"
elif [ -n "$LAST_REVIEW" ] && printf '%s' "$LAST_REVIEW" | grep -q '"review_freshness"'; then
  GSTACK_VERDICT_CURRENCY="current"
elif [ -n "${GSTACK_PATH:-}" ] && [ -x "$GSTACK_PATH/bin/gstack-wtree" ]; then
  LIVE_WTREE=$(cd "$ROOT" && timeout 2 "$GSTACK_PATH/bin/gstack-wtree" 2>/dev/null || echo "")
  REC_WTREE=$(printf '%s' "$LAST_REVIEW" | python3 -c "import sys,json; print(json.loads(sys.stdin.read()).get('wtree',''))" 2>/dev/null || echo "")
  [ -n "$LIVE_WTREE" ] && { [ "$LIVE_WTREE" = "$REC_WTREE" ] && GSTACK_VERDICT_CURRENCY="current" || GSTACK_VERDICT_CURRENCY="stale"; }
fi
[ "$GSTACK_VERDICT_CURRENCY" = "stale" ] && GSTACK_REVIEW_STATUS="verdict-stale (tree changed since gstack /review)"
echo "gstack-verdict: status=${GSTACK_REVIEW_STATUS:-none} currency=${GSTACK_VERDICT_CURRENCY}"
[ "$GSTACK_VERDICT_CURRENCY" = "current" ] && GSTACK_FINDINGS=$(printf '%s' "$LAST_REVIEW" | jq -c '[.findings // [] | .[:10][] | {file:(.file // .path // ""), line:(.line // 0), title:(.title // .message // "")}]' 2>/dev/null || echo "[]")
```

`decisions.active.json` is NOT read (rebuildable cache; never counted). `bin/gstack-review-read`
handles `baseMergeOnly` (clean merges of base stay `CURRENT`) and surfaces `rulingGap` before
shipping. A `verdict-stale` or `verdict-unparsed` status is treated as absent loudly, never as a
halt. When gstack is absent, apply fallback checks: injection/XSS/secrets, race conditions /
missing transactions, breaking API changes, resource leaks.

### Review 8: Decision Signal (mandatory; flow-efficiency lever)

Every invocation MUST write `$ROOT/.claude/signals/review-latest.json` (≤500 bytes, `schema_version: 1`)
and append the full record + `findings[]` to `$ROOT/.claude/metrics/reviews.jsonl` via `append_history_record`.
**Contract SSOT: [docs/SIGNALS.md](../../docs/SIGNALS.md)** — conform; do not restate.

**Decision — COMPUTED from `findings[]`, never judged:**
- Any `P0` or ≥2 `[BOTH+]` ⇒ `REQUEST_CHANGES`
- Any finding with `needs_human`, or gstack verdict divergence (agree ⇒ pass through; opposite directions ⇒ `NEEDS_HUMAN:judgment-slop`) ⇒ `NEEDS_HUMAN`
- `NEEDS_HUMAN:composition-skipped` ONLY when `--with-codex` was requested with `HAS_CODEX=yes` and skipped, or `--no-gstack` explicitly skipped installed Core-10 `/review` on a `COMPLEX` diff (never on uninstalled opt-in packs)
- Else ⇒ `APPROVE` (next: `/gstack-ship` via the gate ladder's pre-ship check)

```bash
_t=$(git rev-parse --show-toplevel 2>/dev/null || echo ""); _r=""; for _p in "${PLUGIN_ROOT:-}" "${CLAUDE_PLUGIN_ROOT:-}" "${AGY_PLUGIN_ROOT:-}" "$_t" "${_t:+$_t/.agents/plugins/oh-my-agents}" . .agents/plugins/oh-my-agents .. ../.agents/plugins/oh-my-agents "${HOME:+$HOME/.gemini/config/plugins/oh-my-agents}" "${HOME:+$HOME/.gemini/antigravity-cli/config/plugins/oh-my-agents}"; do [ -n "$_p" ] && [ "$_p" != "/" ] && [ -f "$_p/hooks/lib/common.sh" ] && { _r="$_p"; break; }; done; [ -n "$_r" ] && source "$_r/hooks/lib/common.sh" || { echo "ERROR: oh-my-agents common.sh not found" >&2; exit 1; }
ROOT=$(harness_root) && ensure_harness_dir "$ROOT" signals metrics || exit 1
COMMIT=$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)
WTREE=$(gstack_wtree_stamp "$ROOT" || true)   # non-empty only when gstack-wtree executable & ledgers gitignored
DECISION=$(printf '%s' "$FINDINGS_JSON" | jq -r 'if any(.[]; .severity=="P0") or ([.[] | select(.tag=="[BOTH+]")] | length) >= 2 then "REQUEST_CHANGES" elif any(.[]; .needs_human != null) then "NEEDS_HUMAN" else "APPROVE" end')
# Write signal JSON (schema_version: 1, commit, optional wtree, decision, needs_human_kind, gstack_context)
# via python3/jq/printf (never unquoted heredoc), then append history record (+ findings[]):
append_history_record "$ROOT/.claude/metrics" reviews.jsonl "$HISTORY_JSON"
```

**`findings[]`** (history record only, ≤10 items, ≤4 KB):
`{"fingerprint":"<file>:<line>:<dimension>","severity":"P0|P1|P2","tag":"[HARNESS]|…","fix":"<≤80 chars>"}`
where `dimension` ∈ `slop|arch|docs|observ|contract|reconcile`.

## Output Format

Follow [references/output-template.md](references/output-template.md). Per Osmani's **success
silence, failure verbosity**: on `APPROVE` collapse each pillar to one line; on `REQUEST_CHANGES`
or `NEEDS_HUMAN` output full details for the next turn.

## Rules

- **Say No to Slop** (#1) and **safety is P0**; be specific (`file:line` + concrete fix), one pass
- **Blind & static**: Reviews 1–5 always run in a fresh read-only `research`/`Explore` subagent; never re-run tests or mutate files
- **Pack-aware composition**: probe installed skills with `gstack_has_skill`; never halt or nudge on uninstalled opt-in packs; read gstack paths read-only (`bin/gstack-review-read`, `.gstack/e2e.json`)
- **Always emit the decision signal** (`review-latest.json` with `schema_version`, `decision`, `needs_human_kind`, `commit`) and log history via `append_history_record`; the pre-`/gstack-ship` check is our-side convention (`docs/SIGNALS.md`)

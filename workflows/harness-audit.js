// harness-audit — the ONE sanctioned oh-my-agents Dynamic Workflow (anti-bloat rule `single-workflow`).
// Distributed from the plugin root (`workflows/` — Claude Code's default directory, no manifest
// field needed) as `/oh-my-agents:harness-audit` in Claude Code; a dev session loads it via
// `claude --plugin-dir .`. Never re-create `.claude/workflows/` (CI asserts its absence).
// In Antigravity CLI (v1.4.7), `workflows/*.js` is NOT loaded as a native CLI slash workflow;
// use `/harness-review` (with `invoke_subagent` `research` fan-out when auditing all pillars)
// and persist only via the accountable-writer recipe in `docs/SIGNALS.md`.
//
// WHAT: a read-only, fan-out, four-pillar governance audit. Many Explore agents audit the
// repo in parallel, each finding is adversarially verified (skeptic tries to REFUTE it),
// and the workflow RETURNS a review-latest.json-shaped decision + the confirmed findings.
//
// RULE single-workflow INVARIANTS (mechanically honored here; do not weaken):
//   1. READ-ONLY, structurally: every audit/verify agent uses agentType:'Explore', which
//      CANNOT Write/Edit/NotebookEdit (a real mechanism, not a grep self-test).
//   2. TERMINATES IN A SIGNAL, not a deployed artifact (the SIGNAL-vs-ARTIFACT bright line).
//   3. ACCOUNTABLE-WRITER (proven by the 2026-06-07 spike): this workflow does NOT write
//      .claude/signals/ from a relay agent — the safety classifier correctly blocks an agent
//      from emitting a decision it didn't itself derive. The workflow RETURNS the signal; the
//      invoking skill/human (accountable for the verdict) persists it via /harness-review's
//      existing writer. Never advances a delivery phase, mutates source, commits, or opens a PR.
//
// USE: governance/release/quarterly audits where fan-out recall matters (the A/B spike found
// ZERO overlap between fan-out and a single sequential pass; fan-out caught 3x more real
// findings and adversarial verify filtered 16.7% false positives). For PR/hotfix validation,
// prefer the single-pass /harness-review — cheaper, sufficient.
//
// args (optional): { scope?: string }  — free-text scope hint passed to every auditor.

export const meta = {
  name: 'harness-audit',
  description: 'Read-only four-pillar governance audit: fan-out Explore agents + adversarial verification; returns a review-latest.json-shaped decision (never writes it). Governed by anti-bloat rule single-workflow.',
  phases: [
    { title: 'Audit', detail: 'Read-only Explore agents, one per pillar/dimension' },
    { title: 'Verify', detail: 'Adversarially refute each finding (read-only)' },
    { title: 'Decide', detail: 'Compute the decision signal and RETURN it for the accountable writer' },
  ],
}

export default await (async () => {
  const SCOPE = (typeof args !== 'undefined' && args && args.scope) ? `\nScope hint: ${args.scope}` : '';

const CTX = `You are auditing the repository in the current working directory (a codebase using
the oh-my-agents harness). Use Read/Glob/Grep and read-only Bash to inspect REAL files. Report
ONLY concrete, file-anchored findings — no speculation, nothing a linter would catch. When a
finding depends on an external fact (e.g. whether a gstack command still exists), VERIFY it
against the source of truth (gstack's llms.txt) before reporting. Severity: P0=blocks/
correctness/contract-break, P1=should-fix, P2=minor. Cap at your 6 highest-signal findings;
return zero if your dimension is clean.${SCOPE}`;

const AUDIT_SCHEMA = {
  type: 'object', additionalProperties: false,
  required: ['dimension', 'findings'],
  properties: {
    dimension: { type: 'string' },
    findings: {
      type: 'array', maxItems: 6,
      items: {
        type: 'object', additionalProperties: false,
        required: ['id', 'severity', 'title', 'file', 'detail'],
        properties: {
          id: { type: 'string' },
          severity: { type: 'string', enum: ['P0', 'P1', 'P2'] },
          title: { type: 'string' },
          file: { type: 'string' },
          line: { type: 'string' },
          detail: { type: 'string' },
        },
      },
    },
  },
};

const VERDICT_SCHEMA = {
  type: 'object', additionalProperties: false,
  required: ['real', 'confidence', 'reason'],
  properties: {
    real: { type: 'boolean' },
    confidence: { type: 'string', enum: ['low', 'med', 'high'] },
    reason: { type: 'string' },
  },
};

// Four pillars + the cross-cutting contract dimension. Each is blind to the others (multi-modal sweep).
const DIMENSIONS = [
  { key: 'slop',     prompt: 'Pillar: Entropy. SLOP/duplication — duplicate helpers/logic, copy-paste artifacts, pattern inconsistency, over-engineering, contradictory prose across docs/skills.' },
  { key: 'arch',     prompt: 'Pillar: Architecture. Layer/Providers violations; dependency-direction breaks; module boundary leaks; direct service instantiation.' },
  { key: 'docs',     prompt: 'Pillar: Documentation. Stale counts (skills/agents/hooks), dead file references, version-string mismatches, broken relative links, commands that no longer exist.' },
  { key: 'observ',   prompt: 'Pillar: Observability. Missing/ambiguous decision signals, metrics gaps, nested CLAUDE.md drift, unactionable error messages.' },
  { key: 'contract', prompt: 'Cross-cutting: CONTRACTS. integration.json bridges vs the skills that probe them; any skill globbing a removed legacy path; docs/SIGNALS.md schema vs what verify/harness-review actually emit; default-deny completeness in /lifecycle.' },
  { key: 'reconcile', prompt: 'Cross-cutting: GSTACK-VERDICT RECONCILIATION. VALIDATE only — never perform it. Does skills/harness-review/SKILL.md actually READ gstack review verdicts (bin/gstack-review-read or gstack-review-log) and reflect them in review-latest.json `gstack_context` without counting decisions.active.json? Is the divergence rule (NEEDS_HUMAN:judgment-slop on opposite verdicts) consistent between skills/harness-review/SKILL.md and docs/SIGNALS.md? P0-flag any code that AGGREGATES gstack into our decision or WRITES a gstack path (SIGNAL-not-ARTIFACT bright-line break).' },
];

// ---------------------------------------------------------------------------
phase('Audit');
const rawAudits = await parallel(DIMENSIONS.map((d) => () =>
  Promise.resolve().then(() =>
    agent(`${CTX}\n\n${d.prompt}`, { agentType: 'Explore', schema: AUDIT_SCHEMA, label: `audit:${d.key}`, phase: 'Audit' })
  ).catch(() => null)
));
const audits = (rawAudits || []).filter((a) => a && Array.isArray(a.findings));
const auditIncomplete = !Array.isArray(rawAudits) || audits.length !== DIMENSIONS.length;

const raw = audits.flatMap((a) => (a.findings || []).map((f) => ({ ...f, dimension: a.dimension })));

// ---------------------------------------------------------------------------
phase('Verify');
const rawVerified = await parallel(raw.map((f) => () =>
  Promise.resolve().then(() =>
    agent(
      `${CTX}\n\nROLE: adversarial skeptic. Try HARD to REFUTE this finding by checking the actual file(s) and any external source of truth. Default real=false if you cannot independently confirm it on disk. Finding:\n${JSON.stringify(f, null, 2)}`,
      { agentType: 'Explore', schema: VERDICT_SCHEMA, label: `verify:${f.dimension}:${f.id}`, phase: 'Verify' }
    )
  ).then((v) => (v && typeof v.real === 'boolean' ? { ...f, verdict: v } : null)).catch(() => null)
));
const verified = (rawVerified || []).filter(Boolean);
const verifyIncomplete = !Array.isArray(rawVerified) || verified.length !== raw.length;
const incomplete = auditIncomplete || verifyIncomplete;

const confirmed = verified.filter((f) => f.verdict && f.verdict.real);
const refuted = verified.filter((f) => f.verdict && !f.verdict.real);

// ---------------------------------------------------------------------------
phase('Decide');
const p0 = confirmed.filter((f) => f.severity === 'P0').length;
const p1 = confirmed.filter((f) => f.severity === 'P1').length;
const p2 = confirmed.filter((f) => f.severity === 'P2').length;

// Deterministic decision (computed here, NOT by a model). Conservative fail-closed by design:
// incomplete audit or verification fan-out never yields APPROVE.
const decision = p0 > 0 ? 'REQUEST_CHANGES' : ((p1 > 0 || incomplete) ? 'NEEDS_HUMAN' : 'APPROVE');
const needs_human_kind = decision === 'NEEDS_HUMAN' ? 'judgment-slop' : null;
const reasonSuffix = incomplete ? '; incomplete audit/verify fan-out' : '';

// review-latest.json shape (docs/SIGNALS.md). RETURNED, not written — see header invariant 3.
// Persistence: docs/SIGNALS.md § "Persisting a /harness-audit result" is the ONLY sanctioned
// recipe (the accountable invoker stamps timestamp + commit and writes; a mid-run death
// leaves no signal ⇒ default-deny ⇒ safe halt).
const signal = {
  schema_version: 1,
  decision,
  needs_human_kind,
  merge_recommendation: p0 > 0 ? 'COMPLEX' : ((p1 > 0 || incomplete) ? 'STANDARD' : 'TRIVIAL'),
  p0_count: p0, p1_count: p1, p2_count: p2,
  tags_present: ['[HARNESS]'],
  gstack_composed: false,
  plan_id: null,
  reason: `harness-audit: ${p0} P0 / ${p1} P1 / ${p2} P2 confirmed (fan-out+verify${reasonSuffix})`.slice(0, 120),
  _persistence: 'RETURNED, not written (accountable-writer). Persist via the one-liner recipe in docs/SIGNALS.md — it stamps timestamp + commit (freshness predicate) and tags reason with source:harness-audit.',
};

log(`harness-audit: ${confirmed.length} confirmed (${p0} P0 / ${p1} P1 / ${p2} P2), ${refuted.length} refuted → decision ${decision}`);

return {
  signal,
  persist_command: 'See docs/SIGNALS.md § "Persisting a /harness-audit result": save `signal` to a file, review it, then run the documented python3 one-liner (stamps timestamp + commit, writes review-latest.json, appends reviews.jsonl).',
  confirmed: confirmed.map((f) => ({ dimension: f.dimension, severity: f.severity, title: f.title, file: f.file, line: f.line || '', detail: f.detail, confidence: f.verdict.confidence })),
  refuted: refuted.map((f) => ({ title: f.title, why: f.verdict.reason })),
  stats: { dimensions: DIMENSIONS.length, raw: raw.length, confirmed: confirmed.length, refuted: refuted.length },
};
})();

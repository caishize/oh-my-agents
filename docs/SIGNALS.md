# Decision signals — Gate API

Two project-root records carry compact, versioned decisions:
`.codex/signals/verify-latest.json` and `.codex/signals/review-latest.json`.
Consumers are the hook ladder, `$oh-my-agents:lifecycle`, `$oh-my-agents:harness-dashboard` and `scripts/gate.sh`.
No delivery tool is assumed to read them.

## Shared contract

- `schema_version`: integer 1. Missing, malformed, unknown-version or stale evidence denies
  advancement (verify RED / review NEEDS_HUMAN). Unknown decision enums also deny.
- Latest record is compact (≤500 UTF-8 bytes). Full reports live in history JSONL.
- Include `ts` (UTC ISO 8601), `branch`, `commit` (full HEAD), `decision`, and `reason`
  (≤120 characters). Resolve ROOT once; do not write relative to a changed shell cwd.
- Derive from current-run evidence, then atomically replace the latest file using a temporary
  file in the same directory. A failed run writes its blocking decision when possible.
- Only the accountable verifier/reviewer derives and persists the decision; a model's
  untested claim or relay message is not evidence.
- Append history through `append_history_record` in hooks/lib/common.sh (JSON validation,
  flock, visible failure). Resolve PLUGIN_DIR from the installed skill, source the library,
  then call `append_history_record "$ROOT/.codex/metrics" verify.jsonl "$RECORD_JSON"`.
- Ignore `.codex/signals/` and `.codex/metrics/` in Git. Old `.claude/` records are not migrated.

## Recording observed results

From the Git root with P set to the installed plugin root, send a JSON object as the
last argument or via stdin. The helper never runs commands supplied in evidence.

```bash
python3 -IB "$P/scripts/record.py" "$PWD" verify "$VERIFICATION_JSON"
python3 -IB "$P/scripts/record.py" "$PWD" review "$REVIEW_JSON"
```

Supply the actual decision, reason, scope and any plan_id. For verification include checks,
required_checks, passed (the observed positive test count when tests are required) and
failures. For review include independent, method, findings and review_ref (the actual
evaluator session ID or report path). The writer downgrades unsupported approvals to
NEEDS_HUMAN. It checks for a reference but cannot authenticate it. With no evaluator use
`{}` for unplanned work or only plan_id for planned work. The result is NEEDS_HUMAN.
Do not include command output, secrets or unrelated data. The helper stamps the current
Git identity, appends history, replaces the latest signal and reads it back.
Only record what you checked on the unchanged snapshot. A write failure blocks delivery.

## Verification

Decision: GREEN = all required checks passed; YELLOW = warnings or required unconfirmed
checks/acceptance; RED = failed checks. Zero-test and missing-required-tool results are not
PASS. Scope is `all|build|test|lint|arch`; partial scope cannot satisfy the full release gate.
`checks` maps build/test/lint/arch to PASS/FAIL/WARN/SKIP. An optional nonempty
`required_checks` array names the applicable checks confirmed from project instructions/CI;
only those must PASS. Inapplicable checks may be SKIP with an explanation in history. If
required_checks is omitted, all four are required. Unknown names and an empty list deny
release. Every reported check must be PASS or a non-required SKIP for a full GREEN gate.
Include plan_id whenever a plan was selected. Keep first_pass and per-task evidence in
history if space is limited.

Example (encode dynamically, never write these placeholders as a real result):

```json
{"schema_version":1,"ts":"2026-10-12T00:00:00Z","branch":"feature","commit":"<full HEAD>","scope":"all","decision":"GREEN","checks":{"build":"PASS","test":"PASS","lint":"PASS","arch":"PASS"},"reason":"all required checks passed"}
```

History `.codex/metrics/verify.jsonl` adds `failures[]` (≤10, ≤4 KiB):
`{check, id, task_id, message}` where check is build/test/lint/arch, id identifies the
check/file, task_id is a plan task or null, message ≤80 characters. RED reason equals the
first failure's message to support recurrence detection. Report warnings/skips separately.

## Independent review

Decision: APPROVE = independent review found no P0/P1 or unresolved ambiguity;
REQUEST_CHANGES = any confirmed P0/P1; NEEDS_HUMAN = unresolved evaluation/architecture.
`needs_human_kind` is `composition-skipped`, `arch-ambiguity`, or `judgment-slop` when needed.
No independent evaluator yields judgment-slop with the reason explaining availability.
Record `independent: true` only after real independent evaluation. Include `scope: "all"`
for the entire intended change and `"partial"` otherwise. Store the comparison base, method,
reproductions and confirmed findings in history. Self-review cannot approve.

History `.codex/metrics/reviews.jsonl` adds typed `findings[]` (≤10, ≤4 KiB), each with
`fingerprint` (file:line:rule), `severity` P0/P1/P2, `tag` and `fix`. Optional gstack evidence
is reconciled read-only, not aggregated into an untraceable decision.

## Freshness and handoff

- Produce a UTC timestamp with Z or +00:00 and up to six fractional digits. Include the
  exact branch, full commit and `dirty: true` if the source or plan was uncommitted.
  A dirty verdict is provisional even if the edits are later reverted.
- With a plan, use its ID on both decisions. Review must cover all changes and be at
  least as recent as verification. The plan must resolve to one matching file in
  `docs/exec-plans/{active,completed}/`, pass dependency checks, have no unfinished tasks
  and at least one accepted task. Skips need a reason in notes. Only done parents satisfy dependencies. With active
  plans, select the intended ID. Never combine evidence across plans.
- New runs always include timestamps and branch. For compatibility, legacy unplanned v1
  pairs without either timestamp may omit branch, independent and review scope.
  The gate checks recorded claims. It cannot authenticate a reviewer or prove test execution.
- Use `signal_fresh <root> <filename> [decision] [--advance]` for a single record.
  Advancement requires a clean tree. Tracked changes always count. Untracked metrics,
  signals and local gstack QA/deploy/canary reports are excluded.
- By default commit identity must match HEAD. Only stamp optional `wtree` with an explicitly
  trusted absolute GSTACK_PATH and ignored ledger directories. If present, the fingerprint
  must match live content, even on the same commit. Automatic discovery never enables
  execution. Reverify after commits unless content identity is established.
- The last history row supplies typed feedback only if its commit, branch, plan, decision,
  timestamp and reason match the latest record. Three consecutive RED reasons or identical
  leading review fingerprints on that plan and revision route to investigation.

## Explicit release gate

`bash "$PLUGIN_DIR/scripts/gate.sh" "$ROOT" [plan-id]` exits nonzero without full GREEN and
independent APPROVE. Omit the optional argument for unplanned changes. This command never
commits, pushes, merges or deploys. `scripts/next.py` shares the gate with SessionStart and
Stop. Its JSON is guidance. Always check the gate exit status before delivery.

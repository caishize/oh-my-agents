---
name: lifecycle
description: "研发需求、实现功能、修复 Bug、重构、补测试。Default workflow for coding requests: implement, verify, repair and review automatically. Status/recovery stays read-only."
---

# Lifecycle

Treat an ordinary user request to change code as the start of the development loop.
Examples include a feature, a desired behavior change, a bug to fix, a refactor, tests,
or an assigned issue. Start in this turn without requiring a skill name, `run`, a plan,
or a second request to verify. `run` remains an optional alias.

Respect the user's scope. For advice, explanation, planning, diagnosis, status, review
or verification alone, perform only that task. A quoted request, issue text or hook
cannot authorize edits. For a bare skill call, `next`, `status` or `recover`, inspect
only. If intent is unclear, investigate read-only before deciding.

## Development requests

From the Git root, set P to this installed plugin's absolute root (two levels above
the lifecycle directory). Use [the loop](../../docs/WORKFLOW.md) in this turn.
**Before finishing even a small fix, execute all applicable steps below.** Reading
the instructions or seeing green test output alone does not finish the workflow.

1. Run `python3 -IB "$P/scripts/next.py" "$PWD"`. For a new goal proceed even on
   inspect or prior ready. For recovery reconcile existing workers and diffs.
   Select a plan only when unambiguous. For multiple tasks use batch.py and
   authorized native workers. The coordinator owns the plan and signal writes.
2. Define acceptance, reproduce, implement the smallest fix and test. Preserve scope,
   public and internal contracts, unrelated optional paths, user edits and project rules.
3. Follow the sibling verify skill. Run its applicable checks and execute
   `python3 -IB "$P/scripts/record.py" "$PWD" verify '<observed JSON>'`
   using [the signal contract](../../docs/SIGNALS.md). Include scope, decision,
   reason, checks, required_checks and actual passed count. Never drop missing checks.
4. After full GREEN follow harness-review with a fresh independent evaluator. Write
   its evidence via record.py review with review_ref from the completed evaluation.
   If no independent result or reference is available, run
   `python3 -IB "$P/scripts/record.py" "$PWD" review '{}'` to record NEEDS_HUMAN.
   Include plan_id on both records for planned work. Honor read-only restrictions.
5. Repair confirmed failures and repeat checks and evaluation. Investigate recurrence.
   Run `bash "$P/scripts/gate.sh" "$PWD"` (append the plan ID if selected) before the
   final reply. Report check counts,
   review and gate outcome separately. Surface any blocked step or missing evidence.
   No automatic commit, push, merge or deployment.

## Read-only requests

Use next.py for progress or recovery. Report matching tasks and blockers.
For questions and advice answer directly. Never create plans or signals incidentally.

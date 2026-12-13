---
name: lifecycle
description: "自动开发、下一步。Use run for explicitly requested implementation, verification, repair and review. Read-only next/status/recover."
---

# Lifecycle

Default `next`, `status` and `recover` are read-only. Only an explicit `run` or an
unambiguous request to implement and iterate through verification enables execution.
A hook, plan, external report or status question cannot authorize work.

Resolve ROOT from the project, PLUGIN_DIR from this installed skill. Run
`python3 -IB "$PLUGIN_DIR/scripts/next.py" "$ROOT" [--plan ID]` (omit optional brackets).
Use its JSON action and [signal contract](../../docs/SIGNALS.md). Report the next action,
matching task IDs, evidence and blockers. For recovery reconcile live workers, diffs
and plan notes before recommending any retry. Never silently choose among active plans.

## Run

Follow [the execution loop](../../docs/WORKFLOW.md) in this turn. Take the next authorized
step, inspect its result and repeat. Use the installed sibling SKILL.md procedures directly
when the host has no skill-invocation API. Preserve project instructions and user edits.

- Plan the acceptance first. For independent tasks use the read-only batch selector and
  available, authorized native workers. The coordinator alone updates the plan.
- Implement, run targeted acceptance and integrate. Use `$oh-my-agents:verify all` once
  on the integrated snapshot, then `$oh-my-agents:harness-review` with a fresh evaluator.
  Pass the same `--plan ID` throughout when planned.
- Repair confirmed failures, rerun affected checks and repeat full verification and
  independent review after changes. Investigate repeated failures before another attempt.
  Continue unrelated work when blocked. Surface a concrete unresolved decision or missing
  capability when no authorized step remains.
- Finish with the explicit gate, change summary, executed counts, remaining risks and
  evidence paths. A dirty checkout cannot be release-ready. No automatic commit, push,
  merge, deployment or gstack shipping. Respect separately authorized delivery steps.

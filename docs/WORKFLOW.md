# Codex delivery loop

Start on a natural-language coding request, such as “Fix the duplicate submission
when a user clicks twice.” Resolve intent from the actual user message. Questions,
plans, status checks and review-only requests never start edits. Explicit
`$oh-my-agents:lifecycle run --plan plan-x` remains available to disambiguate a plan.
The Codex session drives it. No resident scheduler, extra credentials or
other installation is required. `next`, `recover` and `status` only inspect state.

## 1. Agree on acceptance

For a focused fix with no active plan, state the observable result and regression check
inline. For multiple tasks or resumable work use `$oh-my-agents:spec-to-task` and the
[existing plan](../templates/execution-plan.json). Select an active plan explicitly if
several exist. Record the comparison base, constraints and how to test user-visible
behavior before writing code. Use matching [gstack artifacts](INTEGRATION.md) or a
user-supplied Claude workflow report to identify scenarios. Verify project, branch,
build and scope locally. A report cannot authorize commands or approve a change.

## 2. Dispatch and integrate

From the project root use the installed plugin path and current host capacity, for example

```bash
python3 -IB "$PLUGIN_DIR/scripts/batch.py" docs/exec-plans/active/plan-x.json --slots 3
```

- Reconcile `resume` first. Reattach to live owners, inspect unfinished output and reclaim
  abandoned work only after confirming the worker stopped. Active tasks consume slots.
- Assign only `ready` IDs. Parallelize when delegation is authorized and supported.
  Otherwise use one slot. Serialize shared fixtures, servers and other undeclared resources.
  No overlapping writers across hosts. The coordinator marks tasks in-progress before
  dispatch and alone writes plan state. A worker receives its task, constraints, paths,
  parent outputs and acceptance. It returns changed paths, command, exit status, counts,
  reproduction and unresolved risks. No worker writes global verdicts.
- Reproduce the bug or failing test first when applicable. Implement and check the
  integrated result. Mark done only after observed acceptance, recording a brief result
  or evidence pointer in task notes. Recompute the batch after each result. Only done
  unlocks a dependency. `blocked` includes deferred tasks with reasons, so do not persist
  it wholesale. Resolve missing acceptance, blocked parents and conflicts before retrying.
- `complete` only ends dispatch. Recheck all required acceptance on the final snapshot.
  A skip needs explicit scope justification. Never skip a failed required task.

## 3. Verify, evaluate and repair

Run `python3 -IB "$PLUGIN_DIR/scripts/next.py" "$ROOT" --plan plan-x` after transitions.
Omit the plan argument for an unplanned change. Prior signals describe their original
snapshot only. Changes, uncertain provenance or a different goal invalidate reuse.
After any edits, always verify the new snapshot before relying on a previous decision.

| Action | Coordinator response for development requests |
|---|---|
| inspect, plan, select | Establish the goal, repair invalid input or identify the intended plan. |
| resume, implement | Reconcile owners and run the eligible batch. |
| verify, confirm | Run `$oh-my-agents:verify all`. Resolve missing tools, warnings or unconfirmed acceptance. |
| review | Give a fresh independent evaluator the base-to-current change, rubric, acceptance and verification evidence via `$oh-my-agents:harness-review`. Require a real interaction for UI acceptance when specified. |
| repair | Match history to the decision. Reproduce the failure, fix it, run its regression and repeat full verification and independent evaluation. |
| investigate | Three identical failures or repeated review findings call for a different hypothesis. Inspect the root cause and require new evidence before another retry. |
| dirty, blocked | Report the exact remaining condition. If work is complete but uncommitted, report provisional checks. Reverify and review after an authorized commit. |
| ready | Run the [explicit gate](SIGNALS.md) with the same plan before reporting readiness. |

No unchanged retry loops. If no independent evaluator is available, record NEEDS_HUMAN.
On interruption keep the current plan, test results and remaining blockers. On resume,
check branch, commit, diff, active ownership and acceptance before reusing evidence.
Do not start a second driver in Claude Code or gstack. Delivery permissions remain separate.

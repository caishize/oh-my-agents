# Architecture decisions

## ADR-001 · Session-scoped automation · 2026-12-13

Match development requests through the existing implicit lifecycle skill. Keep ordinary advice
read-only. One coordinator owns the plan. Host workers handle independent tasks. A fresh
evaluator challenges the integrated change. Three roles need no permanent agent pool.

| Question | Choice and trade-off |
|---|---|
| Rebuild a Super Agent or Dynamic Workflow runtime? | Borrow routing, fan-out and recovery. Use native Codex delegation where supported. No background recovery after session exit. |
| Grade every small change independently? | Use targeted checks per task and one full evaluation of the integrated result. Reopen only confirmed issues, then recheck the final snapshot. |
| Chain gstack and Claude commands? | Consume existing specs, QA reproductions and bound review artifacts. This avoids duplicate work and keeps the plugin usable without either host. |
| Add another workflow database? | Derive batches and decisions from v2 plans and v1 signals. The coordinator must reconcile live ownership before reassignment. |
| Add skills for each phase? | Keep 11 discovery entries and 5 hook registrations. Load the procedure on a matching user request. Retain workflows that enforce project-specific contracts. |

Revisit a procedure when the host provides the same observable behavior. Compare real
task time, repeat check counts, escaped defects and intervention rates on comparable
workloads. Description size and fixture timings alone cannot establish delivery gains.

Design references include [OpenAI harness engineering](https://openai.com/index/harness-engineering/),
[Symphony](https://openai.com/index/open-source-codex-orchestration-symphony/),
[Codex skills](https://developers.openai.com/codex/skills/),
[Anthropic Labs](https://www.anthropic.com/research/harness-design-long-running-apps),
[Dynamic workflows](https://code.claude.com/docs/en/workflows),
[DeepSeek Super Agent prototype](https://github.com/deepseek-ai/dsh-superagent-prototype)
and [gstack contracts](INTEGRATION.md). Super Agent here refers to the routing pattern.

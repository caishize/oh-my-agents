# Harness Review — Output Format Template

```markdown
## Harness Review

### Decision: [APPROVE | REQUEST_CHANGES | NEEDS_HUMAN]    ← also written to .claude/signals/review-latest.json

### Merge Recommendation: [TRIVIAL / STANDARD / COMPLEX]

> **TRIVIAL**: Single-file, low-risk change (docs-only, config tweaks, test additions with no logic changes).
> **STANDARD**: Multi-file focused change. 1-minute human review sufficient.
> **COMPLEX**: Cross-module, architectural, or security-impacting. Deep review required.

### Slop Check
[Pass / Fail — list slop patterns with agent replication risk]

### Risk & Safety
[Pass / Fail — secrets, auth/authz, injection, unsafe deps]

### Architectural Impact
[Layer compliance, new dependencies, provider usage]

### Execution Plan Alignment
[Aligned with plan X / No active plans / Out of scope]

### Harness Impact
[Docs needing update, nested CLAUDE.md impact, enforcement gaps, missing tests]

### E2E / Live QA Context (read-only)
[.gstack/e2e.json status or Core-10 /qa / Antigravity browser hint when UI touched]

### Issues

**P0 — Must Fix**
- `file.ts:42` — [issue]. Fix: [specific suggestion]

**P1 — Should Fix**
- `file.ts:88` — [issue]. Fix: [suggestion]

**P2 — Consider**
- `file.ts:15` — [note]

### Checklist
- [x] No slop (no duplicates, consistent patterns, no over-engineering)
- [x] No security/safety risks (secrets, auth bypass, unvalidated input)
- [x] Architectural constraints respected
- [ ] Aligned with active execution plan (if applicable) — FAILED: [reason]
- [x] Documentation updated if needed (including nested CLAUDE.md)
- [x] Behavior/contract tests cover new code paths
- [x] Error messages include remediation context
- [x] Lint/structural tests still pass
```

---
name: gstack-sync
description: "gstack 集成。Check compatibility or configure read-only access to gstack artifacts."
---

# gstack Sync

Read `docs/INTEGRATION.md`. Resolve the plugin from this installed skill, source
`hooks/lib/common.sh` from it and run `gstack_detect || true` at the project root.

- `--status` (default) reports runtime, Codex skills and available artifacts separately.
  Inspect files without executing discovered helpers, installing anything or enabling hooks.
- `--contract-check` compares producer paths and actual schemas with the configured bridges.
  Identify verified, unsupported or missing inputs. Test review binding with
  `gstack_review_evidence`. Never treat optional data as a passing gate.
- Explicit `--setup` merges only verified entries from `templates/integration.json` into
  `.codex/integration.json`. Preserve existing settings and external files.

Return only relevant source paths, matching branch or snapshot, findings and the next
consumer for plan, QA or review. Continue natively when no compatible artifact is present.

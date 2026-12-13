"""One read-only transition for lifecycle and both advisory hooks. No plan command runs."""
import argparse
import json
from pathlib import Path
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "hooks/lib"))
from gate import Gate, VERIFY, REVIEW, timestamp
from batch import batch, unique_object


def feedback(root, signal, review=False):
    """Bound the read. Never attach a different run's findings to a fresh decision."""
    path = root / ".codex/metrics" / ("reviews.jsonl" if review else "verify.jsonl")
    field, key = ("findings", "fingerprint") if review else ("failures", "id")
    fallback = str(signal.get("reason") or f"see {path.name}")[:120]
    try:
        with path.open("rb") as log:
            log.seek(max(0, log.seek(0, 2) - 16384))
            rows = [json.loads(line) for line in log.read().splitlines()[-3:]]
        identity = ("commit", "branch", "plan_id", "decision", "ts", "reason")
        if not rows or any(rows[-1].get(k) != signal.get(k) for k in identity):
            return fallback, False
        ids = [str(x[key])[:80] for x in rows[-1].get(field, [])[:3]]
        repeat = len(rows) == 3 and (review or bool(signal.get("reason"))) and all(
            all(r.get(k) == signal.get(k) for k in ("commit", "branch", "plan_id", "decision"))
            and (r.get("reason") == signal.get("reason") if not review else
                 bool(ids) and r[field][0][key] == ids[0]) for r in rows)
        return ", ".join(ids) or fallback, repeat
    except (OSError, ValueError, KeyError, AttributeError, TypeError, IndexError):
        return fallback, False


def route(root, selected=None):
    if not shutil.which("jq"):
        return "blocked", "Install the missing prerequisite jq before verifying."
    gate = Gate(root)
    plans = sorted((root / "docs/exec-plans/active").glob("*.json"))
    if selected:
        plans = [p for p in plans if p.stem == selected]
        if not plans:
            return "select", "Requested plan is not active. Check the plan ID."
    if len(plans) > 1:
        return "select", "Multiple active plans. Select --plan from " + ", ".join(p.stem for p in plans)
    plan = plans[0].stem if plans else ""
    suffix = f" --plan {plan}" if plan else ""
    v, r = gate.read(VERIFY), gate.read(REVIEW)
    vs, rs = gate.fresh(VERIFY), gate.fresh(REVIEW)
    vd, rd = v.get("decision"), r.get("decision")
    if plan:
        try:
            if plans[0].resolve() != plans[0]:
                raise ValueError
            data = json.loads(plans[0].read_text(encoding="utf-8"), object_pairs_hook=unique_object)
            if data["id"] != plan or data["status"] not in ("active", "completing") or not data["tasks"]:
                raise ValueError
            work = batch(dict(data, status="active"), 1, root)
        except (OSError, ValueError, TypeError, KeyError, RuntimeError):
            return "plan", f"Check active plan {plan} before continuing"
        if not work["complete"] and (vs or v.get("plan_id") != plan or vd != "RED"):
            if work["resume"]:
                return "resume", f"Resume existing work for {plan} before dispatch. After acceptance, next: verify{suffix}"
            if not work["ready"]:
                return "blocked", f"Check dependencies and missing acceptance for {plan} with batch.py"
            return "implement", f"Next eligible task for {plan} is {work['ready'][0]}"
        if v.get("plan_id") != plan:
            return "verify", f"Plan needs verification. Next: verify all{suffix}"
    if vs:
        if vs == "absent" and rs == "absent" and not plan:
            return "inspect", ""
        if rd == "APPROVE" and not rs:
            return "verify", f"Gate state: verify is not GREEN at HEAD ({vs}) — run verify all{suffix}"
        return "verify", f"WARN: verify-latest.json is stale ({vs}) — run verify all{suffix}"
    if vd == "RED":
        failures, repeated = feedback(root, v)
        if repeated:
            return "investigate", f"Gate state: 3 consecutive RED, not converging — investigate {failures}"
        label = "verify is not GREEN at HEAD (RED)" if not rs and rd == "APPROVE" else "verify RED"
        return "repair", f"Gate state: {label} — first failures: {failures} — fix, then verify{suffix}"
    if vd == "YELLOW":
        return "confirm", f"Gate state: verify YELLOW ({v.get('reason', 'see verify.jsonl')}) — confirm or fix, then verify{suffix}"
    if gate.complete():
        return "verify", f"Gate state: full verification evidence is missing — run verify all{suffix}"
    if "ts" in v or plan:
        try:
            timestamp(v.get("ts"))
        except ValueError:
            return "verify", f"Invalid verification time — run verify all{suffix}"
    if rs or v.get("plan_id") != r.get("plan_id") or gate.review_order():
        return "review", f"Gate state: verify GREEN — next: harness-review{suffix}"
    if rd == "REQUEST_CHANGES":
        fixes, repeated = feedback(root, r, review=True)
        if repeated:
            return "investigate", f"Repeated review finding — investigate {fixes}"
        return "repair", f"Gate state: review REQUEST_CHANGES — first fixes: {fixes} — fix, then verify{suffix}"
    if rd == "NEEDS_HUMAN":
        kind = r.get("needs_human_kind", "kind absent")
        if kind == "composition-skipped":
            return "review", f"Retry harness-review{suffix} with an available independent evaluator"
        return "blocked", f"Gate state: review NEEDS_HUMAN ({kind}) — human decision required"
    reason = gate.release(plan)
    if reason:
        if reason in ("review:partial", "review:independence"):
            return "review", f"Require independent full review — next: harness-review{suffix}"
        if reason == "stale:dirty":
            return "dirty", "WARN: uncommitted changes since the verdict — verify and review the final committed tree"
        return "blocked", f"Release evidence rejected ({reason}). Check plan, verification and independent review."
    return "ready", "RELEASE GATE: pass (verify GREEN + review APPROVE on a clean tree)"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("--plan")
    parser.add_argument("--advisory", action="store_true")
    args = parser.parse_args()
    action, summary = route(args.root.resolve(), args.plan)
    if args.advisory:
        print(" ".join(summary.split())[:400])
    else:
        print(json.dumps(dict(action=action, summary=summary), ensure_ascii=False))

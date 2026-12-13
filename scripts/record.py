"""Persist a verifier or reviewer's observed evidence. Never run input as commands."""
import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

LIB = Path(__file__).resolve().parents[1] / "hooks/lib"
sys.path.insert(0, str(LIB))
from gate import CHECKS, Gate, REVIEW, VERIFY
from batch import unique_object


def compact(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"), allow_nan=False)


def decision(kind, data):
    if kind == "verify":
        checks = data.get("checks", {})
        required = data.get("required_checks", list(CHECKS))
        if (data.get("failures") or data.get("failed", 0) != 0 or "FAIL" in checks.values()
                or data.get("decision") == "RED"):
            return "RED"
        if (data.get("decision") == "GREEN" and not Gate.verification_error(data)
                and ("test" not in required or type(data.get("passed")) is int and data["passed"] > 0)):
            return "GREEN"
        return "YELLOW"
    findings = data.get("findings")
    if data.get("decision") == "REQUEST_CHANGES" or any(
            f.get("severity") in ("P0", "P1") for f in findings or []):
        return "REQUEST_CHANGES"
    if (data.get("decision") == "APPROVE" and data.get("independent") is True
            and all(isinstance(data.get(k), str) and data[k].strip() for k in ("method", "review_ref"))
            and isinstance(findings, list) and not data.get("needs_human_kind")
            and all(f.get("severity") == "P2" for f in findings)):
        return "APPROVE"
    return "NEEDS_HUMAN"


def record(root, kind, data):
    gate = Gate(root)
    if Path(subprocess.check_output(["git", "rev-parse", "--show-toplevel"],
                                    cwd=root, text=True).strip()).resolve() != root:
        raise ValueError("use the Git root")
    target, log = (VERIFY, "verify.jsonl") if kind == "verify" else (REVIEW, "reviews.jsonl")
    signals, metrics = root / ".codex/signals", root / ".codex/metrics"
    for path in (signals, metrics, metrics / log, metrics / (log + ".lock")):
        if path.resolve() != path:
            raise ValueError("refusing a redirected ledger")
    signals.mkdir(parents=True, exist_ok=True)
    latest = signals / target
    result = decision(kind, data)
    if result == "NEEDS_HUMAN":
        data.setdefault("needs_human_kind", "judgment-slop")
        data.setdefault("reason", "Independent evaluation unavailable or inconclusive")
        data["independent"] = False
    fields = ("checks", "required_checks") if kind == "verify" else ("independent", "needs_human_kind")
    row = {k: data[k] for k in ("plan_id", "scope", "reason", *fields) if k in data}
    row.update(schema_version=1, ts=datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
               commit=gate._git("rev-parse", "--verify", "HEAD").decode().strip(),
               branch=os.fsdecode(gate._git("rev-parse", "--abbrev-ref", "HEAD")).strip(),
               dirty=bool(gate.clean()), decision=result)
    if not isinstance(row.get("reason"), str) or not row["reason"].strip():
        raise ValueError("describe observed evidence in reason")
    row["reason"] = row["reason"][:120]
    while len(compact(row).encode()) > 500 and len(row["reason"]) > 1:
        row["reason"] = row["reason"][:-1]
    history = compact({**data, **row})
    if len(compact(row).encode()) > 500 or len(history.encode()) > 4096:
        raise ValueError("evidence too large")
    subprocess.run(["bash", "-c", 'source "$1" && append_history_record "$2" "$3" "$4"',
                    "record", LIB / "common.sh", metrics, log, history], cwd=root, check=True)
    with tempfile.NamedTemporaryFile(dir=signals, mode="w", encoding="utf-8", delete=False) as tmp:
        tmp.write(compact(row))
    os.replace(tmp.name, latest)
    if Gate(root).read(target) != row:
        raise ValueError("evidence readback failed")
    print(compact(row))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("kind", choices=("verify", "review"))
    parser.add_argument("evidence", nargs="?", help="JSON object or read from stdin")
    args = parser.parse_args()
    try:
        raw = args.evidence if args.evidence is not None else sys.stdin.read(4097)
        if len(raw.encode()) > 4096:
            raise ValueError("evidence too large")
        data = json.loads(raw, object_pairs_hook=unique_object)
        record(args.root.resolve(), args.kind, data)
    except (OSError, ValueError, TypeError, AttributeError, subprocess.CalledProcessError):
        parser.error("could not record evidence, check Git root, evidence shape and ledger permissions")

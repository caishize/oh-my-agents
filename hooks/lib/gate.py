"""One read-only evidence snapshot per decision. Empty reasons mean success."""
from datetime import datetime
from functools import cache
import json
import os
from pathlib import Path
import re
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from batch import batch, unique_object

VERIFY, REVIEW = "verify-latest.json", "review-latest.json"
DECISIONS = {VERIFY: ("GREEN", "YELLOW", "RED"),
             REVIEW: ("APPROVE", "REQUEST_CHANGES", "NEEDS_HUMAN")}
CHECKS = ("build", "test", "lint", "arch")


def timestamp(value):
    if not isinstance(value, str) or not re.fullmatch(
            r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,6})?(?:Z|\+00:00)", value):
        raise ValueError("invalid UTC timestamp")
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


class Gate:
    def __init__(self, root):
        self.root = Path(root).resolve()

    @cache
    def _git(self, *args):
        try:
            return subprocess.check_output(["git", *args], cwd=self.root, stderr=subprocess.DEVNULL)
        except (OSError, subprocess.CalledProcessError):
            return None

    def clean(self):
        state = self._git("status", "--porcelain=v1", "-z", "--no-renames",
                          "--untracked-files=all", "--ignore-submodules=none")
        ledgers = (b"?? .codex/signals/", b"?? .codex/metrics/", b"?? .gstack/qa-reports/",
                   b"?? .gstack/deploy-reports/", b"?? .gstack/canary-reports/")
        if state is None or any(row and not row.startswith(ledgers) for row in state.split(b"\0")):
            return "stale:dirty"
        return ""

    @cache
    def _record(self, name):
        path = self.root / ".codex/signals" / name
        if name not in DECISIONS or not path.is_file():
            return {}, "absent"
        try:
            with path.open("rb") as stream:
                raw = stream.read(501)
            if len(raw) > 500:
                return {}, "oversized"
            record = json.loads(raw.decode(), object_pairs_hook=unique_object)
            if isinstance(record, dict) and type(record.get("schema_version")) is int:
                return record, ""
        except (OSError, ValueError):
            pass
        return {}, "malformed"

    def read(self, name):
        return self._record(name)[0]

    @cache
    def _fingerprint(self):
        # Never invoke a discovered project binary or accept output after a failed probe.
        base = Path(os.environ.get("GSTACK_PATH", ""))
        probe = base / "bin/gstack-wtree"
        if base.is_absolute() and probe.is_file() and os.access(probe, os.X_OK):
            try:
                return subprocess.check_output([probe], cwd=self.root, timeout=2,
                                               stderr=subprocess.DEVNULL).decode().strip()
            except (OSError, subprocess.SubprocessError, UnicodeError):
                return ""
        return None

    def fresh(self, name, want="", advance=False):
        sig, error = self._record(name)
        if error:
            return error
        if sig["schema_version"] != 1:
            return "schema"
        decision = sig.get("decision")
        if decision not in DECISIONS[name]:
            return "decision"
        if want and decision != want:
            return "decision:" + decision
        commit = sig.get("commit")
        if not isinstance(commit, str) or not commit:
            return "malformed"
        head = self._git("rev-parse", "--verify", "HEAD")
        if not head:
            return "stale:commit"
        if "branch" in sig or "ts" in sig or "plan_id" in sig:
            branch = self._git("rev-parse", "--abbrev-ref", "HEAD")
            if not branch or sig.get("branch") != os.fsdecode(branch.rstrip(b"\n")):
                return "stale:branch"
        if advance and (sig.get("dirty", False) is not False or self.clean()):
            return "stale:dirty"
        if "wtree" in sig:
            if not re.fullmatch(r"[0-9a-f]{%d}" % len(head.strip()), commit):
                return "malformed"
            live = self._fingerprint()
            if live is None:
                return "stale:commit"
            if not live or sig["wtree"] != live:
                return "stale:wtree"
        elif commit != head.decode().strip():
            return "stale:commit"
        return ""

    def complete(self):
        return self.verification_error(self.read(VERIFY))

    @staticmethod
    def verification_error(sig):
        required = sig.get("required_checks", list(CHECKS))
        checks = sig.get("checks")
        if (sig.get("scope") != "all" or sig.get("failures", []) != [] or not isinstance(checks, dict)
                or not isinstance(required, list) or not required
                or any(k not in CHECKS or checks.get(k) != "PASS" for k in required)
                or any(k not in CHECKS or v not in ("PASS", "SKIP") for k, v in checks.items())):
            return "incomplete:checks"
        return ""

    def _plan(self, plan_id, explicit):
        base = self.root / "docs/exec-plans"
        active = base / "active"
        if not explicit and any(active.glob("*.json")):
            if not plan_id:
                return "plan:required"
            if not (active / f"{plan_id}.json").is_file():
                return "plan:mismatch"
        if not plan_id:
            return ""
        paths = [base / folder / f"{plan_id}.json" for folder in ("active", "completed")]
        matches = [p for p in paths if p.is_file()]
        if len(matches) != 1 or matches[0].resolve() != matches[0]:
            return "plan:missing-or-ambiguous"
        plan = json.loads(matches[0].read_text(encoding="utf-8"), object_pairs_hook=unique_object)
        if (not isinstance(plan, dict) or plan.get("id") != plan_id
                or plan.get("status") not in ("active", "completing", "completed")):
            return "plan:invalid"
        result = batch(dict(plan, status="active"), 1, root=self.root)
        if any(t["status"] == "skipped" and (not isinstance(t.get("notes"), str) or not t["notes"].strip())
               for t in plan["tasks"]):
            return "plan:unexplained-skip"
        if not result["complete"] or not any(t["status"] == "done" for t in plan["tasks"]):
            return "plan:incomplete"
        return ""

    def review_order(self):
        verify, review = self.read(VERIFY), self.read(REVIEW)
        # Only legacy, unplanned pairs may omit both timestamps.
        if "plan_id" in verify or "plan_id" in review or "ts" in verify or "ts" in review:
            try:
                if timestamp(review.get("ts")) < timestamp(verify.get("ts")):
                    return "review:older"
            except ValueError:
                return "malformed:timestamp"
        return ""

    def release(self, plan_id=""):
        explicit = bool(plan_id)
        reason = self.fresh(VERIFY, "GREEN", True) or self.complete() or self.fresh(REVIEW, "APPROVE", True)
        if reason:
            return reason
        verify, review = self.read(VERIFY), self.read(REVIEW)
        if "plan_id" in verify or "plan_id" in review or plan_id:
            bound = verify.get("plan_id")
            if (not isinstance(bound, str) or not re.fullmatch(r"plan-[\w.-]+", bound)
                    or bound != review.get("plan_id") or (plan_id and bound != plan_id)):
                return "plan:mismatch"
            plan_id = bound
        legacy = not plan_id and "ts" not in verify and "ts" not in review
        if review.get("independent", legacy) is not True:
            return "review:independence"
        findings = review.get("findings", [])
        if not isinstance(findings, list) or any(
                not isinstance(f, dict) or f.get("severity") != "P2" for f in findings):
            return "review:findings"
        if review.get("scope", "all" if legacy else None) != "all":
            return "review:partial"
        try:
            return self.review_order() or self._plan(plan_id, explicit)
        except (ValueError, OSError, RuntimeError):
            return "plan:invalid"


if __name__ == "__main__":
    action, root, *args = sys.argv[1:]
    gate = Gate(root)
    if action == "fresh":
        name, *opts = args
        want = next((s for s in opts if s != "--advance"), "")
        reason = gate.fresh(name, want, "--advance" in opts)
    else:
        reason = {"clean": gate.clean, "release": gate.release, "complete": gate.complete}[action](*args)
    if reason:
        print(reason)
        sys.exit(1)

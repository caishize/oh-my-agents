"""End-to-end routing on a real Git fixture. Signals stand in for model decisions."""
import json
import subprocess
import sys
import unittest

import test_gate


class LifecycleTests(unittest.TestCase):
    def setUp(self):
        self.fx = test_gate.EvidenceTests()
        self.addCleanup(self.fx.doCleanups)
        self.fx.setUp()
        self.fx.plan()
        self.fx.snapshot("plan-a")

    def step(self, expected, *options, advisory=True):
        f = self.fx
        cmd = [sys.executable, "-IB", test_gate.PLUGIN / "scripts/next.py", f.root, *options]
        raw = subprocess.check_output(cmd, env=f.env, text=True, timeout=5)
        result = json.loads(raw)
        self.assertEqual(result["action"], expected, result)
        if advisory and not options:
            hook = subprocess.check_output(["bash", test_gate.PLUGIN / "hooks/doc-drift-check.sh"],
                  input=json.dumps({"cwd": str(f.root), "hook_event_name": "SessionStart"}),
                  env=f.env, text=True, timeout=5)
            self.assertEqual(json.loads(hook)["systemMessage"], result["summary"])
        return result["summary"]

    def test_repair_reverify_review_and_gate(self):
        f = self.fx
        self.step("verify")
        f.verify.update(scope="test")
        f.check("incomplete:checks")
        self.step("verify")
        f.verify.update(scope="all")
        f.review.update(plan_id="plan-b")
        f.check("plan:mismatch")
        self.step("review")
        f.review.update(plan_id="plan-a", decision="REQUEST_CHANGES")
        f.check("decision:REQUEST_CHANGES")
        self.assertIn("reviews.jsonl", self.step("repair"))
        (f.root / "code.py").write_text("fixed = True")
        f.snapshot("plan-a")
        self.step("verify")
        f.review.update(independent=False)
        f.check("review:independence")
        self.step("review")
        f.review.update(independent=True, ts="2026-12-01T00:00:00.500Z")
        f.check()
        self.step("ready")
        (f.root / "code.py").write_text("fixed = False")
        self.step("dirty")

    def test_in_progress_red_recovery_is_scoped(self):
        f = self.fx
        f.plan(states=("in-progress",))
        f.snapshot("plan-a")
        self.step("resume")
        f.verify.update(decision="RED", reason="broken")
        f.check("decision:RED")
        path = f.root / ".codex/metrics/verify.jsonl"
        path.parent.mkdir()
        row = dict(f.verify, failures=[{"id": "test_auth"}])
        path.write_text((json.dumps(dict(row, plan_id="plan-b")) + "\n") * 3)
        self.assertNotIn("test_auth", self.step("repair"))
        path.write_text((json.dumps(row) + "\n") * 3)
        self.assertIn("test_auth", self.step("investigate"))

    def test_review_loop_and_multiple_plans(self):
        f = self.fx
        f.review.update(decision="REQUEST_CHANGES")
        f.check("decision:REQUEST_CHANGES")
        path = f.root / ".codex/metrics/reviews.jsonl"
        path.parent.mkdir()
        row = dict(f.review, findings=[{"fingerprint": "file:1:bug"}])
        path.write_text((json.dumps(row) + "\n") * 3)
        self.assertIn("file:1:bug", self.step("investigate"))
        f.plan("plan-b", states=("pending",))
        self.assertIn("plan-b", self.step("select"))
        self.step("implement", "--plan", "plan-b")
        self.step("select", "--plan", "plan-unknown")

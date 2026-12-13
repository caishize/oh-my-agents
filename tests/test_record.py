"""Exercise the installed evidence writer via a real Git repository."""
import json
import subprocess
import sys
import unittest

import test_gate


class RecordTests(unittest.TestCase):
    def setUp(self):
        self.fx = test_gate.EvidenceTests()
        self.addCleanup(self.fx.doCleanups)
        self.fx.setUp()
        self.root = self.fx.root
        self.verify = dict(decision="GREEN", checks={"test": "PASS"}, passed=6,
                           required_checks=["test"], reason="regression suite", scope="all")
        self.review = dict(decision="APPROVE", independent=True, method="fresh evaluator", review_ref="test-session",
                           scope="all", reason="checked against base", findings=[])

    def record(self, kind, data):
        result = subprocess.run([sys.executable, "-IB", test_gate.PLUGIN / "scripts/record.py",
                                self.root, kind], input=json.dumps(data), capture_output=True,
                                text=True, env=self.fx.env, check=True)
        value = json.loads(result.stdout)
        path = self.fx.signals / (kind + "-latest.json")
        self.assertEqual(json.loads(path.read_text()), value)
        self.assertLessEqual(path.stat().st_size, 500)
        return value

    def gate(self):
        return subprocess.run(["bash", test_gate.PLUGIN / "scripts/gate.sh", self.root],
                              text=True, capture_output=True, env=self.fx.env).returncode

    def test_verified_then_unavailable_then_reviewed(self):
        observed = self.record("verify", dict(self.verify, commit="ignored", reason="中文" * 90))
        self.assertEqual(observed["commit"], self.fx.verify["commit"])
        self.assertEqual(observed["decision"], "GREEN")
        self.assertEqual(self.record("review", {})["decision"], "NEEDS_HUMAN")
        self.assertNotEqual(self.gate(), 0)
        self.assertEqual(self.record("review", self.review)["decision"], "APPROVE")
        self.assertEqual(self.gate(), 0)
        history = self.root / ".codex/metrics/verify.jsonl"
        self.assertEqual(json.loads(history.read_text())["passed"], 6)
        (self.root / "new.py").touch()
        self.assertTrue(self.record("verify", self.verify)["dirty"])
        self.assertNotEqual(self.gate(), 0)

    def test_no_overstated_verdicts(self):
        for changes, verdict in [({"passed": 0}, "YELLOW"), ({"scope": "test"}, "YELLOW"),
                                 ({"checks": {"test": "FAIL"}}, "RED"), ({"failed": 1}, "RED"),
                                 ({"failures": [{"id": "bug"}]}, "RED")]:
            self.assertEqual(self.record("verify", dict(self.verify, **changes))["decision"], verdict)
        self.assertEqual(self.record("review", dict(self.review, independent=False))["decision"],
                         "NEEDS_HUMAN")
        unbound = self.review.copy()
        unbound.pop("review_ref")
        self.assertEqual(self.record("review", unbound)["decision"], "NEEDS_HUMAN")
        finding = dict(self.review, findings=[{"severity": "P1"}])
        self.assertEqual(self.record("review", finding)["decision"], "REQUEST_CHANGES")

    def test_rejects_redirected_ledger(self):
        redirect = self.root / "outside"
        redirect.mkdir()
        (self.root / ".codex/metrics").symlink_to(redirect)
        with self.assertRaises(subprocess.CalledProcessError):
            self.record("verify", self.verify)
        self.assertFalse(list(redirect.iterdir()))

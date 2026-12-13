"""Exercise the public gate from outside the consuming project."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

PLUGIN = Path(__file__).resolve().parents[1]


class EvidenceTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.env = dict(os.environ, GSTACK_PATH="", HOME=tmp.name)
        self.signals = self.root / ".codex/signals"
        self.signals.mkdir(parents=True)
        self.git("init", "-q", "-b", "feature")
        self.snapshot()

    def git(self, *args):
        return subprocess.check_output(["git", "-c", "user.name=test", "-c", "user.email=test@example.test",
                                        *args], cwd=self.root, text=True, env=self.env).strip()

    def snapshot(self, plan=None):
        self.git("add", "--", ".", ":(exclude).codex")
        self.git("commit", "-qm", "snapshot", "--allow-empty")
        base = dict(schema_version=1, commit=self.git("rev-parse", "HEAD"), branch="feature",
                    ts="2026-12-01T00:00:00Z", scope="all")
        if plan:
            base["plan_id"] = plan
        self.verify = dict(base, decision="GREEN", required_checks=["test"], checks={"test": "PASS"})
        self.review = dict(base, decision="APPROVE", independent=True)

    def plan(self, name="plan-a", folder="active", states=("done",), **extra):
        path = self.root / f"docs/exec-plans/{folder}/{name}.json"
        path.parent.mkdir(parents=True, exist_ok=True)
        tasks = [dict(id=f"task-{i}", title="work", status=state, acceptance="test.sh")
                 for i, state in enumerate(states)]
        if len(tasks) > 1:
            tasks[1]["depends_on"] = ["task-0"]
        data = dict(id=name, status=folder, created="2026-12-01T00:00:00Z", feature="demo", tasks=tasks)
        path.write_text(json.dumps({**data, **extra}))

    def check(self, reason="", *args, suffix=""):
        (self.signals / "verify-latest.json").write_text(json.dumps(self.verify) + suffix)
        (self.signals / "review-latest.json").write_text(json.dumps(self.review))
        result = subprocess.run(["bash", PLUGIN / "scripts/gate.sh", self.root, *args],
                                text=True, env=self.env, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, int(bool(reason)), result)
        self.assertIn(reason or "gate passed", result.stdout, result)

    def test_contradictions_and_duplicate_records(self):
        self.check()
        self.check("malformed", suffix="{}")
        for state in ("FAIL", "WARN", "unknown"):
            self.verify["checks"]["lint"] = state
            self.check("incomplete:checks")
        self.verify["checks"] = dict.fromkeys(["build", "test", "lint", "arch"], "PASS")
        for invalid in (False, None):
            self.verify["required_checks"] = invalid
            self.check("incomplete:checks")
        self.review["wtree"] = self.review.pop("commit")
        self.verify.pop("required_checks")
        self.check("malformed")

    def test_review_order_branch_and_dirty_evidence(self):
        self.verify["ts"] = "2026-12-01T00:00:00.123Z"
        self.check("review:older")
        self.review["ts"] = "2026-12-01T00:00:00.123000+00:00"
        self.check()
        self.review["branch"] = "elsewhere"
        self.check("stale:branch")
        self.review["branch"] = "feature"
        self.review["dirty"] = True
        self.check("stale:dirty")
        self.review.pop("dirty")
        for invalid in ("2026-02-30T12:00:00Z", "2026-12-01", None):
            self.review["ts"] = invalid
            self.check("malformed:timestamp")

    def test_scope_and_plan_identity(self):
        self.plan()
        self.plan("plan-b")
        self.snapshot()
        self.check("plan:required")
        self.review["plan_id"] = "plan-a"
        self.check("plan:mismatch")
        self.verify["plan_id"] = "plan-a"
        self.check()
        self.check("plan:mismatch", "plan-b")
        self.review.pop("independent")
        self.check("review:independence")
        self.review["independent"] = True
        self.review["scope"] = "file"
        self.check("review:partial")
        self.review.pop("scope")
        self.check("review:partial")

    def test_plan_completion_and_archive(self):
        for states in (("pending",), ("skipped",), ("skipped", "done"), ("blocked",)):
            self.plan(states=states)
            self.snapshot("plan-a")
            self.check("plan:")
        self.plan(states=("done", "skipped"))
        self.snapshot("plan-a")
        self.check("plan:unexplained-skip")
        active = self.root / "docs/exec-plans/active/plan-a.json"
        plan = json.loads(active.read_text())
        plan["tasks"][1]["notes"] = "Optional check outside accepted scope"
        active.write_text(json.dumps(plan))
        self.snapshot("plan-a")
        self.check()
        self.plan(folder="completed")
        self.snapshot("plan-a")
        self.check("plan:missing-or-ambiguous")
        (self.root / "docs/exec-plans/active/plan-a.json").unlink()
        self.snapshot("plan-a")
        self.check()
        self.plan("plan-b")
        self.snapshot("plan-a")
        self.check("plan:mismatch")
        self.check("", "plan-a")

    def test_embedded_blockers_override_positive_labels(self):
        self.verify["failures"] = [{"id": "failed"}]
        self.check("incomplete:checks")
        self.verify.pop("failures")
        self.review["findings"] = [{"severity": "P1"}]
        self.check("review:findings")

    def test_explicit_self_review_is_never_approval(self):
        self.review["independent"] = False
        self.check("review:independence")

    def test_tracked_policy_and_report_changes_are_dirty(self):
        policy = self.root / ".gstack/qa-reports/config.json"
        policy.parent.mkdir(parents=True)
        policy.write_text("{}")
        self.snapshot()
        (policy.parent / "qa-report-new.md").touch()
        self.check()
        policy.write_text('{"changed":true}')
        self.check("stale:dirty")

    def test_modern_evidence_requires_identity_and_scope(self):
        self.review.pop("independent")
        self.check("review:independence")
        self.review["independent"] = True
        self.review.pop("scope")
        self.check("review:partial")
        self.plan()
        self.snapshot("plan-a")
        self.verify.pop("branch")
        self.git("switch", "-qc", "other")
        self.check("stale:branch")

    def test_large_status_and_git_errors_fail_closed(self):
        git = self.root / "git"
        self.env["PATH"] = str(self.root) + os.pathsep + self.env["PATH"]
        for behavior in ("exit 1", "printf '?? src/changed-%s\\0' {1..50000}"):
            git.write_text("#!/bin/bash\n" + behavior + "\n")
            git.chmod(0o755)
            result = subprocess.run(["bash", "-eo", "pipefail", "-c",
                                     'source "$1"; worktree_dirty "$2"', "test",
                                     PLUGIN / "hooks/lib/common.sh", self.root],
                                    capture_output=True, env=self.env, timeout=10)
            self.assertEqual(result.returncode, 0, result)

    def test_cross_commit_probe_requires_explicit_trust_and_clean_tree(self):
        probe = self.root / ".agents/skills/gstack/bin/gstack-wtree"
        probe.parent.mkdir(parents=True)
        probe.write_text("#!/bin/sh\necho H\n")
        probe.chmod(0o755)
        old = self.verify["commit"]
        self.snapshot()
        self.verify.update(commit=old, wtree="H")
        self.check("stale:commit")
        self.env["GSTACK_PATH"] = str(probe.parents[1])
        self.check()
        (self.root / "new").touch()
        self.check("stale:dirty")

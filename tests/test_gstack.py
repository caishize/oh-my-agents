"""Read-only gstack discovery and review reconciliation with isolated fixtures."""

import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class GstackTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.repo = self.home / "repo"
        self.repo.mkdir()
        self.env = {"PATH": os.environ["PATH"], "HOME": str(self.home),
                    "CODEX_HOME": str(self.home / "codex home")}
        self.git("init", "-q", "-b", "topic/fix")
        self.git("remote", "add", "origin", "git@github.com:org/app.git")

    def git(self, *args):
        return subprocess.check_output(["git", "-c", "user.name=test", "-c", "user.email=t@t", *args],
                                       cwd=self.repo, env=self.env, text=True).strip()

    def probe(self, command):
        return subprocess.check_output(
            ["bash", "-euc", 'source "$1"; gstack_detect && found=yes || found=no; ' + command,
             "_", ROOT / "hooks/lib/common.sh"], cwd=self.repo, env=self.env, text=True,
        ).strip()

    def test_absent_and_partial(self):
        query = 'echo "$found:$SLUG:$GSTACK_INSTALL_DIR:$GSTACK_CODEX_SKILLS"'
        self.assertEqual(self.probe(query), "no:org-app::")
        skill = self.repo / ".agents/skills/gstack-qa"
        skill.mkdir(parents=True)
        self.assertEqual(self.probe(query), "no:org-app::")
        (skill / "SKILL.md").touch()
        self.assertEqual(self.probe(query), "yes:org-app::gstack-qa")
        self.env["GSTACK_PROJECT_SLUG"] = ".."
        self.assertEqual(self.probe('echo "$GSTACK_PROJECTS:$GSTACK_TIMELINE"'), ":")

    def test_codex_links_and_untrusted_helpers(self):
        runtime = self.home / "runtime"
        (runtime / "bin").mkdir(parents=True)
        (runtime / "VERSION").write_text("1.111.0.0")
        helper = runtime / "bin/gstack-slug"
        helper.write_text("#!/bin/sh\ntouch EXECUTED\n")
        helper.chmod(0o755)
        skills = Path(self.env["CODEX_HOME"]) / "skills"
        skills.mkdir(parents=True)
        (skills / "gstack").symlink_to(runtime)
        (runtime / "SKILL.md").touch()
        (skills / "gstack-review").symlink_to(runtime)
        # A second host does not add Codex skills.
        old = self.home / ".claude/skills/gstack-qa"
        old.mkdir(parents=True)
        (old / "SKILL.md").touch()
        self.assertEqual(self.probe('echo "$GSTACK_INSTALL_DIR:$GSTACK_CODEX_SKILLS:${GSTACK_PATH:-}"'),
                         f"{skills}/gstack:gstack-review:")
        self.assertFalse((self.repo / "EXECUTED").exists())

    def test_state_root_and_local_qa(self):
        self.env.update(GSTACK_HOME="/other", GSTACK_STATE_ROOT=str(self.home / "state & |"))
        (self.repo / ".codex").mkdir()
        (self.repo / ".codex/integration.json").write_bytes((ROOT / "templates/integration.json").read_bytes())
        self.assertEqual(self.probe('echo "$GSTACK_PROJECTS:$GSTACK_QA_REPORTS"'),
                         f"{self.home}/state & |/projects/org-app:{self.repo}/.gstack/qa-reports")
        (self.repo / ".codex/integration.json").write_text('{"bridges":{"qa_reports":"evidence/qa-report-*.md"}}')
        self.assertEqual(self.probe('echo "$GSTACK_QA_REPORTS"'), f"{self.repo}/evidence")

    def test_current_review_only(self):
        self.git("commit", "-qm", "initial", "--allow-empty")
        tree = self.git("rev-parse", "HEAD^{tree}")
        log = self.home / ".gstack/projects/org-app/topic-fix-reviews.jsonl"
        log.parent.mkdir(parents=True)
        row = {"skill": "review", "status": "clean", "findings": [], "commit_full": self.git("rev-parse", "HEAD"),
               "wtree": tree, "completed": True, "converged": True, "review_binding": {"state": "verified",
               "branch_id": hashlib.sha256(b"topic/fix").hexdigest(), "start_wtree": tree, "end_wtree": tree}}
        log.write_text(json.dumps(row) + '\n{"skill":"edge-case-audit"}\n')
        self.assertEqual(json.loads(self.probe("gstack_review_evidence"))["status"], "clean")
        finding = {"fingerprint": "a.py:3:empty", "severity": "CRITICAL"}
        log.write_text(json.dumps({**row, "status": "issues_found", "findings": [finding]}))
        self.assertEqual(json.loads(self.probe("gstack_review_evidence"))["findings"], [finding])
        for changes in ({"status": "skipped"}, {"completed": False}, {"scope": "fix-range"},
                        {"commit_full": "stale"}, {"review_binding": {**row["review_binding"], "branch_id": "other"}}):
            with self.subTest(changes=changes):
                log.write_text(json.dumps(row) + "\n" + json.dumps({**row, **changes}))
                self.assertFalse(self.probe("gstack_review_evidence || true"))
        log.write_text(json.dumps(row) + "\n{")
        self.assertFalse(self.probe("gstack_review_evidence || true"))
        log.write_text(json.dumps(row))
        (self.repo / "dirty").touch()
        self.assertFalse(self.probe("gstack_review_evidence || true"))

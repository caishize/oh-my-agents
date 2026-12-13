"""Exercise the read-only lifecycle batch selector through its public CLI."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "scripts/batch.py"


def task(name, **opts):
    return dict(id="task-" + name, title=name, status="pending", files=[name],
                acceptance="touch MUST_NOT_RUN") | opts


class BatchTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.path = self.root / "plan.json"

    def batch(self, *tasks, slots=None, invalid=False, prefix="", **opts):
        plan = dict(id="plan-x", feature="x", created="2026-01-01T00:00:00Z",
                    status="active", tasks=tasks)
        original = json.dumps({**plan, **opts}).replace("{", "{" + prefix, 1)
        self.path.write_text(original)
        args = [] if slots is None else ["--slots", str(slots)]
        p = subprocess.run([sys.executable, str(SCRIPT), self.path, *args], cwd=self.root,
                           capture_output=True, text=True, timeout=5)
        self.assertEqual(self.path.read_text(), original)
        self.assertFalse((self.root / "MUST_NOT_RUN").exists())
        self.assertEqual(p.returncode, 2 if invalid else 0, p.stderr)
        if invalid:
            self.assertFalse(p.stdout)
            self.assertNotIn("Traceback", p.stderr)
        else:
            return json.loads(p.stdout)

    def test_capacity_and_dependencies(self):
        a, b, c = task("a"), task("b"), task("c", depends_on=["task-a"])
        self.assertEqual(self.batch(a, b)["ready"], ["task-a"])
        r = self.batch(c, a, b, task("d", phase=2), slots=4)
        self.assertEqual(r["ready"], ["task-a", "task-b"])
        self.assertEqual(r["blocked"], ["task-c", "task-d"])
        self.assertFalse(r["complete"])
        a["status"] = "skipped"
        self.assertFalse(self.batch(a, c)["ready"])
        a["status"] = "done"
        self.assertEqual(self.batch(a, c)["ready"], ["task-c"])
        self.assertTrue(self.batch(a, task("z", status="skipped"))["complete"])

    def test_resume_reserves_slot_and_files(self):
        tasks = [task("a"), task("b", status="in-progress", context_files=["a"]), task("c")]
        self.assertFalse(self.batch(*tasks)["ready"])
        r = self.batch(*tasks, slots=2)
        self.assertEqual(r["resume"], ["task-b"])
        self.assertEqual(r["ready"], ["task-c"])
        self.assertEqual(r["blocked"], ["task-a"])

    def test_write_write_and_read_write_conflicts(self):
        (self.root / "link").symlink_to("src")
        r = self.batch(task("a", files=["src"], context_files=["README"]),
                       task("b", files=["link/file"]), task("c", files=["README"]),
                       task("d", context_files=["./SRC/sub"]), task("e", files=[]),
                       task("f", context_files=["README"]), slots=8)
        self.assertEqual(r["ready"], ["task-a", "task-f"])
        self.assertEqual(self.batch(task("a", files=[]), task("b"), slots=2)["ready"], ["task-a"])

    def test_no_implicit_completion_or_missing_acceptance(self):
        r = self.batch(task("a", status="blocked"), task("b", acceptance=" "), task("c", phase=2))
        self.assertFalse(r["ready"])
        self.assertFalse(r["complete"])
        self.assertEqual(len(r["reasons"]), 3)

    def test_invalid_graph_and_inputs(self):
        a = task("a")
        for tasks in ([], [a, a], [task("b", depends_on=["task-x"])],
                      [task("b", depends_on=["task-c"]), task("c", depends_on=["task-b"])],
                      [task("a", phase=2), task("b", depends_on=["task-a"])],
                      [a, task("b", phase=2, status="in-progress")],
                      [task("a", status="done", depends_on=["task-b"]), task("b")],
                      [task("a", status="done", acceptance="")],
                      [task("a", status="in_progress")], [task("a", files="bad")],
                      [task("a", phase=True)], [None]):
            with self.subTest(tasks=tasks):
                self.batch(*tasks, invalid=True)
        self.batch(a, slots=0, invalid=True)
        self.batch(a, status="stalled", invalid=True)
        self.batch(a, prefix='"status":"abandoned",', invalid=True)

    def test_unsafe_paths(self):
        (self.root / "outside").symlink_to(self.root.parent)
        for path in ("../shared", "/tmp/other", "C:\\temp", "outside/file", "src/*", ""):
            with self.subTest(path=path):
                self.batch(task("a", context_files=[path]), invalid=True)

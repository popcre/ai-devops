import tempfile
import unittest
from pathlib import Path

from tools.repo_knowledge.snapshot import digest, stage_case, write


class SnapshotTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        base = Path(temp.name)
        self.case = base / "inputs" / "task"
        self.root = base / "subject"
        self.case.mkdir(parents=True)
        self.root.mkdir()
        (base / "answers.txt").write_text("private")
        (self.case / "prompt.txt").write_text("ordinary task")

    def test_single_case(self):
        write(self.case, "data/example.csv", b"x")
        stage_case(self.root, "app", self.case)
        self.assertEqual([p.name for p in self.root.rglob("*") if p.is_file()],
                         ["example.csv"])
        before = digest(self.root)
        (self.root / "app/data/example.csv").write_bytes(b"y")
        self.assertNotEqual(digest(self.root), before)

    def test_no_overrides(self):
        for path in ("../escape", "C:/absolute", "/absolute", "a/.git/config"):
            with self.assertRaises(ValueError):
                write(self.root, path, b"")
        for name in ("AGENTS.md", ".env", "CLAUDE.md", "GEMINI.md"):
            bad = self.case / name
            bad.write_bytes(b"")
            with self.assertRaises(ValueError):
                stage_case(self.root, "app", self.case)
            bad.unlink()

    def test_no_linked_answers(self):
        path = self.case / "linked.txt"
        path.hardlink_to(self.case.parent.parent / "answers.txt")
        with self.assertRaises(ValueError):
            stage_case(self.root, "app", self.case)

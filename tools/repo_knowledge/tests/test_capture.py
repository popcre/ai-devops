import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from tools.repo_knowledge import capture as c

REV = "a" * 40
NOTE = dict(decision="app.contact", revision=REV, provenance="owner ruling",
            consequence="recheck relationship before use", sensitivity="private",
            disposition="pending")


class Recovery(unittest.TestCase):
    def setUp(self):
        home = tempfile.TemporaryDirectory()
        self.addCleanup(home.cleanup)
        self.home = Path(home.name)
        for context in (patch.dict(os.environ, {"LOCALAPPDATA": home.name}),
                        patch.object(Path, "home", return_value=self.home),
                        patch.object(c.catalog, "identity", return_value=("app", "test")),
                        patch.object(c.catalog, "git", return_value="test")):
            context.start()
            self.addCleanup(context.stop)

    def save(self, **updates):
        return c.save(self.home / "old", "42", "buyer", "alice", dict(NOTE, **updates))

    def load(self, revision=REV, delivery=None):
        return c.resume(self.home / "new", "42", "buyer", revision, delivery)

    def test_crash_and_isolation(self):
        with self.assertRaises(ValueError):
            self.save(provenance="password=do-not-store")
        event = self.save()
        folder = c.private_dir("app", "42")
        (folder / "crash.pending").write_bytes(b"{")
        self.assertIn("interrupted write", self.load()["problems"])
        self.assertIn("stale", self.load("b" * 40)["problems"])
        self.assertFalse(c.resume(self.home, "42", "other", REV)["pending"])
        self.save(consequence="conflicting correction")
        self.assertIn("conflict", self.load()["problems"])
        target = folder / (event["event"] + ".json")
        obj = json.loads(target.read_bytes())
        obj["event"]["principal"] = "someone-else"
        obj["checksum"] = c.sha(c.packed(obj["event"]))
        target.write_bytes(c.packed(obj))
        with self.assertRaises(ValueError):
            self.load()

    def test_resume(self):
        old = self.save()
        self.assertEqual(self.load()["pending"][0]["consequence"], NOTE["consequence"])
        self.save(disposition="transferred", resolves=[old["event"]])
        self.assertFalse(self.load()["pending"])

    def test_revoked_or_stale_resume_never_replays_private_content(self):
        saved = self.save()
        with patch.object(c, "private_dir", side_effect=AssertionError("access revoked")):
            self.assertEqual(self.load(None)["pending"], [])
        stale = self.load("b" * 40)
        self.assertEqual(stale["status"], "incomplete")
        self.assertEqual(stale["pending"][0]["id"], saved["event"])
        self.assertNotIn(NOTE["consequence"], json.dumps(stale))
        self.assertEqual(self.load()["pending"][0]["consequence"], NOTE["consequence"])

    def test_delivery_recovery(self):
        d = dict(destination="staff", intent="action", artifact="a"*64,
                 grant="grant1", rules="rev1", outcome="passed")
        self.save(delivery=d)
        self.assertIn("revalidate delivery", self.load()["problems"])
        self.assertFalse(self.load(delivery=d)["problems"])
        for key in d:
            self.assertTrue(self.load(delivery={**d, key: "changed"})["problems"])

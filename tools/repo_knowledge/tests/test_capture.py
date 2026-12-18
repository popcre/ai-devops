import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from tools.repo_knowledge import capture as c

REV = "a" * 40
COMPANY = "c" * 40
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

    def test_pending_count_tracks_currently_authorized_unresolved_notes(self):
        from tools.repo_knowledge import context
        with patch.object(context, "APPS", {"app"}), \
                patch.object(c, "current_revision", return_value=REV), \
                patch.object(c, "company_revision", return_value=COMPANY):
            event = self.save()
            self.assertEqual(c.pending_count(self.home / "old"), 1)
            self.save(disposition="transferred", resolves=[event["event"]])
            self.assertEqual(c.pending_count(self.home / "old"), 0)
            with patch.object(c, "current_revision", return_value=None):
                self.assertIsNone(c.pending_count(self.home / "old"))
            with patch.object(c, "company_revision", return_value=""):
                self.assertIsNone(c.pending_count(self.home / "old"))
            with patch.object(c, "company_revision", side_effect=OSError("unavailable")):
                self.assertIsNone(c.pending_count(self.home / "old"))

    def test_pending_count_does_not_create_private_storage(self):
        from tools.repo_knowledge import context
        with patch.object(context, "APPS", {"app"}), \
                patch.object(c, "current_revision", return_value=REV), \
                patch.object(c, "company_revision", return_value=COMPANY):
            self.assertEqual(c.pending_count(self.home / "old"), 0)
            self.assertFalse((self.home / "pop-engineering-knowledge").exists())

    def test_revoked_or_stale_resume_never_replays_private_content(self):
        saved = self.save()
        with patch.object(c, "private_dir", side_effect=AssertionError("access revoked")):
            self.assertEqual(self.load(None)["pending"], [])
        stale = self.load("b" * 40)
        self.assertEqual(stale["status"], "incomplete")
        self.assertEqual(stale["pending"][0]["id"], saved["event"])
        self.assertNotIn(NOTE["consequence"], json.dumps(stale))
        self.assertEqual(self.load()["pending"][0]["consequence"], NOTE["consequence"])

    def test_company_access_and_revision_are_required_even_for_app_labels(self):
        from tools.repo_knowledge import context
        with patch.object(context, "APPS", {"app"}), patch.object(context, "company_root"), \
                patch.object(context, "official_head", return_value=("c"*40, "company")) as head:
            event = self.save()
            self.assertEqual(self.load()["pending"][0]["consequence"], NOTE["consequence"])
            head.side_effect = PermissionError()
            self.assertEqual(self.load()["pending"], [{"id": event["event"]}])
            with self.assertRaises(ValueError):
                self.save(disposition="withdrawn", resolves=[event["event"]])
            offline = self.save()
            head.side_effect = None
            head.return_value = ("d"*40, "company")
            self.assertNotIn(NOTE["consequence"], json.dumps(self.load()))
            head.return_value = ("c"*40, "company")
            rows = {r["id"]: r for r in self.load()["pending"]}
            self.assertEqual(rows[event["event"]]["consequence"], NOTE["consequence"])
            self.assertEqual(rows[offline["event"]], {"id": offline["event"]})

    def test_delivery_recovery(self):
        d = dict(destination="staff", intent="action", artifact="a"*64,
                 grant="grant1", rules="rev1", outcome="passed")
        self.save(delivery=d)
        self.assertIn("revalidate delivery", self.load()["problems"])
        self.assertFalse(self.load(delivery=d)["problems"])
        for key in d:
            self.assertTrue(self.load(delivery={**d, key: "changed"})["problems"])

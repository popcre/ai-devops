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
                patch.object(c, "official_revision", return_value=REV), \
                patch.object(c, "company_revision", return_value=COMPANY):
            event = self.save()
            self.assertEqual(c.pending_count(self.home / "old"), 1)
            self.save(disposition="transferred", resolves=[event["event"]])
            self.assertEqual(c.pending_count(self.home / "old"), 0)
            with patch.object(c, "official_revision", return_value=None):
                self.assertIsNone(c.pending_count(self.home / "old"))
            with patch.object(c, "company_revision", return_value=""):
                self.assertIsNone(c.pending_count(self.home / "old"))
                self.assertEqual(self.load()["pending"], [])
            with patch.object(c, "company_revision", side_effect=OSError("unavailable")):
                self.assertIsNone(c.pending_count(self.home / "old"))

    def test_pending_count_does_not_create_private_storage(self):
        from tools.repo_knowledge import context
        with patch.object(context, "APPS", {"app"}), \
                patch.object(c, "official_revision", return_value=REV), \
                patch.object(c, "company_revision", return_value=COMPANY):
            self.assertEqual(c.pending_count(self.home / "old"), 0)
            self.assertFalse((self.home / "pop-engineering-knowledge").exists())

    def test_revoked_resume_withholds_and_moved_source_requires_recheck(self):
        saved = self.save()
        with patch.object(c, "private_dir", side_effect=AssertionError("access revoked")):
            self.assertEqual(self.load(None)["pending"], [])
        stale = self.load("b" * 40)
        self.assertEqual(stale["status"], "incomplete")
        self.assertEqual(stale["pending"][0]["id"], saved["event"])
        self.assertEqual(stale["pending"][0]["consequence"], NOTE["consequence"])
        self.assertIn("recheck", stale["pending"][0])
        self.assertNotIn("recheck", self.load()["pending"][0])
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
            moved = {r["id"]: r for r in self.load()["pending"]}
            self.assertIn("recheck", moved[event["event"]])
            self.assertEqual(moved[offline["event"]], {"id": offline["event"]})
            head.return_value = ("c"*40, "company")
            rows = {r["id"]: r for r in self.load()["pending"]}
            self.assertEqual(rows[event["event"]]["consequence"], NOTE["consequence"])
            self.assertEqual(rows[offline["event"]], {"id": offline["event"]})

    def test_two_month_task_survives_unrelated_commits_and_stays_closed(self):
        from tools.repo_knowledge import context
        with patch.object(context, "APPS", {"app"}), \
                patch.object(c, "company_revision") as company, \
                patch.object(c, "official_revision") as head:
            company.return_value = COMPANY
            event = self.save()
            for n in range(1, 60):
                revision, company.return_value = f"{n:040x}", f"{n + 100:040x}"
                head.return_value = revision
                row, = self.load(revision)["pending"]
                self.assertEqual(row["consequence"], NOTE["consequence"])
                self.assertIn("recheck", row)
                self.assertEqual(c.pending_count(self.home / "old"), 1)
            self.save(disposition="transferred", revision=revision, resolves=[event["event"]])
            company.return_value = head.return_value = "e" * 40
            self.assertFalse(self.load("e" * 40)["pending"])
            self.assertEqual(c.pending_count(self.home / "old"), 0)

    def test_moved_note_drops_old_delivery_proof(self):
        d = dict(destination="staff", intent="action", artifact="a"*64,
                 grant="grant1", rules="rev1", outcome="passed")
        self.save(delivery=d)
        result = self.load("b" * 40, d)
        self.assertNotIn("delivery", result["pending"][0])
        self.assertIn("stale", result["problems"])

    def test_task_branch_uses_live_official_revision(self):
        with patch.object(c.catalog, "git", return_value=REV + "\tHEAD\n"):
            self.assertEqual(c.official_revision(self.home), REV)
        for bad in ("", "nonsense", REV + "\trefs/heads/x"):
            with patch.object(c.catalog, "git", return_value=bad):
                self.assertIsNone(c.official_revision(self.home))
        with patch.object(c.catalog, "git", side_effect=OSError()):
            self.assertIsNone(c.official_revision(self.home))

    def test_delivery_proof_still_needs_the_official_checkout(self):
        with patch.object(c, "official_revision", return_value=REV), patch.object(c.catalog, "git") as git:
            git.return_value = REV + "\n"
            self.assertEqual(c.current_revision(self.home), REV)
            git.return_value = "b" * 40
            self.assertIsNone(c.current_revision(self.home))

    def test_task_branch_withholds_delivery_on_resume_and_startup(self):
        from tools.repo_knowledge import context
        d = dict(destination="staff", intent="action", artifact="a"*64,
                 grant="grant1", rules="rev1", outcome="passed")
        self.save(delivery=d)
        with patch.object(c, "official_revision", return_value=REV), \
                patch.object(c.catalog, "git", return_value="b" * 40), \
                patch.object(context, "resolve", return_value={}):
            startup = context.startup(self.home, "prompt", "42", "buyer")
            for result in (self.load(delivery=d), startup["recovery"]):
                row, = result["pending"]
                self.assertEqual(row["consequence"], NOTE["consequence"])
                self.assertNotIn("delivery", row)
                self.assertIn("revalidate delivery", result["problems"])

    @patch.object(c.catalog, "git", return_value=REV)
    def test_delivery_recovery(self, git):
        d = dict(destination="staff", intent="action", artifact="a"*64,
                 grant="grant1", rules="rev1", outcome="passed")
        self.save(delivery=d)
        self.assertIn("revalidate delivery", self.load()["problems"])
        result = self.load(delivery=d)
        self.assertFalse(result["problems"])
        self.assertEqual(result["pending"][0]["delivery"], d)
        for key in d:
            self.assertTrue(self.load(delivery={**d, key: "changed"})["problems"])

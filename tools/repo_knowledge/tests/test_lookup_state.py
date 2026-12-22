"""When a session looks up again, and what it says when a lookup could not finish."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

from tools.repo_knowledge import capture, catalog, context, retrieve

MATCH = {"status": "matched", "mode": "hybrid", "decisions": [],
         "hits": [{"repo": "demo", "rel_path": "docs/a.md", "anchor": "x", "section": "X", "digest": "1"}]}


class LookupState(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        for patcher in (mock.patch.object(capture, "private_base", return_value=self.root / "state/notes"),
                        mock.patch.object(catalog, "git", return_value=str(self.root)),
                        mock.patch.object(context, "startup_project", return_value="oracle"),
                        mock.patch.object(context, "unmerged_records", return_value=[]),
                        mock.patch.object(capture, "pending_count", return_value=0)):
            patcher.start()
            self.addCleanup(patcher.stop)

    def ask(self, prompt, result, session="s"):
        event = {"hook_event_name": "UserPromptSubmit", "cwd": str(self.root), "session_id": session, "prompt": prompt}
        with mock.patch.object(context, "resolve", return_value=json.loads(json.dumps(result))) as lookup:
            return context.prompt_context(self.root, event), lookup.called

    def test_a_failed_first_lookup_is_retried_and_says_so(self):
        failed = retrieve.incomplete("private detail", "access")
        self.assertIn(context.NOT_CHECKED, self.ask("show vessel arrival dates", failed)[0])
        self.assertNotIn("private detail", self.ask("show vessel arrival dates", failed)[0])
        text, _ = self.ask("show vessel arrival dates", MATCH)
        self.assertIn("docs/a.md", text)
        self.assertIn("ai-kb record", text)  # the first successful note is the full one

    def test_three_failures_wait_and_then_recover(self):
        failed = retrieve.incomplete("x")
        for _ in range(3):
            self.assertTrue(self.ask("show vessel arrival dates", failed)[1])
        self.assertEqual((None, False), self.ask("show vessel arrival dates", MATCH))
        later = capture.time.time() + capture.RETRY_WAIT + 1
        with mock.patch.object(capture.time, "time", return_value=later):
            self.assertTrue(self.ask("show vessel arrival dates", failed)[1])
        with mock.patch.object(capture.time, "time", return_value=later + capture.RETRY_WAIT + 1):
            self.assertIn("docs/a.md", self.ask("show vessel arrival dates", MATCH)[0])

    def test_a_killed_lookup_counts_as_a_failure(self):
        self.assertIsNotNone(capture.lookup_due(self.root, "s", "show vessel arrival dates"))  # no outcome saved
        self.assertEqual(2, capture.lookup_due(self.root, "s", "yes go ahead")["failures"])

    def test_a_later_task_gets_only_new_pointers(self):
        self.ask("explain licensing royalty reports", MATCH)
        self.assertEqual((None, False), self.ask("yes go ahead and do it now", MATCH))
        self.assertEqual((None, False), self.ask("explain licensing royalty reports", MATCH))
        self.assertEqual((None, True), self.ask("fix vessel arrival dates", MATCH))  # already given
        changed = {**MATCH, "hits": [{**MATCH["hits"][0], "digest": "2"}]}
        text, _ = self.ask("rename customer invoice column", changed)
        self.assertIn("docs/a.md", text)
        self.assertNotIn("ai-kb record", text)
        self.assertIn(context.NOT_CHECKED, self.ask("archive old sample photos", retrieve.incomplete("x"))[0])

    def test_no_match_is_an_answer_but_keeps_its_own_words(self):
        text, _ = self.ask("sing purple weather songs", retrieve.incomplete("x", "no_match"))
        self.assertIn("No verified section match", text)
        self.assertEqual((None, False), self.ask("thanks now go ahead", MATCH))
        self.assertIn("contested", self.ask("sing purple weather songs", retrieve.incomplete("x", "disputed"), "t")[0])

    def test_state_never_holds_the_prompt(self):
        self.ask("explain licensing royalty reports", MATCH)
        saved = "".join(p.read_text(encoding="utf-8") for p in self.root.rglob("startup-seen/*"))
        self.assertIn("answered", saved)
        self.assertNotIn("royalty", saved)

    def test_an_unreadable_state_file_looks_up_again(self):
        self.ask("explain licensing royalty reports", MATCH)
        for path in self.root.rglob("startup-seen/*"):
            path.write_text("", encoding="utf-8")
        self.assertIn("docs/a.md", self.ask("explain licensing royalty reports", MATCH)[0])


class Reasons(unittest.TestCase):
    def test_nothing_found_and_disputed_are_different_answers(self):
        row = {"id": "demo.a", "scope": "vessel-dates", "status": "disputed", "terms": ["vessel dates"], "bindings": [],
               "exception_to": [], "supersedes": [], "source": "docs/a.md#a"}
        with mock.patch.object(catalog, "validate"):
            self.assertEqual("disputed", retrieve.select([row], "vessel dates")["reason"])
            self.assertEqual("no_match", retrieve.select([row], "purple weather")["reason"])
        self.assertFalse(retrieve.answered({"status": "incomplete"}))  # unlabelled means could not check

    def test_a_missing_company_folder_is_not_called_revoked(self):
        with tempfile.TemporaryDirectory() as directory, \
                mock.patch.object(catalog, "identity", return_value=("oracle", "app")), \
                mock.patch.object(context, "official", return_value=[]), \
                mock.patch.object(context, "official_head", return_value=("a" * 40, "app")), \
                mock.patch.object(context, "ensure_commit"):
            for engine in ("direct", "hybrid"):
                result = context.resolve(Path(directory), "vessel dates", engine=engine,
                                         shared=Path(directory) / "missing")
                self.assertEqual("company_missing", result["reason"], engine)
                self.assertNotIn("revoked", json.dumps(result))


class Command(unittest.TestCase):
    def run_kb(self, *args, cwd, data):
        return subprocess.run([sys.executable, str(catalog.ROOT / "bin/ai-kb"), *args], cwd=cwd, input=data,
                              capture_output=True, env={**os.environ, "GIT_CEILING_DIRECTORIES": str(Path(cwd).parent)})

    def test_prompt_is_silent_outside_a_registered_repository(self):
        with tempfile.TemporaryDirectory() as directory:
            event = {"hook_event_name": "UserPromptSubmit", "cwd": directory, "prompt": "show vessel arrival dates"}
            for data in (json.dumps(event).encode(), b"x" * (context.MAX_EVENT + 1)):
                done = self.run_kb("prompt", cwd=directory, data=data)
                self.assertEqual((0, b""), (done.returncode, done.stdout))

    def test_brief_exits_three_when_it_could_not_check(self):
        with tempfile.TemporaryDirectory() as directory:
            for args in (("init", "-q"), ("remote", "add", "origin", "https://github.com/popcre/not-registered-here")):
                subprocess.run(["git", "-C", directory, *args], check=True, capture_output=True)
            done = self.run_kb("brief", "--repo", directory, cwd=directory, data=b"vessel dates")
            self.assertEqual(3, done.returncode, done.stderr)
            self.assertEqual("incomplete", json.loads(done.stdout)["status"])


if __name__ == "__main__":
    unittest.main()

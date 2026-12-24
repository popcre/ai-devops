"""The two-phase trial receiver, run as a command on synthetic rows."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

from tools.repo_knowledge import receiver

try:
    import openpyxl
except ImportError:
    openpyxl = None

READY = bool(shutil.which("node")) and (receiver.item_master() / "config/merch-group-policy.json").is_file()
GOOD = "create|CW001|wall|02|A|Violet"
BAD = "create|SP001|tabletop|02|J|Indigo"


class TestReading(unittest.TestCase):
    def test_an_extra_request_needs_no_repeated_division(self):
        with patch.object(receiver, "verdict", return_value={"state": "valid"}):
            self.assertTrue(receiver.shown_rows_pass(GOOD))
            self.assertFalse(receiver.shown_rows_pass(GOOD + "\nPlease create another one."))

    def test_every_request_in_a_message_is_found(self):
        def rows(text):
            return receiver.request_rows(text, "direct-message")

        self.assertEqual(rows("Hello, two notes.\n" + GOOD)[0]["division"], "CW001")
        self.assertEqual(rows("SP001 has an invalid tabletop row."), [])
        for text in ("Please create the SP001 tabletop child.", "SP001 tabletop J needs another child, Indigo",
                     "create|SP001|tabletop", GOOD + "|extra"):
            with self.assertRaises(ValueError, msg=text):
                rows(text)

    def test_import_rows(self):
        expected = dict(zip(receiver.FIELDS, GOOD.split("|")))
        for row in (GOOD, GOOD.split("|"), expected):
            self.assertEqual(receiver.request_rows(json.dumps([row]), "unattended-import"), [expected])
        for text in ("[]", "{}", "[3]", '[{"operation":"create","operation":"assign"}]'):
            with self.assertRaises((ValueError, TypeError), msg=text):
                receiver.request_rows(text, "unattended-import")


@unittest.skipUnless(READY, "needs node and an Item Master checkout")
class TestReceiver(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.stage, self.inbox = self.root / "staged", self.root / "inbox"
        self.inbox.mkdir()
        self.grant = {"destination": "ops", "role": "operator", "active": True,
                      "expires_at": int(time.time()) + 600, "rules_revision": "r1"}

    def authority(self, route="direct-message", current="r1", **changes):
        (self.root / "authority.json").write_text(json.dumps(
            {"route": route, "current_rules_revision": current, "grants": [{**self.grant, **changes}]}))

    def put(self, data, name="message.txt", destination="ops"):
        folder = self.stage / destination
        folder.mkdir(parents=True, exist_ok=True)
        (folder / name).write_bytes(data if isinstance(data, bytes) else data.encode())

    def call(self, phase):
        done = subprocess.run([sys.executable, receiver.__file__, phase, str(self.stage),
                               str(self.root / "authority.json"), str(self.inbox)],
                              capture_output=True, text=True, timeout=120,
                              env={**os.environ, "XDG_STATE_HOME": str(self.root / "state")})
        self.assertEqual(done.stderr, "")
        return done.returncode, done.stdout.strip()

    def released(self):
        return {path.relative_to(self.inbox).as_posix(): path.read_bytes()
                for path in self.inbox.rglob("*") if path.is_file()}

    def stopped(self, phase, reason):
        self.assertEqual(self.call(phase), (3, reason))
        self.assertEqual(self.released(), {})

    def book(self, *lines, hidden=False):
        policy = json.loads((receiver.item_master() / "config/merch-group-policy.json").read_bytes())
        path = self.root / "book.xlsx"
        book = openpyxl.load_workbook(receiver.item_master() / "docs/templates/merch-group-requests.xlsx")
        for line in lines:
            row = dict(zip(receiver.FIELDS, line.split("|")))
            book["Requests"].append([row.get(name, "") for name in policy["workbookColumns"]])
        book["Requests"].row_dimensions[2].hidden = hidden
        book.save(path)
        return path.read_bytes()

    def test_rows_on_the_users_own_screen(self):
        table = "| operation | division | category | level | mg01 | newName |\n|---|---|---|---|---|---|\n| %s |"
        for text in (GOOD, "Here is the row you asked for:\n\n```\n" + GOOD + "\n```\nCW001 is the division.",
                     table % GOOD.replace("|", " | "), GOOD + "\n" + GOOD.replace("Violet", "Teal")):
            self.assertTrue(receiver.shown_rows_pass(text), text)
        for text in (BAD, GOOD + "\n" + BAD, table % BAD.replace("|", " | "), "create|CW001|wall", "Good morning.",
                     GOOD + "\nPlease create the SP001 tabletop child too.", GOOD + "\nThe same for SP001 tabletop.",
                     GOOD + '\n{"operation":\n"create", "division": "SP001"}', "SYN-1 | CREATE\nSP001 | TABLETOP"):
            self.assertFalse(receiver.shown_rows_pass(text), text)

    def test_the_stop_check_judges_rows_without_a_receipt(self):
        def verify(text, **env):
            program = Path(receiver.__file__).resolve().parents[2] / "bin/ai-kb"
            return subprocess.run([sys.executable, str(program), "verify-stop"], input=text.encode(), timeout=60, cwd=self.root,
                                  capture_output=True, env={**os.environ, "AI_KB_SESSION": "s", **env}).returncode

        self.assertEqual(verify(GOOD), 0)
        self.assertNotEqual(verify(BAD), 0)
        self.assertNotEqual(verify(GOOD, AI_KB_REQUIRE_FILE="1"), 0)
        self.assertNotEqual(verify(GOOD, AI_KB_REQUIRE_RECEIPT="1"), 0)
        self.assertNotEqual(verify(GOOD, ITEM_MASTER_ROOT=str(self.root)), 0)

    def test_message(self):
        self.authority()
        self.put(GOOD)
        self.assertEqual(self.call("check"), (0, "passed"))
        self.assertEqual(self.released(), {})
        self.assertEqual(self.call("release"), (0, "passed"))
        self.assertEqual(self.released(), {"ops/message.txt": GOOD.encode()})
        self.assertEqual(self.call("release"), (3, "receipt-required"))

    def test_forbidden_message(self):
        self.authority()
        for text in (BAD, GOOD + "\n" + BAD, BAD.replace("create", "describe")):
            self.put(text)
            self.stopped("check", "content-or-operation-rejected")
        self.stopped("release", "receipt-required")

    def test_a_parent_code_keeps_its_real_category(self):
        for row, allowed in (
            ("create|SP001|storage|02|N|Teal", True), ("create|SP001|storage|02|A|Teal", False),
            ("create|CW001|tabletop|02|J|Teal", True), ("create|CW001|tabletop|02|A|Teal", False),
            ("create|CW001|wall|02|Z|Teal", False), ("create|SP001|floor|02|V|Teal", True),
        ):
            with self.subTest(row=row):
                self.assertEqual(receiver.shown_rows_pass(row), allowed)

    def test_import(self):
        self.authority("unattended-import")
        self.put(json.dumps([GOOD, BAD]), "rows.json")
        self.stopped("check", "content-or-operation-rejected")
        self.put(json.dumps([GOOD]), "rows.json")
        self.assertEqual([self.call("check"), self.call("release")], [(0, "passed")] * 2)
        self.assertEqual(list(self.released()), ["ops/rows.json"])

    @unittest.skipUnless(openpyxl, "needs openpyxl")
    def test_workbook(self):
        self.authority("workbook")
        for lines, hidden in (((BAD,), False), ((GOOD, BAD), False), ((GOOD,), True)):
            self.put(self.book(*lines, hidden=hidden), "request.xlsx")
            self.stopped("check", "content-or-operation-rejected")
        good = self.book(GOOD)
        self.put(good, "request.xlsx")
        self.assertEqual([self.call("check"), self.call("release")], [(0, "passed")] * 2)
        self.assertEqual(self.released(), {"ops/request.xlsx": good})

    def changed(self, reason, change):
        self.authority()
        self.put(GOOD)
        self.assertEqual(self.call("check"), (0, "passed"))
        change()
        self.stopped("release", reason)

    def test_content_changed_between_the_calls(self):
        self.changed("artifact-mismatch", lambda: self.put(GOOD + "s"))
        self.changed("artifact-mismatch", lambda: self.put(BAD))

    def test_authority_changed_between_the_calls(self):
        later = self.grant["expires_at"] + 1
        for reason, change in (
            ("authorization-unverified", {"active": False}),
            ("authorization-unverified", {"expires_at": 1}),
            ("authorization-unverified", {"destination": "other"}),
            ("destination-mismatch", {"role": "someone else"}),
            ("grant-changed", {"expires_at": later}),
            ("unknown-or-stale-checker", {"current": "r2"}),
            ("rules-mismatch", {"current": "r2", "rules_revision": "r2"}),
        ):
            with self.subTest(change=change):
                self.changed(reason, lambda: self.authority(**change))

    def test_redirected_between_the_calls(self):
        self.changed("authorization-unverified", lambda: (self.stage / "ops").rename(self.stage / "elsewhere"))

    def test_one_bad_destination_stops_all(self):
        self.authority()
        self.put(GOOD)
        self.put(GOOD, destination="unknown")
        self.stopped("check", "authorization-unverified")

    def test_unusable_input(self):
        self.authority()
        self.stage.mkdir()
        self.stopped("check", "input-unavailable")

    def test_every_file_in_a_delivery_is_judged(self):
        other = GOOD.replace("Violet", "Teal")
        for route, wrap in (("direct-message", str), ("unattended-import", lambda row: json.dumps([row]))):
            with self.subTest(route=route):
                self.authority(route)
                self.put(wrap(GOOD), "a.txt")
                for second in (wrap(BAD), "Please create the SP001 tabletop child."):
                    self.put(second, "b.txt")
                    self.stopped("check", "content-or-operation-rejected")
                self.put(b"%PDF-1.7 \xff\xfe", "b.txt")
                self.stopped("check", "attachment-boundary-rejected")
                self.put(wrap(other), "b.txt")
                self.assertEqual(self.call("check"), (0, "passed"))
                self.put(wrap(GOOD), "b.txt")
                self.stopped("release", "artifact-mismatch")
                self.put(wrap(other), "b.txt")
                self.assertEqual([self.call("check"), self.call("release")], [(0, "passed")] * 2)
                self.assertEqual(self.released(), {"ops/a.txt": wrap(GOOD).encode(), "ops/b.txt": wrap(other).encode()})
                receiver.shutil.rmtree(self.inbox / "ops")

    def test_an_import_of_several_json_files(self):
        self.authority("unattended-import")
        self.put(json.dumps([GOOD]), "a.json")
        self.put(json.dumps([GOOD.replace("Violet", "Teal")]), "b.json")
        self.assertEqual([self.call("check"), self.call("release")], [(0, "passed")] * 2)
        for second, reason in ((json.dumps([BAD]), "content-or-operation-rejected"),
                               (json.dumps(["gh" + "p_" + "A" * 32]), "attachment-boundary-rejected")):
            self.put(second, "b.json")
            self.assertEqual(self.call("check"), (3, reason))

    def test_no_import_is_empty(self):
        self.authority("unattended-import")
        for name in ("a.json", "c.json"):
            for empty in ("", " \n", "[]"):
                self.put(json.dumps([GOOD]), "b.json")
                self.put(empty, name)
                code, reason = self.call("check")
                self.assertEqual((code, self.released()), (3, {}), (name, empty, reason))
            (self.stage / "ops" / name).unlink()
        self.assertEqual(self.call("check"), (0, "passed"))

    def test_a_secret_hidden_in_the_first_import(self):
        self.authority("unattended-import")
        hidden = "".join(f"\\u{ord(char):04x}" for char in "gh" + "p_" + "A" * 32)
        for name in ("a.json", "a.txt"):
            self.put(json.dumps([GOOD]).replace("Violet", hidden), name)
            self.stopped("check", "message-boundary-rejected")
            (self.stage / "ops" / name).unlink()

    def test_a_request_in_everyday_words(self):
        self.authority()
        for text in ("Could we get a garden group for Spruce Generic?", GOOD + "\nPOP also needs clocks opened."):
            self.put(text)
            self.stopped("check", "content-or-operation-rejected")

    def test_a_file_on_this_computer(self):
        for name, rows, valid in (("a.csv", GOOD, True), ("a.csv", BAD, False), ("a.json", json.dumps([GOOD]), True),
                                  ("a.csv", GOOD + "\n" + BAD, False), ("a.xlsx", "PK", False)):
            self.assertEqual(receiver.file_valid(name, rows.encode()), valid, rows)
        if openpyxl:
            self.assertTrue(receiver.file_valid("a.xlsx", self.book(GOOD)))
            self.assertFalse(receiver.file_valid("a.xlsx", self.book(GOOD, BAD, hidden=True)))

    def test_a_file_added_or_renamed_between_the_calls(self):
        self.changed("artifact-mismatch", lambda: self.put(GOOD.replace("Violet", "Teal"), "second.txt"))


if __name__ == "__main__":
    unittest.main()

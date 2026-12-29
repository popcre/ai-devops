"""Merchandise requests written in everyday words. Every phrasing here is synthetic."""

import json
from pathlib import Path
import re
import tempfile
import unittest
from unittest.mock import patch

from tools.repo_knowledge import before_tool, delivery, receiver
from tools.repo_knowledge.worded_request import DIVISION, PRODUCT, worded_request

DIVISIONS = ("POP", "POP Creations", "Spruce Licensed", "Spruce Generic", "generic Spruce", "Edge Home", "CW001",
             "SP001", "EH001", "the licensed division", "pop")
PRODUCTS = ("wall art", "Wall Decor", "tabletop", "table-top decor", "clocks", "storage", "workspace", "work space",
            "stationery", "floor coverings", "flooring", "garden", "plaque", "framed", "Stretched/Box", "photo frames",
            "soft storage", "desk accessories", "Block type", "Functional type", "perpetual calendar")
# {d} is a division and {p} a product.
ASKING = (
    "Please add a {p} group to {d}.", "Could you open {p} under {d}?", "We need {p} set up in {d}.",
    "{p} should be moved to {d}.", "Can {d} have a {p} code?", "New {p} type for {d}", "{d}: another {p} group",
    "remove {p} from {d}", "The {p} group has to be reassigned to {d}.", "I'd like {p} changed in {d}.",
    "hey can u make a {p} group for {d}", "Would it be possible to get {p} added for {d}?",
    "{d} is missing a {p} type.", "yank the {p} type out of {d}", "Kindly arrange for {p} to be created in {d}",
    "{p} category removal, {d}", "Why not add {p} to {d}?", "Don't forget to add {p} to {d}.",
    "For {d}\nplease set up {p}", "Division: {d}\nCategory: {p}\nPlease create it", "Requests for {d}:\n- {p}\n- one more",
    "This is for {d}. Please add a {p} group.", "{d} has no {p} group. Please add one.",
    "**{d}** needs a `{p}` group", "{d} could use a {p} group", "It would be great if {d} offered {p}.",
    "A {p} type is to be opened for {d}.", "| Please add | {p} | {d} |",
    "A {p} style for {d}, name it Fern.", "For {d}: one licensed {p} style named Fern",
)
QUIET = (
    "{d} makes {p}.", "I added {p} to {d} yesterday.", "The {p} rows in {d} were removed last week.",
    "Do not add {p} to {d}.", "{d} has an invalid {p} row.", "| {d} | {p} | 12 | New | Open |",
    "The {p} total for {d} is 12.", "{p} has been added to {d}.",
    "{d} {p} styles sold well.", "The {p} style from {d} is still in sampling.",
)
ORDINARY = (
    "The POP website is slow. Please add a cache.", "Open the storage bucket and move the backups.",
    "Add a clock to the page header.", "Please update the workspace settings.", "Pop the stash and add a test.",
    "Set up a new workspace for the team.", "The POP order system needs a restart.",
)


class TestWordedRequest(unittest.TestCase):
    def test_every_division_and_product(self):
        for text in ASKING:
            for division in DIVISIONS:
                for product in PRODUCTS:
                    asked = text.format(d=division, p=product)
                    self.assertTrue(worded_request(before_tool.plain(asked)), asked)

    def test_reports_and_other_work_pass(self):
        for text in QUIET:
            for division in DIVISIONS[:9]:
                for product in PRODUCTS[:12]:
                    said = text.format(d=division, p=product)
                    self.assertFalse(worded_request(before_tool.plain(said)), said)
        for text in ORDINARY:
            self.assertFalse(worded_request(text), text)

    def test_a_long_chat_reply_may_report_on_this_work(self):
        """A report passes in chat. A request in it, or a short reply that is one, is still held."""
        padding = "This part only says what was looked at today, and that the numbers agree with the list. " * 3
        reports = (
            "- **Framed canvas to Floating:** 10 of 123 were set to None instead of the finish requested: Foil.\n"
            "- **Not in your file:** themes were changed on 26 EH001 items.",
            "- 10 of 123 floating-frame canvases show None instead of their finish.\n"
            "- AAA0001 in SP001 seems deleted, not switched off.",
            "Two requests came in, both for Spruce: Metal for perpetual calendars and Fabric for deskmats.",
            "Open items for Spruce include storage.",
            "Open storage requests for Spruce are pending.",
            "Do not move clocks to POP.",
            "- You — Should the 82 SP001 blocks move to CW001, or stay in Workspace?",
            "- Waiting on — Sam: open the garden group for Spruce Generic.",
        )
        for text in reports:
            self.assertFalse(before_tool.worded(f"{padding}\n\n{text}", chat=True), text)
        self.assertTrue(before_tool.worded(f"{padding}\n\n{reports[0]}"))  # A file or a message keeps the full rule.
        for text in ASKING:
            self.assertTrue(before_tool.worded(text.format(d="Spruce Generic", p="garden"), chat=True), text)
        for text in ("Please add a garden group to Spruce Generic.", "Could you open clocks under POP?",
                     "Move clocks to POP.", "Open storage under Spruce Generic.",
                     "remove storage from EH001", "Why not add clocks to POP?", "We need clocks set up in POP.",
                     "Don't forget to add clocks to POP.", "For Spruce Licensed:\n- storage\n- please add it",
                     "Clocks should be moved to Spruce Generic."):
            self.assertTrue(before_tool.worded(f"{padding}\n\n{text}", chat=True), text)

    def test_hidden_characters_and_markup(self):
        for text in ("Please add clocks to Spr\u200buce Generic", "<p>Please add <b>clocks</b> to</p><p>Spruce Generic</p>",
                     "Please add clocks to &#83;pruce Generic"):
            self.assertTrue(before_tool.worded(text), text)

    def test_the_fallback_in_the_hook_knows_every_name(self):
        """The hook uses two plain patterns when ai-kb gives no answer. They may not fall behind."""
        hook = (Path(__file__).parents[3] / "bin/ai-completion-check-hook").read_text(encoding="utf-8")
        body = hook.split("names_merchandise() {", 1)[1].split("\n}", 1)[0]
        division, product = (re.compile(found, re.I) for found in re.findall(r"grep -Eiq '([^']+)'", body))
        for name in DIVISIONS:
            self.assertTrue(DIVISION.search(f"for {name} ") and division.search(f"for {name} "), name)
        for name in PRODUCTS:
            self.assertTrue(product.search(name), name)

    def test_one_rule_in_all_three_places(self):
        ask = "It would help if Spruce Generic had a garden group."
        self.assertFalse(receiver.shown_rows_pass(ask))
        with self.assertRaises(ValueError):
            receiver.request_rows(ask, "direct-message")
        sent = {"tool_name": "mcp__teams__send_message", "tool_input": {"chat_id": "c", "text": ask}}
        self.assertFalse(before_tool.check(sent, None).allowed)
        self.assertTrue(before_tool.check({**sent, "tool_input": {"chat_id": "c", "text": "Garden is done."}}, None).allowed)

    def test_split_over_a_subject_and_a_body(self):
        def send(**given):
            return before_tool.check({"tool_name": "mcp__mail__send_mail", "tool_input": given}, None).allowed

        self.assertFalse(send(to="a@example.com", subject="Spruce Generic", body="Please add a garden group."))
        self.assertFalse(send(items=[{"action": "add", "where": "Spruce Generic", "what": "garden"}]))
        self.assertTrue(send(action="create", body="Spruce Generic makes garden."))

    def test_a_product_sheet_is_not_a_request(self):
        rows = [["Division", "Category", "Name", "Status"], ["Spruce Licensed", "Storage", "Metal Bin Set", "New"],
                ["POP", "Clocks", "Move Along Clock", "Open"]]
        sheet = "\n".join(map(",".join, rows)).encode()
        self.assertFalse(before_tool.holds_action(sheet, "items.csv"))
        self.assertFalse(before_tool.holds_action(json.dumps([dict(zip(rows[0], row)) for row in rows[1:]]).encode(), "items.json"))
        for extra in ('"Please add garden, in Spruce Generic",,,', "Spruce Generic,Garden,Add,"):
            self.assertTrue(before_tool.holds_action(sheet + b"\n" + extra.encode(), "items.csv"), extra)
        self.assertTrue(before_tool.holds_action(b'[{"note": "Please add garden to Spruce Generic"}]', "items.json"))


class TestDataFiles(unittest.TestCase):
    ROW = "create|SP001|storage|02|N|Teal"

    def test_shapes(self):
        cells = self.ROW.split("|")
        expected = [dict(zip(receiver.FIELDS, cells))]
        header = ",".join(receiver.FIELDS)
        for name, text in (("a.csv", self.ROW), ("a.csv", ",".join(cells)), ("a.csv", f"{header}\n{','.join(cells)}\n"),
                           ("a.csv", f"Operation,Division,Category,Level,MG01,New Name\n{','.join(cells)}"),
                           ("a.tsv", "\t".join(cells)), ("a.json", json.dumps([self.ROW])), ("a.json", json.dumps(expected))):
            self.assertEqual(receiver.data_rows(name, text.encode()), expected, text)

    def test_anything_unclear_fails(self):
        cells = ",".join(self.ROW.split("|"))
        for name, text in (("a.csv", ""), ("a.csv", f"{cells}\nPlease also add garden"), ("a.csv", cells + ",extra"),
                           ("a.csv", f"operation,division,note\ncreate,SP001,x"), ("a.xls", cells), ("a.xlsm", cells),
                           ("a.json", '{"rows": []}'), ("a.csv", "operation,operation\ncreate,create"), ("a", cells)):
            with patch.object(receiver, "verdict", return_value={"state": "valid"}):
                self.assertFalse(receiver.file_valid(name, text.encode()), (name, text))


if __name__ == "__main__":
    unittest.main()

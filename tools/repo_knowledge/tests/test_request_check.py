"""Requests for new merchandise values. Every product, value and chat here is made up."""

import contextlib
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from tools.repo_knowledge import before_tool, delivery, request_check, staff_question
from tools.repo_knowledge.worded_request import value_request

SEND = "mcp__teams__send_message"
GROUP = "19:group@thread.v2"
MEMBERS = ["Carlos Example", "Albert Hazan", "Albert's Claude"]
CHATS = [
    {"chat_id": GROUP, "type": "group", "topic": "Carlos+Claude+Albert", "members": MEMBERS},
    {"chat_id": "other-person", "type": "group", "topic": "Fern+Claude+Albert", "members": ["Fern", *MEMBERS[1:]]},
    {"chat_id": "private", "type": "oneOnOne", "topic": "Carlos+Claude+Albert", "members": MEMBERS},
    {"chat_id": "no-albert", "type": "group", "topic": "Carlos+Claude+Albert", "members": [MEMBERS[0], MEMBERS[2]]},
]
TEXT = ("Hi Carlos, this is Albert's Claude. Please request one new MG03 on the Request MG Code page: "
        "Cork, for generic (EH001) Object > Figural.")
ROW = {"action": "add", "division": "EH001", "mg_type": "03", "category": "Tabletop", "code": "", "name": "Cork",
       "item": "", "parent": "J Object > F4 Figural"}


def node(kind, code, name, parent, division="EH001", category="Tabletop", items="1"):
    return {"division": division, "mg_type": kind, "category": category, "code": code, "name": name, "parent": parent,
            "items": items}


TREE = [node("02", "F4", "Figural", "J Object"), node("02", "B1", "Bookend", "J Object"),
        node("03", "G1", "Glass", "J Object > F4 Figural"), node("03", "R1", "Resin", "J Object > B1 Bookend"),
        node("02", "F4", "Figural", "J Object", "SP001")]
CODES = [{"div": "EH001", "type": "03", "code": code, "name": name, "cat": "Tabletop", "active": "Y"}
         for code, name in (("G1", "Glass"), ("R1", "Resin"))]
ORDERS = (
    "Please request a new MG03 value Cork in EH001 under MG01 Object > MG02 Figural on the Request MG Code page.",
    "Please request two new values on DesignFlow's Request MG Code page: Cork for generic Object > Figural, and Felt under "
    "Functional > Framed.",
    "Please request Cork for generic Object > Figural.", "Can you create the MG code Cork?",
    "Hi Carlos. We are missing Cork under Object > Figural. Could you request it?",
    "Please go to the Request MG Code page and request two values: Cork and Felt.",
    "Carlos, request a new ColdLion value: Cork.", "We need a new MG03 Cork under Object > Figural.",
    "A Cork value should be added under Object > Figural.", "Cork must be requested under Object > Figural.",
    "Would you please add Cork to Object > Figural?", "I need you to request the MG03 Cork.",
    "Please use the Request MG Code page to request Cork.", "Please remove MG03 T9.", "Please switch off the MG value Cork.",
    "- Request MG03 Cork for Figural\n- Request MG03 Felt for Framed", "Please rename the MG02 Figural to Figure.",
    "Don't forget to request the MG03 Cork.", "<p>Please <b>request</b> the MG&#48;3 Cork</p>",
)
ORDINARY = (
    "Good morning, how are the samples looking?", "Did you request the MG03 value Cork?",
    "Which MG03 do you use for cork sculptures?", "Could you tell me which MG03 value fits these four sculptures?",
    "Is Object > Figural right for this item?", "The MG03 value Cork was added yesterday. Thank you!",
    "Please add a note if an MG code looks wrong.", "Request 4 for MG03 Cork is approved.",
    "The Request MG Code page is working again.", "Please open the Request MG Code page and tell me what you see.",
    "Do not request the MG03 yet.", "Please send me a photo of the Framed > Print sample.",
    "Do we need a new MG03 for these, or is None right?", "Please check whether the MG03 on this item is right.",
    "MG codes were copied last night. Please add the ship date to the PO.", "What did they say about the MG03 change?",
    "Thanks. The MG codes match now. Can you put the sample in the mail?",
)


class TestValueRequest(unittest.TestCase):
    def send(self, text, chat=GROUP, guard=None):
        with patch.object(staff_question, "chats", return_value=CHATS), patch.object(staff_question, "WINDOWS", True):
            return before_tool.check({"tool_name": SEND, "tool_input": {"chat_id": chat, "text": text, "asker": "x"}}, guard)

    def test_a_plain_order_is_withheld(self):
        for text in ORDERS:
            self.assertFalse(self.send(text).allowed, text)

    def test_an_order_split_over_values_is_withheld(self):
        event = {"tool_name": "mcp__mail__send_email", "tool_input": {
            "to": "fern@example.com", "subject": "New ColdLion value", "body": "Please request it today: Cork."}}
        self.assertFalse(before_tool.check(event, None).allowed)

    def test_an_ordinary_message_still_passes(self):
        for text in ORDINARY:
            self.assertTrue(self.send(text).allowed, text)

    def test_only_a_send_is_judged_this_way(self):
        self.assertTrue(value_request(ORDERS[2]))
        self.assertFalse(before_tool.actionable(ORDERS[2], chat=True))

    def test_refusals_at_the_send_check(self):
        """The existing check already binds text, group, time and person, whoever issues the approval."""
        with tempfile.TemporaryDirectory() as folder:
            config, key = Path(folder, "authority.json"), Path(folder, "signing.key")
            key.write_bytes(b"K" * 48)

            def sent(text=TEXT, chat=GROUP, **change):
                grant = {"grant_id": "g", "principal": "me", "active": True, "expires_at": 2000,
                         "target": {"route": "direct-message", "channel": SEND, "identifier": GROUP, "role": "staff"},
                         "binding": {"checker_id": delivery.STAFF_MESSAGE_CHECKER, "revision": delivery.STAFF_MESSAGE_REVISION,
                                     "schema": 1}, "operations": [],
                         "policy": {"approved_digests": [delivery.digest(TEXT.encode())]}, **change}
                config.write_text(json.dumps({"version": 1, "grants": [grant]}), encoding="utf-8")
                guard = delivery.load_local_guard(config_path=config, key_path=key, caller_fn=lambda: "me",
                                                  clock=lambda: 1000, scanner=lambda *a: True, check_ownership=False)
                return self.send(text, chat, guard).allowed

            self.assertTrue(sent())
            for wrong in ({"text": TEXT + " "}, {"text": TEXT.replace("Cork", "Felt")}, {"chat": "other-person"},
                          {"chat": "private"}, {"expires_at": 1000}, {"active": False}, {"principal": "someone else"}):
                self.assertFalse(sent(**wrong), wrong)


class TestRequestCheck(unittest.TestCase):
    MG = request_check.precheck()

    def stops(self, text=TEXT, rows=None, title="Carlos+Claude+Albert", codes=CODES, tree=TREE, **change):
        rows = [{**ROW, **change}] if rows is None else rows
        return request_check.problems(text, rows, codes, tree, title, self.MG)[0]

    def test_a_correct_request_is_clean(self):
        self.assertEqual(self.stops(), [])
        listed = ("Hi Carlos. Please request these new MG03 for generic (EH001):\n- Cork, under Object > Figural\n"
                  "- Felt, under J Object > B1 Bookend")
        self.assertEqual(self.stops(listed, [ROW, {**ROW, "name": "Felt", "parent": "J Object > B1 Bookend"}]), [])

    def test_a_wrong_or_unproven_reader_is_stopped(self):
        for title in ("", "Fern+Claude+Albert", "Carlos", "Claude+Albert"):
            self.assertTrue(self.stops(title=title), title)

    def test_a_broken_rule_is_stopped(self):
        exists = {**CODES[0], "name": "Cork", "code": "K1"}
        for why, given in {
            "exists in ColdLion under this parent": dict(codes=[*CODES, exists],
                                                         tree=[*TREE, node("03", "K1", "Cork", "J Object > F4 Figural")]),
            "exists in ColdLion with no parent yet": dict(codes=[*CODES, exists]),
            "a division that makes no such product": dict(text=TEXT.replace("generic (EH001)", "SP001"), division="SP001"),
            "unknown division": dict(division="EP001"),
            "a Product Type of another category": dict(category="Wall"),
            "no such parent": dict(text=TEXT.replace("Figural", "Vase"), parent="J Object > V1 Vase"),
            "half a parent": dict(parent="J Object"),
            "no parent": dict(parent=""),
            "another kind of change": dict(action="off"),
            "a Product Type itself": dict(mg_type="01"),
            "no name": dict(name=""),
        }.items():
            self.assertTrue(self.stops(**given), why)
        self.assertTrue(self.stops(rows=[ROW, ROW]))
        self.assertTrue(self.stops(rows=[]))

    def test_the_message_and_the_list_must_say_the_same(self):
        for text in (TEXT.replace("Cork", "Felt"), TEXT.replace("generic (EH001) ", ""), TEXT.replace("Figural", "Bookend"),
                     TEXT + " Also Felt for Functional > Framed.", TEXT + " The same for SP001.", TEXT + " And remove Glass.",
                     TEXT + "\ncreate | EH001 | MG03 | Felt", "Hi Carlos, please do the usual."):
            self.assertTrue(self.stops(text), text)

    def run_main(self, folder, *, age=0, codes=CODES):
        message, rows, tree = (Path(folder, name) for name in ("m.txt", "r.csv", "t.csv"))
        message.write_text(TEXT, encoding="utf-8")
        for path, lines in ((rows, [ROW]), (tree, TREE)):
            path.write_text("\n".join([",".join(lines[0]), *(",".join(line.values()) for line in lines)]), encoding="utf-8")
        os.utime(tree, (tree.stat().st_atime, tree.stat().st_mtime - age))
        source = patch.object(self.MG, "load_codes", side_effect=codes if isinstance(codes, Exception) else None, return_value=codes)
        out = io.StringIO()
        with source, patch.object(request_check, "precheck", return_value=self.MG), contextlib.redirect_stdout(out), \
                patch.object(staff_question, "chats", return_value=CHATS), patch.object(staff_question, "WINDOWS", True):
            status = request_check.main(["--message", str(message), "--rows", str(rows), "--tree", str(tree), "--chat-id", GROUP])
        return status, json.loads(out.getvalue())

    def test_command(self):
        with tempfile.TemporaryDirectory() as folder:
            status, said = self.run_main(folder)
            self.assertEqual((status, said["clean"], said["sha256"]), (0, True, delivery.digest(TEXT.encode())))
            self.assertTrue(said["approves_nothing"])
            # Old, missing or unreadable facts never pass.
            for given in ({"age": 4000}, {"age": -600}, {"codes": []}, {"codes": OSError("no answer")}):
                self.assertEqual(self.run_main(folder, **given)[0], 2, given)


if __name__ == "__main__":
    unittest.main()

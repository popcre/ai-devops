"""Requests for new merchandise values. Every product, value and chat here is made up."""

import base64
import io
import json
from pathlib import Path
import tempfile
import unittest
import zipfile
from unittest.mock import patch

from tools.repo_knowledge import before_tool, delivery, staff_question
from tools.repo_knowledge.worded_request import new_value_request, value_request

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
RENAME = "Hi Carlos, this is Albert's Claude. Please rename the MG03 Cork to Corked."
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
    "For MG03, please request Cork.", "For MG02, could you request Figural?",
    "Under Object > Figural, please request Cork.", "For generic Object > Wall Figural: please add Cork.",
    "For MG03, please get back to me today and add Cork.", "For MG03, please get Cork added.",
    "MG03 Cork must be introduced.",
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
    "For MG03, please get back to me today.", "Under Object > Figural, could you get back to me by Friday?",
    "Object > Figural is right for this item, please add the ship date.",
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

    def test_value_requests_in_attachments(self):
        for text, allowed in (("Please request Cork for generic Object > Figural.", False),
                              ("For MG03, please request Cork.", False),
                              ("Did you request the MG03 value Cork?", True)):
            document = io.BytesIO()
            with zipfile.ZipFile(document, "w") as archive:
                archive.writestr("word/document.xml", f"<document><p><t>{text}</t></p></document>")
            for name, data in (("note.txt", text.encode()), ("note.docx", document.getvalue())):
                event = {"tool_name": SEND, "tool_input": {"chat_id": GROUP, "text": "See attached.",
                         "attachments": [{"filename": name, "contentBase64": base64.b64encode(data).decode()}]}}
                self.assertEqual(before_tool.check(event, None).allowed, allowed, (name, text))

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

            def sent(text=RENAME, chat=GROUP, approve=None, **change):
                grant = {"grant_id": "g", "principal": "me", "active": True, "expires_at": 2000,
                         "target": {"route": "direct-message", "channel": SEND, "identifier": GROUP, "role": "staff"},
                         "binding": {"checker_id": delivery.STAFF_MESSAGE_CHECKER, "revision": delivery.STAFF_MESSAGE_REVISION,
                                     "schema": 1}, "operations": [],
                         "policy": {"approved_digests": [delivery.digest((approve or text).encode())]}, **change}
                config.write_text(json.dumps({"version": 1, "grants": [grant]}), encoding="utf-8")
                guard = delivery.load_local_guard(config_path=config, key_path=key, caller_fn=lambda: "me",
                                                  clock=lambda: 1000, scanner=lambda *a: True, check_ownership=False)
                return self.send(text, chat, guard).allowed

            self.assertTrue(sent())
            for wrong in ({"text": RENAME + " ", "approve": RENAME},
                          {"text": RENAME.replace("Cork", "Felt"), "approve": RENAME}, {"chat": "other-person"},
                          {"chat": "private"}, {"expires_at": 1000}, {"active": False}, {"principal": "someone else"}):
                self.assertFalse(sent(**wrong), wrong)
            # Owner ruling Q244: an approval never releases a new MG02 or MG03 value. Other approved orders still go.
            for text in (TEXT, *ORDERS[:3], "For MG03, please request Cork.", "Under Object > Figural, please request Cork.",
                         "MG01 is Object. Please add Cork under Object > Figural.", "MG03 Cork must be introduced.",
                         "Please put Cork under Object > Figural.", "Please rename the MG03 Felt and add Cork.",
                         "Please add MG03 Cork and remove Felt.", "Please rename MG03 Felt and get Cork added."):
                self.assertFalse(sent(text), text)
            for text in ("Please remove MG03 T9.", "Please switch off the MG value Cork.", "Please request a new MG01 value Cork.",
                         "Please rename MG03 Cork to Corked. The new samples arrived.", "Please rename the new MG03 Cork to Corked.",
                         "Please assign this item to MG03 Cork."):
                self.assertTrue(sent(text), text)

    def test_which_orders_are_for_a_new_value(self):
        for text in ("Please request the removal of the MG03 Cork.", "Please submit a request to rename the MG03 Cork.",
                     "Did you request the MG03 value Cork?"):
            self.assertFalse(new_value_request(text), text)


class TestCheckedSend(unittest.TestCase):
    """The Teams server judges the text of this one tool. Its own tests are in u2giants/teams-mcp."""

    GIVEN = {"text": "Please request Cork as a new MG03 under J Object > F4 Figural (EH001, Tabletop).", "asker": "x", "chat_id": GROUP}

    def allowed(self, tool="mcp__teams__send_value_request", **change):
        return before_tool.check({"tool_name": tool, "tool_input": {**self.GIVEN, **change}}, None).allowed

    def test_only_that_tool_with_only_those_values_passes(self):
        self.assertTrue(self.allowed())
        self.assertTrue(self.allowed(dry_run=True))
        for tool in (SEND, "mcp__teams2__send_value_request", "mcp__mail__send_value_request", "mcp__teams__send_value_request2"):
            self.assertFalse(self.allowed(tool), tool)
        for change in ({"user_id": "someone"}, {"text": [self.GIVEN["text"]]}, {"dry_run": "no"}, {"asker": ORDERS[2]},
                       {"html": self.GIVEN["text"]}):
            self.assertFalse(self.allowed(**change), change)


if __name__ == "__main__":
    unittest.main()

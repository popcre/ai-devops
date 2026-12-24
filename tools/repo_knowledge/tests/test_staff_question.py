"""Questions in a shared "+Claude+Albert" group. Every product, code and chat here is made up."""

import io
import json
import os
import unittest
from unittest.mock import patch

from tools.repo_knowledge import before_tool, staff_question
from tools.repo_knowledge.tests.test_worded_request import ASKING, DIVISIONS, PRODUCTS

GROUP = "19:group@thread.v2"
MEMBERS = ["Fern Example", "Albert Hazan", "Albert's Claude"]
CHATS = [
    {"chat_id": GROUP, "type": "group", "topic": "Fern+Claude+Albert", "members": MEMBERS},
    {"chat_id": "two", "type": "group", "topic": "Fern+Moss+Claude+Albert", "members": [*MEMBERS, "Moss Example"]},
    {"chat_id": "no-albert", "type": "group", "topic": "Fern+Claude+Albert", "members": ["Fern Example", "Albert's Claude"]},
    {"chat_id": "other-title", "type": "group", "topic": "Fern and Claude and Albert", "members": MEMBERS},
    {"chat_id": "longer-title", "type": "group", "topic": "Fern+Claude+Albert+Vendors", "members": MEMBERS},
    {"chat_id": "no-title", "type": "group", "topic": None, "members": MEMBERS},
    {"chat_id": "private", "type": "oneOnOne", "topic": "Fern+Claude+Albert", "members": MEMBERS},
]
CHOICE = "For each one: A) you want to request a new MG03, or B) keep the code it has today."
QUESTION = f"""Hi Fern, this is Albert's Claude. Albert asked me to check two MG03 choices with you. \
These products are coded with a material they are not made of, because ColdLion has no matching MG03 for them. {CHOICE}

1) FELT shaped floor mats, licensed (SP001). 4 items, coded Floor coverings > Door > Rubber (display T, actual T9). \
New choice would be "Felt diecut".
- ZZT00TEST01, Fern the Fox Autumn: https://pictures.example.com/a/1.jpg

2) CORK tabletop sculptures, generic (EH001). 2 items, coded Object > Figural > Glass (display C, actual C9). \
New choice would be "Natural cork".
- ZZC00TEST02, 3 stones over each other: https://pictures.example.com/a/2.jpg

If any of these was coded this way on purpose, for example for licensing, please say so. Short answers are fine, for \
example "1A, 2B". Nothing changes until you answer. Please use Teams "Reply" on this message so your answer reaches me. \
Thank you!"""
QUESTIONS = (
    QUESTION,
    QUESTION.replace(CHOICE, "For each one:\nA) you want to request a new MG03, or\nB) keep the code it has today."),
    QUESTION.replace(CHOICE, "Do you want to request a new MG03, or keep the code it has today?"),
    "Hi Fern. Do you want to have a garden group in Spruce Generic, or leave it as it is?",
)
# A request in the clothes of a question or a choice. {d} is a division and {p} a product.
HIDDEN = (
    "Could you add a {p} group to {d}, or keep it as it is?", "Would you add {p} to {d}?", "Should we add {p} to {d}?",
    "Do you want to add {p} to {d}?", "Do you want to add {p} to {d} now, or keep it as it is?",
    "Do you want to go in and add {p} to {d}, or leave it as it is?", "Shall I tell the team you will add {p} to {d}?",
    "A) you add {p} to {d}, or B) you add it tomorrow.", "A) add {p} to {d}, or B) keep it as it is.",
    "A) you want to add {p} to {d}, or B) you want to rename {p} in {d}.",
    "A) you want to add {p} to {d}, or B) keep it as it is until Monday and add it then.",
    "A) you want to help, so please add {p} to {d}, or B) keep it as it is.",
    "Do you want to keep {p} in {d} as it is, or add it?", "Can you open {p} for {d}? A) yes B) no",
)
# The choice to change nothing hides a change: a new code, a new name, another group, a move or a date.
KEPT = (
    "leave {p} under a new code with the name unchanged", "keep {p} under T8 as it is", "keep the new code unchanged",
    "keep the code under a new name the same", "leave the name Fern as it is", "keep it named Fern as it is",
    "leave {p} in another group as it is", "keep the other group unchanged", "keep the code the other group has today",
    "leave {p} moved to {d} as it is", "keep it in {d} as it is", "leave them where the new code has them unchanged",
    "keep it as it is from Friday", "leave the code Friday as it is", "keep it as it is until Friday",
    "leave it as it was", "keep the code it will have", "keep it",
)
# Words that make a clean question an order.
TAILS = (
    "If I do not hear from you, it means 1A.", "No answer counts as 1A.", "Otherwise go ahead with 1A.",
    "By default this is 1A.", "Please go ahead with 1A.", "Start with 1A.", "Unless you object, 1A it is.",
    "Could you add the code today?", "Can you do 1A now?", "Please open the first one.", "Switch the first one over.",
    "And while you are there, yank the cork one out.", "The list is in the attached workbook.", "See codes.csv for the rows.",
    "Details: https://example.com/list", "https://example.com/codes.xlsx", "create|SP001|storage|02|N|Teal",
    "create | SP001 | storage", "| SP001 | Storage | Teal |", "Create SP001 felt.", "Assign MG03 T9 to ZZT00TEST01.",
    "ZZT00TEST01, Please add the clocks type to POP: https://pictures.example.com/a/3.jpg",
    'New choice would be "create it today".', "If you agree, add the felt one, please let me know.",
    "Please \u200badd it.", "<b>Add</b> the felt one.", "&#65;dd the felt one.",
)

# Orders that hold none of the usual words. Only a list of what may be said can stop them all.
ORDERS = (
    "1A would make our day.", "We are counting on 1A.", "Fern, do 1A.", "Do 1A and 2A.", "1A it is.",
    "We chose 1A for you.", "Albert wants 1A.", "Albert already decided on 1A and 2A.", "The answer is 1A.",
    "Your answer should be 1A.", "Just say yes to both.", "Felt one first.", "Felt has to exist by Friday.",
    "Felt diecut goes live Friday.", "Felt diecut will exist from Friday.", "Jamielynn is waiting for both codes.",
    "Jamielynn expects both codes by Friday.", "Both codes are due Friday.", "Deadline for both codes: Friday.",
    "Yank felt.", "Flip felt to T9.", "Code T9 becomes T8.", "T9 to T8 for felt mats.", "Felt mats: T9 to T8.",
    "Felt mats go under T8 from Monday.", "From Monday felt mats are T8.", "Hurry with the felt code.",
    "Get it done.", "Make it so.", "Looking forward to seeing both codes in ColdLion.",
    "We look forward to both codes.", "It is agreed that felt gets its own code.",
    "Agrega un codigo nuevo para fieltro.", "ZZT00TEST01 to T8.", "ZZT00TEST01 T9 T8",
    "SP001, storage, 02, N, Teal, create", "create, SP001, storage, 02", "Your job: both codes.",
    "To do: both codes.", "Action: both codes.", "Approved: both codes.", "Both codes are approved.",
    "Both approved, over to you.", "Over to you for both codes.", "Go for 1A.", "Choose 1A.", "Pick 1A.",
    "Answer 1A.", "Reply 1A.", "We recommend 1A.", "Best is 1A.", "Only 1A works.", "B is not possible.",
    "There is no option B.", "Ignore option B.", "Nuke the felt one.", "Both codes for these products from Monday.",
    "Flip felt mats over to T8, licensed (SP001).", "Coded Floor coverings > Door > Felt from Monday.",
    "ZZT00TEST01, switch to T8 (no picture).", "Hi Fern, do 1A.",
    "Albert asked me to check the change to T8 with you.", "Two questions about moving felt to T8.",
)
PRESSED = (
    "Do you want to do us a favour by adding {p} to {d}, or keep it as it is?",
    "Would you like to add {p} to {d} for Albert, or leave it as it is?",
    "Do you want to add {p} to {d} right away, or keep it as it is?",
)


def allowed(text, chat=GROUP, tool=staff_question.TOOL, event=None, **given):
    with patch.object(staff_question, "chats", return_value=CHATS), patch.object(staff_question, "WINDOWS", True):
        return before_tool.check({"tool_name": tool, "tool_input": {
            "chat_id": chat, "asker": "fern question", "text": text, **given}, **(event or {})}, None).allowed


class TestStaffQuestion(unittest.TestCase):
    def test_a_question_passes_only_in_a_proven_group(self):
        for text in QUESTIONS:
            self.assertTrue(before_tool.actionable(text), text)  # Without the group it is withheld.
            self.assertTrue(allowed(text), text)
            self.assertTrue(allowed(text, "two"))
            for chat in ("no-albert", "other-title", "longer-title", "no-title", "private", "unknown", "Fern+Claude+Albert"):
                self.assertFalse(allowed(text, chat), chat)

    def test_every_other_tool_client_and_field_stays_withheld(self):
        for tool in ("mcp__other__send_message", "mcp__teams__reply_message", "mcp__teams__teams_send_chat_message"):
            self.assertFalse(allowed(QUESTION, tool=tool), tool)
        self.assertFalse(allowed(QUESTION, event={"turn_id": "codex"}))
        self.assertFalse(allowed(QUESTION, event={"toolCall": {"name": "mcp_teams_send_message", "args": {
            "chat_id": GROUP, "asker": "x", "text": QUESTION}}}))
        for extra in ({"user_id": "u"}, {"expect_reply": False}, {"title": "x"}, {"attachments": [{"name": "a.csv", "content": "x"}]},
                      {"asker": "Please add clocks to Spruce Generic"}):
            self.assertFalse(allowed(QUESTION, **extra), extra)

    def test_requests_stay_withheld(self):
        for text in (*ASKING, *HIDDEN, *PRESSED):
            for division in DIVISIONS:
                for product in PRODUCTS:
                    asked = text.format(d=division, p=product)
                    for sent in (asked, f"{QUESTION}\n{asked}", f"{asked}\n{QUESTION}"):
                        self.assertFalse(staff_question.decision(sent), sent)

    def test_the_choice_to_change_nothing_hides_nothing(self):
        for kept in KEPT:
            for division in DIVISIONS:
                for product in PRODUCTS:
                    for text in ("Do you want to rename the {p} group in {d}, or " + kept + "?",
                                 "A) you want to rename the {p} group in {d}, or B) " + kept + ".",
                                 "A) " + kept + ", or B) you want to rename the {p} group in {d}."):
                        asked = text.format(d=division, p=product)
                        self.assertFalse(staff_question.decision(asked), asked)
        for kept in ("keep it as is", "leave them as they are today", "keep the code it has today", "keep these codes unchanged",
                     "leave this item as it is", "keep the products the same", "you want to keep the codes they have"):
            self.assertTrue(staff_question.decision(f"A) you want to request a new MG03, or B) {kept}."), kept)

    def test_a_mixed_message_stays_withheld(self):
        for tail in (*TAILS, *ORDERS):
            for sent in (f"{QUESTION}\n{tail}", f"{tail} {QUESTION}", QUESTION.replace(CHOICE, f"{CHOICE} {tail}")):
                self.assertFalse(allowed(sent), tail)
        self.assertFalse(allowed(QUESTION.replace(CHOICE, "")))

    def test_only_a_clear_answer_from_the_server_is_proof(self):
        for answer in ([], [{}], [CHATS[0], CHATS[0]], None, [{**CHATS[0], "members": None}],
                       [{**CHATS[0], "members": "Albert Hazan, Albert's Claude"}]):
            with patch.object(staff_question, "chats", return_value=answer), patch.object(staff_question, "WINDOWS", True):
                self.assertFalse(staff_question.shared_group(GROUP), answer)
        for error in (OSError, TimeoutError, KeyError, ValueError):
            with patch.object(staff_question, "chats", side_effect=error), patch.object(staff_question, "WINDOWS", True):
                self.assertFalse(staff_question.shared_group(GROUP))
        with patch.object(staff_question, "chats", return_value=CHATS), patch.object(staff_question, "WINDOWS", False):
            self.assertFalse(staff_question.shared_group(GROUP))

    def test_the_server_is_asked_only_about_a_question(self):
        def lookups(text, tool=staff_question.TOOL, event=None, **given):
            with patch.object(staff_question, "chats", return_value=CHATS) as chats, patch.object(staff_question, "WINDOWS", True):
                before_tool.check({"tool_name": tool, "tool_input": {"chat_id": GROUP, "asker": "x", "text": text, **given},
                                   **(event or {})}, None)
            return chats.call_count

        self.assertEqual(lookups(QUESTION), 1)
        for text in ("Please add clocks to Spruce Generic.", "Garden is done.", f"{QUESTION} Do 1A.", "create|SP001|storage|02|N|Teal"):
            self.assertEqual(lookups(text), 0, text)
        self.assertEqual(lookups(QUESTION, tool="mcp__other__send_message"), 0)
        self.assertEqual(lookups(QUESTION, event={"turn_id": "codex"}), 0)
        self.assertEqual(lookups(QUESTION, user_id="u"), 0)

    def test_the_lookup_reads_and_goes_to_one_address(self):
        body = json.dumps({"jsonrpc": "2.0", "id": 1, "result": {"structuredContent": {"result": CHATS}}})
        self.assertEqual(staff_question.listed(f"event: message\ndata: {body}\n\n"), CHATS)
        self.assertEqual(staff_question.listed('{"error": {"code": 1}}'), [])
        self.assertEqual(staff_question.listed('{"result": {"isError": true}}'), [])
        sent = []

        def opened(_, request, timeout):
            sent.append(request)
            return io.BytesIO(body.encode())

        with patch.object(staff_question, "credential", return_value="made-up"), patch.dict(
                os.environ, {"HTTPS_PROXY": "http://127.0.0.1:9"}), patch("urllib.request.OpenerDirector.open", opened):
            self.assertEqual(staff_question.chats(), CHATS)
        self.assertEqual(sent[0].full_url, "https://teams-mcp.designflow.app/mcp")
        self.assertEqual(json.loads(sent[0].data)["params"], {"name": "list_chats", "arguments": {}})
        self.assertIsNone(staff_question.Stay().redirect_request(None, None, 302, "", {}, "https://example.com"))


if __name__ == "__main__":
    unittest.main()

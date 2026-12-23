"""Prepared Teams grants: which chats and messages they approve, and refuse."""

from contextlib import redirect_stderr, redirect_stdout
import io
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from tools.repo_knowledge import delivery, delivery_grants as grants


NOW = 1_798_000_000
SID = "S-1-5-21-1111111111-2222222222-3333333333-1001"


def chat(number, topic, *people, kind="group", identifier=None):
    return {"chat_id": identifier or f"19:{number:032x}@thread.v2", "type": kind, "topic": topic,
            "members": ["Albert's Claude", "Albert Hazan", *people]}


SHARED = chat(1, "Dana+Claude+Albert", "Dana Example")
TEAM = chat(2, "Design+Claude+Albert", "Dana Example", "Lee Sample")
PRIVATE = chat(3, None, kind="oneOnOne", identifier="19:aaaa_bbbb@unq.gbl.spaces")
UNTITLED = chat(4, None, "Dana Example")
OTHER = chat(5, "Design master group", "Dana Example")
NO_ALBERT = dict(chat(6, "Lee+Claude+Albert", "Lee Sample"), members=["Albert's Claude", "Lee Sample"])
DISGUISED = chat(7, "Dana+Claude+Albert", "Dana Example", kind="oneOnOne",
                 identifier="19:cccc_dddd@unq.gbl.spaces")
CHATS = [SHARED, TEAM, PRIVATE, UNTITLED, OTHER, NO_ALBERT, DISGUISED]
HELLO = "Hi Dana, this is Albert's Claude. "
GOOD = HELLO + "Question Q-AB12 is still open. Please use Teams Reply on that message. Thank you!"


class TestDeliveryGrants(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.now = NOW
        self.key = self.root / "test.key"
        self.key.write_bytes(b"K" * 48)
        self.out = self.prepare()

    def prepare(self, **changes):
        options = dict(system="windows", computer="TEST-PC", login="TEST-PC\\dana", principal=SID,
                       days=90, out=self.root / "out", now=NOW)
        return grants.prepare(CHATS, **{**options, **changes})

    def check(self, message, target=SHARED, *, principal=SID, attachments=(), scanner=lambda *_: True):
        guard = delivery.load_local_guard(
            config_path=self.out / "delivery-authority.json", key_path=self.key, scanner=scanner,
            clock=lambda: self.now, caller_fn=lambda: principal, check_ownership=False)
        self.assertIsNotNone(guard)
        destination = delivery.Target("direct-message", grants.CHANNEL, target["chat_id"], grants.ROLE)
        return guard.preflight(delivery.Payload(message.encode("utf-8"), attachments), destination,
                               delivery.STAFF_MESSAGE_BINDING).allowed

    def test_only_shared_groups_with_albert_are_granted(self):
        document = json.loads((self.out / "delivery-authority.json").read_bytes())
        self.assertEqual([grant["target"]["identifier"] for grant in document["grants"]],
                         [SHARED["chat_id"], TEAM["chat_id"]])
        self.assertEqual({grant["expires_at"] for grant in document["grants"]}, {NOW + 90 * 86400})

    def test_every_fixed_form_passes_in_an_approved_group(self):
        for text, _ in grants.FORMS:
            message = HELLO + text.format(tag="Q-AB12", sku="ABC12DEF01", number="4251")
            for target in (SHARED, TEAM):
                with self.subTest(message=message, chat=target["topic"]):
                    self.assertTrue(self.check(message, target))
        self.assertTrue(self.check(GOOD, scanner=delivery.scan_payload))

    def test_private_unlisted_wrong_login_and_expired_are_refused(self):
        self.assertTrue(self.check(GOOD))
        unlisted = chat(99, "New+Claude+Albert", "Dana Example")
        for target in (PRIVATE, UNTITLED, OTHER, NO_ALBERT, DISGUISED, unlisted):
            with self.subTest(chat=target["chat_id"]):
                self.assertFalse(self.check(GOOD, target))
        self.assertFalse(self.check(GOOD, principal=SID[:-1] + "2"))
        self.now = NOW + 90 * 86400
        self.assertFalse(self.check(GOOD))

    def test_code_change_requests_and_free_text_are_refused(self):
        look = HELLO + "Please look at SKU {} in DesignFlow and tell me here if anything is wrong. Thank you!"
        self.assertTrue(self.check(look.format("ABC12DEF01")))
        for message in (
                "create|SP001|MG01-J|tabletop child",
                HELLO + "Please create MG01-J under SP001.",
                HELLO + "Please ask for code J to be switched on in ColdLion.",
                look.format("MG01-J"), look.format("MG_01"), look.format("SP001"),
                look.format("ABC12DEF01 and add code J"),
                GOOD + " Also add code J for tabletop.",
                GOOD + "\ncreate | SP001 | J",
                HELLO + "When is the sample review?",
                "Hi Lee, this is Albert's Claude. Thank you, I have your answer to question Q-AB12."):
            with self.subTest(message=message):
                self.assertFalse(self.check(message))
        self.assertFalse(self.check(GOOD, attachments=(delivery.Attachment("codes.csv", b"a,b"),)))

    def test_forbidden_words_refuse_even_an_approved_form(self):
        # Proves the word list works alone, should someone add a looser form later.
        path = self.out / "delivery-authority.json"
        document = json.loads(path.read_bytes())
        for grant in document["grants"]:
            grant["policy"]["allowed_templates"] = [{"text": "Note {text}", "slots": {"text": "paragraph"}}]
        path.write_text(json.dumps(document), encoding="utf-8")
        self.assertTrue(self.check("Note the sample is here"))
        for text in ("add MG03 rope", "add mg code J", "a new merch group", "the merchandise group J",
                     "enter it in ColdLion", "tell JamieLynn", "code J for EH001"):
            with self.subTest(text=text):
                self.assertFalse(self.check("Note " + text))

    def test_no_form_has_a_free_text_slot(self):
        for _, slots in grants.FORMS:
            self.assertLessEqual(set(slots.values()), {"code", "number"})

    def test_unsafe_requests_are_not_prepared(self):
        repository = self.root / "repo"
        (repository / ".git").mkdir(parents=True)
        installed = delivery._default_authority_paths()[0].parent
        for changes in (dict(out=repository / "private"), dict(out=installed), dict(out=installed / "x"),
                        dict(days=0), dict(days=grants.MAX_DAYS + 1), dict(principal="0", system="linux"),
                        dict(principal="S-1-5-32-544"), dict(computer="a'b"), dict(login="a'; b")):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                self.prepare(**changes)
        self.assertFalse((repository / "private").exists())
        with self.assertRaises(ValueError):
            grants.build([PRIVATE, OTHER], SID, days=90, now=NOW)

    def test_command_reads_a_saved_list_and_reports_failure(self):
        saved = self.root / "chats.json"
        saved.write_text(json.dumps({"result": CHATS}), encoding="utf-8")
        args = ["--chats", str(saved), "--os", "linux", "--computer", "server", "--login", "dana",
                "--principal", "1000", "--out", str(self.root / "linux")]
        output = io.StringIO()
        with redirect_stdout(output):
            self.assertEqual(grants.main(args), 0)
        self.assertIn("not installed", output.getvalue())
        self.assertNotIn(SHARED["chat_id"], output.getvalue())
        saved.write_text("[]", encoding="utf-8")
        with redirect_stderr(io.StringIO()):
            self.assertEqual(grants.main(args), 1)

    def test_installer_is_filled_in_and_refuses_an_ordinary_login(self):
        windows = os.name == "nt"
        out = self.prepare() if windows else self.prepare(
            system="linux", computer="server", login="dana", principal="1000")
        script = out / ("install-delivery-authority." + ("ps1" if windows else "sh"))
        text = script.read_text(encoding="ascii")
        self.assertNotIn("@@", text)
        self.assertIn(delivery.digest((out / "delivery-authority.json").read_bytes()), text)
        # Never run it with real administrator rights, even on a build machine.
        if windows:
            import ctypes
            elevated = bool(ctypes.windll.shell32.IsUserAnAdmin())
            command = ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(script)]
        else:
            elevated = os.geteuid() == 0
            command = ["bash", str(script)]
        if elevated:
            self.skipTest("refusal needs an ordinary login")
        result = subprocess.run(command, stdin=subprocess.DEVNULL, capture_output=True, timeout=60)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(b"Nothing was changed", b" ".join((result.stdout + result.stderr).split()))


if __name__ == "__main__":
    unittest.main()

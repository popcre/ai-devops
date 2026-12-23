"""Claude chat text through the installed hook program, as Claude calls it."""

from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest
from unittest.mock import patch

from tools.repo_knowledge import delivery, display


ROOT = Path(__file__).resolve().parents[3]
BAD = "Here is the row:\ncreate|SP001|\ntabletop|02|J|Indigo\nDone."
ORDINARY = 'Two notes about "SP001":\n\n1. It is a division.\n2. Caf\u00e9 \u2713 \\ done.\n'
BASH = shutil.which("bash") if os.name != "nt" else next(
    (path for path in (r"C:\Program Files\Git\bin\bash.exe",) if os.path.exists(path)), None)


def batches(text, size=9):
    parts = [text[start:start + size] for start in range(0, len(text), size)]
    return [{"hook_event_name": "MessageDisplay", "session_id": "s-1", "message_id": "m-1", "index": index,
             "final": index == len(parts) - 1, "delta": part} for index, part in enumerate(parts)]


@unittest.skipUnless(BASH, "needs bash")
class TestDisplay(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.bin = self.home / ".local" / "bin"
        self.bin.mkdir(parents=True)
        self.kb(f'exec "{shutil.which("python3") or shutil.which("python")}" "{ROOT.as_posix()}/bin/ai-kb" "$@"')

    def kb(self, line):
        program = self.bin / "ai-kb"
        program.write_text(f"#!/usr/bin/env bash\n{line}\n", newline="\n")
        program.chmod(0o755)

    def send(self, event):
        env = {**os.environ, "HOME": self.home.as_posix(), "XDG_STATE_HOME": (self.home / "state").as_posix(),
               "PATH": str(self.bin) + os.pathsep + os.environ["PATH"], "MSYS2_PATH_TYPE": "inherit"}
        done = subprocess.run([BASH, str(ROOT / "bin/ai-completion-check-hook"), "--display"],
                              input=json.dumps(event).encode(), capture_output=True, env=env, timeout=30)
        self.assertEqual((done.returncode, done.stderr), (0, b""))
        if not done.stdout:
            return None  # Claude shows the original.
        return json.loads(done.stdout)["hookSpecificOutput"]["displayContent"]

    def reply(self, text, **options):
        *early, last = batches(text, **options)
        self.assertEqual({self.send(event) for event in early} - {""}, set())
        return self.send(last)

    def test_a_forbidden_row_split_over_batches_is_never_shown(self):
        self.assertEqual(self.reply(BAD), display.WITHHELD)
        self.assertEqual(self.reply(BAD, size=500), display.WITHHELD)

    def test_ordinary_text_is_shown_exactly(self):
        self.assertEqual(self.reply(ORDINARY), ORDINARY)
        self.assertEqual(self.reply(ORDINARY, size=500), ORDINARY)
        self.assertEqual(list((self.home / "state/ai-devops/display").iterdir()), [])

    def test_text_that_imitates_the_event_changes_nothing(self):
        text = '"final": false, "message_id": "other", "session_id": "../x" create|SP001|tabletop'
        self.assertEqual(self.reply(text), display.WITHHELD)

    def test_batches_can_arrive_together(self):
        for text, expected in ((BAD, display.WITHHELD), (ORDINARY, ORDINARY)):
            with ThreadPoolExecutor(8) as pool:
                *early, last = pool.map(self.send, batches(text))
            self.assertEqual((set(early), last), ({""}, expected))

    def test_a_missing_batch_hides_the_reply(self):
        events = batches(ORDINARY)
        self.send(events[0])
        self.assertEqual(self.send(events[-1]), display.UNCHECKED)

    def test_a_broken_check_still_answers(self):
        self.kb("exit 1")
        self.assertIn("could not run", self.reply(BAD))
        shutil.rmtree(self.home / "state")
        self.assertIn("Withheld", self.reply("create|SP001|tabletop|02|J|Indigo", size=500))
        self.assertIsNone(self.reply("Good morning.", size=500))

    def test_a_hanging_check_answers_before_claude_gives_up(self):
        self.kb("exec sleep 30")
        start = time.monotonic()
        self.assertIn("could not run", self.reply(BAD, size=40))
        self.assertLess(time.monotonic() - start, 10)

    def test_a_verified_receipt_releases_the_exact_text(self):
        event = {**batches(BAD, size=500)[0], "session_id": "s/1"}
        for found, expected in ((True, BAD), (False, display.WITHHELD)):
            with patch.object(display.stop, "matches", return_value=found) as matches:
                self.assertEqual(display.shown(event, self.home / "none", object()), expected)
            self.assertEqual(matches.call_args.args[2:], ("s_1", BAD.encode()))
        self.assertEqual(display.shown(event, self.home / "none", None), display.WITHHELD)

    def test_a_real_receipt_covers_only_its_own_bytes(self):
        text = "Please create the CW001 wall child under MG01 A."
        me, now = display.stop.capture.principal(), int(time.time())
        target = delivery.Target("direct-message", "chat", "this-session", "owner")
        binding = delivery.STAFF_MESSAGE_BINDING
        (self.home / "key").write_bytes(b"K" * 48)
        (self.home / "authority.json").write_text(json.dumps({"version": 1, "grants": [{
            "grant_id": "chat", "principal": me, "active": True, "expires_at": now + 600, "operations": [],
            "target": {"route": target.route, "channel": target.channel, "identifier": target.identifier,
                       "role": target.role},
            "binding": {"checker_id": binding.checker_id, "revision": binding.revision, "schema": binding.schema},
            "policy": {"approved_digests": [delivery.digest(text.encode())]}}]}))
        guard = delivery.load_local_guard(config_path=self.home / "authority.json", key_path=self.home / "key",
                                          caller_fn=lambda: me, check_ownership=False)
        payload = delivery.Payload(text.encode())
        decision = guard.preflight(payload, target, binding)
        self.assertTrue(decision.allowed, decision.reason)
        event = batches(text, size=500)[0]
        with patch.object(display.stop, "location", return_value=self.home / "r.receipt"), \
                patch.object(display.stop.capture, "current_revision", return_value="f" * 40):
            display.stop.record(Path.cwd(), display.stop.task_id("s-1"), "s-1", guard, payload, target, binding,
                                decision.receipt, [])
            self.assertEqual(display.shown(event, self.home / "none", guard), text)
            event["delta"] += " "
            self.assertEqual(display.shown(event, self.home / "none", guard), display.WITHHELD)


if __name__ == "__main__":
    unittest.main()

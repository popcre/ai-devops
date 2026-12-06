#!/usr/bin/env python3
"""Offline regression tests for the read-only shared-db closeout check."""

import json
import contextlib
import io
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

from bash_resolution import resolve_bash

ROOT = Path(__file__).resolve().parents[1]
CHECKER = ROOT / "bin/ai-shared-db-closeout-check"
SESSION = "11111111-2222-4333-8444-555555555555"
FOREIGN = "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee"
MIMO_SESSION = "ses_ffe5ea423b44affe0LH2gvduI6"
FOREIGN_MIMO = "ses_aaaaaaaaaaaaaaaaBBBBBBBBBB"
# The checker's resolve_session() reads exactly these. A live AI session exports
# its own, which must not leak into the fixture's child environment.
CHECKER_IDENTITY_VARIABLES = (
    "CODEX_THREAD_ID",
    "CLAUDE_CODE_SESSION_ID",
    "MIMO_SESSION_ID",
    "ANTIGRAVITY_CONVERSATION_ID",
    "AGY_CONVERSATION_ID",
)


def lock_latch_file(handle):
    """Hold the machine-wide closeout latch the way the checker does (issue #2540)."""
    if os.name == "nt":
        import msvcrt
        handle.seek(0)
        msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
    else:
        import fcntl
        fcntl.flock(handle.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)


def unlock_latch_file(handle):
    try:
        if os.name == "nt":
            import msvcrt
            handle.seek(0)
            msvcrt.locking(handle.fileno(), msvcrt.LK_UNLCK, 1)
        else:
            import fcntl
            fcntl.flock(handle.fileno(), fcntl.LOCK_UN)
    except (OSError, ValueError):
        pass
    finally:
        try:
            handle.close()
        except OSError:
            pass


def issue(number, owner, state="active", expires="2026-10-14T00:00:00Z", suffix=""):
    return {
        "number": number,
        "state": "open",
        "labels": [{"name": "db-claim"}],
        "body": ("```db-claim\nversion: 20261015000000\nwrites:\n  - table core.widget\n```\n"
                 f"```db-author-lease\nowner: {owner}\nbranch: codex/test\nworktree: /tmp/test\n"
                 f"expires_at: {expires}\ncapacity_state: {state}\n```{suffix}"),
    }


def nonclaim_issue(number, labels=None):
    return {"number": number, "state": "open",
            "labels": [{"name": label} for label in (labels if labels is not None else ["triage"])],
            "body": "ordinary open issue"}


def legacy_issue(number, prose):
    # shared-db claims from the pre-lease era (and hand-written ones like #5449)
    # carry only a db-claim fence. The lane tooling still parses them as legacy
    # claims that protect their objects; the closeout checker must tolerate them.
    return {"number": number, "state": "open",
            "labels": [{"name": "db-claim"}],
            "body": ("```db-claim\nversion: none\nobjects:\n  - table core.widget\n```\n\n"
                     f"{prose}")}


def stage_message(holder="github-actions:555", kind="preview", owner="none"):
    return (f"db-coordination {kind} request-1 pr=none head={'a' * 40}\n\n"
            "lease_version: 1\n"
            f"kind: {kind}\n"
            f"holder_id: {holder}\n"
            f"github_run_id: none\ngithub_run_attempt: none\nowner: {owner}\npr: none\n"
            f"head_sha: {'a' * 40}\nmigration_versions: none\n"
            "acquired_at: 2026-10-15T00:00:00Z\ngeneration: 1")


class CloseoutCheck(unittest.TestCase):
    def test_request_timeout_still_returns_structured_failure(self):
        source = CHECKER.read_text(encoding="utf-8").split("<<'PY'\n", 1)[1].rsplit("\nPY", 1)[0]
        namespace = {"__name__": "closeout_test"}
        exec(compile(source, str(CHECKER), "exec"), namespace)
        output = io.StringIO()
        noise = io.StringIO()
        with patch.dict(os.environ, {"CODEX_THREAD_ID": SESSION,
                                    "AI_SHARED_DB_CLOSEOUT_BASH": "bash",
                                    "AI_SHARED_DB_CLOSEOUT_GH_SCRIPT": "ai-gh",
                                    "AI_SHARED_DB_CLOSEOUT_LATCH_DIR": str(self.root / "latch")}, clear=True), \
                patch.object(sys, "argv", [str(CHECKER)]), \
                patch("subprocess.run", side_effect=subprocess.TimeoutExpired("ai-gh", 600)), \
                contextlib.redirect_stdout(output), contextlib.redirect_stderr(noise):
            status = namespace["main"]()
        self.assertEqual(status, 2)
        summary = json.loads(output.getvalue())
        self.assertFalse(summary["ok"])
        self.assertEqual(summary["error"], "GitHub request timed out")

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.repo = self.root / "repo"
        bindir = self.repo / "bin"
        bindir.mkdir(parents=True)
        self.calls = self.root / "calls.jsonl"
        self.data = self.root / "data.json"
        self.checker = bindir / "ai-shared-db-closeout-check"
        self.checker.write_bytes(CHECKER.read_bytes())
        self.bash, self._msys_bin = resolve_bash()
        self.assertIsNotNone(self.bash, "Bash is required to run the checker")
        gh_impl = self.root / "fake-ai-gh.py"
        gh_impl.write_text(r'''#!/usr/bin/env python3
import json, os, sys, time
args = sys.argv[1:]
with open(os.environ["FAKE_GH_CALLS"], "a", encoding="utf-8") as f:
    f.write(json.dumps(args) + "\n")
data = json.load(open(os.environ["FAKE_GH_DATA"], encoding="utf-8"))
if args[:2] == ["auth", "status"]:
    sys.exit(data.get("auth_exit", 0))
if data.get("inherited_output_seconds"):
    import subprocess
    subprocess.Popen([sys.executable, "-c",
                      "import time; time.sleep(" + str(data["inherited_output_seconds"]) + ")"])
if data.get("sleep_seconds"):
    time.sleep(float(data["sleep_seconds"]))
if args[:1] != ["api"]:
    print("unexpected command", file=sys.stderr); sys.exit(2)
path = args[-1]
for entry in data.get("failures", []):
    if entry["path"] == path:
        print(entry.get("stderr", "gh: API failure"), file=sys.stderr); sys.exit(entry.get("code", 1))
if path.startswith("repos/popcre/shared-db/issues?"):
    output = data.get("open_pages", [[{"number": 900, "state": "open", "labels": [{"name": "triage"}], "body": "ordinary open issue"}]])
    if "first_open_pages" in data:
        with open(os.environ["FAKE_GH_CALLS"], encoding="utf-8") as f:
            if sum(path in json.loads(line) for line in f) == 1:
                output = data["first_open_pages"]
elif path.startswith("search/issues?"):
    output = data.get("search", {"total_count": 0, "incomplete_results": False, "items": []})
elif "/git/ref/" in path:
    stage = path.rsplit("/", 1)[-1]
    record = data.get("stages", {}).get(stage)
    if record is None:
        print("gh: Not Found (HTTP 404)", file=sys.stderr); sys.exit(1)
    output = {"object": {"sha": record["sha"]}}
elif "/git/commits/" in path:
    sha = path.rsplit("/", 1)[-1]
    output = {"message": data.get("messages", {}).get(sha, "")}
else:
    print("gh: unexpected endpoint", file=sys.stderr); sys.exit(2)
if "raw_stdout_bytes" in data:
    sys.stdout.buffer.write(bytes(data["raw_stdout_bytes"]))
    sys.exit(0)
malformed = data.get("malformed", {})
for suffix, raw in malformed.items():
    if path.endswith(suffix):
        print(raw); sys.exit(0)
if data.get("raw_utf8_json"):
    sys.stdout.buffer.write(json.dumps(output, ensure_ascii=False).encode("utf-8") + b"\n")
else:
    print(json.dumps(output))
''', encoding="utf-8")
        gh = bindir / "ai-gh"
        gh.write_text('''#!/usr/bin/env bash
set -eu
for candidate in python python3; do
  path="$(command -v "$candidate" 2>/dev/null || true)"
  if [ -n "$path" ] && "$path" -c 'import sys; raise SystemExit(0 if sys.version_info.major == 3 else 1)' >/dev/null 2>&1; then
    exec "$path" "$FAKE_GH_IMPL" "$@"
  fi
done
exit 127
''', encoding="utf-8")
        gh.chmod(0o644)
        self.checker.chmod(0o755)
        self.env = {key: value for key, value in os.environ.items()
                    if key not in CHECKER_IDENTITY_VARIABLES}
        self.env.update({
            "PATH": os.pathsep.join([str(bindir)] + ([self._msys_bin] if self._msys_bin else []) + [self.env.get('PATH', '')]),
            "FAKE_GH_CALLS": str(self.calls),
            "FAKE_GH_DATA": str(self.data),
            "FAKE_GH_IMPL": str(gh_impl),
            "CODEX_THREAD_ID": SESSION,
            "AI_SHARED_DB_CLOSEOUT_LATCH_DIR": str(self.root / "latch"),
        })
        self.write_data({"open_pages": [[nonclaim_issue(900)]], "search": {"total_count": 0, "incomplete_results": False, "items": []},
                         "stages": {}, "messages": {}})

    def write_data(self, data):
        self.data.write_text(json.dumps(data), encoding="utf-8")

    def run_check(self, *args, env=None, legacy_locale=False):
        child_env = self.env.copy() if env is None else env.copy()
        if legacy_locale:
            child_env.update({"LC_ALL": "C", "LANG": "C", "PYTHONUTF8": "0",
                              "PYTHONCOERCECLOCALE": "0"})
        return subprocess.run([self.bash, str(self.checker), *args], capture_output=True, text=True,
                              env=child_env, check=False)

    def summary(self, result):
        self.assertTrue(result.stdout.strip(), result.stderr)
        return json.loads(result.stdout)

    def calls_made(self):
        return [json.loads(line) for line in self.calls.read_text().splitlines()] if self.calls.exists() else []

    def test_missing_identity_fails_before_any_github_call(self):
        env = self.env.copy()
        for var in CHECKER_IDENTITY_VARIABLES:
            env.pop(var, None)
        result = self.run_check(env=env)
        self.assertEqual(result.returncode, 2)
        self.assertIn("session identity is missing", self.summary(result)["error"])
        self.assertEqual(self.calls_made(), [])

    def test_explicit_identity_cannot_override_different_client_identity(self):
        result = self.run_check("--session-id", FOREIGN)
        self.assertEqual(result.returncode, 2)
        self.assertIn("sources disagree", self.summary(result)["error"])
        self.assertEqual(self.calls_made(), [])

    def test_conflicting_client_identity_environment_variables_refuse(self):
        env = self.env.copy()
        env["CLAUDE_CODE_SESSION_ID"] = FOREIGN
        result = self.run_check(env=env)
        self.assertEqual(result.returncode, 2)
        self.assertIn("sources disagree", self.summary(result)["error"])
        self.assertEqual(self.calls_made(), [])

    def test_unparseable_env_identity_does_not_veto_valid_explicit_id(self):
        # #2431: a ZCode harness "sess_"-prefixed CLAUDE_CODE_SESSION_ID is
        # neither a bare UUID nor a MiMo ses_ token. It must not fail the run
        # when the explicit --session-id is a valid MiMo id.
        env = self.env.copy()
        env.pop("CODEX_THREAD_ID")
        env["CLAUDE_CODE_SESSION_ID"] = f"sess_{SESSION}"
        result = self.run_check("--session-id", MIMO_SESSION, env=env)
        self.assertEqual(result.returncode, 0, result.stderr)
        summary = self.summary(result)
        self.assertTrue(summary["ok"])
        self.assertEqual(summary["session_id"], MIMO_SESSION)

    def test_normalizing_env_identity_disagreeing_with_explicit_id_still_fails(self):
        # The env-veto fix must not weaken disagreement: CODEX_THREAD_ID
        # normalizes fine and names a different session than the explicit id.
        env = self.env.copy()
        env["CLAUDE_CODE_SESSION_ID"] = f"sess_{SESSION}"
        result = self.run_check("--session-id", MIMO_SESSION, env=env)
        self.assertEqual(result.returncode, 2)
        self.assertIn("sources disagree", self.summary(result)["error"])
        self.assertEqual(self.calls_made(), [])

    def test_unparseable_explicit_id_still_fails_despite_valid_env_identity(self):
        # A malformed explicit id is never silently replaced by the environment.
        result = self.run_check("--session-id", "sess_short")
        self.assertEqual(result.returncode, 2)
        self.assertIn("session identity must be", self.summary(result)["error"])
        self.assertEqual(self.calls_made(), [])

    def test_deadline_exceeded_emits_structured_failure(self):
        # The total wall-clock bound must turn a stalled ai-gh queue wait into
        # the standard failure JSON with exit 2 instead of silent waiting.
        self.write_data({"open_pages": [[nonclaim_issue(900)]], "stages": {}, "messages": {},
                         "sleep_seconds": 10, "inherited_output_seconds": 10})
        env = self.env.copy()
        env["AI_SHARED_DB_CLOSEOUT_DEADLINE_SECONDS"] = "2"
        started = time.monotonic()
        result = self.run_check(env=env)
        self.assertLess(time.monotonic() - started, 8)
        self.assertEqual(result.returncode, 2)
        summary = self.summary(result)
        self.assertFalse(summary["ok"])
        self.assertEqual(summary["error"], "deadline exceeded while waiting for ai-gh admission")

    def test_invalid_deadline_fails_closed_before_any_github_call(self):
        env = self.env.copy()
        for value, error in (("soon", "a positive number of seconds"),
                             ("NaN", "a positive number of seconds"),
                             ("Infinity", "a positive number of seconds"),
                             ("3600", "at most 1800 seconds")):
            with self.subTest(value=value):
                env["AI_SHARED_DB_CLOSEOUT_DEADLINE_SECONDS"] = value
                result = self.run_check(env=env)
                self.assertEqual(result.returncode, 2)
                self.assertIn(error, self.summary(result)["error"])
                self.assertEqual(self.calls_made(), [])

    def test_progress_goes_to_stderr_and_stdout_stays_one_json_line(self):
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(result.stdout.splitlines()), 1)
        summary = json.loads(result.stdout)
        self.assertTrue(summary["ok"])
        self.assertTrue(result.stderr.splitlines()[0].startswith(
            "ai-shared-db-closeout-check: session"), result.stderr)
        self.assertIn("ai-gh call 1 (auth status) waiting for admission", result.stderr)
        self.assertIn("ai-gh call 1 (auth status) finished in", result.stderr)
        self.assertIn("includes admission wait", result.stderr)

    def test_unsuccessful_auth_probe_never_checks_claims(self):
        for status, error in (
            (1, "GitHub authentication is unavailable"),
            (75, "GitHub request deferred by the shared throttle"),
        ):
            with self.subTest(status=status):
                self.calls.write_text("")
                self.write_data({"auth_exit": status})
                result = self.run_check()
                self.assertEqual(result.returncode, 2)
                summary = self.summary(result)
                self.assertFalse(summary["ok"])
                self.assertEqual(summary["error"], error)
                self.assertEqual(self.calls_made(), [["auth", "status", "--hostname", "github.com"]])

    def mimo_env(self, session=MIMO_SESSION):
        env = self.env.copy()
        for var in CHECKER_IDENTITY_VARIABLES:
            env.pop(var, None)
        env["MIMO_SESSION_ID"] = session
        return env

    def antigravity_env(self, var="ANTIGRAVITY_CONVERSATION_ID", session=SESSION):
        env = self.env.copy()
        for name in CHECKER_IDENTITY_VARIABLES:
            env.pop(name, None)
        env[var] = session
        return env

    def test_mimo_session_env_is_accepted(self):
        self.write_data({"open_pages": [[nonclaim_issue(80)]], "search": {"total_count": 0, "incomplete_results": False, "items": []},
                         "stages": {}, "messages": {}})
        result = self.run_check(env=self.mimo_env())
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.summary(result)["ok"])
        self.assertEqual(self.summary(result)["session_id"], MIMO_SESSION)

    def test_mimo_explicit_session_id_is_accepted(self):
        env = self.mimo_env()
        env.pop("MIMO_SESSION_ID")
        result = self.run_check("--session-id", MIMO_SESSION, env=env)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.summary(result)["session_id"], MIMO_SESSION)

    def test_mimo_session_case_is_preserved_and_foreign_case_does_not_block(self):
        self.write_data({"open_pages": [[issue(81, f"MiMo chat {FOREIGN_MIMO.lower()} on edge-dev")]],
                         "stages": {}, "messages": {}})
        result = self.run_check(env=self.mimo_env())
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.summary(result)["ok"])

    def test_mimo_chat_owner_label_blocks(self):
        self.write_data({"open_pages": [[issue(82, f"MiMo chat {MIMO_SESSION} on edge-dev")]],
                         "stages": {}, "messages": {}})
        result = self.run_check(env=self.mimo_env())
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(self.summary(result)["blocking_claims"], [{"issue": 82}])

    def test_foreign_mimo_owner_does_not_block(self):
        self.write_data({"open_pages": [[issue(83, f"MiMo chat {FOREIGN_MIMO} on edge-dev")]],
                         "stages": {}, "messages": {}})
        result = self.run_check(env=self.mimo_env())
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.summary(result)["ok"])

    def test_unsupported_owner_label_with_mimo_session_fails_closed(self):
        self.write_data({"open_pages": [[issue(84, f"legacy-owner={MIMO_SESSION};retained")]],
                         "stages": {}, "messages": {}})
        result = self.run_check(env=self.mimo_env())
        self.assertEqual(result.returncode, 2)
        self.assertIn("unsupported format", self.summary(result)["error"])

    def test_malformed_mimo_session_id_is_refused(self):
        env = self.mimo_env("ses_short")
        result = self.run_check(env=env)
        self.assertEqual(result.returncode, 2)
        self.assertIn("session identity must be", self.summary(result)["error"])
        self.assertEqual(self.calls_made(), [])

    def test_mimo_session_and_uuid_sources_disagree(self):
        env = self.mimo_env()
        env["CODEX_THREAD_ID"] = SESSION
        result = self.run_check(env=env)
        self.assertEqual(result.returncode, 2)
        self.assertIn("sources disagree", self.summary(result)["error"])
        self.assertEqual(self.calls_made(), [])

    def test_owned_active_relinquished_and_expired_claims_all_block(self):
        rows = (
            ("active", "active", "2026-10-16T01:00:00Z"),
            ("relinquished", "relinquished", "2026-10-14T00:00:00Z"),
            ("expired", "active", "2026-10-14T00:00:00Z"),
        )
        for label, capacity, expires in rows:
            with self.subTest(state=label):
                self.calls.unlink(missing_ok=True)
                self.write_data({"open_pages": [[issue(17, f"Codex chat {SESSION} on edge-dev", capacity, expires)]],
                                 "stages": {}, "messages": {}})
                result = self.run_check()
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertEqual(self.summary(result)["blocking_claims"], [{"issue": 17}])

    def test_lease_free_claim_signature_ownership(self):
        for identity, expected in ((SESSION, 1), (SESSION[:8], 1),
                                   (FOREIGN, 0), (FOREIGN[:8], 0),
                                   (MIMO_SESSION, 0)):
            with self.subTest(identity=identity):
                row = nonclaim_issue(5423, ["db-claim"])
                row["body"] = ("```db-claim\nversion: 20261102135312\nobjects:\n"
                               "  - table core.character\n```\n\nClose when merged or abandoned.\n\n"
                               f"Posted by Claude chat {identity} on hetz")
                self.write_data({"open_pages": [[row]]})
                result = self.run_check()
                self.assertEqual(result.returncode, expected, result.stdout + result.stderr)
                self.assertEqual(self.summary(result)["blocking_claims"],
                                 [{"issue": 5423}] if expected else [])

    def test_lease_free_mimo_owner_blocks(self):
        row = nonclaim_issue(5423, ["db-claim"])
        row["body"] = f"Posted by MiMo chat {MIMO_SESSION} on edge-dev"
        self.write_data({"open_pages": [[row]]})
        result = self.run_check(env=self.mimo_env())
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertEqual(self.summary(result)["blocking_claims"], [{"issue": 5423}])

    def test_lease_free_windows_line_endings_preserve_owner(self):
        row = nonclaim_issue(5423, ["db-claim"])
        row["body"] = ("```db-claim\r\nversion: 20261102135312\r\n```\r\n\r\n"
                       f"Posted by Codex chat {SESSION} on edge-dev\r\n")
        self.write_data({"open_pages": [[row]]})
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertEqual(self.summary(result)["blocking_claims"], [{"issue": 5423}])

    def test_lease_free_unreadable_or_ambiguous_owner_implicated_session_fails_closed(self):
        signature = f"Posted by Codex chat {SESSION} on edge-dev"
        for body in (signature + f"\nPosted by Codex chat {FOREIGN} on edge-dev",
                     signature + "\nPosted by Claude chat unknown on hetz",
                     f"```text\n{signature}\n```",
                     "```db-author-lease\nowner: missing closing fence\n" + signature):
            with self.subTest(body=body):
                row = nonclaim_issue(5423, ["db-claim"])
                row["body"] = body
                self.write_data({"open_pages": [[row]]})
                result = self.run_check()
                self.assertEqual(result.returncode, 2, result.stdout)
                self.assertFalse(self.summary(result)["ok"])

    def test_lease_free_unreadable_owner_without_session_identity_does_not_block(self):
        # A claim that implicates no session identity must not fail closeout for
        # sessions it cannot belong to; blanket failure is the outage this tool
        # must not reproduce.
        for body in ("no owner", "Posted by Claude chat unknown on hetz"):
            with self.subTest(body=body):
                row = nonclaim_issue(5423, ["db-claim"])
                row["body"] = body
                self.write_data({"open_pages": [[row]]})
                result = self.run_check()
                self.assertEqual(result.returncode, 0, result.stdout)
                self.assertTrue(self.summary(result)["ok"])

    def test_repeated_lease_free_signatures_preserve_session_ownership(self):
        for identity, expected in ((SESSION, 1), (SESSION[:8], 1),
                                   (FOREIGN, 0), (FOREIGN[:8], 0), (MIMO_SESSION, 0)):
            with self.subTest(identity=identity):
                row = nonclaim_issue(5449, ["db-claim"])
                signature = f"Posted by Codex chat {identity} on edge-dev3"
                row["body"] = signature + "\n\nUpdated evidence.\n\n" + signature
                self.write_data({"open_pages": [[row]]})
                result = self.run_check()
                self.assertEqual(result.returncode, expected, result.stdout + result.stderr)
                self.assertEqual(self.summary(result)["blocking_claims"],
                                 [{"issue": 5449}] if expected else [])

    def test_existing_lease_remains_authoritative_over_posting_signature(self):
        row = issue(5423, SESSION, suffix=f"\nPosted by Claude chat {FOREIGN} on hetz")
        self.write_data({"open_pages": [[row]]})
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertEqual(self.summary(result)["blocking_claims"], [{"issue": 5423}])

    def test_lease_free_named_signature_ownership(self):
        # Display name + short id (docs/standing-rules-details.md "GitHub
        # signature"): the name is decoration, the id in parentheses is the
        # identity. Renames must not change who owns the claim.
        for body, expected in (
                (f'Posted by Codex chat "Pull latest ai-devops repo" ({SESSION[:8]}) on edge-dev', 1),
                (f'posted by Codex chat "renamed session" ({SESSION[:8]}) on edge-dev', 1),
                (f'Posted by Claude chat ({SESSION[:8]}) on hetz', 1),
                (f'Posted by Codex chat "name" ({SESSION}) on edge-dev', 1),
                (f'Posted by Codex chat "name" ({FOREIGN[:8]}) on edge-dev', 0),
                (f'Posted by ZCode chat "shared-db sweep" (sess_9ed78740) on edge-dev', 0),
                (f'Posted by MiMo chat "name" ({MIMO_SESSION[:12]}) on edge-dev', 0)):
            with self.subTest(body=body):
                row = nonclaim_issue(5450, ["db-claim"])
                row["body"] = body
                self.write_data({"open_pages": [[row]]})
                result = self.run_check()
                self.assertEqual(result.returncode, expected, result.stdout + result.stderr)
                self.assertEqual(self.summary(result)["blocking_claims"],
                                 [{"issue": 5450}] if expected else [])

    def test_lease_free_renamed_signature_is_still_one_owner(self):
        row = nonclaim_issue(5451, ["db-claim"])
        first = f'Posted by Codex chat "old name" ({SESSION[:8]}) on edge-dev'
        second = f'Posted by Codex chat "new name" ({SESSION[:8]}) on edge-dev'
        row["body"] = first + "\n\nRenamed.\n\n" + second
        self.write_data({"open_pages": [[row]]})
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertEqual(self.summary(result)["blocking_claims"], [{"issue": 5451}])

    def test_lease_free_full_token_in_parens_matches_legacy_owner(self):
        row = nonclaim_issue(5452, ["db-claim"])
        named = f'Posted by Codex chat "name" ({SESSION}) on edge-dev'
        legacy = f"Posted by Codex chat {SESSION} on edge-dev"
        row["body"] = named + "\n\nSame signer.\n\n" + legacy
        self.write_data({"open_pages": [[row]]})
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertEqual(self.summary(result)["blocking_claims"], [{"issue": 5452}])

    def test_lease_free_zcode_signature_blocks_zcode_session(self):
        zcode = "sess_9ed78740-9d9d-4622-9fbd-09f4b00dd4d7"
        row = nonclaim_issue(5453, ["db-claim"])
        row["body"] = f'Posted by ZCode chat "shared-db sweep" ({zcode[:13].upper()}) on edge-dev'
        env = self.env.copy()
        env.pop("CODEX_THREAD_ID", None)
        self.write_data({"open_pages": [[row]]})
        result = self.run_check("--session-id", zcode, env=env)
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertEqual(self.summary(result)["blocking_claims"], [{"issue": 5453}])
        row["body"] = f"Unrecognized owner {zcode.upper()}"
        self.write_data({"open_pages": [[row]]})
        result = self.run_check("--session-id", zcode, env=env)
        self.assertEqual(result.returncode, 2, result.stdout)

    def test_antigravity_env_vars_are_accepted_and_disagreements_fail_closed(self):
        for var in ("ANTIGRAVITY_CONVERSATION_ID", "AGY_CONVERSATION_ID"):
            with self.subTest(var=var):
                self.write_data({"open_pages": [[nonclaim_issue(901)]],
                                 "search": {"total_count": 0, "incomplete_results": False, "items": []},
                                 "stages": {}, "messages": {}})
                result = self.run_check(env=self.antigravity_env(var=var))
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(self.summary(result)["session_id"], SESSION)
        both_agree = self.antigravity_env("ANTIGRAVITY_CONVERSATION_ID", SESSION)
        both_agree["AGY_CONVERSATION_ID"] = SESSION.upper()
        result = self.run_check(env=both_agree)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.summary(result)["session_id"], SESSION)
        both_disagree = self.antigravity_env("ANTIGRAVITY_CONVERSATION_ID", SESSION)
        both_disagree["AGY_CONVERSATION_ID"] = FOREIGN
        result = self.run_check(env=both_disagree)
        self.assertEqual(result.returncode, 2)
        self.assertIn("sources disagree", self.summary(result)["error"])

    def test_antigravity_id_bearing_claims_and_signatures(self):
        env = self.antigravity_env()
        for row, expected in (
            (issue(5460, f"Antigravity chat {SESSION} on edge-dev"), 1),
            (issue(5461, f"Antigravity chat {FOREIGN} on edge-dev"), 0),
            (nonclaim_issue(5462, ["db-claim"]) | {"body": f'Posted by Antigravity chat "Work" ({SESSION[:8]}) on edge-dev'}, 1),
            (nonclaim_issue(5463, ["db-claim"]) | {"body": f"Posted by Antigravity chat ({SESSION[:8]}) on edge-dev"}, 1),
            (nonclaim_issue(5464, ["db-claim"]) | {"body": f"Posted by Antigravity chat {SESSION} on edge-dev"}, 1),
            (nonclaim_issue(5465, ["db-claim"]) | {"body": f'Posted by Antigravity chat "Work" ({FOREIGN[:8]}) on edge-dev'}, 0),
        ):
            with self.subTest(issue=row["number"]):
                self.write_data({"open_pages": [[row]], "stages": {}, "messages": {}})
                result = self.run_check(env=env)
                self.assertEqual(result.returncode, expected, result.stdout + result.stderr)
                self.assertEqual(self.summary(result)["blocking_claims"],
                                 [{"issue": row["number"]}] if expected else [])

    def test_antigravity_display_name_only_claims_fail_closed(self):
        bodies = (
            'Posted by Antigravity chat "My Shared DB Work" on edge-dev',
            'Posted by Antigravity chat "Title A" on edge-dev\n\nPosted by Antigravity chat "Title B" on edge-dev',
            issue(5470, 'Antigravity chat "My Shared DB Work" on edge-dev')["body"],
        )
        for run_env in (self.antigravity_env(), self.env):
            for body in bodies:
                with self.subTest(body=body, is_agy=("ANTIGRAVITY_CONVERSATION_ID" in run_env)):
                    row = nonclaim_issue(5471, ["db-claim"])
                    row["body"] = body
                    self.write_data({"open_pages": [[row]], "stages": {}, "messages": {}})
                    result = self.run_check(env=run_env)
                    self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
                    self.assertFalse(self.summary(result)["ok"])

    def test_antigravity_display_name_only_stage_fails_closed(self):
        sha = "f" * 40
        self.write_data({
            "open_pages": [[nonclaim_issue(900)]],
            "stages": {"preview": {"sha": sha}},
            "messages": {sha: stage_message(owner='Antigravity chat "My Shared DB Work" on edge-dev')},
        })
        result = self.run_check(env=self.antigravity_env())
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertFalse(self.summary(result)["ok"])

    def test_relinquished_handoff_ready_claim_still_blocks_until_owner_changes(self):
        ready = issue(18, f"codex/{SESSION}-4152", "relinquished",
                      suffix="\n\nOwner handoff-ready receipt was recorded.")
        self.write_data({"open_pages": [[ready]], "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(self.summary(result)["blocking_claims"], [{"issue": 18}])

    def test_raw_uppercase_session_uuid_owner_is_normalized_and_blocks(self):
        self.write_data({"open_pages": [[issue(19, SESSION.upper())]], "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(self.summary(result)["blocking_claims"], [{"issue": 19}])

    def test_unsupported_owner_label_with_session_uuid_fails_closed(self):
        self.write_data({"open_pages": [[issue(20, f"legacy-owner={SESSION};retained")]],
                         "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 2)
        self.assertIn("unsupported format", self.summary(result)["error"])

    def test_foreign_owner_and_uuid_in_unrelated_issue_text_do_not_block(self):
        row = issue(21, f"Claude chat {FOREIGN} on edge-dev")
        row["body"] += f"\nOld session note: {SESSION}"
        self.write_data({"open_pages": [[row]], "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.summary(result)["ok"])

    def test_legacy_claim_without_lease_does_not_block_unrelated_session(self):
        row = legacy_issue(61, f"Posted by Codex chat {FOREIGN} on edge-dev3")
        self.write_data({"open_pages": [[row]], "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stderr)
        summary = self.summary(result)
        self.assertTrue(summary["ok"])
        self.assertEqual(summary["open_claims_checked"], 1)

    def test_legacy_claim_with_own_session_identity_blocks(self):
        row = legacy_issue(62, f"owner Codex chat {SESSION} on edge-dev3\n\n"
                               f"Posted by Codex chat {SESSION} on edge-dev3")
        self.write_data({"open_pages": [[row]], "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(self.summary(result)["blocking_claims"], [{"issue": 62}])

    def test_legacy_claim_identity_is_case_insensitive_for_uuid_sessions(self):
        row = legacy_issue(63, f"Posted by Codex chat {SESSION.upper()} on edge-dev3")
        self.write_data({"open_pages": [[row]], "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(self.summary(result)["blocking_claims"], [{"issue": 63}])

    def test_legacy_claim_with_own_mimo_identity_blocks(self):
        env = self.mimo_env()
        row = legacy_issue(64, f"Posted by MiMo chat {MIMO_SESSION} on edge-dev")
        self.write_data({"open_pages": [[row]], "stages": {}, "messages": {}})
        result = self.run_check(env=env)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(self.summary(result)["blocking_claims"], [{"issue": 64}])

    def test_legacy_claim_with_foreign_mimo_identity_does_not_block(self):
        env = self.mimo_env()
        row = legacy_issue(65, f"Posted by MiMo chat {FOREIGN_MIMO} on edge-dev")
        self.write_data({"open_pages": [[row]], "stages": {}, "messages": {}})
        result = self.run_check(env=env)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.summary(result)["ok"])

    def test_double_lease_claim_does_not_block_unrelated_session(self):
        row = issue(66, f"Codex chat {FOREIGN} on edge-dev")
        row["body"] += f"\n```db-author-lease\nowner: Codex chat {FOREIGN} on edge-dev\n```"
        self.write_data({"open_pages": [[row]], "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.summary(result)["ok"])

    def test_double_lease_claim_with_own_session_identity_fails_closed(self):
        row = issue(67, f"Codex chat {FOREIGN} on edge-dev")
        row["body"] += f"\n```db-author-lease\nowner: Codex chat {FOREIGN} on edge-dev\n```"
        row["body"] += f"\nOld session note: {SESSION}"
        self.write_data({"open_pages": [[row]], "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 2, result.stdout)
        self.assertFalse(self.summary(result)["ok"])

    def test_zero_claims_uses_search_crosscheck(self):
        self.write_data({"open_pages": [[nonclaim_issue(50)]], "search": {"total_count": 0, "incomplete_results": False, "items": []},
                         "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.summary(result)["open_issues_seen"], 1)
        self.assertTrue(any(args[-1].startswith("search/issues?") for args in self.calls_made()))

    def test_nonclaim_issue_with_null_body_is_valid(self):
        row = nonclaim_issue(59)
        row["body"] = None
        self.write_data({"open_pages": [[row]], "search": {"total_count": 0, "incomplete_results": False,
                                                               "items": []}, "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_empty_or_pr_only_issue_listing_fails_closed(self):
        for pages in ([], [[]], [[{"number": 51, "pull_request": {"url": "https://api.github.com/pulls/51"}}]]):
            with self.subTest(pages=pages):
                self.calls.unlink(missing_ok=True)
                self.write_data({"open_pages": pages, "stages": {}, "messages": {}})
                result = self.run_check()
                self.assertEqual(result.returncode, 2)
                self.assertIn("contained no issues", self.summary(result)["error"])
                self.assertFalse(any(args[-1].startswith("search/issues?") for args in self.calls_made()))

    def test_nonclaim_listing_must_agree_with_search(self):
        self.write_data({"open_pages": [[nonclaim_issue(52)]],
                         "search": {"total_count": 1, "incomplete_results": False, "items": [{"number": 53}]},
                         "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 2)
        self.assertIn("search found open db-claim", self.summary(result)["error"])

    def test_unlabelled_claim_body_fails_closed(self):
        row = nonclaim_issue(54)
        row["body"] = "```db-author-lease\nowner: " + SESSION + "\n```"
        self.write_data({"open_pages": [[row]], "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 2)
        self.assertIn("missing the db-claim label", self.summary(result)["error"])

    def test_malformed_issue_labels_fail_closed(self):
        for labels in (None, "db-claim", ["db-claim"], [{"name": 17}]):
            with self.subTest(labels=labels):
                row = nonclaim_issue(55)
                if labels is None:
                    row.pop("labels")
                else:
                    row["labels"] = labels
                self.write_data({"open_pages": [[row]], "stages": {}, "messages": {}})
                result = self.run_check()
                self.assertEqual(result.returncode, 2)
                self.assertIn("malformed issue labels", self.summary(result)["error"])

    def test_malformed_claim_listing_retries_and_still_blocks_owned_claim(self):
        owned = issue(55, f"Codex chat {SESSION} on edge-dev")
        self.write_data({"first_open_pages": [[{**owned, "body": None}]],
                         "open_pages": [[owned]]})
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(self.summary(result)["blocking_claims"], [{"issue": 55}])
        self.assertIn("retrying the open issue listing once", result.stderr)
        self.assertEqual(sum("/issues?" in args[-1] for args in self.calls_made()), 2)

    def test_repeated_malformed_claim_listing_fails_closed_after_one_retry(self):
        self.write_data({"open_pages": [[None]]})
        result = self.run_check()
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertIn("malformed claim issue", self.summary(result)["error"])
        self.assertEqual(len(self.calls_made()), 3)  # auth and two listings, no stage reads

    def test_wrong_label_does_not_match_db_claim(self):
        self.write_data({"open_pages": [[nonclaim_issue(56, ["db-claim-extra"])]],
                         "search": {"total_count": 0, "incomplete_results": False, "items": []}, "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.summary(result)["open_claims_checked"], 0)

    def test_pull_requests_are_excluded_from_issue_label_validation(self):
        pr = {"number": 57, "pull_request": {"url": "https://api.github.com/pulls/57"}}
        self.write_data({"open_pages": [[pr, nonclaim_issue(58)]], "search": {"total_count": 0, "incomplete_results": False, "items": []},
                         "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.summary(result)["open_issues_seen"], 1)

    def test_paginated_owned_claim_blocks(self):
        self.write_data({"open_pages": [[issue(31, f"codex-chat-{FOREIGN}@edge-dev")],
                                          [issue(32, f"codex/{SESSION}-4152", "relinquished")]],
                         "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stderr)
        summary = self.summary(result)
        self.assertEqual(summary["open_claims_checked"], 2)
        self.assertEqual(summary["blocking_claims"], [{"issue": 32}])

    def test_owned_stage_holder_blocks(self):
        sha = "b" * 40
        self.write_data({"open_pages": [[nonclaim_issue(900)]], "stages": {"preview": {"sha": sha}},
                         "messages": {sha: stage_message(SESSION)}})
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(self.summary(result)["blocking_stages"], [{"stage": "preview"}])

    def test_owned_stage_owner_label_blocks_with_foreign_workflow_holder(self):
        sha = "d" * 40
        self.write_data({"open_pages": [[nonclaim_issue(900)]], "stages": {"preview": {"sha": sha}},
                         "messages": {sha: stage_message(owner=f"Claude chat {SESSION} on edge-dev")}})
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(self.summary(result)["blocking_stages"], [{"stage": "preview"}])

    def test_foreign_stage_owner_and_holder_substring_do_not_block(self):
        sha = "e" * 40
        message = stage_message(holder="github-actions:555",
                                owner=f"Claude chat {FOREIGN} on edge-dev")
        self.write_data({"open_pages": [[nonclaim_issue(900)]], "stages": {"preview": {"sha": sha}},
                         "messages": {sha: message}})
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.summary(result)["ok"])

    def test_authenticated_stage_404_is_absent(self):
        self.write_data({"open_pages": [[nonclaim_issue(900)]], "stages": {}, "messages": {}})
        env = self.env.copy()
        env["GH_HOST"] = "example.invalid"
        env["AI_SHARED_DB_CLOSEOUT_BASH"] = "/bin/false"
        env["AI_SHARED_DB_CLOSEOUT_GH_SCRIPT"] = "/bin/false"
        result = self.run_check(env=env)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.summary(result)["ok"])
        for args in self.calls_made():
            if args[:1] == ["api"]:
                self.assertIn("--hostname", args)
                self.assertEqual(args[args.index("--hostname") + 1], "github.com")

    def test_cygpath_adaptation_and_python3_fallback(self):
        cygpath_log = self.root / "cygpath.jsonl"
        cygpath = self.repo / "bin/cygpath"
        cygpath.write_text('#!/usr/bin/env python3\n'
                           'import json, os, sys\n'
                           'with open(os.environ["CYGPATH_LOG"], "a") as f: f.write(json.dumps(sys.argv[1:]) + "\\n")\n'
                           'print(sys.argv[-1])\n', encoding="utf-8")
        cygpath.chmod(0o755)
        fake_python = self.repo / "bin/python"
        fake_python.write_text("#!/usr/bin/env bash\nexit 1\n", encoding="utf-8")
        fake_python.chmod(0o755)
        env = self.env.copy()
        env["CYGPATH_LOG"] = str(cygpath_log)
        result = self.run_check(env=env)
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = [json.loads(line) for line in cygpath_log.read_text().splitlines()]
        self.assertEqual(len(calls), 2)
        self.assertTrue(all(call[0] == "-m" for call in calls))
        self.assertEqual(self.summary(result)["open_claims_checked"], 0)

    def test_api_failure_and_malformed_response_fail_closed(self):
        endpoint = "repos/popcre/shared-db/issues?state=open&per_page=100"
        cases = [
            ({"open_pages": [[nonclaim_issue(900)]], "stages": {}, "messages": {},
              "failures": [{"path": endpoint, "stderr": "gh: Forbidden (HTTP 403)"}]}, "GitHub request failed"),
            ({"open_pages": [[nonclaim_issue(900)]], "stages": {}, "messages": {},
              "malformed": {"issues?state=open&per_page=100": "{}"}},
             "claim pages have an invalid shape"),
            ({"open_pages": [[nonclaim_issue(900)]], "search": {"total_count": "0",
              "incomplete_results": False, "items": []}, "stages": {}, "messages": {}},
             "db-claim search cross-check was malformed"),
        ]
        for data, error in cases:
            with self.subTest(error=error):
                self.calls.unlink(missing_ok=True)
                self.write_data(data)
                result = self.run_check()
                self.assertEqual(result.returncode, 2)
                self.assertIn(error, self.summary(result)["error"])

    def test_utf8_issue_body_decodes_with_legacy_locale_and_foreign_owner_passes(self):
        self.write_data({"open_pages": [[issue(41, f"codex-chat-{FOREIGN}@edge-dev",
                                                 suffix="\u008f")]],
                         "stages": {}, "messages": {}, "raw_utf8_json": True})
        result = self.run_check(legacy_locale=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        summary = self.summary(result)
        self.assertTrue(summary["ok"])
        self.assertEqual(summary["open_claims_checked"], 1)

    def test_utf8_issue_body_decodes_and_owned_claim_still_blocks(self):
        self.write_data({"open_pages": [[issue(42, f"codex-chat-{SESSION}@edge-dev",
                                                 suffix="\u008f")]],
                         "stages": {}, "messages": {}, "raw_utf8_json": True})
        result = self.run_check(legacy_locale=True)
        self.assertEqual(result.returncode, 1, result.stderr)
        summary = self.summary(result)
        self.assertFalse(summary["ok"])
        self.assertEqual(summary["blocking_claims"], [{"issue": 42}])

    def test_invalid_utf8_fails_closed_with_structured_json(self):
        self.write_data({"open_pages": [[nonclaim_issue(900)]], "stages": {}, "messages": {},
                         "raw_stdout_bytes": [0x8F]})
        result = self.run_check(legacy_locale=True)
        self.assertEqual(result.returncode, 2)
        summary = self.summary(result)
        self.assertFalse(summary["ok"])
        self.assertEqual(summary["error"], "GitHub response was not valid UTF-8")

    def test_malformed_stage_commit_fails_closed(self):
        sha = "c" * 40
        self.write_data({"open_pages": [[nonclaim_issue(900)]], "stages": {"preview": {"sha": sha}},
                         "messages": {sha: "unrecognized commit"}})
        result = self.run_check()
        self.assertEqual(result.returncode, 2)
        self.assertIn("canonical lease format", self.summary(result)["error"])

    def test_latch_held_elsewhere_fails_closed_before_any_github_call(self):
        latch_dir = self.root / "latch"
        latch_dir.mkdir(parents=True, exist_ok=True)
        handle = open(latch_dir / "run.lock", "a+")
        lock_latch_file(handle)
        self.addCleanup(lambda: unlock_latch_file(handle))
        env = self.env.copy()
        env["AI_SHARED_DB_CLOSEOUT_DEADLINE_SECONDS"] = "3"
        result = self.run_check(env=env)
        self.assertEqual(result.returncode, 2, result.stderr)
        summary = self.summary(result)
        self.assertFalse(summary["ok"])
        self.assertIn("latch", summary["error"])
        self.assertEqual(self.calls_made(), [])

    def test_latch_is_released_after_a_run(self):
        self.write_data({"open_pages": [[nonclaim_issue(900)]], "stages": {}, "messages": {}})
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.summary(result)["ok"])
        latch_dir = self.root / "latch"
        latch_dir.mkdir(parents=True, exist_ok=True)
        handle = open(latch_dir / "run.lock", "a+")
        lock_latch_file(handle)
        unlock_latch_file(handle)

    def test_second_run_waits_for_latch_then_completes(self):
        self.write_data({"open_pages": [[nonclaim_issue(900)]], "stages": {}, "messages": {}})
        latch_dir = self.root / "latch"
        latch_dir.mkdir(parents=True, exist_ok=True)
        handle = open(latch_dir / "run.lock", "a+")
        lock_latch_file(handle)
        self.addCleanup(lambda: unlock_latch_file(handle))
        env = self.env.copy()
        env["AI_SHARED_DB_CLOSEOUT_DEADLINE_SECONDS"] = "60"
        proc = subprocess.Popen([str(self.bash), str(self.checker)],
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env)
        try:
            time.sleep(1.5)
            self.assertEqual(self.calls_made(), [], "run must wait on the latch before any GitHub call")
        finally:
            unlock_latch_file(handle)
        stdout, stderr = proc.communicate(timeout=60)
        self.assertEqual(proc.returncode, 0, stderr)
        self.assertTrue(json.loads(stdout)["ok"])
        self.assertGreaterEqual(len(self.calls_made()), 1)
        self.assertIn("latch", stderr)


if __name__ == "__main__":
    unittest.main()

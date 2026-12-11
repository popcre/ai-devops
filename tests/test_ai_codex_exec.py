#!/usr/bin/env python3
"""Offline tests for bin/ai-codex-exec and tools/codex_exec_runner.py."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RUNNER = os.path.join(ROOT, "tools", "codex_exec_runner.py")

FAKE_CODEX = textwrap.dedent("""\
    #!/usr/bin/env python3
    import json, os, sys
    state = os.environ["FAKE_CODEX_STATE"]
    mode_file = os.path.join(state, "mode")
    mode = open(mode_file, encoding="utf-8").read().strip() if os.path.exists(mode_file) else "ok"
    argv = sys.argv[1:]
    if argv == ["--version"]:
        print("codex-cli 0.174.0")
        sys.exit(0)
    if argv == ["login", "status"]:
        if mode == "not-logged-in":
            print("Not logged in", file=sys.stderr)
            sys.exit(1)
        print("Logged in using ChatGPT")
        sys.exit(0)
    if argv and argv[0] == "exec":
        prompt = sys.stdin.buffer.read().decode("utf-8").replace("\\r\\n", "\\n")
        report_path = argv[argv.index("-o") + 1] if "-o" in argv else None
        cwd_path = argv[argv.index("-C") + 1] if "-C" in argv else os.getcwd()
        rec = {
            "argv": argv,
            "prompt": prompt,
            "cwd": cwd_path,
            "env_db": {
                k: os.environ.get(k)
                for k in (
                    "DATABASE_URL",
                    "BRAIN_TEST_DATABASE_URL",
                    "TEST_DATABASE_URL",
                    "PGHOST",
                    "PGPORT",
                    "PGUSER",
                    "PGDATABASE",
                )
            },
        }
        with open(os.path.join(state, "codex_calls.jsonl"), "a", encoding="utf-8") as fh:
            fh.write(json.dumps(rec) + "\\n")
        if mode == "auth-warning":
            print(
                "2026-12-08T00:00:00Z ERROR failed to refresh available models: 401 token_expired",
                file=sys.stderr,
                flush=True,
            )
        print(json.dumps({"type": "thread.started", "thread_id": "thread-123"}), flush=True)
        print(
            json.dumps(
                {
                    "type": "item.started",
                    "item": {"id": "c1", "type": "command_execution", "command": "echo hi"},
                }
            ),
            flush=True,
        )
        print(
            json.dumps(
                {
                    "type": "item.completed",
                    "item": {
                        "id": "c1",
                        "type": "command_execution",
                        "command": "echo hi",
                        "exit_code": 0,
                    },
                }
            ),
            flush=True,
        )
        if mode == "edit":
            target = os.path.join(cwd_path, "created.txt")
            with open(target, "w", encoding="utf-8") as fh:
                fh.write("created by fake codex\\n")
            print(
                json.dumps(
                    {
                        "type": "item.completed",
                        "item": {
                            "id": "f1",
                            "type": "file_change",
                            "changes": [{"path": "created.txt", "kind": "add"}],
                        },
                    }
                ),
                flush=True,
            )
        if mode == "fail":
            print(json.dumps({"type": "turn.failed", "error": {"message": "boom"}}), flush=True)
            sys.exit(1)
        msg = "READY" if "Reply with exactly the word READY." in prompt else "PASS: completed fake task"
        print(
            json.dumps({"type": "item.completed", "item": {"id": "m1", "type": "agent_message", "text": msg}}),
            flush=True,
        )
        print(
            json.dumps(
                {
                    "type": "turn.completed",
                    "usage": {"input_tokens": 10, "cached_input_tokens": 5, "output_tokens": 3},
                }
            ),
            flush=True,
        )
        if report_path:
            with open(report_path, "w", encoding="utf-8") as rfh:
                rfh.write(msg + "\\n")
        sys.exit(0)
    print("unexpected args:", argv, file=sys.stderr)
    sys.exit(2)
""")

FAKE_PG_HELPER = textwrap.dedent("""\
    #!/usr/bin/env python3
    import json, os, sys
    tool = sys.argv[1]
    args = sys.argv[2:]
    state = os.environ["FAKE_PG_STATE"]
    with open(os.path.join(state, "pg_calls.jsonl"), "a", encoding="utf-8") as fh:
        fh.write(json.dumps({"tool": tool, "args": args}) + "\\n")
    if tool == "initdb":
        d = args[args.index("-D") + 1]
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "PG_VERSION"), "w", encoding="utf-8") as vh:
            vh.write("18\\n")
    sys.exit(0)
""")


def make_script(directory, name, content, extra_arg=None):
    path = os.path.join(directory, name)
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(content)
    os.chmod(path, 0o755)
    if os.name == "nt":
        cmd_path = path + ".cmd"
        arg_part = f" {extra_arg}" if extra_arg else ""
        with open(cmd_path, "w", encoding="utf-8", newline="\r\n") as ch:
            ch.write(f'@"{sys.executable}" "{path}"{arg_part} %*\r\n')
        return cmd_path
    return path


class CodexExecTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="test-ai-codex-exec-")
        self.addCleanup(lambda: shutil.rmtree(self.tmp, ignore_errors=True))

        self.codex_state = os.path.join(self.tmp, "codex-state")
        self.pg_state = os.path.join(self.tmp, "pg-state")
        self.state_home = os.path.join(self.tmp, "runner-home")
        self.pg_bin = os.path.join(self.tmp, "pg-bin")
        os.makedirs(self.codex_state)
        os.makedirs(self.pg_state)
        os.makedirs(self.pg_bin)

        self.fake_codex = make_script(self.tmp, "fake_codex", FAKE_CODEX)
        helper_py = os.path.join(self.pg_bin, "_pg_helper.py")
        with open(helper_py, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(FAKE_PG_HELPER)

        for tool in ("initdb", "pg_ctl", "psql", "pg_isready"):
            if os.name == "nt":
                with open(os.path.join(self.pg_bin, f"{tool}.cmd"), "w", encoding="utf-8", newline="\r\n") as ch:
                    ch.write(f'@"{sys.executable}" "{helper_py}" {tool} %*\r\n')
            else:
                tpath = os.path.join(self.pg_bin, tool)
                with open(tpath, "w", encoding="utf-8", newline="\n") as fh:
                    fh.write(f'#!/usr/bin/env bash\nexec "{sys.executable}" "{helper_py}" {tool} "$@"\n')
                os.chmod(tpath, 0o755)

        self.repo = os.path.join(self.tmp, "sample-repo")
        os.makedirs(self.repo)
        subprocess.run(["git", "init", "-q", "-b", "main", self.repo], check=True)
        with open(os.path.join(self.repo, "README.md"), "w", encoding="utf-8") as fh:
            fh.write("hello\n")
        g = ["git", "-C", self.repo, "-c", "user.name=Test", "-c", "user.email=test@example.com"]
        subprocess.run(g[:3] + ["add", "README.md"], check=True)
        subprocess.run(g + ["commit", "-qm", "init"], check=True)

        self.env = dict(
            os.environ,
            AI_CODEX_EXEC_BIN=self.fake_codex,
            AI_CODEX_EXEC_PG_BIN=self.pg_bin,
            AI_CODEX_EXEC_HOME=self.state_home,
            FAKE_CODEX_STATE=self.codex_state,
            FAKE_PG_STATE=self.pg_state,
            PYTHONDONTWRITEBYTECODE="1",
        )

    def run_cli(self, *args, check=True):
        res = subprocess.run(
            [sys.executable, RUNNER, *args],
            env=self.env,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            stdin=subprocess.DEVNULL,
        )
        if check and res.returncode != 0:
            self.fail(
                f"command {args} failed ({res.returncode}):\nSTDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}"
            )
        return res

    def read_calls(self, path):
        with open(path, encoding="utf-8") as fh:
            return [json.loads(line) for line in fh if line.strip()]

    def test_defaults_and_effort_validation(self):
        res = self.run_cli(
            "run",
            "--repo", self.repo,
            "--no-fetch",
            "--base", "HEAD",
            "--prompt", "check defaults",
            "--json-summary",
        )
        meta = json.loads(res.stdout)
        self.assertEqual(meta["model"], "gpt-6.2-sol")
        self.assertEqual(meta["effort"], "medium")
        self.assertEqual(meta["status"], "completed")
        self.assertFalse(meta["auth_warning"])
        self.assertIn("thread started (thread-123)", res.stderr)
        self.assertTrue(os.path.isfile(meta["events"]))
        self.assertTrue(os.path.isfile(meta["report"]))

        calls = self.read_calls(os.path.join(self.codex_state, "codex_calls.jsonl"))
        self.assertEqual(len(calls), 1)
        argv = calls[0]["argv"]
        self.assertIn("gpt-6.2-sol", argv)
        self.assertIn('model_reasoning_effort="medium"', argv)

        res_low = self.run_cli(
            "run",
            "--repo", self.repo,
            "--no-fetch",
            "--base", "HEAD",
            "--effort", "low",
            "--prompt", "check low",
            "--json-summary",
        )
        self.assertEqual(json.loads(res_low.stdout)["effort"], "low")

        for bad in ("high", "xhigh", "max", "none", "minimal"):
            bad_res = self.run_cli(
                "run",
                "--repo", self.repo,
                "--effort", bad,
                "--prompt", "bad",
                check=False,
            )
            self.assertEqual(bad_res.returncode, 2)
            self.assertIn("invalid reasoning effort", bad_res.stderr)

    def test_luna_and_terra_allow_high_xhigh_max(self):
        for model in ("gpt-6-luna", "gpt-6.1-terra"):
            for effort in ("low", "medium", "high", "xhigh", "max"):
                with self.subTest(model=model, effort=effort):
                    res = self.run_cli(
                        "run",
                        "--repo", self.repo,
                        "--no-fetch",
                        "--base", "HEAD",
                        "--model", model,
                        "--effort", effort,
                        "--prompt", f"check {model} {effort}",
                        "--json-summary",
                    )
                    meta = json.loads(res.stdout)
                    self.assertEqual(meta["model"], model)
                    self.assertEqual(meta["effort"], effort)
                    argv = self.read_calls(os.path.join(self.codex_state, "codex_calls.jsonl"))[-1]["argv"]
                    self.assertIn(model, argv)
                    self.assertIn(f'model_reasoning_effort="{effort}"', argv)

            for bad in ("none", "minimal", "ultra"):
                with self.subTest(model=model, bad_effort=bad):
                    bad_res = self.run_cli(
                        "run",
                        "--repo", self.repo,
                        "--model", model,
                        "--effort", bad,
                        "--prompt", "bad",
                        check=False,
                    )
                    self.assertEqual(bad_res.returncode, 2)
                    self.assertIn("invalid reasoning effort", bad_res.stderr)

        for model, effort in (("gpt-6-luna", "high"), ("gpt-6.1-terra", "max")):
            doc_res = self.run_cli("doctor", "--model", model, "--effort", effort)
            self.assertIn(f"effort: {effort}", doc_res.stdout)

    def test_astra_is_blocked_for_exec(self):
        for model in ("gpt-6.2-astra", "gpt-6-astra"):
            for effort in ("low", "medium", "high", "xhigh", "max"):
                with self.subTest(model=model, effort=effort):
                    astra_res = self.run_cli(
                        "run",
                        "--repo", self.repo,
                        "--model", model,
                        "--effort", effort,
                        "--prompt", "blocked",
                        check=False,
                    )
                    self.assertEqual(astra_res.returncode, 2)
                    self.assertIn("blocked", astra_res.stderr)

        for effort in ("low", "medium"):
            doc_res = self.run_cli(
                "doctor",
                "--model", "gpt-6.2-astra",
                "--effort", effort,
                check=False,
            )
            self.assertEqual(doc_res.returncode, 2)
            self.assertIn("blocked", doc_res.stderr)

    def test_worktree_edit_list_status_and_cleanup(self):
        with open(os.path.join(self.codex_state, "mode"), "w", encoding="utf-8") as fh:
            fh.write("edit\n")

        res = self.run_cli(
            "run",
            "--repo", self.repo,
            "--worktree",
            "--no-fetch",
            "--base", "HEAD",
            "--name", "wt-edit",
            "--prompt", "create a file",
            "--json-summary",
        )
        meta = json.loads(res.stdout)
        self.assertTrue(meta["created_worktree"])
        self.assertFalse(meta["worktree_removed"])
        self.assertTrue(os.path.isfile(os.path.join(meta["workdir"], "created.txt")))
        self.assertGreaterEqual(meta["changed_files"], 1)

        ls_res = self.run_cli("list")
        self.assertIn(meta["run_id"], ls_res.stdout)

        st_res = self.run_cli("status", meta["run_id"])
        self.assertEqual(json.loads(st_res.stdout)["run_id"], meta["run_id"])

        refuse_res = self.run_cli("cleanup", meta["run_id"], check=False)
        self.assertNotEqual(refuse_res.returncode, 0)
        self.assertIn("uncommitted changes", refuse_res.stderr)
        self.assertTrue(os.path.isdir(meta["workdir"]))

        force_res = self.run_cli("cleanup", meta["run_id"], "--force")
        self.assertIn("removed", force_res.stdout)
        self.assertFalse(os.path.isdir(meta["workdir"]))

    def test_cleanup_if_clean_auto_removes(self):
        res = self.run_cli(
            "run",
            "--repo", self.repo,
            "--worktree",
            "--no-fetch",
            "--base", "HEAD",
            "--name", "clean-probe",
            "--cleanup-if-clean",
            "--prompt", "read only probe",
            "--json-summary",
        )
        meta = json.loads(res.stdout)
        self.assertTrue(meta["created_worktree"])
        self.assertTrue(meta["worktree_removed"])
        self.assertFalse(os.path.isdir(meta["workdir"]))

    def test_pg_lifecycle_and_cleanup_on_failure(self):
        with open(os.path.join(self.codex_state, "mode"), "w", encoding="utf-8") as fh:
            fh.write("fail\n")

        res = self.run_cli(
            "run",
            "--repo", self.repo,
            "--no-fetch",
            "--base", "HEAD",
            "--pg",
            "--pg-db", "smoke_db",
            "--pg-extensions", "vector",
            "--prompt", "fail intentionally",
            "--json-summary",
            check=False,
        )
        self.assertNotEqual(res.returncode, 0)
        meta = json.loads(res.stdout)
        self.assertEqual(meta["status"], "failed")
        self.assertTrue(meta["pg_used"])

        codex_calls = self.read_calls(os.path.join(self.codex_state, "codex_calls.jsonl"))
        env_db = codex_calls[-1]["env_db"]
        self.assertTrue(env_db["DATABASE_URL"].startswith("postgresql://postgres@127.0.0.1:"))
        self.assertEqual(env_db["DATABASE_URL"], env_db["BRAIN_TEST_DATABASE_URL"])
        self.assertEqual(env_db["PGDATABASE"], "smoke_db")
        self.assertIn("Runtime Environment (Managed by ai-codex-exec)", codex_calls[-1]["prompt"])

        pg_calls = self.read_calls(os.path.join(self.pg_state, "pg_calls.jsonl"))
        tools_called = [c["tool"] for c in pg_calls]
        self.assertIn("initdb", tools_called)
        self.assertIn("pg_isready", tools_called)
        pg_ctl_calls = [c["args"] for c in pg_calls if c["tool"] == "pg_ctl"]
        self.assertTrue(any("start" in a for a in pg_ctl_calls))
        self.assertTrue(any("stop" in a for a in pg_ctl_calls))

        initdb_args = next(c["args"] for c in pg_calls if c["tool"] == "initdb")
        pgdata = initdb_args[initdb_args.index("-D") + 1]
        self.assertFalse(os.path.exists(pgdata))

        psql_calls = [" ".join(c["args"]) for c in pg_calls if c["tool"] == "psql"]
        self.assertTrue(any('CREATE DATABASE "smoke_db"' in s for s in psql_calls))
        self.assertTrue(any('CREATE EXTENSION IF NOT EXISTS "vector"' in s for s in psql_calls))

    def test_doctor_and_auth_warning_detection(self):
        ok_res = self.run_cli("doctor", "--live")
        self.assertIn("doctor: OK", ok_res.stdout)
        self.assertIn("live_auth_warning: false", ok_res.stdout)

        with open(os.path.join(self.codex_state, "mode"), "w", encoding="utf-8") as fh:
            fh.write("auth-warning\n")
        warn_res = self.run_cli("doctor", "--live", check=False)
        self.assertEqual(warn_res.returncode, 3)
        self.assertIn("live_auth_warning: true", warn_res.stdout)
        self.assertIn("doctor: FAILED", warn_res.stdout)

    def test_utf8_prompt_file_preserved(self):
        brief = os.path.join(self.tmp, "brief.md")
        text = "Check unicode arrows → and `backticks` and 'quotes' cleanly.\n"
        with open(brief, "w", encoding="utf-8") as fh:
            fh.write(text)

        self.run_cli(
            "run",
            "--repo", self.repo,
            "--no-fetch",
            "--base", "HEAD",
            "--prompt-file", brief,
        )
        calls = self.read_calls(os.path.join(self.codex_state, "codex_calls.jsonl"))
        self.assertEqual(calls[-1]["prompt"], text)


if __name__ == "__main__":
    unittest.main()

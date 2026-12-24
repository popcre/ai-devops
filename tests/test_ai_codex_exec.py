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
            "env_pkg": {
                k: os.environ.get(k)
                for k in (
                    "NODE_EXTRA_CA_CERTS",
                    "npm_config_cache",
                    "PIP_CACHE_DIR",
                    "UV_CACHE_DIR",
                    "YARN_CACHE_FOLDER",
                    "PNPM_STORE_DIR",
                    "COREPACK_HOME",
                )
            },
            "for_agent": os.environ.get("AI_DEVOPS_ANSWER_FOR_AGENT"),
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


def link_dir(target, path):
    if os.name == "nt":
        import _winapi

        _winapi.CreateJunction(target, path)
    else:
        os.symlink(target, path, target_is_directory=True)


def unlink_dir(path):
    if os.name == "nt":
        os.rmdir(path)
    else:
        os.unlink(path)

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
        for model in ("gpt-6.3-astra", "gpt-6.2-astra", "gpt-6-astra"):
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

        for model in ("gpt-6.3-astra", "gpt-6.2-astra", "gpt-6-astra"):
            for effort in ("low", "medium"):
                doc_res = self.run_cli(
                    "doctor",
                    "--model", model,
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

    def test_worktree_links_existing_packages_and_safe_cleanup(self):
        web_dir = os.path.join(self.repo, "packages", "web")
        os.makedirs(web_dir)
        with open(os.path.join(web_dir, "package.json"), "w", encoding="utf-8") as fh:
            fh.write('{"name":"web"}\n')
        subprocess.run(["git", "-C", self.repo, "add", "packages/web/package.json"], check=True)
        subprocess.run(
            ["git", "-C", self.repo, "-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "-qm", "add web package"],
            check=True,
        )

        source_files = [
            (os.path.join(self.repo, "node_modules", "demo", "index.js"), "root package\n"),
            (os.path.join(web_dir, "node_modules", "sub", "index.js"), "nested package\n"),
            (os.path.join(self.repo, ".venv", "pyvenv.cfg"), "home = python\n"),
            (os.path.join(self.repo, "scratch-untracked", "node_modules", "skip.js"), "not linked\n"),
        ]
        for path, content in source_files:
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w", encoding="utf-8") as fh:
                fh.write(content)

        first = self.run_cli(
            "run", "--repo", self.repo, "--worktree", "--no-fetch", "--base", "HEAD",
            "--cleanup-if-clean", "--prompt", "read only probe", "--json-summary",
        )
        first_meta = json.loads(first.stdout)
        self.assertEqual(set(first_meta["linked_packages"]), {"node_modules", "packages/web/node_modules"})
        self.assertEqual(first_meta["changed_files"], 0)
        self.assertTrue(first_meta["worktree_removed"])

        second = self.run_cli(
            "run", "--repo", self.repo, "--worktree", "--no-fetch", "--base", "HEAD",
            "--prompt", "read only probe", "--json-summary",
        )
        second_meta = json.loads(second.stdout)
        self.assertEqual(set(second_meta["linked_packages"]), {"node_modules", "packages/web/node_modules"})
        self.assertTrue(os.path.isfile(os.path.join(second_meta["workdir"], "node_modules", "demo", "index.js")))
        self.assertTrue(os.path.isfile(os.path.join(second_meta["workdir"], "packages", "web", "node_modules", "sub", "index.js")))
        self.assertFalse(os.path.exists(os.path.join(second_meta["workdir"], ".venv")))
        with open(os.path.join(second_meta["workdir"], "node_modules", "demo", "index.js"), "w", encoding="utf-8") as fh:
            fh.write("private edit\n")
        brief = os.path.join(os.path.dirname(second_meta["report"]), "brief.md")
        with open(brief, encoding="utf-8") as fh:
            self.assertIn("Runtime Environment (Managed by ai-codex-exec)", fh.read())
        cleaned = self.run_cli("cleanup", second_meta["run_id"])
        self.assertIn("removed", cleaned.stdout)
        self.assertFalse(os.path.isdir(second_meta["workdir"]))

        for path, content in source_files:
            with open(path, encoding="utf-8") as fh:
                self.assertEqual(fh.read(), content)

        no_link = self.run_cli(
            "run", "--repo", self.repo, "--worktree", "--no-link-packages", "--no-fetch", "--base", "HEAD",
            "--cleanup-if-clean", "--prompt", "read only probe", "--json-summary",
        )
        self.assertEqual(json.loads(no_link.stdout)["linked_packages"], [])

    def test_cleanup_preserves_replaced_nested_links(self):
        nested = os.path.join(self.repo, "packages", "web")
        os.makedirs(os.path.join(nested, "node_modules"))
        with open(os.path.join(nested, "package.json"), "w", encoding="utf-8") as fh:
            fh.write("{}\n")
        git = ["git", "-C", self.repo]
        subprocess.run(git + ["add", "packages/web/package.json"], check=True)
        subprocess.run(
            git + ["-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "-qm", "add package"],
            check=True,
        )
        res = self.run_cli(
            "run", "--repo", self.repo, "--worktree", "--no-fetch", "--base", "HEAD",
            "--prompt", "probe", "--json-summary",
        )
        meta = json.loads(res.stdout)
        worktree_parent = os.path.join(meta["workdir"], "packages", "web")
        package_link = os.path.join(worktree_parent, "node_modules")
        unlink_dir(package_link)
        outside = os.path.join(self.tmp, "outside")
        os.mkdir(outside)
        link_dir(nested, package_link)
        refused = self.run_cli("cleanup", meta["run_id"], check=False)
        self.assertIn("uncommitted changes", refused.stderr)
        self.assertTrue(os.path.isdir(package_link))
        unlink_dir(package_link)
        os.rename(worktree_parent, worktree_parent + "-saved")
        outside_link = os.path.join(outside, "node_modules")
        link_dir(nested, outside_link)
        link_dir(outside, worktree_parent)
        refused = self.run_cli("cleanup", meta["run_id"], "--force", check=False)
        self.assertIn("cannot verify package links", refused.stderr)
        self.assertTrue(os.path.isdir(outside_link))

    def test_external_workspace_dependency_is_not_reused(self):
        package_dir = os.path.join(self.repo, "node_modules")
        os.mkdir(package_dir)
        target = self.repo if os.name == "nt" else ".."
        link_dir(target, os.path.join(package_dir, "workspace"))
        res = self.run_cli(
            "run", "--repo", self.repo, "--worktree", "--no-fetch", "--base", "HEAD",
            "--full-access", "--cleanup-if-clean", "--prompt", "probe", "--json-summary",
        )
        meta = json.loads(res.stdout)
        self.assertEqual(meta["linked_packages"], [])
        self.assertTrue(meta["worktree_removed"])

    @unittest.skipIf(os.name == "nt", "creating tracked symlinks requires Windows symlink privileges")
    def test_cleanup_preserves_tracked_root_package_link(self):
        os.symlink("README.md", os.path.join(self.repo, "node_modules"))
        git = ["git", "-C", self.repo, "-c", "core.symlinks=true"]
        subprocess.run(git + ["add", "node_modules"], check=True)
        subprocess.run(
            git + ["-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "-qm", "track link"],
            check=True,
        )
        subprocess.run(git + ["config", "core.symlinks", "true"], check=True)
        res = self.run_cli(
            "run", "--repo", self.repo, "--worktree", "--no-fetch", "--base", "HEAD",
            "--cleanup-if-clean", "--prompt", "probe", "--json-summary",
        )
        meta = json.loads(res.stdout)
        self.assertTrue(meta["worktree_removed"])
        self.assertTrue(os.path.islink(os.path.join(self.repo, "node_modules")))

    def test_network_flag_and_extra_ca_certs_handling(self):
        self.env["NODE_EXTRA_CA_CERTS"] = "/fake/zcode-ca-bundle.crt"

        def run_and_read(*flags):
            res = self.run_cli(
                "run", "--repo", self.repo, "--no-fetch", "--base", "HEAD", "--prompt", "network probe",
                *flags, "--json-summary",
            )
            return json.loads(res.stdout), self.read_calls(os.path.join(self.codex_state, "codex_calls.jsonl"))[-1]

        meta, call = run_and_read("--network")
        self.assertIn("sandbox_workspace_write.network_access=true", call["argv"])
        self.assertIsNone(call["env_pkg"]["NODE_EXTRA_CA_CERTS"])
        self.assertRegex(call["for_agent"], "^[0-9a-f]{32}$")
        cache_vars = ("npm_config_cache", "PIP_CACHE_DIR", "UV_CACHE_DIR", "YARN_CACHE_FOLDER", "PNPM_STORE_DIR", "COREPACK_HOME")
        self.assertTrue(all(call["env_pkg"][key] for key in cache_vars))
        cache_root = os.path.dirname(call["env_pkg"]["npm_config_cache"])
        self.assertFalse(os.path.exists(cache_root))
        self.assertTrue(meta["network"])
        self.assertTrue(meta["strip_extra_ca_certs"])

        readonly = self.run_cli(
            "run", "--repo", self.repo, "--network", "--sandbox", "read-only", "--prompt", "invalid", check=False,
        )
        self.assertEqual(readonly.returncode, 2)

        _meta, call = run_and_read()
        self.assertEqual(call["env_pkg"]["NODE_EXTRA_CA_CERTS"], "/fake/zcode-ca-bundle.crt")
        self.assertNotIn("sandbox_workspace_write.network_access=true", call["argv"])
        _meta, call = run_and_read("--keep-extra-ca-certs")
        self.assertEqual(call["env_pkg"]["NODE_EXTRA_CA_CERTS"], "/fake/zcode-ca-bundle.crt")
        _meta, call = run_and_read("--full-access")
        self.assertEqual(call["env_pkg"]["NODE_EXTRA_CA_CERTS"], "/fake/zcode-ca-bundle.crt")
        _meta, call = run_and_read("--full-access", "--network")
        self.assertIsNone(call["env_pkg"]["NODE_EXTRA_CA_CERTS"])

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
        self.env["NODE_EXTRA_CA_CERTS"] = "/fake/proxy-ca-bundle.crt"
        ok_res = self.run_cli("doctor", "--live")
        self.assertIn("doctor: OK", ok_res.stdout)
        self.assertIn("live_auth_warning: false", ok_res.stdout)
        call = self.read_calls(os.path.join(self.codex_state, "codex_calls.jsonl"))[-1]
        self.assertEqual(call["env_pkg"]["NODE_EXTRA_CA_CERTS"], "/fake/proxy-ca-bundle.crt")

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

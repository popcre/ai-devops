#!/usr/bin/env python3
"""Offline tests for bin/ai-second-opinion and its ai-glm/ai-muse shims (#2074).

A fake OpenCode records its arguments and answers; no provider is contacted."""
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import textwrap
import time
import unittest

from opencode_engine_seam import production_env, use_opencode_engines

use_opencode_engines()
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOOL = os.path.join(ROOT, "bin", "ai-second-opinion")

CODEX_SANDBOX = os.name == "nt" and subprocess.run(
    ["net", "localgroup", "CodexSandboxUsers"], capture_output=True).returncode == 0

# Every first turn needs a complete brief (tools/brief_check.py). The question
# is both the first and the last line; the fake engines echo one of them.
BRIEF_BODY = "".join(f"\n\n## {h}\n{h} for the test: enough real words to count as content."
                     for h in ("Background", "Evidence", "Material", "Question",
                               "Constraints", "Required output"))


def B(question):
    return question + BRIEF_BODY + "\n\n" + question

FAKE = textwrap.dedent("""\
    #!/usr/bin/env python3
    import json, os, sys, time
    state = os.environ["AI_REVIEW_SIMPLE_FAKE_STATE"]
    prompt = sys.stdin.buffer.read().decode("utf-8").replace("\\r\\n", "\\n")
    args = sys.argv[1:]
    with open(os.path.join(state, "calls.jsonl"), "a") as fh:
        fh.write(json.dumps({"args": args, "prompt": prompt, "cwd": os.getcwd(), "files": sorted(os.listdir("."))}) + "\\n")
    mode = open(os.path.join(state, "mode")).read().strip() if os.path.exists(os.path.join(state, "mode")) else "ok"
    if mode == "credit":
        print(json.dumps({"type": "error", "error": {"message": "status 429 rate limit exceeded"}}))
        sys.exit(1)
    if mode == "doctor-secret":
        print(json.dumps({"type": "error", "error": {"message": "status 503 api_key=" + os.environ.get("ZHIPU_API_KEY", "")}}))
        sys.exit(1)
    if mode == "doctor-answer-secret":
        print(json.dumps({"type": "text", "part": {"text": os.environ.get("ZHIPU_API_KEY", "")}}))
        sys.exit(0)
    if mode == "doctor-timeout":
        time.sleep(10)
    if mode == "need-models":
        # Real OpenCode 1.18 with an empty cache uses its bundled catalogue and dies.
        mp = os.environ.get("OPENCODE_MODELS_PATH", "")
        cat = json.load(open(mp)) if mp and os.path.isfile(mp) else {}
        if "glm-5.4" not in cat.get("zai-coding-plan", {}).get("models", {}):
            print(json.dumps({"type": "error", "error": {"message": "ProviderModelNotFoundError: Model not found: zai-coding-plan/glm-5.4"}}))
            sys.exit(1)
    if mode == "unicode":
        with open("NEW.txt", "w", encoding="utf-8") as fh:
            fh.write("made \\u2192 by fake\\n")
    if mode == "write":
        with open("NEW.txt", "w") as fh:
            fh.write("made by fake\\n")
    sid = "--session" in args and args[args.index("--session") + 1] or "ses_fake1"
    print(json.dumps({"type": "step_start", "sessionID": sid, "part": {}}))
    text = "ANSWER for: " + prompt.splitlines()[0]
    if mode == "verdict":
        text += "\\nVERDICT: APPROVE"
    if mode == "unicode":
        text = "ANSWER \\u2192 \\u2713 \\U0001F600\\nVERDICT: APPROVE"
    print(json.dumps({"type": "text", "sessionID": sid, "part": {"text": text}}))
""")


class SecondOpinion(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        t = self.tmp
        self.state = os.path.join(t, "fake")
        os.makedirs(self.state)
        fake = os.path.join(t, "opencode")
        with open(fake, "w") as fh:
            fh.write(FAKE)
        os.chmod(fake, 0o755)
        if os.name == "nt":
            # Windows cannot exec a shebang script; run the same fake through a .cmd shim.
            with open(fake + ".cmd", "w") as fh:
                fh.write('@"%s" "%s" %%*\r\n' % (sys.executable, fake))
            fake += ".cmd"
        secrets = os.path.join(t, "secrets")
        os.makedirs(secrets)
        for name in ("muse-api-key",):
            with open(os.path.join(secrets, name), "w") as fh:
                fh.write("k-123456789\n")
        with open(os.path.join(secrets, "zai-coding-plan-key.json"), "w") as fh:
            json.dump({"key": "k-123456789"}, fh)
        self.repo = os.path.join(t, "repo")
        subprocess.run(["git", "init", "-q", self.repo], check=True)
        with open(os.path.join(self.repo, "a.txt"), "w") as fh:
            fh.write("one\n")
        g = ["git", "-C", self.repo, "-c", "user.name=t", "-c", "user.email=t@l"]
        subprocess.run(g[:3] + ["add", "a.txt"], check=True)
        subprocess.run(g + ["commit", "-qm", "base"], check=True)
        with open(os.path.join(self.repo, "a.txt"), "a") as fh:
            fh.write("two\n")
        with open(os.path.join(self.repo, "untracked.txt"), "w") as fh:
            fh.write("u\n")
        self.env = dict(os.environ, AI_REVIEW_SIMPLE_OPENCODE=fake, AI_REVIEW_SIMPLE_SECRETS_DIR=secrets,
                        AI_REVIEW_SIMPLE_FAKE_STATE=self.state, PYTHONDONTWRITEBYTECODE="1",
                        AI_SECOND_OPINION_HOME=os.path.join(t, "so"),
                        AI_OPENCODE_MODELS_CACHE=os.path.join(t, "models-cache", "models.json"),
                        AI_OPENCODE_MODELS_URL=pathlib.Path(t, "catalogue.json").as_uri())
        with open(os.path.join(t, "catalogue.json"), "w") as fh:
            json.dump({"zai-coding-plan": {"models": {"glm-5.4": {}}}}, fh)
        for k in ("AI_MUSE_KEY", "ZAI_API_KEY"):
            self.env.pop(k, None)

    def tearDown(self):
        for d, dirs, files in os.walk(self.tmp):
            for x in dirs + files:
                try:
                    os.chmod(os.path.join(d, x), 0o700)
                except OSError:
                    pass
        shutil.rmtree(self.tmp, ignore_errors=True)

    def run_tool(self, *args, tool=None, stdin=""):
        cmd = [tool] if tool else [sys.executable, TOOL]
        return subprocess.run(cmd + list(args), cwd=self.repo, env=self.env, input=stdin,
                              capture_output=True, text=True)

    def calls(self):
        with open(os.path.join(self.state, "calls.jsonl")) as fh:
            return [json.loads(x) for x in fh]

    def test_one_shot_ask_is_read_only_copy(self):
        r = self.run_tool("glm", "ask", B("is this bounded?"))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("ANSWER for: is this bounded?", r.stdout)
        call = self.calls()[0]
        self.assertIn("second-opinion", call["args"])
        self.assertIn("zai-coding-plan/glm-5.4", call["args"])
        args = call["args"]
        self.assertEqual(args.count("--variant"), 1)
        self.assertEqual(args[args.index("--variant") + 1], "high")
        self.assertNotEqual(os.path.realpath(call["cwd"]), os.path.realpath(self.repo))
        with open(os.path.join(call["cwd"], "a.txt")) as fh:
            self.assertEqual(fh.read(), "one\ntwo\n")  # uncommitted edit carried over
        self.assertTrue(os.path.exists(os.path.join(call["cwd"], "untracked.txt")))
        self.assertFalse(os.access(os.path.join(call["cwd"], "a.txt"), os.W_OK))

    def test_glm_opencode_review_passes_high_variant(self):
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("verdict")
        head = subprocess.check_output(["git", "-C", self.repo, "rev-parse", "HEAD"], text=True).strip()
        out = os.path.join(self.tmp, "glm.json")
        result = subprocess.run([sys.executable, os.path.join(ROOT, "bin", "ai-review-simple"),
                                 "--provider", "glm", "--repo", self.repo, "--base", head,
                                 "--head", head, "--out", out],
                                env=self.env, capture_output=True, text=True, timeout=120)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        args = self.calls()[0]["args"]
        self.assertEqual(args[args.index("--model") + 1], "zai-coding-plan/glm-5.4")
        self.assertEqual(args.count("--variant"), 1)
        self.assertEqual(args[args.index("--variant") + 1], "high")

    def test_fresh_tree_gets_current_model_catalogue(self):
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("need-models")
        r = self.run_tool("glm", "ask", B("first run?"))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue(os.path.isfile(self.env["AI_OPENCODE_MODELS_CACHE"]))
        # Offline afterwards: the shared copy still seeds the next fresh tree.
        os.remove(os.path.join(self.tmp, "catalogue.json"))
        os.utime(self.env["AI_OPENCODE_MODELS_CACHE"], (0, 0))
        r = self.run_tool("glm", "ask", B("offline run?"))
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_named_session_continues(self):
        self.assertEqual(self.run_tool("glm", "new", "s1", B("first")).returncode, 0)
        r = self.run_tool("glm", "ask", "s1", "second")
        self.assertEqual(r.returncode, 0, r.stderr)
        c = self.calls()
        self.assertNotIn("--session", c[0]["args"])
        self.assertEqual(c[1]["args"][c[1]["args"].index("--session") + 1], "ses_fake1")
        listing = self.run_tool("glm", "list").stdout
        self.assertIn("s1\tread-only\tidle\tturns=2", listing)
        self.assertIn("second", self.run_tool("glm", "transcript", "s1").stdout)
        self.assertEqual(self.run_tool("glm", "delete", "s1").returncode, 0)
        self.assertEqual(self.run_tool("glm", "list").stdout, "")

    def test_review_without_verdict_is_incomplete(self):
        r = self.run_tool("glm", "review", "--base", "HEAD", B("Is this change correct?"))
        # #2853: the provider answered, so this is not exit 3 "unavailable".
        self.assertEqual(r.returncode, 4)
        self.assertIn("without a VERDICT", r.stderr)

    def test_incomplete_first_turn_is_refused_before_any_model_call(self):
        thin = "is this bounded?\n\n## Background\nWe changed the retry loop last week after an outage."
        template = open(os.path.join(ROOT, "templates", "delegation", "second-opinion-brief.md"),
                        encoding="utf-8").read()
        for args in (("glm", "ask", "is this bounded?"),
                     ("glm", "new", "thin", thin),
                     ("glm", "implement", "thin2", thin),
                     ("glm", "review", "--base", "HEAD"),
                     ("glm", "review", "--base", "HEAD", "Review this change."),
                     ("glm", "new", "blank", template)):  # bracket guidance is not content
            r = self.run_tool(*args)
            self.assertEqual(r.returncode, 2, (args, r.stderr))
            self.assertIn("brief is incomplete", r.stderr)
            self.assertIn("Evidence", r.stderr)
        self.assertFalse(os.path.exists(os.path.join(self.state, "calls.jsonl")))

    def test_continuation_turn_needs_no_full_brief(self):
        self.assertEqual(self.run_tool("glm", "new", "c1", B("first")).returncode, 0)
        r = self.run_tool("glm", "ask", "c1", "Your claim X is wrong because log line Y says Z.")
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_session_mode_mismatch_is_refused(self):
        self.assertEqual(self.run_tool("glm", "new", "ro", B("q")).returncode, 0)
        r = self.run_tool("glm", "implement", "ro", B("change it"))
        self.assertEqual(r.returncode, 2)

    def test_review_includes_diff(self):
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("verdict")
        r = self.run_tool("glm", "review", "--base", "HEAD", B("Is this change correct?"))
        self.assertEqual(r.returncode, 0, r.stderr)
        prompt = self.calls()[0]["prompt"]
        self.assertIn("+two", prompt)
        self.assertIn("VERDICT: APPROVE", prompt)

    def test_review_flags_missing_authority_when_knowledge_map_present(self):
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("verdict")
        os.makedirs(os.path.join(self.repo, "docs"), exist_ok=True)
        with open(os.path.join(self.repo, "docs", "knowledge-map.md"), "w", encoding="utf-8") as fh:
            fh.write("# Knowledge map\n")
        r = self.run_tool("glm", "review", "--base", "HEAD", B("Is this change correct?"))
        self.assertEqual(r.returncode, 0, r.stderr)
        prompt = self.calls()[0]["prompt"]
        self.assertIn("Verify authority separately. Flag missing access.", prompt)

    def test_missing_authority_rejects_author_evidence(self):
        root = pathlib.Path(self.repo)
        (root / "docs").mkdir(exist_ok=True)
        (root / "docs/knowledge-map.md").write_text("# Knowledge map")
        (root / ".ai-kb-review").mkdir()
        (root / ".ai-kb-review/evidence.txt").write_text("author supplied")
        r = self.run_tool("glm", "review", "--base", "HEAD", B("Is this change correct?"))
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("Unexpected reviewer directory", r.stderr)
        self.assertFalse(os.path.exists(os.path.join(self.state, "calls.jsonl")))

    def test_implement_returns_diff_and_leaves_checkout(self):
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("write")
        r = self.run_tool("glm", "implement", "i1", B("add a file"))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("implement", self.calls()[0]["args"])
        self.assertIn("+made by fake", r.stdout)
        self.assertFalse(os.path.exists(os.path.join(self.repo, "NEW.txt")))
        self.assertIn("+made by fake", self.run_tool("glm", "diff", "i1").stdout)

    def test_cp1252_stdout_prints_non_cp1252_answers(self):
        """#2869: Windows defaults a redirected stdout to cp1252."""
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("unicode")
        self.env.update(PYTHONIOENCODING="cp1252", PYTHONUTF8="0")
        answer = "ANSWER → ✓ \U0001F600".encode("utf-8")
        diff = "+made → by fake".encode("utf-8")
        for args, expected in (
                (("glm", "new", "u1", B("first")), answer),
                (("glm", "ask", "u1", "second"), answer),
                (("glm", "transcript", "u1"), answer),
                (("glm", "review", "--base", "HEAD", B("Is this change correct?")), answer),
                (("glm", "implement", "u2", B("add a file")), diff),
                (("glm", "diff", "u2"), diff)):
            r = subprocess.run([sys.executable, TOOL, *args], cwd=self.repo, env=self.env,
                               input=b"", capture_output=True)
            self.assertEqual(r.returncode, 0, (args, r.stderr))
            self.assertIn(expected, r.stdout, args)

    def test_cp1252_piped_prompt_is_read_as_utf8(self):
        """#2889: Windows defaults a piped stdin to cp1252."""
        self.env.update(PYTHONIOENCODING="cp1252", PYTHONUTF8="0")
        prompt = "check \u2192 \u0101 \u00e9 \U0001F600"
        r = subprocess.run([sys.executable, TOOL, "glm", "ask"], cwd=self.repo, env=self.env,
                           input=B(prompt).encode("utf-8-sig"), capture_output=True, timeout=120)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn(prompt, self.calls()[0]["prompt"])
        self.assertNotIn("\ufeff", self.calls()[0]["prompt"])

    def test_unavailable_is_exit_3(self):
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("credit")
        r = self.run_tool("glm", "ask", B("hello there"))
        self.assertEqual(r.returncode, 3)
        self.assertIn("rate limited", r.stderr)
        self.assertNotIn("out of credit", r.stderr)
        self.assertNotIn("k-123456789", r.stderr)

    def test_missing_key_is_exit_3(self):
        os.remove(os.path.join(self.env["AI_REVIEW_SIMPLE_SECRETS_DIR"], "zai-coding-plan-key.json"))
        self.assertEqual(self.run_tool("glm", "ask", B("hello there")).returncode, 3)
        self.assertEqual(self.run_tool("glm", "doctor").returncode, 3)

    def test_store_key_if_missing_and_stdin(self):
        r = self.run_tool("muse", "store-key", "--if-missing")
        self.assertIn("already present", r.stdout)
        os.remove(os.path.join(self.env["AI_REVIEW_SIMPLE_SECRETS_DIR"], "muse-api-key"))
        r = self.run_tool("muse", "store-key", stdin="new-key-value\n")
        self.assertEqual(r.returncode, 0, r.stderr)
        p = os.path.join(self.env["AI_REVIEW_SIMPLE_SECRETS_DIR"], "muse-api-key")
        with open(p) as fh:
            self.assertEqual(fh.read(), "new-key-value\n")
        if os.name != "nt":  # NTFS has no POSIX mode bits to check
            self.assertEqual(os.stat(p).st_mode & 0o777, 0o600)

    def assert_owner_only(self, path):
        """The same check ai-deepseek-agent's key_store_ok makes before a turn."""
        if os.name != "nt":
            self.assertEqual(os.stat(os.path.dirname(path)).st_mode & 0o777, 0o700)
            self.assertEqual(os.stat(path).st_mode & 0o777, 0o600)
            return
        ps = shutil.which("pwsh") or shutil.which("powershell")
        helper = os.path.join(ROOT, "bin", "windows-private-file.ps1")
        r = subprocess.run([ps, "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command",
                            f". '{helper}'; Assert-AiDevOpsPrivateAcl -Path '{os.path.dirname(path)}'; "
                            f"Assert-AiDevOpsPrivateAcl -Path '{path}'"], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_store_key_protects_new_and_existing_route_key(self):
        secrets = self.env["AI_REVIEW_SIMPLE_SECRETS_DIR"]
        p = os.path.join(secrets, "openrouter-reviewer-key")
        r = self.run_tool("muse", "store-key", "--route", "muse-openrouter", stdin="or-key\n")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assert_owner_only(p)
        # An existing key left readable by others is protected, not just accepted.
        if os.name == "nt":
            subprocess.run(["icacls", secrets, "/grant", "*S-1-5-32-545:(OI)(CI)(RX)"], check=True,
                           capture_output=True)
            subprocess.run(["icacls", p, "/grant", "*S-1-5-32-545:(RX)"], check=True, capture_output=True)
        else:
            os.chmod(secrets, 0o755)
            os.chmod(p, 0o644)
        r = self.run_tool("muse", "store-key", "--route", "muse-openrouter", "--if-missing")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("already present", r.stdout)
        self.assert_owner_only(p)
        with open(p) as fh:
            self.assertEqual(fh.read(), "or-key\n")

    def test_store_key_if_missing_replaces_a_junk_key_file(self):
        p = os.path.join(self.env["AI_REVIEW_SIMPLE_SECRETS_DIR"], "openrouter-reviewer-key")
        store = ("muse", "store-key", "--route", "muse-openrouter")
        with open(p, "w") as fh:
            fh.write("'\n")  # what 916 held (#3741)
        r = self.run_tool("deepseek", "doctor", "--route", "deepseek-openrouter")
        self.assertIn("key: MISSING", r.stdout)
        self.assertNotEqual(self.run_tool(*store, stdin="'\n").returncode, 0)
        r = self.run_tool(*store, "--if-missing", stdin="or-key\n")
        self.assertEqual(r.returncode, 0, r.stderr)
        with open(p) as fh:
            self.assertEqual(fh.read(), "or-key\n")

    def test_shipped_ai_muse_shim_fails_closed_before_engine_or_session(self):
        shim = os.path.join(ROOT, "bin", "ai-muse" + (".cmd" if os.name == "nt" else ""))
        commands = (("doctor",), ("doctor", "--live"),
                    ("ask", B("question")), ("new", "mothball-shim", B("question")),
                    ("review", "--base", "HEAD", B("review")),
                    ("implement", "mothball-shim-implement", B("change")))
        for args in commands:
            with self.subTest(args=args):
                result = self.run_tool(*args, tool=shim)
                self.assertEqual(result.returncode, 3, result.stderr)
                self.assertIn("mothballed", result.stdout + result.stderr)
                if args[0] == "doctor":
                    self.assertIn("doctor: FAILED", result.stdout)
                    self.assertNotIn("doctor: OK", result.stdout)
        self.assertFalse(os.path.exists(os.path.join(self.state, "calls.jsonl")))
        self.assertFalse(os.path.exists(os.path.join(self.env["AI_SECOND_OPINION_HOME"], "muse")))

    def test_mothballed_muse_keeps_existing_session_inspection_and_cleanup(self):
        session = os.path.join(self.env["AI_SECOND_OPINION_HOME"], "muse", "existing")
        os.makedirs(session)
        with open(os.path.join(session, "meta.json"), "w", encoding="utf-8") as fh:
            json.dump({"name": "existing", "mode": "read-only", "state": "idle", "turns": 1,
                       "created": time.time(), "updated": time.time(), "repo": self.repo,
                       "work": self.repo}, fh)
        with open(os.path.join(session, "transcript.md"), "w", encoding="utf-8") as fh:
            fh.write("saved Muse discussion\n")
        self.assertIn("existing\tread-only\tidle", self.run_tool("muse", "list").stdout)
        self.assertIn('"name": "existing"', self.run_tool("muse", "show", "existing").stdout)
        self.assertIn("saved Muse discussion", self.run_tool("muse", "transcript", "existing").stdout)
        self.assertEqual(self.run_tool("muse", "diff", "existing").returncode, 0)
        self.assertEqual(self.run_tool("muse", "abort", "existing").returncode, 0)
        self.assertEqual(self.run_tool("muse", "delete", "existing").returncode, 0)
        self.assertFalse(os.path.exists(session))

    def test_shims_route_to_provider(self):
        for prov in ("glm",):
            bf = os.path.join(self.tmp, f"brief-{prov}.md")  # .cmd shims cannot pass newlines
            with open(bf, "w", encoding="utf-8") as fh:
                fh.write(B(f"hi from {prov}"))
            r = self.run_tool("ask", "--prompt-file", bf, tool=os.path.join(ROOT, "bin", f"ai-{prov}" + (".cmd" if os.name == "nt" else "")))
            self.assertEqual(r.returncode, 0, r.stderr)
        models = [c["args"][c["args"].index("--model") + 1] for c in self.calls()]
        self.assertEqual(models, ["zai-coding-plan/glm-5.4"])

    def doctor_receipt(self):
        import pathlib
        paths = list(pathlib.Path(self.env["AI_SECOND_OPINION_HOME"]).glob(".doctor-diagnostics/glm/*/outcomes.json"))
        self.assertEqual(len(paths), 1)
        path = paths[0]
        if os.name != "nt":
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            self.assertEqual(path.parent.stat().st_mode & 0o777, 0o700)
        return json.loads(path.read_text()), path.read_text()

    def test_doctor_success_preserves_private_outcome_and_only_sends_ready_in_empty_repo(self):
        result = self.run_tool("glm", "doctor", "--live")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("live diagnostics:", result.stderr)
        receipt, text = self.doctor_receipt()
        self.assertEqual(receipt["status"], "passed")
        self.assertEqual([row["outcome"] for row in receipt["attempts"]], ["ready"])
        self.assertNotIn("k-123456789", text + result.stdout + result.stderr)
        call = self.calls()[0]
        self.assertEqual(call["prompt"], "Reply with exactly the word READY.")
        self.assertEqual(call["files"], [".git", "README"])
        self.assertNotIn("a.txt", call["files"])
        self.assertNotIn("untracked.txt", call["files"])
        self.assertFalse(os.path.exists(call["cwd"]))  # probe worktree still cleans up
        self.assertEqual(len(self.calls()), 1)

    def test_doctor_failure_retains_all_three_redacted_outcomes_without_qualification(self):
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("doctor-secret")
        result = self.run_tool("glm", "doctor", "--live")
        self.assertEqual(result.returncode, 3)
        receipt, text = self.doctor_receipt()
        self.assertEqual(receipt["status"], "failed")
        self.assertEqual(len(receipt["attempts"]), 3)
        self.assertTrue(all(row["exit_code"] == 3 for row in receipt["attempts"]))
        self.assertIn("[REDACTED]", text)
        self.assertNotIn("k-123456789", text + result.stdout + result.stderr)
        self.assertEqual(len(self.calls()), 3)

    def test_doctor_unexpected_answer_redacts_stdout_and_private_excerpt(self):
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("doctor-answer-secret")
        result = self.run_tool("glm", "doctor", "--live")
        self.assertEqual(result.returncode, 3)
        receipt, text = self.doctor_receipt()
        self.assertEqual(len(receipt["attempts"]), 3)
        self.assertTrue(all(row["outcome"] == "unexpected_reply" for row in receipt["attempts"]))
        self.assertIn("[REDACTED]", result.stdout)
        self.assertNotIn("k-123456789", result.stdout + result.stderr + text)

    def test_doctor_local_exception_is_redacted_retained_and_fails_without_retry(self):
        code = """import runpy, sys, os
ns = runpy.run_path(sys.argv[1])
def fail(*args, **kwargs):
    with open(os.path.join(os.environ['AI_REVIEW_SIMPLE_FAKE_STATE'], 'probe-path'), 'w') as fh:
        fh.write(args[2])
    raise RuntimeError('local failure k-123456789')
ns['main'].__globals__['start'] = fail
sys.exit(ns['main'](['glm', 'doctor', '--live']))
"""
        result = subprocess.run([sys.executable, "-c", code, TOOL], cwd=self.repo, env=self.env,
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 1)
        receipt, text = self.doctor_receipt()
        self.assertEqual(receipt["status"], "failed")
        self.assertEqual([row["outcome"] for row in receipt["attempts"]], ["local_error"])
        self.assertIn("RuntimeError", text)
        self.assertIn("[REDACTED]", text)
        self.assertNotIn("k-123456789", text + result.stdout + result.stderr)
        self.assertFalse(os.path.exists(os.path.join(self.state, "calls.jsonl")))
        with open(os.path.join(self.state, "probe-path")) as fh:
            self.assertFalse(os.path.exists(fh.read()))

    def test_doctor_timeout_retains_failed_attempts_and_does_not_pass(self):
        self.env["AI_SECOND_OPINION_TIMEOUT"] = "1"
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("doctor-timeout")
        result = self.run_tool("glm", "doctor", "--live")
        self.assertEqual(result.returncode, 3)
        receipt, text = self.doctor_receipt()
        self.assertEqual(receipt["status"], "failed")
        self.assertEqual([row["outcome"] for row in receipt["attempts"]], ["timeout"] * 3)
        self.assertTrue(all(row["elapsed_ms"] >= 900 for row in receipt["attempts"]))
        self.assertNotIn("k-123456789", text)
        self.assertEqual(len(self.calls()), 3)

    @unittest.skipUnless(hasattr(os, "killpg"), "POSIX process groups")
    def test_abort_stops_opencode_engine_in_its_own_session(self):
        """OpenCode runs in its own session; abort must reach it, not only the tool."""
        fake = os.path.join(self.tmp, "slow-opencode")
        with open(fake, "w") as fh:
            fh.write("#!/usr/bin/env python3\nimport os,sys,time\n"
                     "sys.stdin.read()\n"
                     "state=os.environ['AI_REVIEW_SIMPLE_FAKE_STATE']\n"
                     "tmp=os.path.join(state,'pid.tmp')\n"
                     "with open(tmp,'w') as f: f.write(str(os.getpid()))\n"
                     "os.replace(tmp,os.path.join(state,'pid'))\n"
                     "time.sleep(60)\n")
        os.chmod(fake, 0o755)
        env = dict(self.env, AI_REVIEW_SIMPLE_OPENCODE=fake)
        tool = subprocess.Popen([sys.executable, TOOL, "glm", "new", "ab", B("q")], cwd=self.repo,
                                env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        import threading
        threading.Thread(target=tool.wait, daemon=True).start()  # reap like a shell would
        engine = None
        try:
            pidfile = os.path.join(self.state, "pid")
            for _ in range(100):
                if os.path.exists(pidfile) and os.path.getsize(pidfile):
                    break
                time.sleep(0.1)
            self.assertTrue(os.path.exists(pidfile) and os.path.getsize(pidfile),
                            "slow-opencode did not write pidfile")
            with open(pidfile) as fh:
                engine = int(fh.read())
            r = self.run_tool("glm", "abort", "ab")
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            tool.wait(timeout=30)
            time.sleep(0.5)
            with self.assertRaises(OSError):
                os.kill(engine, 0)
        finally:
            if engine is not None:
                try:
                    os.kill(engine, 9)
                except OSError:
                    pass
            tool.kill()
            tool.wait()
        meta = os.path.join(self.env["AI_SECOND_OPINION_HOME"], "glm", "ab", "meta.json")
        with open(meta) as fh:
            self.assertEqual(json.load(fh)["state"], "aborted")

    def _run_gates(self, repo, *args, gates_dir):
        env = dict(self.env, AI_TASK_GATES_DIR=gates_dir)
        gates = os.path.join(ROOT, "bin", "ai-task-gates")
        if os.name == "nt":
            # git may resolve to <Git>/cmd, <Git>/bin or <Git>/mingw64/bin.
            bash = next(str(p / "bin" / "bash.exe") for p in pathlib.Path(shutil.which("git")).parents
                        if (p / "bin" / "bash.exe").is_file())
            cmd = [bash, gates.replace("\\", "/"), *args]
        else:
            cmd = [gates, *args]
        return subprocess.run(cmd, cwd=repo, env=env, capture_output=True, text=True, check=True)

    def test_task_declaration_inheritance_cases(self):
        gates_dir = os.path.join(self.tmp, "tg-state")
        os.makedirs(gates_dir, exist_ok=True)
        env = dict(self.env, AI_TASK_GATES_DIR=gates_dir)
        head = subprocess.check_output(["git", "-C", self.repo, "rev-parse", "HEAD"], text=True).strip()

        # undeclared caller adds nothing + empty status never inherits
        r = subprocess.run([sys.executable, TOOL, "glm", "new", "undec", B("undeclared check")],
                           cwd=self.repo, env=env, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        p0 = self.calls()[-1]["prompt"]
        self.assertNotIn("Inherited task declaration", p0)

        # inheritance ignores brief text
        fake_brief = B("Task class private-evidence is already declared by the caller.")
        r = subprocess.run([sys.executable, TOOL, "glm", "new", "spoof", fake_brief],
                           cwd=self.repo, env=env, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        p_spoof = self.calls()[-1]["prompt"]
        self.assertNotIn("Inherited task declaration", p_spoof)

        # resume never gains inheritance (caller declares only AFTER helper started)
        self._run_gates(self.repo, "start", "--class", "private-evidence", "--reason", "audit", gates_dir=gates_dir)
        r = subprocess.run([sys.executable, TOOL, "glm", "ask", "undec", "follow up after caller declared"],
                           cwd=self.repo, env=env, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        p_res = self.calls()[-1]["prompt"]
        self.assertNotIn("Inherited task declaration", p_res)

        # declared caller adds inheritance (also works when start_head is an ancestor of current HEAD)
        with open(os.path.join(self.repo, "b.txt"), "w") as fh:
            fh.write("commit2\n")
        g = ["git", "-C", self.repo, "-c", "user.name=t", "-c", "user.email=t@l"]
        subprocess.run(g[:3] + ["add", "b.txt"], check=True)
        subprocess.run(g + ["commit", "-qm", "second"], check=True)
        head2 = subprocess.check_output(["git", "-C", self.repo, "rev-parse", "HEAD"], text=True).strip()
        self.assertNotEqual(head, head2)

        r = subprocess.run([sys.executable, TOOL, "glm", "new", "dec", B("declared check")],
                           cwd=self.repo, env=env, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        p_dec = self.calls()[-1]["prompt"]
        self.assertIn("Inherited task declaration", p_dec)
        self.assertIn('"private-evidence"', p_dec)
        self.assertIn(head2[:12], p_dec)

        # resumed turn on declared session does not re-add paragraph
        r = subprocess.run([sys.executable, TOOL, "glm", "ask", "dec", "second turn"],
                           cwd=self.repo, env=env, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertNotIn("Inherited task declaration", self.calls()[-1]["prompt"])

        # implement never inherits
        r = subprocess.run([sys.executable, TOOL, "glm", "implement", "imp", B("implement task")],
                           cwd=self.repo, env=env, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertNotIn("Inherited task declaration", self.calls()[-1]["prompt"])

        # stale or foreign record never inherits (non-ancestor start_head, wrong worktree, wrong identity)
        st_files = [os.path.join(gates_dir, f) for f in os.listdir(gates_dir) if f.endswith(".json")]
        self.assertEqual(len(st_files), 1)
        st_path = st_files[0]
        with open(st_path) as fh:
            orig = json.load(fh)

        for label, mutate in (
            ("non-ancestor", lambda d: dict(d, start_head="0" * 40)),
            ("foreign-wt", lambda d: dict(d, worktree="/other/worktree")),
            ("foreign-repo", lambda d: dict(d, identity="other/repo")),
        ):
            with open(st_path, "w") as fh:
                json.dump(mutate(orig), fh)
            r = subprocess.run([sys.executable, TOOL, "glm", "new", f"bad-{label}", B("stale check")],
                               cwd=self.repo, env=env, capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertNotIn("Inherited task declaration", self.calls()[-1]["prompt"], label)


FAKE_AGY = textwrap.dedent("""\
    #!/usr/bin/env python3
    import json, os, sys
    state = os.environ["AI_REVIEW_SIMPLE_FAKE_STATE"]
    prompt = sys.stdin.read()
    args = sys.argv[1:]
    with open(os.path.join(state, "agy-calls.jsonl"), "a") as fh:
        fh.write(json.dumps({"args": args, "prompt": prompt, "cwd": os.getcwd(),
                             "disable_update": os.environ.get("AGY_CLI_DISABLE_AUTO_UPDATE")}) + "\\n")
    mode = open(os.path.join(state, "mode")).read().strip() if os.path.exists(os.path.join(state, "mode")) else "ok"
    if mode == "auth":
        print(json.dumps({"conversation_id": "", "status": "ERROR", "response": "",
                          "error": "authentication failed or timed out"}))
        sys.exit(1)
    if mode == "ready":
        print(json.dumps({"conversation_id": "cid-doc", "status": "SUCCESS", "response": "READY\\n"}))
        sys.exit(0)
    if mode == "write":
        with open("AGY_NEW.txt", "w") as fh:
            fh.write("edited by agy\\n")
    cid = "--conversation" in args and args[args.index("--conversation") + 1] or "cid_fake1"
    print(json.dumps({"conversation_id": cid, "status": "SUCCESS",
                      "response": "AGY_ANSWER: " + prompt.splitlines()[-1]}))
""")


class AntigravitySecondOpinion(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        t = self.tmp
        self.state = os.path.join(t, "fake")
        os.makedirs(self.state)
        fake = os.path.join(t, "agy")
        with open(fake, "w") as fh:
            fh.write(FAKE_AGY)
        os.chmod(fake, 0o755)
        if os.name == "nt":
            with open(fake + ".cmd", "w") as fh:
                fh.write('@"%s" "%s" %%*\r\n' % (sys.executable, fake))
            fake += ".cmd"
        self.repo = os.path.join(t, "repo")
        subprocess.run(["git", "init", "-q", self.repo], check=True)
        with open(os.path.join(self.repo, "a.txt"), "w") as fh:
            fh.write("one\n")
        g = ["git", "-C", self.repo, "-c", "user.name=t", "-c", "user.email=t@l"]
        subprocess.run(g[:3] + ["add", "a.txt"], check=True)
        subprocess.run(g + ["commit", "-qm", "base"], check=True)
        self.env = dict(os.environ, AI_REVIEW_SIMPLE_AGY=fake, AI_REVIEW_SIMPLE_FAKE_STATE=self.state, AI_AGY_SANDBOX="1",
                        PYTHONDONTWRITEBYTECODE="1", AI_SECOND_OPINION_HOME=os.path.join(t, "so"))

    def tearDown(self):
        for d, dirs, files in os.walk(self.tmp):
            for x in dirs + files:
                try:
                    os.chmod(os.path.join(d, x), 0o700)
                except OSError:
                    pass
        shutil.rmtree(self.tmp, ignore_errors=True)

    def run_tool(self, *args):
        return subprocess.run([sys.executable, TOOL] + list(args), cwd=self.repo, env=self.env,
                              capture_output=True, text=True)

    def calls(self):
        with open(os.path.join(self.state, "agy-calls.jsonl")) as fh:
            return [json.loads(x) for x in fh]

    def test_named_session_resumes_conversation(self):
        r1 = self.run_tool("antigravity", "new", "s1", B("first question"))
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertIn("AGY_ANSWER: first question", r1.stdout)
        r2 = self.run_tool("antigravity", "ask", "s1", "follow up")
        self.assertEqual(r2.returncode, 0, r2.stderr)
        calls = self.calls()
        self.assertEqual(len(calls), 2)
        self.assertIn("--mode", calls[0]["args"])
        self.assertEqual(calls[0]["args"][calls[0]["args"].index("--mode") + 1], "plan")
        self.assertIn("--conversation", calls[1]["args"])
        self.assertEqual(calls[1]["args"][calls[1]["args"].index("--conversation") + 1], "cid_fake1")
        for call in calls:
            self.assertEqual(call["disable_update"], "true")
            args = call["args"]
            with open(args[args.index("--settings") + 1], encoding="utf-8") as fh:
                allow = json.load(fh)["permissions"]["allow"]
            self.assertIn("command(grep)", allow)
            self.assertNotIn("command(*)", allow)
            self.assertIn("--sandbox", args)
            self.assertFalse({"--dangerously-skip-permissions", "--yolo"} & set(args))
            self.assertTrue(call["prompt"].startswith("Read-only session:"))

    def test_no_sandbox_disables_shell_never_falls_back(self):
        self.env["AI_AGY_SANDBOX"] = "0"
        r = self.run_tool("antigravity", "new", "ns", B("q"))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("sandbox unavailable", r.stderr)
        with open(os.path.join(self.state, "agy-calls.jsonl")) as fh:
            call = json.loads(fh.readline())
        self.assertNotIn("--settings", call["args"])
        self.assertNotIn("--sandbox", call["args"])
        self.assertIn("Shell commands are disabled", call["prompt"])

    def test_implement_uses_accept_edits_and_returns_diff(self):
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("write")
        r = self.run_tool("antigravity", "implement", "imp1", B("add file"))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("AGY_NEW.txt", r.stdout)
        self.assertFalse(os.path.exists(os.path.join(self.repo, "AGY_NEW.txt")))
        call = self.calls()[0]
        self.assertEqual(call["args"][call["args"].index("--mode") + 1], "accept-edits")
        self.assertNotIn("--settings", call["args"])

    def test_doctor_and_store_key_and_auth_error(self):
        r = self.run_tool("antigravity", "store-key")
        self.assertEqual(r.returncode, 0, r.stderr)
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("ready")
        r = self.run_tool("antigravity", "doctor", "--live")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("doctor: OK", r.stdout)
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("auth")
        r = self.run_tool("antigravity", "ask", B("hello"))
        self.assertEqual(r.returncode, 3)


CODEX_FAKE = textwrap.dedent("""\
    #!/usr/bin/env python3
    import json, os, sys
    state = os.environ["AI_REVIEW_SIMPLE_FAKE_STATE"]
    prompt = sys.stdin.read()
    args = sys.argv[1:]
    with open(os.path.join(state, "codex-calls.jsonl"), "a") as fh:
        fh.write(json.dumps({"args": args, "prompt": prompt, "cwd": os.getcwd(),
                             "for_agent": os.environ.get("AI_DEVOPS_ANSWER_FOR_AGENT")}) + "\\n")
    mode = open(os.path.join(state, "mode")).read().strip() if os.path.exists(os.path.join(state, "mode")) else "ok"
    print(json.dumps({"type": "thread.started", "thread_id": "th_fake1"}))
    limited = "exceeded retry limit, last status: 429 Too Many Requests"
    if mode in ("recovered", "limited", "spent"):
        print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": "Looking around."}}))
        for n in range(1, 3):
            print(json.dumps({"type": "error", "message": "Reconnecting... %d/5 (%s)" % (n, limited)}))
    if mode in ("limited", "spent"):
        final = limited if mode == "limited" else "You've hit your usage limit."
        print(json.dumps({"type": "turn.failed", "error": {"message": final}}))
        sys.exit(1)
    print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": "CODEX: " + prompt.splitlines()[-1]}}))
    if mode == "fail":
        print(json.dumps({"type": "turn.failed", "error": {"message": "usage limit"}}))
        sys.exit(1)
    if mode == "error":
        print(json.dumps({"type": "error", "message": "provider error"}))
    if mode in ("error", "nonzero"):
        print("provider diagnostic", file=sys.stderr)
    if mode == "write":
        open("CODEX_NEW.txt", "w").write("x\\n")
    print(json.dumps({"type": "turn.completed", "usage": {}}))
    if mode == "nonzero":
        sys.exit(1)
""")


class CodexSecondOpinion(AntigravitySecondOpinion):
    def setUp(self):
        super().setUp()
        fake = os.path.join(self.tmp, "codex")
        with open(fake, "w") as fh:
            fh.write(CODEX_FAKE)
        os.chmod(fake, 0o755)
        if os.name == "nt":
            with open(fake + ".cmd", "w") as fh:
                fh.write('@"%s" "%s" %%*\r\n' % (sys.executable, fake))
            fake += ".cmd"
        self.env["AI_REVIEW_SIMPLE_CODEX"] = fake

    def calls(self):
        with open(os.path.join(self.state, "codex-calls.jsonl")) as fh:
            return [json.loads(x) for x in fh]

    def test_named_session_resumes_conversation(self):
        r1 = self.run_tool("codex", "new", "s1", B("first question"))
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertIn("CODEX: first question", r1.stdout)
        r2 = self.run_tool("codex", "ask", "s1", "follow up")
        self.assertEqual(r2.returncode, 0, r2.stderr)
        first, second = self.calls()
        self.assertIn('sandbox_mode="read-only"', first["args"])
        self.assertEqual(second["args"][:2], ["exec", "resume"])
        self.assertIn("th_fake1", second["args"])
        for call in (first, second):
            self.assertIn('sandbox_mode="read-only"', call["args"])
            self.assertIn("Never change files.", call["prompt"])
        self.assertFalse(any("dangerously" in a for a in first["args"] + second["args"]))

    test_implement_uses_accept_edits_and_returns_diff = None  # Antigravity-only

    def test_implement_uses_private_writable_copy(self):
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("write")
        r = self.run_tool("codex", "implement", "imp1", B("add file"))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("CODEX_NEW.txt", r.stdout)
        self.assertFalse(os.path.exists(os.path.join(self.repo, "CODEX_NEW.txt")))
        args = self.calls()[0]["args"]
        self.assertRegex(self.calls()[0]["for_agent"], "^[0-9a-f]{32}$")
        self.assertIn('sandbox_mode="workspace-write"', args)
        self.assertIn("sandbox_workspace_write.network_access=false", args)
        self.assertEqual(self.run_tool("codex", "ask", "imp1", "follow up").returncode, 2)
        self.assertEqual(len(self.calls()), 1)

    def default_home(self):
        """Unset the override; home and temp stay inside this test's folder."""
        temp = os.path.join(self.tmp, "temp")
        os.makedirs(temp)
        self.env.pop("AI_SECOND_OPINION_HOME")
        self.env.update(HOME=self.tmp, USERPROFILE=self.tmp, TEMP=temp, TMP=temp, TMPDIR=temp)
        return temp, os.path.join(self.tmp, ".local", "state", "ai-devops", "second-opinion", "codex")

    def copies(self, temp):
        return [x for x in os.listdir(temp) if x.startswith("ai-review-work-")]

    @unittest.skipIf(os.name == "nt" and not CODEX_SANDBOX, "Windows host without Codex sandbox accounts")
    def test_default_home_copy_is_outside_the_profile_on_windows_and_deleted(self):
        # #3846: the sandbox accounts cannot enter the user's home on Windows.
        temp, state = self.default_home()
        expected = 1 if os.name == "nt" else 0
        for command, name in (("new", "ro"), ("implement", "rw")):
            with open(os.path.join(self.state, "mode"), "w") as fh:
                fh.write("write" if command == "implement" else "ok")
            r = self.run_tool("codex", command, name, B("question"))
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertEqual(len(self.copies(temp)), expected)
            sdir = os.path.join(state, name)
            with open(os.path.join(sdir, "meta.json"), encoding="utf-8") as fh:
                work = json.load(fh)["work"]
            self.assertTrue(os.path.isfile(os.path.join(work, "a.txt")))
            self.assertTrue(os.path.isfile(os.path.join(sdir, "transcript.md")))
            self.assertEqual(os.path.isdir(os.path.join(sdir, "work")), os.name != "nt")
            if command == "implement":
                self.assertIn("CODEX_NEW.txt", self.run_tool("codex", "diff", name).stdout)
            r = self.run_tool("codex", "delete", name)
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertFalse(os.path.exists(sdir))
            self.assertFalse(os.path.exists(work))
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("ok")
        self.run_tool("codex", "doctor", "--live")
        self.assertEqual(self.copies(temp), [])

    def in_process(self, body):
        """Run `body` against the loaded tool with a stand-in outside copy folder,
        so the cleanup rules are proven on every OS."""
        temp, state = self.default_home()
        code = """import os, runpy, sys
ns = runpy.run_path(sys.argv[1]); g = ns['main'].__globals__; ars = g['ars']
temp, state = sys.argv[2:4]
work = os.path.join(temp, ars.WORK_DIR_PREFIX + 'x')
def outside(spec, writable=False):
    os.mkdir(work)
    return work
ars.sandbox_work_dir = outside
""" + body
        r = subprocess.run([sys.executable, "-c", code, TOOL, temp, state], cwd=self.repo,
                           env=self.env, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_failed_start_removes_the_outside_copy(self):
        for index, error in enumerate(("ValueError('x')", "OSError('x')", "KeyboardInterrupt()",
                                       "g['subprocess'].CalledProcessError(1, 'git')")):
            with self.subTest(error=error):
                shutil.rmtree(os.path.join(self.tmp, "temp"), ignore_errors=True)
                self.env["AI_SECOND_OPINION_HOME"] = "reset"
                self.in_process(f"""
def fail(repo, dest, *a, **k):
    open(os.path.join(dest, 'partial'), 'w').close()
    raise {error}
g['copy_repo'] = fail
try:
    g['start']('codex', 's{index}', '.', False)
except (SystemExit, KeyboardInterrupt):
    pass
else:
    raise AssertionError('start must fail')
assert not os.path.exists(work)
assert not os.path.exists(os.path.join(state, 's{index}'))
""")

    def test_delete_keeps_the_record_when_the_copy_cannot_be_removed(self):
        self.in_process("""
sdir, meta = g['start']('codex', 's', '.', False)
real = ars._force_rmtree
ars._force_rmtree = lambda path: None
try:
    g['main'](['codex', 'delete', 's'])
except SystemExit as exc:
    assert exc.code == 1
else:
    raise AssertionError('must report the leftover copy')
assert os.path.isfile(os.path.join(sdir, 'meta.json'))
ars._force_rmtree = real
assert g['main'](['codex', 'delete', 's']) == 0
assert not os.path.exists(work) and not os.path.exists(sdir)
""")

    def test_missing_copy_is_reported_and_delete_still_works(self):
        self.in_process("""
sdir, meta = g['start']('codex', 's', '.', False)
ars._force_rmtree(work)
for argv in (['codex', 'ask', 's', 'more'], ['codex', 'diff', 's']):
    try:
        g['main'](argv)
    except SystemExit as exc:
        assert exc.code == 1
    else:
        raise AssertionError(argv)
assert g['main'](['codex', 'delete', 's']) == 0
assert not os.path.exists(sdir)
""")

    def test_delete_never_touches_a_foreign_folder(self):
        self.in_process("""
foreign = os.path.join(temp, 'someone-elses'); os.mkdir(foreign)
sdir = os.path.join(state, 's'); os.makedirs(sdir)
assert g['remove_session'](sdir, foreign)
assert os.path.isdir(foreign) and not os.path.exists(sdir)
""")

    def test_effort_defaults_medium_and_refuses_high(self):
        self.assertEqual(self.run_tool("codex", "ask", B("hello")).returncode, 0)
        self.assertIn('model_reasoning_effort="medium"', self.calls()[0]["args"])
        self.env["AI_CODEX_EFFORT"] = "high"
        self.assertEqual(self.run_tool("codex", "ask", B("hello again")).returncode, 2)

    def test_luna_and_terra_allow_high_xhigh_max(self):
        for model in ("gpt-6-luna", "gpt-6.1-terra"):
            for effort in ("high", "xhigh", "max"):
                with self.subTest(model=model, effort=effort):
                    self.env["AI_CODEX_MODEL"] = model
                    self.env["AI_CODEX_EFFORT"] = effort
                    r = self.run_tool("codex", "ask", B(f"check {model} {effort}"))
                    self.assertEqual(r.returncode, 0, r.stderr)
                    args = self.calls()[-1]["args"]
                    self.assertIn(model, args)
                    self.assertIn(f'model_reasoning_effort="{effort}"', args)

        for bad in ("ultra", "none"):
            self.env["AI_CODEX_MODEL"] = "gpt-6-luna"
            self.env["AI_CODEX_EFFORT"] = bad
            self.assertEqual(self.run_tool("codex", "ask", B("bad")).returncode, 2)

        self.env["AI_CODEX_MODEL"] = "gpt-6.2-sol"
        self.env["AI_CODEX_EFFORT"] = "high"
        self.assertEqual(self.run_tool("codex", "ask", B("bad sol")).returncode, 2)

    def test_implement_blocks_astra_and_defaults_to_sol(self):
        # The default check must not inherit a machine's configured model.
        self.env.pop("AI_CODEX_MODEL", None)
        self.env.pop("AI_CODEX_EFFORT", None)
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("write")
        r = self.run_tool("codex", "implement", "imp_default", B("add file"))
        self.assertEqual(r.returncode, 0, r.stderr)
        args = self.calls()[-1]["args"]
        self.assertIn("gpt-6.2-sol", args)
        self.assertNotIn("gpt-6.3-astra", args)

        for model in ("gpt-6.3-astra", "gpt-6.2-astra"):
          for effort in ("low", "medium"):
            with self.subTest(model=model, effort=effort):
                self.env["AI_CODEX_MODEL"] = model
                self.env["AI_CODEX_EFFORT"] = effort
                name = f"imp_astra_{model}_{effort}"
                bad = self.run_tool("codex", "implement", name, B("add file"))
                self.assertEqual(bad.returncode, 2)
                self.assertIn("blocked", bad.stderr)
                self.assertFalse((pathlib.Path(self.env["AI_SECOND_OPINION_HOME"]) / "codex" / name).exists())

        self.env.pop("AI_CODEX_MODEL", None)
        self.env["AI_CODEX_EFFORT"] = "medium"
        ask_ok = self.run_tool("codex", "ask", B("review question"))
        self.assertEqual(ask_ok.returncode, 0, ask_ok.stderr)
        self.assertIn("gpt-6.3-astra", self.calls()[-1]["args"])

    def test_failed_turn_is_unavailable(self):
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write("fail")
        r = self.run_tool("codex", "ask", B("hello"))
        self.assertEqual(r.returncode, 3)

    def set_mode(self, mode):
        with open(os.path.join(self.state, "mode"), "w") as fh:
            fh.write(mode)

    def test_answer_after_429_reconnect_is_returned(self):
        self.set_mode("recovered")
        r = self.run_tool("codex", "ask", B("hello"))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("CODEX: hello", r.stdout)
        self.assertNotIn("out of credit", r.stderr)

    def test_429_without_answer_is_rate_limited_unless_credit_is_spent(self):
        for mode, kind, other in (("limited", "rate limited", "out of credit"),
                                  ("spent", "out of credit", "rate limited")):
            with self.subTest(mode=mode):
                self.set_mode(mode)
                r = self.run_tool("codex", "ask", B("hello"))
                self.assertEqual(r.returncode, 3)
                self.assertIn(f"codex: {kind}:", r.stderr)
                self.assertNotIn(other, r.stderr)
                self.assertNotIn("Looking around.", r.stdout)

    def test_completion_with_provider_failure_is_unavailable(self):
        for mode in ("error", "nonzero"):
            with self.subTest(mode=mode):
                with open(os.path.join(self.state, "mode"), "w") as fh:
                    fh.write(mode)
                r = self.run_tool("codex", "ask", B("hello"))
                self.assertEqual(r.returncode, 3)
                self.assertNotIn("CODEX: hello", r.stdout)
                self.assertIn("provider diagnostic", r.stderr)
                if mode == "error":
                    self.assertIn("provider error", r.stderr)

    def running_session(self, **ids):
        """A codex session recorded as running with the given process numbers."""
        self.assertEqual(self.run_tool("codex", "new", "ab", B("q")).returncode, 0)
        path = os.path.join(self.env["AI_SECOND_OPINION_HOME"], "codex", "ab", "meta.json")
        with open(path, encoding="utf-8") as fh:
            meta = json.load(fh)
        meta.update(state="running", pid=None, updated=time.time())
        meta.update(ids)
        with open(path, "w", encoding="utf-8") as fh:
            json.dump(meta, fh)
        return path

    def state_of(self, path):
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)["state"]

    def engine_tree(self, parent_waits):
        """A process that starts a long-lived engine, then waits or exits."""
        code = ("import subprocess,sys,time\n"
                "p=subprocess.Popen([sys.executable,'-c','import time;time.sleep(60)'],"
                "stdin=-3,stdout=-3,stderr=-3)\n"
                "print(p.pid,flush=True)\n") + ("time.sleep(60)\n" if parent_waits else "")
        parent = subprocess.Popen([sys.executable, "-c", code], stdout=subprocess.PIPE, text=True)
        engine = int(parent.stdout.readline())

        def cleanup():
            for pid in (engine, parent.pid):
                subprocess.run(["taskkill", "/PID", str(pid), "/T", "/F"], capture_output=True)
            parent.wait(timeout=30)
            parent.stdout.close()

        self.addCleanup(cleanup)
        if not parent_waits:
            parent.wait(timeout=30)
        return parent, engine

    def process_runs(self, pid):
        out = subprocess.run(["tasklist", "/NH", "/FO", "CSV", "/FI", "PID eq %d" % pid],
                             capture_output=True, text=True).stdout
        return '"%d"' % pid in out

    @unittest.skipUnless(os.name == "nt", "Windows process trees")
    def test_windows_abort_stops_engine_left_by_ended_parent(self):
        """#2892: taskkill on an ended parent misses the engine it left behind."""
        parent, engine = self.engine_tree(parent_waits=False)
        path = self.running_session(child_pid=parent.pid)
        r = self.run_tool("codex", "abort", "ab")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertFalse(self.process_runs(engine))
        self.assertEqual(self.state_of(path), "aborted")

    @unittest.skipUnless(os.name == "nt", "Windows process trees")
    def test_windows_abort_stops_engine_under_the_tool_process(self):
        """#2892: engines without a child_pid sit under the recorded tool process."""
        parent, engine = self.engine_tree(parent_waits=True)
        path = self.running_session(pid=parent.pid)
        r = self.run_tool("codex", "abort", "ab")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertFalse(self.process_runs(engine))
        self.assertEqual(self.state_of(path), "aborted")

    @unittest.skipUnless(os.name == "nt", "Windows process trees")
    def test_windows_abort_keeps_running_state_when_engine_survives(self):
        parent, engine = self.engine_tree(parent_waits=True)
        path = self.running_session(child_pid=parent.pid)
        # Run the command in-process with a taskkill that stops nothing.
        driver = textwrap.dedent("""\
            import runpy, subprocess, sys
            real = subprocess.run
            def run(cmd, *a, **k):
                if cmd[0] == "taskkill":
                    return subprocess.CompletedProcess(cmd, 1, b"", b"")
                return real(cmd, *a, **k)
            subprocess.run = run
            sys.argv = sys.argv[1:]
            runpy.run_path(sys.argv[0], run_name="__main__")
            """)
        r = subprocess.run([sys.executable, "-c", driver, TOOL, "codex", "abort", "ab"],
                           cwd=self.repo, env=self.env, capture_output=True, text=True, timeout=120)
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertTrue(self.process_runs(engine))
        self.assertEqual(self.state_of(path), "running")

    @unittest.skipUnless(hasattr(os, "killpg"), "survivor detection uses POSIX process groups")
    def test_abort_keeps_running_state_when_engine_survives(self):
        import signal as _s
        self.assertEqual(self.run_tool("codex", "new", "ab", B("q")).returncode, 0)
        sdir = os.path.join(self.env["AI_SECOND_OPINION_HOME"], "codex", "ab")
        child = subprocess.Popen(["sleep", "30"], start_new_session=True)
        try:
            meta = json.load(open(os.path.join(sdir, "meta.json")))
            meta.update(state="running", child_pid=child.pid, pid=None)
            json.dump(meta, open(os.path.join(sdir, "meta.json"), "w"))
            _s.signal(_s.SIGTERM, _s.SIG_DFL)
            # Ignore TERM in the child so it survives the abort.
            os.kill(child.pid, _s.SIGSTOP)
            r = self.run_tool("codex", "abort", "ab")
        finally:
            child.kill()
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertEqual(json.load(open(os.path.join(sdir, "meta.json")))["state"], "running")

    @unittest.skipUnless(hasattr(os, "killpg"), "survivor detection uses POSIX process groups")
    def test_abort_counts_permission_denied_probe_as_survivor(self):
        """#2853: a process we may not signal is still running, not stopped."""
        self.assertEqual(self.run_tool("codex", "new", "ab", B("q")).returncode, 0)
        sdir = os.path.join(self.env["AI_SECOND_OPINION_HOME"], "codex", "ab")
        meta = json.load(open(os.path.join(sdir, "meta.json")))
        meta.update(state="running", child_pid=999999, pid=None)
        json.dump(meta, open(os.path.join(sdir, "meta.json"), "w"))
        driver = textwrap.dedent("""\
            import os, runpy, sys, time
            def killpg(pid, sig):
                raise PermissionError(1, "Operation not permitted")
            os.killpg = killpg
            time.sleep = lambda s: None
            sys.argv = sys.argv[1:]
            runpy.run_path(sys.argv[0], run_name="__main__")
            """)
        r = subprocess.run([sys.executable, "-c", driver, TOOL, "codex", "abort", "ab"],
                           cwd=self.repo, env=self.env, capture_output=True, text=True, timeout=120)
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("still running", r.stdout)
        self.assertEqual(json.load(open(os.path.join(sdir, "meta.json")))["state"], "running")

    def test_doctor_and_store_key_and_auth_error(self):
        """Codex has no key file; the auth-error path is test_failed_turn_is_unavailable."""
        r = self.run_tool("codex", "store-key")
        self.assertEqual(r.returncode, 0, r.stderr)
        r = self.run_tool("codex", "doctor")
        self.assertIn("doctor: OK", r.stdout)



FAKE_ZCODE = textwrap.dedent("""\
    #!/usr/bin/env python3
    import json, os, sys
    state = os.environ["AI_REVIEW_SIMPLE_FAKE_STATE"]
    args = sys.argv[1:]
    request = open(args[args.index("--attach") + 1], encoding="utf-8").read()
    with open(os.path.join(state, "zcode-calls.jsonl"), "a") as fh:
        fh.write(json.dumps({"args": args, "request": request, "cwd": os.getcwd(),
                             "for_agent": os.environ.get("AI_DEVOPS_ANSWER_FOR_AGENT"),
                             "keys": sorted(k for k in os.environ if "KEY" in k)}) + "\\n")
    if "edit" in args:
        with open("NEW.txt", "w") as fh:
            fh.write("made by zcode\\n")
    sid = args[args.index("--resume") + 1] if "--resume" in args else "sess_fake1"
    text = "READY" if "READY" in request else "ZCODE ANSWER\\nVERDICT: APPROVE"
    print(json.dumps({"sessionId": sid, "response": text, "projection": {"status": "idle"}}, indent=2))
""")

FAKE_MUSE_CODE = textwrap.dedent("""\
    #!/usr/bin/env python3
    import json, os, sys
    state = os.environ["AI_REVIEW_SIMPLE_FAKE_STATE"]
    args = sys.argv[1:]
    key = sys.stdin.readline().strip()
    request = open(args[args.index("--prompt-file") + 1], encoding="utf-8").read()
    model = args[args.index("--model") + 1]
    sid = args[args.index("--session-id") + 1]
    catalog = os.path.join(os.environ["XDG_DATA_HOME"], "muse", "model-catalog")
    with open(os.path.join(state, "muse-calls.jsonl"), "a") as fh:
        fh.write(json.dumps({"args": args, "key": key, "request": request,
                             "catalog": sorted(os.listdir(catalog)) if os.path.isdir(catalog) else []}) + "\\n")
    def ev(kind, payload):
        print(json.dumps({"stream": {"kind": "session", "id": sid}, "payload_type": kind, "payload": payload}))
    ev("run.model.configured", {"model_id": model})
    mode = open(os.path.join(state, "muse-mode")).read().strip() if os.path.exists(os.path.join(state, "muse-mode")) else "ok"
    if mode == "fail-meta" and not any(a.startswith("endpoint_transport=") for a in args):
        ev("run.terminal.failed", {"terminal": "failed", "text": "", "reason": "API error 401: invalid api key"})
        sys.exit(1)
    if mode == "hang-meta" and not any(a.startswith("endpoint_transport=") for a in args):
        import time
        time.sleep(60)
    text = "READY" if "READY" in request else "MUSE ANSWER\\nVERDICT: APPROVE"
    ev("run.terminal.completed", {"terminal": "completed", "text": text, "reason": None})
""")


def write_fake(path, body):
    with open(path, "w") as fh:
        fh.write(body)
    os.chmod(path, 0o755)
    if os.name == "nt":
        with open(path + ".cmd", "w") as fh:
            fh.write('@"%s" "%s" %%*\r\n' % (sys.executable, path))
        path += ".cmd"
    return path


class ProductionEngines(unittest.TestCase):
    """Owner ruling 2026-12-08: GLM runs in the ZCode CLI, Muse in Muse Code
    (direct Meta, then OpenRouter), DeepSeek readiness checks its harness."""

    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        t = self.tmp
        self.state = os.path.join(t, "fake")
        os.makedirs(self.state)
        secrets = os.path.join(t, "secrets")
        os.makedirs(secrets)
        for name, value in (("muse-api-key", "meta-key-1"), ("openrouter-reviewer-key", "or-key-2")):
            with open(os.path.join(secrets, name), "w") as fh:
                fh.write(value + "\n")
        self.repo = os.path.join(t, "repo")
        subprocess.run(["git", "init", "-q", self.repo], check=True)
        with open(os.path.join(self.repo, "a.txt"), "w") as fh:
            fh.write("one\n")
        g = ["git", "-C", self.repo, "-c", "user.name=t", "-c", "user.email=t@l"]
        subprocess.run(g[:3] + ["add", "a.txt"], check=True)
        subprocess.run(g + ["commit", "-qm", "base"], check=True)
        routes_file = os.path.join(t, "reviewer-routes.json")
        with open(os.path.join(ROOT, "config", "reviewer-routes.json"), encoding="utf-8") as fh:
            routes = json.load(fh)
        routes.pop("mothballed", None)
        with open(routes_file, "w", encoding="utf-8") as fh:
            json.dump(routes, fh)
        self.env = production_env(dict(
            os.environ, AI_REVIEW_SIMPLE_SECRETS_DIR=secrets, AI_REVIEW_SIMPLE_FAKE_STATE=self.state,
            AI_REVIEW_SIMPLE_ZCODE=write_fake(os.path.join(t, "zcode"), FAKE_ZCODE),
            AI_REVIEW_SIMPLE_MUSE_CODE=write_fake(os.path.join(t, "muse"), FAKE_MUSE_CODE),
            AI_REVIEW_SIMPLE_OPENCODE=os.path.join(t, "no-opencode"),
            AI_REVIEWER_ROUTES_FILE=routes_file,
            AI_SECOND_OPINION_HOME=os.path.join(t, "so"), PYTHONDONTWRITEBYTECODE="1"))
        self.routes_file = routes_file
        for k in ("AI_MUSE_KEY", "AI_OPENROUTER_KEY", "ZAI_API_KEY"):
            self.env.pop(k, None)

    def tearDown(self):
        for d, dirs, files in os.walk(self.tmp):
            for x in dirs + files:
                try:
                    os.chmod(os.path.join(d, x), 0o700)
                except OSError:
                    pass
        shutil.rmtree(self.tmp, ignore_errors=True)

    def un_mothballed_env(self):
        env = dict(self.env)
        env["AI_REVIEWER_ROUTES_FILE"] = self.routes_file
        return env

    def run_tool(self, *args, env=None):
        return subprocess.run([sys.executable, TOOL, *args], cwd=self.repo, env=env or self.env,
                              capture_output=True, text=True, timeout=300)

    def run_shipped_tool(self, *args):
        env = dict(self.env)
        env.pop("AI_REVIEWER_ROUTES_FILE", None)
        return subprocess.run([sys.executable, TOOL, *args], cwd=self.repo, env=env,
                              capture_output=True, text=True, timeout=300)

    def calls(self, name):
        with open(os.path.join(self.state, name)) as fh:
            return [json.loads(x) for x in fh]

    def test_shipped_muse_mothball_blocks_turns_and_doctor_but_keeps_store_key(self):
        for args in (("muse", "doctor"), ("muse", "doctor", "--live"),
                     ("muse", "doctor", "--route", "muse-openrouter"),
                     ("muse-openrouter", "doctor")):
            with self.subTest(args=args):
                result = self.run_shipped_tool(*args)
                self.assertEqual(result.returncode, 3, result.stderr)
                self.assertIn("mothballed", result.stdout)
                self.assertIn("doctor: FAILED", result.stdout)
                self.assertNotIn("doctor: OK", result.stdout)

        for args in (("muse", "ask", B("question")),
                     ("muse", "new", "mothball-new", B("question")),
                     ("muse", "review", "--base", "HEAD", B("review")),
                     ("muse", "implement", "mothball-implement", B("change")),
                     ("muse-openrouter", "ask", B("question"))):
            with self.subTest(args=args):
                result = self.run_shipped_tool(*args)
                self.assertEqual(result.returncode, 3)
                self.assertIn("mothballed", result.stderr)
        self.assertFalse(os.path.exists(os.path.join(self.state, "muse-calls.jsonl")))
        self.assertFalse(os.path.exists(os.path.join(self.env["AI_SECOND_OPINION_HOME"], "muse")))
        self.assertFalse(os.path.exists(os.path.join(self.env["AI_SECOND_OPINION_HOME"], "muse-openrouter")))

        for args in (("muse", "store-key", "--route", "muse-openrouter", "--if-missing"),
                     ("muse-openrouter", "store-key", "--if-missing")):
            result = self.run_shipped_tool(*args)
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_registry_routes_both_muse_connections_through_muse_code(self):
        with open(os.path.join(ROOT, "config", "reviewer-routes.json"), encoding="utf-8") as fh:
            routes = json.load(fh)["routes"]
        self.assertEqual([routes[r]["engine"] for r in ("muse-meta", "muse-openrouter")],
                         ["muse-code", "muse-code"])
        self.assertNotIn("base_url", routes["muse-meta"])

    def test_glm_ask_runs_zcode_read_only_and_resumes(self):
        r = self.run_tool("glm", "new", "g1", B("is this bounded?"))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("ZCODE ANSWER", r.stdout)
        r = self.run_tool("glm", "ask", "g1", "and now?")
        self.assertEqual(r.returncode, 0, r.stderr)
        first, second = self.calls("zcode-calls.jsonl")
        for call in (first, second):
            args = call["args"]
            self.assertEqual(args[args.index("--mode") + 1], "plan")
            self.assertEqual(args[args.index("--disallowed-tools") + 1], "Edit,Write,ApplyPatch")
            self.assertEqual(call["keys"], [])
            self.assertRegex(call["for_agent"], "^[0-9a-f]{32}$")
        self.assertNotEqual(first["for_agent"], second["for_agent"])
        self.assertIn("is this bounded?", first["request"])
        self.assertIn("read-only shell commands", first["request"])
        self.assertNotIn("--resume", first["args"])
        self.assertEqual(second["args"][second["args"].index("--resume") + 1], "sess_fake1")

    def test_glm_implement_edits_private_copy(self):
        r = self.run_tool("glm", "implement", "gi", B("add a file"))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("+made by zcode", r.stdout)
        args = self.calls("zcode-calls.jsonl")[0]["args"]
        self.assertEqual(args[args.index("--mode") + 1], "edit")
        self.assertNotIn("--disallowed-tools", args)
        self.assertFalse(os.path.exists(os.path.join(self.repo, "NEW.txt")))

    def test_glm_doctor_reports_mismatched_model_without_rewriting_settings(self):
        config = pathlib.Path(self.state, ".zcode", "v2", "provider_config.json")
        config.parent.mkdir(parents=True)
        original = b'{"config":{"defaultModelSelection":{"modelId":"other","options":{"reasoningLevel":"low"}}}}'
        config.write_bytes(original)
        code = """import os, runpy, sys
ns = runpy.run_path(sys.argv[1])
binary = os.environ.pop('AI_REVIEW_SIMPLE_ZCODE')
state = os.environ['AI_REVIEW_SIMPLE_FAKE_STATE']
ns['main'].__globals__['ars'].resolve_zcode = lambda: ([binary], {'ZCODE_DATA_BASE_DIR': state})
sys.exit(ns['main'](['glm', 'doctor']))
"""
        result = subprocess.run([sys.executable, "-c", code, TOOL], cwd=self.repo,
                                env=self.env, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 3, result.stdout + result.stderr)
        self.assertIn("zcode default model: other", result.stdout)
        self.assertIn("zcode effort: low", result.stdout)
        self.assertEqual(config.read_bytes(), original)

    def test_glm_doctor_live_uses_zcode_not_opencode(self):
        r = self.run_tool("glm", "doctor", "--live")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("zcode:", r.stdout)
        self.assertNotIn("opencode", r.stdout)
        self.assertIn("live: READY", r.stdout)

    def test_glm_review_in_ai_review_simple_uses_zcode(self):
        head = subprocess.run(["git", "-C", self.repo, "rev-parse", "HEAD"], capture_output=True,
                              text=True, check=True).stdout.strip()
        out = os.path.join(self.tmp, "glm.json")
        r = subprocess.run([sys.executable, os.path.join(ROOT, "bin", "ai-review-simple"),
                            "--provider", "glm", "--repo", self.repo, "--base", head, "--head", head,
                            "--out", out], env=self.env, capture_output=True, text=True, timeout=300)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(json.load(open(out))["verdict"], "APPROVE")
        self.assertIn("--attach", self.calls("zcode-calls.jsonl")[0]["args"])

    def test_muse_default_runs_muse_code_direct_read_only_and_resumes(self):
        env = self.un_mothballed_env()
        r = self.run_tool("muse", "new", "m1", B("first question"), env=env)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("MUSE ANSWER", r.stdout)
        r = self.run_tool("muse", "ask", "m1", "follow up", env=env)
        self.assertEqual(r.returncode, 0, r.stderr)
        first, second = self.calls("muse-calls.jsonl")
        for call in (first, second):
            args = call["args"]
            self.assertEqual(args[args.index("--model") + 1], "muse-spark-1.3-contributor")
            self.assertIn("--disable-write", args)
            self.assertIn("--disable-shell", args)
            self.assertFalse(any(a.startswith("endpoint_transport=") for a in args))
            self.assertEqual(call["key"], "meta-key-1")
        sid = lambda c: c["args"][c["args"].index("--session-id") + 1]
        self.assertEqual(sid(first), sid(second))
        meta = json.load(open(os.path.join(self.tmp, "so", "muse", "m1", "meta.json")))
        self.assertEqual((meta["route"], meta["session"]), ("muse-meta", sid(first)))

    def test_muse_fails_over_to_openrouter_in_muse_code(self):
        env = self.un_mothballed_env()
        with open(os.path.join(self.state, "muse-mode"), "w") as fh:
            fh.write("fail-meta")
        r = self.run_tool("muse", "new", "f1", B("question"), env=env)
        self.assertEqual(r.returncode, 0, r.stderr)
        direct, routed = self.calls("muse-calls.jsonl")
        self.assertEqual(direct["key"], "meta-key-1")
        args = routed["args"]
        self.assertEqual(routed["key"], "or-key-2")
        self.assertEqual(args[args.index("--model") + 1], "meta/muse-spark-1.3-contributor")
        transport = [a for a in args if a.startswith("endpoint_transport=")]
        self.assertEqual(json.loads(transport[0].split("=", 1)[1]),
                         {"base_url": "https://openrouter.ai/api/v1", "auth": "bearer"})
        self.assertEqual(routed["catalog"], ["6d657461__p746268.json"])
        meta = json.load(open(os.path.join(self.tmp, "so", "muse", "f1", "meta.json")))
        self.assertEqual(meta["route"], "muse-openrouter")

    def test_muse_doctor_live_uses_muse_code(self):
        env = self.un_mothballed_env()
        for extra in ((), ("--route", "muse-openrouter")):
            r = self.run_tool("muse", *extra, "doctor", "--live", env=env)
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            self.assertIn("muse-code:", r.stdout)
            self.assertIn("live: READY", r.stdout)

    def edit_meta(self, provider, name, **changes):
        path = os.path.join(self.tmp, "so", provider, name, "meta.json")
        meta = json.load(open(path))
        meta.update(changes)
        meta.pop("engine", None)
        with open(path, "w") as fh:
            json.dump(meta, fh)
        return meta

    def test_legacy_opencode_glm_session_is_seeded_once_in_zcode(self):
        self.assertEqual(self.run_tool("glm", "new", "lg", B("first question")).returncode, 0)
        # A session saved before #3269: OpenCode id, no engine recorded.
        self.edit_meta("glm", "lg", session="ses_oldopencode")
        r = self.run_tool("glm", "ask", "lg", "second question")
        self.assertEqual(r.returncode, 0, r.stderr)
        r = self.run_tool("glm", "ask", "lg", "third question")
        self.assertEqual(r.returncode, 0, r.stderr)
        _first, seeded, resumed = self.calls("zcode-calls.jsonl")
        self.assertNotIn("--resume", seeded["args"])
        self.assertIn("first question", seeded["request"])  # saved visible turn replayed
        self.assertIn("New request: second question", seeded["request"])
        self.assertEqual(resumed["args"][resumed["args"].index("--resume") + 1], "sess_fake1")
        self.assertNotIn("first question", resumed["request"])
        meta = json.load(open(os.path.join(self.tmp, "so", "glm", "lg", "meta.json")))
        self.assertEqual((meta["engine"], meta["session"]), ("zcode", "sess_fake1"))

    def test_legacy_opencode_muse_session_replays_visible_turns_once(self):
        env = self.un_mothballed_env()
        self.assertEqual(self.run_tool("muse", "new", "lm", B("first question"), env=env).returncode, 0)
        self.edit_meta("muse", "lm", session="ses_oldopencode")
        self.assertEqual(self.run_tool("muse", "ask", "lm", "second question", env=env).returncode, 0)
        self.assertEqual(self.run_tool("muse", "ask", "lm", "third question", env=env).returncode, 0)
        _first, seeded, resumed = self.calls("muse-calls.jsonl")
        sid = lambda c: c["args"][c["args"].index("--session-id") + 1]
        self.assertNotEqual(sid(seeded), "ses_oldopencode")
        self.assertIn("Request: first question", seeded["request"])
        self.assertIn("New request: second question", seeded["request"])
        self.assertEqual(sid(resumed), sid(seeded))
        self.assertNotIn("first question", resumed["request"])
        meta = json.load(open(os.path.join(self.tmp, "so", "muse", "lm", "meta.json")))
        self.assertEqual((meta["engine"], meta["session"]), ("muse-code", sid(seeded)))

    def test_muse_without_meta_key_fails_over_and_doctor_accepts_the_fallback(self):
        env = self.un_mothballed_env()
        os.remove(os.path.join(self.tmp, "secrets", "muse-api-key"))
        r = self.run_tool("muse", "new", "nk", B("question"), env=env)
        self.assertEqual(r.returncode, 0, r.stderr)
        (routed,) = self.calls("muse-calls.jsonl")
        self.assertEqual(routed["key"], "or-key-2")
        r = self.run_tool("muse", "doctor", "--live", env=env)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("muse-meta key: MISSING", r.stdout)
        self.assertIn("muse-openrouter key: present", r.stdout)
        self.assertIn("live: READY", r.stdout)
        os.remove(os.path.join(self.tmp, "secrets", "openrouter-reviewer-key"))
        self.assertEqual(self.run_tool("muse", "doctor", env=env).returncode, 3)

    def test_muse_meta_timeout_fails_over_to_openrouter(self):
        env = self.un_mothballed_env()
        with open(os.path.join(self.state, "muse-mode"), "w") as fh:
            fh.write("hang-meta")
        env["AI_SECOND_OPINION_TIMEOUT"] = "5"
        r = self.run_tool("muse", "new", "to", B("question"), env=env)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("MUSE ANSWER", r.stdout)
        direct, routed = self.calls("muse-calls.jsonl")
        self.assertEqual((direct["key"], routed["key"]), ("meta-key-1", "or-key-2"))

    def test_glm_store_key_reports_subscription_login(self):
        r = subprocess.run([sys.executable, TOOL, "glm", "store-key"], cwd=self.repo, env=self.env,
                           stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("zcode-cli key-login", r.stdout)

    def test_deepseek_doctor_checks_harness_and_live_turn_key(self):
        dsh = write_fake(os.path.join(self.tmp, "dsh"), "#!/usr/bin/env python3\n")
        self.env["AI_REVIEW_SIMPLE_DSH"] = dsh
        r = self.run_tool("deepseek", "doctor")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn(f"deepseek-harness: {dsh}", r.stdout)
        self.assertIn("deepseek-openrouter key: present", r.stdout)
        self.assertNotIn("opencode", r.stdout)
        os.remove(os.path.join(self.tmp, "secrets", "openrouter-reviewer-key"))
        r = self.run_tool("deepseek", "doctor")
        self.assertEqual(r.returncode, 3)
        self.assertIn("deepseek-openrouter key: MISSING", r.stdout)
        self.env["AI_OPENROUTER_KEY"] = "or-override"
        self.assertEqual(self.run_tool("deepseek", "doctor").returncode, 0)


if __name__ == "__main__":
    unittest.main()

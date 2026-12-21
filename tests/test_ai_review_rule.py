#!/usr/bin/env python3
"""Tests for the ai-review advisory rule, rotation and docs-only classifier (plan REVISION phase A)."""
import importlib.machinery
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT = os.path.join(ROOT, "bin", "ai-review-simple")
loader = importlib.machinery.SourceFileLoader("ai_review_simple", SCRIPT)
spec = importlib.util.spec_from_loader("ai_review_simple", loader)
ars = importlib.util.module_from_spec(spec)
loader.exec_module(ars)

HEAD = "a" * 40
# Codex creates its local sandbox accounts on its first sandboxed run, not at
# install; test the account prerequisite itself.
CODEX_SANDBOX = os.name == "nt" and subprocess.run(
    ["net", "localgroup", "CodexSandboxUsers"], capture_output=True).returncode == 0


def r(provider, verdict, head=HEAD):
    return {"provider": provider, "head": head, "verdict": verdict,
            "error": None if verdict else "out-of-credit", "elapsed": 1.0, "findings": ""}


class RuleTests(unittest.TestCase):
    def test_approve_passes(self):
        s = ars.combine([r("glm", "APPROVE")], HEAD)
        self.assertEqual((s["state"], s["reviewer"]), ("pass", "glm"))

    def test_reject_and_revise_are_findings_never_fail(self):
        for v in ("REJECT", "REVISE"):
            s = ars.combine([r("muse", None), r("glm", v)], HEAD)
            self.assertEqual((s["state"], s["reviewer"]), ("findings", "glm"))
        for rows in ([], [r("muse", None)], [r("muse", "REJECT"), r("glm", "REJECT")]):
            self.assertIn(ars.combine(rows, HEAD)["state"], ("pass", "findings", "neutral"))

    def test_unavailable_or_stale_is_neutral(self):
        self.assertEqual(ars.combine([r("muse", None)], HEAD)["state"], "neutral")
        self.assertEqual(ars.combine([r("muse", "REJECT", head="b" * 40)], HEAD)["state"], "neutral")

    def test_first_finished_verdict_decides(self):
        s = ars.combine([r("deepseek", None), r("antigravity", "APPROVE"), r("muse", "REJECT")], HEAD)
        self.assertEqual((s["state"], s["reviewer"]), ("pass", "antigravity"))

    def test_rotation_is_codex_for_every_review(self):
        reviewers = ["codex", "glm", "antigravity", "deepseek"]
        for pr in (0, 3, 7, 2046):
            self.assertEqual(ars.rotation(pr), reviewers)
        out = subprocess.run([sys.executable, SCRIPT, "--rotation", "7"], capture_output=True,
                             text=True, check=True).stdout.split()
        self.assertEqual(out, reviewers)
        plan = subprocess.run([sys.executable, SCRIPT, "--candidate-plan", "7"],
                              capture_output=True, text=True, check=True).stdout.split()
        self.assertEqual(plan, ["codex", "glm", "antigravity", "deepseek-openrouter"])
        self.assertEqual(ars.PROVIDERS["codex"]["engine"], "codex")
        if not os.environ.get("AI_CODEX_MODEL"):
            self.assertEqual(ars.PROVIDERS["codex"]["model"], "gpt-6.3-astra")
        if not os.environ.get("AI_CODEX_EFFORT"):
            self.assertEqual(ars.PROVIDERS["codex"]["effort"], "medium")

    def test_every_prompt_carries_the_shared_review_rules(self):
        with tempfile.TemporaryDirectory() as t:
            subprocess.run(["git", "init", "-q", t], check=True)
            for i in (1, 2):
                with open(os.path.join(t, "f.txt"), "w") as fh:
                    fh.write(str(i))
                subprocess.run(["git", "-C", t, "add", "."], check=True)
                subprocess.run(["git", "-C", t, "-c", "user.name=t", "-c", "user.email=t@t",
                                "commit", "-qm", str(i)], check=True)
            for variant in (None, "lean", "concise"):
                p = ars.build_prompt(t, "HEAD~1", "HEAD", variant)
                self.assertIn("One complete pass", p, variant)
                self.assertIn("Blocking", p, variant)
        with tempfile.TemporaryDirectory() as t:
            prior = os.path.join(t, "prior.md")
            with open(prior, "w", encoding="utf-8") as fh:
                fh.write("1. ACL drops CREATOR OWNER")
            sec = ars.prior_findings_section(prior)
            self.assertIn("Earlier findings", sec)
            self.assertIn("CREATOR OWNER", sec)
            self.assertEqual(ars.prior_findings_section(None)
                             if not os.environ.get("AI_REVIEW_PRIOR_FINDINGS") else "", "")

    def test_bash_wrappers_read_the_same_rules(self):
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        from bash_resolution import resolve_bash
        bash, msys = resolve_bash()  # never the WSL bash.exe a hosted runner finds first
        env = dict(os.environ)
        if msys:
            env["PATH"] = msys + os.pathsep + env.get("PATH", "")
        out = subprocess.run([bash, "-c", ". tools/lib/review-rules.sh; review_rules_text"],
                             cwd=ROOT, env=env, capture_output=True, text=True, check=True).stdout
        with open(os.path.join(ROOT, "templates", "review-rules.md"), encoding="utf-8") as fh:
            self.assertEqual(out.strip(), fh.read().strip())
        for name in ("ai-deepseek-agent",):
            with open(os.path.join(ROOT, "bin", name), encoding="utf-8") as fh:
                self.assertIn("review_rules_text", fh.read(), name)

    def test_codex_engine_runs_read_only_and_reads_last_message(self):
        with tempfile.TemporaryDirectory() as tmp:
            args_file = os.path.join(tmp, "args.json")
            fake = os.path.join(tmp, "fake_codex.py")
            with open(fake, "w", encoding="utf-8") as fh:
                fh.write("import json, sys\n"
                         f"json.dump(sys.argv[1:], open({args_file!r}, 'w'))\n"
                         "sys.stdin.read()\n"
                         "out = sys.argv[sys.argv.index('-o') + 1]\n"
                         "open(out, 'w').write('Looks fine.\\n\\nVERDICT: APPROVE\\n')\n")
            launcher = os.path.join(tmp, "codex.cmd" if os.name == "nt" else "codex")
            with open(launcher, "w", encoding="utf-8") as fh:
                if os.name == "nt":
                    fh.write(f'@"{sys.executable}" "{fake}" %*\r\n')
                else:
                    fh.write(f'#!/bin/sh\nexec "{sys.executable}" "{fake}" "$@"\n')
            os.chmod(launcher, 0o755)
            old = os.environ.get("AI_REVIEW_SIMPLE_CODEX")
            os.environ["AI_REVIEW_SIMPLE_CODEX"] = launcher
            try:
                spec_ = {"engine": "codex", "model": "gpt-6.3-astra", "effort": "low"}
                verdict, text, err, _ = ars.run_codex_once(spec_, "review this", tmp, tmp, 60)
            finally:
                if old is None:
                    os.environ.pop("AI_REVIEW_SIMPLE_CODEX", None)
                else:
                    os.environ["AI_REVIEW_SIMPLE_CODEX"] = old
            self.assertEqual((verdict, err), ("APPROVE", None))
            with open(args_file, encoding="utf-8") as fh:
                argv = json.load(fh)
            self.assertEqual(argv[argv.index("--sandbox") + 1], "read-only")
            self.assertEqual(argv[argv.index("-m") + 1], "gpt-6.3-astra")
            self.assertIn("model_reasoning_effort=low", argv)

    def test_codex_needs_no_key_file(self):
        # Codex signs in through its own CLI; requiring a key blocked first installs.
        src = open(SCRIPT, encoding="utf-8").read()
        self.assertIn('spec.get("engine") not in SIGNED_IN_ENGINES', src)
        self.assertIn("codex", ars.SIGNED_IN_ENGINES)
        self.assertIsNone(ars.PROVIDERS["codex"]["key_file"])

    def test_missing_sandbox_accounts_provision_then_retry(self):
        # Both outcomes, on any OS, with no live Codex run: provisioning that
        # works gives a review folder; provisioning that fails refuses.
        missing = OSError("could not create the protected review copy: no Codex sandbox accounts on this machine")
        for provisioned in (True, False):
            made = []

            def create(path, writable=False, _first=[True]):
                if _first[0]:
                    _first[0] = False
                    raise missing
                made.append(path)

            with mock.patch.object(ars.os, "name", "nt"), \
                    mock.patch.object(ars, "create_review_dir", side_effect=create), \
                    mock.patch.object(ars, "provision_codex_sandbox", return_value=provisioned) as prov:
                if provisioned:
                    self.assertEqual(ars.sandbox_work_dir({"engine": "codex"}), made[0])
                else:
                    with self.assertRaises(OSError):
                        ars.sandbox_work_dir({"engine": "codex"})
                    self.assertEqual(made, [])
            self.assertEqual(prov.call_count, 1)

    def test_windows_codex_checkout_outside_private_tmp(self):
        if os.name == "nt" and not CODEX_SANDBOX:
            # No Codex sandbox accounts: provisioning runs once; if it fails, or
            # the accounts still do not appear, refuse plainly instead of
            # making a copy nobody can read. No live Codex run in this test.
            for provisioned in (False, True):
                calls = []
                with mock.patch.object(ars, "provision_codex_sandbox",
                                       side_effect=lambda: calls.append(1) or provisioned):
                    with self.assertRaises(OSError):
                        ars.sandbox_work_dir({"engine": "codex"})
                self.assertEqual(len(calls), 1)
            return
        outside = ars.sandbox_work_dir({"engine": "codex"})
        if os.name != "nt":
            self.assertIsNone(outside)
            return
        tmp = tempfile.mkdtemp(prefix="ai-review-simple-test-")
        try:
            real = lambda p: os.path.normcase(os.path.realpath(p))
            # Directly under the temp folder, so not inside the owner-only mkdtemp folder.
            self.assertEqual(real(os.path.dirname(outside)), real(tempfile.gettempdir()))
            self.assertFalse(real(outside).startswith(real(tmp) + os.sep))
            # Explicit ACL: no account outside this user, SYSTEM and Administrators may write.
            shell = shutil.which("pwsh") or shutil.which("powershell")
            check = ("$me=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value;"
                     "$t=@('S-1-5-18','S-1-5-32-544','S-1-3-4',$me);$bad=0;"
                     "$d=[IO.DirectoryInfo]::new($env:D);$ext='System.IO.FileSystemAclExtensions' -as [type];"
                     "$a= if($ext){$ext::GetAccessControl($d,'Access')}else{$d.GetAccessControl('Access')}; if(-not $a.AreAccessRulesProtected){$bad++};"
                     "foreach($r in $a.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])){$s=$r.IdentityReference.Value;"
                     "if($t -notcontains $s -and $r.AccessControlType -eq 'Allow' -and "
                     "($r.FileSystemRights -band [Security.AccessControl.FileSystemRights]'Write,Delete,ChangePermissions,TakeOwnership')){$bad++}};$bad")
            out = subprocess.run([shell, "-NoProfile", "-Command", check], env=dict(os.environ, D=outside),
                                 capture_output=True, text=True, check=True).stdout.strip()
            self.assertEqual(out, "0")
            self.assertIsNone(ars.sandbox_work_dir({"engine": "opencode"}))
        finally:
            ars._force_rmtree(outside)
            ars._force_rmtree(tmp)

    @unittest.skipUnless(CODEX_SANDBOX,
                         "Windows host with Codex sandbox accounts")
    def test_review_dir_has_only_the_fixed_acl(self):
        # Whatever the parent grants (Everyone, Users), the copy gets only:
        # this user / SYSTEM / Administrators full, Codex sandbox accounts read.
        parent = tempfile.mkdtemp(prefix="ai-review-acl-parent-")
        shell = shutil.which("pwsh") or shutil.which("powershell")
        try:
            setup = ("$d=[IO.DirectoryInfo]::new($env:P);"
                     "$ext='System.IO.FileSystemAclExtensions' -as [type];"
                     "$a= if($ext){$ext::GetAccessControl($d,'Access')}else{$d.GetAccessControl('Access')};"
                     "$a.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new("
                     "[Security.Principal.SecurityIdentifier]'S-1-1-0','Modify','ContainerInherit,ObjectInherit','None','Allow'));"
                     "if($ext){$ext::SetAccessControl($d,$a)}else{$d.SetAccessControl($a)}")
            subprocess.run([shell, "-NoProfile", "-Command", setup], env=dict(os.environ, P=parent),
                           check=True, capture_output=True)
            child = os.path.join(parent, "ai-review-work-test")
            ars.create_review_dir(child)
            show = ("$d=[IO.DirectoryInfo]::new($env:P);"
                    "$ext='System.IO.FileSystemAclExtensions' -as [type];"
                    "$a= if($ext){$ext::GetAccessControl($d,'Access')}else{$d.GetAccessControl('Access')};"
                    "'protected=' + $a.AreAccessRulesProtected;"
                    "foreach($r in $a.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])){"
                    "'{0}={1}' -f $r.IdentityReference.Value,[int]$r.FileSystemRights}")
            out = subprocess.run([shell, "-NoProfile", "-Command", show], env=dict(os.environ, P=child),
                                 check=True, capture_output=True, text=True).stdout.split()
            self.assertIn("protected=True", out)
            rights = dict(line.split("=") for line in out if not line.startswith("protected="))
            me = subprocess.run([shell, "-NoProfile", "-Command",
                                 "[Security.Principal.WindowsIdentity]::GetCurrent().User.Value"],
                                capture_output=True, text=True, check=True).stdout.strip()
            full = 0x1F01FF
            for sid in (me, "S-1-5-18", "S-1-5-32-544"):
                self.assertEqual(int(rights.pop(sid)) & full, full, sid)
            self.assertNotIn("S-1-1-0", rights)
            self.assertTrue(rights, "no Codex sandbox read grant")
            write_bits = 0x2 | 0x4 | 0x10000 | 0x40000 | 0x80000  # write, append, delete, WRITE_DAC, WRITE_OWNER
            for sid, r in rights.items():
                self.assertEqual(int(r) & write_bits, 0, sid)
        finally:
            ars._force_rmtree(parent)

    @unittest.skipUnless(CODEX_SANDBOX, "Windows host with Codex sandbox accounts")
    def test_only_a_writable_work_dir_grants_the_sandbox_modify(self):
        for writable in (False, True):
            path = ars.sandbox_work_dir({"engine": "codex"}, writable=writable)
            try:
                acl = subprocess.run(["icacls", path], capture_output=True, text=True, check=True).stdout
                grants = [x.strip() for x in acl.splitlines() if "CodexSandbox" in x]
                self.assertTrue(grants, acl)
                for grant in grants:
                    self.assertTrue(grant.endswith("(M)" if writable else "(RX)"), grant)
            finally:
                ars._force_rmtree(path)

    @unittest.skipUnless(os.name == "nt" and os.environ.get("AI_REVIEW_LIVE_CODEX") == "1",
                         "live Windows Codex sandbox check; set AI_REVIEW_LIVE_CODEX=1")
    def test_live_codex_sandbox_reads_checkout(self):
        # The real regression: the sandbox identity must read a file in the checkout.
        tmp = tempfile.mkdtemp(prefix="ai-review-simple-test-")
        outside = ars.sandbox_work_dir({"engine": "codex"})
        try:
            marker = "canary-" + os.urandom(4).hex()
            with open(os.path.join(outside, "fixture.txt"), "w", encoding="utf-8") as fh:
                fh.write(marker + "\n")
            spec_ = {"engine": "codex", "model": ars.PROVIDERS["codex"]["model"],
                     "effort": ars.PROVIDERS["codex"]["effort"]}
            ars.run_codex_once(spec_, ("Run a shell command in the working directory that prints fixture.txt, "
                                       "report its output exactly, then end with VERDICT: APPROVE."),
                               outside, tmp, 300)
            with open(os.path.join(tmp, "codex-last-message.txt"), encoding="utf-8") as fh:
                self.assertIn(marker, fh.read())
        finally:
            ars._force_rmtree(outside)
            ars._force_rmtree(tmp)

    def test_docs_only_classifier(self):
        yes = [["README.md"], ["docs/x.json", "HANDOFF.d/a.txt", "a/b/NOTES.md"], ["docs/plan_x.md"]]
        no = [[], ["plan_simple-reviewer-rebuild.md"], ["IMPLEMENTATION-PLAN.md"],
              ["README.md", "bin/x"], ["sub/plan_y.md"], [".github/workflows/a.yml"]]
        for paths in yes:
            self.assertTrue(ars.is_docs_only(paths), paths)
        for paths in no:
            self.assertFalse(ars.is_docs_only(paths), paths)
        with tempfile.TemporaryDirectory() as t:
            lst = os.path.join(t, "files")
            with open(lst, "w") as fh:
                fh.write("README.md\ndocs/a.md\n")
            out = subprocess.run([sys.executable, SCRIPT, "--docs-only", lst], capture_output=True,
                                 text=True, check=True).stdout.strip()
            self.assertEqual(out, "true")

    def test_combine_cli_and_comment(self):
        with tempfile.TemporaryDirectory() as t:
            paths = []
            for row in (r("muse", None), r("glm", "REVISE")):
                p = os.path.join(t, row["provider"] + ".json")
                with open(p, "w") as fh:
                    json.dump(row, fh)
                paths.append(p)
            paths.append(os.path.join(t, "deepseek.json"))  # missing result
            comment = os.path.join(t, "comment.md")
            out = subprocess.run([sys.executable, SCRIPT, "--combine", *paths, "--head", HEAD,
                                  "--comment-out", comment], capture_output=True, text=True,
                                 env=dict(os.environ, AI_GH_SIGNATURE="-- sig"), check=True)
            summary = json.loads(out.stdout)
            self.assertEqual((summary["state"], summary["reviewer"]), ("findings", "glm"))
            with open(comment) as fh:
                body = fh.read()
            self.assertIn("| deepseek | unavailable |", body)
            self.assertIn("Unavailable: result missing", body)
            self.assertIn("**Outcome: findings.** Review is advisory", body)
            self.assertIn("review-finding", body)
            self.assertTrue(body.rstrip().endswith("-- sig"))

    def test_comment_findings_cannot_close_details_or_leak(self):
        row = r("muse", None)
        row["error"] = "no verdict: API_KEY=sk-live-123456 Bearer abc.def"
        bad = r("glm", "REVISE")
        bad["findings"] = "x</details><b>escape</b>"
        body = ars.render_comment(ars.combine([row, bad], HEAD), HEAD)
        self.assertNotIn("sk-live-123456", body)
        self.assertNotIn("abc.def", body)
        self.assertEqual(body.count("</details>"), 2)


if __name__ == "__main__":
    unittest.main(verbosity=2)

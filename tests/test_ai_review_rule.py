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

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT = os.path.join(ROOT, "bin", "ai-review-simple")
loader = importlib.machinery.SourceFileLoader("ai_review_simple", SCRIPT)
spec = importlib.util.spec_from_loader("ai_review_simple", loader)
ars = importlib.util.module_from_spec(spec)
loader.exec_module(ars)

HEAD = "a" * 40


def r(provider, verdict, head=HEAD):
    return {"provider": provider, "head": head, "verdict": verdict,
            "error": None if verdict else "out-of-credit", "elapsed": 1.0, "findings": ""}


FIXTURE_CODEX_SID = "S-1-5-21-9-9-9-9001"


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
        s = ars.combine([r("deepseek", None), r("stepfun", "APPROVE"), r("muse", "REJECT")], HEAD)
        self.assertEqual((s["state"], s["reviewer"]), ("pass", "stepfun"))

    def test_rotation_is_codex_for_every_review(self):
        # Owner decision 2026-12-07: Codex (gpt-6.2-astra, low effort) first for every
        # PR, then GLM, Muse and DeepSeek in a fixed order.
        for pr in (0, 3, 7, 2046):
            self.assertEqual(ars.rotation(pr), ["codex", "glm", "muse", "deepseek"])
        out = subprocess.run([sys.executable, SCRIPT, "--rotation", "7"], capture_output=True,
                             text=True, check=True).stdout.split()
        self.assertEqual(out, ["codex", "glm", "muse", "deepseek"])
        self.assertEqual(ars.PROVIDERS["codex"]["engine"], "codex")
        if not os.environ.get("AI_CODEX_MODEL"):
            self.assertEqual(ars.PROVIDERS["codex"]["model"], "gpt-6.2-astra")
        if not os.environ.get("AI_CODEX_EFFORT"):
            self.assertEqual(ars.PROVIDERS["codex"]["effort"], "low")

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
                spec_ = {"engine": "codex", "model": "gpt-6.2-astra", "effort": "low"}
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
            self.assertEqual(argv[argv.index("-m") + 1], "gpt-6.2-astra")
            self.assertIn("model_reasoning_effort=low", argv)

    def test_codex_needs_no_key_file(self):
        # Codex signs in through its own CLI; requiring a key blocked first installs.
        src = open(SCRIPT, encoding="utf-8").read()
        self.assertIn('spec.get("engine") not in ("antigravity", "codex")', src)
        self.assertIsNone(ars.PROVIDERS["codex"]["key_file"])

    def test_windows_codex_checkout_outside_private_tmp(self):
        # A fixture identity stands in for the machine's Codex sandbox accounts.
        os.environ["AI_REVIEW_CODEX_SANDBOX_SIDS"] = FIXTURE_CODEX_SID
        self.addCleanup(os.environ.pop, "AI_REVIEW_CODEX_SANDBOX_SIDS", None)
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

    @unittest.skipUnless(os.name == "nt", "Windows ACL behavior")
    def test_review_dir_never_widens_untrusted_access(self):
        # A fixture identity stands in for the machine's Codex sandbox accounts.
        os.environ["AI_REVIEW_CODEX_SANDBOX_SIDS"] = FIXTURE_CODEX_SID
        self.addCleanup(os.environ.pop, "AI_REVIEW_CODEX_SANDBOX_SIDS", None)
        # Everyone: traverse-only (inheritable); Users: folder-only read (not inherited).
        parent = tempfile.mkdtemp(prefix="ai-review-acl-parent-")
        shell = shutil.which("pwsh") or shutil.which("powershell")
        try:
            setup = ("$d=[IO.DirectoryInfo]::new($env:P);"
                     "$ext='System.IO.FileSystemAclExtensions' -as [type];"
                     "$a= if($ext){$ext::GetAccessControl($d,'Access')}else{$d.GetAccessControl('Access')};"
                     "$a.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new("
                     "[Security.Principal.SecurityIdentifier]'S-1-1-0','Traverse','ContainerInherit,ObjectInherit','None','Allow'));"
                     "$a.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new("
                     "[Security.Principal.SecurityIdentifier]'S-1-5-32-545','ReadAndExecute','None','None','Allow'));"
                     "$a.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new("
                     "[Security.Principal.SecurityIdentifier]'S-1-5-32-546','ReadData','ObjectInherit','None','Deny'));"
                     "$a.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new("
                     "[Security.Principal.SecurityIdentifier]'S-1-5-21-1-2-3-4242','ReadAndExecute','ContainerInherit,ObjectInherit','None','Allow'));"
                     "if($ext){$ext::SetAccessControl($d,$a)}else{$d.SetAccessControl($a)}")
            subprocess.run([shell, "-NoProfile", "-Command", setup], env=dict(os.environ, P=parent),
                           check=True, capture_output=True)
            child = os.path.join(parent, "ai-review-work-test")
            ars.create_review_dir(child)
            show = ("$d=[IO.DirectoryInfo]::new($env:P);"
                    "$ext='System.IO.FileSystemAclExtensions' -as [type];"
                    "$a= if($ext){$ext::GetAccessControl($d,'Access')}else{$d.GetAccessControl('Access')};"
                    "foreach($r in $a.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])){"
                    "'{0}={1}' -f $r.IdentityReference.Value,[int]$r.FileSystemRights}")
            out = subprocess.run([shell, "-NoProfile", "-Command", show], env=dict(os.environ, P=child),
                                 check=True, capture_output=True, text=True).stdout.split()
            rights = dict(line.split("=") for line in out)
            # A named account other than this user, SYSTEM, Administrators or the
            # Codex sandbox gets no access at all (a shared TEMP's Everyone/Users).
            self.assertNotIn("S-1-1-0", rights)
            self.assertNotIn("S-1-5-32-545", rights)           # folder-only grant not inherited
            self.assertNotIn("S-1-5-21-1-2-3-4242", rights)    # unresolved account gets nothing
            self.assertEqual(int(rights[FIXTURE_CODEX_SID]) & ~0x100000, 0x200A9)  # Codex: read and execute only
            me = subprocess.run([shell, "-NoProfile", "-Command",
                                 "[Security.Principal.WindowsIdentity]::GetCurrent().User.Value"],
                                capture_output=True, text=True, check=True).stdout.strip()
            self.assertEqual(int(rights[me]) & 0x1F01FF, 0x1F01FF)  # creator keeps full control
            # The file-only deny for Guests still reaches a file inside the copy.
            fpath = os.path.join(child, "f.txt")
            with open(fpath, "w", encoding="utf-8") as fh:
                fh.write("x")
            fshow = ("$f=[IO.FileInfo]::new($env:P);$ext='System.IO.FileSystemAclExtensions' -as [type];"
                     "$a= if($ext){$ext::GetAccessControl($f,'Access')}else{$f.GetAccessControl('Access')};"
                     "foreach($r in $a.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])){"
                     "'{0}={1}' -f $r.IdentityReference.Value,$r.AccessControlType}")
            fout = subprocess.run([shell, "-NoProfile", "-Command", fshow], env=dict(os.environ, P=fpath),
                                  check=True, capture_output=True, text=True).stdout.split()
            self.assertIn("S-1-5-32-546=Deny", fout)
        finally:
            ars._force_rmtree(parent)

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

    def _probe(self, reply):
        with tempfile.TemporaryDirectory() as t:
            fake = os.path.join(t, "fake_codex.py")
            with open(fake, "w", encoding="utf-8") as fh:
                fh.write("import sys\n"
                         "if sys.argv[1:2] == ['exec']:\n"
                         "    sys.stdin.read()\n"
                         "    sys.stdout.write(%r)\n" % reply)
            launcher = os.path.join(t, "codex.cmd" if os.name == "nt" else "codex")
            with open(launcher, "w", encoding="utf-8") as fh:
                if os.name == "nt":
                    fh.write(f'@"{sys.executable}" "{fake}" %*\r\n')
                else:
                    fh.write(f'#!/bin/sh\nexec "{sys.executable}" "{fake}" "$@"\n')
            os.chmod(launcher, 0o755)
            return subprocess.run([shutil.which("bash"), os.path.join(ROOT, "bin", "ai-codex-review"),
                                   "doctor", "--live"],
                                  env=dict(os.environ, AI_REVIEW_SIMPLE_CODEX=launcher),
                                  capture_output=True, text=True).returncode

    def test_codex_probe_needs_exact_pong(self):
        self.assertEqual(self._probe("PONG\n"), 0)
        self.assertNotEqual(self._probe("P O N G\n"), 0)
        self.assertNotEqual(self._probe("I could not reply.\nPONG\n"), 0)
        self.assertNotEqual(self._probe("I could not return PONG\n"), 0)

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
            paths.append(os.path.join(t, "stepfun.json"))  # missing result
            comment = os.path.join(t, "comment.md")
            out = subprocess.run([sys.executable, SCRIPT, "--combine", *paths, "--head", HEAD,
                                  "--comment-out", comment], capture_output=True, text=True,
                                 env=dict(os.environ, AI_GH_SIGNATURE="-- sig"), check=True)
            summary = json.loads(out.stdout)
            self.assertEqual((summary["state"], summary["reviewer"]), ("findings", "glm"))
            with open(comment) as fh:
                body = fh.read()
            self.assertIn("| stepfun | unavailable |", body)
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

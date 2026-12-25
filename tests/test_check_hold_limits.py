import contextlib
import importlib.util
import io
import json
import os
import pathlib
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("chl", ROOT / "tools/ci/check-hold-limits.py")
chl = importlib.util.module_from_spec(spec)
spec.loader.exec_module(chl)


def run_main(files, entries):
    """Run the check in a scratch folder; return (exit code, printed text)."""
    with tempfile.TemporaryDirectory() as tmp:
        for name, text in files.items():
            target = pathlib.Path(tmp, name)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(text, encoding="utf-8")
        exceptions = pathlib.Path(tmp, "exceptions.txt")
        exceptions.write_text(json.dumps({"not_a_wait": entries}), encoding="utf-8")
        here, out = os.getcwd(), io.StringIO()
        os.chdir(tmp)
        try:
            with contextlib.redirect_stdout(out):
                code = chl.main(["."], str(exceptions))
        finally:
            os.chdir(here)
        return code, out.getvalue()


class HoldLimits(unittest.TestCase):
    def test_flags_hour_and_day_holds(self):
        self.assertEqual(chl.scan_line("WINDOW = timedelta(hours=24)"), 1440)
        self.assertEqual(chl.scan_line("IDLE = timedelta(days=2)"), 2880)
        self.assertEqual(chl.scan_line("X = timedelta(minutes=45)"), 45)
        self.assertEqual(chl.scan_line("const t = 4 * 60 * 60 * 1000;"), 240)
        self.assertEqual(chl.scan_line("(( now - last < 2 * 3600 ))"), 120)

    def test_allows_thirty_minutes_or_less(self):
        self.assertIsNone(chl.scan_line("HOLD = timedelta(minutes=30)"))
        self.assertIsNone(chl.scan_line("POLL = timedelta(seconds=90)"))

    def test_flags_job_timeouts_and_other_units(self):
        self.assertEqual(chl.scan_line("    timeout-minutes: 120"), 120)
        self.assertIsNone(chl.scan_line("    timeout-minutes: 30"))
        self.assertEqual(chl.scan_line("X = timedelta(seconds=7200)"), 120)
        self.assertEqual(chl.scan_line("X = timedelta(weeks=1)"), 10080)
        self.assertEqual(chl.scan_line('"check_response_timeout_minutes": 120,'), 120)
        self.assertIsNone(chl.scan_line('"check_response_timeout_minutes": 30,'))

    def test_a_comment_is_not_a_limit(self):
        self.assertIsNone(chl.scan_line("  # this was timeout-minutes: 120"))
        self.assertIsNone(chl.scan_line("// 4 * 60 * 60 * 1000"))

    def test_test_files_are_not_scanned(self):
        code, out = run_main({"tests/cases.py": "X = timedelta(hours=3)\n",
                              "tools/x/test_y.py": "X = timedelta(hours=3)\n"}, [])
        self.assertEqual((code, out), (0, ""))

    def test_a_walked_folder_finds_a_hold(self):
        code, out = run_main({"a.py": "X = timedelta(hours=2)\n"}, [])
        self.assertEqual(code, 1)
        self.assertIn("a.py:1: 120 min", out)

    def test_each_known_false_positive_is_flagged_then_excepted(self):
        entries = json.loads((ROOT / "config/hold-limits-exceptions.json").read_text(encoding="utf-8"))["not_a_wait"]
        self.assertTrue(entries)
        for entry in entries:
            files = {entry["file"]: "    " + entry["line"] + "\n"}
            with self.subTest(line=entry["line"]):
                self.assertEqual(run_main(files, [])[0], 1)
                self.assertEqual(run_main(files, [entry]), (0, ""))

    def test_a_real_limit_cannot_be_excepted(self):
        for name, line in (("a.yml", "timeout-minutes: 45"), ("a.py", "RETRY_DELAY = timedelta(minutes=45)"),
                           ("a.json", '"wake_timeout_minutes": 45,')):
            with self.subTest(line=line):
                code, out = run_main({name: line + "\n"}, [{"file": name, "line": line, "reason": "only a ceiling"}])
                self.assertEqual(code, 1)
                self.assertIn("cannot be excepted", out)
                self.assertIn("hold over 30 minutes", out)

    def test_an_exception_needs_a_reason_and_a_flagged_line(self):
        line = "KEEP = timedelta(days=9)"
        code, out = run_main({"a.py": line + "\n"}, [{"file": "a.py", "line": line, "reason": " "}])
        self.assertEqual(code, 1)
        self.assertIn("needs a reason", out)
        code, out = run_main({"a.py": "KEEP = 1\n"}, [{"file": "a.py", "line": line, "reason": "retention"}])
        self.assertEqual(code, 1)
        self.assertIn("matches no flagged line", out)


if __name__ == "__main__":
    unittest.main(verbosity=2)

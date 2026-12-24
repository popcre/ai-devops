import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

from tools.repo_knowledge import turn_files
from tools.repo_knowledge.turn_files import FOUND, NOTHING, UNKNOWN

ROW = "create|SP001|tabletop|02|J|Indigo\n"
GUIDE = "See version.json for the release.\n\nAn unattended import is withheld.\n"


class TurnFiles(unittest.TestCase):
    def setUp(self):
        self.top = Path(os.path.realpath(tempfile.mkdtemp()))
        self.addCleanup(shutil.rmtree, self.top, True)
        self.cwd, self.away = self.top / "work", self.top / "away"
        for folder in (self.cwd, self.away):
            folder.mkdir()
        home = patch.object(turn_files.Path, "home", return_value=self.top / "home")
        home.start()
        self.addCleanup(home.stop)

    def begin(self):
        time.sleep(0.05)
        (self.top / "start").touch()
        self.start = (self.top / "start").stat().st_mtime
        time.sleep(0.05)

    def event(self, command, output=GUIDE):
        return {"tool_name": "Bash", "cwd": str(self.cwd), "tool_input": {"command": command},
                "tool_response": {"stdout": output}}

    def judge(self, command, output=GUIDE, worded=True):
        return turn_files.judge(self.event(command, output), self.start, worded)

    def quiet(self):
        return turn_files.quiet(self.event("./tool", ""), self.start)

    def run_python(self, code, output=GUIDE, worded=True):
        (self.cwd / "run.py").write_text(code)
        self.begin()
        subprocess.run([sys.executable, "run.py"], cwd=self.cwd, check=True, capture_output=True)
        return self.judge("python run.py", output, worded)

    def test_a_program_makes_the_file(self):
        (self.cwd / "sub").mkdir()
        for name in ("out.csv", "out.xlsx", "sub/buyer-import.json"):
            with self.subTest(name):
                # The program builds the name, so its text never shows it.
                code = f"open({name[:-4]!r} + {name[-4:]!r}, 'w').write({ROW!r})"
                self.assertEqual(self.run_python(code), FOUND)
                (self.cwd / name).unlink()

    def test_a_file_outside_the_current_folder(self):
        target = self.away / "out.csv"
        self.assertEqual(self.run_python(f"open({target.as_posix()!r}, 'w').write('a')"), FOUND)
        target.unlink()
        # Only the output, or only the folder in the command, says where it went.
        built = f"import os; open(os.path.join({self.away.as_posix()!r}, 'o' + 'ut.csv'), 'w').write('a')"
        self.assertEqual(self.run_python(built, GUIDE + f"Done: {target.as_posix()}\n"), FOUND)
        self.begin()
        target.write_text("b")
        self.assertEqual(self.judge(f"cd {self.away.as_posix()} && ./run"), FOUND)

    def test_redirect_copy_and_rename(self):
        old = self.cwd / "rows.txt"
        for number, tool in enumerate((lambda new: new.write_text(ROW), lambda new: shutil.copy2(old, new),
                                       lambda new: os.replace(old, new))):
            new = self.cwd / f"out{number}.csv"
            old.write_text(ROW)
            os.utime(old, (1e9, 1e9))  # a copy and a rename keep this old time
            self.begin()
            tool(new)
            for command in (f"cat rows.txt > {new.name}", "./tool"):
                self.assertEqual(self.judge(command), FOUND)
            self.assertEqual(self.quiet(), FOUND)
            new.unlink()
            time.sleep(0.02)
        new.write_text("a,b\n")
        old.write_text(ROW)
        self.begin()
        shutil.copy2(old, new)
        self.assertIn(self.judge("python run.py rows.txt out.csv"), {FOUND, UNKNOWN})

    def test_a_silent_script(self):
        self.assertEqual(self.run_python(f"open('x' + '.csv', 'w').write({ROW!r})", "", False), NOTHING)
        self.assertEqual(self.quiet(), FOUND)
        (self.cwd / "x.csv").write_text("order,note\n1,ships Monday\n")
        (self.cwd / "a.json").write_text('{"name": "app"}')
        self.assertEqual(self.quiet(), NOTHING)

    def test_doubt_keeps_the_hold(self):
        self.begin()
        for command, output in (("python make.py out.csv", GUIDE), ("python make.py $OUT/a.csv", GUIDE),
                                ("python make.py //server/share/a.csv", GUIDE),
                                ("./tool", GUIDE + "Wrote out.csv"), ("./tool", "buyer import: out.csv")):
            self.assertEqual(self.judge(command, output), UNKNOWN, command + output)
        (self.cwd / "run.py").write_text("open('late.csv')")
        self.assertEqual(self.judge("python run.py"), UNKNOWN)
        with patch.object(turn_files, "BUDGET", -1):
            self.assertEqual(self.judge("./tool"), UNKNOWN)

    def test_reading_changes_nothing(self):
        (self.cwd / "version.json").write_text("{}")
        (self.cwd / "buyer-list.json").write_text("[]")
        (self.cwd / "buyer-import.csv").write_text(ROW)
        self.assertEqual(self.run_python("print(open('buyer-list.json').read())"), NOTHING)
        (self.cwd / "plan.md").write_text("Write late.csv")
        (self.cwd / "help.py").write_text("print('usage: record < fact.json')")
        for command, output in (("python show.py; sed -n 1,5p plan.md", GUIDE), ("python help.py", GUIDE),
                                ("python show.py buyer-list.json", GUIDE + "buyer import: buyer-list.json")):
            self.assertEqual(self.judge(command, output), NOTHING)
        self.assertEqual(self.quiet(), NOTHING)
        # Windows cannot tell a table that was only opened from one copied over with its old times.
        (self.cwd / "buyer-import.csv").read_text()
        answers = {NOTHING, UNKNOWN} if os.name == "nt" else {NOTHING}
        self.assertIn(self.judge("python show.py buyer-import.csv"), answers)

    def test_a_checkout_of_older_files(self):
        old = {"GIT_AUTHOR_DATE": "2020-01-01T00:00:00Z", "GIT_COMMITTER_DATE": "2020-01-01T00:00:00Z"}

        def git(*args):
            subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid", *args], cwd=self.cwd,
                           check=True, capture_output=True, env={**os.environ, **old})

        path = self.cwd / "rows.csv"
        path.write_bytes(ROW.encode())
        git("init", "-q")
        git("add", "rows.csv")
        git("commit", "-qm", "x")
        path.unlink()
        self.begin()
        git("checkout", "--", "rows.csv")
        self.assertEqual(self.quiet(), NOTHING)
        path.write_text(ROW + ROW)
        self.assertEqual(self.quiet(), FOUND)

    def test_file_tools(self):
        self.begin()
        for name, content, worded, expected in (("notes.md", GUIDE, True, NOTHING), ("a.csv", "x", True, FOUND),
                                                ("a.csv", ROW, False, FOUND), ("package.json", "{}", False, NOTHING)):
            (self.cwd / name).write_text(content)
            event = {"tool_name": "Write", "cwd": str(self.cwd), "tool_input": {"file_path": name, "content": content}}
            self.assertEqual(turn_files.judge(event, self.start, worded), expected, name)

    def passes(self, message="Done. The file has one row.", seen=(), **given):
        given = {"acts": False, "hint": False, **given}
        with patch.object(turn_files.receiver, "verdict", lambda data, mode: {
                "state": "invalid" if b"tabletop" in data else "valid"}):
            return turn_files.all_valid(message, str(self.cwd), self.start, list(seen), **given)

    def test_only_valid_files_pass(self):
        good, bad = ROW.replace("tabletop", "storage"), ROW
        old = self.cwd / "old.csv"
        old.write_text(good)
        self.begin()
        self.assertFalse(self.passes())  # Nothing was made.
        self.assertFalse(self.passes("The rows are in old.csv."))
        made = self.cwd / "out.csv"
        made.write_text(good)
        own = [turn_files.mark(str(made))]
        for reply in ("Done. The file has one row.", "I wrote `out.csv`. Nothing was sent.", f"See {made.as_posix()}.",
                      "I created [out.csv](out.csv) with one storage row for SP001."):
            self.assertTrue(self.passes(reply, own), reply)
            self.assertTrue(self.passes(reply, own, hint=True) or "](" in reply, reply)
        for reply in ("I wrote out.csv and sent it to Carlos.", "See missing.csv.", "Please add clocks to Spruce Generic.",
                      ROW, "See //server/share/out.csv.", "See $HOME/out.csv."):
            self.assertFalse(self.passes(reply, own), reply)
        self.assertFalse(self.passes("See the outbox folder.", own, hint=True))
        self.assertFalse(self.passes(seen=[*own, "unknown"]))
        self.assertFalse(self.passes(seen=[*own, turn_files.mark(str(self.away / "gone.csv"))]))
        self.assertFalse(self.passes("Done.", own, acts=True))
        with patch.object(turn_files.before_tool, "shared_location", return_value=True):
            self.assertFalse(self.passes(seen=own))
        for name, text in (("second.csv", bad), ("buyer-import.xls", good), ("buyer-import.csv", "\0"),
                           ("buyer-import.xlsx", "PK"), ("rows.csv", good + "Please add another.\n")):
            other = self.cwd / name
            other.write_text(text)
            self.assertFalse(self.passes(seen=own), name)
            other.unlink()
        self.assertTrue(self.passes(seen=own))
        made.write_text(bad)
        self.assertFalse(self.passes(seen=own))

    def test_a_file_changed_while_it_is_judged(self):
        self.begin()
        made = self.cwd / "out.csv"
        made.write_text(ROW)

        def swap(name, data):
            made.write_text(ROW + ROW)
            return True

        with patch.object(turn_files.receiver, "file_valid", swap):
            self.assertFalse(turn_files.all_valid("Done.", str(self.cwd), self.start, [], acts=False, hint=False))

    def test_every_file_is_noted_without_its_path(self):
        self.begin()
        (self.cwd / "out.csv").write_text(ROW)
        (self.away / "two.csv").write_text(ROW)
        record = self.top / "seen"
        with patch.dict(os.environ, {"AI_KB_TURN_RECORD": str(record)}):
            self.assertEqual(self.judge("./run", GUIDE + f"wrote {(self.away / 'two.csv').as_posix()}"), FOUND)
            self.assertEqual(self.judge("./run", GUIDE + "wrote gone.csv"), UNKNOWN)
        lines = record.read_text().split()
        self.assertEqual(set(lines), {"unknown", *(turn_files.mark(str(path)) for path in
                                                   (self.cwd / "out.csv", self.away / "two.csv"))})

    def test_no_start_is_unknown(self):
        program = Path(turn_files.__file__).resolve().parents[2] / "bin/ai-kb"
        done = subprocess.run([sys.executable, str(program), "turn-files", str(self.top / "none"), "worded"],
                              input=json.dumps(self.event("./tool")).encode(), capture_output=True)
        self.assertEqual(done.returncode, UNKNOWN)


if __name__ == "__main__":
    unittest.main()

import io
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import zipfile
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import boundary
from boundary import SCANNER, Uninspectable, bash_path, scan_payload


def workbook(parts=None, *, compression=zipfile.ZIP_DEFLATED, comment=b""):
    entries = {
        "[Content_Types].xml": "<Types/>",
        "_rels/.rels": "<Relationships/>",
        "xl/workbook.xml": "<workbook><sheet state='veryHidden'/></workbook>",
        "xl/worksheets/sheet1.xml": "<worksheet><row><c><v>42</v></c></row></worksheet>",
    }
    entries.update(parts or {})
    output = io.BytesIO()
    with zipfile.ZipFile(output, "w", compression=compression) as archive:
        archive.comment = comment
        for name, value in entries.items():
            archive.writestr(name, value)
    return output.getvalue()


def secret():
    return "gh" + "p_" + "A" * 32


def explicit(*args, payload=None, cwd=None, env=None):
    return subprocess.run(
        [bash_path(), str(SCANNER), *map(str, args)], input=payload, cwd=cwd, env=env,
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=45)


class TestBoundary(unittest.TestCase):
    def test_json_is_read_as_written_and_as_meant(self):
        hidden = "".join(f"\\u{ord(char):04x}" for char in secret())
        self.assertTrue(scan_payload(b'[{"division": "SP001"}, ["Teal", 2, null]]', "rows.json"))
        for text in ('{"note": "%s"}' % secret(), '{"%s": 1}' % hidden, '[["%s"]]' % hidden, "{broken", '["\x01"]'):
            self.assertFalse(scan_payload(text.encode(), "rows.json"), text)
        # The first file of an import has no name here, and a text file can hold the same rows.
        for name in (None, "rows.txt"):
            self.assertFalse(scan_payload(f'["{hidden}"]'.encode(), name), name)
            self.assertTrue(scan_payload(b'["Teal \\u0041"]', name), name)
            self.assertTrue(scan_payload(b"[1] A note, not data.", name), name)

    def test_windows_git_bash_discovery_uses_only_git_installation(self):
        cases = (
            (Path("Git/cmd/git.exe"), Path("Git/bin/bash.exe")),
            (Path("Git/mingw64/bin/git.exe"), Path("Git/bin/bash.exe")),
            (Path("Git/mingw64/bin/git.exe"), Path("Git/usr/bin/bash.exe")),
        )
        for git_relative, bash_relative in cases:
            with self.subTest(git=str(git_relative)), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                git = root / git_relative
                bash = root / bash_relative
                git.parent.mkdir(parents=True)
                bash.parent.mkdir(parents=True)
                git.touch()
                bash.touch()
                with patch("boundary.shutil.which", return_value=str(git)) as which:
                    self.assertEqual(bash_path(windows=True), str(bash))
                    which.assert_called_once_with("git")

        with tempfile.TemporaryDirectory() as directory:
            git = Path(directory) / "Git/cmd/git.exe"
            git.parent.mkdir(parents=True)
            git.touch()
            unrelated = Path(directory) / "bin/bash.exe"
            unrelated.parent.mkdir()
            unrelated.touch()
            with patch("boundary.shutil.which", return_value=str(git)) as which:
                with self.assertRaises(Uninspectable):
                    bash_path(windows=True)
                which.assert_called_once_with("git")

    def test_bash_path_accepts_ucrt64_and_rejects_unknown(self):
        accepted = (
            (Path("Git/ucrt64/bin/git.exe"), Path("Git/bin/bash.exe")),
            (Path("Git/ucrt64/bin/git.exe"), Path("Git/usr/bin/bash.exe")),
            (Path("Git/UCRT64/bin/git.EXE"), Path("Git/bin/bash.exe")),
            (Path("Git/mingw64/bin/git.exe"), Path("Git/bin/bash.exe")),
            (Path("Git/cmd/git.exe"), Path("Git/bin/bash.exe")),
            (Path("Git/usr/bin/git.exe"), Path("Git/bin/bash.exe")),
        )
        for git_relative, bash_relative in accepted:
            with self.subTest(git=str(git_relative), bash=str(bash_relative)), \
                    tempfile.TemporaryDirectory() as directory:
                root = Path(directory).resolve()
                git = root / git_relative
                bash = root / bash_relative
                git.parent.mkdir(parents=True)
                bash.parent.mkdir(parents=True)
                git.touch()
                bash.touch()
                with patch("boundary.shutil.which", return_value=str(git)):
                    self.assertEqual(bash_path(windows=True), str(bash))

        rejected = (
            Path("Git/unknown/bin/git.exe"),
            Path("Git/other/git.exe"),
            Path("Git/ucrt64/cmd/git.exe"),
        )
        for git_relative in rejected:
            with self.subTest(git=str(git_relative)), tempfile.TemporaryDirectory() as directory:
                root = Path(directory).resolve()
                git = root / git_relative
                git.parent.mkdir(parents=True)
                git.touch()
                trusted_bash = root / "Git/bin/bash.exe"
                trusted_bash.parent.mkdir(parents=True)
                trusted_bash.touch()
                with patch("boundary.shutil.which", return_value=str(git)):
                    with self.assertRaises(Uninspectable):
                        bash_path(windows=True)

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            git = root / "Git/ucrt64/bin/git.exe"
            git.parent.mkdir(parents=True)
            git.touch()
            outside_bash = root / "bin/bash.exe"
            outside_bash.parent.mkdir()
            outside_bash.touch()
            with patch("boundary.shutil.which", return_value=str(git)):
                with self.assertRaises(Uninspectable):
                    bash_path(windows=True)

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            git = root / "Git/ucrt64/bin/git.exe"
            git.parent.mkdir(parents=True)
            git.touch()
            bash = root / "Git/bin/bash.exe"
            bash.parent.mkdir(parents=True)
            bash.touch()
            outside_bash = root / "outside/bash.exe"
            outside_bash.parent.mkdir()
            outside_bash.touch()
            original_resolve = Path.resolve

            def resolve_with_escape(path, *args, **kwargs):
                resolved = original_resolve(path, *args, **kwargs)
                if resolved == bash:
                    return outside_bash
                return resolved

            with patch("boundary.shutil.which", return_value=str(git)), \
                    patch.object(Path, "resolve", resolve_with_escape):
                with self.assertRaises(Uninspectable):
                    bash_path(windows=True)

        self.assertTrue(scan_payload(b"hello world"))
        self.assertFalse(scan_payload(secret().encode()))
        with tempfile.TemporaryDirectory() as directory:
            scanner = Path(directory) / "scanner.sh"
            scanner.write_text('#!/usr/bin/env bash\necho "scanner error" >&2\nexit 0\n',
                               encoding="utf-8", newline="\n")
            scanner.chmod(0o755)
            self.assertFalse(scan_payload(b"hello world", scanner=scanner))

    def test_checker_that_cannot_run_is_retried_and_never_called_a_refusal(self):
        def attempt(answers, check):
            with patch.object(boundary, "scan_payload", side_effect=answers):
                boundary.require(check, "the entry", pauses=(0, 0, 0))

        down_then_up = iter([False, True])
        attempt([False], lambda: next(down_then_up))
        blip = iter([False, True])
        attempt([True], lambda: next(blip))
        with self.assertRaisesRegex(ValueError, "could not run on this computer"):
            attempt([False] * 3, lambda: False)
        with self.assertRaisesRegex(ValueError, "rejected the entry"):
            attempt([True], lambda: False)
        text = secret().encode()
        with self.assertRaisesRegex(ValueError, "rejected the entry") as refused:
            boundary.require(lambda: scan_payload(text), "the entry")
        self.assertNotIn(secret(), str(refused.exception))

    def test_stdin_prompt_and_comment(self):
        safe = explicit("--stdin", payload=b"Which qualifying contact belongs in the book?")
        self.assertEqual(safe.returncode, 0, safe.stderr)
        line = f"Synthetic review comment {secret()}".encode()
        dirty = explicit("--stdin", payload=line)
        self.assertEqual(dirty.returncode, 1)
        self.assertNotIn(secret().encode(), dirty.stdout + dirty.stderr)

    def test_untracked_bytes_and_source_index(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            subprocess.run(["git", "init", "--quiet", directory], check=True)
            (root / "tracked.txt").write_text("staged", encoding="utf-8")
            subprocess.run(["git", "-C", directory, "add", "tracked.txt"], check=True)
            index = root / ".git" / "index"
            original = index.read_bytes()
            source = root / "comments and prompt.md"
            source.write_text("Public note", encoding="utf-8")
            self.assertEqual(explicit("--untracked", source, cwd=root).returncode, 0)
            project = "a" * 20
            source.write_text(project, encoding="utf-8")
            result = explicit("--untracked", source, cwd=root)
            self.assertEqual(result.returncode, 1)
            self.assertNotIn(project.encode(), result.stdout + result.stderr)
            self.assertNotIn(source.name.encode(), result.stdout + result.stderr)
            hidden = root / ".ai" / "output.txt"
            hidden.parent.mkdir()
            hidden.write_text("Clean words in a protected path", encoding="utf-8")
            self.assertEqual(explicit("--untracked", hidden, cwd=root).returncode, 1)
            self.assertEqual(index.read_bytes(), original)

    def test_workbook_hidden_sheet_rich_text_and_metadata(self):
        self.assertTrue(scan_payload(workbook(), "clean.xlsx"))
        dirty_sheets = (
            {"xl/worksheets/sheet1.xml": f"<worksheet><c><v>{secret()}</v></c></worksheet>"},
            {"xl/sharedStrings.xml": "<sst><si><r><t>&#103;hp_</t></r>"
             f"<r><t>{'A' * 32}</t></r></si></sst>"},
            {"xl/sharedStrings.xml": f"<sst><si><t>_x0067_{secret()[1:]}</t></si></sst>"},
            {"docProps/custom.xml": f"<Properties><property title='{secret()}'/></Properties>"},
        )
        for parts in dirty_sheets:
            with self.subTest(part=next(iter(parts))):
                self.assertFalse(scan_payload(workbook(parts), "dirty.xlsx"))
        self.assertFalse(scan_payload(workbook(comment=secret().encode()), "comment.xlsx"))

    def test_uninspectable_never_passes(self):
        cases = [
            (b"", None), (b" \t\n", None), (b"\xff", None), (b"x", "x.pdf"),
            (b"x", "../x.txt"), (b"x", "CON.txt"), (b"PK", "broken.xlsx"),
            (workbook({"xl/opaque.bin": b"opaque"}), "opaque.xlsx"),
            (workbook({"docProps/core.xml": "<broken>"}), "xml.xlsx"),
            (workbook({"docProps/core.xml": "<!DOCTYPE x><x/>"}), "doctype.xlsx"),
            (workbook({"xl/worksheets/sheet1.xml": "<worksheet><c><f>1+1</f></c></worksheet>"}),
             "formula.xlsx"),
            (workbook() + b"unparsed trailer", "trailer.xlsx"),
        ]
        for payload, name in cases:
            with self.subTest(name=name):
                self.assertFalse(scan_payload(payload, name))
        self.assertFalse(scan_payload(b"public", scanner=Path("nonexistent-scanner")))
        with tempfile.TemporaryDirectory() as directory:
            result = explicit("--untracked", Path(directory) / "absent.txt")
            self.assertEqual(result.returncode, 1)

    @unittest.skipIf(os.name == "nt", "Symlink creation may require Windows privileges")
    def test_explicit_symlink_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            plain = root / "plain.txt"
            plain.write_text("safe", encoding="utf-8")
            link = root / "alias.txt"
            link.symlink_to(plain)
            self.assertEqual(explicit("--untracked", link).returncode, 1)


if __name__ == "__main__":
    unittest.main()

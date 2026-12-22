import json
from pathlib import Path
import subprocess
import tempfile
import unittest

from tools.repo_knowledge import catalog, context, coverage_check, recover


def row(ident, source, scope, status="settled"):
    return {"id": ident, "source": source, "scope": scope, "status": status, "title": "Title", "includes": ["x"]}


def record(source, statement="Keep the old copy."):
    return "<!-- kb-decision " + json.dumps({
        "id": "demo.a", "kind": "rule", "scope": "a", "authority": "application", "date": "2026-12-22",
        "status": "settled", "source": source, "terms": ["cache"], "bindings": [], "includes": [statement],
        "excludes": [], "exception_to": [], "supersedes": []}) + " -->"


class Coverage(unittest.TestCase):
    def read(self, body):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            guide = root / "docs/guide.md"
            guide.parent.mkdir()
            guide.write_text("---\nsummary: Guide\nkind: living\nstatus: current\nread-when: Testing\n---\n\n" + body,
                             encoding="utf-8")
            return list(catalog.source_records(root, guide, "demo"))

    def test_a_sub_heading_added_above_a_record_keeps_it_valid(self):
        line = record("docs/guide.md#dates")
        self.assertEqual(1, len(self.read(f"# Guide\n\n## Dates\n\n### Future dates\n\n{line}\n")))
        with self.assertRaises(ValueError):  # a sibling section never holds it
            self.read(f"# Guide\n\n## Dates\n\n## Other\n\n### Inner\n\n{line}\n")

    def test_long_text_is_refused_with_its_real_reason(self):
        with self.assertRaisesRegex(ValueError, "limit is 512"):
            self.read("# Guide\n\n## Dates\n\n" + record("docs/guide.md#dates", "a" * 513) + "\n")

    def test_every_settled_entry_is_listed_and_overflow_is_announced(self):
        rows = [row(f"demo.r{n}", f"docs/decisions/2026-12-{n:02}-rule-{n}.md#x", f"rule-{n}") for n in range(1, 29)]
        rows.append(row("demo.q", "docs/quirks.md#y", "odd-thing"))
        rows.append(row("demo.p", "docs/quirks.md#z", "only-proposed", "proposed"))
        text = context.every_entry(rows, context.STARTUP_ROOM)
        for item in rows[:-1]:
            self.assertIn(context.entry_label(item), text)
        self.assertNotIn("only-proposed", text)
        self.assertIn("More entries exist", context.every_entry(rows, 400))
        self.assertEqual("", context.every_entry([], 400))

    def test_blobs_match_single_reads(self):
        with tempfile.TemporaryDirectory() as directory:
            def git(*args):
                return subprocess.run(["git", "-C", directory, "-c", "user.name=t", "-c", "user.email=t@example.com",
                                       *args], check=True, capture_output=True).stdout
            git("init", "-q")
            for name, data in (("a.md", b"one\n\ntwo"), ("b.md", b""), ("c d.md", "\u00e9\n".encode())):
                (Path(directory) / name).write_bytes(data)
            git("-c", "core.autocrlf=false", "add", ".")
            git("commit", "-qm", "x")
            names = ["HEAD:a.md", "HEAD:b.md", "HEAD:c d.md"]
            self.assertEqual([git("show", name) for name in names], catalog.blobs(directory, names))
            self.assertEqual([], catalog.blobs(directory, []))
            with self.assertRaises(ValueError):
                catalog.blobs(directory, ["HEAD:missing.md"])

    def test_current_decision_files_without_an_entry_are_listed(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            folder = root / "docs/decisions"
            folder.mkdir(parents=True)
            for name, status in (("plain", "current"), ("old", "superseded"), ("held", "current")):
                (folder / f"2026-12-22-{name}.md").write_text(
                    f"---\nsummary: About {name}\nkind: decision\nstatus: {status}\nread-when: Testing\n---\n\n# T\n",
                    encoding="utf-8")
            for args in (("init", "-q"), ("add", "."), ("commit", "-qm", "x")):
                subprocess.run(["git", "-C", directory, "-c", "user.name=t", "-c", "user.email=t@example.com", *args],
                               check=True, capture_output=True)
            held = [row("demo.h", "docs/decisions/2026-12-22-held.md#t", "held")]
            rows = context.decision_documents(root, "demo", "HEAD", held)
            self.assertEqual(["docs/decisions/2026-12-22-plain.md"], [item["source"] for item in rows])
            self.assertIn("plain", context.every_entry(rows, 4000))

    def test_a_long_source_path_is_accepted_only_when_the_file_exists(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            name = "src/app/pages/itemDetail/image/upload/imageUpload/component.ts"
            recover_ok = root / name
            recover_ok.parent.mkdir(parents=True)
            recover_ok.write_text("x", encoding="utf-8")
            recover._reject(f"The limit is set in {name}.", root)
            for text in (f"see {name.replace('image/', 'images/')}", "aB3" * 20, f"/{name}", f"../{name}",
                         f"password {name}"):
                with self.subTest(text), self.assertRaisesRegex(ValueError, "possible password, key or token"):
                    recover._reject(text, root)

    def test_a_refusal_names_the_rule_and_never_the_text(self):
        with self.assertRaises(ValueError) as caught:
            recover._reject("write to someone@example.com")
        self.assertIn("an email address", str(caught.exception))
        self.assertNotIn("someone", str(caught.exception))

    def test_score_refuses_an_entry_without_a_question(self):
        original, coverage_check.entries = coverage_check.entries, lambda roots: [
            {"repo": "ai-devops", "id": "ai-devops.a", "source": "docs/a.md#a", "label": "a-rule"},
            {"repo": "ai-devops", "id": "ai-devops.b", "source": "docs/b.md#b", "label": "b-rule"}]
        try:
            with self.assertRaisesRegex(SystemExit, "ai-devops.b"):
                coverage_check.score({"ai-devops": "."}, {"ai-devops.a": "why?"})
            note = "ranked a-rule b-rule\nEvery settled entry and decision, by x: a-rule"
            rows = coverage_check.score({"ai-devops": "."}, {"ai-devops.a": "why?", "ai-devops.b": "how?"},
                                        startup=lambda root, question: (note, {"mode": "hybrid"}))
            self.assertEqual([True, False], [item["shown"] for item in rows])
        finally:
            coverage_check.entries = original


if __name__ == "__main__":
    unittest.main()

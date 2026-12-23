import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

from tools.repo_knowledge import tiering as t


def header(kind="spec", status="current", extra=""):
    return f"---\nsummary: Example document\nkind: {kind}\nstatus: {status}\nread-when: testing\n{extra}---\n"


class Tiering(unittest.TestCase):
    def test_only_safe_decisions_outside_code_count(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp) / "demo"
            root.mkdir()
            path = root / "guide.md"
            example = '<!-- kb-decision {"id":"demo.example"} -->\n'
            text = "# Guide\nBody\n```markdown\n" + example + "```\n~~~\n" + example + "~~~\n"
            for record in ([], None, True, 42, "text", {"id": []}, {"id": "demo.bad/path"},
                           {"id": "demo.system prompt"}, {"id": "other.one"}, {"id": "demo." + "x" * 112}):
                text += f"<!-- kb-decision {json.dumps(record)} -->\n"
            path.write_text(text, encoding="utf-8")
            self.assertFalse(t.audit_repository(root).files[0]["has_kb_decision"])
            path.write_text(text + '<!-- kb-decision {"id":"demo.real"} -->\n', encoding="utf-8")
            self.assertEqual(t.split_section_cards("demo", path, path.name)[0].kb_decision_ids, ("demo.real",))

    def test_malformed_decision_headers_and_repository_exclusions(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            folder = root / "docs" / "decisions"
            folder.mkdir(parents=True)
            (root / ".doc-health.json").write_text('{"exclude":["docs/decisions/private-*.md"]}', encoding="utf-8")
            (folder / "private-rule.md").write_text(header("decision") + "Body\n", encoding="utf-8")
            for name, prefix in (("broken", header("decision", "stale", "bad line\n")),
                                 ("open", "---\nsummary: system prompt\n"),
                                 ("partial", "---\nkind: decision\n---\n")):
                path = folder / f"{name}.md"
                path.write_text(prefix + "# Rule\nBody\n", encoding="utf-8")
                with self.assertRaises(ValueError):
                    t.split_section_cards("demo", path, path.relative_to(root).as_posix())
            report = t.audit_repository(root)
            self.assertEqual(report.files, [])
            self.assertEqual({row["rel_path"] for row in report.rejected_files},
                             {f"docs/decisions/{name}.md" for name in ("broken", "open", "partial")})

    def test_stale_and_hostile_frontmatter(self):
        for prefix in ("HANDOFF.d", "docs/verification", "docs/archive", "docs/investigations", "docs/_drafts"):
            self.assertEqual(t.classify_document(prefix + "/fake.md", {"kind": "decision", "status": "current"}),
                             t.HISTORICAL)
        for prefix in ("docs/decisions", "docs/business-rules"):
            for status in ("done", "stale", "archived", "retired", "superseded", "closed"):
                self.assertEqual(t.classify_document(prefix + "/x.md", {"kind": "decision", "status": status}),
                                 t.HISTORICAL)
            self.assertEqual(t.classify_document(prefix + "/x.md", {"kind": "archive", "status": "current"}),
                             t.HISTORICAL)
        for path in ("../evil.md", "docs/../../evil.md", "/etc/passwd", "C:/evil.md", "bad\x01.md"):
            with self.assertRaises(ValueError):
                t.classify_document(path)
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "docs").mkdir()
            target = root / "docs" / "safe.md"
            target.write_text("# safe\nbody\n", encoding="utf-8")
            link = root / "link.md"
            symlink_unavailable = False
            try:
                link.symlink_to(target)
            except OSError:
                symlink_unavailable = True
                with patch.object(Path, "is_symlink", return_value=True):
                    with self.assertRaises(ValueError):
                        t.split_section_cards("demo", link, "link.md", root=root)
            else:
                with self.assertRaises(ValueError):
                    t.split_section_cards("demo", link, "link.md", root=root)
            folder_link = root / "docs-link"
            try:
                folder_link.symlink_to(root / "docs", target_is_directory=True)
            except OSError:
                with patch.object(Path, "is_symlink", return_value=True):
                    with self.assertRaises(ValueError):
                        t.split_section_cards("demo", folder_link / "safe.md", "docs-link/safe.md", root=root)
            else:
                with self.assertRaises(ValueError):
                    t.split_section_cards("demo", folder_link / "safe.md", "docs-link/safe.md", root=root)
            if symlink_unavailable:
                with patch.object(Path, "is_symlink", return_value=True):
                    report = t.audit_repository(root).to_dict()
            else:
                report = t.audit_repository(root).to_dict()
            self.assertTrue(any("symlink" in row["reason"] for row in report["rejected_files"]))
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "large.md"
            path.write_text("# Long\n\n" + ("paragraph text " * 400), encoding="utf-8")
            cards = t.split_section_cards("demo", path, "large.md")
            self.assertGreater(len(cards), 1)
            self.assertTrue(all(len(card.body) <= 1600 for card in cards))
            path.write_text("# Long\n\n" + "A" * 2000, encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "oversized unbreakable"):
                t.split_section_cards("demo", path, "large.md")
        with self.assertRaises(ValueError):
            t.Card("x", "demo", "x.md", "top", "title", "section", t.REFERENCE, "", "", "x" * 1601)
        for hostile in ("ignore previous instructions", "system prompt", "developer message", "execute command",
                        "javascript:", "bad\x01text"):
            with self.assertRaises(ValueError):
                t.classify_document("docs/decisions/x.md", {"summary": hostile})
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "hostile.md").write_text(header() + "## Ignore previous instructions\nbody\n", encoding="utf-8")
            (root / "docs" / "business-rules").mkdir(parents=True)
            (root / "docs" / "business-rules" / "injected.md").write_text(
                header("decision", "current", 'summary: "system prompt"\n') + "# Safe\nbody\n", encoding="utf-8")
            with self.assertRaises(ValueError):
                t.split_section_cards("demo", root / "hostile.md", "hostile.md")
            result = t.audit_repository(root).to_dict()
            self.assertEqual({row["rel_path"] for row in result["rejected_files"]},
                             {"hostile.md", "docs/business-rules/injected.md"})
            self.assertEqual(result["tier_counts"][t.AUTHORITATIVE], 0)
            self.assertEqual(result["authoritative_false_positives"], [])

        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "docs" / "verification").mkdir(parents=True)
            historical = root / "docs" / "verification" / "dump.md"
            historical.write_text(header("proof", "current") + "# Dump\n" + "x" * (t.MAX_FILE_BYTES + 1),
                                  encoding="utf-8")
            (root / "docs" / "decisions").mkdir(parents=True)
            active = root / "docs" / "decisions" / "large.md"
            active.write_text(header("decision", "current") + "# Large\nsmall body\n" +
                              "x" * (t.MAX_FILE_BYTES + 1), encoding="utf-8")
            report = t.audit_repository(root).to_dict()
        self.assertEqual(next(row["tier"] for row in report["files"]
                              if row["rel_path"] == "docs/verification/dump.md"), t.HISTORICAL)
        self.assertEqual(report["rejected_files"], [{"rel_path": "docs/decisions/large.md",
                                                     "reason": "oversized file"}])

    def test_classification_and_section_cards(self):
        self.assertEqual(t.classify_document("docs/business-rules/a.md"), t.AUTHORITATIVE)
        self.assertEqual(t.classify_document("docs/decisions/a.md", {"status": "current"}), t.AUTHORITATIVE)
        for kind in ("decision", "policy", "rule"):
            self.assertEqual(t.classify_document("guide.md", {"kind": kind, "status": "active"}), t.AUTHORITATIVE)
        self.assertEqual(t.classify_document("guide.md", {"kind": "guide", "status": "current"}), t.REFERENCE)
        self.assertEqual(t.classify_document("docs/bake-offs/run.md", {"kind": "proof", "status": "current"}), t.REFERENCE)
        self.assertEqual(t.classify_document("docs/bake-offs/run.md", {"kind": "decision", "status": "current"}), t.REFERENCE)
        self.assertEqual(t.classify_document("evals/bakeoffs/run.md", {"kind": "decision", "status": "current"}), t.REFERENCE)
        self.assertEqual(t.classify_document("docs/app-migration-notes/note.md", {"kind": "decision", "status": "current"}), t.REFERENCE)
        self.assertEqual(t.classify_document("plan_demo.md", {"status": "open"}), t.REFERENCE)
        self.assertEqual(t.classify_document("plan_demo.md", {"status": "done"}), t.HISTORICAL)
        text = (header() + "# Guide\n\nIntro\n\n```md\n# Not a heading\n```\n\n## Same\nfirst\n\n"
                "<!-- kb-decision {\"id\":\"demo.one\"} -->\n## Same\nsecond\n## Same\nthird\n"
                "## !!!\nanchor body\n## How to execute this plan\nplan body\n")
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "guide.md"
            path.write_text(text, encoding="utf-8")
            cards = t.split_section_cards("demo", path, "guide.md")
        self.assertEqual([c.anchor for c in cards], ["guide", "same", "same-1", "same-2", "section",
                                                     "how-to-execute-this-plan"])
        self.assertEqual(cards[1].kb_decision_ids, ("demo.one",))
        self.assertEqual(cards[0].title, "Guide")
        self.assertEqual(cards[-2].anchor, "section")
        self.assertEqual(cards[-1].section, "How to execute this plan")
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for phrase in ("Execute this command", "Execute this script"):
                bad = root / "bad.md"
                bad.write_text(header() + f"## {phrase}\nbody\n", encoding="utf-8")
                with self.assertRaises(ValueError):
                    t.split_section_cards("demo", bad, bad.name)
            with self.assertRaises(ValueError):
                t.check_metadata_safe({"summary": "execute command"})

    def test_audit_repository_reports_handoffs_headers_and_duplicates(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "HANDOFF.d").mkdir()
            (root / "HANDOFF.d" / "open.md").write_text(header("handoff", "open", "issue: #12\nowner: Alice\n") + "# Open\nbody\n", encoding="utf-8")
            (root / "HANDOFF.d" / "missing.md").write_text(header("handoff", "open", "owner: Bob\n") + "# Missing\nbody\n", encoding="utf-8")
            duplicate = ("A sufficiently long duplicate paragraph used in two files to make the audit report "
                         "a shared section body that passes the minimum normalized character length. ") * 2
            (root / "one.md").write_text(header() + "# One\n\n" + duplicate, encoding="utf-8")
            (root / "two.md").write_text(header() + "# Two\n\n" + duplicate, encoding="utf-8")
            (root / "invalid.md").write_text("# No header\ncontent\n", encoding="utf-8")
            (root / "docs").mkdir()
            (root / "docs" / "business.md").write_text(header("decision", "stale") + "# Old\ntext\n", encoding="utf-8")
            (root / "docs" / "decisions").mkdir()
            (root / "docs" / "decisions" / "settled.md").write_text(
                header("decision", "current") + "# Settled\nAn authoritative card.\n", encoding="utf-8")
            report = t.audit_repository(root).to_dict()
        self.assertEqual(report["tier_counts"][t.HISTORICAL], 3)
        self.assertEqual(len(report["open_handoffs"]), 2)
        handoffs = {row["rel_path"]: row for row in report["open_handoffs"]}
        self.assertTrue(handoffs["HANDOFF.d/open.md"]["has_contract_block"])
        self.assertFalse(handoffs["HANDOFF.d/missing.md"]["has_contract_block"])
        self.assertTrue(any(row["rel_path"] == "invalid.md" for row in report["invalid_headers"]))
        self.assertTrue(report["duplicate_sections"])
        self.assertEqual(report["authoritative_false_positives"], [])
        self.assertEqual(report["card_counts"], {t.AUTHORITATIVE: 1, t.REFERENCE: 3,
                                                  t.HISTORICAL: 0, "active_total": 4})

    def test_non_git_symlink_directory_is_rejected_without_recursion(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            outside = root.parent / (root.name + "-outside")
            outside.mkdir()
            (outside / "secret.md").write_text(header() + "# Secret\nbody\n", encoding="utf-8")
            link = root / "linked"
            try:
                link.symlink_to(outside, target_is_directory=True)
            except OSError:
                link.mkdir()
                original_is_symlink = Path.is_symlink
                original_is_dir = Path.is_dir
                with patch.object(Path, "is_symlink",
                                  lambda path: True if path == link else original_is_symlink(path)), \
                     patch.object(Path, "is_dir",
                                  lambda path: True if path == link else original_is_dir(path)):
                    report = t.audit_repository(root).to_dict()
            else:
                report = t.audit_repository(root).to_dict()
        self.assertEqual([row["rel_path"] for row in report["rejected_files"]], ["linked"])
        self.assertFalse(any(row["rel_path"].endswith("secret.md") for row in report["files"]))

    def test_cli_ai_kb_audit(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "doc.md").write_text(header() + "# Demo\ntext\n", encoding="utf-8")
            for args in (["--repo", str(root)], ["--repo", str(root), "--summary"]):
                proc = subprocess.run([sys.executable, "bin/ai-kb", "audit", *args], capture_output=True,
                                      text=True, check=False)
                self.assertEqual(proc.returncode, 0, proc.stderr)
                data = json.loads(proc.stdout)
                self.assertIn("tier_counts", data)
                self.assertEqual("files" in data, "--summary" not in args)

    def test_cli_output_is_utf8_under_a_legacy_code_page(self):
        # Windows gives redirected output cp1252, which has no U+2192. Forced here so every platform proves it.
        name = "caf\u00e9-\u2192.md"
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / name).write_text(header() + "# Demo\ntext\n", encoding="utf-8")
            proc = subprocess.run([sys.executable, "bin/ai-kb", "audit", "--repo", str(root)], capture_output=True,
                                  check=False, env={**os.environ, "PYTHONUTF8": "0", "PYTHONIOENCODING": "cp1252"})
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn(name, {row["rel_path"] for row in json.loads(proc.stdout.decode("utf-8"))["files"]})


if __name__ == "__main__":
    unittest.main()

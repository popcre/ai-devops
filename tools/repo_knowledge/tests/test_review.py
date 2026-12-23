import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from tools.repo_knowledge import catalog, context, delivery, reviewer, stop
from tools.repo_knowledge.tests import test_delivery as receivers
from tools.repo_knowledge.tests.test_catalog import RULE


class IndependentReview(unittest.TestCase):
    def test_prompt_context_is_scoped_and_does_not_echo_request(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            event = dict(hook_event_name="UserPromptSubmit", prompt="private buyer example", cwd=directory)
            with patch.object(catalog, "git", return_value=directory), \
                    patch.object(context, "startup_project", return_value="popcrm-web"), \
                    patch.object(context, "resolve", return_value=dict(status="matched", decisions=[])) as lookup:
                self.assertIsNone(context.prompt_context(root, dict(event, cwd=str(root.parent))))
                self.assertIsNone(context.prompt_context(root, dict(event, hook_event_name="Stop")))
                with patch.object(context, "startup_project", return_value=None):
                    self.assertIsNone(context.prompt_context(root, event))
                self.assertIsNone(context.prompt_context(root, dict(event, prompt="ok go")))
                lookup.assert_not_called()
                with patch.object(context.capture, "pending_count", return_value=1):
                    result = context.prompt_context(root, event)
                lookup.assert_called_once_with(root, event["prompt"], collect=[])
                self.assertIn("Pending private recovery notes exist for this project; run ai-kb resume.", result)
                self.assertNotIn("private buyer example", result)
                for count in (0, None):
                    with patch.object(context.capture, "pending_count", return_value=count):
                        result = context.prompt_context(root, event)
                        self.assertNotIn("Pending private recovery notes", result)
                    context.prompt_context(root, dict(event, prompt="buyer export dates " * 1000))
                    self.assertEqual(4000, len(lookup.call_args.args[1]))  # long prompts are searched, not skipped

    def test_stale_local_revision_is_incomplete_without_reading_stale_files(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            head = "a" * 40

            def absent_commit(command, **kwargs):
                if "fetch" in command:  # objects only: no branch, tag or FETCH_HEAD update
                    self.assertIn("--no-write-fetch-head", command)
                    self.assertEqual(command[-1], head)
                    return type("Result", (), {"returncode": 1})()
                self.assertIn("cat-file", command)
                self.assertIn(f"{head}^{{commit}}", command)
                self.assertEqual(kwargs["timeout"], 15)
                return type("Result", (), {"returncode": 1})()

            with patch.object(catalog, "identity", return_value=("popcrm-web", "app")), \
                    patch.object(context, "official_head", return_value=(head, "app")), \
                    patch.object(context.subprocess, "run", side_effect=absent_commit), \
                    patch.object(catalog, "source_records") as source_records:
                result = context.resolve(root, "buyer export")
            self.assertEqual(result["status"], "incomplete")
            self.assertEqual(result["decisions"], [])
            self.assertIn("Fetch the repository", result["questions"][0])
            source_records.assert_not_called()

    def test_indirect_item_master_review(self):
        row = dict(RULE, scope="mg-ancestry", terms=["ancestry"], revision="a"*40,
                   link="https://example.invalid/authority")
        with patch.object(catalog, "identity", return_value=("designflow-item-master", "")), \
                patch.object(context, "official_head", return_value=("a"*40, "app")), \
                patch.object(context, "official", return_value=[row]), \
                patch.object(context, "company_root", return_value=Path.cwd()), \
                patch.object(reviewer.boundary, "scan_payload", return_value=True):
            packet = reviewer.prepare(Path.cwd(), "catalog desk codebook review")
            self.assertEqual(json.loads(packet)["decisions"][0]["scope"], "mg-ancestry")

    def test_independent_discovery(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "docs").mkdir()
            (root / "docs/knowledge-map.md").write_text("Author says every row is eligible")
            work = root / "review"
            (work / ".git/info").mkdir(parents=True)
            row = dict(RULE, revision="a"*40, link="https://example.invalid/authority")
            with patch.object(catalog, "identity", return_value=("popcrm-web", "")), \
                    patch.object(context, "official_head", return_value=("a"*40, "app")), \
                    patch.object(context, "official", return_value=[row]), \
                    patch.object(context, "company_root", return_value=root), \
                    patch.object(reviewer.boundary, "scan_payload", return_value=True):
                packet = reviewer.prepare(root, "check the buyer export")
                self.assertEqual(json.loads(packet)["decisions"][0]["excludes"], ["Other"])
                self.assertNotIn(b"Author says", packet)
                (root / "docs/knowledge-map.md").unlink()
                self.assertTrue(context.supported(root))
                self.assertEqual(reviewer.prepare(root, "check the buyer export"), packet)
                with patch.object(catalog, "identity", return_value=("other", "")):
                    self.assertFalse(context.supported(root))
                    self.assertIsNone(reviewer.prepare(root, "buyer"))
                reviewer.install(work, packet)
                self.assertTrue(reviewer.current(work, packet))
                with patch.object(context, "official_head", side_effect=PermissionError):
                    revoked = reviewer.prepare(root, "buyer")
                    self.assertIsNone(revoked)
                    self.assertFalse(reviewer.current(work, revoked))
                with patch.object(context, "official_head", return_value=("b"*40, "app")):
                    self.assertFalse(reviewer.current(work, reviewer.prepare(root, "buyer")))
                self.assertFalse(reviewer.current(work, packet+b" "))
                with patch.object(reviewer.boundary, "scan_payload", return_value=False):
                    self.assertIsNone(reviewer.prepare(root, "buyer"))
                    self.assertFalse(reviewer.current(work, packet))
                with patch.object(context, "official", side_effect=PermissionError):
                    self.assertIsNone(reviewer.prepare(root, "buyer"))
                with self.assertRaises(ValueError):
                    reviewer.install(work, packet)
                (work / ".ai-kb-review/evidence.txt").chmod(0o600)

    def test_final_reviewer_packet_budget_includes_application_revision(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            packet = {"status": "matched", "padding": ""}
            while len(json.dumps(packet, ensure_ascii=False, sort_keys=True).encode()) < 12250:
                packet["padding"] += "x"
            padding = packet["padding"]
            before = len(json.dumps(packet, ensure_ascii=False, sort_keys=True).encode())
            packet["application_revision"] = "a" * 40
            after = len(json.dumps(packet, ensure_ascii=False, sort_keys=True).encode())
            self.assertLess(before, 12288)
            self.assertGreater(after, 12288)
            with patch.object(catalog, "identity", return_value=("popcrm-web", "")), \
                    patch.object(context, "official_head", return_value=("a" * 40, "app")), \
                    patch.object(context, "official", return_value=[]), \
                    patch.object(context, "company_root", return_value=root), \
                    patch.object(reviewer.context.retrieve, "select", return_value={
                        "status": "matched", "padding": padding}), \
                    patch.object(reviewer.boundary, "scan_payload") as scan:
                self.assertIsNone(reviewer.prepare(root, "buyer"))
                scan.assert_not_called()

    def test_final_payload(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            receipt = root / "demo.receipt"
            source = root / "generated.xlsx"
            blob = receivers.workbook([("visible", [receivers.VALID])])
            source.write_bytes(blob)
            p = delivery.Payload(b"", (delivery.Attachment(source.name, blob),))
            suite = receivers.TestDelivery()
            suite.setUp()
            decision = suite.simulate(p, receivers.WORKBOOK)
            self.assertTrue(decision.allowed)
            with patch.object(stop, "location", return_value=receipt), \
                    patch.object(stop.capture, "current_revision", return_value="f"*40), \
                    patch.object(stop.time, "time", return_value=1001):
                stop.record(root, "task", "session", suite.guard, p, receivers.WORKBOOK,
                            receivers.BINDING, decision.receipt, [source])
                self.assertTrue(stop.matches(root, "task", "session", b"", guard=suite.guard))
                self.assertFalse(stop.matches(root, "task", "session", b"\n", guard=suite.guard))
                self.assertFalse(stop.matches(root, "other", "session", b"", guard=suite.guard))
                self.assertFalse(stop.matches(root, "task", "other", b"", guard=suite.guard))
                good = receipt.read_bytes()
                bad = json.loads(good)
                bad["evidence"]["files"] = {}
                receipt.write_text(json.dumps(bad))
                self.assertFalse(stop.matches(root, "task", "session", b"", guard=suite.guard))
                receipt.write_bytes(good)
                source.write_bytes(blob+b" ")
                self.assertFalse(stop.matches(root, "task", "session", b"", guard=suite.guard))

    def test_channel_access(self):
        suite = receivers.TestDelivery()
        suite.setUp()
        suite.test_channel_access_revocation_expiry_scope_and_revision()

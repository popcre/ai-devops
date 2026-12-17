import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from tools.repo_knowledge import catalog, context, delivery, reviewer, stop
from tools.repo_knowledge.tests import test_delivery as receivers
from tools.repo_knowledge.tests.test_catalog import RULE


class IndependentReview(unittest.TestCase):
    def test_independent_discovery(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "docs").mkdir()
            (root / "docs/knowledge-map.md").write_text("Author says every row is eligible")
            work = root / "review"
            (work / ".git/info").mkdir(parents=True)
            row = dict(RULE, revision="a"*40, link="https://example.invalid/authority")
            with patch.object(catalog, "identity", return_value=("popcrm-web", "")), \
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
                self.assertFalse(reviewer.current(work, packet+b" "))
                with patch.object(reviewer.boundary, "scan_payload", return_value=False):
                    self.assertIsNone(reviewer.prepare(root, "buyer"))
                    self.assertFalse(reviewer.current(work, packet))
                with patch.object(context, "official", side_effect=PermissionError):
                    self.assertIsNone(reviewer.prepare(root, "buyer"))
                with self.assertRaises(ValueError):
                    reviewer.install(work, packet)
                (work / ".ai-kb-review/evidence.txt").chmod(0o600)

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
                self.assertTrue(stop.matches(root, "task", "session", b""))
                self.assertFalse(stop.matches(root, "task", "session", b"\n"))
                self.assertFalse(stop.matches(root, "other", "session", b""))
                self.assertFalse(stop.matches(root, "task", "other", b""))
                good = receipt.read_bytes()
                bad = json.loads(good)
                bad["evidence"]["files"] = {}
                receipt.write_text(json.dumps(bad))
                self.assertFalse(stop.matches(root, "task", "session", b""))
                receipt.write_bytes(good)
                source.write_bytes(blob+b" ")
                self.assertFalse(stop.matches(root, "task", "session", b""))

    def test_channel_access(self):
        suite = receivers.TestDelivery()
        suite.setUp()
        suite.test_channel_access_revocation_expiry_scope_and_revision()

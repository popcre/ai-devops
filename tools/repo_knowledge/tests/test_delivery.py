"""Synthetic receivers exercise the final handoff without any sender."""

from contextlib import redirect_stdout
from dataclasses import replace
import io
import json
from pathlib import Path
import tempfile
import unittest
import xml.etree.ElementTree as ET
from xml.sax.saxutils import escape
from zipfile import ZipFile

from tools.repo_knowledge import delivery


DIRECT = delivery.Target("direct-message", "synthetic chat", "contact-123", "buyer operations")
WORKBOOK = delivery.Target("workbook", "synthetic spreadsheet route", "folder-123", "ColdLion operator")
IMPORT = delivery.Target("unattended-import", "synthetic import route", "machine-123", "import service")
DESTINATIONS = {target.identifier: target for target in (DIRECT, WORKBOOK, IMPORT)}
BINDING = delivery.ITEM_MASTER_BINDING
OPERATIONS = delivery.ITEM_MASTER_OPERATIONS
VALID = ("create", "CW001", "MG01-A", "missing child")
FORBIDDEN = ("create", "SP001", "MG01-J", "tabletop child")
INVENTORY = ("describe", "SP001", "MG01-J", "invalid existing row")


def workbook(sheets, *, formula=False):
    output = io.BytesIO()
    with ZipFile(output, "w") as archive:
        archive.writestr("[Content_Types].xml", "<Types/>")
        archive.writestr("_rels/.rels", "<Relationships/>")
        markers = "".join(f"<sheet id='{number}' state='{state}'/>"
                          for number, (state, rows) in enumerate(sheets, start=1))
        archive.writestr("xl/workbook.xml", "<workbook>" + markers + "</workbook>")
        for number, (_, rows) in enumerate(sheets, start=1):
            cells = []
            for row in rows:
                body = "".join("<c><is><t>" + escape(value) + "</t></is></c>" for value in row)
                if formula:
                    body += "<c><f>1+1</f></c>"
                cells.append("<row>" + body + "</row>")
            archive.writestr(f"xl/worksheets/sheet{number}.xml",
                             "<worksheet><sheetData>" + "".join(cells) + "</sheetData></worksheet>")
    return output.getvalue()


def synthetic_checker(payload, target):
    """Strict synthetic grammar over final content, with no author-label exemption."""
    operations = set()
    rows = []
    if payload.message:
        message = payload.message.decode("utf-8")
        if target.route == "unattended-import":
            decoded = json.loads(message)
            if not isinstance(decoded, list):
                return delivery.Assessment(False)
            rows.extend(tuple(row) for row in decoded)
        elif message != "See attached workbook":
            rows.extend(tuple(line.split("|")) for line in message.splitlines())
    for attachment in payload.attachments:
        # Read sheet XML regardless of visibility. The boundary scanner
        # independently rejects opaque parts and unsupported formulas.
        with ZipFile(io.BytesIO(attachment.data)) as archive:
            for name in archive.namelist():
                if name.startswith("xl/worksheets/") and name.endswith(".xml"):
                    page = ET.fromstring(archive.read(name))
                    for row in page.findall(".//row"):
                        rows.append(tuple(cell.findtext("is/t") for cell in row.findall("c")))
    for row in rows:
        if row == INVENTORY:
            continue
        if row != VALID:
            return delivery.Assessment(False)
        operations.add(row[0])
    return delivery.Assessment(bool(rows), frozenset(operations))


class TestDelivery(unittest.TestCase):
    def setUp(self):
        self.now = 1000
        self.grant_expiry = 1060
        self.active = True
        self.grant_id = "synthetic-access-1"
        self.granted = OPERATIONS
        self.force_target = None
        self.grant_age = 0
        self.checker = delivery.Checker(BINDING, OPERATIONS, synthetic_checker)
        self.guard = delivery.DeliveryGuard({BINDING.checker_id: self.checker},
                                            self.authorize, b"A" * 32,
                                            clock=lambda: self.now)

    def authorize(self, target):
        approved_target = DESTINATIONS.get(target.identifier)
        if not self.active or approved_target is None:
            return None
        return delivery.Grant(self.force_target or approved_target, BINDING,
                              self.grant_id, "synthetic-principal", self.granted,
                              self.now - self.grant_age, self.grant_expiry, True)

    def simulate(self, payload, target):
        # The author gives only final bytes. Receiver independently intercepts
        # the handoff and no result enters its simulated inbox without a receipt.
        decision = self.guard.preflight(payload, target, BINDING)
        if decision.allowed:
            return self.guard.verify(payload, target, BINDING, decision.receipt)
        return decision

    def test_skipped_author_check_on_message_and_unattended_import(self):
        for route, encode in (
            (DIRECT, lambda row: "|".join(row).encode()),
            (IMPORT, lambda row: json.dumps([row]).encode()),
        ):
            with self.subTest(route=route.route):
                self.assertTrue(self.simulate(delivery.Payload(encode(VALID)), route).allowed)
                bad = delivery.Payload(encode(FORBIDDEN), label="inventory")
                self.assertEqual(self.simulate(bad, route).reason, "content-or-operation-rejected")

    def test_hidden_rows_mixed_inventory_and_formula(self):
        good = delivery.Attachment("request.xlsx", workbook([("visible", [VALID])]))
        clean = delivery.Payload(b"See attached workbook", (good,), label="inventory")
        self.assertTrue(self.simulate(clean, WORKBOOK).allowed)
        mixed = workbook([("visible", [INVENTORY]), ("veryHidden", [FORBIDDEN])])
        with_hidden_action = replace(clean, attachments=(delivery.Attachment(good.filename, mixed),))
        self.assertEqual(self.simulate(with_hidden_action, WORKBOOK).reason, "content-or-operation-rejected")
        formula = replace(clean, attachments=(delivery.Attachment(
            good.filename, workbook([("hidden", [VALID])], formula=True)),))
        self.assertEqual(self.simulate(formula, WORKBOOK).reason, "attachment-boundary-rejected")
        self.assertEqual(self.simulate(clean, WORKBOOK).receipt.event()["intent"], "action")
        description = replace(clean, attachments=(delivery.Attachment(
            good.filename, workbook([("visible", [INVENTORY])])),))
        self.assertEqual(self.simulate(description, WORKBOOK).receipt.event()["intent"], "descriptive")

    def test_final_payload_binds_exact_combined_bytes_and_target(self):
        attachment = delivery.Attachment("request.xlsx", workbook([("visible", [VALID])]))
        payload = delivery.Payload(b"See attached workbook", (attachment,))
        result = self.guard.preflight(payload, WORKBOOK, BINDING)
        self.assertTrue(result.allowed, result.reason)
        receipt = result.receipt
        self.assertTrue(self.guard.verify(payload, WORKBOOK, BINDING, receipt).allowed)
        changes = [
            replace(payload, message=payload.message + b"\n"),
            replace(payload, attachments=(replace(attachment, filename="renamed.xlsx"),)),
            replace(payload, attachments=(replace(
                attachment, data=workbook([("visible", [VALID]), ("hidden", [FORBIDDEN])])),)),
        ]
        for mutated in changes:
            self.assertEqual(self.guard.verify(mutated, WORKBOOK, BINDING, receipt).reason, "artifact-mismatch")
        swapped = replace(WORKBOOK, channel="other route")
        self.assertEqual(self.guard.verify(payload, swapped, BINDING, receipt).reason, "destination-mismatch")
        forged = replace(receipt, expires_at=receipt.expires_at + 120)
        self.assertEqual(self.guard.verify(payload, WORKBOOK, BINDING, forged).reason, "receipt-invalid")
        self.assertEqual(self.guard.verify(payload, WORKBOOK, BINDING, None).reason, "receipt-required")
        serialized = repr(receipt)
        self.assertNotIn(WORKBOOK.identifier, serialized)
        self.assertNotIn("See attached workbook", serialized)
        self.assertNotIn(attachment.filename, serialized)

    def test_channel_access_revocation_expiry_scope_and_revision(self):
        payload = delivery.Payload("|".join(VALID).encode())
        receipt = self.guard.preflight(payload, DIRECT, BINDING).receipt
        self.assertIsNotNone(receipt)
        self.active = False
        self.assertEqual(self.guard.verify(payload, DIRECT, BINDING, receipt).reason, "authorization-unverified")
        self.active = True
        wrong_channel = replace(DIRECT, channel="unknown route")
        self.assertEqual(self.guard.preflight(payload, wrong_channel, BINDING).reason,
                         "authorization-unverified")
        wrong_recipient = replace(DIRECT, identifier="unknown recipient")
        self.assertEqual(self.guard.preflight(payload, wrong_recipient, BINDING).reason,
                         "authorization-unverified")
        self.force_target = replace(DIRECT, role="unverified role")
        self.assertFalse(self.guard.preflight(payload, DIRECT, BINDING).allowed)
        self.force_target = None
        self.grant_age = delivery.MAX_GRANT_AGE
        self.assertFalse(self.guard.preflight(payload, DIRECT, BINDING).allowed)
        self.grant_age = 0
        self.granted = frozenset({"assign"})
        self.assertFalse(self.guard.preflight(payload, DIRECT, BINDING).allowed)
        self.granted = OPERATIONS
        self.grant_id += "-new"
        self.assertEqual(self.guard.verify(payload, DIRECT, BINDING, receipt).reason, "grant-changed")
        self.now = self.grant_expiry
        self.assertEqual(self.guard.verify(payload, DIRECT, BINDING, receipt).reason, "receipt-expired")
        self.now = 1000
        stale = replace(BINDING, revision="0" * 40)
        self.assertEqual(self.guard.preflight(payload, DIRECT, stale).reason, "unknown-or-stale-checker")
        requested = replace(payload, requested_operation="delete")
        self.assertEqual(self.guard.preflight(requested, DIRECT, BINDING).reason, "content-or-operation-rejected")

    def test_scanner_outage_and_unknown_registry_fail_closed(self):
        def unavailable(*args):
            raise RuntimeError("unavailable diagnostic contains private input")

        payload = delivery.Payload("|".join(VALID).encode())
        guard = delivery.DeliveryGuard({BINDING.checker_id: self.checker}, self.authorize, b"A" * 32,
                                       scanner=unavailable, clock=lambda: self.now)
        self.assertEqual(guard.preflight(payload, DIRECT, BINDING).reason, "boundary-unavailable")
        unknown = replace(BINDING, checker_id="arbitrary:executable")
        self.assertEqual(guard.preflight(payload, DIRECT, unknown).reason, "unknown-or-stale-checker")

    def test_cli_emits_receipt_only_with_injected_guard(self):
        with tempfile.TemporaryDirectory() as directory:
            message = Path(directory) / "message.txt"
            message.write_bytes("|".join(VALID).encode())
            args = ["--message", str(message), "--route", DIRECT.route, "--channel", DIRECT.channel,
                    "--target", DIRECT.identifier, "--role", DIRECT.role, "--checker", BINDING.checker_id,
                    "--revision", BINDING.revision, "--schema", str(BINDING.schema)]
            output = io.StringIO()
            with redirect_stdout(output):
                self.assertEqual(delivery.main(args), 1)
            self.assertNotIn(str(message), output.getvalue())
            output = io.StringIO()
            with redirect_stdout(output):
                self.assertEqual(delivery.main(args, guard=self.guard), 0)
            document = json.loads(output.getvalue())
            receipt_path = Path(directory) / "receipt.json"
            receipt_path.write_text(json.dumps(document["receipt"]), encoding="utf-8")
            output = io.StringIO()
            with redirect_stdout(output):
                self.assertEqual(delivery.main(args + ["--receipt", str(receipt_path)], guard=self.guard), 0)
            self.assertNotIn(DIRECT.identifier, output.getvalue())


if __name__ == "__main__":
    unittest.main()

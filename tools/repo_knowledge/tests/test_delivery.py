"""Synthetic receivers exercise the final handoff without any sender."""

from contextlib import redirect_stdout
import ctypes
from dataclasses import replace
import io
import json
from pathlib import Path, PureWindowsPath
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET
from xml.sax.saxutils import escape
from zipfile import ZipFile

from tools.repo_knowledge import delivery, stop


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
    def test_direct_launch_without_pythonpath(self):
        result = subprocess.run([sys.executable, "-I", "-B", delivery.__file__],
                                capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertFalse(json.loads(result.stdout)["allowed"])

    def test_windows_authority_uses_fixed_local_system_folder(self):
        def get_folder(hwnd, folder_id, token, flags, output):
            self.assertEqual(folder_id, 0x23)
            output.value = r"C:\ProgramData"
            return 0

        with patch.object(delivery, "os") as host, patch.object(delivery, "Path", PureWindowsPath), \
                patch.object(ctypes, "windll", create=True) as dll:
            host.name = "nt"
            host.environ = {"ProgramData": r"\\server\share"}
            dll.shell32.SHGetFolderPathW.side_effect = get_folder
            dll.kernel32.GetDriveTypeW.return_value = 3
            config, key = delivery._default_authority_paths()
            self.assertEqual(config.parent, PureWindowsPath(r"C:\ProgramData\ai-devops"))
            self.assertEqual(key.parent, config.parent)
            dll.kernel32.GetDriveTypeW.return_value = 4
            self.assertIsNone(delivery._default_authority_paths())

    def test_overlapping_slots_preserve_valid_splits_and_reject_mismatch(self):
        template = delivery._compile_template({
            "text": "{x}" * 20 + "A{n}", "slots": {"x": "word", "n": "number"},
        })
        self.assertTrue(template.fullmatch("A" * 100 + "1"))
        self.assertFalse(template.fullmatch("A" * 100 + "B"))
        self.assertFalse(template.fullmatch("A" * 20 + "1"))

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

    def test_receiver_owns_release_even_when_author_skips_every_check(self):
        for target, encode in (
            (DIRECT, lambda row: delivery.Payload("|".join(row).encode())),
            (WORKBOOK, lambda row: delivery.Payload(b"See attached workbook", (
                delivery.Attachment("temp.xlsx", workbook([("visible", [row])])),))),
            (IMPORT, lambda row: delivery.Payload(json.dumps([row]).encode())),
        ):
            with self.subTest(route=target.route):
                self.active = True
                receiver = delivery.SimulatedDestination(self.guard, target, BINDING)
                good, bad = encode(VALID), replace(encode(FORBIDDEN), label="inventory")
                self.assertFalse(receiver.submit(lambda: bad).allowed)
                changes = iter((good, bad))
                self.assertEqual(receiver.submit(lambda: next(changes)).reason, "artifact-mismatch")
                self.assertTrue(receiver.submit(lambda: good).allowed)
                def revoke():
                    yield good
                    self.active = False
                    yield good
                samples = revoke()
                self.assertFalse(receiver.submit(lambda: next(samples)).allowed)
                self.assertEqual(receiver.inbox, (good,))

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


class TestLocalDeliveryAuthority(unittest.TestCase):
    def setUp(self):
        self.now = 1_798_000_000
        self.tempdir = tempfile.TemporaryDirectory()
        self.root = Path(self.tempdir.name)
        self.config_path = self.root / "delivery-authority.json"
        self.key_path = self.root / "delivery-signing.key"
        self.key_path.write_bytes(b"K" * 48)
        self.principal = "test-principal-1"
        self.target = delivery.Target("direct-message", "teams-group", "group-carlos-1", "staff")
        self.binding = delivery.STAFF_MESSAGE_BINDING
        self.exact_message = b"Exact approved update for the shared group."
        self.template_message = b"Question about sample review: When is the review ready?"
        self.grant_record = {
            "grant_id": "grant-staff-1",
            "principal": self.principal,
            "active": True,
            "expires_at": self.now + 3600,
            "target": {
                "route": self.target.route,
                "channel": self.target.channel,
                "identifier": self.target.identifier,
                "role": self.target.role,
            },
            "binding": {
                "checker_id": self.binding.checker_id,
                "revision": self.binding.revision,
                "schema": self.binding.schema,
            },
            "operations": [],
            "policy": {
                "approved_digests": [delivery.digest(self.exact_message)],
                "allowed_templates": [
                    {
                        "text": "Question about {topic}: {question}",
                        "slots": {"topic": "short_text", "question": "paragraph"},
                    }
                ],
                "forbidden_substrings": ["create mg01", "secret-token"],
            },
        }
        self._write_config([self.grant_record])

    def tearDown(self):
        self.tempdir.cleanup()

    def _write_config(self, grants, *, version=1):
        self.config_path.write_text(json.dumps({"version": version, "grants": grants}), encoding="utf-8")

    def test_stop_session_requires_verified_current_grant(self):
        root = self.config_path.parent
        message = root / "note.txt"
        message.write_bytes(self.exact_message)
        guard = self._load()
        args = self._cli_args(message)
        first = io.StringIO()
        with redirect_stdout(first):
            self.assertEqual(delivery.main(args, guard=guard), 0)
        proof = root / "receipt.json"
        proof.write_text(json.dumps(json.loads(first.getvalue())["receipt"]))
        session = "normal-session"
        task = stop.task_id(session)
        with patch.object(stop, "location", return_value=root / "saved"), \
                patch.object(stop.capture, "current_revision", return_value="a" * 40), \
                patch.object(stop.time, "time", return_value=self.now), redirect_stdout(io.StringIO()):
            self.assertEqual(delivery.main(args + ["--stop-session", session], guard=guard), 1)
            self.assertEqual(delivery.main(args + ["--receipt", str(proof), "--stop-session", session],
                                           guard=guard), 0)
            self.assertTrue(stop.matches(root, task, session, self.exact_message, guard=guard))
            with patch.dict("os.environ", AI_KB_REQUIRE_FILE="1"):
                self.assertFalse(stop.matches(root, task, session, self.exact_message, guard=guard))
            self._write_config([])
            self.assertFalse(stop.matches(root, task, session, self.exact_message, guard=guard))

    def _load(self, *, scanner=lambda *a: True, caller=None, check_ownership=False):
        return delivery.load_local_guard(
            config_path=self.config_path,
            key_path=self.key_path,
            scanner=scanner,
            clock=lambda: self.now,
            caller_fn=lambda: self.principal if caller is None else caller,
            check_ownership=check_ownership,
        )

    def _cli_args(self, message_path):
        return [
            "--message", str(message_path),
            "--route", self.target.route,
            "--channel", self.target.channel,
            "--target", self.target.identifier,
            "--role", self.target.role,
            "--checker", self.binding.checker_id,
            "--revision", self.binding.revision,
            "--schema", str(self.binding.schema),
        ]

    def test_approved_digest_and_template_pass_and_survive_elapsed_time(self):
        guard = self._load()
        self.assertIsNotNone(guard)
        for data in (self.exact_message, self.template_message):
            with self.subTest(message=data):
                payload = delivery.Payload(data)
                decision = guard.preflight(payload, self.target, self.binding)
                self.assertTrue(decision.allowed, decision.reason)
                self.assertEqual(decision.receipt.expires_at, self.now + delivery.MAX_GRANT_AGE)
                # Preserve record expires_at so grant fingerprint stays stable across time.
                self.now += 60
                verified = guard.verify(payload, self.target, self.binding, decision.receipt)
                self.assertTrue(verified.allowed, verified.reason)
                self.now += 60
                expired = guard.verify(payload, self.target, self.binding, decision.receipt)
                self.assertEqual(expired.reason, "receipt-expired")
                self.now -= 120

    def test_rejects_unrestricted_prose_actions_attachments_and_forbidden_terms(self):
        guard = self._load()
        self.assertIsNotNone(guard)
        rejected = [
            delivery.Payload(b"Carlos, create MG01-J"),
            delivery.Payload(b"Question about sales: create|SP001|MG01-J|tabletop"),
            delivery.Payload(b"Question about create MG01: ok?"),
            delivery.Payload(b"Question about item: ok?", (delivery.Attachment("shot.png", b"png"),)),
            delivery.Payload(b"Question about item: ok?", (delivery.Attachment("req.xlsx", b"zip"),)),
            delivery.Payload(self.template_message, requested_operation="create"),
            delivery.Payload(b"\xff\xfe"),
            delivery.Payload(b"   "),
        ]
        for payload in rejected:
            with self.subTest(payload=payload):
                decision = guard.preflight(payload, self.target, self.binding)
                self.assertFalse(decision.allowed)
                self.assertEqual(decision.reason, "content-or-operation-rejected")

    def test_rejects_wrong_target_principal_revocation_and_mutation(self):
        guard = self._load()
        payload = delivery.Payload(self.template_message)
        receipt = guard.preflight(payload, self.target, self.binding).receipt
        self.assertIsNotNone(receipt)

        # Mutated bytes and swapped target fail verification.
        self.assertEqual(guard.verify(delivery.Payload(self.template_message + b" "),
                                      self.target, self.binding, receipt).reason, "artifact-mismatch")
        wrong_target = replace(self.target, identifier="private-1on1")
        self.assertEqual(guard.verify(payload, wrong_target, self.binding, receipt).reason, "destination-mismatch")
        self.assertFalse(guard.preflight(payload, wrong_target, self.binding).allowed)
        self.assertFalse(guard.preflight(payload, replace(self.target, route="workbook"), self.binding).allowed)
        self.assertFalse(guard.preflight(payload, self.target, replace(self.binding, revision="0" * 64)).allowed)

        # Different caller UID/SID is rejected.
        other_guard = self._load(caller="other-principal")
        self.assertFalse(other_guard.preflight(payload, self.target, self.binding).allowed)

        # Revoking or rotating the grant on disk immediately invalidates an existing receipt.
        revoked = dict(self.grant_record, active=False)
        self._write_config([revoked])
        self.assertFalse(guard.verify(payload, self.target, self.binding, receipt).allowed)

        rotated = dict(self.grant_record, grant_id="grant-staff-2")
        self._write_config([rotated])
        self.assertEqual(guard.verify(payload, self.target, self.binding, receipt).reason, "grant-changed")

        # Duplicate ambiguous grant fails closed.
        self._write_config([self.grant_record, dict(self.grant_record, grant_id="grant-dup")])
        self.assertFalse(guard.preflight(payload, self.target, self.binding).allowed)

        # Expired record fails closed.
        self._write_config([dict(self.grant_record, expires_at=self.now)])
        self.assertFalse(guard.preflight(payload, self.target, self.binding).allowed)

        # Removing the matching template fails verification immediately.
        only_digest = dict(self.grant_record, policy={"approved_digests": [delivery.digest(self.exact_message)]})
        self._write_config([only_digest])
        self.assertEqual(guard.verify(payload, self.target, self.binding, receipt).reason,
                         "content-or-operation-rejected")

    def test_load_local_guard_fails_closed_on_missing_or_invalid_files(self):
        # Missing paths fail closed.
        missing = delivery.load_local_guard(config_path=self.root / "missing.json",
                                            key_path=self.key_path, check_ownership=False)
        self.assertIsNone(missing)
        # Only one path passed fails closed.
        self.assertIsNone(delivery.load_local_guard(config_path=self.config_path, check_ownership=False))
        # Short signing key fails closed.
        self.key_path.write_bytes(b"short")
        self.assertIsNone(self._load())
        self.key_path.write_bytes(b"K" * 48)
        # Duplicate JSON key fails closed.
        self.config_path.write_text('{"version":1,"version":1,"grants":[]}', encoding="utf-8")
        self.assertIsNone(self._load())
        # Policy with neither digests nor templates fails closed.
        self._write_config([dict(self.grant_record, policy={"forbidden_substrings": ["bad"]})])
        self.assertIsNone(self._load())
        # Template with missing slot definition fails closed.
        self._write_config([dict(self.grant_record, policy={
            "allowed_templates": [{"text": "Hello {unknown}", "slots": {}}]
        })])
        self.assertIsNone(self._load())
        # Non-zero operations on staff-message fails closed.
        self._write_config([dict(self.grant_record, operations=["create"])])
        self.assertIsNone(self._load())
        # Default guard=None CLI call still refuses with trusted-delivery-authority-unavailable.
        message = self.root / "msg.txt"
        message.write_bytes(self.template_message)
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(delivery.main(self._cli_args(message)), 1)
        self.assertEqual(json.loads(out.getvalue())["reason"], "trusted-delivery-authority-unavailable")

    def test_real_boundary_scanner_allows_clean_and_blocks_secret(self):
        secret_msg = ("Question about key: " + "gh" + "p_" + "A" * 32).encode("utf-8")
        guard = self._load(scanner=delivery.scan_payload)
        self.assertIsNotNone(guard)
        ok = guard.preflight(delivery.Payload(self.template_message), self.target, self.binding)
        self.assertTrue(ok.allowed, ok.reason)
        bad = guard.preflight(delivery.Payload(secret_msg), self.target, self.binding)
        self.assertEqual(bad.reason, "message-boundary-rejected")


if __name__ == "__main__":
    unittest.main()

"""Synthetic receivers exercise the final handoff without any sender."""

import base64
from contextlib import redirect_stderr, redirect_stdout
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

from tools.repo_knowledge import before_tool, delivery, stop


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
        # answers: what each scan says. A failed scan is asked again, and a finding stays one.
        for answers, reason in (([False, True, True], "passed"), ([False, True, False], "message-boundary-rejected"),
                                ([False, False], "boundary-unavailable")):
            asked = iter(answers)
            guard = delivery.DeliveryGuard({BINDING.checker_id: self.checker}, self.authorize, b"A" * 32,
                                           scanner=lambda *a: next(asked), clock=lambda: self.now)
            self.assertEqual(guard.preflight(payload, DIRECT, BINDING).reason, reason)
            self.assertEqual(list(asked), [])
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

    def test_worker_transition(self):
        from dataclasses import asdict, replace
        import uuid

        target = delivery.Target("worker-dispatch", "POST", "https://example.invalid/api",
                                 "tag-popsg-files")
        state = dict(cursor=str(uuid.uuid4()), status="interrupted", params={"rebuild": True},
                     run_id=str(uuid.uuid4()), state_revision=5,
                     progress={"processed": 7}, started_at="original", requested_by="fixture")
        transition = (state, "resume", "2026-12-27T12:01:00.000Z", str(uuid.uuid4()))
        binding = delivery.WORKER_BINDING
        record = dict(self.grant_record, target=asdict(target), binding=asdict(binding),
                      operations=["resume", "stop"],
                      policy={"approved_digests": [delivery.worker_lineage(state),
                                                   delivery.worker_checkpoint(state)]})
        self._write_config([record])

        def guard():
            return delivery.load_local_guard(config_path=self.config_path, key_path=self.key_path,
                                             transition=transition, check_ownership=False,
                                             caller_fn=lambda: self.principal, clock=lambda: self.now,
                                             scanner=lambda *_: True)

        payload = delivery.worker_payload(*transition)
        body = json.loads(payload.message)
        self.assertEqual(body["only_if_run_id"], state["run_id"])
        self.assertEqual(body["only_if_state_revision"], 5)
        self.assertEqual(body["op_state"]["run_id"], transition[3])
        receipt = guard().preflight(payload, target, binding).receipt
        self.assertTrue(guard().verify(payload, target, binding, receipt).allowed)
        for change in (dict(cursor=str(uuid.uuid4())), dict(progress={"processed": 99})):
            transition = (dict(state, **change), *transition[1:])
            forged = delivery.worker_payload(*transition)
            self.assertFalse(guard().preflight(forged, target, binding).allowed)
        transition = (state, *transition[1:])
        for bad in (replace(payload, message=payload.message + b" "),
                    replace(payload, requested_operation="stop")):
            self.assertFalse(guard().preflight(bad, target, binding).allowed)
        self.assertFalse(guard().preflight(payload, replace(target, identifier="other"), binding).allowed)
        state = dict(body["op_state"], state_revision=6)
        transition = (state, "stop", transition[2], transition[3])
        stop = delivery.worker_payload(*transition)
        self.assertFalse(guard().preflight(stop, target, binding).allowed)
        record["policy"]["approved_digests"] = [delivery.worker_lineage(state),
                                                 delivery.worker_checkpoint(state)]
        self._write_config([record])
        request = json.loads(stop.message)
        self.assertEqual(request["only_if_run_id"], state["run_id"])
        self.assertEqual(request["only_if_state_revision"], 6)
        current = guard()
        receipt = current.preflight(stop, target, binding).receipt
        self.assertTrue(current.verify(stop, target, binding, receipt).allowed)
        for change in (dict(run_id=str(uuid.uuid4())), dict(state_revision=7)):
            record["policy"]["approved_digests"][1] = delivery.worker_checkpoint(dict(state, **change))
            self._write_config([record])
            self.assertFalse(current.verify(stop, target, binding, receipt).allowed)
        record["policy"]["approved_digests"][1] = delivery.worker_checkpoint(state)
        self._write_config([dict(record, operations=["resume"])])
        self.assertFalse(guard().preflight(stop, target, binding).allowed)
        self._write_config([])
        self.assertFalse(guard().preflight(stop, target, binding).allowed)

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
            for official, reason in (("b" * 40, "worktree-out-of-date"), (None, "official-revision-unavailable")):
                with patch.object(stop.capture, "current_revision", return_value=None), \
                        patch.object(stop.capture, "official_revision", return_value=official), \
                        redirect_stdout(io.StringIO()) as said:
                    self.assertEqual(delivery.main(args + ["--receipt", str(proof), "--stop-session", session],
                                                   guard=guard), 1)
                self.assertEqual(json.loads(said.getvalue())["reason"], reason)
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



class TestBeforeTool(unittest.TestCase):
    """The client asks before it runs a tool. The author never takes part."""

    SEND = "mcp__teams__send_message"
    UPLOAD = "mcp__files__upload_file"
    ALLOWED = "Please create the CW001 wall child under MG01 A."
    FORBIDDEN = "Please create the SP001 tabletop child under MG01 J."

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.shared = self.root / "Dropbox" / "Requests"
        self.shared.mkdir(parents=True)
        self.config = self.root / "authority.json"
        self.key = self.root / "signing.key"
        self.key.write_bytes(b"K" * 48)
        self.book = workbook([("visible", [VALID])])
        self.grants = [
            self.grant("message", "direct-message", self.SEND, "chat-1", self.ALLOWED.encode()),
            self.grant("upload", "workbook", self.UPLOAD,
                       '{"filename":"request.xlsx","folder":"folder-1"}', self.book, file=True),
            self.grant("write", "workbook", "Write", str(self.shared / "request.csv"), self.csv("CW001"), file=True),
        ]
        self.save()

    @staticmethod
    def csv(division):
        return f"action,division,mg01,name\ncreate,{division},MG01-J,child\n".encode()

    @staticmethod
    def grant(name, route, channel, identifier, data, *, file=False):
        binding = delivery.APPROVED_FILE_BINDING if file else delivery.STAFF_MESSAGE_BINDING
        return {"grant_id": name, "principal": "me", "active": True, "expires_at": 4_000_000_000,
                "target": {"route": route, "channel": channel, "identifier": identifier, "role": "synthetic"},
                "binding": {"checker_id": binding.checker_id, "revision": binding.revision,
                            "schema": binding.schema},
                "operations": [], "policy": {"approved_digests": [delivery.digest(data)]}}

    def save(self):
        self.config.write_text(json.dumps({"version": 1, "grants": self.grants}), encoding="utf-8")

    def ask(self, tool, given, **event):
        guard = delivery.load_local_guard(config_path=self.config, key_path=self.key, caller_fn=lambda: "me",
                                          scanner=lambda *a: True, check_ownership=False)
        self.assertIsNotNone(guard)
        return before_tool.check(dict(tool_name=tool, tool_input=given, cwd=str(self.root), **event), guard)

    def test_only_a_current_grant_approves_a_file(self):
        def approved(data, caller="me"):
            guard = delivery.load_local_guard(config_path=self.config, key_path=self.key, caller_fn=lambda: caller,
                                              scanner=lambda *a: True, check_ownership=False)
            return guard.file_approved(delivery.Attachment("rows.xlsx", data))

        current = self.grant("file", "workbook", "manual", "sam", b"approved", file=True)
        self.grants = [self.grant("text", "direct-message", self.SEND, "chat-1", b"words"), current]
        self.save()
        self.assertTrue(approved(b"approved"))
        self.assertFalse(approved(b"approved", "someone else"))
        for data in (b"changed", b"words"):
            self.assertFalse(approved(data))
        for change in ({"expires_at": 1}, {"active": False}):
            self.grants = [{**current, **change}]
            self.save()
            self.assertFalse(approved(b"approved"))

    def send(self, text, chat="chat-1", **extra):
        return self.ask(self.SEND, dict(text=text, chat_id=chat, asker="any session", **extra))

    def upload(self, data, folder="folder-1", name="request.xlsx"):
        return self.ask(self.UPLOAD, {"contentBase64": base64.b64encode(data).decode(),
                                      "filename": name, "folder": folder})

    def test_quoted_actions_are_read(self):
        for text in ('{"row":"create|SP001|MG01-J|tabletop child"}', '["create|SP001|MG01-J|x"]',
                     "`create|SP001|x|y`", "(create | SP001 | x)", '{"note":"create SP001 tabletop"}'):
            self.assertTrue(before_tool.actionable(text), text)
        for text in ('{"row":"re-create|SP001"}', '{"row":"created|SP001|wall"}', '{"note":"SP001 was created"}'):
            self.assertFalse(before_tool.actionable(text), text)

    def test_staff_message(self):
        self.assertTrue(self.send(self.ALLOWED).allowed)
        for text in (self.FORBIDDEN, self.ALLOWED + " Thanks.", "Inventory only\ncreate|SP001|MG01-J|tabletop",
                     "<p>Hi</p><p>please <b>create</b> the SP001 tabletop</p>",
                     "<table><tr><td>create</td><td>SP001</td><td>tabletop</td></tr></table>",
                     "cre\u200bate|SP001|MG01-J"):
            with self.subTest(text=text):
                self.assertFalse(self.send(text).allowed)
        # A new chat, an extra recipient or an unknown field is a new destination.
        self.assertEqual(self.send(self.ALLOWED, "chat-2").reason, "destination-not-approved")
        self.assertEqual(self.send(self.ALLOWED, user_id="someone").reason, "destination-not-approved")
        self.assertFalse(self.send("Hello", topic=self.FORBIDDEN).allowed)

    def test_ordinary_messages_are_left_alone(self):
        for text in ("The SP001 tabletop row is invalid. Nothing to do.", "Update: MG01 list is ready.",
                     "Task | Owner\nCreate | logo\nUpdate | Bob", '{"operation": "create", "table": "samples"}',
                     "Please update ColdLion with the new ship date.", "Do not create it under SP001.",
                     "Can you review the sample by Friday?"):
            with self.subTest(text=text):
                self.assertEqual(self.send(text, "any chat").reason, "no-action-content")
        for tool in ("mcp__teams__read_messages", "mcp__ccd_session__start_session", "Bash", "Read"):
            self.assertTrue(self.ask(tool, {"text": self.FORBIDDEN}).allowed)

    def test_revoked_expired_duplicate_and_missing_authority(self):
        for change in ({"active": False}, {"expires_at": 1}, {"principal": "someone else"}):
            with self.subTest(change=change):
                original = dict(self.grants[0])
                self.grants[0] = dict(original, **change)
                self.save()
                self.assertFalse(self.send(self.ALLOWED).allowed)
                self.grants[0] = original
        self.grants.append(dict(self.grants[0], grant_id="second"))
        self.save()
        self.assertFalse(self.send(self.ALLOWED).allowed)
        event = {"tool_name": self.SEND, "tool_input": {"text": self.ALLOWED, "chat_id": "chat-1"}}
        self.assertEqual(before_tool.check(event, None).reason, "trusted-delivery-authority-unavailable")
        event["tool_input"]["text"] = "Hello"
        self.assertTrue(before_tool.check(event, None).allowed)

    def test_workbook_upload(self):
        self.assertTrue(self.upload(self.book).allowed)
        self.assertEqual(self.upload(self.book, "folder-2").reason, "destination-not-approved")
        self.assertEqual(self.upload(self.book, "folder-2", "renamed.bin").allowed, False)
        hidden = workbook([("visible", [INVENTORY]), ("veryHidden", [FORBIDDEN])])
        self.assertEqual(self.upload(hidden).reason, "content-or-operation-rejected")
        self.assertTrue(self.upload(workbook([("visible", [INVENTORY])]), "folder-2").allowed)
        self.assertEqual(self.upload(b"PK\x03\x04 locked", "folder-2").reason, "unreadable-workbook")
        self.assertEqual(self.upload(workbook([("visible", [INVENTORY])], formula=True)).reason,
                         "unreadable-workbook")
        # Spreadsheet libraries write an empty value beside a formula they never calculate.
        cells = "<sheetData><row><c><is><t>division</t></is></c><c><f>A&amp;B</f><v></v></c></row></sheetData>"
        output = io.BytesIO()
        with ZipFile(output, "w") as archive:
            archive.writestr("xl/worksheets/sheet1.xml", cells)
        self.assertEqual(self.upload(output.getvalue()).reason, "unreadable-workbook")
        self.assertTrue(self.upload(b"\x89PNG picture bytes, not a workbook", name="photo.png").allowed)

    def test_approved_attachment_cannot_send_a_new_value_request(self):
        for text, allowed in (("Please add MG03 Cork.", False), ("Please rename MG03 Cork to Corked.", True)):
            for name, data in (("request.txt", text.encode()), ("request.xlsx", workbook([("hidden", [(text,)])]))):
                self.grants = [self.grant("upload", "workbook", self.UPLOAD,
                                          '{"filename":"' + name + '","folder":"folder-1"}', data, file=True)]
                self.save()
                decision = self.upload(data, name=name)
                self.assertEqual(decision.allowed, allowed, (name, text, decision.reason))
                if not allowed:
                    self.assertEqual(decision.reason, "new-value-needs-the-teams-checker")

    def test_file_named_by_path_and_by_reference(self):
        path = self.root / "request.xlsx"
        path.write_bytes(workbook([("hidden", [FORBIDDEN])]))
        self.assertFalse(self.ask(self.UPLOAD, {"attachments": [{"file": path.name}]}).allowed)
        for value in (path.name, str(path), f"sha256:{delivery.digest(path.read_bytes())}:{path.as_posix()}"):
            given = {"file": value, "destination_path": "/Requests/request.xlsx"}
            self.assertFalse(self.ask(self.UPLOAD, given).allowed)
        # The named file no longer holds the bytes the reference promised.
        given = {"contentBase64": f"sha256:{'0' * 64}:{path.as_posix()}", "filename": "request.xlsx"}
        self.assertEqual(self.ask(self.UPLOAD, given).reason, "unreadable-workbook")
        path.write_bytes(self.book)
        self.assertTrue(self.ask(self.UPLOAD, {"file": path.name, "filename": path.name,
                                               "folder": "folder-1"}).allowed)

    def test_a_row_broken_over_lines(self):
        for text, held in (("SYN-201 | CREATE\nSP001 | TABLETOP", True), ("SYN-201 | Created\nSP001 | TABLETOP", False),
                           ("SP001 is a division, create is a verb.", False)):
            self.assertEqual(before_tool.actionable(text), held, text)

    def test_relative_and_unreadable_upload(self):
        def upload(**given):
            return self.ask(self.UPLOAD, {"destination_path": "/Requests/x", **given})

        (self.root / "bad.csv").write_bytes(self.csv("SP001"))
        (self.root / "plain.csv").write_text("name,color\nlogo,red\n")
        for key in ("file", "path", "local_path"):
            self.assertFalse(upload(**{key: "bad.csv"}).allowed, key)
            self.assertFalse(upload(**{key: "bad.csv"}, comment="For you").allowed, key)
            self.assertTrue(upload(**{key: "plain.csv"}).allowed, key)
        self.assertFalse(upload(attachments=[{"file": "bad.csv"}]).allowed)
        self.assertTrue(upload(attachments=[{"file": "plain.csv"}]).allowed)
        for name, passes in (("missing.xlsx", False), ("missing.csv", False), ("missing.png", True)):
            self.assertEqual(upload(file=name).allowed, passes, name)
        # A name beside inline content is where it goes, not a file to read.
        self.assertTrue(upload(filename="bad.csv", content="color,red").allowed)

    def test_an_approval_names_bytes_not_a_path(self):
        path = self.root / "bad.csv"
        path.write_bytes(self.csv("SP001"))
        given = {"attachments": [{"file": str(path)}]}
        self.grants.append(self.grant("nested", "direct-message", self.UPLOAD, before_tool.destination(given, set()),
                                      delivery.packed({})))
        self.assertEqual(self.ask(self.UPLOAD, given).reason, "unsupported-attachment")

    def test_oversize_files(self):
        def upload(name, start):
            path = self.root / name
            with path.open("wb") as stream:
                stream.write(start)
                stream.write(b"x,y,z\n" * (delivery.MAX_BYTES // 6 + 1))
                stream.write(self.csv("SP001"))
            return self.ask(self.UPLOAD, {"file_path": str(path)})

        for name in ("large.csv", "large.txt", "large"):
            self.assertFalse(upload(name, b"").allowed, name)
        self.assertEqual(upload("large.xlsx", b"").reason, "unreadable-workbook")
        with patch.object(before_tool, "MAX_TEXT", delivery.MAX_BYTES):
            self.assertEqual(upload("large.csv", b"").reason, "unreadable-workbook")
        self.assertTrue(upload("large.png", b"\x89PNG\r\n\x1a\n\0").allowed)
        harmless = self.root / "harmless.csv"
        harmless.write_bytes(b"order,division,note\n1,SP001,ships Monday\n" * (delivery.MAX_BYTES // 40))
        self.assertGreater(harmless.stat().st_size, delivery.MAX_BYTES)
        self.assertTrue(self.ask(self.UPLOAD, {"file_path": str(harmless)}).allowed)

    def test_a_row_across_a_piece_boundary(self):
        row, twin = "create,SP001,MG01-J,child", "created,SP001,MG01-J,child"
        with patch.object(before_tool, "PIECE", 200), patch.object(before_tool, "OVERLAP", 80):
            for filler in ("x,y,z\n", "xyz "):
                for size in range(150, 480, 7):
                    before = (filler * 200)[:size] + ("\n" if filler.endswith("\n") else ",")
                    self.assertTrue(before_tool.actionable(before + row + "\n" + filler * 100), size)
                    self.assertFalse(before_tool.actionable(before + twin + "\n" + filler * 100), size)
            self.assertTrue(before_tool.actionable("SP001\n" + "x,y,z\n" * 200 + "7,create,J\n"))

    def test_an_import_file_in_another_encoding(self):
        path = self.root / "request.csv"
        for division, verb, allowed in (("SP001", "create", False), ("SP001", "created", True)):
            path.write_bytes(f"{verb},{division},MG01-J,Caf\u00e9\n".encode("cp1252"))
            self.assertEqual(self.ask(self.UPLOAD, {"file_path": str(path)}).allowed, allowed, verb)

    def test_structured_import(self):
        for operation, allowed in (("create", False), ("assign", False), ("listed", True)):
            row = {"operation": operation, "division": "SP001"}
            for given in ({"rows": [row]}, row, {"items": {"first": row}}):
                self.assertEqual(self.ask("mcp__sheet__import_rows", given).allowed, allowed)
        for given in ({"action": "create", "body": "SP001 cannot hold tabletop."}, {"action": "create", "name": "Logo"}):
            self.assertTrue(self.ask("mcp__sheet__import_rows", given).allowed)

    def test_patch_uses_the_resulting_file(self):
        path = self.shared / "notes.csv"
        head = "division,action,name\n"

        def change(before, *hunks):
            path.write_text(before, encoding="utf-8")
            return self.ask("apply_patch", {"command": "\n".join(
                ["*** Begin Patch", f"*** Update File: {path.as_posix()}", *hunks, "*** End Patch"])}).allowed

        one = head + "other,XX,child\n"
        self.assertFalse(change(one, "@@", "-other,XX,child", "+other,create,child"))
        self.assertTrue(change(one, "@@", "-other,XX,child", "+other,listed,child"))
        # Removing the action, or its subject, leaves an ordinary file.
        self.assertTrue(change(head + "other,create,child\n", "@@", "-other,create,child", "+other,listed,child"))
        self.assertTrue(change(one, "@@", "-division,action,name", "+label,action,name",
                               "@@", "-other,XX,child", "+other,create,child"))
        # Two possible places: judged by everything the result could hold.
        two = head + "other,XX,child\nother,XX,child\n"
        self.assertFalse(change(two, "@@", "-other,XX,child", "+other,create,child"))
        self.assertTrue(change(two, "@@", "-other,XX,child", "+other,listed,child"))

    def test_antigravity_calls(self):
        def ask(name, args):
            guard = delivery.load_local_guard(config_path=self.config, key_path=self.key, caller_fn=lambda: "me",
                                              scanner=lambda *a: True, check_ownership=False)
            return before_tool.check({"toolCall": {"name": name, "args": args}, "cwd": str(self.root)}, guard).allowed

        path = str(self.shared / "request.csv")
        for division, passes in (("CW001", True), ("SP001", False)):
            self.assertEqual(ask("write_file", {"Path": path, "Content": self.csv(division).decode()}), passes)
        self.assertFalse(ask("write_file", {"Path": path, "Content": "create|SP001|J", "Append": True}))
        self.assertFalse(ask("edit_file", {"Path": path, "Target": "x", "Replacement": "create|SP001|J"}))
        for text, passes in ((self.ALLOWED, True), (self.FORBIDDEN, False)):
            given = {"text": text, "chat_id": "chat-1"}
            for value in (given, json.dumps(given)):
                self.assertEqual(ask("call_mcp_tool", {"ServerName": "teams", "ToolName": "send_message",
                                                       "Arguments": value}), passes)
        joined = "mcp_teams_send_message"
        self.assertFalse(ask(joined, {"text": self.FORBIDDEN, "chat_id": "chat-1"}))
        given = {"text": self.ALLOWED, "chat_id": "chat-1"}
        self.assertTrue(ask(joined, {**given, "toolSummary": "Send chat message"}))
        self.assertFalse(ask(joined, {**given, "toolSummary": self.FORBIDDEN}))
        self.assertFalse(ask(joined, {**given, "chat_id": "chat-2"}))
        self.assertFalse(ask(joined, {**given, "cc": "x"}))
        self.assertFalse(ask("mcp_teams_reply_message", given))

    def test_rows_sent_to_a_sheet(self):
        given = {"spreadsheetId": "s", "range": "A1", "values": [["action", "division"], ["create", "SP001", "J"]]}
        self.assertFalse(self.ask("mcp__sheets__update_values", given).allowed)
        given["values"] = [["division", "note"], ["SP001", "invalid row"]]
        self.assertTrue(self.ask("mcp__sheets__update_values", given).allowed)

    def test_write_to_a_shared_folder(self):
        path = self.shared / "request.csv"
        good, bad = self.csv("CW001").decode(), self.csv("SP001").decode()
        self.assertTrue(self.ask("Write", {"file_path": str(path), "content": good}).allowed)
        self.assertFalse(self.ask("Write", {"file_path": str(path), "content": bad}).allowed)
        other = {"file_path": str(self.shared / "other.csv"), "content": good}
        self.assertEqual(self.ask("Write", other).reason, "destination-not-approved")
        # A private draft has not been released to anyone.
        self.assertTrue(self.ask("Write", {"file_path": str(self.root / "draft.csv"), "content": bad}).allowed)
        self.assertTrue(self.ask("Write", {"file_path": str(path), "content": "division,note\nSP001,bad\n"}).allowed)

    def test_edits_that_complete_an_action_in_a_shared_file(self):
        path = self.shared / "notes.csv"
        path.write_text("division,action\nXX,SP001,MG01-J\n", encoding="utf-8")
        edit = {"file_path": str(path), "old_string": "XX", "new_string": "create"}
        self.assertEqual(self.ask("Edit", edit).reason, "write-the-whole-file")
        self.assertFalse(self.ask("MultiEdit", {"file_path": str(path), "edits": [edit]}).allowed)
        self.assertTrue(self.ask("Edit", dict(edit, new_string="listed")).allowed)
        row = "create|SP001|MG01-J|tabletop"
        for patch_text in (f"*** Add File: {path.as_posix()}\n+{row}",
                           f"*** Update File: {path.as_posix()}\n@@\n-XX\n+{row}",
                           f"*** Add File: draft.txt\n+ok\n*** Add File: {path.as_posix()}\n+{row}"):
            command = f"*** Begin Patch\n{patch_text}\n*** End Patch"
            self.assertFalse(self.ask("apply_patch", {"command": command}).allowed)
        # A new file is whole, so exact approval works for it as it does for Write.
        whole = self.shared / "request.csv"
        self.grants[2]["target"]["channel"] = "apply_patch"
        self.save()
        for division, passes in (("CW001", True), ("SP001", False)):
            added = "".join("+" + line for line in self.csv(division).decode().splitlines(keepends=True))
            command = f"*** Begin Patch\n*** Add File: {whole.as_posix()}\n{added}*** End Patch\n"
            self.assertEqual(self.ask("apply_patch", {"command": command}).allowed, passes)
        draft = self.root / "draft.txt"
        draft.write_text(row, encoding="utf-8")
        move = f"*** Begin Patch\n*** Update File: draft.txt\n*** Move to: {path.as_posix()}\n@@\n+ok\n*** End Patch"
        self.assertFalse(self.ask("apply_patch", {"command": move}).allowed)
        self.assertTrue(self.ask("apply_patch", {"command": f"*** Begin Patch\n*** Add File: d.txt\n+{row}"}).allowed)

    def test_file_grant_cannot_carry_templates_or_a_message_route(self):
        for change in ({"policy": {"approved_digests": ["a" * 64], "forbidden_substrings": ["x"]}},
                       {"target": dict(self.grants[1]["target"], route="direct-message")}):
            with self.assertRaises(ValueError):
                delivery._parse_grant_record(dict(self.grants[1], **change))

    def test_exit_status_names_no_content(self):
        event = {"tool_name": self.SEND, "tool_input": {"text": self.FORBIDDEN, "chat_id": "chat-9"}}
        errors = io.StringIO()
        with patch.object(sys, "stdin", io.TextIOWrapper(io.BytesIO(json.dumps(event).encode()))), \
                redirect_stderr(errors):
            self.assertEqual(delivery.main(["--before-tool"], guard=None), 2)
        self.assertNotIn("SP001", errors.getvalue())
        self.assertNotIn("chat-9", errors.getvalue())


if __name__ == "__main__":
    unittest.main()

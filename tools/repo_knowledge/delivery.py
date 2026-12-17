"""Exact-byte delivery preflight for caller-owned, simulated destinations."""

from __future__ import annotations

import argparse
from dataclasses import asdict, dataclass
import hashlib
import hmac
import json
from pathlib import Path
import re
import sys
import time
from types import MappingProxyType
from typing import Callable, Mapping

if __package__:
    from .boundary import MAX_BYTES, read_file, scan_payload
else:
    from boundary import MAX_BYTES, read_file, scan_payload


MAX_GRANT_AGE = 120
MAX_ATTACHMENTS = 8
ROUTES = {"direct-message", "workbook", "unattended-import"}
ITEM_MASTER_CHECKER = "popcre/designflow-item-master:merch-group-workbook"
ITEM_MASTER_REVISION = "12c9335a738c4e8e674bd6711bfa0dd05d4cc82d"
ITEM_MASTER_SCHEMA = 1
ITEM_MASTER_OPERATIONS = frozenset({"assign", "create"})
HEX_DIGEST = re.compile(r"[0-9a-f]{64}")


def packed(value: object) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":")).encode("ascii")


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


@dataclass(frozen=True)
class Attachment:
    filename: str
    data: bytes


@dataclass(frozen=True)
class Payload:
    message: bytes
    attachments: tuple[Attachment, ...] = ()
    label: str = ""
    requested_operation: str | None = None

    def fingerprint(self) -> str:
        return digest(packed({
            "message": digest(self.message),
            "attachments": [(item.filename, digest(item.data)) for item in self.attachments],
            "label": self.label,
            "requested_operation": self.requested_operation,
        }))


@dataclass(frozen=True)
class Target:
    route: str
    channel: str
    identifier: str
    role: str


@dataclass(frozen=True)
class Binding:
    checker_id: str
    revision: str
    schema: int


ITEM_MASTER_BINDING = Binding(ITEM_MASTER_CHECKER, ITEM_MASTER_REVISION, ITEM_MASTER_SCHEMA)


@dataclass(frozen=True)
class Grant:
    target: Target
    binding: Binding
    grant_id: str
    principal: str
    operations: frozenset[str]
    checked_at: int
    expires_at: int
    allowed: bool

    def fingerprint(self) -> str:
        return digest(packed({
            "grant": self.grant_id,
            "principal": self.principal,
            "operations": sorted(self.operations),
            "expires_at": self.expires_at,
        }))


@dataclass(frozen=True)
class Assessment:
    allowed: bool
    operations: frozenset[str] = frozenset()


@dataclass(frozen=True)
class Checker:
    binding: Binding
    operations: frozenset[str]
    assess: Callable[[Payload, Target], Assessment]


@dataclass(frozen=True)
class Receipt:
    artifact: str
    destination: str
    rules: str
    grant: str
    intent: str
    operations: str
    expires_at: int
    signature: str

    def event(self) -> dict[str, str]:
        """Protected recovery pointer contains neither row data nor identities."""
        return {"artifact": self.artifact, "destination": self.destination, "rules": self.rules,
                "grant": self.grant, "intent": self.intent, "outcome": "passed"}


@dataclass(frozen=True)
class Decision:
    allowed: bool
    reason: str
    receipt: Receipt | None = None


def deny(reason: str) -> Decision:
    return Decision(False, reason)


def bounded(value: str, maximum: int = 256) -> bool:
    return (isinstance(value, str) and 0 < len(value) <= maximum
            and all(ord(char) >= 32 and ord(char) != 127 for char in value))


def well_formed(payload: Payload, target: Target) -> bool:
    if (not isinstance(payload, Payload) or not isinstance(target, Target)
            or not bounded(target.route) or target.route not in ROUTES
            or not all(bounded(value) for value in (target.channel, target.identifier, target.role))
            or not isinstance(payload.message, bytes) or len(payload.message) > MAX_BYTES
            or not isinstance(payload.attachments, tuple) or len(payload.attachments) > MAX_ATTACHMENTS
            or (payload.label != "" and not bounded(payload.label))
            or (payload.requested_operation is not None and not bounded(payload.requested_operation))):
        return False
    filenames = set()
    for attachment in payload.attachments:
        if not isinstance(attachment, Attachment):
            return False
        name = attachment.filename
        if (not bounded(name) or name in {".", ".."} or "/" in name or "\\" in name
                or not isinstance(attachment.data, bytes) or not attachment.data
                or name.casefold() in filenames):
            return False
        filenames.add(name.casefold())
    size = len(payload.message) + sum(len(item.data) for item in payload.attachments)
    return 0 < size <= MAX_BYTES


class DeliveryGuard:
    """Only the caller supplies authority, current checkers and receipt key."""

    def __init__(self, registry: Mapping[str, Checker], authorize: Callable[[Target], Grant | None],
                 signing_key: bytes, *, scanner: Callable[..., bool] = scan_payload,
                 clock: Callable[[], float] = time.time):
        if not isinstance(signing_key, bytes) or len(signing_key) < 32:
            raise ValueError("delivery signing key unavailable")
        self.registry = MappingProxyType(dict(registry))
        self.authorize = authorize
        self.signing_key = signing_key
        self.scanner = scanner
        self.clock = clock

    def sign(self, fields: dict) -> str:
        return hmac.new(self.signing_key, packed(fields), hashlib.sha256).hexdigest()

    def target_fingerprint(self, target: Target) -> str:
        return self.sign({"destination": asdict(target)})

    def preflight(self, payload: Payload, target: Target, binding: Binding) -> Decision:
        if not well_formed(payload, target):
            return deny("invalid-payload-or-target")
        if not isinstance(binding, Binding) or not bounded(binding.checker_id):
            return deny("unknown-or-stale-checker")
        checker = self.registry.get(binding.checker_id)
        if checker is None or type(binding.schema) is not int or binding != checker.binding:
            return deny("unknown-or-stale-checker")
        try:
            if payload.message and self.scanner(payload.message) is not True:
                return deny("message-boundary-rejected")
            for attachment in payload.attachments:
                if (self.scanner(attachment.filename.encode("utf-8")) is not True
                        or self.scanner(attachment.data, attachment.filename) is not True):
                    return deny("attachment-boundary-rejected")
        except Exception:
            return deny("boundary-unavailable")
        try:
            # A checker sees the combined content and destination. The label
            # never exempts a payload, including inventory mixed with actions.
            assessment = checker.assess(payload, target)
            if (not isinstance(assessment, Assessment) or assessment.allowed is not True
                    or not isinstance(assessment.operations, frozenset)
                    or not assessment.operations.issubset(checker.operations)
                    or (payload.requested_operation is not None
                        and payload.requested_operation not in assessment.operations)
                    or (target.route == "unattended-import" and not assessment.operations)):
                return deny("content-or-operation-rejected")
        except Exception:
            return deny("checker-unavailable")
        try:
            grant = self.authorize(target)
            now = int(self.clock())
            if (not isinstance(grant, Grant) or grant.allowed is not True
                    or grant.target != target or grant.binding != binding
                    or not bounded(grant.grant_id) or not bounded(grant.principal)
                    or not isinstance(grant.operations, frozenset)
                    or not assessment.operations.issubset(grant.operations)
                    or not all(type(value) is int for value in (grant.checked_at, grant.expires_at))
                    or not grant.checked_at <= now < min(grant.expires_at, grant.checked_at + MAX_GRANT_AGE)):
                return deny("authorization-unverified")
            fields = {
                "artifact": payload.fingerprint(),
                "destination": self.target_fingerprint(target),
                "rules": digest(packed(asdict(binding))),
                "grant": self.sign({"grant": grant.fingerprint()}),
                "intent": "action" if assessment.operations else "descriptive",
                "operations": digest(packed(sorted(assessment.operations))),
                "expires_at": min(grant.expires_at, grant.checked_at + MAX_GRANT_AGE),
            }
            receipt = Receipt(signature=self.sign(fields), **fields)
            return Decision(True, "passed", receipt)
        except Exception:
            return deny("authorization-unavailable")

    def verify(self, payload: Payload, target: Target, binding: Binding,
               receipt: Receipt | None) -> Decision:
        """Compare the signed preflight with a fresh check of the actual bytes."""
        if not isinstance(receipt, Receipt):
            return deny("receipt-required")
        fields = asdict(receipt)
        signature = fields.pop("signature")
        if (not isinstance(signature, str) or not HEX_DIGEST.fullmatch(signature)
                or type(receipt.expires_at) is not int):
            return deny("receipt-invalid")
        try:
            if not hmac.compare_digest(self.sign(fields), signature):
                return deny("receipt-invalid")
            if int(self.clock()) >= receipt.expires_at:
                return deny("receipt-expired")
            if receipt.artifact != payload.fingerprint():
                return deny("artifact-mismatch")
            if receipt.destination != self.target_fingerprint(target):
                return deny("destination-mismatch")
            if receipt.rules != digest(packed(asdict(binding))):
                return deny("rules-mismatch")
        except Exception:
            return deny("receipt-invalid")
        fresh = self.preflight(payload, target, binding)
        if not fresh.allowed or fresh.receipt is None:
            return fresh
        if fresh.receipt.grant != receipt.grant:
            return deny("grant-changed")
        if (fresh.receipt.intent != receipt.intent
                or fresh.receipt.operations != receipt.operations):
            return deny("intent-changed")
        # The first receipt can never gain time because a later check succeeded.
        try:
            if int(self.clock()) >= min(receipt.expires_at, fresh.receipt.expires_at):
                return deny("receipt-expired")
        except Exception:
            return deny("authorization-unavailable")
        return Decision(True, "passed", receipt)


class QuietParser(argparse.ArgumentParser):
    def error(self, message):
        raise ValueError("invalid preflight request")


def receipt_from_file(path: Path) -> Receipt:
    data, _ = read_file(path)
    if len(data) > 4096:
        raise ValueError("invalid receipt")
    fields = json.loads(data)
    return Receipt(**fields)


def main(argv: list[str] | None = None, *, guard: DeliveryGuard | None = None) -> int:
    """Safe CLI adapter. Only an authenticated caller can install a guard."""
    parser = QuietParser()
    parser.add_argument("--route", choices=sorted(ROUTES), required=True)
    parser.add_argument("--channel", required=True)
    parser.add_argument("--target", required=True)
    parser.add_argument("--role", required=True)
    parser.add_argument("--checker", required=True)
    parser.add_argument("--revision", required=True)
    parser.add_argument("--schema", required=True, type=int)
    parser.add_argument("--operation")
    parser.add_argument("--message", type=Path)
    parser.add_argument("--attachment", type=Path, action="append", default=[])
    parser.add_argument("--receipt", type=Path)
    if guard is None:
        result = deny("trusted-delivery-authority-unavailable")
    else:
        try:
            args = parser.parse_args(argv)
            if len(args.attachment) > MAX_ATTACHMENTS:
                raise ValueError("too many attachments")
            message = read_file(args.message)[0] if args.message is not None else b""
            attachments = tuple(Attachment(path.name, read_file(path)[0]) for path in args.attachment)
            payload = Payload(message, attachments, requested_operation=args.operation)
            target = Target(args.route, args.channel, args.target, args.role)
            binding = Binding(args.checker, args.revision, args.schema)
            if args.receipt is None:
                result = guard.preflight(payload, target, binding)
            else:
                result = guard.verify(payload, target, binding, receipt_from_file(args.receipt))
        except (OSError, TypeError, ValueError):
            result = deny("input-unavailable")
    print(json.dumps(asdict(result), sort_keys=True))
    return 0 if result.allowed else 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))

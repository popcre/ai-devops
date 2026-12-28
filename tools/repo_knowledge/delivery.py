"""Exact-byte delivery preflight for caller-owned, simulated destinations."""

from __future__ import annotations

import argparse
from dataclasses import asdict, dataclass
import hashlib
import hmac
import json
import os
from pathlib import Path
import re
import stat
import sys
import time
from types import MappingProxyType
from typing import Callable, Mapping

if __package__:
    from .boundary import MAX_BYTES, read_file, scan_payload
    from .capture import principal as current_principal
else:
    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
    from tools.repo_knowledge.boundary import MAX_BYTES, read_file, scan_payload
    from tools.repo_knowledge.capture import principal as current_principal


MAX_GRANT_AGE = 120
MAX_ATTACHMENTS = 8
MAX_AUTHORITY_BYTES = 65536
MAX_KEY_BYTES = 4096
MAX_STAFF_MESSAGE_BYTES = 32768
MAX_TEMPLATES = 32
MAX_DIGESTS = 128
MAX_FORBIDDEN = 64
MAX_GRANTS = 128
ROUTES = {"direct-message", "workbook", "unattended-import", "worker-dispatch"}
ITEM_MASTER_CHECKER = "popcre/designflow-item-master:merch-group-workbook"
ITEM_MASTER_REVISION = "12c9335a738c4e8e674bd6711bfa0dd05d4cc82d"
ITEM_MASTER_SCHEMA = 1
ITEM_MASTER_OPERATIONS = frozenset({"assign", "create"})
STAFF_MESSAGE_CHECKER = "popcre/ai-devops:staff-message"
STAFF_MESSAGE_SCHEMA = 1
STAFF_MESSAGE_OPERATIONS = frozenset()
APPROVED_FILE_CHECKER = "popcre/ai-devops:approved-file"
APPROVED_FILE_SPEC = {
    "checker": APPROVED_FILE_CHECKER,
    "schema": 1,
    "routes": ["workbook"],
    "attachments": 1,
    "operations": [],
    "requires": "approved_digests",
}
SLOT_PATTERNS = {
    "word": r"[A-Za-z0-9_.-]{1,64}",
    "number": r"[0-9]{1,16}",
    "code": r"[A-Z0-9][A-Z0-9_-]{0,31}",
    "short_text": r"[A-Za-z0-9 ,.'\":;()/#&+@%-]{1,160}",
    "paragraph": r"[A-Za-z0-9 ,.'\":;()/#&+@%?\r\n-]{1,1000}",
}
STAFF_MESSAGE_SPEC = {
    "checker": STAFF_MESSAGE_CHECKER,
    "schema": STAFF_MESSAGE_SCHEMA,
    "routes": ["direct-message"],
    "attachments": False,
    "operations": [],
    "max_bytes": MAX_STAFF_MESSAGE_BYTES,
    "slots": SLOT_PATTERNS,
    "requires": "approved_digests_or_allowed_templates",
}
TEMPLATE_PLACEHOLDER = re.compile(r"\{([a-z_][a-z0-9_]{0,31})\}")
ACTION_ROW_LINE = re.compile(r"(?i)(?:^|[\s:;])(?:create|assign|delete|update|insert|remove)\s*\|")
HEX_DIGEST = re.compile(r"[0-9a-f]{64}")
AUTHORITY_VERSION = 1
GRANT_KEYS = frozenset({"grant_id", "principal", "active", "expires_at", "target", "binding", "operations", "policy"})
TARGET_KEYS = frozenset({"route", "channel", "identifier", "role"})
BINDING_KEYS = frozenset({"checker_id", "revision", "schema"})
POLICY_KEYS = frozenset({"approved_digests", "allowed_templates", "forbidden_substrings"})
TEMPLATE_KEYS = frozenset({"text", "slots"})


def packed(value: object) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":")).encode("ascii")


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


STAFF_MESSAGE_REVISION = digest(packed(STAFF_MESSAGE_SPEC))
APPROVED_FILE_REVISION = digest(packed(APPROVED_FILE_SPEC))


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
STAFF_MESSAGE_BINDING = Binding(STAFF_MESSAGE_CHECKER, STAFF_MESSAGE_REVISION, STAFF_MESSAGE_SCHEMA)
WORKER_CHECKER = "popcre/ai-devops:worker-transition"
WORKER_BINDING = Binding(WORKER_CHECKER, digest(b"tag-popsg-files:resume-stop:v2"), 2)
WORKER_OPS = frozenset({"resume", "stop"})
APPROVED_FILE_BINDING = Binding(APPROVED_FILE_CHECKER, APPROVED_FILE_REVISION, 1)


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
                 clock: Callable[[], float] = time.time,
                 grants: Callable[[], tuple[Grant, ...]] = tuple):
        if not isinstance(signing_key, bytes) or len(signing_key) < 32:
            raise ValueError("delivery signing key unavailable")
        self.registry = MappingProxyType(dict(registry))
        self.authorize = authorize
        self.signing_key = signing_key
        self.scanner = scanner
        self.clock = clock
        self.grants = grants

    def sign(self, fields: dict) -> str:
        return hmac.new(self.signing_key, packed(fields), hashlib.sha256).hexdigest()

    def target_fingerprint(self, target: Target) -> str:
        return self.sign({"destination": asdict(target)})

    def scanned(self, *content) -> bool:
        """True only for content that a whole scan passed.

        The scan starts other programs, and on a strained computer one can fail. That is
        no finding about the content, so a refusal counts only from a scan that works.
        """
        if self.scanner(*content) is True:
            return True
        if self.scanner(b"Public text.") is not True:
            raise RuntimeError("the scanner is not working")
        return self.scanner(*content) is True

    def preflight(self, payload: Payload, target: Target, binding: Binding) -> Decision:
        if not well_formed(payload, target):
            return deny("invalid-payload-or-target")
        if not isinstance(binding, Binding) or not bounded(binding.checker_id):
            return deny("unknown-or-stale-checker")
        checker = self.registry.get(binding.checker_id)
        if checker is None or type(binding.schema) is not int or binding != checker.binding:
            return deny("unknown-or-stale-checker")
        try:
            if payload.message and not self.scanned(payload.message):
                return deny("message-boundary-rejected")
            for attachment in payload.attachments:
                if (not self.scanned(attachment.filename.encode("utf-8"))
                        or not self.scanned(attachment.data, attachment.filename)):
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

    def file_approved(self, attachment: Attachment) -> bool:
        """Does any current grant approve exactly this file? This releases nothing."""
        payload = Payload(b"", (attachment,))
        checker = self.registry[APPROVED_FILE_CHECKER]
        # The digest is compared first, because every preflight scans the whole file.
        return any(checker.assess(payload, grant.target).allowed
                   and self.preflight(payload, grant.target, grant.binding).allowed
                   for grant in self.grants() if grant.binding == APPROVED_FILE_BINDING)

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


class SimulatedDestination:
    """Receiver-owned inbox. The author submits data, never a receipt or a grant.

    Construct in the receiver process only. The source supplies the current
    draft twice so edits during checking cannot silently change the release.
    Only the frozen bytes checked by verify can enter the inbox.
    """

    def __init__(self, guard: DeliveryGuard, target: Target, binding: Binding):
        self._guard, self._target, self._binding = guard, target, binding
        self._inbox: list[Payload] = []

    @property
    def inbox(self) -> tuple[Payload, ...]:
        return tuple(self._inbox)

    def submit(self, read: Callable[[], Payload]) -> Decision:
        try:
            draft = read()
            first = self._guard.preflight(draft, self._target, self._binding)
            if not first.allowed or first.receipt is None:
                return first
            final = read()
            accepted = self._guard.verify(final, self._target, self._binding, first.receipt)
            if accepted.allowed:
                self._inbox.append(final)
            return accepted
        except (OSError, TypeError, ValueError):
            return deny("input-unavailable")


class QuietParser(argparse.ArgumentParser):
    def error(self, message):
        raise ValueError("invalid preflight request")


def receipt_from_file(path: Path) -> Receipt:
    data, _ = read_file(path)
    if len(data) > 4096:
        raise ValueError("invalid receipt")
    fields = json.loads(data, object_pairs_hook=_unique_json)
    return Receipt(**fields)


def main(argv: list[str] | None = None, *, guard: DeliveryGuard | None = None) -> int:
    """Safe CLI adapter. Only an authenticated caller can install a guard."""
    if (sys.argv[1:] if argv is None else argv) == ["--before-tool"]:
        from tools.repo_knowledge import before_tool
        return before_tool.main(guard)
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
    parser.add_argument("--stop-session")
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
                if args.stop_session is not None:
                    raise ValueError("a stop record requires verification")
                result = guard.preflight(payload, target, binding)
            else:
                result = guard.verify(payload, target, binding, receipt_from_file(args.receipt))
                if result.allowed and args.stop_session is not None:
                    from tools.repo_knowledge import stop
                    try:
                        stop.record(Path.cwd(), stop.task_id(args.stop_session), args.stop_session,
                                    guard, payload, target, binding, result.receipt,
                                    [path.absolute() for path in args.attachment])
                    except stop.Unverified as problem:
                        result = deny(str(problem))
        except (OSError, TypeError, ValueError):
            result = deny("input-unavailable")
    print(json.dumps(asdict(result), sort_keys=True))
    return 0 if result.allowed else 1


def _unique_json(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate JSON key")
        result[key] = value
    return result


def _is_reparse_or_link(path: Path) -> bool:
    info = os.lstat(path)
    if stat.S_ISLNK(info.st_mode):
        return True
    return bool(getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT)


def _sid_string(advapi32, kernel32, sid_ptr) -> str | None:
    import ctypes
    from ctypes import wintypes
    out = wintypes.LPWSTR()
    if not sid_ptr or not advapi32.ConvertSidToStringSidW(sid_ptr, ctypes.byref(out)):
        return None
    try:
        return out.value
    finally:
        kernel32.LocalFree(out)


def _windows_acl_safe(path: Path, *, sensitive: bool = False) -> bool:
    import ctypes
    from ctypes import wintypes

    class AclSizeInfo(ctypes.Structure):
        _fields_ = [("AceCount", wintypes.DWORD),
                    ("AclBytesInUse", wintypes.DWORD),
                    ("AclBytesFree", wintypes.DWORD)]

    admin_sids = {"S-1-5-18", "S-1-5-32-544"}
    broad_read_sids = {"S-1-1-0", "S-1-5-11", "S-1-5-32-545"}
    write_mask = (0x0002 | 0x0004 | 0x0010 | 0x0040 | 0x0100
                  | 0x00010000 | 0x00040000 | 0x00080000 | 0x10000000 | 0x40000000)
    read_mask = 0x0001 | 0x0008 | 0x00020000 | 0x10000000 | 0x80000000

    advapi32 = ctypes.WinDLL("advapi32", use_last_error=True)
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    advapi32.GetNamedSecurityInfoW.argtypes = [
        wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD,
        ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(ctypes.c_void_p),
        ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(ctypes.c_void_p),
        ctypes.POINTER(ctypes.c_void_p),
    ]
    advapi32.GetNamedSecurityInfoW.restype = wintypes.DWORD
    advapi32.ConvertSidToStringSidW.argtypes = [ctypes.c_void_p, ctypes.POINTER(wintypes.LPWSTR)]
    advapi32.ConvertSidToStringSidW.restype = wintypes.BOOL
    advapi32.GetAclInformation.argtypes = [ctypes.c_void_p, ctypes.c_void_p, wintypes.DWORD, wintypes.DWORD]
    advapi32.GetAclInformation.restype = wintypes.BOOL
    advapi32.GetAce.argtypes = [ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(ctypes.c_void_p)]
    advapi32.GetAce.restype = wintypes.BOOL
    kernel32.LocalFree.argtypes = [ctypes.c_void_p]
    kernel32.LocalFree.restype = ctypes.c_void_p

    owner_sid = ctypes.c_void_p()
    dacl = ctypes.c_void_p()
    sd = ctypes.c_void_p()
    status = advapi32.GetNamedSecurityInfoW(
        str(path), 1, 1 | 4, ctypes.byref(owner_sid), None, ctypes.byref(dacl), None, ctypes.byref(sd))
    if status != 0 or not sd.value:
        return False
    try:
        owner = _sid_string(advapi32, kernel32, owner_sid)
        if owner not in admin_sids or not dacl.value:
            return False
        info = AclSizeInfo()
        if not advapi32.GetAclInformation(dacl, ctypes.byref(info), ctypes.sizeof(info), 2):
            return False
        for index in range(info.AceCount):
            ace_ptr = ctypes.c_void_p()
            if not advapi32.GetAce(dacl, index, ctypes.byref(ace_ptr)) or not ace_ptr.value:
                return False
            header = ctypes.string_at(ace_ptr.value, 8)
            ace_type = header[0]
            if ace_type == 1:
                continue
            if ace_type != 0:
                return False
            mask = int.from_bytes(header[4:8], "little")
            sid = _sid_string(advapi32, kernel32, ctypes.c_void_p(ace_ptr.value + 8))
            if not sid:
                return False
            if sid not in admin_sids and (mask & write_mask):
                return False
            if sensitive and sid in broad_read_sids and (mask & read_mask):
                return False
        return True
    finally:
        kernel32.LocalFree(sd)


def _default_authority_paths() -> tuple[Path, Path] | None:
    if os.name == "nt":
        import ctypes
        # Ask Windows for CSIDL_COMMON_APPDATA, independent of the caller's environment.
        folder = ctypes.create_unicode_buffer(260)
        if ctypes.windll.shell32.SHGetFolderPathW(None, 0x23, None, 0, folder) != 0:
            return None
        root = Path(folder.value)
        if (not root.is_absolute() or not re.fullmatch("[A-Za-z]:", root.drive)
                or ctypes.windll.kernel32.GetDriveTypeW(root.anchor) != 3):  # DRIVE_FIXED
            return None
        base = root / "ai-devops"
    else:
        base = Path("/etc/ai-devops")
    return base / "delivery-authority.json", base / "delivery-signing.key"


def _read_protected_file(path: Path, max_bytes: int, *, sensitive: bool = False,
                         check_ownership: bool = True) -> bytes:
    if not path.is_absolute():
        raise ValueError("authority path must be absolute")
    parent = path.parent
    if _is_reparse_or_link(parent) or _is_reparse_or_link(path):
        raise ValueError("linked authority path")
    pinfo = os.lstat(parent)
    if not stat.S_ISDIR(pinfo.st_mode):
        raise ValueError("authority parent not directory")
    if check_ownership:
        if os.name == "nt":
            if not _windows_acl_safe(parent, sensitive=False) or not _windows_acl_safe(path, sensitive=sensitive):
                raise ValueError("unsafe authority permissions")
        else:
            if pinfo.st_uid != 0 or (pinfo.st_mode & 0o022):
                raise ValueError("unsafe authority parent permissions")
    finfo = os.lstat(path)
    if not stat.S_ISREG(finfo.st_mode) or finfo.st_nlink != 1:
        raise ValueError("authority file invalid")
    if check_ownership and os.name != "nt":
        if finfo.st_uid != 0 or (finfo.st_mode & (0o027 if sensitive else 0o022)):
            raise ValueError("unsafe authority file permissions")
    flags = os.O_RDONLY | getattr(os, "O_BINARY", 0) | getattr(os, "O_NOFOLLOW", 0)
    with os.fdopen(os.open(path, flags), "rb") as stream:
        opened = os.fstat(stream.fileno())
        if not stat.S_ISREG(opened.st_mode) or opened.st_size <= 0 or opened.st_size > max_bytes:
            raise ValueError("authority file size invalid")
        data = stream.read(max_bytes + 1)
    if len(data) != opened.st_size or len(data) > max_bytes:
        raise ValueError("authority file changed during read")
    return data


@dataclass(frozen=True)
class _Template:
    parts: tuple[tuple[str, re.Pattern[str]], ...]
    tail: str

    def fullmatch(self, text: str) -> bool:
        if not text.endswith(self.tail):
            return False
        end = len(text) - len(self.tail)
        positions = [0]
        for literal, slot in self.parts:
            # Each slot accepts every nonempty prefix of its longest match.
            # Merge overlapping ranges so each offset is visited once per slot.
            following = []
            for pos in positions:
                if not text.startswith(literal, pos):
                    continue
                start = pos + len(literal)
                match = slot.match(text, start, end)
                if match:
                    first = max(start, following[-1] if following else 0) + 1
                    following.extend(range(first, match.end() + 1))
            if not following:
                return False
            positions = following
        return positions[-1] == end


def _compile_template(raw: object) -> _Template:
    if not isinstance(raw, dict) or set(raw) != TEMPLATE_KEYS:
        raise ValueError("invalid template")
    text, slots = raw["text"], raw["slots"]
    if (not isinstance(text, str) or not 0 < len(text) <= 1024
            or any(ord(ch) < 32 and ch not in "\t\r\n" for ch in text)
            or not isinstance(slots, dict)):
        raise ValueError("invalid template")
    parts = []
    used: set[str] = set()
    cursor = 0
    for match in TEMPLATE_PLACEHOLDER.finditer(text):
        slot = match.group(1)
        kind = slots.get(slot)
        if not isinstance(kind, str) or kind not in SLOT_PATTERNS:
            raise ValueError("invalid template slot")
        parts.append((text[cursor:match.start()], re.compile(SLOT_PATTERNS[kind])))
        used.add(slot)
        cursor = match.end()
    if not used or set(slots) != used:
        raise ValueError("invalid template slots")
    remainder = TEMPLATE_PLACEHOLDER.sub("", text)
    if "{" in remainder or "}" in remainder:
        raise ValueError("invalid template braces")
    return _Template(tuple(parts), text[cursor:])


def _parse_policy(raw: object) -> tuple[frozenset[str], tuple[_Template, ...], tuple[str, ...]]:
    if not isinstance(raw, dict) or not set(raw).issubset(POLICY_KEYS):
        raise ValueError("invalid policy")
    digests_raw = raw.get("approved_digests", [])
    templates_raw = raw.get("allowed_templates", [])
    forbidden_raw = raw.get("forbidden_substrings", [])
    if (not isinstance(digests_raw, list) or len(digests_raw) > MAX_DIGESTS
            or not isinstance(templates_raw, list) or len(templates_raw) > MAX_TEMPLATES
            or not isinstance(forbidden_raw, list) or len(forbidden_raw) > MAX_FORBIDDEN):
        raise ValueError("invalid policy lists")
    digests = set()
    for item in digests_raw:
        if not isinstance(item, str) or not HEX_DIGEST.fullmatch(item):
            raise ValueError("invalid approved digest")
        digests.add(item)
    templates = tuple(_compile_template(item) for item in templates_raw)
    forbidden = []
    for item in forbidden_raw:
        if not isinstance(item, str) or not bounded(item, 128):
            raise ValueError("invalid forbidden substring")
        forbidden.append(item.casefold())
    if not digests and not templates:
        raise ValueError("policy must allow digests or templates")
    return frozenset(digests), templates, tuple(forbidden)


def _parse_grant_record(raw: object) -> tuple[Grant, tuple[frozenset[str], tuple[_Template, ...], tuple[str, ...]]]:
    if not isinstance(raw, dict) or set(raw) != GRANT_KEYS:
        raise ValueError("invalid grant record")
    if (type(raw["active"]) is not bool or type(raw["expires_at"]) is not int
            or not bounded(raw["grant_id"]) or not bounded(raw["principal"])
            or not isinstance(raw["operations"], list)
            or not all(isinstance(op, str) and bounded(op) for op in raw["operations"])):
        raise ValueError("invalid grant fields")
    target_raw, binding_raw = raw["target"], raw["binding"]
    if (not isinstance(target_raw, dict) or set(target_raw) != TARGET_KEYS
            or not all(isinstance(target_raw[k], str) and bounded(target_raw[k]) for k in TARGET_KEYS)
            or target_raw["route"] not in ROUTES):
        raise ValueError("invalid grant target")
    if (not isinstance(binding_raw, dict) or set(binding_raw) != BINDING_KEYS
            or not isinstance(binding_raw["checker_id"], str) or not bounded(binding_raw["checker_id"])
            or not isinstance(binding_raw["revision"], str) or not bounded(binding_raw["revision"])
            or type(binding_raw["schema"]) is not int):
        raise ValueError("invalid grant binding")
    binding = Binding(binding_raw["checker_id"], binding_raw["revision"], binding_raw["schema"])
    if binding not in (STAFF_MESSAGE_BINDING, APPROVED_FILE_BINDING, WORKER_BINDING):
        raise ValueError("unsupported grant checker")
    target = Target(target_raw["route"], target_raw["channel"], target_raw["identifier"], target_raw["role"])
    if binding == WORKER_BINDING:
        if (target.route != "worker-dispatch" or target.channel != "POST"
                or target.role != "tag-popsg-files" or not target.identifier.startswith("https://")
                or not raw["operations"] or not set(raw["operations"]) <= WORKER_OPS):
            raise ValueError("invalid worker scope")
    elif target.route != ("direct-message" if binding == STAFF_MESSAGE_BINDING else "workbook") or raw["operations"]:
        raise ValueError("invalid grant scope")
    policy = _parse_policy(raw["policy"])
    if binding in (WORKER_BINDING, APPROVED_FILE_BINDING) and (policy[1] or policy[2]):
        raise ValueError("a file grant approves exact bytes only")
    grant = Grant(target=target, binding=binding, grant_id=raw["grant_id"], principal=raw["principal"],
                  operations=frozenset(raw["operations"]), checked_at=0, expires_at=raw["expires_at"],
                  allowed=raw["active"])
    return grant, policy


def _lookup_local_grant(config_path: Path, target: Target, *, caller: str,
                        now: int, check_ownership: bool = True):
    data = _read_protected_file(config_path, MAX_AUTHORITY_BYTES, sensitive=False,
                                check_ownership=check_ownership)
    doc = json.loads(data.decode("utf-8"), object_pairs_hook=_unique_json)
    if (not isinstance(doc, dict) or set(doc) != {"version", "grants"}
            or type(doc["version"]) is not int or doc["version"] != AUTHORITY_VERSION
            or not isinstance(doc["grants"], list) or len(doc["grants"]) > MAX_GRANTS):
        raise ValueError("invalid authority document")
    matches = []
    for raw in doc["grants"]:
        grant, policy = _parse_grant_record(raw)
        if grant.principal == caller and grant.target == target:
            matches.append((grant, policy))
    if len(matches) != 1:
        return None
    grant, policy = matches[0]
    if not grant.allowed or now >= grant.expires_at:
        return None
    return (Grant(target=grant.target, binding=grant.binding, grant_id=grant.grant_id,
                  principal=grant.principal, operations=grant.operations,
                  checked_at=now, expires_at=grant.expires_at, allowed=True), policy)


def _make_staff_message_checker(config_path: Path, *, caller_fn: Callable[[], str],
                                clock: Callable[[], float], check_ownership: bool) -> Checker:
    def assess(payload: Payload, target: Target) -> Assessment:
        if target.route != "direct-message" or payload.attachments or payload.requested_operation is not None:
            return Assessment(False)
        try:
            text = payload.message.decode("utf-8")
        except UnicodeDecodeError:
            return Assessment(False)
        if (not text.strip() or len(payload.message) > MAX_STAFF_MESSAGE_BYTES
                or any(ord(ch) < 32 and ch not in "\t\r\n" for ch in text)):
            return Assessment(False)
        if any(ACTION_ROW_LINE.search(line) for line in text.splitlines()):
            return Assessment(False)
        try:
            found = _lookup_local_grant(config_path, target, caller=caller_fn(),
                                        now=int(clock()), check_ownership=check_ownership)
        except Exception:
            return Assessment(False)
        if found is None:
            return Assessment(False)
        _, (approved_digests, allowed_templates, forbidden_substrings) = found
        folded = text.casefold()
        if any(term in folded for term in forbidden_substrings):
            return Assessment(False)
        if digest(payload.message) in approved_digests:
            return Assessment(True, STAFF_MESSAGE_OPERATIONS)
        if any(pattern.fullmatch(text) for pattern in allowed_templates):
            return Assessment(True, STAFF_MESSAGE_OPERATIONS)
        return Assessment(False)

    return Checker(STAFF_MESSAGE_BINDING, STAFF_MESSAGE_OPERATIONS, assess)


def _make_approved_file_checker(config_path: Path, *, caller_fn: Callable[[], str],
                                clock: Callable[[], float], check_ownership: bool) -> Checker:
    def assess(payload: Payload, target: Target) -> Assessment:
        if (target.route != "workbook" or payload.message or len(payload.attachments) != 1
                or payload.requested_operation is not None):
            return Assessment(False)
        found = _lookup_local_grant(config_path, target, caller=caller_fn(),
                                    now=int(clock()), check_ownership=check_ownership)
        return Assessment(found is not None and digest(payload.attachments[0].data) in found[1][0])

    return Checker(APPROVED_FILE_BINDING, frozenset(), assess)


def worker_lineage(state):
    return digest(packed({key: state[key] for key in ("started_at", "requested_by", "params")}))


def worker_checkpoint(state):
    """The protected grant issuer pins one independently observed worker snapshot."""
    return digest(packed({"checkpoint": state}))


def worker_payload(previous, operation, timestamp, run_id):
    """Derive only a continuation or a user stop from the observed worker record."""
    import datetime
    import uuid

    cursor = previous["cursor"]
    fields = {"status", "cursor", "params", "run_id", "started_at", "updated_at",
              "progress", "requested_by", "state_revision", "last_successful_cursor",
              "error", "interruption_reason_code", "next_retry_at"}
    if (not previous.keys() <= fields or str(uuid.UUID(cursor)) != cursor
            or not bounded(previous.get("run_id"))
            or type(previous.get("state_revision")) is not int or previous["state_revision"] < 0
            or not isinstance(previous["progress"], dict)
            or previous["params"] != {"rebuild": True}
            or type(previous["params"]["rebuild"]) is not bool):
        raise ValueError("invalid checkpoint")
    datetime.datetime.strptime(timestamp, "%Y-%m-%dT%H:%M:%S.%fZ")
    state = dict(previous)
    if operation == "resume" and previous["status"] == "interrupted":
        if str(uuid.UUID(run_id, version=4)) != run_id:
            raise ValueError("invalid run")
        for key in ("error", "interruption_reason_code", "next_retry_at"):
            state.pop(key, None)
        state.update(status="running", updated_at=timestamp, run_id=run_id)
    elif operation == "stop" and previous["status"] == "running" and previous["run_id"] == run_id:
        state.update(status="interrupted", interruption_reason_code="user_stop",
                     error="Stopped by user", updated_at=timestamp)
    else:
        raise ValueError("invalid transition")
    body = json.dumps({"action": "update-bulk-op", "op_key": "tag-popsg-files",
                       "op_state": state, "only_if_status": previous["status"],
                       "only_if_run_id": previous["run_id"],
                       "only_if_state_revision": previous["state_revision"]}).encode()
    return Payload(body, requested_operation=operation)


def _worker_checker(config_path, transition, *, caller_fn, clock, check_ownership):
    def assess(payload, target):
        if transition is None or target.route != "worker-dispatch":
            return Assessment(False)
        previous, operation, timestamp, run_id = transition
        previous = json.loads(json.dumps(previous), object_pairs_hook=_unique_json)
        expected = worker_payload(previous, operation, timestamp, run_id)
        found = _lookup_local_grant(config_path, target, caller=caller_fn(),
                                    now=int(clock()), check_ownership=check_ownership)
        if (not found or payload != expected
                or found[1][0] != {worker_lineage(previous), worker_checkpoint(previous)}):
            return Assessment(False)
        return Assessment(True, frozenset({expected.requested_operation}))

    return Checker(WORKER_BINDING, WORKER_OPS, assess)


def load_local_guard(*, transition=None, config_path: Path | None = None, key_path: Path | None = None,
                     scanner: Callable[..., bool] = scan_payload,
                     clock: Callable[[], float] = time.time,
                     caller_fn: Callable[[], str] = current_principal,
                     check_ownership: bool = True) -> DeliveryGuard | None:
    """Load the host-configured delivery authority, or return None to fail closed."""
    if (config_path is None) != (key_path is None):
        return None
    if config_path is None:
        paths = _default_authority_paths()
        if paths is None:
            return None
        config_path, key_path = paths
    try:
        signing_key = _read_protected_file(key_path, MAX_KEY_BYTES, sensitive=True,
                                           check_ownership=check_ownership)
        # Validate config structure and custody eagerly before returning a guard.
        data = _read_protected_file(config_path, MAX_AUTHORITY_BYTES, sensitive=False,
                                    check_ownership=check_ownership)
        doc = json.loads(data.decode("utf-8"), object_pairs_hook=_unique_json)
        if (not isinstance(doc, dict) or set(doc) != {"version", "grants"}
                or type(doc["version"]) is not int or doc["version"] != AUTHORITY_VERSION
                or not isinstance(doc["grants"], list) or len(doc["grants"]) > MAX_GRANTS):
            return None
        for raw in doc["grants"]:
            _parse_grant_record(raw)
        if len(signing_key) < 32:
            return None
    except Exception:
        return None

    def authorize(target: Target) -> Grant | None:
        found = _lookup_local_grant(config_path, target, caller=caller_fn(),
                                    now=int(clock()), check_ownership=check_ownership)
        return None if found is None else found[0]

    def grants() -> tuple[Grant, ...]:
        fresh = json.loads(_read_protected_file(config_path, MAX_AUTHORITY_BYTES,
                                                check_ownership=check_ownership).decode("utf-8"),
                           object_pairs_hook=_unique_json)
        found = (_parse_grant_record(raw)[0] for raw in fresh["grants"])
        return tuple(grant for grant in found if grant.principal == caller_fn())

    settings = dict(caller_fn=caller_fn, clock=clock, check_ownership=check_ownership)
    try:
        return DeliveryGuard({WORKER_CHECKER: _worker_checker(config_path, transition, **settings),
                              STAFF_MESSAGE_CHECKER: _make_staff_message_checker(config_path, **settings),
                              APPROVED_FILE_CHECKER: _make_approved_file_checker(config_path, **settings)},
                             authorize, signing_key, scanner=scanner, clock=clock, grants=grants)
    except ValueError:
        return None


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:], guard=load_local_guard()))

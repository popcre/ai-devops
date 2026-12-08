"""Incremental provider-error inspection for the existing owned-tree supervisor.

No network, subprocesses, log copies, assistant text or tool output. Receipts
contain normalized refusal evidence, never arbitrary provider response content.
"""
from __future__ import annotations

import json
import os
import re
import time
from pathlib import Path

from reviewer_admission import credit_match_text

PROVIDERS = frozenset(("muse", "deepseek", "glm"))
LIMIT = 65536
INTERVAL = .25


def error_payload(provider: str, row: object) -> object | None:
    """Accept exact provider error envelopes; deliberately ignore answer fields."""
    if not isinstance(row, dict):
        return None
    kind = row.get("type", "")
    if kind in ("assistant", "text", "tool_use", "tool_result", "user"):
        return None
    if kind == "error" and isinstance(row.get("error"), (dict, str)):
        return row["error"]
    if provider == "muse" and row.get("payload_type") == "run.terminal.failed":
        payload = row.get("payload")
        if isinstance(payload, dict):
            return {k: v for k, v in payload.items() if k not in ("text", "response", "content")}
    # The direct DeepSeek HTTP API's documented error body has only .error.
    # Unknown event kinds never inherit that shape: they may carry tool output.
    if provider == "deepseek" and not kind and set(row) == {"error"} and isinstance(row.get("error"), dict):
        return row["error"]
    return None


def refusal(provider: str, error: object) -> dict | None:
    try:
        text = json.dumps(error, ensure_ascii=True) if not isinstance(error, str) else error
    except (ValueError, TypeError, RecursionError):
        return None
    credit = credit_match_text(text.lower(), provider)
    allowance = provider == "glm" and bool(re.search(r"limit exhausted|\b1310\b", text, re.I))
    if not credit and not allowance:
        return None
    message = "out of credits" if credit else "subscription quota exhausted"
    code = "1310" if provider == "glm" and allowance else "credit_exhausted" if credit else "quota_exhausted"
    receipt = {"provider": provider, "failure_class": "out-of-credit" if credit else "allowance-exhausted",
               "error": {"code": code, "message": message}}
    # Preserve only explicit provider dates, never infer from retry-after/backoff.
    if isinstance(error, dict):
        for field in ("reset_at", "resetAt", "quota_reset_at"):
            value = error.get(field)
            if isinstance(value, str) and re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:Z|[+-]\d\d:\d\d)", value):
                receipt["provider_reset_at"] = value
                break
    reset = re.search(r"reset at (\d{1,4}-\d{1,2}(?:-\d{1,2})? \d{1,2}:\d\d(?::\d\d)?(?: UTC)?)", text, re.I)
    if reset:
        receipt["provider_quota_reset_at"] = reset.group(1)
        receipt["error"]["message"] += "; quota will reset at " + reset.group(1)
    return receipt


class Reader:
    def __init__(self, path: str, stderr: bool):
        self.path, self.stderr = path, stderr
        self.offset = 0
        self.pending = b""
        self.identity = None
        self.bytes_read = 0
        self.discard_line = False
        self.stderr_error_frame = False

    def read(self, provider: str, final: bool = False) -> dict | None:
        try:
            with open(self.path, "rb") as handle:
                stat = os.fstat(handle.fileno())
                identity = (stat.st_dev, stat.st_ino)
                if self.identity != identity or stat.st_size < self.offset:
                    self.offset, self.pending, self.discard_line = 0, b"", False
                    self.stderr_error_frame = False
                self.identity = identity
                # A fast exit can leave a terminal frame beyond the unread
                # prefix. Inspect only the bounded tail; skip its partial line.
                if final and stat.st_size - self.offset > LIMIT:
                    self.offset = stat.st_size - LIMIT
                    self.pending, self.discard_line = b"", True
                    self.stderr_error_frame = False
                handle.seek(self.offset)
                data = handle.read(LIMIT)
                self.offset += len(data)
        except (FileNotFoundError, PermissionError, OSError):
            return None
        self.bytes_read += len(data)
        if not data:
            return None
        pieces = (self.pending + data).split(b"\n")
        self.pending = pieces.pop()
        for line in pieces:
            if self.discard_line:
                self.discard_line = False
                continue
            hit = self.parse(provider, line)
            if hit:
                return hit
        if len(self.pending) > LIMIT:
            self.pending = b""
            self.discard_line = True
        if not self.discard_line:
            return self.parse(provider, self.pending)
        return None

    def parse(self, provider: str, line: bytes) -> dict | None:
        if not line or len(line) > LIMIT:
            return None
        text = line.decode("utf-8", "replace").strip()
        try:
            row = json.loads(text)
        except (ValueError, RecursionError):
            # Stderr must explicitly identify a provider/API error. JSON-looking
            # incomplete fragments stay buffered; arbitrary quoted text is ignored.
            if self.stderr and re.match(r"^(?:Error:|API error)", text, re.I):
                self.stderr_error_frame = "{" in text
                return refusal(provider, text)
            if self.stderr and self.stderr_error_frame and re.match(r'^"message"\s*:', text):
                return refusal(provider, text)
            if text == "}":
                self.stderr_error_frame = False
            return None
        error = error_payload(provider, row)
        return refusal(provider, error) if error is not None else None


class Monitor:
    def __init__(self, provider: str, output: str, stderr: str, marker: str):
        if provider not in PROVIDERS:
            raise ValueError("unsupported credit provider")
        self.provider, self.marker = provider, marker
        if os.path.lexists(marker):
            raise ValueError("credit receipt already exists; retain the original refusal")
        self.readers = [Reader(output, False), Reader(stderr, True)]
        self.next_check = 0.
        self.hit = False
        self.publication_failed = False

    def safe_check(self, final: bool = False) -> bool:
        try:
            return self.check(final=final)
        except OSError:
            self.publication_failed = True
            return True # The supervisor must tear down its own tree on failure.

    def check(self, final: bool = False) -> bool:
        if self.hit:
            return True
        now = time.monotonic()
        if not final and now < self.next_check:
            return False
        self.next_check = now + INTERVAL
        for reader in self.readers:
            receipt = reader.read(self.provider, final=final)
            if receipt:
                # mkstemp-reserved parent directory belongs to this invocation.
                descriptor = os.open(self.marker, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
                with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
                    json.dump(receipt, handle, separators=(",", ":"))
                    handle.write("\n")
                os.chmod(self.marker, 0o600)
                self.hit = True
                return True
        return False

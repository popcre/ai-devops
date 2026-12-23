"""Check a tool call's exact content before a client runs it.

The client calls this for every connector send and file write, so the author
does not take part. Content that asks for a merchandise group or import action
is withheld unless the administrator's grant list approves those exact bytes at
that exact destination. Everything else passes unchanged.

This sees only what the client hands to a tool. A script that sends or writes by
itself never reaches it: docs/bake-offs/2026-12-23-receiving-side.md.
"""

from __future__ import annotations

import base64
import binascii
import html
import io
import json
import os
from pathlib import Path
import re
import sys
import unicodedata
import xml.etree.ElementTree as ET
import zipfile

from tools.repo_knowledge import delivery
from tools.repo_knowledge.boundary import Uninspectable


MAX_EVENT = 32 * 1024 * 1024
FILE_TOOLS = {"Write", "Edit", "MultiEdit", "NotebookEdit", "apply_patch"}
OUTBOUND = re.compile(r"(?i)(send|reply|respond|forward|post|publish|create|upload|update|put|append|write"
                      r"|import|insert|add|comment|edit|set|batch|submit|share)")
# Tools that stay on this computer or talk to another assistant session.
LOCAL_SERVER = re.compile(r"(?i)^(ccd_.*|terminal|visualize|computer-use|playwright|claude_browser"
                          r"|claude-in-chrome|1password|context7|scheduled-tasks|claude-code-remote)$")
CONTENT_KEYS = {"text", "body", "message", "content", "html", "subject", "comment", "values", "rows", "data"}
FILE_KEYS = ("contentBase64", "content_base64", "file", "file_path", "filePath")
# Labels the client or this company's connector adds for its own display.
LABEL_KEYS = {"asker", "toolSummary", "toolAction"}
NAME_KEYS = ("filename", "fileName", "destination_path", "path", "name", "title")
FILE_REFERENCE = re.compile(r"sha256:([0-9a-f]{64}):(.+)", re.S)

VERB = r"(?:create|assign|delete|update|insert|remove)"
CODE = r"(?:CW001|SP001|EH001|MG0?[1-9][0-9]?|ColdLion (?:merch|MG|codes?|requests?)\w*)"
ACTIONS = tuple(re.compile(pattern, re.I) for pattern in (
    # The Stop check in bin/ai-completion-check-hook asks for a receipt on the
    # same shapes. It also reacts to any sentence naming ColdLion and to any
    # row that starts with a verb; here that would hold back ordinary work.
    rf"(?<![\w-]){VERB}\s*\|",
    rf"(?:^|[\n:;.!?]|\bplease\b)\s*[-*#>\"'` ]*(?:create|assign|import|add|remove|update)\b(?!:)[^\n]{{0,120}}\b{CODE}\b",
    r'"operation"\s*:\s*"(?:create|assign)"',
    rf'\[\s*"{VERB}"\s*,',
))
SUBJECT = re.compile(rf"(?i)\b{CODE}\b|\bColdLion\b|\bmerch(?:andise)?[ _-]?groups?\b|\bdivision\b")
JSON_VERB = re.compile(r'(?i)"\s*:\s*"(?:create|assign)"')
ROW_VERB = re.compile(r"(?i)(?:create|assign)")
WORKBOOKS = {".xlsx", ".xlsm", ".xls", ".xlsb"}
OFFICE = WORKBOOKS | {".docx", ".pptx"}
SHARED_FOLDER = re.compile(r"(?i)(dropbox|onedrive|google ?drive|my drive|shared drives|synologydrive|sharepoint)( .*)?")
NETWORK_MOUNTS = {"nfs", "nfs4", "cifs", "smb3", "smbfs", "davfs", "fuse.sshfs", "fuse.rclone", "fuse.gvfsd-fuse"}


class Unreadable(ValueError):
    """A workbook that cannot be read in full is never treated as harmless."""


def plain(text: str) -> str:
    text = re.sub(r"(?i)</t[dh]\s*>", "|", text)
    text = re.sub(r"(?i)<br\s*/?>|</(?:p|tr|li|div|h[1-6])\s*>", "\n", text)
    text = html.unescape(re.sub(r"<[A-Za-z/!][^<>]*>", "", text))
    text = unicodedata.normalize("NFKC", text)
    return "".join(char for char in text if unicodedata.category(char) != "Cf")


def actionable(text: str) -> bool:
    for view in {text, plain(text)}:
        # A task list may say "Create | logo". Only merchandise group work is judged.
        if SUBJECT.search(view):
            if any(pattern.search(view) for pattern in (*ACTIONS, JSON_VERB)):
                return True
            for line in view.splitlines():
                cells = [cell.strip().strip("\"'") for cell in re.split(r"[|,;\t]", line)]
                if len(cells) > 2 and any(ROW_VERB.fullmatch(cell) for cell in cells):
                    return True
    return False


def tag(element) -> str:
    return element.tag.rsplit("}", 1)[-1]


def joined(element) -> str:
    return "".join(child.text or "" for child in element.iter() if tag(child) == "t")


def office_text(data: bytes) -> str:
    """Every row and paragraph, whatever its sheet's visibility."""
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            parts = [item for item in archive.infolist() if item.filename.lower().endswith(".xml")]
            if sum(item.file_size for item in parts) > 4 * delivery.MAX_BYTES:
                raise Unreadable
            pages = {item.filename: archive.read(item) for item in parts}
        if any(b"<!DOCTYPE" in page or b"<!ENTITY" in page for page in pages.values()):
            raise Unreadable
        pages = {name: ET.fromstring(page) for name, page in pages.items()}
    except (zipfile.BadZipFile, ET.ParseError, RuntimeError, NotImplementedError, OSError) as error:
        raise Unreadable from error
    if not pages:
        raise Unreadable
    shared = [joined(item) for name, page in pages.items() if name.lower().endswith("/sharedstrings.xml")
              for item in page if tag(item) == "si"]
    lines, unknown = [], False
    for page in pages.values():
        for element in page.iter():
            if tag(element) in {"row", "tr"}:
                cells = []
                for cell in element:
                    if tag(cell) not in {"c", "tc"}:
                        continue
                    value = next((child.text or "" for child in cell if tag(child) == "v"), None)
                    if value is not None and cell.get("t") == "s":
                        try:
                            value = shared[int(value)]
                        except (ValueError, IndexError) as error:
                            raise Unreadable from error
                    unknown |= not value and any(tag(child) == "f" for child in cell)
                    cells.append(joined(cell) if value is None else value)
                lines.append("|".join(cells))
            elif tag(element) == "p":
                lines.append(joined(element))
    text = "\n".join(lines)
    # A formula nobody has calculated yet could turn into an action.
    if unknown and SUBJECT.search(text):
        raise Unreadable
    return text


def holds_action(data: bytes, name: str = "") -> bool:
    suffix = Path(name.replace("\\", "/")).suffix.lower()
    if len(data) > delivery.MAX_BYTES:
        if suffix in WORKBOOKS or suffix == ".csv":
            raise Unreadable
        return False
    if suffix in OFFICE or data.startswith(b"PK\x03\x04"):
        try:
            return actionable(office_text(data))
        except Unreadable:
            if suffix in WORKBOOKS:
                raise
            return False
    try:
        return actionable(data.decode("utf-16" if data[:2] in (b"\xff\xfe", b"\xfe\xff") else "utf-8-sig"))
    except UnicodeDecodeError:
        return False


def leaves(value):
    if isinstance(value, dict):
        # Keep named cells together for the JSON action checks.
        if any(isinstance(item, str) and ROW_VERB.fullmatch(item) for item in value.values()):
            yield json.dumps(value, ensure_ascii=False)
        for item in value.values():
            yield from leaves(item)
    elif isinstance(value, list):
        # Sheet connectors pass rows as lists of cells.
        if value and all(isinstance(item, (str, int, float, bool, type(None))) for item in value):
            yield "|".join("" if item is None else str(item) for item in value)
        for item in value:
            yield from leaves(item)
    elif isinstance(value, str):
        yield value


def file_bytes(value: str, cwd: str = "") -> tuple[bytes, str] | None:
    """Content named by path, by the desktop app's file reference, or inline as base64."""
    match = FILE_REFERENCE.fullmatch(value)
    path = native(match[2] if match else value, cwd) if match or len(value) < 4096 else None
    if path is not None and "\n" not in value and path.is_absolute() and all(len(p) <= 255 for p in path.parts):
        try:
            if path.is_file():
                data = delivery.read_file(path)[0]
                if match and delivery.digest(data) != match[1]:
                    raise Unreadable
                return data, path.name
        except (OSError, Uninspectable) as error:
            raise Unreadable from error
    if match:
        raise Unreadable
    value = re.sub(r"^data:[^,]{0,200};base64,", "", value)
    if re.fullmatch(r"[A-Za-z0-9+/\s]+={0,2}", value):
        try:
            return base64.b64decode("".join(value.split()), validate=True), ""
        except binascii.Error:
            return None
    return None


def attachments(value, cwd: str):
    """Inspect file fields both at the top level and inside attachment lists."""
    if isinstance(value, dict):
        names = " ".join(value[k] for k in NAME_KEYS if isinstance(value.get(k), str))
        for key, item in value.items():
            if key in FILE_KEYS and isinstance(item, str) and (inner := file_bytes(item, cwd)):
                yield inner[0], inner[1] or names
            elif isinstance(item, (dict, list)):
                yield from attachments(item, cwd)
    elif isinstance(value, list):
        for item in value:
            yield from attachments(item, cwd)


def shared_location(path: Path) -> bool:
    """A place other people or a sync service read as soon as it is written."""
    resolved = os.path.realpath(path)
    if any(SHARED_FOLDER.fullmatch(part) for part in Path(resolved).parts):
        return True
    if os.name == "nt":
        import ctypes
        resolved = resolved.removeprefix("\\\\?\\")
        return (resolved.startswith(("\\\\", "UNC\\"))
                or ctypes.windll.kernel32.GetDriveTypeW(Path(resolved).anchor) == 4)  # DRIVE_REMOTE
    best = ("", "")
    try:
        for line in Path("/proc/self/mounts").read_text().splitlines():
            _, mount, kind, *_ = line.split(" ")
            mount = mount.replace("\\040", " ")
            if len(mount) >= len(best[0]) and (resolved == mount or resolved.startswith(mount.rstrip("/") + "/")):
                best = (mount, kind)
    except (OSError, ValueError):
        return False
    return best[1] in NETWORK_MOUNTS


def native(name: str, cwd: str) -> Path:
    drive = re.fullmatch(r"/([A-Za-z])(/.*)?", name) if os.name == "nt" else None
    return Path(cwd, f"{drive[1]}:{drive[2] or '/'}" if drive else os.path.expanduser(name))


def patched_files(patch: str):
    """Keep old lines and context so updates can be checked in place."""
    name, lines, moved, added = None, [], None, False
    for line in patch.splitlines() + ["*** End Patch"]:
        header = re.match(r"\*\*\* (?:(Add File|Update File|Delete File|Move to): (.+)|End Patch)", line)
        if header and header[1] == "Move to":
            moved = header[2].strip()
        elif header:
            if name is not None:
                yield name, moved, lines, added
            name = header[2].strip() if header[1] in {"Add File", "Update File"} else None
            lines, moved, added = [], None, header[1] == "Add File"
        elif line.startswith(("+", "-", " ", "@@")):
            lines.append(line)


def patched_text(source: Path, lines: list[str]) -> str:
    """Apply unambiguous hunks in order. Withhold updates we cannot reconstruct."""
    try:
        original = source.read_text("utf-8").splitlines()
    except (OSError, UnicodeDecodeError) as error:
        raise Unreadable from error
    result, old, new = [], [], []
    start = 0
    for line in [*lines, "@@"]:
        if line.startswith("@@"):
            if not old and not new:
                continue
            if old:
                matches = (i for i in range(start, len(original))
                           if original[i] == old[0] and original[i:i + len(old)] == old)
                index = next(matches, None)
                if index is None or next(matches, None) is not None:
                    raise Unreadable
            else:
                index = len(original)
            result.extend(original[start:index])
            result.extend(new)
            start = index + len(old)
            old, new = [], []
        else:
            if line[0] != "+":
                old.append(line[1:])
            if line[0] != "-":
                new.append(line[1:])
    return "\n".join(result + original[start:])


def written_files(tool: str, given: dict, cwd: str):
    """Yield (path, final bytes, whole) for every file this call writes."""
    if tool == "apply_patch":
        patch = given.get("command") or given.get("input") or given.get("patch") or ""
        for name, moved, lines, added in patched_files(patch):
            path = native(moved or name, cwd)
            if not shared_location(path):
                continue
            text = ("".join(line[1:] + "\n" for line in lines if line.startswith("+"))
                    if added else patched_text(native(name, cwd), lines))
            yield path, text.encode(), added and not moved
        return
    path = native(given.get("file_path") or given.get("notebook_path") or "", cwd)
    if tool == "Write":
        yield path, given.get("content", "").encode(), True
        return
    text = path.read_bytes().decode("utf-8", "replace") if tool != "NotebookEdit" and path.is_file() else ""
    for edit in given.get("edits") or [given]:
        old, new = edit.get("old_string", ""), edit.get("new_string", edit.get("new_source", ""))
        if old and old in text:
            text = text.replace(old, new, -1 if edit.get("replace_all") else 1)
        else:
            text += "\n" + new
    yield path, text.encode(), False


def destination(given: dict, used: set[str]) -> str:
    """Everything that is not content, so an added recipient is a new destination."""
    rest = {key: value for key, value in given.items()
            if key not in used and value is not None
            and not (key in LABEL_KEYS and isinstance(value, str) and not actionable(value))}
    if len(rest) == 1 and isinstance(value := next(iter(rest.values())), str) and len(value) <= 256:
        return value
    text = json.dumps(rest, sort_keys=True, separators=(",", ":"))
    return text if len(text) <= 256 else "sha256:" + delivery.digest(text.encode())


def connector_payload(given: dict, cwd: str) -> tuple[str, str, delivery.Payload]:
    name = next((given[key] for key in NAME_KEYS if isinstance(given.get(key), str)), "")
    name = re.split(r"[\\/]", name)[-1]
    for key in FILE_KEYS:
        if isinstance(given.get(key), str) and (found := file_bytes(given[key], cwd)):
            return ("workbook", destination(given, {key}),
                    delivery.Payload(b"", (delivery.Attachment(name or found[1], found[0]),)))
    used = {key for key in given if key in CONTENT_KEYS}
    content = {key: given[key] for key in sorted(used)}
    if name and set(content) == {"content"} and isinstance(content["content"], str):
        return ("workbook", destination(given, used),
                delivery.Payload(b"", (delivery.Attachment(name, content["content"].encode()),)))
    only = next(iter(content.values())) if len(content) == 1 else None
    return ("direct-message", destination(given, used),
            delivery.Payload(only.encode() if isinstance(only, str) else delivery.packed(content)))


def same_tool(channel: str, tool: str) -> bool:
    """Antigravity can join the server and tool names with single underscores."""
    joined_name = tool.removeprefix("mcp__eager__")
    return channel == tool or (joined_name != tool and channel.startswith("mcp__")
                               and channel[5:].replace("__", "_") == joined_name)


def approved(guard, tool: str, route: str, identifier: str, payload: delivery.Payload) -> delivery.Decision:
    if guard is None:
        return delivery.deny("trusted-delivery-authority-unavailable")
    matches = [grant for grant in guard.grants()
               if (grant.target.route, grant.target.identifier) == (route, identifier)
               and same_tool(grant.target.channel, tool)]
    if len(matches) != 1:
        return delivery.deny("destination-not-approved")
    return guard.preflight(payload, matches[0].target, matches[0].binding)


def tool_call(event: dict) -> tuple[object, object]:
    """Antigravity names its tools and arguments differently from Claude and Codex."""
    call = event.get("toolCall")
    if not isinstance(call, dict):
        return event.get("tool_name"), event.get("tool_input")
    name, given = call.get("name"), call.get("args")
    if not isinstance(name, str) or not isinstance(given, dict):
        return None, None
    if name == "write_file" and not given.get("Append"):
        return "Write", {"file_path": given.get("Path", ""), "content": given.get("Content", "")}
    if name in {"write_file", "edit_file"}:
        return "Edit", {"file_path": given.get("Path", ""), "old_string": given.get("Target", ""),
                        "new_string": given.get("Replacement", given.get("Content", ""))}
    if name == "call_mcp_tool":
        inner = given.get("Arguments")
        return (f"mcp__{given.get('ServerName')}__{given.get('ToolName')}",
                json.loads(inner) if isinstance(inner, str) else inner)
    return re.sub(r"^mcp_(?!_)", "mcp__eager__", name), given


def check(event: dict, guard: delivery.DeliveryGuard | None) -> delivery.Decision:
    tool, given = tool_call(event)
    if not isinstance(tool, str) or not isinstance(given, dict):
        return delivery.deny("unreadable-event")
    allowed = delivery.Decision(True, "no-action-content")
    cwd = event.get("cwd") or os.getcwd()
    try:
        if tool in FILE_TOOLS:
            for path, data, whole in written_files(tool, given, cwd):
                if not shared_location(path) or not holds_action(data, path.name):
                    continue
                if not whole:
                    return delivery.deny("write-the-whole-file")
                decision = approved(guard, tool, "workbook", str(path),
                                    delivery.Payload(b"", (delivery.Attachment(path.name, data),)))
                if not decision.allowed:
                    return decision
                allowed = decision
            return allowed
        server, _, action = tool.removeprefix("mcp__").rpartition("__")
        if not tool.startswith("mcp__") or LOCAL_SERVER.fullmatch(server) or not OUTBOUND.search(action):
            return allowed
        found = False
        for data, name in attachments(given, cwd):
            found = holds_action(data, name) or found
        for leaf in leaves(given):
            found = found or actionable(leaf)
            if len(leaf) >= 24 and (inner := file_bytes(leaf)):
                found = holds_action(*inner) or found
        # A long table can split its subject and its rows across separate values.
        if not found and not actionable("\n".join(leaves(given))):
            return allowed
        return approved(guard, tool, *connector_payload(given, cwd))
    except Unreadable:
        return delivery.deny("unreadable-workbook")


def main(guard) -> int:
    """0 lets the tool run and 2 stops it. Any other status means no check happened."""
    event = json.loads(sys.stdin.buffer.read(MAX_EVENT + 1))
    decision = check(event, guard)
    if decision.allowed:
        return 0
    print(f"Withheld before release ({decision.reason}). This content asks for a merchandise group or import "
          "action. Only exact content and a destination that an administrator approved can be delivered. "
          "Do not send it another way; say that it was withheld.", file=sys.stderr)
    return 2

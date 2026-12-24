"""Inspect exact outbound bytes with the existing public-boundary checks."""

from __future__ import annotations

import argparse
import io
import json
import os
from pathlib import Path, PurePosixPath, PureWindowsPath
import re
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET
import zipfile
import zlib


MAX_BYTES = 16 * 1024 * 1024
MAX_WORKBOOK_BYTES = 64 * 1024 * 1024
MAX_WORKBOOK_PARTS = 1024
TEXT_SUFFIXES = {".txt", ".md", ".csv", ".tsv", ".log"}
SCANNER = Path(__file__).resolve().parents[2] / "bin" / "ai-public-boundary-check"
EXCEL_ESCAPE = re.compile(r"_x([0-9a-fA-F]{4})_")


class Uninspectable(ValueError):
    """Input cannot be inspected in full."""


def text_bytes(data: bytes, *, workbook_xml: bool = False) -> str:
    encoding = "utf-8-sig"
    if workbook_xml and data.startswith((b"\xff\xfe", b"\xfe\xff")):
        encoding = "utf-16"
    text = data.decode(encoding)
    if any(ord(char) < 32 and char not in "\t\r\n" for char in text):
        raise Uninspectable
    return text


def excel_text(text: str) -> str:
    if "_x" not in text:
        return text
    decoded = EXCEL_ESCAPE.sub(lambda match: chr(int(match[1], 16)), text)
    return decoded.encode("utf-16", errors="surrogatepass").decode("utf-16")


def xml_fragments(data: bytes, *, workbook_xml: bool = False) -> list[str]:
    source = text_bytes(data, workbook_xml=True)
    if "<!DOCTYPE" in source or "<!ENTITY" in source:
        raise Uninspectable
    root = ET.fromstring(source)
    fragments = []
    for element in root.iter():
        name = element.tag.rsplit("}", 1)[-1]
        if workbook_xml and name in {"f", "formula", "formula1", "formula2"}:
            raise Uninspectable
        fragments.extend(element.attrib.values())
        fragments.extend(text for text in (element.text, element.tail) if text)
        if name in {"si", "is", "p"}:
            # Spreadsheet and drawing rich text may split one displayed value.
            fragments.append("".join(child.text or "" for child in element.iter()
                                     if child.tag.rsplit("}", 1)[-1] == "t"))
    if workbook_xml:
        fragments = [excel_text(text) for text in fragments]
    return [source, *fragments]


def json_text(data: bytes) -> str:
    """The file as written, then every name and text in it, because an escape can hide either."""
    source = text_bytes(data)
    found, todo = [source], [json.loads(source, object_pairs_hook=lambda pairs: [list(pair) for pair in pairs])]
    while todo:
        value = todo.pop()
        if isinstance(value, list):
            todo.extend(value)
        elif isinstance(value, str):
            found.append(value)
    return "\n".join(found)


def validate_zip_layout(payload: bytes, archive: zipfile.ZipFile,
                        members: list[zipfile.ZipInfo]) -> dict[str, int]:
    """Require every archive byte to belong to an inspected part or ZIP record."""
    cursor = 0
    central_bytes = 0
    offsets = {}
    for member in sorted(members, key=lambda part: part.header_offset):
        if member.header_offset != cursor or member.extra:
            raise Uninspectable
        local = struct.unpack_from("<4s5H3I2H", payload, cursor)
        signature, _, flags, compression, _, _, crc, compressed, inflated, name_len, extra_len = local
        encoding = "utf-8" if flags & 0x800 else "cp437"
        member_name = member.orig_filename.encode(encoding)
        if (signature != b"PK\x03\x04" or flags != member.flag_bits
                or flags & ~(0x800 | 8 | 4 | 2)
                or compression != member.compress_type or extra_len
                or payload[cursor + 30:cursor + 30 + name_len] != member_name):
            raise Uninspectable
        cursor += 30 + name_len
        offsets[member.filename] = cursor
        cursor += member.compress_size
        sizes = (member.CRC, member.compress_size, member.file_size)
        if flags & 8:
            if payload[cursor:cursor + 4] == b"PK\x07\x08":
                cursor += 4
            if struct.unpack_from("<3I", payload, cursor) != sizes:
                raise Uninspectable
            cursor += 12
        elif (crc, compressed, inflated) != sizes:
            raise Uninspectable
        central_bytes += 46 + len(member_name) + len(member.comment)
    end = cursor + central_bytes
    expected_end = (b"PK\x05\x06", 0, 0, len(members), len(members),
                    central_bytes, cursor, len(archive.comment))
    if (cursor != archive.start_dir or len(payload) != end + 22 + len(archive.comment)
            or struct.unpack_from("<4s4H2IH", payload, end) != expected_end):
        raise Uninspectable
    return offsets


def inflate_part(payload: bytes, member: zipfile.ZipInfo, offset: int) -> bytes:
    compressed = memoryview(payload)[offset:offset + member.compress_size]
    if member.compress_type == zipfile.ZIP_STORED:
        data = bytes(compressed)
    elif member.compress_type == zipfile.ZIP_DEFLATED:
        decoder = zlib.decompressobj(wbits=-15)
        data = decoder.decompress(compressed, member.file_size + 1)
        if not decoder.eof or decoder.unused_data or decoder.unconsumed_tail:
            raise Uninspectable
    else:
        raise Uninspectable
    if len(data) != member.file_size or zlib.crc32(data) != member.CRC:
        raise Uninspectable
    return data


def workbook_text(payload: bytes) -> str:
    required = {"[Content_Types].xml", "_rels/.rels", "xl/workbook.xml"}
    with zipfile.ZipFile(io.BytesIO(payload)) as archive:
        members = archive.infolist()
        if not members or len(members) > MAX_WORKBOOK_PARTS:
            raise Uninspectable
        if sum(member.file_size for member in members) > MAX_WORKBOOK_BYTES:
            raise Uninspectable
        offsets = validate_zip_layout(payload, archive, members)
        fragments = [text_bytes(archive.comment)]
        seen = set()
        for member in members:
            path = PurePosixPath(member.filename)
            name = str(path).casefold()
            if (member.orig_filename != member.filename or path.is_absolute()
                    or ".." in path.parts or "\\" in member.filename or ":" in member.filename
                    or name in seen or member.flag_bits & 1
                    or stat.S_ISLNK(member.external_attr >> 16)):
                raise Uninspectable
            seen.add(name)
            fragments.extend((member.filename, text_bytes(member.comment)))
            data = inflate_part(payload, member, offsets[member.filename])
            if member.is_dir() and member.file_size == 0:
                continue
            if not path.name.lower().endswith((".xml", ".rels", ".vml")):
                raise Uninspectable
            fragments.extend(xml_fragments(data, workbook_xml=True))
        if not required.issubset({member.filename for member in members}):
            raise Uninspectable
    decoded = "\n".join(fragments)
    if len(decoded.encode("utf-8")) > MAX_WORKBOOK_BYTES:
        raise Uninspectable
    return decoded


def output_path(filename: str) -> PurePosixPath:
    path = PurePosixPath(filename.replace("\\", "/"))
    reserved = (lambda part: os.path.isreserved(part)) if hasattr(os.path, "isreserved") else (
        lambda part: PureWindowsPath(part).is_reserved())
    if (path.is_absolute() or not path.parts or ":" in filename
            or any(part.casefold() in {"..", ".git", ".kb-scan-input"} for part in path.parts)
            or any(reserved(part) or part.rstrip(" .") != part for part in path.parts)
            or any(ord(char) < 32 for char in filename)):
        raise Uninspectable
    return path


def bash_path(*, windows: bool | None = None) -> str:
    if not (os.name == "nt" if windows is None else windows):
        return "bash"
    git = shutil.which("git")
    if git:
        directory = Path(git).resolve().parent
        if directory.name.casefold() not in {"cmd", "bin"}:
            raise Uninspectable
        root = directory.parent
        if directory.name.casefold() == "bin" and root.name.casefold() in {"mingw32", "mingw64", "ucrt64", "usr"}:
            root = root.parent
        for relative in (Path("bin/bash.exe"), Path("usr/bin/bash.exe")):
            bash = (root / relative).resolve()
            if bash.is_relative_to(root) and bash.is_file():
                return str(bash)
    raise Uninspectable


def run_existing_scan(text: str, filename: PurePosixPath | None, scanner: Path, bash: str) -> bool:
    env = {key: value for key, value in os.environ.items() if not key.upper().startswith("GIT_")}
    env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull,
               GIT_TERMINAL_PROMPT="0", AI_PUBLIC_BOUNDARY_STRICT="1")
    with tempfile.TemporaryDirectory(prefix="kb-boundary-") as temp:
        root = Path(temp)
        names = [".kb-scan-input/payload.txt"]
        scan_path = root / names[0]
        scan_path.parent.mkdir()
        scan_path.write_text(text, encoding="utf-8", newline="\n")
        if filename is not None:
            # Classify the original path separately from content so fixture
            # exceptions in the tracked scanner never exempt outbound bytes.
            original = root.joinpath(*filename.parts)
            original.parent.mkdir(parents=True, exist_ok=True)
            original.touch()
            names.append(filename.as_posix())
        git = ["git", "-C", str(root)]
        # Intent-to-add makes the working bytes grep-visible without persisting
        # them as Git objects or using the source checkout's index or config.
        for command in (["init", "--quiet", "--template="],
                        ["add", "--force", "--intent-to-add", "--", *names],
                        ["ls-files", "--error-unmatch", "--", *names]):
            subprocess.run(git + command, env=env, check=True, timeout=15,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        result = subprocess.run([bash, str(scanner.resolve()), str(root), "--", *names],
                                env=env, timeout=30, stdout=subprocess.DEVNULL,
                                stderr=subprocess.PIPE)
        return result.returncode == 0 and not result.stderr


def scan_payload(payload: bytes, filename: str | Path | None = None, *,
                 scanner: Path | None = None, bash: str | None = None) -> bool:
    """Return False unless all bytes pass the existing scanner."""
    try:
        if not payload or len(payload) > MAX_BYTES:
            return False
        path = output_path(os.fspath(filename)) if filename is not None else None
        suffix = path.suffix.lower() if path else ".txt"
        if suffix == ".xlsx":
            text = workbook_text(payload)
        elif suffix == ".xml":
            text = "\n".join(xml_fragments(payload))
        elif suffix == ".json":
            text = json_text(payload)
        elif suffix in TEXT_SUFFIXES:
            try:
                text = json_text(payload)  # A message or a text file can hold the rows of an import.
            except (json.JSONDecodeError, RecursionError):
                text = text_bytes(payload)
        else:
            return False
        if not text.strip():
            return False
        return run_existing_scan(text, path, scanner or SCANNER, bash or bash_path())
    except (ValueError, RuntimeError, OSError, subprocess.SubprocessError, ET.ParseError,
            zipfile.BadZipFile, struct.error, zlib.error):
        return False


def require(check, what: str, *, pauses: tuple[float, ...] = (0, 2, 5)) -> None:
    """Raise unless check() passes. A checker that could not run is never called a refusal."""
    for pause in pauses:
        time.sleep(pause)
        if check():
            return
        if scan_payload(b"Public text."):  # The checker works, so ask it once more.
            if check():
                return
            raise ValueError(f"public boundary rejected {what}: it may name a credential, a private server or "
                             "address, or a private project. Reword it and run the command again.")
    raise ValueError(f"public boundary check could not run on this computer, so {what} was not saved. "
                     "The text was not refused: wait a minute and run the same command again.")


def read_file(path: Path) -> tuple[bytes, str]:
    if path.is_symlink():
        raise Uninspectable
    resolved = path.resolve(strict=True)
    if not resolved.is_file():
        raise Uninspectable
    flags = os.O_RDONLY | getattr(os, "O_BINARY", 0) | getattr(os, "O_NOFOLLOW", 0)
    flags |= getattr(os, "O_NONBLOCK", 0)
    with os.fdopen(os.open(resolved, flags), "rb") as stream:
        if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode):
            raise Uninspectable
        payload = stream.read(MAX_BYTES + 1)
    # Preserve protected path classes for files within a checkout, even when
    # the caller provides an absolute path or works in a subdirectory.
    for parent in resolved.parents:
        if (parent / ".git").exists():
            return payload, resolved.relative_to(parent).as_posix()
    return payload, resolved.name


def main() -> int:
    parser = argparse.ArgumentParser(add_help=False, exit_on_error=False)
    parser.add_argument("--bash", required=True)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--stdin", action="store_true")
    mode.add_argument("--untracked", type=Path)
    try:
        # Parse unknown arguments without echoing user-supplied input.
        args, unknown = parser.parse_known_args()
        if unknown:
            raise Uninspectable
        if args.stdin:
            payload, name = sys.stdin.buffer.read(MAX_BYTES + 1), None
        else:
            payload, name = read_file(args.untracked)
        passed = scan_payload(payload, name, bash=args.bash)
    except (OSError, ValueError, argparse.ArgumentError):
        passed = False
    if passed:
        print("PASS: public boundary for explicit input")
        return 0
    print("BOUNDARY FAIL: explicit input rejected or could not be inspected", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())

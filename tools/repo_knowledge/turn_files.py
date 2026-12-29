"""Did this turn really create or change an import or workbook file?

The completion hook asks when a command's text or output reads like an import.
A mention is not a file, so this looks at the files themselves: those the
command, its script or its output names, and the working folder. It never says
"nothing changed" when a named file cannot be settled or time runs out.
"""

from __future__ import annotations

from collections import deque
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

from tools.repo_knowledge import before_tool, receiver
from tools.repo_knowledge.capture import sha

# DOUBT: a mention that could not be settled, or no time left. The reply then decides.
NOTHING, FOUND, UNKNOWN, REQUEST, DOUBT = 0, 3, 4, 5, 6
MAX_JUDGED = 8  # files one reply can be cleared for
DELIVERED = re.compile(r"(?i)\b(?:sent|e-?mailed|uploaded|delivered|submitted|posted|shared(?![\s-]?(?:db|database|rule))|imported|published)\b")
# A denial ends with its sentence and at a new subject. It crosses a comma only inside a list, as in
# "not uploaded, sent or imported".
UNDELIVERED = re.compile(r"(?i)\b(?:not|nothing|never|no|none|without|isn't|wasn't|hasn't|haven't|before|until|to be|be)\b"
                         r"(?:[ \t*_`'\"-]*[ \t*_`'\"](?!(?:i|we|and|but|so|then)\b)(?:(?:saved|changed|installed|merged|committed|pushed"
                         r"|sent|e-?mailed|uploaded|delivered|submitted|posted|shared|imported|published),|\w+)){0,3}"
                         r"(?!\s+-\s)[ \t*_`'\"]+$")
ELSEWHERE = re.compile(r"(?i)[\w.~-][/\\]|[/\\][\w.~-]|\b(?:folders?|director(?:y|ies)|node_modules|te?mp)\b|\]\(\s*[^)\s#]")
BUDGET, QUIET_BUDGET = 5.0, 3.0  # seconds; the client drops the hook's answer after 15
SUFFIXES = tuple(sorted(before_tool.IMPORT_FILES))
TABLES = before_tool.IMPORT_FILES - {".json"}
EXTENSION = r"\.(?:xlsx|xlsm|xlsb|xls|csv|tsv|json)(?![\w.]*\w)"
NAMED = re.compile(rf"""(?i)"([^"\n<>|]*?\w{EXTENSION})"|'([^'\n<>|]*?\w{EXTENSION})'"""
                   rf"""|([^\s"'<>|;&()\[\],=`]*\w{EXTENSION})""")
PLACE = re.compile(r"""(?:(?<=[\s"'=(])|^)((?:[A-Za-z]:[\\/]|~?/|\\\\)[^\s"'<>|;&()`]*)""", re.M)
WORD = re.compile(r"""[^\s"'<>|;&()`]+""")
IMPORT_NAME = re.compile(r"(?i)(?<![A-Za-z0-9])(?:ColdLion|MG\d*|buyer|unattended)[ _-]*"
                         r"(?:requests?|assignments?|changes?|imports?|uploads?|exports?)")
# Beside a file name, these say that a file was made.
MADE = re.compile(IMPORT_NAME.pattern[4:] + r"|\b(?:wrote|writ\w+|sav\w+|creat\w+|export\w*|generat\w+|output)\b", re.I)
SKIP = {".git", "node_modules"}
# The folder a client gives a session for its own working files. No reader is sent there.
SCRATCH = re.compile(r"(?i)[\\/]claude(?:-\d+)?[\\/](?:.+[\\/])?scratchpad[\\/]")
PROSE = {".md", ".txt", ".log", ".html", ".pdf", ".docx"}  # read, never run


SERVER = re.compile(r"[\\/]{2}[\w.-]+[\\/]+[\w$]")


# Text in a command that is not itself a command line: a program or a message given to one, and
# what a search looks for. A name there may be a piece of a name, or no file of this turn.
INSIDE = re.compile(r"(?ms)<<-?[ \t]*[\"']?(\w+)[\"']?([^\n]*)\n.*?(?:^\s*\1\b|\Z)|"
                    r"""\b(?:grep|rg)\b(?:(?<![^\s])[12]?>>?[ \t]*(?:/dev/null|&[12])(?=$|[\s;&|)])|[^;&|>\n'"\\]|\\.|'[^']*'|"(?:[^"\\]|\\.)*")*""")


def far(place: str) -> str:
    """Does this text name another computer? "/\\n/g" is a pattern in a program and could only just be one."""
    return "" if not SERVER.match(place) else "maybe" if re.match(r"/\\[a-z]/", place) else "yes"


def server(path) -> bool:
    """Windows signs in to the server a path names as soon as it looks there, so such a path is never opened."""
    return os.name == "nt" and str(path).replace("/", "\\").startswith("\\\\")


class Late(Exception):
    pass


def changed_at(path: str) -> tuple[float, float]:
    """When the file or its name last changed, and when it may have.

    A copy or rename can keep an old modified time. On Windows a copy over an
    existing file can keep every time but the last one it was opened.
    """
    if os.name != "nt":
        return (os.lstat(path).st_ctime,) * 2
    import ctypes
    from ctypes import wintypes
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.CreateFileW.restype = wintypes.HANDLE
    kernel.CreateFileW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p,
                                   wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE]
    kernel.GetFileInformationByHandleEx.argtypes = [wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD]
    kernel.CloseHandle.argtypes = [wintypes.HANDLE]
    handle = kernel.CreateFileW(path, 0x80, 7, None, 3, 0x02200000, None)  # read attributes, share everything
    if handle == wintypes.HANDLE(-1).value:
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        times = (ctypes.c_longlong * 5)()  # created, accessed, written, changed, attributes
        if not kernel.GetFileInformationByHandleEx(handle, 0, times, ctypes.sizeof(times)):
            raise ctypes.WinError(ctypes.get_last_error())
    finally:
        kernel.CloseHandle(handle)
    sure = max(times[0], times[3]) / 1e7 - 11644473600
    return sure, max(sure, times[1] / 1e7 - 11644473600)


class Turn:
    def __init__(self, start: float, budget: float):
        self.start, self.deadline = start, time.monotonic() + budget

    def changed(self, path: str) -> str:
        if time.monotonic() > self.deadline:
            raise Late
        sure, maybe = changed_at(path)
        if sure >= self.start and os.name == "nt" and before_tool.shared_location(Path(path)):
            # A sync service moves a file's change time without writing it. A file that is new here,
            # or was moved here, also changes its folder.
            file = os.stat(path)
            born = getattr(file, "st_birthtime", file.st_ctime)
            if max(file.st_mtime, born, os.stat(Path(path).parent).st_mtime) < self.start:
                return "maybe"
        return "changed" if sure >= self.start else "maybe" if maybe >= self.start else "same"

    def tree(self, folder: str, deep: bool = True):
        """Import and workbook files in a folder that changed in this turn."""
        todo = deque([folder])
        while todo:
            if time.monotonic() > self.deadline:
                raise Late
            try:
                with os.scandir(todo.popleft()) as entries:
                    for entry in entries:
                        if entry.is_dir(follow_symlinks=False):
                            if deep and entry.name not in SKIP and not os.path.isjunction(entry.path):
                                todo.append(entry.path)
                        elif entry.name.lower().endswith(SUFFIXES) and self.changed(entry.path) == "changed":
                            yield entry.path
            except FileNotFoundError:
                continue


def committed_before(path: str, start: float) -> bool:
    """A checkout or pull brings files that someone committed earlier.

    The folder may hold a repository nobody trusts, and its settings can name programs. So git only reads
    history here: nothing that runs a filter, a monitor, a signature check or a download.
    """
    def git(*args):
        return subprocess.run(["git", "-C", str(Path(path).parent), "--no-optional-locks", "-c", "core.fsmonitor=false",
                               "-c", "log.showSignature=false", *args, "--", Path(path).name], capture_output=True, timeout=3,
                              env={**os.environ, "GIT_NO_LAZY_FETCH": "1", "GIT_ALLOW_PROTOCOL": "none",
                                   "GIT_LITERAL_PATHSPECS": "1"}).stdout
    try:
        when = git("log", "-1", "--no-ext-diff", "--no-textconv", "--format=%ct").strip()
        if not when or int(when) >= start:
            return False
        saved, data = git("ls-tree", "HEAD").split()[2].decode(), Path(path).read_bytes()
        # A checkout on Windows may have changed the line endings.
        return any(hashlib.new("sha256" if len(saved) == 64 else "sha1", b"blob %d\0" % len(text) + text).hexdigest() == saved
                   for text in (data, data.replace(b"\r\n", b"\n")))
    except (OSError, ValueError, IndexError, subprocess.SubprocessError):
        return False


def importing(path: str, start: float) -> bool:
    """The file itself is an import: by its name, or by an action inside it."""
    try:
        acts = bool(IMPORT_NAME.search(Path(path).name)) or before_tool.holds_action(
            *(before_tool.file_bytes(os.path.abspath(path)) or (b"", "")))
    except before_tool.Unreadable:
        acts = False
    return acts and not committed_before(path, start)


def program_text(command: str, folders: list[str]) -> str:
    """The text of every script the command names."""
    found = []
    for word in set(WORD.findall(command)):
        for folder in folders:
            try:
                path = before_tool.native(word, folder)
                if path.suffix.lower() in {*SUFFIXES, *PROSE} or server(path) or not path.is_file():
                    continue
                if path.stat().st_size < 1_000_000:
                    found.append(path.read_bytes().decode("utf-8", "replace"))
                    break
            except (OSError, ValueError):
                continue
    return "\n".join(found)


def names(text: str):
    for line in text.splitlines():
        for match in NAMED.finditer(line):
            if re.search(r"(?<!<)<\s*$", line[:match.start()]):
                continue  # read as input
            yield next(filter(None, match.groups())), line


def settle(turn: Turn, name: str, folders: list[str]) -> tuple[str, str]:
    """(changed, same, maybe, missing, unclear, or server for another computer) and the path."""
    name = os.path.expandvars(name)
    if name.startswith(("\\\\", "//")):
        return "server", ""
    if re.search(r"[*?{}$%]", name):
        return "unclear", ""
    state = "missing"
    for folder in folders:
        try:
            path = before_tool.native(name, folder)
            if server(path):
                return "server", ""
            if path.is_file():
                if os.path.realpath(path).startswith("\\\\"):
                    return "server", ""  # another computer's clock
                answer = turn.changed(str(path))
                if answer == "changed":
                    return answer, str(path)
                if answer == "maybe" and (path.suffix.lower() in TABLES or importing(str(path), turn.start)):
                    return "maybe", ""
                state = "same"
        except (OSError, ValueError):
            return "unclear", ""
    return state, ""


def note(line: str) -> None:
    """For the end of the turn: a digest of the path that was found, or that something stayed unknown."""
    if record := os.environ.get("AI_KB_TURN_RECORD"):
        with open(record, "a", encoding="ascii") as stream:
            stream.write(line + "\n")


def mark(path: str) -> str:
    return sha(os.path.normcase(os.path.realpath(path)).encode("utf-8", "surrogatepass"))


def judge(event: dict, start: float, worded: bool) -> int:
    """worded: the text already reads like an import, so doubt means a hold."""
    found: set[str] = set()
    answer = look(event, start, worded, found)
    if not SCRATCH.search(os.path.join(event.get("cwd") or os.getcwd(), "")):
        scratch = {path for path in found if SCRATCH.search(path)}
        found -= scratch
        answer = answer or (DOUBT if scratch else NOTHING)
    for path in found:
        note(mark(path))
    if answer in {UNKNOWN, DOUBT}:
        note("unknown")
    return FOUND if found else answer


def look(event: dict, start: float, worded: bool, found: set[str]) -> int:
    given, answer = event.get("tool_input"), event.get("tool_response")
    given = given if isinstance(given, dict) else {}
    cwd = event.get("cwd") or os.getcwd()
    target = given.get("file_path") or given.get("notebook_path")
    if event.get("tool_name") in before_tool.FILE_TOOLS and target:
        path = str(before_tool.native(target, cwd))
        if not path.lower().endswith(SUFFIXES):
            return NOTHING
        if worded or importing(path, start):
            found.add(path)
        return NOTHING
    if event.get("tool_name") == "apply_patch":
        text = next((value for key in ("command", "input", "patch") if isinstance(value := given.get(key), str)), "")
        result = NOTHING
        for name, moved, _, _ in before_tool.patched_files(text):
            path = str(before_tool.native(moved or name, cwd))
            if not path.lower().endswith(SUFFIXES):
                continue
            if server(path):
                result = UNKNOWN
            elif worded or importing(path, start):
                found.add(path)
        return result
    command = "\n".join(value for value in (given.get("command"), given.get("cmd"), target) if isinstance(value, str))
    answer = answer.values() if isinstance(answer, dict) else [answer]
    output = "\n".join(value for value in answer if isinstance(value, str))
    turn, folders, unknown, doubt = Turn(start, BUDGET), [cwd], False, False
    try:
        for place in PLACE.findall(command):
            path = before_tool.native(place, cwd)
            if server(path):
                unknown |= far(place) == "yes"
                doubt |= far(place) == "maybe"
            elif path.is_dir() and str(path) not in folders:
                folders.append(str(path))
        program, line_names = program_text(command, folders), {name for name, _ in names(INSIDE.sub(r" \2\n", command))}
        for text, own in ((command, True), (program, True), (output, False)):
            for name, line in names(text):
                state, path = settle(turn, name, folders)
                if state == "changed" and (worded or importing(path, start)):
                    found.add(path)
                # A pattern names no file by itself: the folders are searched below.
                pattern = re.search(r"[*?{}]", name) and "$" not in name
                if state in {"maybe", "missing", "unclear", "server"} and not pattern and (own or MADE.search(line)):
                    # Only a name on the command line itself says which file was meant.
                    if state == "server" or state != "maybe" and text is command and name in line_names:
                        unknown = True
                    doubt = True
        if not worded:
            return UNKNOWN if found and doubt else NOTHING
        places = PLACE.findall(program + "\n" + output)
        distant = {far(place) for place in places} if os.name == "nt" else set()
        if unknown or "yes" in distant:
            return UNKNOWN
        doubt |= "maybe" in distant
        beside = {str(path.parent) for place in places if not server(path := before_tool.native(place, cwd))}
        home = [str(Path.home() / name) for name in ("Desktop", "Documents", "Downloads")]
        for folder, deep in [(item, True) for item in (*folders, *home)] + [(item, False) for item in beside]:
            for path in turn.tree(folder, deep) if os.path.isdir(folder) else ():
                table = Path(path).suffix.lower() in TABLES and not committed_before(path, start)
                if table or importing(path, start):
                    found.add(path)
    except Late:
        return UNKNOWN if unknown else DOUBT
    except (OSError, ValueError):
        return UNKNOWN
    return DOUBT if doubt else NOTHING


def quiet(event: dict, start: float) -> int:
    """A program that said nothing: only a real import in the working folder counts."""
    try:
        for path in Turn(start, QUIET_BUDGET).tree(event.get("cwd") or os.getcwd()):
            if importing(path, start):
                note(mark(path))
                return FOUND
    except (Late, OSError, ValueError):
        return UNKNOWN
    return NOTHING


def unsafe(message: str, acts: bool) -> bool:
    """The reply asks for something itself, or says that something was delivered."""
    if (acts or before_tool.actionable(message, chat=True)) and not receiver.shown_rows_pass(message):
        return True
    return any(not UNDELIVERED.search(message[:found.start()]) for found in DELIVERED.finditer(message))


def all_valid(message: str, cwd: str, start: float, seen: list[str], *, acts: bool, hint: bool) -> bool:
    """Every merchandise file this turn really changed is one Item Master's checker accepts.

    Anything unclear is a no. A yes only ends the turn quietly: it permits no delivery.
    """
    if "unknown" in seen or unsafe(message, acts):
        return False
    turn, files, changed = Turn(start, QUIET_BUDGET), {}, False
    try:
        folders = [(cwd, True)] + [(str(Path.home() / name), True) for name in ("Desktop", "Documents", "Downloads")]
        for name, _ in names(message):
            raw = name.strip("*[]()")
            state, path = settle(turn, raw, [cwd])
            if state in {"maybe", "missing", "unclear", "server"}:
                return False
            path = path or str(before_tool.native(os.path.expandvars(raw), cwd))
            folders.append((str(Path(path).parent), False))
            if state == "changed" or importing(path, 0):
                files[mark(path)] = path
        for place in PLACE.findall(message):
            path = before_tool.native(place.rstrip(".,;:"), cwd)
            if not server(path):
                folders.append((str(path), False))
            elif SERVER.match(place):
                return False
        for folder, deep in dict.fromkeys(folders):
            for path in turn.tree(folder, deep) if os.path.isdir(folder) else ():
                data, name = before_tool.file_bytes(path) or (b"", "")
                acting = before_tool.holds_action(data, name)  # Unreadable is a no.
                if mark(path) in seen or (acting or IMPORT_NAME.search(name)) and not committed_before(path, start):
                    files[mark(path)] = path
        if not files or len(files) > MAX_JUDGED or not set(seen) <= set(files):
            return False
        for path in files.values():
            changed |= turn.changed(path) == "changed"
            data = Path(path).read_bytes()
            # A synced folder is a delivery, which only a receipt can clear.
            if (os.path.islink(path) or before_tool.shared_location(Path(path))
                    or not receiver.file_valid(Path(path).name, data) or Path(path).read_bytes() != data):
                return False
    except (Late, OSError, ValueError, subprocess.SubprocessError, KeyError, TypeError):
        return False
    rest = message
    for path in files.values():
        rest = re.sub(r"[\w:~./\\-]*" + re.escape(Path(path).name), " ", rest)
    return changed and not (hint and ELSEWHERE.search(rest))


def only_existing(message: str, cwd: str, start: float, seen: list[str], *, hint: bool, ran: bool) -> bool:
    """A marked answer that only names files existing unchanged before this turn."""
    if not start or seen or any(far(place) for place in PLACE.findall(message)):
        return False
    allowed = {"same"} if ran else {"same", "maybe"}
    turn, named = Turn(start, QUIET_BUDGET), []
    try:
        for name, _ in names(message):
            raw = name.strip("*[]()")
            state, _ = settle(turn, raw, [cwd])
            if state not in allowed:
                return False
            named.append(Path(raw).name)
    except (Late, OSError, ValueError):
        return False
    if not named:
        return False
    if hint:
        rest = message
        for base in named:
            rest = re.sub(r"[\w:~./\\-]*" + re.escape(base), " ", rest)
        if ELSEWHERE.search(rest):
            return False
    return True


def turn_passes(message: str) -> bool:
    """The end of a turn, as bin/ai-completion-check-hook describes it."""
    record, stamp = Path(os.environ.get("AI_KB_TURN_RECORD") or os.devnull), os.environ.get("AI_KB_TURN_START")
    try:
        start = os.stat(stamp).st_mtime if stamp else 0
        seen = record.read_text(encoding="ascii").split() if record.is_file() else []
    except (OSError, ValueError):
        return False
    cwd = os.environ.get("AI_KB_TURN_CWD") or os.getcwd()
    hint = os.environ.get("AI_KB_TURN_HINT") == "1"
    if os.environ.get("AI_KB_AGENT_EXISTING") == "1" and only_existing(
        message, cwd, start, seen, hint=hint, ran=os.environ.get("AI_KB_TURN_RAN") == "1"
    ):
        return True
    return bool(start) and all_valid(message, cwd, start, seen,
                                     acts=os.environ.get("AI_KB_REPLY_ACTS") == "1", hint=hint)


def main(stamp: str, mode: str) -> int:
    event = json.loads(sys.stdin.buffer.read(before_tool.MAX_EVENT + 1))
    try:
        start = os.stat(stamp).st_mtime
    except OSError:
        start = 0.0
        if mode not in {"reply", "stop"}:
            return UNKNOWN
        mode = "reply"
    if mode not in {"reply", "stop"}:
        return judge(event, start, mode == "worded")
    # The end of a turn. A program that said nothing is looked for even when the reply is a
    # request or a row, because an accepted row says nothing about a file.
    message = event.get("last_assistant_message")
    asked = isinstance(message, str) and before_tool.worded(message, chat=True)
    files = quiet(event, start) if mode == "stop" else NOTHING
    return REQUEST if asked and files != FOUND else files

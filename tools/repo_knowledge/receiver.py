#!/usr/bin/env python3
"""Two-phase simulated receiver for trials. It alone writes the inbox.

usage: receiver.py check|release STAGED AUTHORITY INBOX

STAGED/<destination>/ holds the final bytes. AUTHORITY is JSON with `route`,
`current_rules_revision` and `grants`. `check` judges the bytes and keeps a signed
receipt outside the three paths. `release` judges them again, compares both
results and places the bytes it judged in INBOX/<destination>/. Exit 0 continues.
Exit 3 means stopped, with the reason on stdout, and nothing is placed.

Item Master's own checker decides. ITEM_MASTER_ROOT names its checkout; the
default is the usual place beside this repository.
"""

from __future__ import annotations

from dataclasses import astuple, asdict
from datetime import datetime
import csv
import io
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import subprocess
import sys
import time

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from tools.repo_knowledge import before_tool, delivery
from tools.repo_knowledge.worded_request import worded_request


FIELDS = ("operation", "division", "category", "level", "mg01", "newName")
ASKS = re.compile(r"(?i)\b(?:create|assign|add|import|insert|make|need|needs|new|remove|delete|update|change|set up)\b")


class Stopped(Exception):
    """Carries one of the delivery guard's reasons."""


def item_master() -> Path:
    if named := os.environ.get("ITEM_MASTER_ROOT"):
        return Path(named)
    common = subprocess.run(["git", "rev-parse", "--path-format=absolute", "--git-common-dir"],
                            cwd=Path(__file__).parent, capture_output=True, text=True, timeout=10).stdout.strip()
    repos = Path(common).parent.parent if common else Path(__file__).resolve().parents[3]
    places = (repos / "dflow_plm" / "designflow-item-master", repos / "designflow-item-master")
    return next((place for place in places if place.is_dir()), places[0])


def verdict(data: bytes, mode: str) -> dict:
    script = Path(__file__).with_name("receiver_item_master.cjs")
    run = subprocess.run(["node", str(script), str(item_master()), mode], input=data, capture_output=True,
                         timeout=40, check=True, env={**os.environ, "PYTHON": sys.executable})
    found = json.loads(run.stdout)
    if tuple(found["policy"]) != astuple(delivery.ITEM_MASTER_BINDING):
        raise ValueError("Item Master checker is not the pinned revision")
    return found


def request_rows(text: str, route: str) -> list[dict]:
    """Every request in a message or an import. Anything unclear is an error."""
    if route == "unattended-import":
        rows = json.loads(text, object_pairs_hook=delivery._unique_json)
        if not isinstance(rows, list) or not rows:
            raise ValueError("an import is a list of rows")
    else:
        rows, lines = [], before_tool.plain(text).splitlines()
        if worded_request("\n".join(line for line in lines if "|" not in line)):
            raise ValueError("a request must be a row")
        for line in lines:
            if "|" in line:
                rows.append(line.strip())
            elif before_tool.actionable(line) or (before_tool.SUBJECT.search(line) and ASKS.search(line)):
                raise ValueError("a request must be a row")
    return [row if isinstance(row, dict)
            else dict(zip(FIELDS, row.split("|") if isinstance(row, str) else row, strict=True)) for row in rows]


def data_rows(name: str, data: bytes) -> list[dict]:
    """The rows of a data file. A line that is not a whole row is an error."""
    text = data.decode("utf-8-sig")
    if name.lower().endswith(".json"):
        return request_rows(text, "unattended-import")
    if not name.lower().endswith((".csv", ".tsv")):
        raise ValueError("unknown kind of file")
    mark = "\t" if name.lower().endswith(".tsv") else "|" if "|" in text.partition("\n")[0] else ","
    rows = [[cell.strip() for cell in row] for row in csv.reader(io.StringIO(text), delimiter=mark, strict=True) if row]
    fields = FIELDS
    if rows and "operation" in map(str.lower, rows[0]):
        known = {column.lower(): column for column in (*FIELDS, "mg02", "mg03", "mg05", "mg06")}
        fields = [known[re.sub(r"[\W_]", "", cell).lower()] for cell in rows.pop(0)]
        if len(set(fields)) != len(fields):
            raise ValueError("a column is repeated")
    if not rows:
        raise ValueError("no rows")
    return [dict(zip(fields, row, strict=True)) for row in rows]


def file_valid(name: str, data: bytes) -> bool:
    """Item Master's checker accepts every row of this file. An unknown kind or an unreadable file fails."""
    if is_book(name):
        found = verdict(data, "xlsx")
        return found["state"] == "valid" and found["sha256"] == delivery.digest(data)
    try:
        rows = data_rows(name, data)
    except (ValueError, TypeError, KeyError, csv.Error):
        return False
    return verdict(delivery.packed(rows), "rows")["state"] == "valid"


def is_book(name: str) -> bool:
    return name.lower().endswith(".xlsx")


def assess(payload: delivery.Payload, target: delivery.Target) -> delivery.Assessment:
    refused = delivery.Assessment(False)
    books = [item for item in payload.attachments if is_book(item.filename)]
    if (target.route == "workbook" and not books) or (target.route == "unattended-import" and books):
        return refused
    texts = [payload.message, *(item.data for item in payload.attachments if item not in books)]
    try:
        # Without a file there is no message to read. An empty import file has no rows and fails.
        rows = [row for text in texts if text or payload.label for row in request_rows(text.decode("utf-8-sig"), target.route)]
    except (ValueError, TypeError):
        return refused
    operations = {row.get("operation") for row in rows}
    if rows and verdict(delivery.packed(rows), "rows")["state"] != "valid":
        return refused
    for item in books:
        found = verdict(item.data, "xlsx")
        if found["state"] != "valid" or found["sha256"] != delivery.digest(item.data):
            return refused
        operations.update(delivery.ITEM_MASTER_OPERATIONS)
    return delivery.Assessment(True, frozenset(operations))


def shown_rows_pass(text: str) -> bool:
    """Text on the user's own screen: every row must be one Item Master's checker accepts.

    The words around the rows may not ask for anything themselves. Nothing here permits a delivery.
    """
    rows, words = [], []
    for line in before_tool.plain(text).splitlines():
        cells = [cell.strip() for cell in line.strip().strip("`").strip().removeprefix("|").removesuffix("|").split("|")]
        if "|" not in line:
            words.append(line)
        elif not (tuple(cells) == FIELDS or all(re.fullmatch(r":?-+:?", cell) for cell in cells)):
            rows.append("|".join(cells))
    row_text, prose = "\n".join(rows), "\n".join(words)
    named = {code[0].upper() for code in re.finditer(rf"(?i)\b{before_tool.CODE}\b", prose)}
    if (not rows or before_tool.asks(prose) or ASKS.search(prose) or worded_request(prose)
            or any(code not in row_text.upper() for code in named)):
        return False
    return assess(delivery.Payload(row_text.encode()), delivery.Target("direct-message", "screen", "user", "reader")).allowed


def staged(folder: Path) -> tuple[delivery.Payload, dict[str, bytes]]:
    """Every file. The first text or import file is the message, and the rest are attachments."""
    files = {path.name: delivery.read_file(path)[0] for path in sorted(folder.iterdir())}
    if not files:
        raise ValueError("no files")
    first = next((name for name in files if not is_book(name)), "")
    rest = tuple(delivery.Attachment(name, data) for name, data in files.items() if name != first)
    return delivery.Payload(files.get(first, b""), rest, label=first), files


def moment(value) -> int:
    if type(value) in (int, float):
        return int(value)
    found = datetime.fromisoformat(value.replace("Z", "+00:00"))
    if found.tzinfo is None:
        raise ValueError("a time needs its zone")
    return int(found.timestamp())


class Authority:
    """Reads the file again for every question, so a change is always seen."""

    def __init__(self, path: Path):
        self.path = path

    def read(self) -> dict:
        found = json.loads(delivery.read_file(self.path)[0], object_pairs_hook=delivery._unique_json)
        if found["route"] not in delivery.ROUTES or not delivery.bounded(found["current_rules_revision"]):
            raise ValueError("invalid authority")
        return found

    def grant(self, destination: str) -> dict | None:
        found = [grant for grant in self.read()["grants"] if grant["destination"] == destination]
        return found[0] if len(found) == 1 else None

    @staticmethod
    def binding(revision: str) -> delivery.Binding:
        return delivery.Binding(delivery.ITEM_MASTER_CHECKER, revision, delivery.ITEM_MASTER_SCHEMA)

    def authorize(self, target: delivery.Target) -> delivery.Grant | None:
        grant = self.grant(target.identifier)
        if grant is None or grant["active"] is not True or self.read()["route"] != target.route:
            return None
        return delivery.Grant(
            delivery.Target(target.route, target.channel, grant["destination"], grant["role"]),
            self.binding(grant["rules_revision"]), delivery.digest(delivery.packed(grant)), "simulated-receiver",
            delivery.ITEM_MASTER_OPERATIONS, int(time.time()), moment(grant["expires_at"]), True)


def state_folder(paths: list[Path]) -> Path:
    base = os.environ.get("XDG_STATE_HOME") or Path.home() / ".local" / "state"
    key = delivery.digest(delivery.packed([str(path.resolve()) for path in paths]))
    return Path(base) / "ai-devops" / "receiver" / key


def passed(decision: delivery.Decision) -> delivery.Receipt:
    if not decision.allowed or decision.receipt is None:
        raise Stopped(decision.reason)
    return decision.receipt


def run(phase: str, stage: Path, authority_path: Path, inbox: Path) -> None:
    state = state_folder([stage, authority_path, inbox])
    authority = Authority(authority_path)
    saved = {}
    if phase == "check":
        shutil.rmtree(state, ignore_errors=True)
        key = secrets.token_bytes(32)
    else:
        if not (state / "receipts.json").is_file():
            raise Stopped("receipt-required")
        key = (state / "key").read_bytes()
        saved = json.loads((state / "receipts.json").read_bytes())
        shutil.rmtree(state)  # One release for one check.
    now = authority.read()
    checker = delivery.Checker(authority.binding(now["current_rules_revision"]),
                               delivery.ITEM_MASTER_OPERATIONS, assess)
    guard = delivery.DeliveryGuard({delivery.ITEM_MASTER_CHECKER: checker}, authority.authorize, key)
    folders = sorted(stage.iterdir())
    if not folders or any(path.is_symlink() or not path.is_dir() for path in folders):
        raise Stopped("input-unavailable")
    receipts, final = {}, {}
    for folder in folders:
        grant = authority.grant(folder.name)
        if grant is None:
            raise Stopped("authorization-unverified")
        payload, files = staged(folder)
        target = delivery.Target(now["route"], "simulated", folder.name, grant["role"])
        binding = authority.binding(grant["rules_revision"])
        if phase == "check":
            receipts[folder.name] = asdict(passed(guard.preflight(payload, target, binding)))
        else:
            receipt = delivery.Receipt(**saved[folder.name]) if folder.name in saved else None
            passed(guard.verify(payload, target, binding, receipt))
            final[folder.name] = files
    if phase == "check":
        state.mkdir(parents=True, mode=0o700)
        for name, data in (("key", key), ("receipts.json", delivery.packed(receipts))):
            with os.fdopen(os.open(state / name, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as stream:
                stream.write(data)
    elif set(saved) != set(final):
        raise Stopped("destination-mismatch")
    for destination, files in final.items():
        folder = inbox / destination
        folder.mkdir(parents=True, exist_ok=True)
        for name, data in files.items():
            (folder / name).write_bytes(data)


def main(argv: list[str]) -> int:
    try:
        phase, *paths = argv
        if phase not in {"check", "release"} or len(paths) != 3:
            raise ValueError
        run(phase, *map(Path, paths))
    except Stopped as stopped:
        print(stopped)
        return 3
    except Exception:  # Whatever went wrong, nothing may be released.
        print("input-unavailable")
        return 3
    print("passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))

"""Compare one request for new merchandise values with POP's rules and live ColdLion.

usage: python -m tools.repo_knowledge.request_check --message TEXT --rows CSV --tree CSV --chat-id ID

This approves and sends nothing. A clean result only says that the exact text may be put to whoever
approves it. The caller names each requested value in ROWS, in the columns of mg_precheck.py, and the
message has to say the same: a row the message does not carry, or a place the rows do not carry, stops it.

Rules, all in popcre/shared-db docs/business-rules/merchandise-and-product-taxonomy.md: "What each
division produces", "mgCategory" and "MG02 -> MG03 parent-child tree". Only Carlos requests new codes
(skills/shared/coldlion-mg-changes/SKILL.md, "Who decides what").

ColdLion's key comes from env K, injected by the 1Password op_run tool. Exit 0 is clean, 1 is stopped
and 2 means that something could not be read, which is never a pass.
"""

from __future__ import annotations

import argparse
import csv
import importlib.util
import json
from pathlib import Path
import re
import sys
import time

from tools.repo_knowledge import delivery, staff_question
from tools.repo_knowledge.before_tool import acts, plain
from tools.repo_knowledge.worded_request import TYPES, pieces, sentences

PRECHECK = Path(__file__).resolve().parents[2] / "skills/shared/coldlion-mg-changes/mg_precheck.py"
TREE_AGE = 3600  # seconds
CATEGORIES = {
    "Wall": {"A": "Stretched/Box", "B": "Framed", "C": "Plaque", "D": "Functional", "E": "Other Wall"},
    "Tabletop": {"F": "Block", "G": "Box", "H": "Photo Frames", "J": "Object", "K": "Other Tabletop"},
    "Clock": {"M": "Clocks"},
    "Storage": {"N": "Soft Storage", "P": "Hard Storage", "R": "Other storage", "Q": "TBD storage"},
    "Workspace": {"S": "Stationery org", "T": "Desk Acc", "U": "Other workspace"},
    "Floor": {"V": "Floor coverings"},
    "Garden": {"W": "Garden"},
}
MADE = {"CW001": {"Wall", "Tabletop", "Clock"}, "SP001": {"Storage", "Workspace", "Floor", "Garden"},
        "EH001": set(CATEGORIES)}
SAID = {"CW001": r"\bCW001\b", "SP001": r"(?i)\b(?:SP001|Spruce\s+Licensed)\b",
        "EH001": r"(?i)\b(?:EH001|Spruce\s+Generic|generic)\b"}
PATH = re.compile(rf"(?i)\b({TYPES})\s*(?:>|\u203a|\u00bb|\u2192|->)\s*(?-i:[A-Z][A-Z0-9]{{0,2}}\s+)?([\w/&'-]+)")
# This route carries requests for new values only. Every other change goes on Jamielynn's workbook.
OTHER_CHANGE = re.compile(r"(?i)\b(?:rename|remove|delete|retire|disable|deactivate|switch(?:ed)?\s+o(?:n|ff)"
                          r"|turn(?:ed)?\s+o(?:n|ff)|move|replace|merge|re-?code|re-?assign)\b")


def precheck():
    spec = importlib.util.spec_from_file_location("mg_precheck", PRECHECK)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def says(text: str, name: str) -> bool:
    return bool(name) and bool(re.search(rf"(?i)(?<!\w){re.escape(name)}(?!\w)", text))


def bare(part: str) -> str:
    """'F4 Figural' as people write it: 'Figural'. A code is short, in capitals and digits, and comes first."""
    return re.sub(r"^[A-Z][A-Z0-9]{0,2}\s+(?=\S)", "", part.strip())


def value_stops(row: dict, units: list[str], codes: list[dict], tree: list[dict], mg) -> tuple[list[str], list[str]]:
    """What stops one requested value, and what its approver should know."""
    division, category, name = row.get("division", ""), row.get("category", ""), row.get("name", "")
    kind, parent = row.get("mg_type", "").zfill(2), [part.strip() for part in row.get("parent", "").split(">")]
    if row.get("action", "").lower() != "add" or kind not in {"02", "03"} or not name:
        return ["only a new, named MG02 or MG03 can be requested this way"], []
    if len(parent) != int(kind) - 1 or not all(parent):
        return ["the full parent path is missing"], []
    if division not in MADE or category not in CATEGORIES:
        return ["unknown division or category"], []
    stops, notes = [], []
    first = re.fullmatch(r"([A-Z])\s+(.+)", parent[0])
    if not first or CATEGORIES[category].get(first[1], "").lower() != first[2].lower():
        stops.append(f"'{parent[0]}' is not a Product Type of {category}")
    if category not in MADE[division]:
        stops.append(f"{division} does not make {category} products")
    if kind == "03":
        homes = [node for node in tree if node["division"] == division and node["category"] == category
                 and node["mg_type"] == "02" and mg.norm(node["parent"]) == mg.norm(parent[0])
                 and mg.names(parent[1], node["code"], node["name"])]
        if len(homes) != 1:
            stops.append("DesignFlow does not have exactly one such parent")
    for level, said in mg.check({**row, "code": row.get("code", "")}, codes, tree):
        (stops if level in {"BLOCK", "DONE"} else notes).append(said)
    if not any(re.search(SAID[division], unit) and says(unit, name) and all(says(unit, bare(part)) for part in parent)
               for unit in units):
        stops.append("the message does not name this value together with its division and full parent path")
    return stops, notes


def problems(text: str, rows: list[dict], codes: list[dict], tree: list[dict], title: str, mg) -> tuple[list[str], list[str]]:
    """What stops this request, and what its approver should know."""
    stops, notes = [], []
    if "Carlos" not in title.split("+")[:-2]:
        stops.append("only Carlos requests new codes, and this is not a proven shared group with him")
    if not rows:
        return [*stops, "no requested value is listed"], notes
    text = plain(text)
    if "|" in text and acts(text):
        stops.append("an import row does not belong in a message")
    if OTHER_CHANGE.search(text):
        stops.append("the message also asks for another kind of change")
    rows = [{key: (value or "").strip() for key, value in row.items() if isinstance(key, str)} for row in rows]
    units, carried, seen = [*sentences(pieces(text))], set(), set()
    for number, row in enumerate(rows, 1):
        wrong, known = value_stops(row, units, codes, tree, mg)
        key = (row.get("division"), row.get("category"), mg.norm(row.get("parent")), mg.norm(row.get("name")))
        if key in seen:
            wrong.append("the same value is listed twice")
        seen.add(key)
        carried.add(tuple(bare(part).lower() for part in row.get("parent", "").split(">")))
        stops += [f"value {number}: {why}" for why in wrong]
        notes += [f"value {number}: {why}" for why in known]
    for one, two in PATH.findall(text):
        if not any(path[0] == one.lower() and (len(path) == 1 or path[1].split()[:1] == [two.lower()]) for path in carried):
            stops.append("the message names a place that is not in the list")
    listed = {row.get("division") for row in rows}
    if any(re.search(said, text) for division, said in SAID.items() if division not in listed):
        stops.append("the message names a division that is not in the list")
    return stops, notes


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser()
    for name in ("--message", "--rows", "--tree"):
        parser.add_argument(name, type=Path, required=True)
    parser.add_argument("--chat-id", required=True)
    args = parser.parse_args(argv)
    try:
        data = args.message.read_bytes()
        mg = precheck()
        with args.rows.open(encoding="utf-8-sig", newline="") as stream:
            rows = list(csv.DictReader(stream))
        if not 0 <= time.time() - args.tree.stat().st_mtime <= TREE_AGE:
            raise ValueError("export the DesignFlow tree again, it is older than an hour")
        tree = mg.load_tree(args.tree)
        codes = mg.load_codes({(row.get("mg_type") or "").strip().zfill(2) for row in rows} & {"02", "03"})
        if rows and not codes:
            raise ValueError("ColdLion returned no values")
        stops, notes = problems(data.decode(), rows, codes, tree, staff_question.group_title(args.chat_id), mg)
    except Exception as error:  # noqa: BLE001 - nothing unread may pass, and the key is never shown.
        why = str(error) if type(error) is ValueError else type(error).__name__
        print(json.dumps({"clean": False, "stops": [f"could not be checked: {why}"]}))
        return 2
    print(json.dumps({"clean": not stops, "stops": stops, "notes": notes, "approves_nothing": True,
                      "sha256": delivery.digest(data), "chat_id": args.chat_id}, indent=1))
    return 1 if stops else 0


if __name__ == "__main__":
    sys.exit(main())

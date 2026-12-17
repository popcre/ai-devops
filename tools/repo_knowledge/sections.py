"""Corroborate exposed passages independently of a subject's final citations."""
from collections import defaultdict
import json
import re


def passages(events, view):
    """Return corroborated lines, not a claim of understanding or automatic invocation."""
    topics = view / "shared-db/docs/business-rules"
    corpus = {}
    owners = defaultdict(set)
    for path in topics.glob("*.md"):
        heading = ""
        corpus[path.name] = {}
        for number, line in enumerate(path.read_text(encoding="utf-8-sig").splitlines(), 1):
            if line.startswith("#"):
                heading = line.lstrip("# ").strip()
            if len(line.strip()) >= 40 and not line.startswith("#"):
                corpus[path.name][number] = (heading, line.strip())
                owners[line.strip()].add(path.name)
    seen = defaultdict(set)
    with events.open(encoding="utf-8") as stream:
        for event in map(json.loads, stream):
            item = event.get("item", {})
            if (event.get("type") != "item.completed" or item.get("type") != "command_execution"
                    or item.get("exit_code") != 0 or item.get("status") != "completed"):
                continue
            command = item.get("command", "")
            lines = {re.sub(r"^\s*\d+[:\t]", "", s).strip()
                     for s in item.get("aggregated_output", "").splitlines()}
            for name, records in corpus.items():
                if name not in command:
                    continue
                for number, (heading, line) in records.items():
                    if line in lines and len(owners[line]) == 1 and line not in command:
                        seen[name, heading].add(number)
    return [{"file": name, "section": heading, "lines": sorted(numbers)}
            for (name, heading), numbers in sorted(seen.items())]

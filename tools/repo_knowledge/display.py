"""Claude chat text: judge the whole message before the terminal shows any of it (#3625).

bin/ai-completion-check-hook --display hides each earlier batch and saves it in
one folder for the message. This runs on the last batch and answers with the
exact checked text or a notice. It grants nothing: an action needs the same
verified receipt that the Stop check asks for.
"""
import json
import os
from pathlib import Path
import re
import shutil
import sys
import time

from tools.repo_knowledge import before_tool, stop

WAIT = 4  # Batches can overlap. The whole check must stay well inside ten seconds.
WITHHELD = ("[Withheld before display: this reply asks for a merchandise group or import action "
            "without a verified approval.]")
UNCHECKED = "[Reply hidden: it could not be checked in time. Ask for it again.]"


def whole_text(event: dict, folder: Path, wait: float = WAIT) -> str | None:
    """Every batch in order, or None when one is still missing after the wait."""
    last = event["index"]
    parts, seen, until = {last: event["delta"]}, set(), time.monotonic() + wait
    while True:
        for path in set(folder.glob("*")) - seen:
            try:
                batch = json.loads(path.read_bytes())
            except ValueError:
                continue  # Still being written.
            seen.add(path)
            if batch["message_id"] == event["message_id"]:
                parts[batch["index"]] = batch["delta"]
        if all(index in parts for index in range(last + 1)):
            return "".join(parts[index] for index in range(last + 1))
        if time.monotonic() >= until:
            return None
        time.sleep(0.05)


def verified(event: dict, text: str, guard) -> bool:
    session = re.sub(r"[^A-Za-z0-9._-]", "_", event["session_id"])
    if re.search(r"(?i)\.(?:xlsx|csv|json)\b", text):
        os.environ["AI_KB_REQUIRE_FILE"] = "1"
    try:
        return guard is not None and stop.matches(Path.cwd(), stop.task_id(session), session, text.encode(),
                                                  guard=guard)
    except Exception:  # Outside a known repository there is no receipt to find.
        return False


def shown(event: dict, folder: Path, guard, wait: float = WAIT) -> str:
    text = whole_text(event, folder, wait)
    if text is None:
        return UNCHECKED
    return WITHHELD if before_tool.actionable(text) and not verified(event, text, guard) else text


def main(folder: Path, guard) -> int:
    event = json.loads(sys.stdin.buffer.read(before_tool.MAX_EVENT + 1))
    text = shown(event, folder, guard)
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "MessageDisplay", "displayContent": text}}))
    # An interrupted message never sends its last batch, so clear old folders too.
    for old in folder.parent.iterdir() if folder.parent.is_dir() else ():
        if old == folder or old.stat().st_mtime < time.time() - 86400:
            shutil.rmtree(old, ignore_errors=True)
    return 0

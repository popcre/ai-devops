"""Does the closing reply hand a file over, or only talk about the work?

A turn that touched a workbook is a reason to look at its reply, not to withdraw it.
The reply is held when it says that a file is ready, tells the reader to send or open
one, shows where it is, or says that something was delivered. A status line, a file's
name and a request for approval pass. Rows and requests are held as before.

A pass permits no delivery: sends and shared files still need their own approval.
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import re

from tools.repo_knowledge import before_tool, delivery, turn_files


EXTENSION = r"\.(?:xlsx|xlsm|xlsb|xls|csv|tsv|json)\b"
NAME = re.compile(rf"(?i)`([^`\n]+?{EXTENSION})`|\"([^\"\n]+?{EXTENSION})\"|\*\*([^*\n]+?{EXTENSION})\*\*"
                  rf"|([^\s\"'<>|;&()\[\],=`*]+{EXTENSION})")
FILE = rf"(?:\S*\w{EXTENSION}`?|\b(?:files?|workbooks?|spreadsheets?|sheets?|csvs?|excel|imports?|exports?|requests?)\b)"
IT = r"\b(?:it|this|these|those|they|them)\b"
WORD = r"(?:[^\s.,:;!?]+\s+)"
BE = r"(?:is|are|was|were|be|been|got|has\s+been|have\s+been)"
ADVERB = r"(?:(?:now|all|both|also|already|just|finally)\s+)*"
FOR_YES = r"\s+for\s+(?:your|albert's)\s+(?:answer|decision|review|approval|yes)\b"
MADE = (rf"(?:ready(?!{FOR_YES})|available|attached|here|saved|created|written|made|built|generated|exported|copied|moved|placed"
        r"|done|finished|completed?)")
MAKE = r"(?:saved|created|wrote|written|made|built|generated|exported|copied|moved|placed|put|attached|prepared)"
SEND = r"(?:send|forward|submit|upload|import|deliver|e-?mail|share)"
SENT = r"(?:sent|forwarded|e-?mailed|uploaded|delivered|submitted|shared|imported|published)"
ROWS = r"\b(?:rows?|records?|entries|codes?|assignments?)\b"
OUTSIDE = r"\b(?:buyers?|vendors?|factor(?:y|ies)|customers?|retailers?|coldlion|portals?)\b"
SUBJECT = "".join(f"(?<!{word} )" for word in ("for", "of", "in", "on", "with", "to", "from", "about")) + IT
PLACE = (r"(?:`?(?:[A-Za-z]:[\\/]|~?/|\\\\|\.{1,2}[\\/])\S*|`[^`\n]+`"
         r"|\b(?:folders?|director(?:y|ies)|desktop|downloads|dropbox)\b)")
# "It is now saved on the item in DesignFlow" speaks of a record, not of a file.
IN_APP = r"saved\s+on\s+[^.!?;]{1,40}?\s+in\s+(?:the\s+)?(?:DesignFlow|PopDAM|PopCRM|Master\s+Data|GitHub)\b"
START = r"(?:^\W*|[:,—–-]\s+|\b(?:please|then|and|now|just)\s+)"

# The chat says that it delivered something. Only a receipt can support that.
DELIVERED = tuple(re.compile(pattern, re.I) for pattern in (
    rf"^\W*{SENT}\b(?!-)",
    rf"\b(?:i|we)(?:'ve|\s+have)?\s+{ADVERB}{SENT}\s+(?:(?!to\b){WORD}){{0,4}}?(?:{FILE}|{ROWS}|{OUTSIDE}|{IT}(?=\s*(?:[.,;!?]|$|to\b|over\b)))",
    rf"(?:{FILE}|{ROWS}|{IT})\s+(?:(?!what\b|that\b|which\b){WORD}){{0,3}}?{BE}\s+{ADVERB}{SENT}\b",
))
# The reader is told to pass a file on.
GO = tuple(re.compile(pattern, re.I) for pattern in (
    rf"\b(?:ready|cleared|approved|safe|good|fine|okay|ok)\s+(?:for\s+you\s+)?to\s+(?:be\s+)?(?:{SEND}|{SENT}|use)\b",
    rf"\byou\s+(?:can|may|should|could)\s+(?:now\s+|just\s+)?{SEND}\b",
    rf"{START}{SEND}\s+{WORD}{{0,4}}?(?:{FILE}|{IT})",
))
# The reader is shown a file. A reply that says the file still waits for approval may do this.
SHOWN = tuple(re.compile(pattern, re.I) for pattern in (
    rf"{FILE}\s+{WORD}{{0,3}}?{BE}\s+{ADVERB}{WORD}{{0,2}}?{MADE}\b",
    rf"{SUBJECT}\s+{WORD}{{0,3}}?{BE}\s+{ADVERB}{WORD}{{0,2}}?(?!{IN_APP}){MADE}\b",
    rf"\b(?:i|we)(?:'ve|\s+have)?\s+{ADVERB}{MAKE}\s+{WORD}{{0,3}}?(?:{FILE}|{IT})",
    rf"\b(?:attached|here)\s+(?:is|are)\b[^.!?]*{FILE}|\bhere\s+(?:it|they)\s+(?:is|are)\b",
    rf"{START}(?:see|open|look|use|find|get|take|grab|download)\b[^.!?]{{0,60}}(?:{FILE}|{PLACE})",
    rf"(?:{FILE}|{IT}|{ROWS}|\blists?\b)\s+(?:is|are)\s+{ADVERB}(?:at|in|under|on)\s+[^.!?]{{0,40}}?(?:{PLACE}|\S*\w{EXTENSION})",
))
LOCAL_LINK = re.compile(r"\]\(\s*(?!https?:|#|mailto:)[^)\s]")
WEB_FILE = re.compile(r"(?i)https?://[^\s)>\]]+\.(?:xls[xmb]?|csv|tsv)\b")
BARE = re.compile(r"(?i)^\W*(?:(?:all|it\s+is|it's|that\s+is|that's)\s+)?(?:done|set|good|ready|finished|completed?)\W*$")
# These words before a claim, in its own clause, say that it has not happened.
NEVER = r"\b(?:no|none|nothing|never|not|cannot|without)\b|n't\b"
DENIED = re.compile(rf"(?i){NEVER}|\b(?:until|if|unless|when|once|after|before)\b")
NOT_SENT = re.compile(rf"(?i){NEVER}|\b(?:until|if|unless|when|once|after|before)\s+(?:(?:the|these|those|any|all|new|\d+)\s+)*$")
AFTER_YES = re.compile(r"(?i)^\W*(?:after|once)\s+(?:you|your|albert)\b")
CLAUSE = re.compile(r"(?i)[,;:—–]\s+|\b(?:and|but|so)\s+")
WAITS = re.compile(rf"(?im)\b(?:do\s+not|don't|not\s+to|shouldn't|should\s+not)\s+{SEND}\b"
                   r"|\b(?:not|isn't|aren't)\s+(?:yet\s+)?(?:ready|approved|final|cleared)\b"
                   rf"|\bready{FOR_YES}"
                   r"|\b(?:needs?|waits?\s+(?:for|on)|waiting\s+(?:for|on)|until|once|after)\s+(?:\w+\s+){0,2}?"
                   r"(?:approval|approve|yes|ok|okay)\b"
                   r"|(?:^\W*|[:—–-]\s+|\bplease\s+|\[)approve\b")


def sentences(message: str):
    text = message.replace("\u2019", "'")
    text = re.sub(r"\[([^\]\n]*)\]\((?:https?:|#)[^)\s]*\)", r"\1", text)
    text = re.sub(r"https?://[^\s)>\]]+|[\w.-]+/[\w.-]+#\d+", " ", text)
    text = re.sub(r"(?i)\bpull[ -]requests?\b", "PR", text)
    # "If you already sent that sheet" asks the reader; it does not say that anything was sent.
    text = re.sub(r"(?i)\bif you(?: have|'ve)?(?: already| just)? sent\b", " ", text)
    text = re.sub(r"\*+|(?<!\w)_+|_+(?!\w)", "", text)
    for line in text.splitlines():
        line = re.sub(r"^[\s>#]*(?:[-+•]\s+|\d{1,2}[.)]\s+)?", "", line)
        yield from filter(None, map(str.strip, re.split(r"(?<=[.!?])[\"')\]]*\s+", line)))


def says(patterns, sentence: str, denial: re.Pattern) -> bool:
    for pattern in patterns:
        for found in pattern.finditer(sentence):
            before = sentence[:found.start()]
            if denial is DENIED and AFTER_YES.search(before):
                continue
            if not denial.search(CLAUSE.split(before)[-1]) and not re.search(r"(?i)\b(?:no|not|never)\b|n't\b", found[0]):
                return True
    return False


def named(message: str) -> set[str]:
    return {next(filter(None, found.groups())).strip() for found in NAME.finditer(message)}


def spellings(message: str) -> list[set[str]]:
    """For each name, what it may be: one written without quotes can start words earlier."""
    found = []
    for line in message.splitlines():
        for match in NAME.finditer(line):
            name = next(filter(None, match.groups())).strip()
            starts = [word.start() for word in re.finditer(r"\S+", line[:match.start()])][-20:] if match[4] else []
            candidates = {name}
            for at in starts:
                spelling = line[at:match.end()]
                candidates.update((spelling, spelling.lstrip("*_`\"'([>#- ")))
            found.append(candidates)
    return found


def claim(message: str) -> str:
    """What the reply does with a file: "delivered", "ready", "shown" or nothing."""
    # With two files in the reply, the approval one waits for says nothing about the other.
    waits = bool(WAITS.search(message.replace("\u2019", "'"))) and len(named(message)) < 2
    found = "shown" if WEB_FILE.search(message) else ""
    for sentence in sentences(message):
        if says(DELIVERED, sentence, NOT_SENT):
            return "delivered"
        if says(GO, sentence, DENIED):
            found = "ready"
        elif not found and (BARE.search(sentence) or LOCAL_LINK.search(sentence)
                            or not waits and says(SHOWN, sentence, DENIED)):
            found = "shown"
    return found


def places(cwd: str) -> list[Path]:
    """Where a file that is only named can be. Dropbox keeps the place of its own folder in info.json."""
    home = Path.home()
    found = [Path(cwd), *(home / name for name in ("Desktop", "Documents", "Downloads")), home / "Dropbox" / "ai"]
    for info in (Path(os.environ.get("LOCALAPPDATA") or home) / "Dropbox" / "info.json", home / ".dropbox" / "info.json"):
        try:
            accounts = json.loads(info.read_text(encoding="utf-8"))
            found += [Path(account["path"], part) for account in accounts.values() for part in ("", "ai")]
        except (OSError, ValueError, KeyError, TypeError, AttributeError):
            continue
    return found


def unapproved(message: str, cwd: str, guard) -> str:
    """Why a file this reply names is not approved as it is now, or nothing when every one is."""
    if guard is None:
        return "the delivery authority is not available on this computer"
    names = spellings(message)
    if not names:
        return "it does not name the file. Name the approved file exactly"
    for spelled in names:
        paths = {path for place in places(cwd) for name in spelled
                 if not turn_files.server(path := before_tool.native(name, str(place))) and path.is_file()}
        if not paths:
            return "a file it names was not found. Put its exact name or full path in backticks"
        for path in paths:
            if not guard.file_approved(delivery.Attachment(path.name, delivery.read_file(path)[0])):
                return "a file it names has no current approval for its exact content"
    return ""


def refusal(message: str, cwd: str, guard) -> str:
    """Why this reply is held, or nothing when it may stand."""
    if not message.strip():
        return "it is empty, and this turn made or changed an import file"
    if before_tool.actionable(message, chat=True):
        return "it holds a merchandise request or a row that could not be checked"
    made = claim(message)
    if not made:
        return ""
    if made == "delivered":
        return "it says that something was delivered, and no receipt covers that"
    try:
        why = unapproved(message, cwd, guard)
    except Exception:  # Whatever went wrong, the file is not approved.
        why = "a file it names could not be read"
    return f"it presents a file as ready, but {why}" if why else ""

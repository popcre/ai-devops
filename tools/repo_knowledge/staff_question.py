"""An ordinary question in a shared "<Name>+Claude+Albert" Teams group needs no delivery check.

Owner ruling 2026-12-23, docs/owner-rulings.md, "Ordinary staff messages in shared group chats need
no delivery check". Two things have to be true, and any doubt withholds as before:

- decision(): the whole message only asks its reader to choose, and one choice is to change nothing.
- shared_group(): the Teams server itself says that this chat is such a group with Albert in it.

The author cannot write that proof. The chat's name in the call or a note on this computer is never
used. The server's address is fixed here, and a wrong credential or another answer proves nothing.
"""

from __future__ import annotations

import ctypes
import json
import os
from pathlib import Path
import re
import ssl
import unicodedata
import urllib.request

from tools.repo_knowledge import worded_request as wording

TOOL = "mcp__teams__send_message"
KEYS = {"chat_id", "text", "asker", "expect_reply"}
SERVER = "https://teams-mcp.designflow.app/mcp"
WINDOWS = os.name == "nt"  # Only the Windows launcher keeps the credential, and only it starts the Teams server.
SECONDS, MAX_ANSWER, MAX_TEXT = 8, 4 * 1024 * 1024, 8000
TITLE = re.compile(r"[A-Za-z][\w .'-]{0,40}(?:\+[A-Za-z][\w .'-]{0,40})*\+Claude\+Albert")

LINK = re.compile(r"https?://\S+", re.I)
PICTURE = re.compile(r"https://[^\s?#]+\.(?:jpe?g|png|webp|gif)[.,;)]*", re.I)
TABLE = re.compile(r"[|\t]|<[A-Za-z/!]|&#?\w+;")
# Words that turn a choice into an order, press for one answer, or give the go-ahead for it.
ORDERS = (r"(?:and|then|but|so|also|plus|because|until|while|after|before|once|please|pls|kindly|now|today|asap|tomorrow"
          r"|tonight|immediately|right|straight|soon|quickly|urgent\w*|later|i|me|us|albert|per|by|favou?r|already"
          r"|agreed|approved|decided|ask\w*|need\w*|must)")
WORDS = rf"(?:(?!{ORDERS}\b)[\w'/&+-]+)"
WISH = r"(?:want|would like|would prefer|prefer)"
CHANGE = rf"you(?:'d (?:like|prefer)| {WISH}) (?:to )?{WORDS}(?: {WORDS}){{0,16}}"
# A closed phrase: a free word here could hide the change, as in "leave clocks under a new code unchanged".
KEEP = (rf"(?:you(?:'d (?:like|prefer)| {WISH}) to )?(?:keep|leave) "
        r"(?:it|them|(?:the|this|that|these|those) (?:codes?|items?|products?)) "
        r"(?:as is|as (?:it is|they are)(?: today)?|(?:it has|they have)(?: today)?|unchanged|the same)")
LEAD = r"(?:(?:for each(?: one| item| product)?|which (?:one )?do you (?:want|prefer)|your choice)[:,?]? )?"
CHOICE = re.compile(
    rf"(?i){LEAD}(?:\(?A[).:] {CHANGE},? or \(?B[).:] {KEEP}|\(?A[).:] {KEEP},? or \(?B[).:] {CHANGE}"
    r"|(?:for each(?: one| item| product)?,? )?(?:do you want|would you like|would you prefer|do you prefer) to "
    rf"{WORDS}(?: {WORDS}){{0,16}},? or (?:to )?{KEEP})[.?]?")

# What may stand beside the choice. Every sentence must be one of these, because no list of forbidden
# wordings is ever complete: "do 1A" and "felt mats go under T8 from Monday" are orders too.
# A name is a few words with no code, no direction and no word that orders. "asks" judges it as well.
NAME = (r"(?:(?!(?:to|into|onto|out|off|from|under|as|at|until|will|goes?|do|does|1?[AB]|[A-Z]\d+|(?:cw|sp|eh|ep)0\d+"
        r"|yank|flip|nuke|ditch|axe|dump|bump|push|pull|route|reroute|roll|pick|choose|say|answer|reply|hurry)\b)[\w/&'.-]+)")
NAMES = rf"{NAME}(?: {NAME}){{0,6}}"
KIND = r"(?:\d+ )?(?:licensed|generic) \((?:CW|SP|EH)001\)"
ITEM = r"[A-Z]{2}[A-Z0-9]{4,20}"
CODED = r"(?:\(display \w{1,3}, actual \w{1,3}\))"
COUNT = r"(?:an?|one|two|three|four|five|six|seven|eight|nine|ten|\d+)"
PLAIN = (r"(?:an?|the|with|of|not|no|and|because|for|they|them|it|in|is|are|was|were|has|have|made|materials?|codes?|coded"
         r"|match(?:ing)?|coldlion|mg\d\d|same|different|wrong|other|these|this|those|that|their|its|names?|products?|items?"
         r"|styles?|each|both|all|only|licensed|generic|divisions?|groups?|types?)")
SHAPES = tuple(re.compile(shape) for shape in (
    r"(?i)(?:hi|hello|dear) [\w'-]+(?:, this is albert's claude)?[.,!]?",
    r"(?i)this is albert's claude[.]?",
    rf"(?i:albert asked me to check) (?P<a>{NAMES}) with you[.]?",
    rf"(?i:i have |here is |here are )?(?i:{COUNT} (?:quick |short )?questions?(?: for you)?)(?: about (?P<a>{NAMES}))?[.:]?",
    rf"(?i)(?:these|this|those|the|they|it|each|both|all) (?:{PLAIN},? )+{PLAIN}[.]?",
    rf"(?P<a>{NAMES}), {KIND}(?: and {KIND})?[.:]?",
    rf"(?i:{COUNT} (?:items?|products?|styles?), )?[Cc]oded (?P<a>{NAMES}(?: > {NAMES}){{1,4}})(?: {CODED})?[.]?",
    rf"{ITEM}(?:(?:,| and) {ITEM})*, (?P<a>[^.,;:!?()]{{1,60}}?)"
    r"(?::| \((?:I found )?no picture(?: under (?:this|these) (?:SKUs?|items?|numbers?))?\)[.]?)",
    r"(?:The )?[Nn]ew (?:choice|option) would be \"(?P<a>[\w /&'.-]{1,40}?)\"(?:, next to (?P<b>[\w -]{1,30}))?[.]?",
    r"(?i)if (?:any|one) of (?:these|them) (?:is|was|were) (?:coded|made|named) (?:this|that) way on purpose"
    r"(?:, for example for \w+)?, please (?:say so|tell me|let me know)[.]?",
    r"(?i)(?:a )?short answers? (?:is|are) fine(?:, for example \"?\d*[AB](?:, ?\d*[AB])*\"?)?[.]?",
    r"(?i)nothing (?:changes|will change|is changed) until you (?:answer|reply|choose)[.]?",
    r"(?i)(?:thank you|thanks)[.!]?",
    r"(?i)please (?:use teams \"?reply\"?(?: on this message)?|(?:reply|answer)(?: to this message| here)?"
    r"|choose one|pick one|tell me which(?: one)?)(?: for each(?: one)?)?(?: so (?:that )?your answer reaches me)?[.!]?",
))


def quiet(name: str) -> bool:
    """A name of a product, a group or a picture orders nothing. "Winnie the Pooh" reads like "yank the mat"."""
    bare = re.sub(r"(?i)\b(?:the|an?)\b", "", name)
    return not wording.asks(bare) and not re.search(r"(?i)\b(?:in)?to\b", bare)


def harmless(sentence: str) -> bool:
    for shape in SHAPES:
        if found := shape.fullmatch(sentence):
            return all(quiet(part) for name in found.groupdict().values() if name for part in name.split(" > "))
    return False


def decision(text: str) -> bool:
    """Does this text ask for a choice and for nothing else?"""
    text = unicodedata.normalize("NFKC", text)
    text = text.translate({0x2018: "'", 0x2019: "'", 0x201C: '"', 0x201D: '"'})
    if (len(text) > MAX_TEXT or TABLE.search(text)
            or any(unicodedata.category(char) in {"Cf", "Co", "Cn", "Cc"} and char not in "\r\n" for char in text)):
        return False
    if any(not PICTURE.fullmatch(link) for link in LINK.findall(text)):
        return False
    # The choices may stand on lines of their own.
    text = re.sub(r"[ \r]*\n\s*(?=(?:or )?\(?[AB][).:] )", " ", LINK.sub("", text))
    chosen = False
    for line in text.splitlines():
        line = re.sub(r"^\s*(?:[-*\u2022]|\(?\d{1,2}[.)])\s+", "", line)
        for sentence in filter(None, (" ".join(part.split()) for part in wording.END.split(line))):
            if CHOICE.fullmatch(sentence):
                chosen = True
            elif not harmless(sentence):
                return False
    return chosen


def credential() -> str:
    """The Teams credential that bin/mcp-secret-launch.ps1 keeps for this Windows user. Never printed or stored."""
    saved = json.loads((Path.home() / ".config/ai-devops/mcp-secrets.dpapi.json").read_text(encoding="utf-8-sig"))
    data = bytes.fromhex(saved["values"]["TEAMS_MCP_TOKEN"])

    class Blob(ctypes.Structure):
        _fields_ = [("size", ctypes.c_uint32), ("data", ctypes.c_void_p)]

    held = ctypes.create_string_buffer(data, len(data))
    given, plain = Blob(len(data), ctypes.addressof(held)), Blob()
    if not ctypes.windll.crypt32.CryptUnprotectData(ctypes.byref(given), None, None, None, None, 1, ctypes.byref(plain)):
        raise OSError("credential unavailable")
    try:
        return ctypes.string_at(plain.data, plain.size).decode("utf-16-le")
    finally:
        ctypes.windll.kernel32.LocalFree(ctypes.c_void_p(plain.data))


class Stay(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *_):
        return None


def chats() -> list:
    """The chats as the Teams server lists them now. This reads, and sends nothing to anybody."""
    asked = {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "list_chats", "arguments": {}}}
    request = urllib.request.Request(SERVER, json.dumps(asked).encode(), {
        "Authorization": f"Bearer {credential()}", "Content-Type": "application/json",
        "Accept": "application/json, text/event-stream", "User-Agent": "ai-devops"})
    # No proxy from this user's settings, and no other address.
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), Stay(),
                                         urllib.request.HTTPSHandler(context=ssl.create_default_context()))
    with opener.open(request, timeout=SECONDS) as answer:
        return listed(answer.read(MAX_ANSWER).decode())


def listed(body: str) -> list:
    for line in body.splitlines():
        line = line.removeprefix("data:").strip()
        if line.startswith("{") and isinstance(result := json.loads(line).get("result"), dict) and not result.get("isError"):
            return result["structuredContent"]["result"]
    return []


def group_title(chat_id: str) -> str:
    """The title of a proven shared group, as the Teams server gives it now. Empty when anything is not proven."""
    if not WINDOWS:
        return ""
    try:
        found = [chat for chat in chats() if chat["chat_id"] == chat_id]
        proven = (len(found) == 1 and isinstance(found[0]["members"], list) and found[0]["type"] == "group"
                  and bool(TITLE.fullmatch(found[0]["topic"] or ""))
                  and found[0]["members"].count("Albert Hazan") == 1
                  and found[0]["members"].count("Albert's Claude") == 1)
        return found[0]["topic"] if proven else ""
    except Exception:  # Whatever went wrong, nothing is proven.
        return ""


def shared_group(chat_id: str) -> bool:
    return bool(group_title(chat_id))


def excused(event: dict, tool: str, given: dict) -> bool:
    """Only Claude's own call: Codex adds a turn id, and Antigravity has a shape of its own."""
    return (tool == TOOL and "toolCall" not in event and "turn_id" not in event and set(given) <= KEYS
            and all(isinstance(given.get(key), str) for key in ("chat_id", "text", "asker"))
            and given.get("expect_reply", True) is True and decision(given["text"]) and shared_group(given["chat_id"]))

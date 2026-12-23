"""Prepare, never install, one computer login's Teams delivery grants.

Reads a saved Teams `list_chats` result and writes delivery-authority.json plus
an installer that an administrator reviews and runs. Chat ids, principals and
the output stay private: the output folder may not be inside a Git repository.
"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import tempfile
import time

if __package__:
    from . import delivery
else:
    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
    from tools.repo_knowledge import delivery


TITLE_SUFFIX = "+Claude+Albert"
OWNER = "Albert Hazan"
SENDER = "Albert's Claude"
GROUP_ID = re.compile(r"19:[0-9a-f]{32}@thread\.v2")
PRINCIPAL = {"windows": re.compile(r"S-1-5-21(?:-[0-9]{1,10}){4}"), "linux": re.compile(r"[1-9][0-9]{0,9}")}
NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,63}")
CHANNEL, ROLE = "teams-group", "staff"
MAX_DAYS = 180

# Fixed wording. Slots hold only a code or a number: the short_text and
# paragraph slots accept ordinary prose, so a template using one approves
# almost anything, including a request to change codes.
FORMS = (
    ("Please use Teams Reply on my last message so your answer reaches me. Thank you!", {}),
    ("Question {tag} is still open. Please use Teams Reply on that message. Thank you!", {"tag": "code"}),
    ("Thank you, I have your answer to question {tag}.", {"tag": "code"}),
    ("Please look at SKU {sku} in DesignFlow and tell me here if anything is wrong. Thank you!", {"sku": "code"}),
    ("Please look at shared-db issue {number} on GitHub when you can. Thank you!", {"number": "number"}),
)
FORBIDDEN = [f"mg{digit}" for digit in range(10)] + [
    "mg-", "mg_", "mg code", "merch group", "merch-group", "merchgroup",
    "merchandise group", "merchandise-group", "coldlion", "cold lion",
    "jamielynn", "cw001", "sp001", "eh001",
]


def qualifies(chat):
    """Only a shared group that Albert and his Claude are both in, by title."""
    members = chat.get("members")
    return (chat.get("type") == "group" and isinstance(chat.get("topic"), str)
            and chat["topic"].endswith(TITLE_SUFFIX) and len(chat["topic"]) > len(TITLE_SUFFIX)
            and isinstance(chat.get("chat_id"), str) and GROUP_ID.fullmatch(chat["chat_id"]) is not None
            and isinstance(members, list) and OWNER in members and SENDER in members
            and any(name not in (OWNER, SENDER) for name in members))


def policy(chat):
    names = sorted({name.split()[0] for name in chat["members"] if name not in (OWNER, SENDER)})
    digests, templates = [], []
    for name in names:
        if not re.fullmatch(r"[^\W\d_]+(?:['-][^\W\d_]+)*", name):
            raise ValueError("unsupported member name")
        for text, slots in FORMS:
            text = f"Hi {name}, this is Albert's Claude. {text}"
            if slots:
                templates.append({"text": text, "slots": slots})
            else:
                digests.append(delivery.digest(text.encode("utf-8")))
    return {"approved_digests": digests, "allowed_templates": templates, "forbidden_substrings": FORBIDDEN}


def build(chats, principal, *, days, now):
    if type(days) is not int or not 1 <= days <= MAX_DAYS:
        raise ValueError(f"days must be 1 to {MAX_DAYS}")
    grants = []
    for chat in filter(qualifies, chats):
        grants.append({
            "grant_id": f"{chat['topic']} {time.strftime('%Y-%m-%d', time.gmtime(now))}",
            "principal": principal,
            "active": True,
            "expires_at": now + days * 86400,
            "target": {"route": "direct-message", "channel": CHANNEL,
                       "identifier": chat["chat_id"], "role": ROLE},
            "binding": {"checker_id": delivery.STAFF_MESSAGE_CHECKER,
                        "revision": delivery.STAFF_MESSAGE_REVISION,
                        "schema": delivery.STAFF_MESSAGE_SCHEMA},
            "operations": [],
            "policy": policy(chat),
        })
    if not grants:
        raise ValueError("no qualifying shared group chat")
    if (len(grants) > delivery.MAX_GRANTS
            or len({grant["target"]["identifier"] for grant in grants}) != len(grants)):
        raise ValueError("too many or duplicate chats")
    for grant in grants:
        delivery._parse_grant_record(grant)
    return {"version": delivery.AUTHORITY_VERSION, "grants": grants}


def private_folder(path):
    path = Path(os.path.abspath(path)).resolve()
    protected = delivery._default_authority_paths()
    if protected and (path == protected[0].parent or protected[0].parent in path.parents):
        raise ValueError("this tool never writes to the installed location")
    if any((folder / ".git").exists() for folder in (path, *path.parents)):
        raise ValueError("output holds private ids; choose a folder outside every repository")
    return path


def prepare(chats, *, system, computer, login, principal, days, out, now):
    if not NAME.fullmatch(computer) or not PRINCIPAL[system].fullmatch(principal):
        raise ValueError("invalid computer or principal")
    if not re.fullmatch(r"[A-Za-z0-9._\\-]{1,128}", login):
        raise ValueError("invalid login")
    out = private_folder(out)
    data = (json.dumps(build(chats, principal, days=days, now=now), indent=1) + "\n").encode("utf-8")
    if len(data) > delivery.MAX_AUTHORITY_BYTES:
        raise ValueError("authority file too large")
    name = "install-delivery-authority." + ("ps1" if system == "windows" else "sh")
    script = (Path(__file__).parent / name).read_text(encoding="utf-8")
    for key, value in {"COMPUTER": computer, "LOGIN": login, "PRINCIPAL": principal,
                       "SHA256": hashlib.sha256(data).hexdigest()}.items():
        script = script.replace(f"@@{key}@@", value)
    out.mkdir(mode=0o700, parents=True, exist_ok=True)
    # Replace directory entries without following existing symlinks or hard links.
    with tempfile.TemporaryDirectory(dir=out) as staging:
        for filename, content in (("delivery-authority.json", data), (name, script.encode("ascii"))):
            with tempfile.NamedTemporaryFile(dir=staging, delete=False) as staged:
                staged.write(content)
            Path(staged.name).replace(out / filename)
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--chats", type=Path, required=True, help="saved Teams list_chats JSON")
    parser.add_argument("--os", choices=sorted(PRINCIPAL), required=True, dest="system")
    parser.add_argument("--computer", required=True, help="the computer's own hostname")
    parser.add_argument("--login", required=True)
    parser.add_argument("--principal", required=True, help="Windows SID or Linux UID of that login")
    parser.add_argument("--days", type=int, default=90)
    parser.add_argument("--out", type=Path, required=True, help="private folder outside every repository")
    args = parser.parse_args(argv)
    try:
        chats = json.loads(args.chats.read_text(encoding="utf-8"))
        chats = chats["result"] if isinstance(chats, dict) else chats
        out = prepare(chats, system=args.system, computer=args.computer, login=args.login,
                      principal=args.principal, days=args.days, out=args.out, now=int(time.time()))
    except (OSError, KeyError, TypeError, AttributeError, ValueError) as error:
        print(f"ERROR {error}", file=sys.stderr)
        return 1
    chosen = [chat["topic"] for chat in chats if qualifies(chat)]
    print(f"Prepared, not installed: {out}")
    print(f"{len(chosen)} approved: {', '.join(chosen)}; {len(chats) - len(chosen)} other chats left out")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

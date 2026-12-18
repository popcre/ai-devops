"""Private, append-only recovery records. Notes never become policy."""
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import tempfile
import uuid

from tools.repo_knowledge import catalog

SECRET = re.compile(r"(?i)(password|api[_ -]?key|bearer\s|private key|authorization:|secret|"
                    r"gh[pousr]_|sk-|op://|://[^/ ]+@|[a-z0-9+/=_-]{48,})")
TOKEN = re.compile(r"[a-zA-Z0-9][a-zA-Z0-9_.-]{0,95}")
DELIVERY = {"intent", "destination", "grant", "artifact", "rules", "outcome"}


def principal():
    if os.name == "nt":
        return subprocess.check_output(["whoami", "/user", "/fo", "csv", "/nh"],
                                       text=True, timeout=10).strip().split('","')[-1].strip('"')
    return str(os.getuid())


def packed(obj):
    return json.dumps(obj, sort_keys=True, ensure_ascii=True, separators=(",", ":")).encode()


def sha(data):
    return hashlib.sha256(data).hexdigest()


def current_revision(root):
    """Delivery proof needs this checkout to be exactly the official revision."""
    revision = official_revision(root)
    return revision if revision and checkout_matches(root, revision) else None


def checkout_matches(root, revision):
    try:
        return catalog.git(root, "rev-parse", "HEAD").strip() == revision
    except (OSError, subprocess.SubprocessError):
        return False


def official_revision(root):
    """Live official revision for notes. Task branches and older checkouts still prove access."""
    try:
        ref = catalog.git(root, "ls-remote", "origin", "HEAD").split()
        if len(ref) == 2 and ref[1] == "HEAD" and re.fullmatch("[a-f0-9]{40}", ref[0]):
            return ref[0]
    except (OSError, subprocess.SubprocessError):
        pass
    return None


def company_revision(root, project):
    # An application note can include company material regardless of its label.
    from tools.repo_knowledge import context
    if project not in context.APPS:
        return None
    try:
        return context.official_head(context.company_root(root), "shared-db")[0]
    except (ValueError, OSError, subprocess.SubprocessError):
        return ""


def verified_at_save(row, company):
    """Applications require a saved company revision even during an outage."""
    saved = row.get("company_revision")
    return saved != "" and (saved is None) == (company is None)


def private_base():
    home = Path(os.environ["LOCALAPPDATA"]) if os.name == "nt" else Path.home() / ".local/state"
    base = home / "pop-engineering-knowledge"
    if any(p.is_symlink() or (p / ".git").exists() or re.search("dropbox|onedrive|icloud", p.name, re.I)
           for p in [base, *base.parents]):
        raise ValueError("unsafe storage")
    return base


def check_private_dir(path):
    if path.is_symlink() or not path.is_dir():
        raise ValueError("unsafe storage")
    info = path.stat()
    if getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT:
        raise ValueError("linked state")
    if os.name != "nt" and (info.st_uid != os.getuid() or info.st_mode & 0o077):
        raise ValueError("state permissions")


def private_dir(project, task):
    if not all(TOKEN.fullmatch(s) for s in (project, task)):
        raise ValueError("invalid recovery identity")
    base = private_base()
    base.mkdir(mode=0o700, parents=True, exist_ok=True)
    if os.name == "nt":
        subprocess.run(["icacls", str(base), "/inheritance:r", "/grant:r",
                        "*" + principal() + ":(OI)(CI)F"], check=True,
                       stdout=subprocess.DEVNULL, timeout=15)
    folder = base / project / task
    for path in (base, folder.parent, folder):
        path.mkdir(mode=0o700, exist_ok=True)
        check_private_dir(path)
    return folder


def read(path):
    if path.is_symlink() or not path.is_file() or path.stat().st_nlink != 1:
        raise ValueError("invalid record path")
    obj = json.loads(path.read_bytes(), object_pairs_hook=catalog.unique)
    row = obj["event"]
    if (row["principal"] != principal() or obj["checksum"] != sha(packed(row))
            or path.stem != row["id"] or row["project"] != path.parent.parent.name
            or row["task"] != path.parent.name):
        raise ValueError("invalid recovery record")
    return row


def save(root, task, scope, session, payload):
    project = catalog.identity(root)[0]
    task = task or uuid.uuid4().hex
    if not TOKEN.fullmatch(scope) or not TOKEN.fullmatch(session):
        raise ValueError("invalid recovery scope")
    keys = {"decision", "revision", "provenance", "consequence", "sensitivity", "disposition"}
    if set(payload) - {"delivery", "resolves"} != keys:
        raise ValueError("invalid event fields")
    for k in keys:
        v = payload[k]
        if not isinstance(v, str) or not 0 < len(v) <= 1024 or SECRET.search(v) or catalog.UNSAFE.search(v):
            raise ValueError("invalid or sensitive note")
    if (payload["sensitivity"] not in ("private", "public-safe")
            or payload["disposition"] not in ("pending", "disputed", "transferred", "withdrawn")
            or not re.fullmatch("[a-f0-9]{40}", payload["revision"])):
        raise ValueError("invalid event classification")
    if "delivery" in payload:
        d = payload["delivery"]
        if (not isinstance(d, dict) or set(d) != DELIVERY
                or not all(isinstance(x, str) and TOKEN.fullmatch(x) for x in d.values())
                or not re.fullmatch("[0-9a-f]{64}", d["artifact"])
                or any(SECRET.search(d[k]) and not re.fullmatch("[a-f0-9]{64}", d[k])
                       for k in ("destination", "grant", "intent", "rules"))):
            raise ValueError("invalid delivery reference")
    folder = private_dir(project, task)
    resolves = payload.get("resolves", [])
    if not isinstance(resolves, list) or any(not re.fullmatch("[a-f0-9]{32}", x) for x in resolves):
        raise ValueError("invalid references")
    for event in resolves:
        previous = read(folder / (event + ".json"))
        if previous["scope"] != scope or previous["decision"] != payload["decision"]:
            raise ValueError("mismatched resolution")
    company = company_revision(root, project)
    if company == "" and resolves:
        raise ValueError("unverified company authority")
    row = dict(payload, company_revision=company, id=uuid.uuid4().hex, principal=principal(), task=task, project=project,
               session=session, scope=scope, time=datetime.now(timezone.utc).isoformat(),
               worktree=sha(os.fsencode(root.resolve())), branch=sha(catalog.git(root, "branch", "--show-current").encode()))
    target = folder / (row["id"] + ".json")
    with tempfile.NamedTemporaryFile(dir=folder, delete=False, suffix=".pending") as stream:
        stream.write(packed({"event": row, "checksum": sha(packed(row))}))
        stream.flush()
        os.fsync(stream.fileno())
    os.replace(stream.name, target)
    if read(target) != row:
        raise ValueError("readback failed")
    return {"task": task, "event": row["id"], "saved": True}


def resume(root, task, scope, revision, delivery=None):
    project = catalog.identity(root)[0]
    if not isinstance(revision, str) or not re.fullmatch("[a-f0-9]{40}", revision):
        return {"status": "incomplete", "problems": ["unverified access or revision"], "pending": []}
    folder = private_dir(project, task)
    rows = [read(p) for p in folder.glob("*.json")]
    rows = [r for r in rows if r["scope"] == scope]
    company = company_revision(root, project) if rows else None

    def current(row):
        return (row["revision"] == revision and company != ""
                and row.get("company_revision") == company)

    closed = {i for row in rows if row["disposition"] in ("transferred", "withdrawn")
              and verified_at_save(row, company) for i in row.get("resolves", [])}
    pending = [r for r in rows if r["id"] not in closed and r["disposition"] in ("pending", "disputed")]
    problems = set()
    variants = {}
    proof_allowed = any(r.get("delivery") for r in pending) and checkout_matches(root, revision)
    for row in pending:
        variants.setdefault(row["decision"], set()).add(row["consequence"])
        if not current(row):
            problems.add("stale")
        if row["disposition"] == "disputed":
            problems.add("disputed")
        if row.get("delivery") and (not proof_allowed or row["delivery"] != delivery or delivery["outcome"] != "passed"):
            problems.add("revalidate delivery")
            if not proof_allowed:
                del row["delivery"]
    if any(len(values) > 1 for values in variants.values()):
        problems.add("conflict")
    if any(folder.glob("*.pending")):
        problems.add("interrupted write")
    # Unrelated commits must not erase knowledge. Show a moved note for rechecking,
    # never its old delivery proof. Without verified access, show only the ID.
    pending = [r if current(r) else dict({k: v for k, v in r.items() if k != "delivery"},
                                         recheck="Official sources changed since this was saved. "
                                                 "Confirm it there before use.")
               if company != "" and verified_at_save(r, company) else {"id": r["id"]} for r in pending]
    return {"status": "incomplete" if problems else "local", "problems": sorted(problems),
            "pending": sorted(pending, key=lambda r: r["id"])}


def pending_count(root):
    """Return only an opaque count after repository and company authority checks."""
    try:
        project = catalog.identity(root)[0]
        revision = official_revision(root)
        company = company_revision(root, project)
        if (revision is None or company == ""
                or (company is not None and (not isinstance(company, str)
                                             or not re.fullmatch(r"[a-f0-9]{40}", company)))):
            return None
        base = private_base()
        project_dir = base / project
        if not base.exists():
            return 0
        check_private_dir(base)
        if not project_dir.exists():
            return 0
        check_private_dir(project_dir)
        owner = principal()
        count = 0
        for task_dir in project_dir.iterdir():
            if task_dir.is_symlink() or not task_dir.is_dir():
                continue
            if getattr(task_dir.stat(), "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT:
                continue
            if not TOKEN.fullmatch(task_dir.name):
                raise ValueError("invalid recovery identity")
            check_private_dir(task_dir)
            groups = {}
            for path in task_dir.glob("*.json"):
                row = read(path)
                if row["principal"] != owner:
                    continue
                if (row.get("disposition") not in {"pending", "disputed", "transferred", "withdrawn"}
                        or not isinstance(row.get("resolves", []), list)
                        or any(not isinstance(item, str) or not re.fullmatch(r"[a-f0-9]{32}", item)
                               for item in row.get("resolves", []))):
                    raise ValueError("invalid recovery event")
                groups.setdefault(row["scope"], []).append(row)
            for rows in groups.values():
                closed = {event for row in rows
                          if row["disposition"] in {"transferred", "withdrawn"}
                          and verified_at_save(row, company)
                          for event in row.get("resolves", [])}
                count += sum(row["disposition"] in {"pending", "disputed"}
                             and row["id"] not in closed for row in rows)
        return count
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
        return None

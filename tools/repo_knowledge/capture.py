"""Private, append-only recovery records. Notes never become policy."""
from datetime import date, datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile
import time
import uuid

from tools.repo_knowledge import catalog, retrieve

SECRET = re.compile(r"(?i)(password|api[_ -]?key|bearer\s|private key|authorization:|secret|"
                    r"gh[pousr]_|sk-|op://|://[^/ ]+@|[a-z0-9+/=_-]{48,})")
TOKEN = re.compile(r"[a-zA-Z0-9][a-zA-Z0-9_.-]{0,95}")
DELIVERY = {"intent", "destination", "grant", "artifact", "rules", "outcome"}
LIVES = {"lasting", "temporary", "uncertain"}
ENDS_WITH = re.compile(r"https://github\.com/([\w.-]+/[\w.-]+)/issues/([1-9][0-9]*)$")
TASK_ISSUE = re.compile(r"issue-([1-9][0-9]*)$")
TEMP_MARKER = re.compile(r"<!-- kb-temp-note (\{.*?\}) -->", re.S)
RESOLVED_MARKER = re.compile(r"^<!-- kb-temp-resolved ([a-f0-9]{32}) -->\r?$", re.M)


def _windows_sid_native():
    """Return the current process user SID string via advapi32 without spawning whoami."""
    try:
        import ctypes
        from ctypes import wintypes
        advapi32 = ctypes.WinDLL("advapi32", use_last_error=True)
        kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel32.GetCurrentProcess.restype = wintypes.HANDLE
        advapi32.OpenProcessToken.argtypes = [
            wintypes.HANDLE, wintypes.DWORD, ctypes.POINTER(wintypes.HANDLE)
        ]
        advapi32.GetTokenInformation.argtypes = [
            wintypes.HANDLE, wintypes.DWORD, ctypes.c_void_p,
            wintypes.DWORD, ctypes.POINTER(wintypes.DWORD)
        ]
        advapi32.ConvertSidToStringSidW.argtypes = [
            ctypes.c_void_p, ctypes.POINTER(wintypes.LPWSTR)
        ]
        kernel32.LocalFree.argtypes = [ctypes.c_void_p]
        kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
        tok = wintypes.HANDLE()
        if not advapi32.OpenProcessToken(kernel32.GetCurrentProcess(), 0x0008, ctypes.byref(tok)):
            return None
        try:
            size = wintypes.DWORD(0)
            advapi32.GetTokenInformation(tok, 1, None, 0, ctypes.byref(size))
            if not size.value:
                return None
            buf = ctypes.create_string_buffer(size.value)
            if not advapi32.GetTokenInformation(tok, 1, buf, size.value, ctypes.byref(size)):
                return None
            sid_ptr = ctypes.c_void_p.from_buffer(buf).value
            if not sid_ptr:
                return None
            s_ptr = wintypes.LPWSTR()
            if not advapi32.ConvertSidToStringSidW(sid_ptr, ctypes.byref(s_ptr)):
                return None
            try:
                val = s_ptr.value
                return val if isinstance(val, str) and val.startswith("S-") else None
            finally:
                kernel32.LocalFree(s_ptr)
        finally:
            kernel32.CloseHandle(tok)
    except Exception:
        return None


def principal():
    if os.name == "nt":
        sid = _windows_sid_native()
        if sid:
            return sid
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
    if not context.needs_company(project):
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


def retained_task(root):
    """Return the generated task ID retained for this checkout, if any."""
    project = catalog.identity(root)[0]
    base = private_base()
    project_dir = base / project
    path = project_dir / ".worktree-tasks.json"
    if path.is_symlink():
        raise ValueError("invalid worktree task state")
    if not path.exists():
        return None
    check_private_dir(base)
    check_private_dir(project_dir)
    if path.is_symlink() or not path.is_file() or path.stat().st_nlink != 1:
        raise ValueError("invalid worktree task state")
    obj = json.loads(path.read_bytes(), object_pairs_hook=catalog.unique)
    if os.name != "nt" and (path.stat().st_uid != os.getuid() or path.stat().st_mode & 0o077):
        raise ValueError("state permissions")
    task = obj.get(sha(os.fsencode(root.resolve()))) if isinstance(obj, dict) else None
    return task if isinstance(task, str) and TOKEN.fullmatch(task) else None


def _retain_task(root, project, task):
    base = private_base()
    base.mkdir(mode=0o700, parents=True, exist_ok=True)
    if os.name == "nt":
        subprocess.run(["icacls", str(base), "/inheritance:r", "/grant:r",
                        "*" + principal() + ":(OI)(CI)F"], check=True,
                       stdout=subprocess.DEVNULL, timeout=15)
    project_dir = base / project
    project_dir.mkdir(mode=0o700, exist_ok=True)
    check_private_dir(base)
    check_private_dir(project_dir)
    path = project_dir / ".worktree-tasks.json"
    rows = {}
    if path.is_symlink():
        raise ValueError("invalid worktree task state")
    if path.exists():
        if not path.is_file() or path.stat().st_nlink != 1:
            raise ValueError("invalid worktree task state")
        rows = json.loads(path.read_bytes(), object_pairs_hook=catalog.unique)
        if not isinstance(rows, dict) or any(not isinstance(k, str) or not isinstance(v, str)
                                             or not TOKEN.fullmatch(v) for k, v in rows.items()):
            raise ValueError("invalid worktree task state")
    rows[sha(os.fsencode(root.resolve()))] = task
    with tempfile.NamedTemporaryFile(dir=project_dir, delete=False, suffix=".pending") as stream:
        stream.write(packed(rows))
        stream.flush()
        os.fsync(stream.fileno())
    os.replace(stream.name, path)
    if os.name != "nt":
        path.chmod(0o600)
    if os.name == "nt":
        subprocess.run(["icacls", str(path), "/inheritance:r", "/grant:r",
                        "*" + principal() + ":F"], check=True,
                       stdout=subprocess.DEVNULL, timeout=15)


def _settled_decision(root, decision):
    docs = Path(root) / "docs"
    if not docs.is_dir() or docs.is_symlink():
        return False
    try:
        if any(row.get("id") == decision and row.get("status") == "settled"
               for row in catalog.load(Path(root))):
            return True
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
        # Small fixtures may have a docs directory without a complete repository identity.
        pass
    pattern = re.compile(r"<!--\s*kb-decision\s+(\{.*?\})\s*-->", re.S)
    for path in docs.rglob("*.md"):
        if path.is_symlink():
            continue
        for match in pattern.finditer(path.read_text(encoding="utf-8")):
            try:
                row = json.loads(match.group(1), object_pairs_hook=catalog.unique)
            except (ValueError, TypeError):
                continue
            if row.get("id") == decision and row.get("status") == "settled":
                return True
    return False


def _issue_command(root, args, *, input_text=None):
    script = catalog.ROOT / "bin" / "ai-gh"
    if os.name == "nt":
        from tools.repo_knowledge import boundary
        command = [boundary.bash_path(), script.as_posix(), *args]
    else:
        command = [str(script), *args]
    return subprocess.check_output(command, input=input_text, text=True,
                                   stderr=subprocess.PIPE, timeout=60)


def _post_issue(root, owner_repo, issue_num, body):
    signature_script = catalog.ROOT / "bin" / "ai-gh-signature"
    signature = subprocess.check_output([sys.executable, str(signature_script)], text=True,
                                        stderr=subprocess.PIPE, timeout=20).strip()
    signed = body + ("\n\n" + signature if signature else "")
    _issue_command(root, ["issue", "comment", str(issue_num), "--repo", owner_repo,
                          "--body", signed])


def _issue_state(root, owner_repo, issue_num):
    result = json.loads(_issue_command(root, ["issue", "view", str(issue_num), "--repo", owner_repo,
                                               "--json", "state"]))
    return result.get("state")


def save(root, task, scope, session, payload, *, share=False, issue_poster=None):
    project, remote = catalog.identity(root)
    owner_repo = remote.removeprefix("github.com/")
    generated = task is None
    task = uuid.uuid4().hex if generated else task
    if not isinstance(task, str) or not TOKEN.fullmatch(task):
        raise ValueError("invalid recovery task")
    if not TOKEN.fullmatch(scope) or not TOKEN.fullmatch(session):
        raise ValueError("invalid recovery scope")
    keys = {"decision", "revision", "provenance", "consequence", "sensitivity", "disposition"}
    if set(payload) - {"delivery", "resolves", "life", "ends_with", "review_by"} != keys:
        raise ValueError("invalid event fields")
    for k in keys:
        v = payload[k]
        if not isinstance(v, str) or not 0 < len(v) <= 1024 or SECRET.search(v) or catalog.UNSAFE.search(v):
            raise ValueError("invalid or sensitive note")
    if (payload["sensitivity"] not in ("private", "public-safe")
            or payload["disposition"] not in ("pending", "disputed", "transferred", "withdrawn")
            or not re.fullmatch("[a-f0-9]{40}", payload["revision"])):
        raise ValueError("invalid event classification")
    life = payload.get("life")
    ends_with = payload.get("ends_with")
    review_by = payload.get("review_by")
    if "life" in payload and (not isinstance(life, str) or life not in LIVES):
        raise ValueError("invalid lifetime")
    if "ends_with" in payload and (not isinstance(ends_with, str) or not ENDS_WITH.fullmatch(ends_with)):
        raise ValueError("invalid ending issue")
    if "review_by" in payload:
        try:
            if not isinstance(review_by, str) or date.fromisoformat(review_by).isoformat() != review_by:
                raise ValueError("invalid review date")
        except ValueError as error:
            raise ValueError("invalid review date") from error
    if life == "temporary":
        if not ends_with or not review_by:
            raise ValueError("temporary notes require ends_with and review_by")
        if _settled_decision(root, payload["decision"]):
            raise ValueError("settled rules cannot be marked temporary")
    issue = TASK_ISSUE.fullmatch(task)
    closing = payload["disposition"] in ("withdrawn", "transferred")
    issue_url = f"https://github.com/{owner_repo}/issues/{issue.group(1)}" if issue else None
    if share:
        if (closing
                or payload["sensitivity"] != "public-safe" or life != "temporary" or not issue
                or ends_with != issue_url):
            raise ValueError("sharing requires a matching public-safe temporary issue note")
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
    shared_ids = []
    legacy_ids = None
    for event in resolves:
        previous = read(folder / (event + ".json"))
        if previous["scope"] != scope or previous["decision"] != payload["decision"]:
            raise ValueError("mismatched resolution")
        if (closing and issue
                and previous.get("life") == "temporary" and previous["sensitivity"] == "public-safe"
                and previous["ends_with"] == issue_url):
            # Older records did not distinguish public-safe from actually shared.
            if "shared" not in previous and legacy_ids is None:
                shared = read_shared_notes(root, task)
                if shared["status"] != "ok":
                    raise ValueError("cannot verify previously shared notes")
                legacy_ids = {note["id"] for note in shared["notes"]}
            if previous.get("shared") or ("shared" not in previous and event in legacy_ids):
                shared_ids.append(event)
    company = company_revision(root, project)
    if company == "" and resolves:
        raise ValueError("unverified company authority")
    row = dict(payload, company_revision=company, id=uuid.uuid4().hex, principal=principal(), task=task, project=project,
               session=session, scope=scope, time=datetime.now(timezone.utc).isoformat(),
               worktree=sha(os.fsencode(root.resolve())), branch=sha(catalog.git(root, "branch", "--show-current").encode()))
    if life == "temporary":
        row["shared"] = share

    def publish(body):
        from tools.repo_knowledge import boundary
        if not boundary.scan_payload(body.encode("utf-8")):
            raise ValueError("public boundary rejected shared note")
        poster = issue_poster or (lambda repo, number, text: _post_issue(root, repo, number, text))
        poster(owner_repo, int(issue.group(1)), body)

    if shared_ids:
        # Keep notes active locally if posting fails. Never send resolution text.
        publish("\n".join(f"<!-- kb-temp-resolved {event} -->" for event in shared_ids))
    target = folder / (row["id"] + ".json")
    with tempfile.NamedTemporaryFile(dir=folder, delete=False, suffix=".pending") as stream:
        stream.write(packed({"event": row, "checksum": sha(packed(row))}))
        stream.flush()
        os.fsync(stream.fileno())
    os.replace(stream.name, target)
    if read(target) != row:
        raise ValueError("readback failed")
    if generated:
        _retain_task(root, project, task)
    if share:
        public = {key: row[key] for key in ("id", "project", "task", "scope", "decision", "consequence",
                                             "review_by", "ends_with", "sensitivity")}
        public["version"] = 1
        public["life"] = life
        body = "<!-- kb-temp-note " + json.dumps(public, sort_keys=True, ensure_ascii=True,
                                                separators=(",", ":")) + " -->"
        publish(body)
    return {"task": task, "event": row["id"], "saved": True}


def resume(root, task, scope=None, revision=None, delivery=None, *, today=None, issue_state_fn=None):
    project = catalog.identity(root)[0]
    if not isinstance(revision, str) or not re.fullmatch("[a-f0-9]{40}", revision):
        return {"status": "incomplete", "problems": ["unverified access or revision"], "pending": []}
    if not all(TOKEN.fullmatch(s) for s in (project, task)):
        raise ValueError("invalid recovery identity")
    base = private_base()
    project_dir = base / project
    folder = project_dir / task
    if not base.exists():
        return {"status": "local", "problems": [], "pending": []}
    check_private_dir(base)
    if not project_dir.exists():
        return {"status": "local", "problems": [], "pending": []}
    check_private_dir(project_dir)
    if not folder.exists():
        return {"status": "local", "problems": [], "pending": []}
    check_private_dir(folder)
    rows = [read(p) for p in folder.glob("*.json")]
    if scope is not None:
        rows = [r for r in rows if r["scope"] == scope]
    company = company_revision(root, project) if rows else None

    def current(row):
        return (row["revision"] == revision and company != ""
                and row.get("company_revision") == company)

    closed_by_scope = {}
    for row in rows:
        if row["disposition"] in ("transferred", "withdrawn") and verified_at_save(row, company):
            closed_by_scope.setdefault(row["scope"], set()).update(row.get("resolves", []))
    pending = [r for r in rows if r["id"] not in closed_by_scope.get(r["scope"], set())
               and r["disposition"] in ("pending", "disputed")]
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
        if row.get("life") == "temporary":
            today_iso = today or date.today().isoformat()
            if row.get("review_by") and today_iso > row["review_by"]:
                row["review_due"] = True
                problems.add("review_due")
            match = ENDS_WITH.fullmatch(row.get("ends_with", ""))
            if match:
                state_fn = issue_state_fn or (lambda repo, number: _issue_state(root, repo, number))
                try:
                    state = state_fn(match.group(1), int(match.group(2)))
                    if isinstance(state, str) and state.upper() == "CLOSED":
                        row["ending_issue_closed"] = True
                        row["decision_needed"] = "promote-or-withdraw"
                        problems.add("ending_issue_closed")
                    elif isinstance(state, str) and state.upper() == "OPEN":
                        row.pop("ending_issue_closed", None)
                        row.pop("decision_needed", None)
                except Exception:
                    problems.add("issue_status_unavailable")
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


REPLY = set("yes no ok okay go ahead do it please thanks continue proceed now".split())
RETRY_WAIT = 300  # seconds between attempts after three failures in a row


def topic_hashes(prompt):
    """Hashes of the words that name a subject. The prompt itself is never kept."""
    try:
        return {sha(word.encode())[:16] for word in retrieve.spoken(prompt) - REPLY}
    except (ValueError, UnicodeError):
        return set()


def lookup_due(root, session, prompt):
    """Return this session's lookup state when the prompt needs a lookup, else None.

    The attempt is saved as a failure before the lookup runs, because the hook can be killed while it waits.
    """
    # Finished-job and monitor events arrive as prompts; they never open a task.
    if len(prompt.split()) < 3 or re.match(r"\s*(?:\[SYSTEM NOTIFICATION|<[a-z-]+-(?:notification|event)\b)", prompt):
        return None
    if not isinstance(session, str) or not session:
        return {}
    try:
        base = private_base().parent / "pop-repo-knowledge" / "startup-seen"
        base.mkdir(mode=0o700, parents=True, exist_ok=True)
        path = base / sha(f"{session}\0{root}".encode())
        for old in base.iterdir():
            if time.time() - old.stat().st_mtime > 7 * 86400:
                old.unlink(missing_ok=True)
    except (OSError, ValueError):
        return {}
    try:
        state = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(state, dict) or not isinstance(state["failures"], int):
            raise ValueError("unreadable state")
    except (OSError, ValueError, KeyError):
        state = {"failures": 0}  # Unreadable means nothing was tried or given.
    if state["failures"] >= 3 and 0 <= time.time() - state.get("tried", 0) < RETRY_WAIT:
        return None
    if state.get("answered") and not state["failures"]:
        topic = topic_hashes(prompt)
        if len(topic) < 3 or topic <= set(state.get("words", ())):
            return None
    state.update(failures=state["failures"] + 1, tried=time.time())
    save_lookup(path, state)
    return {**state, "path": path}


def lookup_done(state, prompt, answered, given):
    """Record the outcome. A lookup that failed keeps the failure saved by lookup_due."""
    if answered and state.get("path"):
        save_lookup(state["path"], {
            "failures": 0, "tried": state["tried"], "answered": True,
            "words": sorted(set(state.get("words", ())) | topic_hashes(prompt)),
            "given": sorted(set(state.get("given", ())) | set(given))})


def save_lookup(path, state):
    try:
        path.touch(mode=0o600)
        path.write_text(json.dumps(state), encoding="utf-8")
    except OSError:
        pass


def pending_count(root):
    """Return only an opaque count after repository and company authority checks."""
    try:
        project = catalog.identity(root)[0]
        base = private_base()
        project_dir = base / project
        if not base.exists() or not project_dir.exists():
            return 0  # No notes, so there is nothing to check authority for.
        revision = official_revision(root)
        company = company_revision(root, project)
        if (revision is None or company == ""
                or (company is not None and (not isinstance(company, str)
                                             or not re.fullmatch(r"[a-f0-9]{40}", company)))):
            return None
        check_private_dir(base)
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


def pending_summary(root, *, today=None, issue_state_fn=None):
    count = pending_count(root)
    if count is None:
        return {"pending": None, "review_due": None, "ending_issue_closed": None}
    today_iso = today or date.today().isoformat()
    try:
        project = catalog.identity(root)[0]
        project_dir = private_base() / project
        if not project_dir.exists():
            return {"pending": count, "review_due": 0, "ending_issue_closed": 0}
        review_due = 0
        ending_closed = 0
        issue_check_unavailable = False
        owner = principal()
        company = company_revision(root, project)
        for task_dir in project_dir.iterdir():
            if task_dir.is_symlink() or not task_dir.is_dir() or not TOKEN.fullmatch(task_dir.name):
                continue
            check_private_dir(task_dir)
            groups = {}
            for path in task_dir.glob("*.json"):
                row = read(path)
                if row["principal"] == owner:
                    groups.setdefault(row["scope"], []).append(row)
            for rows in groups.values():
                closed = {i for row in rows if row["disposition"] in {"transferred", "withdrawn"}
                          and verified_at_save(row, company) for i in row.get("resolves", [])}
                for row in rows:
                    if (row["id"] in closed or row["disposition"] not in {"pending", "disputed"}
                            or row.get("life") != "temporary"):
                        continue
                    if row.get("review_by") and today_iso > row["review_by"]:
                        review_due += 1
                    match = ENDS_WITH.fullmatch(row.get("ends_with", ""))
                    if not match:
                        continue
                    state_fn = issue_state_fn or (lambda repo, number: _issue_state(root, repo, number))
                    try:
                        state = state_fn(match.group(1), int(match.group(2)))
                        if isinstance(state, str) and state.upper() == "CLOSED":
                            ending_closed += 1
                        elif not isinstance(state, str) or state.upper() != "OPEN":
                            issue_check_unavailable = True
                    except Exception:
                        issue_check_unavailable = True
        return {"pending": count, "review_due": review_due,
                "ending_issue_closed": None if issue_check_unavailable else ending_closed}
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
        return {"pending": count, "review_due": None, "ending_issue_closed": None}


def read_shared_notes(root, task, *, issue_reader=None, today=None):
    match = TASK_ISSUE.fullmatch(task) if isinstance(task, str) and TOKEN.fullmatch(task) else None
    if not match:
        return {"status": "not-applicable", "notes": []}
    issue_num = int(match.group(1))
    try:
        project, remote = catalog.identity(root)
        owner_repo = remote.removeprefix("github.com/")
        if issue_reader is None:
            raw = _issue_command(root, ["issue", "view", str(issue_num), "--repo", owner_repo,
                                        "--json", "state,comments"])
            issue = json.loads(raw)
        else:
            issue = issue_reader(owner_repo, issue_num)
    except Exception:
        return {"status": "read-failed", "error": "Unable to read shared temporary notes from issue.",
                "notes": []}
    if not isinstance(issue, dict):
        return {"status": "read-failed", "error": "Unable to read shared temporary notes from issue.",
                "notes": []}
    comments = issue.get("comments", [])
    if isinstance(comments, dict):
        comments = comments.get("nodes", comments.get("comments", []))
    notes = []
    resolved = set()
    today_iso = today or date.today().isoformat()
    from tools.repo_knowledge import tiering
    for comment in comments if isinstance(comments, list) else []:
        author = comment.get("author") if isinstance(comment, dict) else None
        if not isinstance(author, dict) or author.get("login") != "u2giants":
            continue
        body = comment.get("body")
        if not isinstance(body, str):
            continue
        resolved.update(RESOLVED_MARKER.findall(body))
        for marker in TEMP_MARKER.finditer(body):
            try:
                row = json.loads(marker.group(1), object_pairs_hook=catalog.unique)
            except (ValueError, TypeError, RecursionError):
                continue
            fields = ("version", "id", "project", "task", "scope", "decision", "consequence",
                      "review_by", "ends_with", "sensitivity", "life")
            if (not isinstance(row, dict) or set(row) != set(fields)
                    or type(row["version"]) is not int or row["version"] != 1
                    or not all(isinstance(row[k], str) for k in fields[1:])
                    or row.get("project") != project
                    or row.get("task") != task or row.get("life") != "temporary"
                    or row.get("sensitivity") != "public-safe"
                    or not re.fullmatch(r"[a-f0-9]{32}", row["id"])
                    or not TOKEN.fullmatch(row["scope"])):
                continue
            if row["ends_with"] != f"https://github.com/{owner_repo}/issues/{issue_num}":
                continue
            values = [value for value in row.values() if isinstance(value, str)]
            if (any(not value or len(value) > 1024 or SECRET.search(value)
                    or catalog.UNSAFE.search(value) or tiering.PROMPT_INJECTION_RE.search(value)
                    for value in values)):
                continue
            try:
                if date.fromisoformat(row["review_by"]).isoformat() != row["review_by"]:
                    continue
            except ValueError:
                continue
            if today_iso > row["review_by"]:
                row["review_due"] = True
            if issue.get("state") == "CLOSED":
                row.update(ending_issue_closed=True, decision_needed="promote-or-withdraw")
            notes.append(row)
    unique_notes = {row["id"]: row for row in notes if row["id"] not in resolved}
    return {"status": "ok", "issue_state": issue.get("state"),
            "notes": sorted(unique_notes.values(), key=lambda row: (row["scope"], row["id"]))}

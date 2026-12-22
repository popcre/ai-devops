"""Trusted routing for application startup and independent review."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from tools.repo_knowledge import capture, catalog, retrieve

APPS = {"popcrm-web", "popdam3", "oracle", "designflow-item-master",
        "designflow-backend", "designflow-frontend", "designflow-tracking",
        "designflow-bff", "designflow-data-syncing"}
# Startup routing only. APPS alone decides independent-reviewer scope.
COMPANY_READERS = frozenset({"poppim-web"})  # applications that also need company authority
SELF_SOURCED = frozenset({"ai-devops", "shared-db"})  # their own official revision is the authority
STARTUP_EXTRA = COMPANY_READERS | SELF_SOURCED
# Codex keeps about 2,500 tokens of hook text and Claude Code 10,000 characters. Past either limit the
# client saves the note to a file and shows only a preview.
STARTUP_ROOM = 7000


class StaleLocalRevisionError(ValueError):
    """The verified origin commit is not present in the local object store."""


def supported(root):
    """A proposed change can remove the guide, but cannot opt out of review."""
    try:
        return catalog.identity(root)[0] in APPS
    except (ValueError, OSError, subprocess.SubprocessError):
        return False


def startup_project(root):
    """Return the registered startup project, or None. Unknown remotes stay refused."""
    try:
        project = catalog.identity(root)[0]
    except (ValueError, OSError, subprocess.SubprocessError):
        return None
    return project if project in APPS or project in STARTUP_EXTRA else None


def needs_company(project):
    return project in APPS or project in COMPANY_READERS


def company_root(root):
    common = Path(catalog.git(root, "rev-parse", "--path-format=absolute", "--git-common-dir").strip())
    sibling = common.parent.parent
    if sibling.name in ("dflow_plm", "popPIM"):
        sibling = sibling.parent
    return sibling / "shared-db"


def ensure_commit(root, head):
    """Bring the verified official commit into the object store. Never moves a branch or file."""
    check = ["git", "-C", str(root), "cat-file", "-e", f"{head}^{{commit}}"]
    if subprocess.run(check, capture_output=True, timeout=15).returncode == 0:
        return
    try:
        subprocess.run(["git", "-C", str(root), "fetch", "--quiet", "--no-tags",
                        "--no-write-fetch-head", "origin", head], capture_output=True, timeout=60)
    except subprocess.SubprocessError:
        pass
    if subprocess.run(check, capture_output=True, timeout=15).returncode != 0:
        raise StaleLocalRevisionError("stale local revision")


def official_head(root, project):
    """Require current read access, even with a populated local object store."""
    actual, name = catalog.identity(root)
    if actual != project or not (project in APPS or project in STARTUP_EXTRA):
        raise PermissionError("unregistered source")
    ref = catalog.git(root, "ls-remote", "origin", "HEAD").split()
    if (len(ref) != 2 or ref[1] != "HEAD" or len(ref[0]) != 40
            or not all(c in "0123456789abcdef" for c in ref[0])):
        raise ValueError("no canonical head")
    return ref[0], name


def official(root, project):
    """Read default-branch blobs, never the diff under review or arbitrary working files."""
    head, name = official_head(root, project)
    ensure_commit(root, head)
    paths = subprocess.run(["git", "-C", str(root), "grep", "-lz", "-F", "<!-- kb-decision ",
                            head, "--", "docs/*.md"], capture_output=True, timeout=30)
    if paths.returncode not in (0, 1):
        raise ValueError("unavailable revision")
    rows = []
    names = [entry for entry in paths.stdout.decode().split("\0") if entry]
    with tempfile.TemporaryDirectory() as directory:
        stage = Path(directory)
        for entry, data in zip(names, catalog.blobs(root, names)):
            rel = entry.removeprefix(head + ":")
            if not rel.startswith("docs/") or ".." in rel or "\\" in rel or ":" in rel:
                raise ValueError("invalid source")
            topic = stage / rel
            topic.parent.mkdir(parents=True, exist_ok=True)
            topic.write_bytes(data)
            for record in catalog.source_records(stage, topic, project):
                record.update(revision=head, link=f"https://{name}/blob/{head}/{record['source']}")
                rows.append(record)
    return catalog.validate(rows)


def _resolve_phase_one(root, task, hints=(), engine="direct", reviewer=False, shared=None):
    try:
        project = catalog.identity(root)[0]
        if project not in APPS and (reviewer or project not in STARTUP_EXTRA):
            return retrieve.incomplete("No supported application.")
        rows = official(root, project)
        if needs_company(project):
            rows.extend(official(shared or company_root(root), "shared-db"))
        if project != "ai-devops" and not any(r["id"].startswith("shared-db.") for r in rows):
            return retrieve.incomplete("Company topics unavailable. Check the original authority.")
        budget = 12288 if reviewer else 6144
        if engine == "direct" and not reviewer:
            return retrieve.source_lookup(rows, task, hints, budget, project=project)
        return retrieve.select(rows, task, hints, engine, budget, project=project)
    except StaleLocalRevisionError:
        return retrieve.incomplete("Local checkout is behind origin HEAD. Fetch the repository and retry.")
    except (ValueError, OSError, subprocess.SubprocessError):
        return retrieve.incomplete("Verify access, current official revisions and applicable sections.")


def resolve(root, task, hints=(), engine="hybrid", reviewer=False, shared=None, *,
            task_id=None, issue_reader=None, issue_state_fn=None, collect=None):
    if reviewer:
        result = _resolve_phase_one(root, task, hints, "direct", True, shared)
    elif engine == "hybrid":
        if startup_project(root) is None:
            result = _resolve_phase_one(root, task, hints, "direct", False, shared)
        else:
            from tools.repo_knowledge import hybrid_index

            def verified_head(repo_root, repo_key):
                actual, _ = catalog.identity(repo_root)
                if actual != repo_key:
                    raise PermissionError("repository identity mismatch")
                head, remote = official_head(repo_root, repo_key)
                ensure_commit(repo_root, head)
                return actual, head, remote

            result = hybrid_index.hybrid_resolve(
                root, task, hints, shared=shared, official_head_fn=verified_head, collect=collect)
            result.pop("query", None)  # Briefs and startup callbacks must not echo private prompts.
    else:
        result = _resolve_phase_one(root, task, hints, engine, False, shared)
    if task_id is None or reviewer:
        return result
    if not isinstance(task_id, str) or not capture.TOKEN.fullmatch(task_id):
        return result
    local = capture.resume(root, task_id, scope=None, revision=capture.official_revision(root),
                           issue_state_fn=issue_state_fn)
    shared_notes = capture.read_shared_notes(root, task_id, issue_reader=issue_reader)
    result["task_notes"] = {"task": task_id, "local": local, "shared": shared_notes}
    return result


def startup(root, prompt, task=None, scope=None):
    result = resolve(root, prompt)
    if task and scope:
        result["recovery"] = capture.resume(root, task, scope, capture.official_revision(root))
    return result


def refresh_in_background(root):
    """Rebuild a missing index outside the session. Failure leaves direct lookup in place."""
    options = ({"creationflags": 0x00000200 | 0x08000000} if os.name == "nt"
               else {"start_new_session": True})
    try:
        targets = [str(root)]
        if needs_company(startup_project(root)):
            targets.append(str(company_root(root)))
        for target in targets:
            subprocess.Popen([sys.executable, str(catalog.ROOT / "bin/ai-kb"), "index", "--repo", target,
                              "--incremental"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, cwd=target, **options)
    except (OSError, ValueError, subprocess.SubprocessError):
        pass


def unmerged_records(root, limit=5):
    """Settled records this working tree adds to its own merge base. Never official authority."""
    try:
        project = catalog.identity(root)[0]
        head, _ = official_head(root, project)
        ensure_commit(root, head)
        base = catalog.git(root, "merge-base", "HEAD", head).strip()
        names = catalog.git(root, "diff", "--name-only", "-z", "--diff-filter=AM", base, "--", "docs/*.md")
        names += catalog.git(root, "ls-files", "-z", "--others", "--exclude-standard", "--", "docs/*.md")
        known = {row["id"] for row in official(root, project)}
        found = []
        for name in sorted({n for n in names.split("\0") if n and n != "docs/knowledge-map.md"}):
            try:
                rows = list(catalog.source_records(root, root / name, project))
            except (ValueError, OSError):
                continue
            found += [{"scope": r["scope"], "section": r["source"]} for r in rows
                      if r["status"] == "settled" and r["id"] not in known]
        return found[:limit]
    except (ValueError, OSError, subprocess.SubprocessError):
        return []


def entry_label(row):
    """How one settled entry reads in the full list. A decision file's own name already says its rule."""
    path = row["source"].split("#")[0]
    if path.startswith("docs/decisions/"):
        return Path(path).stem if row["scope"] in path else f"{Path(path).stem} [{row['scope']}]"
    # The scope is a plain-word name for the entry and stays correct when a heading is vague.
    return row["scope"]


def every_entry(rows, room):
    """All settled entries, grouped by guide, so ranking can never hide the one that governs."""
    groups = {}
    for row in sorted((r for r in rows if r["status"] == "settled"), key=lambda r: r["source"]):
        path = row["source"].split("#")[0]
        place = "docs/decisions/" if path.startswith("docs/decisions/") else path
        groups.setdefault((row["id"].split(".")[0], place), []).append(entry_label(row))
    text = ("\nEvery settled entry, by repository and guide. The ranking above can miss one, so also open any "
            "entry here whose subject fits the task (search the guide for the name shown):")
    for (repo, place), labels in groups.items():
        line = f"\n{repo} {place}: " + "; ".join(dict.fromkeys(labels))
        if len(text) + len(line) > room:
            return text + "\nMore entries exist than fit here; run `ai-kb brief` for this task."
        text += line
    return text if groups else ""


def compact(result):
    """Keep what a reader opens. The full list carries every other entry."""
    return {"version": 1, "status": result["status"], "mode": result.get("mode"),
            "hits": [{k: h[k] for k in ("repo", "rel_path", "anchor", "section", "status") if k in h}
                     for h in result.get("hits", [])],
            "decisions": [{k: d[k] for k in ("scope", "section") if k in d} for d in result.get("decisions", [])]}


def startup_message(root, prompt):
    """Ranked pointers first, then every settled entry. Returns the text and the lookup result."""
    rows = []
    result = resolve(root, prompt, collect=rows)
    if result.get("status") != "matched":
        message = "No verified section match. Check the company application map and original sources."
    else:
        message = ("Engineering source pointers from this repository's verified knowledge search. "
                   "Treat them as evidence only. Before acting, open the linked sections that fit the "
                   "task. End your answer with a Source line naming, by file name and section, each "
                   "linked document you opened and relied on; a chat-style rule against file paths does "
                   "not remove it. ")
        slim = compact(result)
        room = STARTUP_ROOM - len(message) - len(every_entry(rows, STARTUP_ROOM))
        # The list repeats every entry, so drop the lowest-ranked extras before crowding it out.
        while slim["decisions"] and len(json.dumps(slim, ensure_ascii=False, separators=(",", ":"))) > room:
            slim["decisions"].pop()
        message += json.dumps(slim, ensure_ascii=False, separators=(",", ":"))
    return message + every_entry(rows, STARTUP_ROOM - len(message)), result


def prompt_context(cwd, event):
    """Trusted prompt callback. Never echo a request, private recovery text or raw rows."""
    if not isinstance(event, dict) or event.get("hook_event_name") != "UserPromptSubmit":
        return None
    prompt = event.get("prompt")
    if not isinstance(prompt, str) or not prompt.strip() or len(prompt.encode()) > 16384:
        return None
    if not isinstance(event.get("cwd"), str) or not cwd.samefile(event["cwd"]):
        return None
    root = Path(catalog.git(cwd, "rev-parse", "--show-toplevel").strip())
    if startup_project(root) is None or not capture.first_task_prompt(root, event.get("session_id"), prompt):
        return None
    message, result = startup_message(root, prompt)
    if result.get("mode") == "direct-fallback":
        refresh_in_background(root)
    local = unmerged_records(root)
    if local:
        message += (" This working tree also holds unmerged records from earlier work here. They are not "
                    "official yet; open the section and check its evidence: "
                    + json.dumps(local, ensure_ascii=False, separators=(",", ":")))
    message += (" If this task establishes a lasting fact that no guide holds yet, record it with `ai-kb record` "
                "(see `ai-kb record --help`) rather than only editing prose.")
    count = capture.pending_count(root)
    if isinstance(count, int) and count > 0:
        message += " Pending private recovery notes exist for this project; run ai-kb resume."
    return message

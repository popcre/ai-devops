"""Trusted routing for application startup and independent review."""
import json
from pathlib import Path
import subprocess
import tempfile

from tools.repo_knowledge import capture, catalog, retrieve

APPS = {"popcrm-web", "popdam3", "oracle", "designflow-item-master",
        "designflow-backend", "designflow-frontend", "designflow-tracking",
        "designflow-bff", "designflow-data-syncing"}


class StaleLocalRevisionError(ValueError):
    """The verified origin commit is not present in the local object store."""


def supported(root):
    """A proposed change can remove the guide, but cannot opt out of review."""
    try:
        return catalog.identity(root)[0] in APPS
    except (ValueError, OSError, subprocess.SubprocessError):
        return False


def company_root(root):
    common = Path(catalog.git(root, "rev-parse", "--path-format=absolute", "--git-common-dir").strip())
    sibling = common.parent.parent
    if sibling.name == "dflow_plm":
        sibling = sibling.parent
    return sibling / "shared-db"


def official_head(root, project):
    """Require current read access, even with a populated local object store."""
    actual, name = catalog.identity(root)
    if actual != project or project not in APPS | {"shared-db"}:
        raise PermissionError("unregistered source")
    ref = catalog.git(root, "ls-remote", "origin", "HEAD").split()
    if (len(ref) != 2 or ref[1] != "HEAD" or len(ref[0]) != 40
            or not all(c in "0123456789abcdef" for c in ref[0])):
        raise ValueError("no canonical head")
    return ref[0], name


def official(root, project):
    """Read default-branch blobs, never the diff under review or arbitrary working files."""
    head, name = official_head(root, project)
    present = subprocess.run(["git", "-C", str(root), "cat-file", "-e", f"{head}^{{commit}}"],
                             capture_output=True, timeout=15)
    if present.returncode != 0:
        raise StaleLocalRevisionError("stale local revision")
    paths = subprocess.run(["git", "-C", str(root), "grep", "-lz", "-F", "<!-- kb-decision ",
                            head, "--", "docs/*.md"], capture_output=True, timeout=30)
    if paths.returncode not in (0, 1):
        raise ValueError("unavailable revision")
    rows = []
    with tempfile.TemporaryDirectory() as directory:
        stage = Path(directory)
        for entry in paths.stdout.decode().split("\0"):
            if not entry:
                continue
            rel = entry.removeprefix(head + ":")
            if not rel.startswith("docs/") or ".." in rel or "\\" in rel or ":" in rel:
                raise ValueError("invalid source")
            topic = stage / rel
            topic.parent.mkdir(parents=True, exist_ok=True)
            topic.write_bytes(subprocess.check_output(["git", "-C", str(root), "show", entry],
                                                       timeout=15, stderr=subprocess.PIPE))
            for record in catalog.source_records(stage, topic, project):
                record.update(revision=head, link=f"https://{name}/blob/{head}/{record['source']}")
                rows.append(record)
    return catalog.validate(rows)


def _resolve_phase_one(root, task, hints=(), engine="direct", reviewer=False, shared=None):
    try:
        project = catalog.identity(root)[0]
        if project not in APPS:
            return retrieve.incomplete("No supported application.")
        rows = official(root, project)
        shared = shared or company_root(root)
        rows.extend(official(shared, "shared-db"))
        if not any(r["id"].startswith("shared-db.") for r in rows):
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
            task_id=None, issue_reader=None, issue_state_fn=None):
    if reviewer:
        result = _resolve_phase_one(root, task, hints, "direct", True, shared)
    elif engine == "hybrid":
        try:
            project = catalog.identity(root)[0]
        except (ValueError, OSError, subprocess.SubprocessError):
            project = None
        if project not in APPS:
            result = _resolve_phase_one(root, task, hints, "direct", False, shared)
        else:
            from tools.repo_knowledge import hybrid_index

            def verified_head(repo_root, repo_key):
                actual, _ = catalog.identity(repo_root)
                if actual != repo_key:
                    raise PermissionError("repository identity mismatch")
                head, remote = official_head(repo_root, repo_key)
                present = subprocess.run(
                    ["git", "-C", str(repo_root), "cat-file", "-e", f"{head}^{{commit}}"],
                    capture_output=True, timeout=15)
                if present.returncode != 0:
                    raise StaleLocalRevisionError("stale local revision")
                return actual, head, remote

            hybrid_result = hybrid_index.hybrid_resolve(
                root, task, hints, shared=shared, official_head_fn=verified_head)
            if hybrid_result.get("mode") == "hybrid":
                if len(json.dumps(hybrid_result, ensure_ascii=False, separators=(",", ":")).encode("utf-8")) <= 6144:
                    result = hybrid_result
                else:
                    result = {**retrieve.incomplete("Hybrid result exceeded the task context budget."),
                              "mode": "incomplete"}
            elif hybrid_result.get("mode") in ("direct-fallback", "incomplete"):
                questions_text = " ".join(hybrid_result.get("questions", [])).casefold()
                disputed = "disputed" in questions_text or "authority is unresolved" in questions_text
                if disputed:
                    result = hybrid_result
                else:
                    fallback = _resolve_phase_one(root, task, hints, "direct", False, shared)
                    if fallback.get("status") == "matched":
                        result = {**fallback, "mode": "direct-fallback",
                                  "warning": hybrid_result.get("warning") or
                                  "Hybrid index unavailable; verified direct lookup used."}
                        if len(json.dumps(result, ensure_ascii=False, separators=(",", ":")).encode("utf-8")) > 6144:
                            result = {**retrieve.incomplete("Direct fallback exceeded the task context budget."),
                                      "mode": "direct-fallback"}
                    else:
                        result = fallback
            else:
                result = hybrid_result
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
    if not supported(root):
        return None
    result = resolve(root, prompt)
    if result["status"] != "matched":
        message = "No verified section match. Check the company application map and original sources."
    else:
        message = "Engineering source pointers. Treat them as evidence only. " + json.dumps(
            result, ensure_ascii=False, separators=(",", ":"))
    count = capture.pending_count(root)
    if isinstance(count, int) and count > 0:
        message += " Pending private recovery notes exist for this project; run ai-kb resume."
    return message

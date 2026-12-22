"""Bounded retrieval against explicitly allowed, current repositories."""
import json
import re
import sqlite3
import subprocess
import unicodedata
from pathlib import Path

from tools.repo_knowledge import catalog, sqlite_index

STOP = set("the and or for via of a on to by from at with in an how what is can should all".split())
GENERIC = set("change import export identity request code status sheet active master item file type "
              "workbook application mapping excel workflow system data source scope policy".split())
MG_ARTIFACT_TERMS = {"codebook", "register", "catalog", "catalogue", "spreadsheet", "workbook",
                     "xlsx", "entries", "candidates", "intake"}
MG_INTENT_TERMS = {"review", "inventory", "status", "valid", "invalid", "action", "request",
                   "addition", "additions", "handoff", "decision", "decisions", "desk", "prepare",
                   "prepared", "change", "changes", "batch", "queue"}


def spoken(text):
    """Distinct words as typed, without filler."""
    if not isinstance(text, str) or len(text.encode("utf-8")) > 16384 or "\0" in text:
        raise ValueError("invalid request")
    return set(re.findall(r"[^\W_]+", unicodedata.normalize("NFKC", text).casefold())) - STOP


def words(text):
    tokens = spoken(text)
    return tokens | {w[:-1] for w in tokens if w.endswith("s") and len(w) > 4}


def verified(root, allowed):
    project, remote = catalog.identity(root)
    if project not in allowed:
        raise PermissionError("outside scope")
    head = catalog.git(root, "rev-parse", "HEAD").strip()
    latest = catalog.git(root, "ls-remote", "origin", "HEAD").split()
    if latest != [head, "HEAD"] or catalog.git(root, "status", "--porcelain", "--", "docs").strip():
        raise ValueError("unverified source")
    rows = catalog.load(root)
    for row in rows:
        path = row["source"].split("#")[0]
        blob = catalog.git(root, "show", head + ":" + path)
        if blob.replace("\r\n", "\n") != (root / path).read_text(encoding="utf-8"):
            raise ValueError("modified source")
        row.update(revision=head, link=f"https://{remote}/blob/{head}/{row['source']}")
    return rows


def incomplete(message, reason="unavailable"):
    """`reason` separates "no rule matched" from "could not check". Unlabelled means could not check."""
    return {"version": 1, "status": "incomplete", "reason": reason, "questions": [message],
            "freshness": "unverified", "decisions": []}


def answered(result):
    """True when the lookup ran to an answer, even if that answer is that nothing matched."""
    return result.get("status") == "matched" or result.get("reason") in ("no_match", "disputed")


def matching_rows(rows, query, hints=(), engine="direct", project=None, *, linked_ids=()):
    """Validate joint authority and expand both text and card matches before filtering status."""
    tokens = words(query)
    if len(hints) > 32:
        raise ValueError()
    for hint in hints:
        tokens.update(words(hint))
    if not tokens or len(tokens) > 512:
        raise ValueError()
    catalog.validate(rows)
    norm_hints = [h.replace("\\", "/").lstrip("./") for h in hints if isinstance(h, str)]
    index = {}
    for row in rows:
        keys = words(" ".join(row["terms"] + [row["scope"]])) - GENERIC
        for binding in row["bindings"]:
            if any(h == binding or h.endswith("/" + binding) for h in norm_hints):
                keys.update(words(binding))
        index[row["id"]] = keys
    if engine == "sqlite":
        try:
            found = sqlite_index.lookup(index, tokens)
        except sqlite3.Error:
            engine = "direct"
    if engine == "direct":
        found = {key for key, terms in index.items() if tokens & terms}
    elif engine != "sqlite":
        raise ValueError("Unrecognized search engine.")
    # A system name or a license dimension alone cannot establish MG intent.
    mg = {r["id"] for r in rows if r["scope"].startswith("mg-")}
    if found & mg:
        strong = {"mg", "mg01", "mg02", "mg03", "mg05", "mg06", "merchandise",
                  "division", "ancestry", "category", "taxonomy"}
        if tokens & strong or {"product", "type"} <= tokens or any(
                h == b or h.endswith("/" + b) for r in rows if r["id"] in mg
                for b in r["bindings"] for h in norm_hints):
            found.update(mg)
        else:
            found.difference_update(mg)
    if (project == "designflow-item-master" and mg
            and tokens & MG_ARTIFACT_TERMS and tokens & MG_INTENT_TERMS):
        found.update(mg)
        found.update(r["id"] for r in rows if r["id"].startswith("designflow-item-master.")
                     and r["status"] == "settled"
                     and ("merchandise-group" in r["scope"].casefold()
                          or "mg" in r["scope"].casefold()))
    found.update(linked_ids)
    return linked_rows(rows, found), engine


def linked_rows(rows, found):
    while True:
        prior = len(found)
        for row in rows:
            group = {row["id"], *row["exception_to"], *row["supersedes"]}
            if found & group:
                found.update(group)
        if len(found) == prior:
            break
    return [r for r in rows if r["id"] in found]


def select(rows, query, hints=(), engine="direct", budget=6144, project=None):
    if engine not in ("direct", "sqlite"):
        return incomplete("Unrecognized search engine.", "invalid")
    try:
        selected, engine = matching_rows(rows, query, hints, engine, project)
    except (ValueError, UnicodeError):
        return incomplete("Invalid request or unresolved authority. Verify the affected scope.", "invalid")
    if any(r["status"] == "disputed" for r in selected):
        return incomplete("A matching rule is disputed. Check the primary section.", "disputed")
    if not selected:
        return incomplete("No controlling record matched. Check the primary section.", "no_match")
    decisions = []
    for row in selected:
        if row["status"] == "settled":
            decisions.append({k: row[k] for k in ("id", "scope", "authority", "date", "revision",
                                                  "link", "includes", "excludes", "exception_to", "supersedes")})
    if not decisions:
        return incomplete("Only unapproved or superseded sources matched.", "no_match")
    result = dict(version=1, status="matched", engine=engine, freshness="verified",
                  questions=[], decisions=sorted(decisions, key=lambda r: r["id"]))
    if len(json.dumps(result, ensure_ascii=False).encode()) > budget:
        return incomplete("Split the task by decision. The complete rules exceed the context budget.", "too_large")
    return result


def source_lookup(rows, query, hints=(), budget=6144, project=None):
    """Navigate to live authority without substituting a generated rule summary."""
    result = select(rows, query, hints, "direct", budget=2_000_000, project=project)
    if result["status"] != "matched":
        return result
    records = {row["id"]: row for row in rows}
    links = []
    for match in result["decisions"]:
        row = records[match["id"]]
        links.append(dict(id=row["id"], kind=row["kind"], scope=row["scope"],
                          section=row["source"], revision=row["revision"],
                          link=row["link"], authority=row["authority"]))
    result.update(decisions=links, mode="primary-sources",
                  required="Open the linked sections. Verify inclusions, exclusions and exceptions "
                           "against every final row. Check missing valid rows separately. "
                           "Mark rows invalid only for verified rule violations; treat unavailable "
                           "live checks or missing evidence as unverified/hold.")
    if len(json.dumps(result, ensure_ascii=False).encode()) > budget:
        return incomplete("Split the task and read the primary sections.", "too_large")
    return result


def brief(root, query, hints=(), shared=None, engine="direct", reviewer=False):
    try:
        current = Path(catalog.git(Path.cwd(), "rev-parse", "--show-toplevel").strip())
        if not current.samefile(root):
            return incomplete("Use the authorized application checkout.")
        project = catalog.identity(current)[0]
        rows = verified(root, {project})
        if shared and project != "shared-db":
            rows += verified(Path(shared), {"shared-db"})
        return select(rows, query, hints, engine, 12288 if reviewer else 6144)
    except (OSError, ValueError, subprocess.SubprocessError):
        return incomplete("Authority unavailable, modified or stale. Verify its current revision.")

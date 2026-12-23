"""Validate and record durable, public-safe repository knowledge cards."""
from datetime import date
import json
import os
from pathlib import Path
import re
import tempfile
import time
import unicodedata

from . import boundary, catalog, capture, retrieve, tiering

DOC_KINDS = {"decision", "living", "ops", "spec"}
DECISION_KINDS = {"rule", "exception", "contract", "incident", "delivery"}
MAX_SKIPPED = 10
AUTHORITY = {"owner", "company", "application"}
NOTE_EVENT_FIELDS = {"disposition", "event_id", "id", "ends_with", "review_by", "resolves",
                     "delivery", "principal", "company_revision"}
EMAIL = re.compile(r"(?i)\b[\w.+-]+@[\w.-]+\.[a-z]{2,}\b")
PHONE = re.compile(r"(?<!\w)\+?\d[\d ().-]{7,}\d(?!\w)")
TRANSCRIPT = re.compile(r"(?i)(\.jsonl\b|transcripts?/|raw chat|chat transcript|verbatim transcript|transcript excerpt)")
CHAT_TURN = re.compile(r"(?im)^\s*(?:user|assistant|system|developer)\s*:")
SENSITIVE_LABEL = re.compile(r"(?i)\b(?:confidential|proprietary|restricted|customer data|employee id|social security|ssn)\b")
RECORD_RE = re.compile(r"<!-- kb-decision .* -->")
HEADING_RE = re.compile(r"^(#{1,6})\s+(.+?)\s*#*\s*$")
FENCE_RE = re.compile(r"^ {0,3}(`{3,}|~{3,})")


_SECRET_KEYWORD_RE = re.compile(
    r"(?i)(password|api[_ -]?key|bearer\s|private key|authorization:|secret|"
    r"gh[pousr]_|sk-|op://|://[^/ ]+@)"
)


def _is_safe_hyphenated_slug(token: str) -> bool:
    if token.startswith("docs/") and "/" in token:
        path_parts = token.split("/")
        if any(not re.fullmatch(r"[a-z0-9][a-z0-9_-]*", seg) or len(seg) > 24 for seg in path_parts[:-1]):
            return False
        token = path_parts[-1]
    if not re.fullmatch(r"[a-z0-9_]+(?:-+[a-z0-9_]+){2,}", token):
        return False
    parts = [p for p in re.split(r"-+", token) if p]
    alpha_words = sum(bool(re.fullmatch(r"[a-z]+(?:_[a-z]+)*", p)) and len(p) >= 2 for p in parts)
    return all(len(part) <= 24 for part in parts) and alpha_words >= 3


def _is_repository_file(text: str, match: re.Match, root: Path | None) -> bool:
    """A long source path looks like a key. Accept it only when it names a real file here."""
    if root is None or _SECRET_KEYWORD_RE.search(match.group(0)):
        return False
    start, end = match.span()
    while start and re.match(r"[\w./-]", text[start - 1]):
        start -= 1
    while end < len(text) and re.match(r"[\w./-]", text[end]):
        end += 1
    name = text[start:end].rstrip(".")
    if "/" not in name or name.startswith("/") or ".." in name:
        return False
    path = root / name
    return not _linked_inside(root, path) and path.is_file() and path.resolve().is_relative_to(root.resolve())


def _has_secret(text: str, root: Path | None = None, generated: tuple[str, ...] = ()) -> bool:
    for match in capture.SECRET.finditer(text):
        token = match.group(0)
        if len(token) >= 48 and _is_repository_file(text, match, root):
            continue
        if len(token) >= 48 and _is_safe_hyphenated_slug(token) and not _SECRET_KEYWORD_RE.search(token):
            if token in generated:
                continue
            if root and token.startswith("docs/") and re.match(r"\.md\b", text[match.end():]):
                path = root / (token + ".md")
                if not _linked_inside(root, path) and path.is_file() and path.resolve().is_relative_to(root):
                    continue
        return True
    return False


def _reject(text: str, root: Path | None = None, generated: tuple[str, ...] = ()) -> None:
    phone = any(sum(char.isdigit() for char in match.group()) >= 10 for match in PHONE.finditer(text))
    reasons = [reason for found, reason in (
        (_has_secret(text, root, generated), "a possible password, key or token"),
        (EMAIL.search(text), "an email address"), (phone, "a possible phone number"),
        (TRANSCRIPT.search(text) or CHAT_TURN.search(text), "chat or transcript text"),
        (SENSITIVE_LABEL.search(text), "a confidentiality or personal-data label"),
        (tiering.PROMPT_INJECTION_RE.search(text), "instruction-like text")) if found]
    if reasons:  # Name the rule, never the matched text.
        raise ValueError("unsafe or non-durable input: it contains " + " and ".join(reasons)
                         + ". Reword the fact without it and record again.")
    if any(ord(char) < 32 and char not in "\n\r\t" for char in text):
        raise ValueError("invalid control character")


def _slug(text: str) -> str:
    value = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode().lower()
    value = re.sub(r"[^a-z0-9]+", "-", value).strip("-")[:72].strip("-")
    if not value:
        raise ValueError("title must produce a usable file name")
    return value


def _linked_inside(root: Path, path: Path) -> bool:
    return any(candidate.is_symlink() for candidate in (path, *path.parents)
               if candidate == root or candidate.is_relative_to(root))


_heading_slug = catalog.heading_slug


def _section_bounds(path: Path, heading: str) -> tuple[str, str, int, int, int, str]:
    data = path.read_text(encoding="utf-8-sig")
    lines = data.splitlines(keepends=True)
    wanted = heading.strip().lstrip("#").strip()
    headings = []
    counts = {}
    fence = None
    for index, line in enumerate(lines):
        fence_match = FENCE_RE.match(line.rstrip("\r\n"))
        if fence_match:
            marker = fence_match[1]
            if fence is None:
                fence = marker
            elif marker.startswith(fence):
                fence = None
            continue
        if fence:
            continue
        found = re.fullmatch(r"#{1,6}\s+(.+)", line.rstrip("\r\n"))
        if not found:
            continue
        title = found.group(1)
        slug = _heading_slug(title)
        duplicate = counts.get(slug, 0)
        counts[slug] = duplicate + 1
        this_anchor = slug + (f"-{duplicate}" if duplicate else "")
        headings.append((index, len(re.match(r"#{1,6}", line).group()), title, this_anchor))
    match = next((item for item in headings
                  if item[2].casefold() == wanted.casefold() or item[3].casefold() == wanted.casefold()), None)
    if match is None:
        raise ValueError("target heading not found")
    start, level, _, anchor = match
    own_end = next((index for index, _, _, _ in headings if index > start), len(lines))
    end = next((index for index, found_level, _, _ in headings
                if index > start and found_level <= level), len(lines))
    return data, "".join(lines), start, end, own_end, anchor


def _section(path: Path, heading: str) -> tuple[str, str, int, int, str]:
    data, text, start, end, _, anchor = _section_bounds(path, heading)
    return data, text, start, end, anchor


def _safe_target(root: Path, spec: str, *, require_current: bool) -> tuple[Path, str, str]:
    if "#" not in spec:
        raise ValueError("--into must be PATH#heading")
    rel, heading = spec.split("#", 1)
    norm = tiering.normalize_rel_path(rel, "--into path")
    if not norm.startswith("docs/") or norm == "docs/knowledge-map.md":
        raise ValueError("target must be a current Markdown document under docs/; record the fact there "
                         "and link to it from any other file")
    path = root.joinpath(*norm.split("/"))
    if (_linked_inside(root, path) or not path.is_file()
            or not path.resolve().is_relative_to(root.resolve()) or path.suffix.casefold() != ".md"):
        raise ValueError("target must be a safe Markdown file inside the repository")
    header, error = catalog.HEADER["parse_header"](path.read_bytes())
    problem = catalog.HEADER["header_problem"](header, error)
    if problem:
        raise ValueError(problem)
    if require_current and header["status"] != "current":
        raise ValueError("settled decisions require a current target")
    if tiering.classify_document(norm, header) == tiering.HISTORICAL:
        raise ValueError("historical documents cannot receive new decisions")
    _, _, _, _, anchor = _section(path, heading)
    return path, heading, anchor


def _all_records(root: Path, project: str) -> list[dict]:
    rows = []
    docs = root / "docs"
    if docs.is_symlink():
        raise ValueError("linked docs directory")
    for path in sorted(docs.rglob("*.md")):
        if path.is_symlink():
            raise ValueError("linked document")
        if b"<!-- kb-decision" in path.read_bytes():
            rows.extend(catalog.source_records(root, path, project) or [])
    return catalog.validate(rows)


def _duplicate_candidates(root: Path, text: str, existing_records: list[dict] | None = None,
                          *, exclude: set[str] = frozenset(), threshold: float = 0.30,
                          skipped: set[str] | None = None) -> list[dict]:
    """Suggest similar sections. Unreadable plain prose is skipped and reported, never trusted."""
    query = retrieve.words(text)
    if not query:
        return []
    found = []
    for row in existing_records or []:
        if row.get("status") == "superseded" or row.get("source") in exclude:
            continue
        structured = retrieve.words(" ".join(row.get("terms", []) + [row.get("scope", "")] + row.get("includes", [])))
        if query & structured:
            found.append({"match_type": "direct-decision", "id": row["id"], "scope": row["scope"],
                          "section": row["source"], "status": row["status"]})
    project = catalog.identity(root)[0]
    for path in sorted((root / "docs").rglob("*.md")):
        if path.is_symlink() or not path.is_file():
            continue
        rel = path.relative_to(root).as_posix()
        try:
            cards = tiering.split_section_cards(project, path, rel, root=root)
        except (OSError, ValueError):
            if skipped is not None:
                skipped.add(rel)
            continue
        for card in cards:
            location = card.rel_path + "#" + card.anchor
            if location in exclude:
                continue
            try:
                candidate = retrieve.words(card.section + " " + card.body)
            except ValueError:
                if skipped is not None:
                    skipped.add(location)
                continue
            score = len(query & candidate) / max(1, min(len(query), len(candidate)))
            if score >= threshold:
                found.append({"match_type": "section-text", "section": location,
                              "title": card.section, "similarity": round(score, 3)})
    direct = [row for row in found if row["match_type"] == "direct-decision"]
    section = sorted((row for row in found if row["match_type"] == "section-text"),
                     key=lambda row: (-row["similarity"], row["section"]))[:5]
    return direct + section


def _write_updates(updates: dict[Path, str | None]) -> None:
    """Replace or move files together and restore original bytes on failure."""
    originals = {path: path.read_bytes() if path.exists() else None for path in updates}
    staged = {}
    touched = []
    try:
        for path, text in updates.items():
            if text is None:
                continue
            path.parent.mkdir(parents=True, exist_ok=True)
            with tempfile.NamedTemporaryFile(dir=path.parent, delete=False, suffix=".kb-pending") as stream:
                stream.write(text.encode("utf-8"))
                stream.flush()
                os.fsync(stream.fileno())
                staged[path] = Path(stream.name)
        for path, temporary in staged.items():
            os.replace(temporary, path)
            touched.append(path)
            if path.read_bytes() != updates[path].encode("utf-8"):
                raise ValueError("record readback mismatch")
        for path, text in updates.items():
            if text is None:
                touched.append(path)
                path.unlink(missing_ok=True)
                if path.exists():
                    raise ValueError("record move readback mismatch")
    except Exception:
        for path in reversed(touched):
            previous = originals[path]
            if previous is None:
                path.unlink(missing_ok=True)
            else:
                path.parent.mkdir(parents=True, exist_ok=True)
                with tempfile.NamedTemporaryFile(dir=path.parent, delete=False, suffix=".kb-rollback") as stream:
                    stream.write(previous)
                    stream.flush()
                    os.fsync(stream.fileno())
                    rollback = Path(stream.name)
                os.replace(rollback, path)
        raise
    finally:
        for temporary in staged.values():
            temporary.unlink(missing_ok=True)


def _boundary_accepts(target, text):
    """Scan the whole result. Text the guide already held may not block a clean addition."""
    if boundary.scan_payload(text.encode("utf-8")):
        return True
    if not target.is_file():
        return False
    before = target.read_text(encoding="utf-8")
    if boundary.scan_payload(before.encode("utf-8")):
        return False
    held = set(before.splitlines())
    added = "\n".join(line for line in text.splitlines() if line not in held)
    return boundary.scan_payload(added.encode("utf-8"))


def _validate_updates(root: Path, project: str, updates: dict[Path, str | None]) -> None:
    """Validate changed rendered files and unchanged docs as one resulting catalog."""
    changed_rel = {path.relative_to(root).as_posix() for path in updates}
    rows = []
    docs = root / "docs"
    with tempfile.TemporaryDirectory(prefix="ai-kb-validate-") as temporary:
        validation_root = Path(temporary)
        for path, rendered in updates.items():
            rel = path.relative_to(root).as_posix()
            if rendered is None or not rel.startswith("docs/") or path.suffix.casefold() != ".md":
                continue
            staged = validation_root.joinpath(*rel.split("/"))
            staged.parent.mkdir(parents=True, exist_ok=True)
            staged.write_text(rendered, encoding="utf-8")
            tiering.split_section_cards(project, staged, rel, root=validation_root)
            rows.extend(catalog.source_records(validation_root, staged, project) or [])
        if docs.exists():
            for path in sorted(docs.rglob("*.md")):
                rel = path.relative_to(root).as_posix()
                if rel in changed_rel:
                    continue
                if path.is_symlink():
                    raise ValueError("linked document")
                rows.extend(catalog.source_records(root, path, project) or [])
    catalog.validate(rows)


def _proof(root: Path, evidence: dict, requested_authority: str | None) -> tuple[str, str, str, str | None]:
    if not isinstance(evidence, dict) or not isinstance(evidence.get("type"), str):
        raise ValueError("evidence fields are required outside kb-decision metadata")
    for value in evidence.values():
        if isinstance(value, str):
            _reject(value, root)
    kind = evidence["type"]
    if kind == "engineering":
        if requested_authority in {"owner", "company"}:
            raise ValueError("engineering evidence cannot claim owner or company authority")
        pointer = evidence.get("pointer", "")
        if not isinstance(pointer, str) or not pointer.strip():
            raise ValueError("engineering evidence needs a file, commit, or test pointer")
        candidate = pointer.split(" and ", 1)[0].split("#", 1)[0].strip()
        if re.fullmatch(r"[a-f0-9]{7,40}", candidate):
            try:
                catalog.git(root, "cat-file", "-e", candidate + "^{commit}")
            except Exception as exc:
                raise ValueError("engineering commit evidence is not present in this repository") from exc
        else:
            rel = tiering.normalize_rel_path(candidate, "evidence pointer")
            proof_path = root.joinpath(*rel.split("/"))
            if (_linked_inside(root, proof_path) or not proof_path.is_file()
                    or not proof_path.resolve().is_relative_to(root.resolve())):
                raise ValueError("engineering evidence file or test must exist inside this repository")
        return "application", "settled", pointer, None
    if kind == "proposal":
        observed, question, authority = (evidence.get(key, "") for key in ("observed", "question", "authority"))
        if not all(isinstance(value, str) and value.strip() for value in (observed, question, authority)):
            raise ValueError("proposal needs observed evidence and one question for its named authority")
        return "application", "proposed", f"Observed: {observed}; question for {authority}: {question}", "proposal-requires-authority"
    if kind == "business-ruling":
        quote, author, ruling_date, source = (evidence.get(key, "") for key in
                                               ("quote", "author", "date", "source"))
        reason = None
        source_path = None
        source_rel = ""
        source_heading = ""
        if isinstance(source, str) and source.strip():
            source_rel, separator, source_heading = source.partition("#")
            if ".." in source_rel.replace("\\", "/").split("/"):
                raise ValueError("business ruling source cannot traverse outside the repository")
            if separator and not source_heading.strip():
                reason = "cited-section-not-found"
            try:
                norm = tiering.normalize_rel_path(source_rel)
                source_path = root.joinpath(*norm.split("/"))
                if _linked_inside(root, source_path) or not source_path.resolve().is_relative_to(root.resolve()):
                    raise ValueError("business ruling source must stay inside the repository")
            except ValueError as exc:
                if source_rel.replace("\\", "/").startswith("/") or re.match(r"^[A-Za-z]:", source_rel):
                    raise ValueError("business ruling source must stay inside the repository") from exc
                if "inside the repository" in str(exc):
                    raise
                reason = "invalid-source"
        if reason is None and not all(isinstance(value, str) and value.strip()
                                      for value in (quote, author, ruling_date, source)):
            reason = "missing-required-field"
        if reason is None:
            try:
                if date.fromisoformat(ruling_date).isoformat() != ruling_date:
                    raise ValueError
            except ValueError:
                reason = "invalid-date"
        if reason is None and (source_path is None or not source_path.is_file()):
            reason = "source-not-found"
        cited_text = ""
        if reason is None:
            try:
                if source_heading:
                    data, _, start, end, _ = _section(source_path, source_heading)
                    cited_text = "".join(data.splitlines(keepends=True)[start:end])
                else:
                    cited_text = source_path.read_text(encoding="utf-8-sig")
            except (OSError, ValueError, UnicodeError):
                reason = "cited-section-not-found"
        if reason is None and quote not in cited_text:
            reason = "quote-not-found"
        if reason is None and author.casefold() not in cited_text.casefold():
            reason = "author-not-attested"
        if reason is None:
            return "owner" if author.casefold() == "albert hazan" else "company", "settled", source, None
        named_authority = author if isinstance(author, str) and author.strip() else "the named business authority"
        message = (f"Unverified business ruling ({reason}); confirm exact quote, attribution, and date "
                   f"with {named_authority} before settling.")
        return "application", "proposed", message, reason
    raise ValueError("evidence type must be engineering, business-ruling, or proposal")


def _replace_header_value(contents: str, key: str, value: str) -> str:
    match = re.match(r"\A---\r?\n(.*?)\r?\n---\r?\n", contents, re.S)
    if not match:
        raise ValueError("cannot update document without valid frontmatter")
    header = match.group(1)
    pattern = re.compile(rf"(?m)^{re.escape(key)}\s*:.*$")
    if not pattern.search(header):
        raise ValueError(f"document frontmatter is missing {key}")
    updated = pattern.sub(f"{key}: {value}", header, count=1)
    return contents[:match.start(1)] + updated + contents[match.end(1):]


def _old_decision_line(contents: str, decision_id: str) -> tuple[str, dict]:
    for line in contents.splitlines():
        if not line.startswith("<!-- kb-decision "):
            continue
        obj = json.loads(line[len("<!-- kb-decision "):-4], object_pairs_hook=catalog.unique)
        if obj.get("id") == decision_id:
            return line, obj
    raise ValueError("superseded card could not be located safely")


def _references_file(root: Path, old_rel: str, old_name: str, old_path: Path) -> bool:
    for path in root.rglob("*.md"):
        if path == old_path or path.is_symlink() or not path.is_file():
            continue
        try:
            content = path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        if old_rel in content or old_name in content:
            return True
    return False


def _check_findability(root: Path, project: str, row_id: str,
                       questions: tuple[str, ...] | list[str]) -> dict:
    """Advisory top-3 findability check for everyday questions. Never blocks recording."""
    checked = []
    misses = 0
    try:
        rows = _all_records(root, project)
        for raw_q in questions:
            q = str(raw_q).strip()
            if not q:
                continue
            selected, _ = retrieve.matching_rows(rows, q, (), "direct", project)
            # Direct lookup returns unranked matches. Rank only its settled
            # results by the number of matching search terms, preserving ties.
            tokens = retrieve.words(q) - retrieve.GENERIC
            ranked = sorted(
                (row for row in selected if row["status"] == "settled"),
                key=lambda row: len(tokens & retrieve.words(" ".join(row["terms"] + [row["scope"]]))),
                reverse=True,
            )
            top_ids = [row["id"] for row in ranked[:3]]
            hit = row_id in top_ids
            if not hit:
                misses += 1
            checked.append({"question": q, "in_top_3": hit, "top_3_ids": top_ids})
    except Exception:
        return {"checked": checked, "misses": misses,
                "advisory": "findability check unavailable; recording succeeded"}
    advisory = (
        f"{misses} everyday question(s) missed top 3; consider adding clearer terms (non-blocking)."
        if misses else "all everyday questions returned this entry in the top 3"
    )
    return {"checked": checked, "misses": misses, "advisory": advisory}


def record(root: Path, *, scope: str, kind: str, title: str, into: str | None,
           create_new: bool, supersedes: str | None, payload: dict,
           retire_old_file: str = "auto",
           check_questions: tuple[str, ...] | list[str] = ()) -> dict:
    started = time.perf_counter()
    root = root.resolve(strict=True)
    project, _ = catalog.identity(root)
    if kind not in DOC_KINDS:
        raise ValueError("invalid doc-health kind")
    if retire_old_file not in {"auto", "in-place", "stale", "archive"}:
        raise ValueError("invalid old-file retirement mode")
    if (not re.fullmatch(r"[a-z0-9][a-z0-9.-]{0,127}", scope)
            or not isinstance(title, str) or not title.strip()):
        raise ValueError("invalid scope or title")
    if into and create_new:
        raise ValueError("choose exactly one of --into PATH#heading or --new")
    if not isinstance(payload, dict):
        raise ValueError("invalid structured body fields")
    if NOTE_EVENT_FIELDS & set(payload):
        raise ValueError("ai-kb note events cannot self-promote; pass verified durable knowledge fields only")
    allowed = {"subject", "statement", "evidence", "terms", "bindings", "includes", "excludes",
               "decision_kind", "authority", "exception_to", "life"}
    if set(payload) - allowed:
        raise ValueError("invalid structured body fields")
    life = payload.get("life", "lasting")
    if life != "lasting":
        raise ValueError("ai-kb record refuses temporary, uncertain, and chat-only items; use ai-kb note for non-lasting items")
    subject, statement = payload.get("subject"), payload.get("statement")
    if not all(isinstance(v, str) and v.strip() for v in (subject, statement)):
        raise ValueError("stdin JSON requires subject and statement")
    text = json.dumps(payload, ensure_ascii=False)
    _reject(scope)
    _reject(title)
    _reject(text, root)
    existing = _all_records(root, project)
    skipped: set[str] = set()
    if not into and not create_new:
        candidates = _duplicate_candidates(root, f"{subject} {statement}", existing, skipped=skipped)
        suggestions = candidates
        if not suggestions:
            suggestions = _duplicate_candidates(root, f"{subject} {statement}", existing, threshold=0)
        return {"status": "choose-destination", "suggested_sections": suggestions,
                "duplicate_candidates": candidates, "written": False,
                "skipped_references": sorted(skipped)[:MAX_SKIPPED],
                "elapsed_ms": round((time.perf_counter() - started) * 1000, 2)}
    authority, status, source_evidence, downgraded_reason = _proof(root, payload.get("evidence"), payload.get("authority"))
    decision_kind = payload.get("decision_kind", "incident" if kind == "living" else "rule")
    if decision_kind not in DECISION_KINDS:
        raise ValueError("invalid kb-decision kind")
    if payload.get("authority") and payload["authority"] != authority and status == "settled":
        raise ValueError("authority must match verified evidence")
    terms = payload.get("terms", [subject])
    bindings = payload.get("bindings", [])
    includes = payload.get("includes", [statement])
    excludes = payload.get("excludes", [])
    exception_to = payload.get("exception_to", [])
    for label, values in (("terms", terms), ("bindings", bindings), ("includes", includes),
                          ("excludes", excludes), ("exception_to", exception_to)):
        if not isinstance(values, list) or any(not isinstance(v, str) or not v.strip() for v in values):
            raise ValueError(f"{label} must be an array of non-empty strings")
        _reject(" ".join(values), root)
    if not terms or not includes:
        raise ValueError("terms and includes must not be empty")
    if decision_kind == "exception" and not exception_to:
        raise ValueError("exception decisions require exception_to settled decision IDs")

    old = next((row for row in existing if row["id"] == supersedes), None) if supersedes else None
    if supersedes and (old is None or old["status"] != "settled" or old["scope"].casefold() != scope.casefold()):
        raise ValueError("supersedes must name the settled decision in the same scope")
    active = [row for row in existing if row["status"] != "superseded" and row["scope"].casefold() == scope.casefold()]
    if active and (not old or any(row["id"] != old["id"] for row in active)):
        raise ValueError("active decision already owns this scope; choose update, exception, or explicit supersession")

    today = date.today().isoformat()
    if create_new:
        if kind != "decision":
            raise ValueError("--new supports kind decision only; use --into for an existing guide")
        rel = f"docs/decisions/{today}-{_slug(title)}.md"
        path = root / rel
        parents = [root / "docs", root / "docs" / "decisions"]
        if (path.exists() or any(parent.is_symlink() for parent in parents)
                or not path.resolve().is_relative_to(root)):
            raise ValueError("new destination already exists or is linked")
        heading = title
        anchor = _heading_slug(heading)
        contents = ("---\nsummary: Recorded repository decision.\nkind: decision\nstatus: current\n"
                    "read-when: Applying this decision\n---\n\n") + f"# {heading}\n\n"
    else:
        path, heading, anchor = _safe_target(root, into, require_current=status == "settled")
        rel = path.relative_to(root).as_posix()
        _, contents, start, _, own_end, anchor = _section_bounds(path, heading)
    suffix = f"{_slug(scope)}-{_slug(title)}"[:110].rstrip("-")
    row_id = f"{project}.{suffix}"
    previous_ids = [row["id"] for row in existing if not old or row["id"] != old["id"]]
    if row_id in previous_ids:
        raise ValueError("decision ID already exists")
    source = rel + "#" + anchor
    row = {"id": row_id, "kind": decision_kind, "scope": scope, "authority": authority,
           "date": today, "status": status, "source": source, "terms": terms, "bindings": bindings,
           "includes": includes, "excludes": excludes, "exception_to": exception_to,
           "supersedes": [supersedes] if supersedes else []}
    meta = "<!-- kb-decision " + json.dumps(row, ensure_ascii=False, separators=(",", ":")) + " -->"
    visible = f"\n{statement.strip()}\n\nEvidence: {source_evidence}\n\n{meta}\n"
    # The settled predecessor's generated slug can be just as long as the
    # replacement's. Only the exact, already validated same-scope ID qualifies.
    generated = (suffix, anchor, rel.removesuffix(".md"))
    if old and old["id"].startswith(project + "."):
        generated += (old["id"][len(project) + 1:],)
    _reject(visible, root, generated)
    candidates = _duplicate_candidates(root, f"{subject} {statement}", existing,
                                       exclude={old["source"]} if old else set(), skipped=skipped)
    if create_new:
        output = contents + visible
    else:
        lines = contents.splitlines(keepends=True)
        insertion = sum(len(part) for part in lines[:own_end])
        tail = contents[insertion:]
        sep = "\n" if tail.startswith("#") else ""
        output = contents[:insertion].rstrip() + "\n" + visible + sep + tail
    updates: dict[Path, str | None] = {path: output}
    if old:
        old_rel, old_anchor = old["source"].split("#", 1)
        old_path = root.joinpath(*tiering.normalize_rel_path(old_rel).split("/"))
        if _linked_inside(root, old_path) or not old_path.is_file() or not old_path.resolve().is_relative_to(root):
            raise ValueError("superseded source must be a safe repository file")
        original = old_path.read_text(encoding="utf-8")
        old_line, old_obj = _old_decision_line(original, old["id"])
        other_active = any(item["id"] != old["id"] and item["source"].split("#", 1)[0] == old_rel
                           and item["status"] != "superseded" for item in existing)
        shared = other_active or old_path == path or not old_rel.startswith("docs/decisions/")
        if shared:
            if retire_old_file in {"stale", "archive"}:
                raise ValueError("cannot retire whole shared guide while active rulings remain")
            retirement = "in-place"
        else:
            retirement = retire_old_file
            if retirement == "auto":
                retirement = "stale" if _references_file(root, old_rel, old_path.name, old_path) else "archive"
        old_obj["status"] = "superseded"
        if retirement == "archive":
            archive_rel = f"docs/archive/decisions/{old_path.name}"
            archive_path = root / archive_rel
            if (_linked_inside(root, archive_path) or archive_path.exists()
                    or any(parent.is_symlink() for parent in (root / "docs", root / "docs" / "archive",
                                                              root / "docs" / "archive" / "decisions"))):
                raise ValueError("archive destination already exists or is linked")
            archived_text = _replace_header_value(original, "kind", "archive")
            archived_text = _replace_header_value(archived_text, "status", "stale")
            old_obj["source"] = f"{archive_rel}#{old_anchor}"
            revised_line = "<!-- kb-decision " + json.dumps(old_obj, ensure_ascii=False, separators=(",", ":")) + " -->"
            archived_text = archived_text.replace(old_line, revised_line, 1)
            updates[archive_path] = archived_text
            updates[old_path] = None
        else:
            revised_line = "<!-- kb-decision " + json.dumps(old_obj, ensure_ascii=False, separators=(",", ":")) + " -->"
            old_output = original.replace(old_line, revised_line, 1)
            if retirement == "stale":
                old_output = _replace_header_value(old_output, "status", "stale")
            if old_path == path:
                output = output.replace(old_line, revised_line, 1)
                if retirement == "stale":
                    output = _replace_header_value(output, "status", "stale")
                updates[path] = output
            else:
                updates[old_path] = old_output
    for target, target_text in updates.items():
        if target_text is not None:
            boundary.require(lambda: _boundary_accepts(target, target_text), "the entry")
    _validate_updates(root, project, updates)
    _write_updates(updates)
    result = {"status": status, "id": row_id, "source": source,
              "supersedes": [supersedes] if supersedes else [], "duplicate_candidates": candidates,
              "written": True, "elapsed_ms": round((time.perf_counter() - started) * 1000, 2)}
    if skipped:
        result["skipped_references"] = sorted(skipped)[:MAX_SKIPPED]
    if downgraded_reason:
        result["downgraded_reason"] = downgraded_reason
    if check_questions:
        result["findability"] = _check_findability(root, project, row_id, check_questions)
    return result

"""Deterministic repository document tiers, section cards, and audit reports."""
from collections import defaultdict
from dataclasses import asdict, dataclass
import hashlib
import json
from pathlib import Path
import re
import subprocess

from . import catalog

AUTHORITATIVE = "authoritative"
REFERENCE = "reference"
HISTORICAL = "historical"
TIERS = (AUTHORITATIVE, REFERENCE, HISTORICAL)
MAX_CARD_CHARS = 1600
MAX_FILE_BYTES = 2_000_000
MAX_META_CHARS = 512
HISTORICAL_STATUSES = frozenset({"done", "stale", "archived", "retired", "superseded", "closed"})
HISTORICAL_KINDS = frozenset({"archive", "handoff"})
AUTHORITATIVE_PREFIXES = ("docs/business-rules/", "docs/decisions/")
REFERENCE_ONLY_PREFIXES = ("docs/bake-offs/", "evals/bakeoffs/", "docs/app-migration-notes/")
AUTHORITATIVE_KINDS = frozenset({"decision", "policy", "rule"})
ACTIVE_STATUSES = frozenset({"current", "open", "active", "settled"})
PROMPT_INJECTION_RE = re.compile(
    r"ignore\s+(?:all\s+|the\s+|any\s+)?(?:prior|previous|above)\s+(?:instructions?|rules?|prompts?)|"
    r"ignore\s+(?:all\s+|the\s+)?(?:prior|previous)|system\s+prompt|developer\s+message|"
    r"execute\s+(?:this\s+(?:command|script|shell|code|payload)|commands?\b)|jailbreak|override\s+(?:all\s+)?(?:rules|instructions|policy)|"
    r"javascript:|<\s*script\b|[\x00-\x08\x0b\x0c\x0e-\x1f]", re.I)
HEADING_RE = re.compile(r"#{1,6}\s+(.+)")
FENCE_RE = re.compile(r"^ {0,3}(`{3,}|~{3,})")
KB_DECISION_RE = re.compile(r"<!--\s*kb-decision\s+(.*?)\s*-->")
SKIP_DIRS = frozenset({"node_modules", ".git", ".claude", ".github", ".agents", ".lovable",
                       "skills", "templates", "tests", "transcripts", "config", "dist", "coverage"})
DEFAULT_HEADER_EXEMPT = ["AGENTS.md", "CLAUDE.md", "README.md", "HANDOFF.md", "HANDOFF.d/**"]


def _path_error(what: str, problem: str) -> ValueError:
    # Never echo the value: it can hold control characters or private text.
    return ValueError(f"invalid {what}: {problem}. Use a path from the repository root, "
                      "such as docs/architecture.md")


def normalize_rel_path(rel_path: str, what: str = "relative path") -> str:
    if not isinstance(rel_path, str) or not rel_path:
        raise _path_error(what, "it is empty or not text")
    if any(ord(ch) < 32 for ch in rel_path):
        raise _path_error(what, "it contains a line break or another control character")
    if ":" in rel_path:
        raise _path_error(what, "it contains a colon, so leave out any drive letter, web address or line number")
    value = rel_path.replace("\\", "/")
    if value.startswith("/"):
        raise _path_error(what, "it starts with a slash")
    parts = [part for part in value.split("/") if part not in ("", ".")]
    if not parts:
        raise _path_error(what, "it names no file")
    if ".." in parts:
        raise _path_error(what, "it contains '..'")
    return "/".join(parts)


def check_metadata_safe(frontmatter: dict[str, str] | None, *, title: str = "", section: str = "") -> None:
    if frontmatter is not None and not isinstance(frontmatter, dict):
        raise ValueError("prompt injection in metadata")
    fields = list((frontmatter or {}).items())
    fields.extend((("title", title), ("section", section)))
    for key, value in fields:
        if (not isinstance(key, str) or not isinstance(value, str)
                or (key.lower() in {"title", "section"} and len(value) > MAX_META_CHARS)
                or PROMPT_INJECTION_RE.search(key) or PROMPT_INJECTION_RE.search(value)):
            raise ValueError("prompt injection in metadata")


def _historical_path(norm: str) -> bool:
    low = norm.lower()
    parts = low.split("/")
    return (parts[0] in {"handoff.d", "verification", ".ai", ".cache", "archive"}
            or low == "handoff.md"
            or low.startswith(("docs/verification/", "docs/archive/", "docs/investigations/",
                               "docs/_drafts/", "docs/history/"))
            or "archive" in parts[:-1] or "archives" in parts[:-1])


def classify_document(rel_path: str, frontmatter: dict[str, str] | None = None) -> str:
    norm = normalize_rel_path(rel_path)
    check_metadata_safe(frontmatter)
    low = norm.lower()
    if _historical_path(norm):
        return HISTORICAL
    fm = frontmatter or {}
    status = str(fm.get("status", "")).strip().lower()
    kind = str(fm.get("kind", "")).strip().lower()
    if status in HISTORICAL_STATUSES or kind in HISTORICAL_KINDS:
        return HISTORICAL
    if low.startswith(REFERENCE_ONLY_PREFIXES):
        return REFERENCE
    if low.startswith(AUTHORITATIVE_PREFIXES):
        return AUTHORITATIVE
    if kind in AUTHORITATIVE_KINDS and status in ACTIVE_STATUSES:
        return AUTHORITATIVE
    return REFERENCE


@dataclass(frozen=True)
class Card:
    card_id: str
    repo: str
    rel_path: str
    anchor: str
    title: str
    section: str
    tier: str
    kind: str
    status: str
    body: str
    chunk_index: int = 0
    chunk_count: int = 1
    kb_decision_ids: tuple[str, ...] = ()
    digest: str = ""

    def __post_init__(self):
        if self.tier not in TIERS:
            raise ValueError("invalid tier")
        normalize_rel_path(self.rel_path)
        if not isinstance(self.body, str) or len(self.body) > MAX_CARD_CHARS:
            raise ValueError("oversized card")
        check_metadata_safe(None, title=self.title, section=self.section)

    def to_dict(self) -> dict:
        return asdict(self)


def _check_path(path: Path, norm: str, root: Path | None) -> None:
    if path.is_symlink():
        raise ValueError("symlink path")
    if root is not None:
        root_res = root.resolve(strict=True)
        rel = Path(norm)
        if any((root / component).is_symlink() for component in [rel, *rel.parents] if str(component) != "."):
            raise ValueError("symlink path")
        resolved = path.resolve(strict=True)
        if not resolved.is_relative_to(root_res):
            raise ValueError("path outside repository")


def _chunks(text: str) -> list[str]:
    text = text.strip()
    if not text:
        return []
    chunks = []
    while len(text) > MAX_CARD_CHARS:
        limit = MAX_CARD_CHARS
        boundary = max(text.rfind("\n\n", 0, limit + 1), text.rfind("\n", 0, limit + 1),
                       text.rfind(" ", 0, limit + 1), text.rfind("\t", 0, limit + 1))
        if boundary <= 0:
            raise ValueError("oversized unbreakable section chunk")
        chunk = text[:boundary].strip()
        if not chunk:
            raise ValueError("oversized unbreakable section chunk")
        chunks.append(chunk)
        text = text[boundary:].strip()
    if text:
        chunks.append(text)
    return chunks


def _document_header(norm: str, data: bytes):
    header, err = catalog.HEADER["parse_header"](data)
    if err and err != "no header":
        raise ValueError(err)
    tier = classify_document(norm, header)
    problem = catalog.HEADER["header_problem"](header, err)
    if header is not None and tier == AUTHORITATIVE and problem:
        raise ValueError(problem)
    return header or {}, tier, problem


def split_section_cards(repo_name: str, path: Path, rel_path: str, *, root: Path | None = None) -> list[Card]:
    norm = normalize_rel_path(rel_path)
    if (not isinstance(repo_name, str) or not repo_name.strip() or len(repo_name) > MAX_META_CHARS
            or not re.fullmatch(r"[\w.-]+", repo_name, re.UNICODE)
            or PROMPT_INJECTION_RE.search(repo_name)):
        raise ValueError("invalid repository name")
    _check_path(Path(path), norm, Path(root) if root is not None else None)
    if Path(path).stat().st_size > MAX_FILE_BYTES:
        raise ValueError("oversized file")
    data = Path(path).read_bytes()
    if len(data) > MAX_FILE_BYTES:
        raise ValueError("oversized file")
    header, tier, _ = _document_header(norm, data)
    text = data.decode("utf-8-sig")
    lines = text.replace("\r\n", "\n").replace("\r", "\n").splitlines()
    if lines and lines[0] == "---":
        for end in range(1, len(lines)):
            if lines[end] == "---":
                lines = lines[end + 1:]
                break
    sections = []
    current_title = Path(norm).stem
    current_anchor = "top"
    current_lines = []
    ids = []
    decision_id = re.compile(re.escape(repo_name) + r"\.[a-z0-9][a-z0-9.-]{0,110}")
    heading_counts = {}
    document_title = None
    fence = None
    for line in lines:
        fm = FENCE_RE.match(line)
        if fm:
            marker = fm.group(1)
            if fence is None:
                fence = marker
            elif marker.startswith(fence) and not line[fm.end():].strip():
                fence = None
            current_lines.append(line)
            continue
        if fence:
            current_lines.append(line)
            continue
        heading = HEADING_RE.fullmatch(line)
        if heading:
            if current_lines:
                sections.append((current_title, current_anchor, "\n".join(current_lines), ids))
            heading_title = heading.group(1).strip()
            if PROMPT_INJECTION_RE.search(heading_title):
                raise ValueError("prompt injection in metadata")
            slug = re.sub(r"[^\w -]", "", heading_title.lower()).strip().replace(" ", "-")
            slug = slug or "section"
            count = heading_counts.get(slug, 0)
            heading_counts[slug] = count + 1
            current_anchor = slug + (f"-{count}" if count else "")
            current_title = heading_title
            if line.startswith("# ") and document_title is None:
                document_title = heading_title
            current_lines = []
            ids = []
        else:
            current_lines.append(line)
            match = KB_DECISION_RE.fullmatch(line)
            if match:
                try:
                    record = json.loads(match.group(1), object_pairs_hook=catalog.unique)
                except (ValueError, RecursionError):
                    continue
                ident = record.get("id") if isinstance(record, dict) else None
                if isinstance(ident, str) and decision_id.fullmatch(ident):
                    ids.append(ident)
    if current_lines:
        sections.append((current_title, current_anchor, "\n".join(current_lines), ids))
    title = document_title or Path(norm).stem
    cards = []
    kind = str(header.get("kind", ""))
    status = str(header.get("status", ""))
    for section_title, anchor, body, ids in sections:
        clean = re.sub(r"<!--.*?-->", "", body, flags=re.S).strip()
        if not clean:
            continue
        check_metadata_safe(None, title=title, section=section_title)
        chunks = _chunks(clean)
        for index, chunk in enumerate(chunks):
            card_id = f"{repo_name}:{norm}#{anchor}"
            if len(chunks) > 1:
                card_id += f":part{index + 1}"
            cards.append(Card(card_id, repo_name, norm, anchor, title, section_title, tier, kind, status,
                              chunk, index, len(chunks), tuple(ids), hashlib.sha256(chunk.encode()).hexdigest()[:16]))
    return cards


@dataclass(frozen=True)
class AuditReport:
    repo: str
    tier_counts: dict
    card_counts: dict
    files: list
    rejected_files: list
    open_handoffs: list
    invalid_headers: list
    duplicate_sections: list
    authoritative_false_positives: list

    def to_dict(self, summary_only: bool = False) -> dict:
        result = asdict(self)
        if summary_only:
            result.pop("files", None)
        return result


def _discover(root: Path, repo_name: str) -> list[str]:
    if (root / ".git").exists():
        raw = subprocess.check_output(["git", "-C", str(root), "ls-files", "-z", "--", "*.md"])
        names = raw.decode("utf-8", "surrogateescape").split("\0")
    else:
        names = []
        stack = [(root, "", frozenset())]
        while stack:
            directory, prefix, ancestors = stack.pop()
            try:
                resolved = directory.resolve(strict=True)
                marker = str(resolved).casefold()
                if marker in ancestors:
                    continue
                entries = list(directory.iterdir())
            except OSError:
                continue
            for entry in entries:
                rel = f"{prefix}/{entry.name}" if prefix else entry.name
                if entry.is_symlink():
                    if entry.is_dir() or entry.name.lower().endswith(".md"):
                        names.append(rel)
                    continue
                if entry.is_dir():
                    if entry.name.lower() in SKIP_DIRS or (entry.name.lower() == "shared-db" and repo_name != "shared-db"):
                        continue
                    stack.append((entry, rel, ancestors | {marker}))
                elif entry.name.lower().endswith(".md"):
                    names.append(rel)
    out = []
    for name in names:
        if not name:
            continue
        try:
            norm = normalize_rel_path(name)
        except ValueError:
            out.append(name)
            continue
        parts = norm.lower().split("/")
        if any(part in SKIP_DIRS or (part == "shared-db" and repo_name != "shared-db") for part in parts[:-1]):
            continue
        out.append(norm)
    return sorted(set(out))


def audit_repository(root: Path) -> AuditReport:
    root = Path(root).resolve(strict=True)
    if not root.is_dir():
        raise ValueError("repository root is not a directory")
    try:
        repo_name = catalog.identity(root)[0] if (root / ".git").exists() else root.name
    except (ValueError, OSError, subprocess.SubprocessError, KeyError):
        repo_name = root.name
    exclude = []
    if (root / ".doc-health.json").exists():
        try:
            config = catalog.HEADER["load_config"](root)
        except (OSError, ValueError, RuntimeError) as exc:
            raise ValueError(f"invalid .doc-health.json: {exc}") from exc
        exempt = [catalog.HEADER["glob_regex"](p) for p in config["header_exempt"]]
        exclude = [catalog.HEADER["glob_regex"](p) for p in config["exclude"]]
    else:
        exempt = [catalog.HEADER["glob_regex"](p) for p in DEFAULT_HEADER_EXEMPT]
    tier_counts = {tier: 0 for tier in TIERS}
    card_counts = {AUTHORITATIVE: 0, REFERENCE: 0, HISTORICAL: 0, "active_total": 0}
    files, rejected, handoffs, invalid = [], [], [], []
    duplicate_pool = defaultdict(list)
    false_positives = []
    for rel in _discover(root, repo_name):
        if catalog.HEADER["matches"](rel, exclude):
            continue
        path = root / rel
        try:
            _check_path(path, rel, root)
            with path.open("rb") as stream:
                head = stream.read(4096)
            fm, tier, problem = _document_header(rel, head)
            cards = [] if tier == HISTORICAL else split_section_cards(repo_name, path, rel, root=root)
        except (ValueError, OSError) as exc:
            rejected.append({"rel_path": rel, "reason": str(exc)})
            continue
        status = str(fm.get("status", ""))
        kind = str(fm.get("kind", ""))
        tier_counts[tier] += 1
        card_counts[tier] += len(cards)
        has_decision = any(card.kb_decision_ids for card in cards)
        files.append({"rel_path": rel, "tier": tier, "kind": kind, "status": status,
                      "header_valid": not bool(problem), "header_problem": problem,
                      "card_count": len(cards), "has_kb_decision": has_decision})
        if rel.lower().startswith("handoff.d/") and status.strip().lower() not in {"done", "closed", "retired", "archived"}:
            handoffs.append({"rel_path": rel, "issue": fm.get("issue", ""), "status": status,
                             "owner": fm.get("owner", ""),
                             "has_contract_block": bool(fm.get("issue") and fm.get("status") and fm.get("owner"))})
        if tier in {AUTHORITATIVE, REFERENCE} and not catalog.HEADER["matches"](rel, exempt) and problem:
            invalid.append({"rel_path": rel, "tier": tier, "problem": problem})
        low = rel.lower()
        if tier == AUTHORITATIVE and _historical_path(rel):
            false_positives.append(rel)
        if tier in {AUTHORITATIVE, REFERENCE}:
            for card in cards:
                normalized = re.sub(r"\s+", " ", card.body).strip().lower()
                if len(normalized) >= 120:
                    fingerprint = hashlib.sha256(normalized.encode()).hexdigest()
                    duplicate_pool[fingerprint].append({"rel_path": rel, "tier": tier, "anchor": card.anchor,
                                                        "section_title": card.section, "char_len": len(normalized)})
    duplicates = []
    for fingerprint, rows in sorted(duplicate_pool.items()):
        locations_by_path = {}
        for row in rows:
            locations_by_path.setdefault(row["rel_path"], row)
        if len(locations_by_path) < 2:
            continue
        unique_rows = list(locations_by_path.values())
        duplicates.append({"fingerprint": fingerprint, "section_title": unique_rows[0]["section_title"],
                           "char_len": unique_rows[0]["char_len"],
                           "locations": [{k: row[k] for k in ("rel_path", "tier", "anchor")} for row in unique_rows]})
    card_counts["active_total"] = card_counts[AUTHORITATIVE] + card_counts[REFERENCE]
    return AuditReport(repo_name, tier_counts, card_counts, files, rejected, handoffs, invalid, duplicates,
                       false_positives)

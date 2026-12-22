"""Read only explicit, section-scoped decisions from registered projects."""
from datetime import date
import hashlib
import json
from pathlib import Path
import re
import runpy
import subprocess

ROOT = Path(__file__).resolve().parents[2]
HEADER = runpy.run_path(str(ROOT / "bin/ai-doc-health"))
ARRAYS = set("terms bindings includes excludes exception_to supersedes".split())
KEYS = ARRAYS | set("id kind scope authority date status source".split())
UNSAFE = re.compile(r"[\x00-\x1f<>$\\{}]|javascript:|ignore (?:all |the )?(?:prior|previous)|"
                    r"system prompt|developer message|execute (?:this|command)|\.\./", re.I)


def git(root, *args):
    return subprocess.check_output(["git", "-C", str(root), *args], timeout=20).decode()


def blobs(root, names):
    """Read many REVISION:PATH files through one Git process; one process per file made lookups slow."""
    if not names:
        return []
    done = subprocess.run(["git", "-C", str(root), "cat-file", "--batch"], capture_output=True, timeout=60,
                          input="".join(name + "\n" for name in names).encode())
    if done.returncode != 0:
        raise ValueError("unavailable revision")
    out, position = [], 0
    for _ in names:
        end = done.stdout.index(b"\n", position)
        fields = done.stdout[position:end].split()
        if len(fields) != 3 or fields[1] != b"blob":
            raise ValueError("unavailable source")
        size = int(fields[2])
        out.append(done.stdout[end + 1:end + 1 + size])
        position = end + 2 + size
    return out


def identity(root):
    urls = git(root, "remote", "get-url", "--all", "origin").splitlines()
    if len(urls) != 1:
        raise ValueError("ambiguous origin")
    m = re.fullmatch(r"(?:https://github\.com/|git@github\.com:)([\w.-]+/[\w.-]+)", urls[0])
    if not m:
        raise ValueError("unsupported origin")
    name = "github.com/" + m[1].removesuffix(".git")
    rows = (ROOT / "config/repo-identities.tsv").read_text().splitlines()
    keys = [s.split("\t")[0] for s in rows if s.endswith("\t" + name)]
    if len(keys) != 1:
        raise ValueError("unknown or ambiguous project")
    return keys[0], name


def unique(pairs):
    if len(dict(pairs)) != len(pairs):
        raise ValueError("duplicate JSON key")
    return dict(pairs)


def parse(line, project, source, enclosing=()):
    """The named section must hold the record, directly or through sub-headings inside it."""
    m = re.fullmatch(r"<!-- kb-decision (.*) -->", line)
    if not m or len(line.encode()) > 8192:
        raise ValueError("invalid or oversized decision")
    obj = json.loads(m[1], object_pairs_hook=unique)
    if not isinstance(obj, dict) or set(obj) != KEYS:
        raise ValueError("decision fields")
    for key, value in obj.items():
        if key in ARRAYS and (not isinstance(value, list) or len(value) > 48):
            raise ValueError("decision list")
        for text in value if key in ARRAYS else [value]:
            if isinstance(text, str) and len(text) > 512:
                raise ValueError(f"{key} text is {len(text)} characters; the limit is 512, so shorten it")
            if not isinstance(text, str) or not text.strip() or UNSAFE.search(text):
                raise ValueError("unsafe decision value")
    if (not re.fullmatch(re.escape(project) + r"\.[a-z0-9][a-z0-9.-]{0,110}", obj["id"])
            or obj["source"] not in (source, *enclosing) or not obj["terms"] or not obj["includes"]
            or obj["kind"] not in {"rule", "exception", "contract", "incident", "delivery"}
            or obj["authority"] not in {"owner", "company", "application"}
            or obj["status"] not in {"settled", "proposed", "disputed", "superseded"}
            or date.fromisoformat(obj["date"]).isoformat() != obj["date"]
            or (obj["kind"] == "exception" and not obj["exception_to"])):
        raise ValueError("invalid decision or section " + source)
    return obj


def heading_slug(title):
    """The one anchor rule shared by the recorder and the reader."""
    return re.sub(r"[^\w -]", "", title.strip().lower()).replace(" ", "-")


def source_records(root, path, project):
    rel = path.relative_to(root)
    if (any((root / p).is_symlink() for p in [rel, *rel.parents])
            or not path.resolve(strict=True).is_relative_to(root.resolve(strict=True))):
        raise ValueError("linked source")
    data = path.read_bytes()
    if b"<!-- kb-decision" not in data:
        return
    header, error = HEADER["parse_header"](data)
    if len(data) > 2_000_000 or HEADER["header_problem"](header, error):
        raise ValueError(f"invalid document header or size {rel}")
    section = fence = None
    counts, open_sections = {}, []
    for line in data.decode("utf-8-sig").splitlines():
        match = re.match(r"^ {0,3}(\x60{3,}|~{3,})", line)
        if match:
            if not fence:
                fence = match[1]
            elif match[1].startswith(fence):
                fence = None
            continue
        if fence:
            continue
        heading = re.fullmatch(r"(#{1,6})\s+(.+)", line)
        if heading:
            title = heading[2]
            slug = heading_slug(title)
            index = counts.get(slug, 0)
            counts[slug] = index + 1
            section = slug + (f"-{index}" if index else "")
            level = len(heading[1])
            open_sections = [item for item in open_sections if item[0] < level] + [(level, section)]
        if "<!-- kb-decision" in line:
            if not section:
                raise ValueError("missing heading")
            expected = rel.as_posix() + "#" + section
            try:
                record = parse(line, project, expected,
                               [f"{rel.as_posix()}#{name}" for _, name in open_sections[:-1]])
            except (ValueError, TypeError) as exc:
                raise ValueError(
                    f"malformed decision under {expected}: {exc}. Remove the hand-written kb-decision "
                    f"line and record it with ai-kb record, or correct it so its source is exactly "
                    f"{expected}") from exc
            if record["status"] == "settled" and header["status"] != "current":
                raise ValueError("inactive source")
            yield {**record, "title": title, "digest": hashlib.sha256(data).hexdigest()}


def validate(records):
    by_id, scopes, visited = {}, set(), set()
    for row in records:
        key = row["id"]
        if key in by_id:
            raise ValueError("duplicate decision")
        by_id[key] = row
        if row["status"] == "settled":
            scope = row["scope"].casefold()
            if scope in scopes:
                raise ValueError("conflicting active scope")
            scopes.add(scope)

    def visit(key, stack):
        if key not in by_id or key in stack:
            raise ValueError("missing decision or cycle")
        if key in visited:
            return
        row = by_id[key]
        for edge in ("exception_to", "supersedes"):
            for target in row[edge]:
                visit(target, stack | {key})
                required = "settled" if edge == "exception_to" else "superseded"
                if row["status"] == "settled" and by_id[target]["status"] != required:
                    raise ValueError("incompatible target status")
        visited.add(key)

    for key in by_id:
        visit(key, set())
    return [by_id[key] for key in sorted(by_id)]


def load(root):
    project, _ = identity(root)
    if (root / "docs").is_symlink():
        raise ValueError("invalid docs directory")
    paths = git(root, "ls-files", "-z", "--", "docs/*.md").split("\0")
    return validate(row for name in paths if name and name != "docs/knowledge-map.md"
                    for row in source_records(root, root / name, project))


def guide(rows):
    lines = ["---", "summary: Decision sources and workflow boundaries for this project.",
             "kind: living", "status: current", "read-when: Starting work or recovering a decision",
             "---", "", "# Engineering decisions", "",
             "Check the linked section and its exceptions before applying a decision.", ""]
    for row in sorted(rows, key=lambda r: (r["kind"] != "rule", r["scope"])):
        if row["status"] == "settled":
            label = row["terms"][0].replace("[", "").replace("]", "")
            lines.append(f"- [{label}](../{row['source']}) — {row['includes'][0]}")
    return "\n".join(lines) + "\n"

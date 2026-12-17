#!/usr/bin/env python3
"""Refuse a second-opinion brief that leaves the other model guessing.

The other model starts with zero knowledge of the calling session. A brief must
therefore carry six filled sections, each a Markdown heading followed by real
content: Background, Evidence, Material, Question (or Task), Constraints and
Required output. Evidence is the source problem's own proof (exact output, log
lines, data rows, reproduction steps, examples) behind the caller's decision.

Shared by bin/ai-second-opinion (new, one-shot ask, review, implement) and
bin/ai-deepseek-agent (send). Continuation turns are not checked here; they use
templates/delegation/debate-turn.md.

Usage: brief_check.py FILE|-   (exit 0 complete, 2 incomplete; problems on stderr)
"""
import re
import sys

TEMPLATE = "templates/delegation/second-opinion-brief.md"
MIN_CHARS = 20
SECTIONS = (
    ("Background", ("background",)),
    ("Evidence", ("evidence",)),
    ("Material", ("material",)),
    ("Question", ("question", "task")),
    ("Constraints", ("constraints",)),
    ("Required output", ("required output",)),
)
HEADING = re.compile(r"^(#{1,6})\s+(.+?)\s*#*\s*$")
PLACEHOLDER = re.compile(r"\[[^\]]*\]")


def _sections(text):
    """Map each heading's lowercase title to the body text under it."""
    found, title, body, in_fence = {}, None, [], False
    for line in text.splitlines():
        if line.lstrip().startswith(("```", "~~~")):
            in_fence = not in_fence
        m = None if in_fence else HEADING.match(line)
        if m:
            if title is not None:
                found.setdefault(title, "\n".join(body))
            title, body = m.group(2).strip().lower(), []
        elif title is not None:
            body.append(line)
    if title is not None:
        found.setdefault(title, "\n".join(body))
    return found


def problems(text):
    """Return a list of missing or empty required sections (empty = complete)."""
    found = _sections(text or "")
    out = []
    for label, names in SECTIONS:
        bodies = [b for t, b in found.items() if any(t.startswith(n) for n in names)]
        if not bodies:
            out.append(f"missing section: {label}")
            continue
        filled = max(len(re.sub(r"\s+", "", PLACEHOLDER.sub("", b))) for b in bodies)
        if filled < MIN_CHARS:
            out.append(f"section has no real content: {label}")
    return out


def message(issues):
    return ("brief is incomplete; the other model knows only what the brief says.\n  "
            + "\n  ".join(issues)
            + f"\nUse the headings in {TEMPLATE}. Evidence means the source problem's own "
              "proof behind your decision (exact output, log lines, data rows, examples), "
              "quoted, not summarized.")


def main(argv):
    if len(argv) != 1:
        print(__doc__, file=sys.stderr)
        return 2
    if argv[0] == "-":
        reconfigure = getattr(sys.stdin, "reconfigure", None)
        if reconfigure:
            reconfigure(encoding="utf-8-sig", errors="replace")
        text = sys.stdin.read()
    else:
        with open(argv[0], encoding="utf-8-sig", errors="replace") as fh:
            text = fh.read()
    issues = problems(text)
    if issues:
        print(message(issues), file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

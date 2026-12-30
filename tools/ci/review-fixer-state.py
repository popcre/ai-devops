#!/usr/bin/env python3
"""Cheap GitHub lifecycle checks for review-fixer; never invokes a model.

Commands: plan [ISSUE], prepare ISSUE FILE, check FILE [WORKTREE],
retire TARGET_BRANCH [FREED_FILE], retire-moved, metadata FILE,
invalid FILE REPORT, automerge PR, revive ISSUE, protected-list, protected WORKTREE BASE TREE,
rulings WORKTREE OUTDIR, hold WORKTREE BASE TREE RULINGS_DIR RECEIPT.
Workflow jobs serialize all commands for one repository/target branch,
except retire-moved, which verify.yml runs without the lock.

A finding whose source PR has merged is fixed forward (#2367): the fix is
made on the default branch, opened as its own PR and queued to merge. A
condition that clears by itself leaves the finding pending for the next
sweep; it is never handed to a person.
"""
from __future__ import annotations

import json
import hashlib
import os
from collections import Counter
from datetime import datetime, timedelta, timezone
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from urllib.parse import quote

MARKER = "review-fixer:v1"
INVALID = "review-fixer-invalid:v1"
DEFERRED = "fixer-deferred"
REDISPATCHED = "fixer-redispatched"
IDLE_LIMIT = timedelta(minutes=30)
FINDER_LABELS = frozenset({"review-finding", "ci-red"})
# Fix-forward findings share one target (the default branch) but each owns its
# branch, so they may run side by side. Chunk 0 also retires stale fix PRs.
FORWARD_CHUNKS = 3


# Read beside the running script (the trusted toolkit checkout), never from the
# working copy the agent edited (#3982).
PROTECTED_LIST = Path(__file__).resolve().parents[2] / "config/review-fixer-protected-paths.txt"


# Owner rulings (#4052). Code cites a ruling by its question or rule number, by
# the words "owner ruling", or by the owner's name with a date.
RULINGS = "docs/owner-rulings.md"
RULING_ID = re.compile(r"\b(?:Q\d{2,}|OPS-\d+)\b")
RULING_WORDS = re.compile(r"owner ruling|\bAlbert\b.{0,12}\b20\d\d-\d\d", re.I)
RULE_LINK = re.compile(
    r"https://github\.com/((?:popcre|u2giants)/[\w.-]+)/blob/main/(docs/business-rules/[\w./-]+\.md)")


class AdapterRefused(Exception):
    """The caller's trusted adapter would not let one fix PR be retired."""


def now():
    return datetime.now(timezone.utc)


def timestamp(value):
    if not isinstance(value, str) or not value.endswith("Z"):
        raise ValueError("fix PR timestamp is invalid")
    return datetime.fromisoformat(value[:-1] + "+00:00")


def protected_entries():
    try:
        lines = [line.strip() for line in PROTECTED_LIST.read_text(encoding="utf-8").splitlines()]
    except OSError as error:
        raise ValueError(f"the protected-path list cannot be read: {error}") from error
    entries = [line for line in lines if line and not line.startswith("#")]
    if not entries:
        raise ValueError("the protected-path list is empty")
    return entries


def protected_paths(paths):
    """The given paths the fixer may never change. Case is ignored because
    Windows and macOS checkouts treat both spellings as one file."""
    entries = [entry.casefold() for entry in protected_entries()]
    return sorted(path for path in paths if any(
        path.casefold().startswith(entry) if entry.endswith("/") else path.casefold() == entry
        for entry in entries))


def diff_paths(work, *commits):
    # --no-renames lists a rename as a deletion plus an addition, so moving a
    # file away counts as touching its old path. -z keeps unusual names exact.
    return set(filter(None, subprocess.check_output(
        ["git", "-C", work, "diff", "--no-renames", "--name-only", "-z", *commits, "--"],
        encoding="utf-8", errors="surrogateescape").split("\0")))


def git_text(work, *args, missing_ok=False):
    result = subprocess.run(["git", "-C", work, *args], capture_output=True)
    if result.returncode and not missing_ok:
        raise subprocess.CalledProcessError(result.returncode, result.args, result.stdout, result.stderr)
    return "" if result.returncode else result.stdout.decode("utf-8", "replace")


def save_rulings(work, out):
    """Save the default branch's owner rulings and the business rules they link
    to, for the agent to read. A repository without rulings saves nothing."""
    ref = "refs/remotes/origin/HEAD"
    if not git_text(work, "ls-tree", "--name-only", ref, "--", RULINGS):
        return
    text = git_text(work, "show", f"{ref}:{RULINGS}")
    Path(out, "owner-rulings.md").write_bytes(text.encode("utf-8"))
    for repo, path in sorted(set(RULE_LINK.findall(text))):
        try:
            rule = gh("api", "-H", "Accept: application/vnd.github.raw", f"repos/{repo}/contents/{path}?ref=main")
        except subprocess.CalledProcessError as error:
            if "HTTP 404" not in (error.stderr or ""):
                raise
            # A dead or closed link must not stop every other finding, and the
            # agent must know that a rule is missing.
            print(f"WARNING: {RULINGS} links to {repo} {path}, which cannot be read", file=sys.stderr)
            rule = ("This linked business rule could not be read. End with DECISION: RULING when a finding "
                    "asks for something the ruling that links here may decide.")
        Path(out, f"rule-{repo}-{path}".replace("/", "-")).write_bytes(rule.encode("utf-8"))


def ruling_files(work, base, tree, rulings):
    """The changed files that carry out a ruling: the file cites a ruling by
    number, the rulings name its path, or the changed lines cite a ruling."""
    saved = Path(rulings, "owner-rulings.md")
    text = saved.read_text(encoding="utf-8") if saved.is_file() else ""
    known, held = set(RULING_ID.findall(text)), {}
    for path in sorted(diff_paths(work, base, tree)):
        both = "\n".join(git_text(work, "show", f"{side}:{path}", missing_ok=True) for side in (base, tree))
        cited = sorted(known & set(RULING_ID.findall(both)))
        if cited:
            held[path] = "cites " + ", ".join(cited)
        elif path in text:
            held[path] = "named in " + RULINGS
        elif RULING_WORDS.search(git_text(work, "--literal-pathspecs", "diff", "--no-renames", "-U3", base, tree, "--", path)):
            held[path] = "an owner ruling is cited beside the changed lines"
    return held


# What a test file expects (#4248): a named test, a check, or a table of cases. Python,
# JavaScript/TypeScript and the shell suites' `check "name" 'test'` lines.
TEST_FILE = re.compile(r"(?:^|/)(?:tests?|__tests__|e2e)/|(?:^|/)test[-_][^/]*$|[-_.](?:test|spec)\.[^/]+$", re.I)
TEST_NAME = re.compile(r"""^\s*(?:(?:async\s+)?def\s+(test\w*)|(?:it|test|describe)(?:\.\w+)*\(\s*(["'`].+?["'`])\s*,|check\s+("[^"]+"))""")
TEST_CHECK = re.compile(r"^\s*(?:await\s+)?(?:assert\w*\b|self\.assert\w+\(|expect\(|(?:async\s+)?with\s+(?:pytest|self\.assert)\w*[.(]|check\s)|.*\|\|\s*fail\b")
TEST_CASES = re.compile(r"^\s*(?:@pytest\.mark\.parametrize\(|(?:it|test|describe)\.each\()")
TEST_OFF = re.compile(r"\bmark\.(?:skip|xfail)\b|\b(?:pytest|unittest)\.skip\b|\.skipTest\(|\b(?:it|test|describe)\.(?:skip|todo)\b|\bx(?:it|describe)\(")
COMMENT = re.compile(r"\s*(?:#|//)")


def squeezed(text):
    """Text without layout, so reformatted or re-indented code compares equal.
    Spaces inside a quoted string are part of what is expected and stay; a
    "# comment" after the code is not."""
    bare = re.sub(r"""("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|`(?:\\.|[^`\\\n])*`)|[ \t]+#(?:[ \t][^\n]*)?(?=\n|$)|\s+""", lambda found: found[1] or "", text)
    return re.sub(r",(?=[)\]}])", "", bare)


def expectations(text):
    """[(first line, last line, what the test expects, is it a case)] of one test file."""
    lines, found = text.split("\n"), []
    for start, line in enumerate(lines):
        name = TEST_NAME.match(line)
        if name:
            found.append((start, start, next(filter(None, name.groups())), False))
        cases = TEST_CASES.match(line)
        if not cases and not TEST_CHECK.match(line):
            continue
        end, depth = start, 0
        for end in range(start, min(start + 60, len(lines))):
            code = squeezed(lines[end])
            depth += sum(code.count(c) for c in "([{") - sum(code.count(c) for c in ")]}")
            if depth <= 0:
                break
        else:
            end = start  # brackets inside a string: judge the first line alone
        if cases:  # each row by itself, so that adding a row changes nothing
            found += [(n, n, lines[n].rstrip().rstrip(")]},"), True) for n in range(start, end + 1)
                      if re.search(r"\w", lines[n]) and not COMMENT.match(lines[n])]
        else:
            found.append((start, end, "\n".join(lines[start:end + 1]), False))
    return found


def source_test_lines(work, data, paths):
    """{test file in paths: the lines the source pull request wrote in it}."""
    if data.get("fix_forward") is True:
        since, until = data["merge_commit"] + "^1", data["merge_commit"]
    else:
        until = data["target_head"]
        since = git_text(work, "merge-base", "refs/remotes/origin/HEAD", until).strip()
    wrote, path = {}, None
    for line in git_text(work, "-c", "core.quotePath=false", "diff", "--no-ext-diff", "--no-renames", "-U0",
                         "--src-prefix=a/", "--dst-prefix=b/", since, until, "--").split("\n"):
        if line.startswith("+++ "):
            name = line[4:].rstrip("\t").strip('"')
            path = name[2:] if name[2:] in paths else None
        elif path and line.startswith("+") and line[1:].strip():
            wrote.setdefault(path, set()).add(squeezed(line[1:]))
    return wrote


def rewritten_tests(work, base, tree, data):
    """The test files where the fix takes back something the source pull request
    made its own tests expect. New tests, new cases, other set-up code and tests
    from anywhere else hold nothing."""
    changed = {path for path in diff_paths(work, base, tree) if TEST_FILE.search(path)}
    wrote = source_test_lines(work, data, changed) if changed else {}
    if not wrote:
        return {}
    texts = [[git_text(work, "show", f"{side}:{path}", missing_ok=True)
              for path in sorted(changed)] for side in (base, tree)]
    # Counted over all changed test files, so a test that only moved is still
    # there, and one of two equal checks cannot go unnoticed.
    was, now_is = [Counter(squeezed(item[2]) for text in side for item in expectations(text)) for side in texts]
    after = squeezed("\n".join(line for text in texts[1] for line in text.split("\n") if not COMMENT.match(line)))

    def kept(text, case):
        if now_is[text] >= was[text]:
            return True
        # A one-line table of cases that only grew still starts with the old one.
        return case and re.search(re.escape(text) + r"(?!\w)", after) is not None

    held = {}
    for path, lines in sorted(wrote.items()):
        before = git_text(work, "show", f"{base}:{path}", missing_ok=True)
        rows = [squeezed(line) for line in before.split("\n")]
        gone = [text for start, end, text, case in expectations(before)
                if not kept(squeezed(text), case) and lines & set(rows[start:end + 1])]
        if len(TEST_OFF.findall(git_text(work, "show", f"{tree}:{path}", missing_ok=True))) > len(TEST_OFF.findall(before)):
            held[path] = "switches off a test in a file the source pull request wrote tests in"
        if gone:
            held[path] = (f"changes or removes {len(gone)} thing(s) the source pull request's own tests expect, first "
                          + json.dumps(" ".join(gone[0].split())[:160], ensure_ascii=False))
    return held


def gh(*args):
    wrapper = Path(__file__).resolve().parents[2] / "bin/ai-gh"
    environment = os.environ.copy()
    environment["AI_GH_CALLER"] = "review-fixer"
    # Resolve bash through PATH: on Windows a bare "bash" makes CreateProcess
    # search System32 first and launch WSL bash, which loses Git Bash's PATH.
    bash = shutil.which("bash") or "bash"
    result = subprocess.run([bash, str(wrapper), *map(str, args)], text=True,
                            capture_output=True, env=environment)
    if result.returncode:
        raise subprocess.CalledProcessError(result.returncode, result.args, result.stdout, result.stderr)
    return result.stdout.strip()


def gh_user(*args):
    """Run gh as the runner's own login. The workflow token cannot merge
    (contents: read) and a merge it performed would start no workflows."""
    wrapper = Path(__file__).resolve().parents[2] / "bin/ai-gh"
    environment = {k: v for k, v in os.environ.items() if k not in {"GH_TOKEN", "GITHUB_TOKEN"}}
    environment["AI_GH_CALLER"] = "review-fixer"
    bash = shutil.which("bash") or "bash"
    result = subprocess.run([bash, str(wrapper), *map(str, args)], text=True,
                            capture_output=True, env=environment)
    if result.returncode:
        raise subprocess.CalledProcessError(result.returncode, result.args, result.stdout, result.stderr)
    return result.stdout.strip()


def api(endpoint):
    return json.loads(gh("api", endpoint))


def paged(endpoint):
    pages = json.loads(gh("api", "--paginate", "--slurp", endpoint))
    return [item for page in pages for item in page]


def repository():
    repo = os.environ["GITHUB_REPOSITORY"]
    if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repo):
        raise ValueError("invalid repository")
    return repo


def labels(issue):
    return {x["name"] for x in issue.get("labels", [])}


def inventory_path(path):
    if (not isinstance(path, str) or not path or "\0" in path or path.startswith("/")
            or any(part in {"", ".", ".."} for part in path.split("/"))):
        raise ValueError("collision inventory path is invalid")
    return path


def marker(body, kind=MARKER):
    match = re.search(r"<!-- " + re.escape(kind) + r" (.*?) -->", body or "")
    return json.loads(match[1]) if match else None


def encoded_marker(data, kind=MARKER):
    # Keep arbitrary report text from terminating the HTML comment.
    return "<!-- " + kind + " " + json.dumps(data, ensure_ascii=True).replace("<", "\\u003c").replace(">", "\\u003e") + " -->"


def validate(data, repo, pr=None):
    if not isinstance(data, dict) or data.get("repository") != repo:
        raise ValueError("receipt repository mismatch")
    if "fix_forward" in data and data["fix_forward"] is not True:
        raise ValueError("receipt fix-forward mode is invalid")
    if any(type(data.get(key)) is not int or data[key] < 1 for key in ("issue", "source_pr")):
        raise ValueError("receipt issue/source PR is invalid")
    if any(not re.fullmatch(r"[0-9a-f]{40}", data.get(key, "")) for key in ("reviewed_head", "target_head")):
        raise ValueError("receipt commit is invalid")
    if pr and data.get("fix_forward") is not True and data["target_head"] != data["reviewed_head"]:
        raise ValueError("receipt target commit differs from reviewed commit")
    if not isinstance(data.get("target_branch"), str) or not re.fullmatch(r"[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?(?:\[bot\])?", data.get("owner", "")):
        raise ValueError("receipt target/owner is invalid")
    branch = data["target_branch"]
    if (not branch or branch.startswith("-") or branch == "@"
            or re.search(r"[\x00-\x20\x7f~^:?*\[\\]", branch)
            or ".." in branch or "@{" in branch or branch.endswith(".")
            or any(not part or part.startswith(".") or part.endswith(".lock") for part in branch.split("/"))):
        raise ValueError("receipt target branch is invalid")
    if pr and (data["target_branch"] != pr["base"]["ref"] or pr["head"]["ref"] != f"review-fix/{data['issue']}"):
        raise ValueError("receipt does not belong to this fix PR")


class State:
    def __init__(self):
        self.repo = repository()
        self.prefix = "repos/" + self.repo
        self.sig = os.environ.get("AI_GH_SIGNATURE", "Posted by review-fixer")

    def source(self, issue):
        body = issue.get("body") or ""
        pr = re.search(r"^PR:\s*https://github\.com/" + re.escape(self.repo) + r"/pull/(\d+)\s*$", body, re.M)
        head = re.search(r"^Head SHA:\s*`?([0-9a-f]{40})`?\s*$", body, re.M)
        if not pr or not head:
            raise ValueError("finding lacks a same-repository source PR and reviewed Head SHA")
        current = api(f"{self.prefix}/pulls/{pr[1]}")
        target = current["head"]["ref"]
        data = {"issue": issue["number"], "source_pr": int(pr[1]),
                "repository": self.repo,
                "reviewed_head": head[1], "target_branch": target,
                "target_head": current["head"]["sha"],
                "owner": current["user"]["login"]}
        if current.get("merged") is True:
            # Fix forward: the reviewed branch is gone, so the fix targets the
            # branch the source merged into. target_head is the merge commit,
            # the last point where that branch is known to hold the source.
            merge, default = current.get("merge_commit_sha"), current.get("base", {}).get("ref")
            data.update(fix_forward=True, merge_commit=merge, default_branch=default,
                        target_branch=default, target_head=merge)
        return data, current

    def issue(self, number):
        return api(f"{self.prefix}/issues/{number}")

    def pulls(self, base=None):
        # Cleanup already knows its target branch. Ask GitHub for that branch
        # rather than paging through every unrelated open PR on each event.
        endpoint = f"{self.prefix}/pulls?state=open&per_page=100"
        if base is not None:
            endpoint += "&base=" + quote(base, safe="")
        return paged(endpoint)

    def candidate_files(self, candidates):
        """Read the same collision candidates in bounded GraphQL batches.

        Complete small connections need one request per <=50 candidates. Only
        a genuinely paginated connection uses its existing complete REST path.
        Unknown/partial responses never count as an empty collision inventory.
        """
        numbers = [pr.get("number") for pr in candidates]
        if any(type(number) is not int or not 0 < number <= 2147483647 for number in numbers) or len(set(numbers)) != len(numbers):
            raise ValueError("collision candidate PR numbers are invalid")
        owner, name = self.repo.split("/", 1)
        result = {}
        for offset in range(0, len(numbers), 50):
            chunk = numbers[offset:offset + 50]
            fields = " ".join(
                f"p_{number}: pullRequest(number: {number}) {{ number files(first: 100) {{ totalCount nodes {{ path }} pageInfo {{ hasNextPage }} }} }}"
                for number in chunk)
            query = "query($owner:String!,$name:String!){repository(owner:$owner,name:$name){nameWithOwner " + fields + "}}"
            with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", suffix=".json", delete=False) as request:
                json.dump({"query": query, "variables": {"owner": owner, "name": name}}, request)
            try:
                response = json.loads(gh("api", "graphql", "--input", request.name))
            finally:
                Path(request.name).unlink()
            if not isinstance(response, dict) or ("errors" in response and response["errors"] != []):
                raise ValueError("collision file query returned errors or invalid data")
            data = response.get("data")
            repo = data.get("repository") if isinstance(data, dict) else None
            if not isinstance(repo, dict) or repo.get("nameWithOwner") != self.repo:
                raise ValueError("collision file query repository is missing or mismatched")
            for number in chunk:
                pr = repo.get(f"p_{number}")
                if not isinstance(pr, dict) or type(pr.get("number")) is not int or pr["number"] != number:
                    raise ValueError("collision file query PR is missing or mismatched")
                files = pr.get("files")
                if not isinstance(files, dict) or type(files.get("totalCount")) is not int or files["totalCount"] < 0:
                    raise ValueError("collision file query count is invalid")
                nodes, page = files.get("nodes"), files.get("pageInfo")
                if not isinstance(nodes, list) or not isinstance(page, dict) or type(page.get("hasNextPage")) is not bool:
                    raise ValueError("collision file query nodes/page metadata are invalid")
                paths = []
                for node in nodes:
                    path = node.get("path") if isinstance(node, dict) else None
                    paths.append(inventory_path(path))
                count, more = files["totalCount"], page["hasNextPage"]
                if len(paths) != min(count, 100) or len(set(paths)) != len(paths) or more != (count > len(paths)):
                    raise ValueError("collision file query is incomplete or inconsistent")
                if more:
                    rows = paged(f"{self.prefix}/pulls/{number}/files?per_page=100")
                    if not isinstance(rows, list):
                        raise ValueError("collision fallback inventory is invalid")
                    paths = []
                    for row in rows:
                        path = row.get("filename") if isinstance(row, dict) else None
                        paths.append(inventory_path(path))
                    if len(paths) != count or len(set(paths)) != len(paths):
                        raise ValueError("collision fallback inventory is incomplete or changed")
                result[number] = set(paths)
        return result

    def assign(self, data):
        try:
            gh("issue", "edit", data["issue"], "--repo", self.repo, "--add-assignee", data["owner"])
        except subprocess.CalledProcessError:
            # Bot/source authors need not be assignable. The durable comment
            # still names the owner; an assignment failure must not strand a PR.
            print(f"WARNING: could not assign deferred finding to @{data['owner']}; owner remains named in its comment", file=sys.stderr)

    def defer(self, data, reason):
        self.assign(data)
        gh("label", "create", DEFERRED, "--repo", self.repo, "--color", "FBCA04", "--force")
        gh("issue", "comment", data["issue"], "--repo", self.repo, "--body",
           f"Automatic fix deferred to @{data['owner']}: {reason}. Finding remains unresolved; the owner's normal checks must verify it.\n\n{self.sig}")
        gh("issue", "edit", data["issue"], "--repo", self.repo, "--add-label", DEFERRED)
        print("DEFERRED: " + reason)

    def current(self, data):
        validate(data, self.repo)
        pr = api(f"{self.prefix}/pulls/{data['source_pr']}")
        head = pr.get("head") or {}
        if (head.get("repo") or {}).get("full_name") != self.repo:
            return "source branch is not in this repository"
        if pr["user"]["login"] != data["owner"]:
            raise ValueError("receipt owner does not match source PR")
        if data.get("fix_forward") is True:
            # Commits pushed after the review merged with the rest; the agent
            # judges the finding against the default branch as it stands now,
            # so neither a moved source head nor a moving target stops it.
            if (pr["state"] != "closed" or pr.get("merged") is not True
                    or not re.fullmatch(r"[0-9a-f]{40}", str(data.get("merge_commit", "")))
                    or pr.get("merge_commit_sha") != data["merge_commit"]
                    or data["target_head"] != data["merge_commit"]):
                return "merged source identity changed"
            repository = api(self.prefix)
            default = repository.get("default_branch")
            if (repository.get("full_name") != self.repo or not default
                    or default != data.get("default_branch") or default != data["target_branch"]
                    or pr.get("base", {}).get("ref") != default):
                return "merged source is not in the current default branch"
            comparison = api(f"{self.prefix}/compare/{data['merge_commit']}...{quote(default, safe='')}")
            if (comparison.get("base_commit", {}).get("sha") != data["merge_commit"]
                    or comparison.get("merge_base_commit", {}).get("sha") != data["merge_commit"]
                    or comparison.get("status") not in {"ahead", "identical"}):
                return "merged source is not an ancestor of the default branch"
            return None
        if head.get("ref") != data["target_branch"] or head.get("sha") != data["reviewed_head"]:
            return "source moved to " + head.get("sha", "unknown")
        if pr["state"] != "open":
            return "source PR is closed"
        try:
            ref = api(f"{self.prefix}/git/ref/heads/{quote(data['target_branch'], safe='')}")
        except subprocess.CalledProcessError as error:
            if "HTTP 404" in (error.stderr or ""):
                return "target branch is deleted"
            raise
        if ref["object"]["sha"] != data["target_head"]:
            return "target moved to " + ref["object"]["sha"]
        return None

    def check(self, data, work=None):
        issue = self.issue(data["issue"])
        if issue["state"] != "open" or not (labels(issue) & FINDER_LABELS) or labels(issue) & {DEFERRED, "fixer-done", "fixer-failed"}:
            print("SKIPPED: finding already handled")
            return False
        reason = self.current(data)
        if reason:
            self.defer(data, reason)
            return False
        if data.get("fix_forward") is True:
            # Every fix-forward finding has its own branch and PR on the shared
            # default branch; the merge queue settles overlap between them. Two
            # conditions clear by themselves, so they leave the finding pending
            # for the next sweep instead of parking it on a person.
            for pr in self.pulls(base=data["target_branch"]):
                if pr["head"]["ref"] == f"review-fix/{data['issue']}":
                    print("SKIPPED: fix PR already exists")
                    return False
            closing = self.closing_prs(data["issue"])
            if closing:
                print(f"SKIPPED: open PR #{closing[0]} already closes this finding; left pending")
                return False
            return self.trusted_object_check(data, work) if work else True
        pulls = self.pulls()
        for pr in pulls:
            if pr["base"]["ref"] == data["target_branch"] and pr["head"]["ref"].startswith("review-fix/"):
                if pr["head"]["ref"] == f"review-fix/{data['issue']}":
                    print("SKIPPED: fix PR already exists")
                else:
                    self.defer(data, f"existing automatic fix PR #{pr['number']} owns this target")
                return False
        if work:
            changed = self.changed_paths(data, work)
            if not self.trusted_object_check(data, work, changed):
                return False
            source_base = api(f"{self.prefix}/pulls/{data['source_pr']}")["base"]["ref"]
            candidates = [pr for pr in pulls if pr["number"] != data["source_pr"]
                          and not pr["head"]["ref"].startswith("review-fix/")
                          and pr["base"]["ref"] in {data["target_branch"], source_base}]
            inventories = self.candidate_files(candidates)
            for pr in candidates:
                if changed & inventories[pr["number"]]:
                    self.defer(data, f"overlapping owner work in PR #{pr['number']}")
                    return False
        return True

    def changed_paths(self, data, work):
        # Fix forward compares with the commit the clone started from: the
        # default branch moves on while the agent works, and HEAD moves once
        # the fix is committed, which would hide the fix from the post-push
        # check. The clone's own origin/<default> ref never moves (only the
        # fix branch is ever fetched), so it stays the starting commit.
        base = (f"refs/remotes/origin/{data['target_branch']}"
                if data.get("fix_forward") is True else data["target_head"])
        return diff_paths(work, base)


    def trusted_object_check(self, data, work, changed=None):
        """Run the caller's default-branch adapter (shared-db: database object
        claims). True when clear; a named collision defers to its owner."""
        trusted = os.environ.get("REVIEW_FIXER_TRUSTED_ROOT")
        adapter = Path(trusted) / "scripts/review-fixer-lifecycle.mjs" if trusted else None
        if not (adapter and adapter.is_file()):
            return True
        if changed is None:
            changed = self.changed_paths(data, work)
        # This is same-repository DEFAULT-branch code, never PR-head
        # code. Preserve GitHub auth/HOME: its existing ownership
        # checks require authenticated reads, not a tokenless sandbox.
        with tempfile.NamedTemporaryFile(mode="w", suffix=".json", delete=False) as paths:
            json.dump(sorted(changed), paths)
        try:
            result = subprocess.run(["node", str(adapter), "check", "--source-pr", str(data["source_pr"]),
                                     "--issue", str(data["issue"]), "--paths-file", paths.name,
                                     "--worktree", work], capture_output=True, text=True, cwd=trusted)
        finally:
            Path(paths.name).unlink()
        if result.returncode == 3:
            self.defer(data, result.stdout.strip() or result.stderr.strip() or "object ownership collision")
            return False
        if result.returncode:
            raise ValueError("trusted object check failed: " + result.stdout + result.stderr)
        return True

    def graphql(self, query):
        owner, name = self.repo.split("/", 1)
        with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", suffix=".json", delete=False) as request:
            json.dump({"query": query, "variables": {"owner": owner, "name": name}}, request)
        try:
            response = json.loads(gh("api", "graphql", "--input", request.name))
        finally:
            Path(request.name).unlink()
        repo = (response.get("data") or {}).get("repository") if isinstance(response, dict) else None
        if not isinstance(repo, dict) or response.get("errors"):
            raise ValueError("GraphQL read returned errors or no repository")
        return repo

    def closing_prs(self, issue):
        """Open PRs, other than this finding's own fix PR, that close it when
        they merge. Unreadable means none: the cost is one duplicate attempt,
        which the closed finding then retires."""
        try:
            repo = self.graphql(
                "query($owner:String!,$name:String!){repository(owner:$owner,name:$name){"
                f"issue(number:{int(issue)}){{closedByPullRequestsReferences(first:20,includeClosedPrs:false)"
                "{nodes{number state headRefName}}}}}")
            nodes = repo["issue"]["closedByPullRequestsReferences"]["nodes"]
            return [n["number"] for n in nodes
                    if n.get("state") == "OPEN" and n.get("headRefName") != f"review-fix/{int(issue)}"]
        except (ValueError, KeyError, TypeError, subprocess.CalledProcessError) as error:
            print(f"WARNING: could not read PRs closing #{issue} ({error}); continuing", file=sys.stderr)
            return []

    def forward_pr_state(self, number):
        """(conflicting, queued_or_auto, in_queue) for a fix-forward PR, or
        None when unreadable (never guess a PR stale)."""
        try:
            repo = self.graphql(
                "query($owner:String!,$name:String!){repository(owner:$owner,name:$name){"
                f"pullRequest(number:{int(number)}){{mergeable isInMergeQueue autoMergeRequest{{enabledAt}}}}}}}}")
            pr = repo["pullRequest"]
            return (pr["mergeable"] == "CONFLICTING",
                    bool(pr["isInMergeQueue"] or pr["autoMergeRequest"]), bool(pr["isInMergeQueue"]))
        except (ValueError, KeyError, TypeError, subprocess.CalledProcessError) as error:
            print(f"WARNING: could not read fix PR #{number} state ({error}); left as is", file=sys.stderr)
            return None

    def automerge(self, number):
        """Queue a fix-forward PR to merge once its required checks pass. A
        repository with a merge queue takes no strategy; others need one."""
        for extra in ((), ("--squash",)):
            try:
                gh_user("pr", "merge", number, "--repo", self.repo, "--auto", *extra)
                print(f"QUEUED: fix PR #{number} merges when its required checks pass")
                return True
            except subprocess.CalledProcessError as error:
                last = (error.stderr or "").strip().splitlines()[-1:] or ["no detail"]
        print(f"WARNING: could not queue fix PR #{number} to merge: {last[0]}", file=sys.stderr)
        return False

    def close_fix_pr(self, pr, issue, comment):
        trusted = os.environ.get("REVIEW_FIXER_TRUSTED_ROOT")
        adapter = Path(trusted) / "scripts/review-fixer-lifecycle.mjs" if trusted else None
        if adapter and adapter.is_file():
            # Same trusted default-branch adapter; preserve its GitHub auth.
            result = subprocess.run(["node", str(adapter), "retire", "--fix-pr", str(pr["number"]),
                                     "--issue", str(issue)], capture_output=True, text=True, cwd=trusted)
            if result.returncode:
                lines = (result.stderr + result.stdout).strip().splitlines()
                raise AdapterRefused(lines[-1] if lines else f"adapter exit {result.returncode}")
        gh("pr", "close", pr["number"], "--repo", self.repo, "--comment", comment + f"\n\n{self.sig}")

    def fix_pr_stale(self, pr, data=None, held=False):
        """Return why a current fix PR can no longer land, or None if it may.

        A conflicted PR cannot merge as-is. An idle PR has seen no activity for
        over 30 minutes. Both are retired and the finding is re-dispatched once.
        A fix-forward PR waiting in the merge queue is landing, not idle; one
        that is neither queued nor set to merge is queued here. A fix held for
        an owner ruling, or because it changes what the source pull request's
        own tests expect, waits for a session: never queued here, never idle.
        """
        detail = api(f"{self.prefix}/pulls/{pr['number']}")
        if detail.get("mergeable") is False:
            return "fix PR conflicts with its base"
        if data and data.get("fix_forward") is True:
            if held:
                return None
            state = self.forward_pr_state(pr["number"])
            if state is None:
                return None
            conflicting, queued, in_queue = state
            if conflicting:
                return "fix PR conflicts with its base"
            if in_queue:
                return None
            # Queue first: an unqueued PR is waiting on us, not idle.
            if not queued and self.automerge(pr["number"]):
                return None
        updated = detail.get("updated_at")
        try:
            last_activity = timestamp(updated)
        except ValueError as error:
            print(f"WARNING: skipping idle check for PR #{pr['number']}: {error}", file=sys.stderr)
            return None
        if now() - last_activity >= IDLE_LIMIT:
            return "fix PR idle since " + updated
        return None

    def revivable(self, issue):
        """A finding parked on its owner while its source PR was open gets one
        fix-forward attempt once that source has merged."""
        names = labels(issue)
        if (issue["state"] != "open" or not (names & FINDER_LABELS) or DEFERRED not in names
                or names & {REDISPATCHED, "fixer-failed"}):
            return None
        try:
            data, _ = self.source(issue)
        except ValueError:
            return None
        return data if data.get("fix_forward") is True else None

    def revive(self, number):
        issue = self.issue(number)
        data = self.revivable(issue)
        if not data:
            return False
        names = labels(issue)
        for outcome in ("fixer-done", DEFERRED):
            if outcome not in names:
                continue  # removing a label the repo lacks fails and strands the finding
            gh("issue", "edit", number, "--repo", self.repo, "--remove-label", outcome)
        gh("label", "create", REDISPATCHED, "--repo", self.repo, "--color", "FBCA04", "--force")
        gh("issue", "edit", number, "--repo", self.repo, "--add-label", REDISPATCHED)
        gh("issue", "comment", number, "--repo", self.repo, "--body",
           f"Source PR #{data['source_pr']} has merged. Re-dispatching one fix-forward attempt on "
           f"`{data['target_branch']}`; the fix lands as its own PR.\n\n{self.sig}")
        print(f"REVIVED: finding #{number} for one fix-forward attempt")
        return True

    def redispatch(self, data, pr, stale):
        # One fresh attempt on the same review-fix/<issue> branch: the sweep
        # re-runs the fixer once the outcome labels are gone. The retired tip
        # stays reachable through the closed fix PR.
        for outcome in ("fixer-done", "fixer-failed"):
            gh("issue", "edit", data["issue"], "--repo", self.repo, "--remove-label", outcome)
        gh("label", "create", REDISPATCHED, "--repo", self.repo, "--color", "FBCA04", "--force")
        gh("issue", "edit", data["issue"], "--repo", self.repo, "--add-label", REDISPATCHED)
        gh("issue", "comment", data["issue"], "--repo", self.repo, "--body",
           f"Automatic fix PR #{pr['number']} retired: {stale}. Re-dispatching one fresh fix attempt. "
           f"If that one goes stale too the finding is deferred to @{data['owner']}.\n\n{self.sig}")
        self.close_fix_pr(pr, data["issue"],
                          f"Stale automatic fix: {stale}. Retired for one re-dispatch; the branch is kept for recovery. "
                          f"Finding https://github.com/{self.repo}/issues/{data['issue']} is re-dispatched.")
        print(f"REDISPATCHED: PR #{pr['number']} -> finding #{data['issue']}")

    def retire_moved(self):
        """Retire every fix whose still open source changed, even when the fix
        already waits in a merge queue. Runs inside verify.yml (#3384), so it
        needs no workflow run of its own. It never re-dispatches or queues
        anything, and leaves merged sources alone: those need the per-target
        lock of review-fixer.yml."""
        self.retire(None, moved_only=True)

    def retire(self, target, moved_only=False):
        """Returns the findings freed for a fix-forward attempt."""
        # One fix PR that cannot be retired (for example, the caller's claim
        # check refuses it) must not stop the sweep: before #2367 that left
        # every pending finding in the job untouched.
        stuck, freed = [], []
        for pr in self.pulls(base=target):
            try:
                number = self.retire_one(pr, pr["base"]["ref"] if target is None else target, moved_only)
                if number:
                    freed.append(number)
            except AdapterRefused as error:
                print(f"WARNING: fix PR #{pr['number']} could not be retired: {error}", file=sys.stderr)
                stuck.append(pr["number"])
        if stuck:
            print("NOT RETIRED: " + ", ".join(f"#{n}" for n in stuck))
        return freed

    def retire_one(self, pr, target, moved_only=False):
        if True:
            if pr["base"]["ref"] != target or not pr["head"]["ref"].startswith("review-fix/"):
                return
            if (pr["head"].get("repo") or {}).get("full_name") != self.repo:
                print(f"WARNING: PR #{pr['number']} is not a same-repository fixer; skipped", file=sys.stderr)
                return
            try:
                data = marker(pr.get("body"))
                if not data:
                    body = pr.get("body") or ""
                    number = re.fullmatch(r"review-fix/([1-9][0-9]*)", pr["head"]["ref"])
                    generated = re.search(r"^Posted by review-fixer workflow run [0-9]+\s*$", body, re.M)
                    if not number or not generated or not re.search(r"^Closes #" + number[1] + r"\s*$", body, re.M):
                        raise ValueError("no trusted retirement receipt")
                    finding = self.issue(int(number[1]))
                    data, _ = self.source(finding)
                    if data.get("fix_forward") is not True:
                        data["target_head"] = data["reviewed_head"]
                    retargeted = False
                else:
                    # GitHub moves a fix PR onto the source's base when the
                    # merged source branch is deleted. Its receipt still names
                    # the old branch; the live finding decides what it is now.
                    retargeted = (isinstance(data, dict) and data.get("fix_forward") is not True
                                  and pr["base"]["ref"] != data.get("target_branch"))
                    validate(data, self.repo, None if retargeted else pr)
                    if pr["head"]["ref"] != f"review-fix/{data['issue']}":
                        raise ValueError("receipt does not belong to this fix PR")
                    finding = self.issue(data["issue"])
                if not (labels(finding) & FINDER_LABELS):
                    raise ValueError("associated issue is not a review finding")
                actual, source = self.source(finding)
                if (source["head"].get("repo") or {}).get("full_name") != self.repo:
                    raise ValueError("finding source is not in the same repository")
                # Repositories with delete_branch_on_merge disabled keep the
                # merged source branch, so GitHub does not retarget the fix PR
                # onto the default branch. Accept the original branch receipt
                # so retirement closes the dead-branch PR and defers the
                # finding for fix-forward revival on the default branch.
                merged_source_branch = (not retargeted and data.get("fix_forward") is not True
                                        and actual.get("fix_forward") is True
                                        and data.get("target_branch") == source["head"].get("ref"))
                held = data.get("ruling_hold") is True  # kept when a retarget replaces the receipt
                bound = ("issue", "source_pr", "reviewed_head", "owner") + (() if (retargeted or merged_source_branch) else ("target_branch",))
                if any(data.get(key) != actual.get(key) for key in bound):
                    raise ValueError("receipt does not match the actual finding source")
                if retargeted:
                    if actual.get("fix_forward") is not True or actual["target_branch"] != pr["base"]["ref"]:
                        raise ValueError("retargeted fix PR does not sit on its merged source's base")
                    data = actual
                validate(data, self.repo, pr)
            except (ValueError, TypeError) as error:
                print(f"WARNING: PR #{pr['number']} retirement skipped: {error}", file=sys.stderr)
                return
            if finding["state"] == "closed":
                self.close_fix_pr(pr, data["issue"],
                                  f"Automatic fix retired: finding #{data['issue']} is closed. The branch is kept for recovery.")
                print(f"RETIRED: PR #{pr['number']} (finding closed)")
                return
            # A merged source cannot change any more, and only its finding can be
            # restarted: the locked sweep alone handles it (#4076).
            if moved_only and actual.get("fix_forward") is True:
                return
            reason = self.current(data)
            if reason:
                self.defer(data, reason)
                self.close_fix_pr(pr, data["issue"],
                                  f"Stale automatic fix: {reason}. Finding https://github.com/{self.repo}/issues/{data['issue']} remains with @{data['owner']}.")
                print(f"RETIRED: PR #{pr['number']}")
                return data["issue"] if actual.get("fix_forward") is True else None
            if moved_only:
                return
            stale = self.fix_pr_stale(pr, data, held)
            if not stale:
                return
            if DEFERRED in labels(finding):
                self.close_fix_pr(pr, data["issue"],
                                  f"Stale automatic fix: {stale}. Finding #{data['issue']} remains deferred.")
                return
            if REDISPATCHED in labels(finding):
                self.defer(data, f"{stale}, after its one re-dispatch")
                self.close_fix_pr(pr, data["issue"],
                                  f"Stale automatic fix: {stale}, after its one re-dispatch. Finding https://github.com/{self.repo}/issues/{data['issue']} remains with @{data['owner']}.")
                print(f"RETIRED: PR #{pr['number']} (re-dispatch spent)")
                return
            self.redispatch(data, pr, stale)

    def plan(self, number=None):
        groups = {}
        event = os.environ.get("GITHUB_EVENT_NAME", "workflow_dispatch")
        cleanup = event in {"pull_request", "pull_request_target"}
        target = None
        if cleanup:
            event_path = os.environ.get("GITHUB_EVENT_PATH")
            if not event_path:
                raise ValueError("cleanup event has no GITHUB_EVENT_PATH")
            payload = json.loads(Path(event_path).read_text(encoding="utf-8"))
            if not isinstance(payload, dict):
                raise ValueError("cleanup event payload is not an object")
            pr = payload.get("pull_request")
            if not isinstance(pr, dict) or not isinstance(pr.get("head"), dict):
                raise ValueError("pull request event has no head")
            head = pr["head"]
            if "repo" not in head:
                raise ValueError("pull request event has no head repository")
            head_repo = head.get("repo")
            if head_repo is None:  # Deleted fork repository; no same-repo target.
                return {"include": []}
            if not isinstance(head_repo, dict) or not isinstance(head_repo.get("full_name"), str):
                raise ValueError("pull request event has no head repository identity")
            if head_repo["full_name"] != self.repo:
                return {"include": []}
            target = head.get("ref")
            if not isinstance(target, str) or not target or target.startswith("refs/"):
                raise ValueError("cleanup event has no valid branch name")
            if target.startswith("review-fix/"):
                return {"include": []}
        elif event not in {"schedule", "workflow_dispatch", "issues"}:
            raise ValueError("unsupported fixer event: " + event)
        elif event == "issues" and not number:
            raise ValueError("issue event has no issue number")

        issues = []
        if not cleanup and number:
            issue = self.issue(number)
            try:
                data, _ = self.source(issue)
            except ValueError:
                # Not a finding (or body was edited): no fix PRs to retire
                # for this issue. The next schedule sweep handles leftovers.
                return {"include": []}
            target = data["target_branch"]
            issues = [issue]
        for pr in self.pulls(base=target):
            if pr["head"]["ref"].startswith("review-fix/") and (target is None or pr["base"]["ref"] == target):
                groups.setdefault(pr["base"]["ref"], [])
        if not cleanup and not number:
            issues = paged(f"{self.prefix}/issues?state=open&labels=review-finding&per_page=100")
            issues += paged(f"{self.prefix}/issues?state=open&labels=ci-red&per_page=100")
            seen = set()
            issues = [i for i in issues if not (i["number"] in seen or seen.add(i["number"]))]
        forward = set()
        for issue in sorted(issues, key=lambda i: i["number"]):
            if issue["state"] != "open" or not (labels(issue) & FINDER_LABELS):
                continue
            if labels(issue) & {DEFERRED, "fixer-done", "fixer-failed"}:
                data = self.revivable(issue)
                if not data:
                    continue
            else:
                try:
                    data, _ = self.source(issue)
                except ValueError:
                    continue
            groups.setdefault(data["target_branch"], []).append(issue["number"])
            if data.get("fix_forward") is True:
                forward.add(data["target_branch"])
        include = []
        for target, nums in sorted(groups.items()):
            # Oldest first. Only fix-forward work is split: a source branch has
            # one publisher, while each fix-forward finding owns its branch.
            chunks = [nums[i::FORWARD_CHUNKS] for i in range(FORWARD_CHUNKS)] if target in forward else [nums]
            for index, chunk in enumerate(chunks):
                if index and not chunk:
                    continue
                name = target if index == 0 else f"{target}#{index}"
                include.append({"target": target, "key": hashlib.sha256(name.encode()).hexdigest(),
                                "issues": chunk, "retire": index == 0})
        return {"include": include}


def main():
    command, *args = sys.argv[1:]
    # The two list commands need no GitHub state.
    if command == "protected-list":
        print("\n".join(protected_entries()))
        return 0
    if command == "protected":
        work, base, tree = args
        blocked = protected_paths(diff_paths(work, base, tree))
        # JSON keeps names with spaces, line breaks or other alphabets on one safe line.
        print("\n".join(json.dumps(path) for path in blocked), end="")
        return 0
    if command == "rulings":
        save_rulings(*args)
        return 0
    if command == "hold":
        work, base, tree, rulings, receipt = args
        data = json.loads(Path(receipt).read_text(encoding="utf-8"))
        held = ruling_files(work, base, tree, rulings)
        for path, why in rewritten_tests(work, base, tree, data).items():
            held[path] = f"{held[path]}; {why}" if path in held else why
        if held:
            # In the fix PR's receipt, so no later sweep queues it either.
            data["ruling_hold"] = True
            Path(receipt).write_text(json.dumps(data), encoding="utf-8")
        print("\n".join(f"- {json.dumps(path)}: {why}" for path, why in held.items()), end="")
        return 0
    state = State()
    if command == "plan":
        print(json.dumps(state.plan(int(args[0]) if args and args[0] else None)))
    elif command == "prepare":
        issue = state.issue(int(args[0]))
        data, _ = state.source(issue)
        Path(args[1]).write_text(json.dumps(data), encoding="utf-8")
        if not state.check(data):
            return 3
        if "fixer-invalid" in labels(issue):
            gh("issue", "edit", data["issue"], "--repo", state.repo, "--remove-label", "fixer-invalid")
    elif command == "check":
        if not state.check(json.loads(Path(args[0]).read_text()), args[1] if len(args) > 1 else None):
            return 3
    elif command == "defer":
        state.defer(json.loads(Path(args[0]).read_text()), args[1])
    elif command == "retire":
        freed = state.retire(args[0])
        if len(args) > 1:
            Path(args[1]).write_text("".join(f"{n}\n" for n in freed), encoding="utf-8")
    elif command == "retire-moved":
        state.retire_moved()
    elif command == "revive":
        state.revive(int(args[0]))
    elif command == "automerge":
        if not state.automerge(int(args[0])):
            return 3
    elif command == "metadata":
        print(encoded_marker(json.loads(Path(args[0]).read_text())))
    elif command == "invalid":
        data = json.loads(Path(args[0]).read_text())
        report = Path(args[1]).read_text().strip()
        if not report:
            raise ValueError("invalid disposition needs evidence")
        if not state.check(data, args[2] if len(args) > 2 else None):
            return 3
        data["evidence"] = report
        data["run_id"] = os.environ.get("GITHUB_RUN_ID", "")
        data["run_url"] = f"https://github.com/{state.repo}/actions/runs/{data['run_id']}"
        data["run_attempt"] = os.environ.get("GITHUB_RUN_ATTEMPT", "")
        # Fix-forward chunks run under their own matrix key; fall back to the
        # single-job key for callers that do not pass one.
        key = os.environ.get("REVIEW_FIXER_JOB_KEY") or hashlib.sha256(data["target_branch"].encode()).hexdigest()
        data["job_name"] = "review-fixer-" + key
        gh("issue", "comment", data["issue"], "--repo", state.repo, "--body", report + "\n\n" + encoded_marker(data, INVALID) + "\n\n" + state.sig)
        gh("label", "create", "fixer-invalid", "--repo", state.repo, "--color", "0E8A16", "--force")
        gh("issue", "edit", data["issue"], "--repo", state.repo, "--add-label", "fixer-invalid")
    else:
        raise ValueError("unknown lifecycle command")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, KeyError, subprocess.CalledProcessError) as error:
        print("review-fixer lifecycle refused: " + str(error), file=sys.stderr)
        sys.exit(1)

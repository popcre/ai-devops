#!/usr/bin/env python3
"""Audit Claude JSONL archives locally. Reports contain aggregate data only.

Spend uses integer tenths of a weighted token. Each category charges a reply
at most once, even if several tools match. Categories can overlap.
"""

import argparse
from bisect import bisect_left
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from functools import partial
import json
import os
from pathlib import Path
import re
from statistics import median


USAGE_KEYS = (
    "input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens",
)
KINDS = ("code", "database", "documents", "unknown")
STATES = {"open", "closed", "merged"}
GITHUB = re.compile(r"https://github\.com/[\w.-]+/[\w.-]+/(issues|pull)/(\d+)\b", re.I)
GITHUB_COMMAND = re.compile(
    r"\b(?:ai-gh|gh)(?:\.cmd)?\s+(issue|pr)\s+(?:view|edit|close|merge|reopen)\s+#?(\d+)\b"
)
CHAT_MESSAGE = re.compile(
    r"<(?:teammate-message|cross-session-message)\b|(?m:^(?:Message Type: (?:MESSAGE|FINAL_ANSWER)|"
    r"Message from (?:agent|session|chat)\b|\[Message from [^\]\n]+\]))", re.I
)
JOB_NUMBER = re.compile(r"\b(issue|pr|pull request)\s+#(\d+)\b", re.I)
SLEEP = re.compile(r"\b(?:sleep(?:\.exe)?|start-sleep|wait-seconds)\s+|\btime\.sleep\s*\(", re.I)
LOOP = re.compile(r"\b(?:while|until|foreach|for)\b", re.I)
NY_CLOCK = re.compile(r"\b(?:America/New_York|EST5EDT|ai-ny-time|ai-now-ny)\b", re.I)
CLOCK_COMMAND = re.compile(r"\b(?:date|Get-Date|ConvertTime|Intl\.DateTimeFormat|datetime)\b", re.I)
SESSION_START_TOOLS = {
    "spawn_agent", "start_session", "session_start", "start_chat",
    "spawn_session", "create_session",
}
SUBAGENT_START_TOOLS = {"agent", "task"}
START_TOOLS = SESSION_START_TOOLS | SUBAGENT_START_TOOLS
CHILD_FIELDS = ("childSessionId", "linkedSessionId", "spawnedSessionId", "child_session_id")
PARENT_FIELDS = ("derived-from", "derivedFrom", "derived_from", "startedBy", "started_by",
                 "parentSessionId", "parent_session_id")
TRACKING_FIELDS = {
    "issue": ("issue", "issues", "issueUrl", "issueNumber", "trackedIssue"),
    "pr": ("pr", "prs", "prUrl", "prNumber", "pullRequest", "pullRequests"),
}


def obj(value):
    return value if isinstance(value, dict) else {}


def string(value):
    return value if isinstance(value, str) else ""


def identifier(value):
    if isinstance(value, dict):
        value = value.get("sessionId") or value.get("session_id") or value.get("id")
    return string(value).strip()


def values(value):
    return value if isinstance(value, list) else [value]


def tokens(value):
    return value if type(value) is int and 0 <= value <= 2**63 - 1 else 0


def timestamp(value):
    try:
        result = datetime.fromisoformat(string(value).replace("Z", "+00:00"))
    except ValueError:
        return None
    return result if result.utcoffset() == timedelta(0) else None


def blocks(content):
    if isinstance(content, str):
        yield {"type": "text", "text": content}
    for block in content if isinstance(content, list) else ():
        if isinstance(block, dict):
            yield block


def content_text(content):
    return "\n".join(string(block.get("text")) for block in blocks(content)
                     if block.get("type") == "text")


def tool_name(name):
    return string(name).lower().replace("-", "_").split("__")[-1]


def reference_key(value, kind):
    if isinstance(value, dict):
        value = value.get("url") or value.get("number")
    value = str(value) if type(value) is int else string(value)
    match = GITHUB.fullmatch(value)
    if match and (match[1].lower() == "issues") == (kind == "issue"):
        return value.lower()
    if re.fullmatch(r"#?[0-9]+", value):
        return value.lstrip("#")
    return ""


def references(payload, prose="", command=""):
    """Identify the tracked object without retaining the text that named it."""
    found = set()
    for match in GITHUB.finditer(prose + "\n" + command):
        found.add(("issue" if match[1].lower() == "issues" else "pr", match[0].lower()))
    for match in GITHUB_COMMAND.finditer(command):
        found.add((match[1], match[2]))
    for match in JOB_NUMBER.finditer(prose):
        found.add(("issue" if match[1].lower() == "issue" else "pr", match[2]))
    for kind, fields in TRACKING_FIELDS.items():
        for key in fields:
            for value in values(payload.get(key)):
                identity = reference_key(value, kind)
                if identity:
                    found.add((kind, identity))
    return found


def kind_hint(payload):
    explicit = string(payload.get("jobKind") or payload.get("kind")).lower()
    if explicit in KINDS[:-1]:
        return explicit
    repo = " ".join(string(payload.get(key)) for key in ("repo", "repository", "cwd"))
    path = string(payload.get("file_path") or payload.get("path")).lower()
    if re.search(r"\bshared-db\b", repo, re.I) or path.endswith(".sql"):
        return "database"
    if path.endswith((".md", ".rst", ".txt", ".docx", ".pdf")):
        return "documents"
    if path.endswith((".py", ".sh", ".ps1", ".js", ".ts", ".tsx", ".go", ".rs",
                      ".java", ".rb", ".php", ".cs", ".c", ".cpp", ".html", ".css",
                      ".json", ".yml", ".yaml")):
        return "code"
    return ""


@dataclass
class Tool:
    flags: set = field(default_factory=set)
    children: set = field(default_factory=set)
    refs: set = field(default_factory=set)
    hints: set = field(default_factory=set)

    def update(self, other):
        self.flags.update(other.flags)
        self.children.update(other.children)
        self.refs.update(other.refs)
        self.hints.update(other.hints)


def classify_tool(block):
    name = tool_name(block.get("name"))
    payload = obj(block.get("input"))
    command = string(payload.get("command"))
    flags = set()
    if command or name in {"bash", "shell", "powershell", "exec_command", "terminal"}:
        flags.add("shell_database")
    if re.search(r"(?:^|_)(?:sql|database|query_db|psql)(?:_|$)", name):
        flags.add("shell_database")
    raw_name = string(block.get("name")).lower()
    if ((name == "wrap_up" and not raw_name.startswith("mcp__ccd_turn__"))
            or str(payload.get("skill", "")).lower().split(":")[-1] == "wrap-up"
            or re.search(r"(?:^|[\s/])wrap-up(?:\s|$)", command)):
        flags.add("wrap_up")
    if re.search(r"\bai-task-gates(?:\.cmd)?\b", command):
        flags.add("task_gate")
        if re.search(r"(?:^|\s)--help\b", command):
            flags.add("gate_help")
        elif re.search(r"\bai-task-gates(?:\.cmd)?\s+check\b", command):
            flags.add("gate_check")
    if SLEEP.search(command):
        flags.add("sleep")
        if LOOP.search(command):
            background = (payload.get("run_in_background") is True
                          or payload.get("background") is True
                          or re.search(r"(?<!&)&\s*$|\bStart-Job\b|\bnohup\b", command, re.I))
            flags.add("background_loop" if background else "foreground_loop")
    if NY_CLOCK.search(command) and (CLOCK_COMMAND.search(command) or "ai-" in command):
        flags.add("ny_clock")
    if (name in {"write", "edit", "multiedit", "apply_patch", "notebookedit"}
            or re.search(r"\bgit\s+commit\b|\b(?:gh|ai-gh)(?:\.cmd)?\s+pr\s+(?:create|edit|close|merge|reopen)\b|"
                         r"\b(?:Set-Content|Add-Content|Out-File)\b|"
                         r"(?<![<>\d&])>{1,2}(?![&=>])\s*(?!/dev/null\b|NUL\b)\S",
                         command, re.I)):
        flags.add("write_publish")
    children = set()
    if name in START_TOOLS:
        flags.add("start_session" if name in SESSION_START_TOOLS else "start_subagent")
        children = {identifier(payload.get(key)) for key in
                    (*CHILD_FIELDS, "sessionId", "session_id", "agentId")} - {""}
    hint = kind_hint(payload)
    return Tool(flags, children, references(payload, command=command), {hint} - {""})


def classify_result(block, payload):
    body = block.get("content")
    prose = content_text(body)
    details = dict(obj(payload.get("toolUseResult")))
    details.update(obj(body))
    details.update(obj(block.get("result")))
    # Tool servers may return structured JSON as a text block.
    if prose.lstrip().startswith("{"):
        try:
            details.update(obj(json.loads(prose)))
        except (ValueError, RecursionError):
            pass
    prose += "\n" + "\n".join(string(details.get(key)) for key in ("stdout", "stderr"))
    flags = {"result"}
    if block.get("is_error") is True:
        flags.add("error")
    if (re.search(r"\bai-task-gates:\s*(?:STOP|BLOCKED)\b", prose, re.I)
            or details.get("exitCode", details.get("exit_code")) == 3):
        flags.add("gate_stop")
    if re.search(r"\b(?:GMT|UTC)\b(?![+-])|(?<!\d)\+00:?00\b", prose):
        flags.add("gmt")
    children = {identifier(details.get(key)) for key in
                (*CHILD_FIELDS, "sessionId", "session_id", "agentId")} - {""}
    children.update(re.findall(r"\b(?:agentId|sessionId|session_id|child_session_id)\s*:\s*([\w-]+)",
                               prose))
    refs = references(details)
    if re.fullmatch(GITHUB.pattern, prose.strip(), re.I):
        refs.update(references({}, prose.strip()))
    refs.update(references({}, string(details.get("url"))))
    return Tool(flags, children, refs)


@dataclass
class Reply:
    time: datetime
    session: str
    usage: tuple
    has_usage: bool
    tools: dict = field(default_factory=dict)

    @property
    def cost(self):
        fresh, cache_write, cache_read, output = self.usage
        return 10 * fresh + 20 * cache_write + cache_read + 50 * output

    @property
    def context(self):
        return sum(self.usage[:3])

    def update(self, other):
        if (other.time, other.session) < (self.time, self.session):
            self.time, self.session = other.time, other.session
        self.usage = tuple(map(max, zip(self.usage, other.usage)))
        self.has_usage |= other.has_usage
        for key, tool in other.tools.items():
            self.tools.setdefault(key, Tool()).update(tool)


@dataclass
class Session:
    sidechain: bool = False
    events: set = field(default_factory=set)
    parents: set = field(default_factory=set)
    children: set = field(default_factory=set)
    refs: set = field(default_factory=set)
    tracked_issues: set = field(default_factory=set)
    status_observations: set = field(default_factory=set)
    hints: set = field(default_factory=set)

    def update(self, other):
        self.sidechain |= other.sidechain
        for key in ("events", "parents", "children", "refs", "tracked_issues",
                    "status_observations", "hints"):
            getattr(self, key).update(getattr(other, key))


@dataclass
class Scan:
    sessions: dict = field(default_factory=dict)
    replies: dict = field(default_factory=dict)
    results: dict = field(default_factory=dict)
    counts: Counter = field(default_factory=Counter)

    def update(self, other):
        for key in ("sessions", "replies", "results"):
            target = getattr(self, key)
            for identity, value in getattr(other, key).items():
                if identity in target:
                    target[identity].update(value)
                else:
                    target[identity] = value
        self.counts.update(other.counts)


def scan_record(scan, path, record, time):
    event = string(record.get("type")).lower().replace("_", "-")
    subtype = string(record.get("subtype")).lower().replace("_", "-")
    message = obj(record.get("message"))
    role = string(message.get("role")) or event
    agent = identifier(record.get("agentId"))
    archived_agent = path.stem[6:] if path.stem.startswith("agent-") else ""
    sidechain = bool(agent or archived_agent or record.get("isSidechain") is True)
    main_id = identifier(record.get("sessionId") or record.get("session_id"))
    session_id = (agent or archived_agent or (path.stem if sidechain else main_id)
                  or path.stem)
    session = scan.sessions.setdefault(session_id, Session())
    session.sidechain |= sidechain
    parents = {identifier(record.get(key)) for key in PARENT_FIELDS} - {"", session_id}
    if sidechain and main_id and main_id != session_id and not parents:
        session.parents.add(main_id)
    session.parents.update(parents)
    session.children.update({identifier(record.get(key)) for key in CHILD_FIELDS} - {"", session_id})
    session.hints.update({kind_hint(record)} - {""})

    content = message.get("content", record.get("content"))
    user_text = content_text(content) if role in {"user", "system"} else ""
    if role == "user" and not user_text:
        user_text = string(record.get("text"))
    identity = identifier(record.get("uuid") or record.get("id"))
    # Timestamp and event kind identify older records without a UUID.
    def mark(kind, count=1):
        for index in range(count):
            session.events.add((time, kind, identity, index))

    if event in {"compact", "compaction", "compact-boundary"} or (
        event == "system" and subtype in {"compact", "compaction", "compact-boundary"}
    ):
        mark("compact")
    if event == "pr-link":
        pr_ref = reference_key(record.get("prUrl") or record.get("prNumber"), "pr")
        if pr_ref:
            session.refs.add(("pr", pr_ref))
    reminder = (
        event == "proof-of-done" or subtype == "proof-of-done"
        or (role == "user" and (
            "This turn changed things and its closing reads as finished" in user_text
            or "no command that could fail checked the result" in user_text
        ))
        or (event == "system" and re.search(r"proof.of.done reminder", user_text, re.I))
    )
    incoming = len(CHAT_MESSAGE.findall(user_text)) if role == "user" else 0
    if event in {"inter-chat-message", "agent-message", "teammate-message"} or (
        role == "user" and (record.get("senderSessionId") or record.get("fromSessionId"))
    ):
        incoming = max(incoming, 1)
    if incoming:
        mark("incoming", incoming)
    elif role == "user" and user_text and not reminder and not (
        record.get("isMeta") or record.get("isCompactSummary")
    ):
        mark("user")
        if re.search(r"^\s*/wrap-up\b|<command-name>\s*/wrap-up\s*</command-name>", user_text):
            mark("wrap_up")
    if reminder:
        mark("proof")

    # Ordinary prompt prose can mention unrelated or past issues. Use explicit
    # tracked fields or a task's leading issue/PR reference.
    leading_ref = ""
    if role == "user" and not incoming and not record.get("isMeta"):
        first_line = user_text.lstrip().split("\n", 1)[0]
        if re.match(r"(?:#\s*)?(?:task\s*:\s*)?(?:issue|pr|pull request)\b|https://github\.com/",
                    first_line, re.I):
            leading_ref = first_line
    refs = references(record, leading_ref)
    session.refs.update(refs)
    session.tracked_issues.update(ref for ref in refs if ref[0] == "issue")
    for kind, fields in TRACKING_FIELDS.items():
        for key in fields:
            for value in values(record.get(key)):
                details = obj(value)
                state = string(details.get("state") or details.get("status")).lower()
                if kind == "pr" and (details.get("merged") is True or details.get("mergedAt")):
                    state = "merged"
                key_value = reference_key(value, kind)
                if key_value and state in STATES:
                    session.status_observations.add((time, kind, key_value, state))
    for block in blocks(content):
        if block.get("type") == "tool_result":
            key = identifier(block.get("tool_use_id"))
            if key:
                scan.results.setdefault(key, Tool()).update(classify_result(block, record))

    usage = obj(message.get("usage"))
    reply_id = identifier(message.get("id"))
    if role != "assistant" or not reply_id:
        return sidechain
    tools = {}
    for index, block in enumerate(blocks(content)):
        if block.get("type") == "tool_use":
            key = identifier(block.get("id")) or (reply_id, index)
            tools.setdefault(key, Tool()).update(classify_tool(block))
    reply = Reply(time, session_id, tuple(tokens(usage.get(key)) for key in USAGE_KEYS),
                  any(key in usage for key in USAGE_KEYS)
                  and message.get("model") != "<synthetic>", tools)
    if reply_id in scan.replies:
        scan.replies[reply_id].update(reply)
    else:
        scan.replies[reply_id] = reply
    return sidechain


def read_transcript(path, start, end):
    scan = Scan()
    file_types = set()
    try:
        with path.open(encoding="utf-8-sig", errors="replace") as stream:
            for line in stream:
                if not line.strip():
                    continue
                try:
                    record = obj(json.loads(line))
                except (ValueError, RecursionError):
                    scan.counts["invalid_records"] += 1
                    continue
                time = timestamp(record.get("timestamp"))
                if time is not None and start <= time <= end:
                    file_types.add(scan_record(scan, path, record, time))
        scan.counts["session_files_scanned"] += 1
        if file_types:
            scan.counts["sidechain_files" if file_types == {True} else "main_chat_files"] += 1
        else:
            scan.counts["files_without_window_records"] += 1
    except OSError:
        scan.counts["scan_errors"] += 1
    return scan


def scan_directory(path):
    directories, files = [], []
    try:
        with os.scandir(path) as entries:
            for entry in entries:
                if entry.is_dir(follow_symlinks=False):
                    directories.append(Path(entry.path))
                elif entry.name.lower().endswith(".jsonl") and entry.is_file(follow_symlinks=False):
                    files.append(Path(entry.path))
        return directories, files, 0
    except OSError:
        return directories, files, 1


def scan_archive(roots, start, end, workers):
    scan = Scan()
    directories = list(dict.fromkeys(Path(root).absolute() for root in roots))
    visited, seen_files = set(), set()
    read = partial(read_transcript, start=start, end=end)
    with ThreadPoolExecutor(max_workers=workers) as pool:
        while directories:
            batch, directories = directories[:workers * 4], directories[workers * 4:]
            batch = [path for path in dict.fromkeys(batch) if path not in visited]
            visited.update(batch)
            transcripts = []
            for children, files, errors in pool.map(scan_directory, batch):
                directories.extend(children)
                scan.counts["scan_errors"] += errors
                files = [path for path in files if path not in seen_files]
                seen_files.update(files)
                transcripts.extend(files)
            for offset in range(0, len(transcripts), workers * 4):
                for result in pool.map(read, transcripts[offset:offset + workers * 4]):
                    scan.update(result)
    return scan


def median_or_zero(samples):
    return median(samples) if samples else 0


def percent(part, whole):
    return round(100 * part / whole, 4) if whole else 0


def turn_spend(replies, events):
    """Attribute tool continuations to the event that started their turn."""
    order = {"user": 0, "incoming": 1, "wrap_up": 2, "proof": 3}
    boundaries = sorted((time, order[kind], kind) for time, kind, _, _ in events if kind in order)
    active = set()
    spend = Counter()
    index = 0
    for reply in replies:
        while index < len(boundaries) and boundaries[index][0] <= reply.time:
            kind = boundaries[index][2]
            if kind in {"user", "incoming"}:
                active = {kind}
            else:
                active.add(kind)
            index += 1
        if any("wrap_up" in tool.flags for tool in reply.tools.values()):
            active.add("wrap_up")
        for kind in active:
            spend[kind] += reply.cost
        active.discard("proof")
    return spend


def compactions(replies, events):
    times = [reply.time for reply in replies]
    explicit = Counter(bisect_left(times, time) for time, kind, _, _ in events if kind == "compact")
    count = sum(explicit.values())
    samples = []
    for index in range(1, len(replies)):
        before, after = replies[index - 1].context, replies[index].context
        drop = before >= 150_000 and 0 < 5 * after <= 3 * before
        if drop and index not in explicit:
            count += 1
        if before and after and (index in explicit or drop):
            samples.append((before, after))
    return count, samples


def job_status(refs, statuses, kind):
    keys = {key for ref_kind, key in refs if ref_kind == kind}
    urls_by_number = Counter(key.rsplit("/", 1)[-1] for key in keys if "/" in key)
    numbers = keys - {key for key in keys if "/" in key}
    keys -= numbers & urls_by_number.keys()
    return [
        statuses.get((kind, key))
        or (statuses.get((kind, key.rsplit("/", 1)[-1]))
            if urls_by_number[key.rsplit("/", 1)[-1]] <= 1 else None)
        for key in keys
    ]


def jobs_report(coordinators, sessions, children, costs, statuses, expected_children, scan_errors):
    report = {kind: {"finished": [], "unfinished": []} for kind in KINDS}
    groups = {}
    for coord in coordinators:
        group, pending = set(), [coord]
        while pending:
            session = pending.pop()
            if session not in group:
                group.add(session)
                pending.extend(children.get(session, ()))
        groups[coord] = group
    # A nested coordinator's spend belongs to the enclosing job.
    roots = {coord for coord in groups if not any(
        coord != other and coord in group for other, group in groups.items()
    )}
    memberships = Counter(session for coord in roots for session in groups[coord])
    unfinished = Counter(no_tracking=0, abandoned=0)
    omitted = Counter(missing_links=0, missing_status=0, ambiguous_links=len(
        {coord for coord in coordinators if not any(coord in groups[root] for root in roots)}
    ))
    for coord in sorted(roots):
        group = groups[coord]
        available = group & sessions.keys()
        hints = sessions[coord].hints or set().union(*(sessions[s].hints for s in available))
        kind = next(iter(hints)) if len(hints) == 1 else "unknown"
        refs = set().union(*(sessions[s].refs for s in available))
        latest = {}
        for session in available:
            for time, ref_kind, key, state in sessions[session].status_observations:
                prior_time, prior_states = latest.get((ref_kind, key), (time, set()))
                if time >= prior_time:
                    states = prior_states | {state} if time == prior_time else {state}
                    latest[ref_kind, key] = (time, states)
        group_statuses = {ref: next(iter(states)) for ref, (_, states) in latest.items()
                          if len(states) == 1}
        group_statuses.update(statuses)
        issues = job_status(sessions[coord].tracked_issues or refs, group_statuses, "issue")
        prs = job_status(refs, group_statuses, "pr")
        finished = (all(state == "closed" for state in issues) if issues else
                    bool(prs) and all(state in {"closed", "merged"} for state in prs))
        row = {"sessions": len(available), "issues": len(issues), "pull_requests": len(prs)}
        missing_links = (
            len(group) == 1 or available != group or scan_errors
            or any(expected_children[s] > len(children[s]) for s in available)
        )
        ambiguous_links = any(memberships[s] > 1 for s in group)
        if missing_links:
            omitted["missing_links"] += 1
        if None in (issues or prs):
            omitted["missing_status"] += 1
        if ambiguous_links:
            omitted["ambiguous_links"] += 1
        if finished:
            if not missing_links and not ambiguous_links:
                row["weighted_cost"] = sum(costs[s] for s in group) / 10
            report[kind]["finished"].append(row)
        else:
            report[kind]["unfinished"].append(row)
            unfinished["no_tracking"] += not issues and not prs
    # The order must not expose session identifiers or depend on filesystem order.
    for kind in report.values():
        for rows in kind.values():
            rows.sort(key=lambda row: (row["sessions"], row["issues"], row["pull_requests"],
                                       row.get("weighted_cost", -1)))
    return {"by_kind": report, "cost_omitted": dict(omitted),
            "unfinished_reasons": dict(unfinished)}


def build_report(scan, statuses):
    counts = Counter()
    spend = Counter()
    by_session = defaultdict(list)
    costs = Counter()
    children = defaultdict(set)
    started_chats = defaultdict(set)
    # Count explicit chat links before tool processing adds subagents to children.
    for key, session in scan.sessions.items():
        started_chats[key].update(child for child in session.children
                                  if child not in scan.sessions or not scan.sessions[child].sidechain)
    anonymous_launches = Counter()
    named_launches = defaultdict(set)
    anonymous_chat_launches = Counter()
    named_chat_launches = defaultdict(set)
    tool_spend = defaultdict(Counter)
    wrap_chats, changed = set(), set()
    replies_with_usage = [reply for reply in scan.replies.values() if reply.has_usage]
    for reply in replies_with_usage:
        session = scan.sessions[reply.session]
        by_session[reply.session].append(reply)
        costs[reply.session] += reply.cost
        flags = set()
        for key, tool in reply.tools.items():
            result = scan.results.get(key, Tool())
            flags.update(tool.flags)
            session.hints.update(tool.hints)
            session.refs.update(tool.refs)
            if "start_session" in tool.flags or "start_subagent" in tool.flags:
                linked = (tool.children | result.children) - {reply.session}
                session.children.update(linked)
                named_launches[reply.session].update(linked)
                if not linked and "error" not in result.flags:
                    anonymous_launches[reply.session] += 1
                if "start_session" in tool.flags:
                    started_chats[reply.session].update(linked)
                    named_chat_launches[reply.session].update(linked)
                    if not linked and "error" not in result.flags:
                        anonymous_chat_launches[reply.session] += 1
            if "write_publish" in tool.flags and "error" not in result.flags:
                changed.add(reply.session)
                session.refs.update(result.refs)
            if tool.refs:
                session.refs.update(result.refs)
            for flag in ("gate_help", "foreground_loop", "background_loop", "ny_clock"):
                counts[flag] += flag in tool.flags
            if "gate_check" in tool.flags and "result" in result.flags:
                counts["gate_check"] += 1
                counts["gate_stop"] += "gate_stop" in result.flags
            if "ny_clock" in tool.flags:
                counts["gmt"] += "gmt" in result.flags
        if reply.tools:
            tool_spend[reply.session]["all"] += reply.cost
        if "shell_database" in flags:
            tool_spend[reply.session]["shell_database"] += reply.cost
        if "wrap_up" in flags:
            wrap_chats.add(reply.session)
        for flag in ("task_gate", "sleep", "ny_clock"):
            if flag in flags:
                spend[flag] += reply.cost

    main = {key for key, session in scan.sessions.items() if not session.sidechain}
    for key, session in scan.sessions.items():
        children[key].update(session.children)
        for parent in session.parents:
            children[parent].add(key)
            if not session.sidechain:
                started_chats[parent].add(key)
    messages = {key: sorted(time for time, kind, _, _ in session.events if kind == "incoming")
                for key, session in scan.sessions.items()}
    expected_children = {key: len(named_launches[key]) + anonymous_launches[key]
                         for key in scan.sessions}
    expected_chats = {key: len(named_chat_launches[key]) + anonymous_chat_launches[key]
                      for key in scan.sessions}
    coordinators = {key for key in main if
                    max(len(started_chats[key]), expected_chats[key]) >= 3 or len(messages[key]) >= 20}
    contexts, before, after = [], [], []
    for key, session in scan.sessions.items():
        replies = sorted(by_session[key], key=lambda reply: reply.time)
        turn = turn_spend(replies, session.events)
        if key in coordinators:
            contexts.extend(reply.context for reply in replies if reply.context)
            spend["incoming"] += turn["incoming"]
            counts["messages"] += len(messages[key])
            counts["close_messages"] += sum(
                later - earlier <= timedelta(minutes=10)
                for earlier, later in zip(messages[key], messages[key][1:])
            )
        count, pairs = compactions(replies, session.events)
        counts["compactions"] += count
        for pre, post in pairs:
            before.append(pre)
            after.append(post)
        counts["proof"] += sum(kind == "proof" for _, kind, _, _ in session.events)
        spend["proof"] += turn["proof"]
        spend["wrap_up"] += turn["wrap_up"]
        if any(kind == "wrap_up" for _, kind, _, _ in session.events):
            wrap_chats.add(key)
    total = sum(costs.values())
    return {
        "totals": {
            "model_calls": len(replies_with_usage),
            **{key: scan.counts[key] for key in ("session_files_scanned", "main_chat_files",
                                                "sidechain_files", "files_without_window_records",
                                                "scan_errors", "invalid_records", "status_file_errors")},
            "main_chats": len(main),
            "sidechains": len(scan.sessions) - len(main),
            **{key: sum(reply.usage[index] for reply in replies_with_usage)
               for index, key in enumerate(USAGE_KEYS)},
            "weighted_cost": total / 10,
        },
        "coordinators": {
            "count": len(coordinators),
            "main_chats": len(main),
            "spend_percent": percent(sum(costs[key] for key in coordinators), total),
            "median_context_tokens": median_or_zero(contexts),
            "shell_database_tool_spend_percent": percent(
                sum(tool_spend[key]["shell_database"] for key in coordinators),
                sum(tool_spend[key]["all"] for key in coordinators),
            ),
        },
        "inter_chat": {"spend_percent": percent(spend["incoming"], total),
                       "messages": counts["messages"], "within_ten_minutes": counts["close_messages"]},
        "compaction": {"count": counts["compactions"], "median_pre_tokens": median_or_zero(before),
                       "median_post_tokens": median_or_zero(after)},
        "wrap_up": {"chats": len(wrap_chats), "chats_with_nothing_to_save": len(wrap_chats - changed),
                    "spend_percent": percent(spend["wrap_up"], total)},
        "task_declarations": {"spend_percent": percent(spend["task_gate"], total),
                              "help_openings": counts["gate_help"],
                              "check_results": counts["gate_check"], "real_stops": counts["gate_stop"]},
        "proof_of_done": {"firings": counts["proof"], "spend_percent": percent(spend["proof"], total)},
        "sleep": {"spend_percent": percent(spend["sleep"], total),
                  "foreground_loops": counts["foreground_loop"],
                  "background_loops": counts["background_loop"]},
        "new_york_time": {"spend_percent": percent(spend["ny_clock"], total),
                          "calls": counts["ny_clock"], "gmt_answers": counts["gmt"]},
        "jobs": jobs_report(coordinators, scan.sessions, children, costs, statuses, expected_children,
                            scan.counts["scan_errors"]),
    }


def load_statuses(path):
    if path is None:
        return {}, 0
    try:
        with open(path, encoding="utf-8-sig") as stream:
            raw = json.load(stream)
    except (OSError, ValueError, RecursionError):
        return {}, 1
    if not isinstance(raw, dict):
        return {}, 1
    statuses = {}
    for key, value in raw.items():
        key = key.strip().lower().rstrip("/").lstrip("#")
        value = string(value).strip().lower()
        if (GITHUB.fullmatch(key) or re.fullmatch(r"[0-9]+", key)) and value in STATES:
            statuses[key] = value
    keyed = {(kind, key): state for key, state in statuses.items() for kind in TRACKING_FIELDS
             if reference_key(key, kind)}
    return keyed, int(len(statuses) != len(raw))


def print_counts(report, prefix=""):
    for key, value in report.items():
        label = f"{prefix}{key}"
        if isinstance(value, dict):
            print_counts(value, label + ".")
        elif isinstance(value, list):
            print(f"{label} = {len(value)}")
            for index, row in enumerate(value, 1):
                print_counts(row, f"{label}.{index}.")
        else:
            print(f"{label} = {value}")


class PrivateArgumentParser(argparse.ArgumentParser):
    def error(self, message):
        # argparse's normal errors can echo paths and arbitrary argument text.
        self.exit(2, "Invalid audit arguments. See --help.\n")


def main():
    parser = PrivateArgumentParser(prog="session_cost_audit.py", description=__doc__)
    parser.add_argument("roots", nargs="*", metavar="ROOT")
    parser.add_argument("--dirs", nargs="+", action="extend", default=[], metavar="ROOT")
    parser.add_argument("--start", required=True, type=timestamp)
    parser.add_argument("--end", required=True, type=timestamp)
    parser.add_argument("--workers", type=int, default=8)
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--job-status-file", help="offline JSON mapping of GitHub URLs or numbers to states")
    args = parser.parse_intermixed_args()
    roots = args.roots + args.dirs
    if not roots or args.start is None or args.end is None or args.end < args.start or args.workers < 1:
        parser.error("invalid audit arguments")
    statuses, errors = load_statuses(args.job_status_file)
    try:
        scan = scan_archive(roots, args.start, args.end, args.workers)
    except (OSError, RuntimeError, ValueError):
        scan = Scan()
        scan.counts["scan_errors"] += 1
    scan.counts["status_file_errors"] = errors
    report = build_report(scan, statuses)
    if args.json:
        print(json.dumps(report, indent=2))
    else:
        print_counts(report)
    return int(bool(scan.counts["scan_errors"] or errors))


if __name__ == "__main__":
    raise SystemExit(main())

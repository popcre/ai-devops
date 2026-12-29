#!/usr/bin/env python3
"""Offline CLI coverage using only invented transcript records."""

import json
from datetime import datetime
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "tools" / "session_cost_audit.py"
START = "2026-12-23T02:30:00Z"
END = "2026-12-29T02:50:00Z"
SENTINELS = ("PRIVATE_PROMPT_17", "PRIVATE_REPLY_23", "PRIVATE_TOOL_19",
             "PRIVATE_RESULT_61", "PRIVATE_PATH_89")


def event(session, minute, event_type, **fields):
    time = f"2026-12-24T12:{minute:02d}:00Z"
    return {"sessionId": session, "timestamp": time, "type": event_type, **fields}


def reply(session, minute, identity, content=(), usage=None, **fields):
    if usage is None:
        usage = {"input_tokens": 100, "output_tokens": 2}
    return event(session, minute, "assistant", message={
        "id": identity, "role": "assistant", "usage": usage, "content": list(content),
    }, **fields)


def tool(identity, name, **payload):
    return {"type": "tool_use", "id": identity, "name": name, "input": payload}


def result(identity, text, **details):
    return {"type": "tool_result", "tool_use_id": identity, "content": text, **details}


def user(session, minute, content, **fields):
    return event(session, minute, "user", message={"role": "user", "content": content}, **fields)


def text(message):
    return {"type": "text", "text": message}


def write(path, records):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as stream:
        for record in records:
            stream.write(json.dumps(record) + "\n")
    # Deliberately outside the window. Record timestamps decide inclusion.
    os.utime(path, (0, 0))


class AuditFixture(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name) / SENTINELS[-1]
        self.backup = self.root / "backup"
        self.archive = self.root / "archive"
        self.statuses = self.root / "statuses.json"
        self.archive.mkdir(parents=True)

    def audit(self, *args, machine=True, expected_status=0):
        command = [sys.executable, str(SCRIPT), str(self.archive), "--start", START, "--end", END,
                   "--workers", "3", *map(str, args)]
        if machine:
            command.append("--json")
        run = subprocess.run(command, capture_output=True, text=True, check=False, timeout=30)
        for sentinel in SENTINELS:
            self.assertNotIn(sentinel, run.stdout)
            self.assertNotIn(sentinel, run.stderr)
        self.assertEqual(run.returncode, expected_status, run.stderr)
        self.assertEqual(run.stderr, "")
        return json.loads(run.stdout) if machine else run.stdout

    def test_streaming_backup_and_window(self):
        rows = [
            user("main", 0, SENTINELS[0]),
            reply("main", 1, "streamed", [text(SENTINELS[1])], {"input_tokens": 100}),
            reply("main", 1, "streamed", usage={
                "input_tokens": 100, "cache_creation_input_tokens": 50, "output_tokens": 3,
            }),
            reply("main", 2, "streamed", [tool("shell", "Bash", command=f"echo {SENTINELS[2]}")],
                  {"input_tokens": 100, "cache_creation_input_tokens": 50,
                   "cache_read_input_tokens": 75, "output_tokens": 8}),
            user("main", 3, [result("shell", SENTINELS[3])]),
            dict(reply("main", 0, "too-early"), timestamp="2026-12-23T02:29:59Z"),
            dict(reply("main", 0, "too-late"), timestamp="2026-12-29T02:50:01Z"),
        ]
        path = self.archive / "project" / "main.jsonl"
        write(path, rows)
        self.backup.mkdir()
        shutil.copy2(path, self.backup / path.name)
        in_window = datetime.fromisoformat("2026-12-24T00:00:00+00:00").timestamp()
        os.utime(self.backup / path.name, (in_window, in_window))
        report = self.audit("--dirs", self.backup)
        self.assertEqual(report["totals"], {
            "model_calls": 1, "session_files_scanned": 2, "main_chat_files": 2,
            "sidechain_files": 0, "files_without_window_records": 0, "scan_errors": 0,
            "invalid_records": 0, "status_file_errors": 0, "main_chats": 1,
            "sidechains": 0, "input_tokens": 100, "cache_creation_input_tokens": 50,
            "cache_read_input_tokens": 75, "output_tokens": 8, "weighted_cost": 247.5,
        })
        report_text = self.audit(self.backup, machine=False)
        self.assertIn("totals.model_calls = 1\n", report_text)
        self.assertIn("totals.weighted_cost = 247.5\n", report_text)

        # Inclusive endpoints, even with the same file's old mtime.
        write(path, [dict(reply("main", 0, "at-start"), timestamp=START),
                     dict(reply("main", 0, "at-end"), timestamp=END)])
        self.assertEqual(self.audit()["totals"]["model_calls"], 2)

    def test_section_six_metrics(self):
        rows = [
            user("main", 0, SENTINELS[0]),
            reply("main", 1, "spawn", [tool(f"start{i}", "start_session", session_id=f"child{i}")
                                      for i in range(3)],
                  {"input_tokens": 200_000}),
            event("main", 2, "system", subtype="compact_boundary"),
            user("main", 3, '<cross-session-message from="child0">Finished</cross-session-message>'),
            reply("main", 4, "foreground", [
                tool("gate", "Bash", command="ai-task-gates check --before ship"),
                tool("loop", "Bash", command="while true; do sleep 3; done"),
            ], {"input_tokens": 100_000}),
            user("main", 5, [result("gate", "ai-task-gates: STOP before ship."),
                             result("loop", SENTINELS[3])]),
            user("main", 8, "Message Type: FINAL_ANSWER\n" + SENTINELS[0]),
            reply("main", 9, "background", [
                tool("background-loop", "Bash", command="while true; do sleep 3; done",
                     run_in_background=True),
                tool("clock", "Bash", command="TZ=America/New_York date"),
            ]),
            user("main", 10, [result("clock", "Thu Dec 24 12:10:00 GMT 2026")]),
            user("main", 22, "Message Type: MESSAGE\n" + SENTINELS[0]),
            reply("main", 23, "help", [
                tool("help", "Bash", command="ai-task-gates check --help"),
                tool("pass", "Bash", command="ai-task-gates check --before test"),
            ]),
            user("main", 24, [result("pass", "ai-task-gates: allowed")]),
            user("main", 25, '<command-name>/wrap-up</command-name>'),
            reply("main", 26, "wrap", [tool("skill", "Skill", skill="wrap-up")]),
            user("main", 27, "This turn changed things and its closing reads as finished " + SENTINELS[0], isMeta=True),
            reply("main", 28, "proof-response", [text(SENTINELS[1])]),
        ]
        write(self.archive / "main.jsonl", rows)
        # One inferred compaction and one wrap-up chat with a file edit; Desktop turn wrap_up tool is ignored.
        write(self.archive / "ordinary.jsonl", [
            reply("ordinary", 0, "pre", [tool("edit", "Edit", file_path="tool.py"),
                                         tool("turn_done", "mcp__ccd_turn__wrap_up")],
                  {"cache_read_input_tokens": 180_000}),
            user("ordinary", 1, "/wrap-up"),
            reply("ordinary", 2, "post", usage={"input_tokens": 90_000}),
        ])
        report = self.audit()
        total = report["totals"]["weighted_cost"]

        def share(part, whole=total):
            return round(100 * part / whole, 4)

        self.assertEqual(report["coordinators"], {
            "count": 1, "main_chats": 2, "spend_percent": share(300_440),
            "median_context_tokens": 100,
            "shell_database_tool_spend_percent": share(100_220, 300_330),
        })
        self.assertEqual(report["inter_chat"], {
            "spend_percent": share(100_220), "messages": 3, "within_ten_minutes": 1,
        })
        self.assertEqual(report["compaction"], {
            "count": 2, "median_pre_tokens": 190_000, "median_post_tokens": 95_000,
        })
        self.assertEqual(report["wrap_up"], {
            "chats": 2, "chats_with_nothing_to_save": 1, "spend_percent": share(90_220),
        })
        self.assertEqual(report["task_declarations"], {
            "spend_percent": share(100_110), "help_openings": 1, "check_results": 2, "real_stops": 1,
        })
        self.assertEqual(report["proof_of_done"], {"firings": 1, "spend_percent": share(110)})
        self.assertEqual(report["sleep"], {
            "spend_percent": share(100_110), "foreground_loops": 1, "background_loops": 1,
        })
        self.assertEqual(report["new_york_time"], {
            "spend_percent": share(110), "calls": 1, "gmt_answers": 1,
        })

    def test_skill_wrap_up_includes_continuations_and_pr_view_is_read_only(self):
        write(self.archive / "main.jsonl", [
            user("main", 0, "Finish this chat"),
            reply("main", 1, "invoke", [tool("skill", "Skill", skill="wrap-up")]),
            user("main", 2, [result("skill", SENTINELS[3])]),
            reply("main", 3, "inspect", [tool("view", "Bash", command="gh pr view 17")]),
            user("main", 4, [result("view", SENTINELS[3])]),
            reply("main", 5, "summary"),
            user("main", 6, SENTINELS[0]),
            reply("main", 7, "next"),
        ])
        self.assertEqual(self.audit()["wrap_up"], {
            "chats": 1, "chats_with_nothing_to_save": 1, "spend_percent": 75.0,
        })

    def test_explicit_child_links_identify_coordinator(self):
        write(self.archive / "main.jsonl", [
            event("main", i, "system", childSessionId=f"child{i}") for i in range(3)
        ] + [reply("main", 4, "main-reply", issue={"number": 1, "state": "closed"})])
        for i in range(3):
            write(self.archive / f"child{i}.jsonl", [reply(f"child{i}", 5, f"reply{i}")])
        report = self.audit()
        self.assertEqual(report["coordinators"]["count"], 1)
        self.assertEqual(report["coordinators"]["spend_percent"], 25.0)
        self.assertEqual(report["jobs"]["by_kind"]["unknown"]["finished"], [
            {"sessions": 4, "issues": 1, "pull_requests": 0, "weighted_cost": 440.0},
        ])

    def test_finished_jobs_and_omissions(self):
        self.statuses.write_text(json.dumps({
            "https://github.com/example/project/issues/1": "closed",
            "1": "closed", "2": "merged", "3": "closed", "4": "closed", "5": "open",
        }), encoding="utf-8")
        for name, kind, refs in (
            ("done-issue", "code", {"issue": "https://github.com/example/project/issues/1",
                                    "prs": [5]}),
            ("done-pr", "database", {"prs": [2, 3]}),
            ("all-closed", "documents", {"prs": [3, 4]}),
            ("no-tracking", "unknown", {}),
            ("open-pr", "database", {"prs": [2, 5]}),
            ("unknown-status", "code", {"issue": 6, "prs": [2]}),
        ):
            self.make_job(name, kind, refs)
        # A second route to coordinator status: 20 messages, zero known children.
        write(self.archive / "unlinked.jsonl", [
            event("unlinked", i, "inter_chat_message", uuid=f"msg-{i}", issue=1, jobKind="code")
            for i in range(20)
        ] + [reply("unlinked", 20, "unlinked-reply")])

        report = self.audit("--job-status-file", self.statuses)
        self.assertEqual(report["coordinators"]["count"], 7)
        self.assertEqual(report["totals"]["sidechain_files"], 6)
        self.assertEqual(report["totals"]["sidechains"], 6)
        jobs = report["jobs"]
        self.assertEqual(jobs["by_kind"]["code"]["finished"], [
            {"sessions": 1, "issues": 1, "pull_requests": 0},
            {"sessions": 5, "issues": 1, "pull_requests": 1, "weighted_cost": 550.0},
        ])
        for kind in ("database", "documents"):
            self.assertEqual(jobs["by_kind"][kind]["finished"], [
                {"sessions": 5, "issues": 0, "pull_requests": 2, "weighted_cost": 550.0},
            ])
        for kind, issue_count, pr_count in (
            ("unknown", 0, 0), ("database", 0, 2), ("code", 1, 1),
        ):
            self.assertEqual(jobs["by_kind"][kind]["unfinished"], [
                {"sessions": 5, "issues": issue_count, "pull_requests": pr_count},
            ])
        self.assertEqual(jobs["cost_omitted"], {
            "ambiguous_links": 0, "missing_links": 1, "missing_status": 1,
        })
        self.assertEqual(jobs["unfinished_reasons"], {"abandoned": 0, "no_tracking": 1})
        without_status = self.audit()["jobs"]
        self.assertTrue(all(not group["finished"] for group in without_status["by_kind"].values()))
        self.assertEqual(without_status["cost_omitted"]["missing_status"], 6)

    def make_job(self, name, kind, refs):
        first, second, third, descendant = [f"{name}-{i}" for i in range(4)]
        write(self.archive / f"{name}.jsonl", [
            user(name, 0, SENTINELS[0], **refs),
            reply(name, 1, f"{name}-reply", [
                tool(f"{name}-spawn", "start_session", prompt=SENTINELS[2]),
            ], repo="example/shared-db" if kind == "database" else "", jobKind=kind),
            user(name, 2, [result(f"{name}-spawn", f"agentId: {first}\n{SENTINELS[3]}")]),
        ])
        write(self.archive / name / "subagents" / f"agent-{first}.jsonl", [
            reply(name, 3, f"{first}-reply", [tool(f"{first}-spawn", "start_session",
                                                  sessionId=descendant)], agentId=first),
        ])
        write(self.archive / f"{second}.jsonl", [
            reply(second, 4, f"{second}-reply", startedBy={"sessionId": name}),
        ])
        write(self.archive / f"{third}.jsonl", [
            reply(third, 5, f"{third}-reply", **{"derived-from": name}),
        ])
        write(self.archive / f"{descendant}.jsonl", [reply(descendant, 6, f"{descendant}-reply")])

    def test_job_kind_and_status_from_archive_and_shared_child(self):
        issue = {"url": "https://github.com/example/project/issues/17", "state": "closed"}
        write(self.archive / "docs-main.jsonl", [
            user("docs-main", 0, SENTINELS[0], issue=dict(issue, state="open")),
            reply("docs-main", 1, "docs-reply", [
                tool("doc-edit", "Edit", file_path="docs/guide.md"),
                tool("doc-child", "spawn_agent", linkedSessionId="child0"),
            ]),
            user("docs-main", 9, SENTINELS[0], issue=issue),
        ])
        for index in range(3):
            child = f"child{index}"
            write(self.archive / f"{child}.jsonl", [
                reply(child, 3, f"{child}-reply", parent_session_id="docs-main"),
            ])
        report = self.audit()
        self.assertEqual(report["jobs"]["by_kind"]["documents"]["finished"], [
            {"sessions": 4, "issues": 1, "pull_requests": 0, "weighted_cost": 440.0},
        ])
        write(self.archive / "second-main.jsonl", [
            user("second-main", 0, SENTINELS[0], issue=issue),
            reply("second-main", 1, "second-reply", [
                tool(f"second-child{index}", "spawn_agent", linkedSessionId=session)
                for index, session in enumerate(("child0", "child3", "child4"))
            ]),
        ])
        for index in (3, 4):
            write(self.archive / f"child{index}.jsonl", [
                reply(f"child{index}", 3, f"child{index}-reply"),
            ])
        report = self.audit()
        self.assertEqual(report["jobs"]["cost_omitted"]["ambiguous_links"], 2)
        for kind in ("documents", "unknown"):
            self.assertEqual(report["jobs"]["by_kind"][kind]["finished"], [
                {"sessions": 4, "issues": 1, "pull_requests": 0},
            ])

    def test_errors_report_counts_without_private_paths_or_malformed_content(self):
        (self.archive / "damaged.jsonl").write_text(SENTINELS[1] + "\n", encoding="utf-8")
        self.statuses.write_text(SENTINELS[3], encoding="utf-8")
        report = self.audit(self.root / "missing", "--job-status-file", self.statuses, expected_status=1)
        self.assertEqual(report["totals"]["scan_errors"], 1)
        self.assertEqual(report["totals"]["invalid_records"], 1)
        self.assertEqual(report["totals"]["status_file_errors"], 1)


if __name__ == "__main__":
    unittest.main()

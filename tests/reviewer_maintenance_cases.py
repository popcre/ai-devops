"""Synthetic maintenance contract tests, run with python or pytest."""
import copy
import datetime
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
import concurrent.futures
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("maintenance", ROOT / "tools/reviewer_maintenance.py")
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
sys.path.insert(0, str(ROOT / "tools"))
import reviewer_events as events
from bash_resolution import resolve_bash


class MaintenanceCases(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.shared = tempfile.TemporaryDirectory()
        cls.toolkit = Path(cls.shared.name)
        for args in (["init", "-q"], ["config", "user.name", "Test"], ["config", "user.email", "test@example.com"]):
            subprocess.run(["git", "-C", str(cls.toolkit), *args], check=True, capture_output=True)
        (cls.toolkit / "proof.txt").write_text("Synthetic tests, review, install and live fixture evidence.\n")
        subprocess.run(["git", "-C", str(cls.toolkit), "add", "proof.txt"], check=True, capture_output=True)
        subprocess.run(["git", "-C", str(cls.toolkit), "commit", "-qm", "fixture"], check=True, capture_output=True)
        cls.sha = subprocess.check_output(["git", "-C", str(cls.toolkit), "rev-parse", "HEAD"], text=True).strip()
        subprocess.run(["git", "-C", str(cls.toolkit), "update-ref", "refs/remotes/origin/main", cls.sha], check=True)
        (cls.toolkit / "tools").mkdir()
        (cls.toolkit / "bin").mkdir()
        for name in ("reviewer_event_guard.sh", "reviewer_events.py", "reviewer_maintenance.py"):
            shutil.copyfile(ROOT / "tools" / name, cls.toolkit / "tools" / name)
        recorder = cls.toolkit / "bin/ai-reviewer-issue"
        recorder.write_text('''#!/usr/bin/env bash
VERSION="synthetic"
set -euo pipefail
[ "${1:-}" = "record" ] || exit 2
exec "@PYTHON@" - "$@" <<'PY'
import json, os, sys
args = sys.argv[1:]
state = json.load(open(args[args.index("--lifecycle-state") + 1]))
issue_id = "synthetic-recorded"
directory = os.path.join(os.environ["AI_REVIEWER_ISSUE_DIR"], issue_id)
os.makedirs(directory, exist_ok=True)
json.dump({"schema_version": 3, "id": issue_id, "provider": state["provider"],
           "join": {"run_id": state.get("run_id") or None, "caller": state.get("caller") or "",
                    "event_sha256": state["event_sha256"]},
           "repository": {"root": state["repository_root"], "head": state["head"]},
           "evidence": {"complete_matching_review_reports_captured": 0,
                        "recent_provider_logs_captured": 0}},
          open(os.path.join(directory, "issue.json"), "w"))
print("ai-reviewer-issue: recorded " + issue_id)
PY
'''.replace("@PYTHON@", Path(sys.executable).as_posix()), newline="\n")
        cls.wrapper = cls.toolkit / "bin/event-fixture"
        cls.wrapper.write_text('''#!/usr/bin/env bash
set -euo pipefail
self="$(readlink -f "${BASH_SOURCE[0]}")"
source "$(dirname "$self")/../tools/reviewer_event_guard.sh"
reviewer_event_guard "$1" "$self" "$@"
shift
case "$1" in
  stream) cat; printf 'synthetic stderr\\n' >&2; exit 7;;
  ok) exit 0;;
  unpublished) reviewer_event_evidence require-report antigravity; exit 7;;
  unpublished-ok) reviewer_event_evidence require-report antigravity; exit 0;;
  secret-env) [ -n "${PROVIDER_TEST_SECRET:-}" ]; exit 4;;
  signal) trap 'exit 44' TERM INT; printf '%s\\n' "$$" > "$SIGNAL_READY"; while true; do sleep 0.1; done;;
esac
''')
        resolved_bash, msys_bin = resolve_bash()
        if msys_bin:
            os.environ["PATH"] = os.pathsep.join([os.environ["PATH"], msys_bin])
        cls.bash = os.environ.get("AI_REVIEWER_BASH") or resolved_bash
        if os.name == "nt" and os.environ.get("AI_REVIEWER_BASH"):
            cls.bash = str(m.physical(cls.bash))

    @classmethod
    def tearDownClass(cls):
        cls.shared.cleanup()

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.ledger = self.root / "events.jsonl"
        self.config = {"providers": ["antigravity", "muse"], "sources": [
            {"root": str(self.root), "file": "events.jsonl", "kind": "jsonl", "adapter": "invocations"}], "blockers": []}
        self.engine = m.Maintenance(self.toolkit, self.root / "issues", self.config)
        self.proof = self.root / "completion-proof.json"
        self.proof.write_text(json.dumps({"repair_commit": self.sha, **{k: "proof.txt" for k in
                              ("tests", "independent_review", "installation", "live", "legacy_audit")}}))

    def write(self, event):
        with self.ledger.open("ab") as output:
            output.write(json.dumps(event).encode() + b"\n")

    def invocation(self, rid="run-1", code=1, provider="antigravity", finish=True, owner_pid=None):
        row = {"schema_version": 1, "provider": provider, "event": "started", "run_id": rid,
               "repo": str(self.toolkit), "head": self.sha, "caller": "codex", "timestamp": "same-time"}
        if owner_pid is not None:
            row["owner_pid"] = owner_pid
        self.write(row)
        if finish:
            self.write({**row, "event": "finished", "exit_code": code})
        return row

    def nondefect(self, record, reason="expected-refusal"):
        for c in record["candidates"]:
            self.engine.outcome(record["id"], c["id"], reason=reason, evidence="proof.txt")

    def complete(self, record):
        return self.engine.complete(record["id"], self.proof)

    def issue(self, candidate, status=None):
        issue_id = "synthetic-issue"
        directory = self.engine.issues / issue_id
        directory.mkdir(parents=True)
        (directory / "issue.json").write_text(json.dumps({"schema_version": 3, "id": issue_id, "provider": "antigravity",
            "join": {"run_id": "run-1", "caller": "codex"}, "repository": {"root": str(self.toolkit), "head": self.sha}}))
        if status:
            (directory / "resolutions").mkdir()
            (directory / "resolutions/1.json").write_text(json.dumps({"schema_version": 1, "status": status,
                "repair_commits": [self.sha], "evidence": ["proof.txt"]}))
        return issue_id

    def test_first_and_empty_round(self):
        record = self.engine.start()
        self.assertIsNone(record["parent"])
        self.assertEqual(record["candidates"], [])
        self.assertEqual(self.complete(record)["status"], "completed")

    def test_resume_is_explicit_and_immutable(self):
        record = self.engine.start()
        with self.assertRaises(m.Blocked):
            self.engine.start()
        self.assertEqual(self.engine.start(record["id"]), record)

    def test_exact_boundary_equal_timestamps_and_late_append(self):
        self.invocation()
        first = self.engine.start()
        self.invocation("run-2")
        self.assertEqual(len(first["candidates"]), 1)
        self.nondefect(first)
        self.complete(first)
        second = self.engine.start()
        self.assertEqual(len(second["candidates"]), 1)
        self.assertNotEqual(first["candidates"][0]["id"], second["candidates"][0]["id"])
        source = str(m.physical(self.ledger))
        self.assertEqual(second["sources"][source]["lower"], first["sources"][source]["upper"])

    def test_success_is_not_a_failure(self):
        self.invocation(code=0)
        self.assertFalse(self.engine.start()["candidates"])

    def test_partial_line_can_be_completed_before_retry(self):
        self.ledger.write_bytes(b'{"schema_version":1')
        with self.assertRaisesRegex(m.Blocked, "unterminated"):
            self.engine.start()
        self.ledger.write_bytes(b"")
        self.invocation()
        self.assertEqual(len(self.engine.start()["candidates"]), 1)

    def test_invalid_json_cannot_publish_start(self):
        self.ledger.write_bytes(b"{bad}\n")
        with self.assertRaisesRegex(m.Blocked, "invalid invocation"):
            self.engine.start()
        self.assertFalse(list(self.engine.directory.glob("*.started.json")))

    def test_unknown_source_shape_cannot_publish_start(self):
        self.write({"schema_version": 99})
        with self.assertRaises(m.Blocked):
            self.engine.start()

    def test_replacement_blocks_even_identical_bytes(self):
        self.invocation()
        record = self.engine.start()
        data = self.ledger.read_bytes()
        self.ledger.rename(self.root / "old.jsonl")
        self.ledger.write_bytes(data)
        with self.assertRaisesRegex(m.Blocked, "replaced|rotated"):
            self.complete(record)

    def test_truncation_blocks(self):
        self.invocation()
        record = self.engine.start()
        self.ledger.write_bytes(b"")
        with self.assertRaisesRegex(m.Blocked, "truncated"):
            self.complete(record)

    def test_disappearance_blocks(self):
        self.invocation()
        record = self.engine.start()
        self.ledger.unlink()
        with self.assertRaisesRegex(m.Blocked, "disappeared"):
            self.complete(record)

    def test_digest_mismatch_blocks_same_size_rewrite(self):
        self.invocation()
        record = self.engine.start()
        self.ledger.write_bytes(self.ledger.read_bytes().replace(b"same-time", b"evil-time"))
        with self.assertRaisesRegex(m.Blocked, "continuity"):
            self.complete(record)

    def test_unreadable_source_blocks(self):
        self.ledger.write_bytes(b"")
        self.ledger.chmod(0)
        self.addCleanup(self.ledger.chmod, 0o600)
        if os.name == "nt":
            self.skipTest("POSIX mode-bit denial; Windows access is governed by ACLs")
        with self.assertRaisesRegex(m.Blocked, "unreadable"):
            self.engine.start()

    def symlink(self, source, target, directory=False):
        try:
            source.symlink_to(target, target_is_directory=directory)
        except OSError:
            self.skipTest("native symlink permission unavailable")

    def test_linked_source_refused(self):
        outside = self.root / "outside"
        outside.write_bytes(b"")
        self.symlink(self.ledger, outside)
        with self.assertRaisesRegex(m.Blocked, "linked path"):
            self.engine.start()

    def test_linked_checkpoint_destination_refused(self):
        outside = self.root / "outside"
        outside.mkdir()
        self.engine.issues.mkdir()
        self.symlink(self.engine.directory, outside, True)
        with self.assertRaisesRegex(m.Blocked, "linked path"):
            self.engine.start()
        self.assertFalse(list(outside.iterdir()))

    def test_candidate_ids_deterministic(self):
        self.invocation()
        first = self.engine.start()
        another = m.Maintenance(self.toolkit, self.root / "other-issues", self.config).start()
        self.assertEqual(first["candidates"], another["candidates"])

    def test_duplicate_event_refused_instead_of_choosing_one(self):
        row = self.invocation()
        self.write(row)
        with self.assertRaisesRegex(m.Blocked, "duplicate"):
            self.engine.start()

    def test_every_candidate_needs_classification(self):
        self.invocation()
        record = self.engine.start()
        with self.assertRaisesRegex(m.Blocked, "unclassified"):
            self.complete(record)
        self.assertIsNone(self.engine.show()["last_completed"])

    def test_unknown_nondefect_reason_refused(self):
        self.invocation()
        record = self.engine.start()
        with self.assertRaises(m.Blocked):
            self.nondefect(record, "ignore")

    def test_nondefect_requires_evidence(self):
        self.invocation()
        record = self.engine.start()
        with self.assertRaises(m.Blocked):
            self.engine.outcome(record["id"], record["candidates"][0]["id"], reason="expected-refusal")

    def test_evidence_unavailable_requires_provenance_and_terminal_carry_forward(self):
        self.invocation()
        record = self.engine.start()
        candidate = record["candidates"][0]
        with self.assertRaisesRegex(m.Blocked, "explicit carry-forward"):
            self.engine.outcome(record["id"], candidate["id"], reason="evidence-unavailable",
                                evidence="proof.txt")
        self.engine.outcome(record["id"], candidate["id"], reason="evidence-unavailable",
                            evidence="proof.txt", carry="proof.txt")
        completed = self.complete(record)
        outcome = completed["outcomes"][0]
        self.assertEqual(outcome["reason"], "evidence-unavailable")
        self.assertIn("carry_forward", outcome)
        self.assertEqual(completed["carry_forward"], [])
        self.assertEqual(self.engine.start()["candidates"], [])

    def test_conflicting_outcome_refused(self):
        self.invocation()
        record = self.engine.start()
        self.nondefect(record)
        self.nondefect(record)
        with self.assertRaisesRegex(m.Blocked, "conflicting"):
            self.nondefect(record, "quota-exhaustion")

    def test_open_incident_blocks_checkpoint(self):
        self.invocation()
        record = self.engine.start()
        cid = record["candidates"][0]["id"]
        iid = self.issue(record["candidates"][0])
        self.engine.outcome(record["id"], cid, issue_id=iid)
        with self.assertRaisesRegex(m.Blocked, "remains open"):
            self.complete(record)

    def test_exact_join_and_resolved_incident_remain_in_place(self):
        self.invocation()
        record = self.engine.start()
        iid = self.issue(record["candidates"][0], "resolved")
        original = (self.engine.issues / iid / "issue.json").read_bytes()
        self.engine.outcome(record["id"], record["candidates"][0]["id"], issue_id=iid)
        self.complete(record)
        self.assertEqual(original, (self.engine.issues / iid / "issue.json").read_bytes())

    def test_wrong_provider_and_exact_join_refused(self):
        self.invocation()
        record = self.engine.start()
        candidate = record["candidates"][0]
        iid = self.issue(candidate)
        path = self.engine.issues / iid / "issue.json"
        original = json.loads(path.read_text())
        for changed in ({**original, "provider": "muse"}, {**original, "join": {"run_id": "nearby"}}):
            path.write_text(json.dumps(changed))
            with self.assertRaises(m.Blocked):
                self.engine.outcome(record["id"], candidate["id"], issue_id=iid)

    def test_partial_requires_explicit_carry_forward(self):
        self.invocation()
        record = self.engine.start()
        iid = self.issue(record["candidates"][0], "partially-resolved")
        self.engine.outcome(record["id"], record["candidates"][0]["id"], issue_id=iid)
        with self.assertRaisesRegex(m.Blocked, "carry-forward"):
            self.complete(record)

    def test_partial_carried_into_next_round(self):
        self.invocation()
        record = self.engine.start()
        iid = self.issue(record["candidates"][0], "partially-resolved")
        self.engine.outcome(record["id"], record["candidates"][0]["id"], issue_id=iid,
                            carry="proof.txt", evidence="proof.txt")
        self.complete(record)
        self.assertEqual(self.engine.start()["candidates"], record["candidates"])

    def test_ongoing_call_is_carried_until_terminal_event(self):
        row = self.invocation(finish=False)
        record = self.engine.start()
        self.nondefect(record, "in-progress")
        self.complete(record)
        second = self.engine.start()
        self.assertEqual(len(second["candidates"]), 1)
        self.nondefect(second, "in-progress")
        self.complete(second)
        self.write({**row, "event": "finished", "exit_code": 0})
        self.assertFalse(self.engine.start()["candidates"])

    def test_atomic_write_failure_preserves_previous_boundary(self):
        first = self.engine.start()
        self.complete(first)
        second = self.engine.start()
        with patch.object(m.os, "link", side_effect=OSError("synthetic disk failure")):
            with self.assertRaises(OSError):
                self.complete(second)
        self.assertEqual(self.engine.show()["last_completed"], first["id"])
        self.assertEqual(self.engine.show()["active_round"], second["id"])

    def test_repeated_completion_is_idempotent(self):
        record = self.engine.start()
        self.assertEqual(self.complete(record), self.complete(record))
        self.assertEqual(len(list(self.engine.directory.glob("*.completed.json"))), 1)

    def test_missing_or_unmerged_completion_proof_refused(self):
        record = self.engine.start()
        self.proof.write_text(json.dumps({"repair_commit": self.sha}))
        with self.assertRaises(m.Blocked):
            self.complete(record)

    def test_corrupt_resolution_commit_refused(self):
        self.invocation()
        record = self.engine.start()
        iid = self.issue(record["candidates"][0], "resolved")
        path = self.engine.issues / iid / "resolutions/1.json"
        resolution = json.loads(path.read_text())
        resolution["repair_commits"] = ["0" * 40]
        path.write_text(json.dumps(resolution))
        self.engine.outcome(record["id"], record["candidates"][0]["id"], issue_id=iid)
        with self.assertRaises(m.Blocked):
            self.complete(record)

    def test_schema_rejects_missing_boundaries_and_duplicate_outcomes(self):
        record = self.engine.start()
        m.validate_round(record)
        for field in ("sources", "candidates", "configuration_sha256", "blockers"):
            bad = copy.deepcopy(record)
            del bad[field]
            with self.assertRaises(m.Blocked):
                m.validate_round(bad)
        bad = {**record, "status": "completed"}
        with self.assertRaises(m.Blocked):
            m.validate_round(bad)

    def test_writer_contention_is_visible(self):
        with m.locked(self.engine.directory):
            with self.assertRaisesRegex(m.Blocked, "busy"):
                self.engine.start()

    def test_concurrent_starters_publish_exactly_one_round(self):
        def start(_):
            try:
                return self.engine.start()
            except m.Blocked:
                return None
        with concurrent.futures.ThreadPoolExecutor(max_workers=3) as workers:
            results = list(workers.map(start, range(3)))
        self.assertEqual(sum(r is not None for r in results), 1)
        self.assertEqual(len(list(self.engine.directory.glob("*.started.json"))), 1)

    def test_concurrent_completers_publish_once(self):
        record = self.engine.start()
        def complete(_):
            try:
                return self.complete(record)
            except m.Blocked:
                return None
        with concurrent.futures.ThreadPoolExecutor(max_workers=3) as workers:
            results = list(workers.map(complete, range(3)))
        self.assertTrue(any(r is not None for r in results))
        self.assertEqual(len(list(self.engine.directory.glob("*.completed.json"))), 1)

    def test_existing_open_incident_cannot_be_skipped_at_first_boundary(self):
        iid = self.issue({}, None)
        record = self.engine.start()
        self.assertEqual(record["candidates"][0]["existing_issue_id"], iid)
        with self.assertRaises(m.Blocked):
            self.nondefect(record)
        self.engine.outcome(record["id"], record["candidates"][0]["id"], issue_id=iid)
        with self.assertRaisesRegex(m.Blocked, "remains open"):
            self.complete(record)

    def test_carry_can_be_appended_after_incident_link(self):
        self.invocation()
        record = self.engine.start()
        candidate = record["candidates"][0]
        iid = self.issue(candidate, "partially-resolved")
        self.engine.outcome(record["id"], candidate["id"], issue_id=iid)
        self.engine.carry(record["id"], candidate["id"], "proof.txt", "proof.txt")
        self.complete(record)
        self.assertEqual(self.engine.start()["candidates"], record["candidates"])

    def test_first_completion_requires_legacy_audit(self):
        record = self.engine.start()
        proof = json.loads(self.proof.read_text())
        del proof["legacy_audit"]
        self.proof.write_text(json.dumps(proof))
        with self.assertRaises(m.Blocked):
            self.complete(record)

    def test_show_reports_all_unclassified_candidates(self):
        self.invocation("run-1")
        self.invocation("run-2")
        self.engine.start()
        report = self.engine.show()
        self.assertEqual(report["counts"]["unclassified"], 2)
        self.assertEqual(len(report["blockers"]), 2)

    def test_changed_classification_evidence_blocks(self):
        self.invocation()
        record = self.engine.start()
        evidence = self.root / "evidence.txt"
        evidence.write_text("Original observation")
        self.engine.outcome(record["id"], record["candidates"][0]["id"], reason="expected-refusal", evidence=str(evidence))
        evidence.write_text("Changed observation")
        with self.assertRaisesRegex(m.Blocked, "evidence changed"):
            self.complete(record)

    def test_scoreboard_crosscheck_and_duplicate_suppression(self):
        self.config["sources"][0].pop("adapter")
        self.engine = m.Maintenance(self.toolkit, self.root / "issues", self.config)
        row = {"schema_version": 2, "provider": "antigravity", "verdict": "BLOCKED", "failure_class": "empty-report",
               "repo": str(self.toolkit), "head": self.sha, "run_id": "run-1", "caller": "codex"}
        self.write(row)
        self.write(row)
        self.assertEqual(len(self.engine.start()["candidates"]), 1)

    def test_missing_boundary_schema_is_refused(self):
        record = self.engine.start()
        del record["sources"][str(m.physical(self.ledger))]["upper"]
        with self.assertRaises(m.Blocked):
            m.validate_round(record)

    def test_unsupported_provider_blocks_completion(self):
        self.config["blockers"] = ["unsupported source: future-provider"]
        self.engine = m.Maintenance(self.toolkit, self.root / "issues", self.config)
        record = self.engine.start()
        with self.assertRaisesRegex(m.Blocked, "unsupported"):
            self.complete(record)

    def test_private_fields_are_not_copied(self):
        row = self.invocation(finish=False)
        self.write({**row, "event": "finished", "exit_code": 1, "prompt": "DO_NOT_COPY",
                    "credential": "DO_NOT_COPY", "command": "DO_NOT_COPY"})
        record = self.engine.start()
        self.assertNotIn("DO_NOT_COPY", json.dumps(record))
        self.assertNotIn("DO_NOT_COPY", json.dumps(self.engine.show()))

    def guard(self, provider="antigravity", operation="ok", **kwargs):
        env = {**os.environ, "AI_REVIEW_EVENT_DIR": str(self.root), "AI_ANTIGRAVITY_CALLER": "codex"}
        env.update(kwargs.pop("env", {}))
        return subprocess.run([self.bash, str(self.wrapper), provider, operation], env=env,
                              cwd=self.toolkit, capture_output=True, text=True, timeout=30, **kwargs)

    def test_explicit_home_or_state_does_not_require_windows_profile_discovery(self):
        for setting, base in (({"HOME": str(self.root)}, self.root / ".local/state/ai-devops"),
                              ({"AI_REVIEWER_STATE_BASE": str(self.root)}, self.root)):
            with self.subTest(setting=setting), patch.dict(os.environ, setting, clear=True), \
                    patch.object(Path, "home", side_effect=RuntimeError("No Windows profile")):
                expected = m.physical(base / "reviewer-events")
                self.assertEqual(events.location(), expected)
                self.assertEqual(m.configuration(ROOT)["sources"][0]["root"], str(expected))
        with patch.dict(os.environ, {"AI_REVIEW_EVENT_DIR": str(self.root)}, clear=True), \
                patch.object(Path, "home", side_effect=RuntimeError("No Windows profile")):
            self.assertEqual(events.location(), m.physical(self.root))

    def test_maintenance_configuration_retains_inactive_known_providers(self):
        registry_path = ROOT / "config/reviewer-registry.json"
        registry = json.loads(registry_path.read_text())
        expected = sorted(registry["providers"])
        original = m.configuration(ROOT)
        self.assertEqual(original["providers"], expected)
        changed = copy.deepcopy(registry)
        for provider in changed["providers"].values():
            provider["registry_state"] = "absent"
        with patch.object(m, "read_json", side_effect=lambda path:
                          changed if Path(path).name == "reviewer-registry.json" else json.loads(Path(path).read_text())):
            inactive = m.configuration(ROOT)
        self.assertEqual(inactive["providers"], expected)
        self.assertEqual(m.digest(m.encoded(inactive)), m.digest(m.encoded(original)))
        inactive["sources"] = self.config["sources"]
        self.engine = m.Maintenance(self.toolkit, self.root / "issues", inactive)
        self.invocation(provider="muse")
        self.assertEqual(self.engine.start()["candidates"][0]["provider"], "muse")

    def test_failed_publication_still_records_exact_terminal_exit(self):
        result = self.guard(operation="unpublished")
        self.assertEqual(result.returncode, 7)
        rows = [json.loads(line) for line in self.ledger.read_text().splitlines()
                if json.loads(line).get("event") in {"started", "finished"}]
        self.assertEqual([row["event"] for row in rows], ["started", "finished"])
        self.assertEqual(rows[-1]["exit_code"], 7)
        self.assertEqual(rows[-1]["evidence_state"], "publication-incomplete")
        self.assertEqual(rows[-1]["evidence_references"], [])
        with self.assertRaises(events.Blocked):
            events.verify_reports(self.root, "antigravity", rows[-1]["run_id"])

    def test_zero_wrapper_exit_cannot_hide_missing_evidence_from_maintenance(self):
        result = self.guard(operation="unpublished-ok")
        self.assertEqual(result.returncode, 1)
        rows = [json.loads(line) for line in self.ledger.read_text().splitlines()]
        self.assertEqual(rows[-1]["exit_code"], 1)
        self.assertEqual(rows[-1]["wrapper_exit_code"], 0)
        self.assertEqual(rows[-1]["evidence_state"], "publication-incomplete")
        self.assertEqual(len(self.engine.start()["candidates"]), 1)

    def test_guard_preserves_stdin_stdout_stderr_exit(self):
        result = self.guard(operation="stream", input="unchanged input\n")
        self.assertEqual(result.returncode, 7, result.stderr)
        self.assertEqual(result.stdout, "unchanged input\n")
        self.assertEqual(result.stderr, "synthetic stderr\n")
        rows = [json.loads(line) for line in self.ledger.read_text().splitlines()
                if json.loads(line).get("event") in {"started", "finished"}]
        self.assertEqual([r["event"] for r in rows], ["started", "finished"])
        self.assertEqual(rows[-1]["exit_code"], 7)

    def test_guard_all_registered_providers_have_durable_outcomes(self):
        providers = json.loads((ROOT / "config/reviewer-registry.json").read_text())["providers"]
        for provider in providers:
            result = self.guard(provider)
            self.assertEqual(result.returncode, 0, result.stderr)
        rows = [json.loads(line) for line in self.ledger.read_text().splitlines()
                if json.loads(line).get("event") in {"started", "finished"}]
        self.assertEqual({r["provider"] for r in rows}, set(providers))
        self.assertEqual(len(rows), 2 * len(providers))

    def test_guard_concurrent_writers_preserve_all_events(self):
        with concurrent.futures.ThreadPoolExecutor(max_workers=3) as workers:
            results = list(workers.map(lambda _: self.guard(), range(3)))
        self.assertTrue(all(r.returncode == 0 for r in results), [r.stderr for r in results])
        self.assertEqual(len(self.ledger.read_text().splitlines()), 6)

    def test_guard_no_secrets_in_events(self):
        result = self.guard(operation="secret-env", env={"PROVIDER_TEST_SECRET": "DO_NOT_COPY"})
        self.assertEqual(result.returncode, 4, result.stderr)
        self.assertNotIn("DO_NOT_COPY", self.ledger.read_text())

    def test_guard_forwards_cancellation_to_owned_wrapper(self):
        env = {**os.environ, "AI_REVIEW_EVENT_DIR": str(self.root), "SIGNAL_READY": str(self.root / "ready")}
        command = '''env --default-signal=INT "$1" "$2" antigravity signal & job=$!
trap 'kill -TERM "$job" 2>/dev/null || true' EXIT
for attempt in $(seq 1 200); do [ ! -f "$SIGNAL_READY" ] || break; sleep 0.05; done
[ -f "$SIGNAL_READY" ] || exit 99
kill -TERM "$job"
wait "$job"
'''
        result = subprocess.run([self.bash, "-c", command, "fixture",
                                 "/usr/bin/bash" if os.name == "nt" else self.bash, str(self.wrapper)],
                                cwd=self.toolkit, env=env, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 44, result.stderr)
        rows = [json.loads(line) for line in self.ledger.read_text().splitlines()]
        self.assertEqual(rows[-1]["exit_code"], 44)
        self.assertEqual(rows[-1]["provenance"]["signal"], "TERM")
        self.assertEqual(rows[-1]["provenance"]["source"], "os-signal")
        self.assertEqual(rows[-1]["provenance"]["actor_class"], "unknown")
        self.assertIsNone(rows[-1]["provenance"]["paid_work_may_exist"])

    def evidence_fixture(self):
        rid = "a" * 32
        self.invocation(rid=rid, finish=False)
        checkout = self.root / "disposable-checkout"
        checkout.mkdir()
        report = checkout / "report.md"
        report.write_text("## Verdict\nSynthetic completed reviewer analysis.\n", encoding="utf-8")
        events.require_report(self.root, "antigravity", rid)
        return rid, checkout, report

    def test_evidence_survives_disposable_checkout_removal(self):
        rid, checkout, report = self.evidence_fixture()
        reference = events.publish_report(self.root, "antigravity", rid, report,
                                         {"last_proven_provider_state": "completed"})
        shutil.rmtree(checkout)
        self.assertEqual(events.verify_reports(self.root, "antigravity", rid), [reference["reference"]])
        self.assertNotIn(str(checkout), json.dumps(reference))
        self.assertEqual(len(list((self.root / "evidence" / rid).glob("*.report.json"))), 1)

    def test_evidence_publication_failure_keeps_response_and_blocks_cleanup(self):
        rid, _, report = self.evidence_fixture()
        original = report.read_bytes()
        with patch.object(os, "link", side_effect=OSError("synthetic publication failure")):
            with self.assertRaises(OSError):
                events.publish_report(self.root, "antigravity", rid, report)
        self.assertEqual(report.read_bytes(), original)
        with self.assertRaisesRegex(events.Blocked, "cleanup and replay refused"):
            events.verify_reports(self.root, "antigravity", rid)
        self.assertEqual(list((self.root / "evidence" / rid).glob("*.report.json")), [])

    def test_evidence_concurrent_publication_is_idempotent(self):
        rid, _, report = self.evidence_fixture()
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as workers:
            results = list(workers.map(lambda _: events.publish_report(self.root, "antigravity", rid, report), range(2)))
        self.assertEqual(results[0], results[1])
        self.assertEqual(events.verify_reports(self.root, "antigravity", rid), [results[0]["reference"]])

    def test_local_finalization_links_original_without_rewriting_it(self):
        original = "b" * 32
        self.invocation(rid=original)
        rid, _, report = self.evidence_fixture()
        rows = [json.loads(line) for line in self.ledger.read_text().splitlines()]
        rows[-1]["operation"] = "local-finalization"
        self.ledger.write_text("".join(json.dumps(row) + "\n" for row in rows))
        before = self.ledger.read_bytes()
        reference = events.publish_report(self.root, "antigravity", rid, report,
                                         {"original_invocation_id": original})
        self.assertEqual(events.verify_reports(self.root, "antigravity", rid), [reference["reference"]])
        self.assertEqual(self.ledger.read_bytes(), before)
        path = self.root / "evidence" / rid / (reference["report_sha256"] + ".report.json")
        self.assertEqual(json.loads(path.read_text())["original_invocation_id"], original)

    def test_ordinary_invocation_cannot_claim_recovery_link(self):
        original = "b" * 32
        self.invocation(rid=original)
        rid, _, report = self.evidence_fixture()
        with self.assertRaisesRegex(events.Blocked, "identity changed"):
            events.publish_report(self.root, "antigravity", rid, report, {"original_invocation_id": original})

    def test_owned_sandbox_refuses_removal_until_report_is_durable(self):
        rid, checkout, report = self.evidence_fixture()
        marker = checkout / ".ai-review-sandbox"
        marker.write_text(str(self.toolkit) + "\nsource_digest=synthetic\nevidence_format=1\n")
        with patch.object(events, "git_value", return_value=self.sha):
            events.bind_sandbox(self.root, "antigravity", rid, checkout)
        with self.assertRaisesRegex(events.Blocked, "cleanup and replay refused"):
            events.verify_sandbox(self.root, checkout)
        events.publish_report(self.root, "antigravity", rid, report)
        self.assertEqual(len(events.verify_sandbox(self.root, checkout)), 1)

    def test_code_only_sandbox_keeps_sealed_marker_and_owns_reports_in_host_sidecar(self):
        rid, checkout, report = self.evidence_fixture()
        marker = checkout / ".ai-review-sandbox"
        sealed = {"schema_version": 1, "mode": "code-only", "source_id": "a" * 64,
                  "export_head": self.sha}
        marker.write_text(json.dumps(sealed, sort_keys=True) + "\n")
        marker_bytes = marker.read_bytes()
        owner_file = checkout.with_name(checkout.name + ".owners.json")
        owner_file.write_text(json.dumps({"schema_version": 1, "mode": "code-only",
                                          "marker_sha256": events.digest(marker_bytes),
                                          "source_id": sealed["source_id"],
                                          "export_head": sealed["export_head"],
                                          "review_source": str(self.toolkit), "owners": []}) + "\n")
        with patch.object(events, "git_value", return_value=self.sha):
            events.bind_sandbox(self.root, "antigravity", rid, checkout)
        self.assertEqual(marker.read_bytes(), marker_bytes)
        self.assertEqual(json.loads(owner_file.read_text())["owners"], ["antigravity:" + rid])
        with self.assertRaisesRegex(events.Blocked, "cleanup and replay refused"):
            events.verify_sandbox(self.root, checkout)
        events.publish_report(self.root, "antigravity", rid, report)
        self.assertEqual(len(events.verify_sandbox(self.root, checkout)), 1)
        owner_file.unlink()
        with self.assertRaisesRegex(events.Blocked, "sidecar is missing"):
            events.verify_sandbox(self.root, checkout)
        owner_file.write_text(json.dumps({"schema_version": 1, "mode": "code-only",
                                          "marker_sha256": "0" * 64,
                                          "source_id": sealed["source_id"],
                                          "export_head": sealed["export_head"],
                                          "review_source": str(self.toolkit),
                                          "owners": ["antigravity:" + rid]}) + "\n")
        with self.assertRaisesRegex(events.Blocked, "binding differs"):
            events.verify_sandbox(self.root, checkout)

    def test_standalone_and_legacy_sandbox_ownership_are_distinct(self):
        checkout = self.root / "sandbox"
        checkout.mkdir()
        marker = checkout / ".ai-review-sandbox"
        marker.write_text(str(self.toolkit) + "\nevidence_format=1\n")
        self.assertEqual(events.verify_sandbox(self.root, checkout), [])
        marker.write_text(str(self.toolkit) + "\nsource_digest=legacy\n")
        with self.assertRaisesRegex(events.Blocked, "reconcile"):
            events.verify_sandbox(self.root, checkout)

    def test_sandbox_binding_rejects_another_source_even_at_same_head(self):
        rid, checkout, _ = self.evidence_fixture()
        (checkout / ".ai-review-sandbox").write_text(str(self.root) + "\nevidence_format=1\n")
        with patch.object(events, "git_value", return_value=self.sha):
            with self.assertRaisesRegex(events.Blocked, "source"):
                events.bind_sandbox(self.root, "antigravity", rid, checkout)

    def test_sandbox_head_mismatch_names_moved_source_head(self):
        # shared-db#2829: the refusal stays, but it must name which side moved.
        rid, checkout, _ = self.evidence_fixture()
        (checkout / ".ai-review-sandbox").write_text(str(self.toolkit) + "\nevidence_format=1\n")
        with patch.object(events, "git_value", return_value="f" * 40):
            with self.assertRaisesRegex(events.Blocked,
                                        r"(?s)head differs from invocation.*source now f{40}.*HEAD moved after the review started"):
                events.bind_sandbox(self.root, "antigravity", rid, checkout)
        self.assertNotIn("antigravity:" + rid, (checkout / ".ai-review-sandbox").read_text())

    def test_sandbox_head_mismatch_with_unmoved_source_blames_snapshot(self):
        rid, checkout, _ = self.evidence_fixture()
        (checkout / ".ai-review-sandbox").write_text(str(self.toolkit) + "\nevidence_format=1\n")
        heads = iter(["f" * 40, self.sha])
        with patch.object(events, "git_value", side_effect=lambda *a: next(heads)):
            with self.assertRaisesRegex(events.Blocked, r"sandbox snapshot is at the wrong commit"):
                events.bind_sandbox(self.root, "antigravity", rid, checkout)

    def test_matching_sandbox_head_never_runs_mismatch_diagnosis(self):
        rid, checkout, _ = self.evidence_fixture()
        (checkout / ".ai-review-sandbox").write_text(str(self.toolkit) + "\nevidence_format=1\n")
        with patch.object(events, "git_value", return_value=self.sha), \
                patch.object(events, "head_mismatch_detail", side_effect=AssertionError("diagnosed on match")):
            events.bind_sandbox(self.root, "antigravity", rid, checkout)
        self.assertIn("antigravity:" + rid, (checkout / ".ai-review-sandbox").read_text())

    def test_sandbox_retains_every_followup_invocation_owner(self):
        rid, checkout, report = self.evidence_fixture()
        (checkout / ".ai-review-sandbox").write_text(str(self.toolkit) + "\nevidence_format=1\n")
        with patch.object(events, "git_value", return_value=self.sha):
            events.bind_sandbox(self.root, "antigravity", rid, checkout)
        events.publish_report(self.root, "antigravity", rid, report)
        next_id = "c" * 32
        self.invocation(rid=next_id, finish=False)
        events.require_report(self.root, "antigravity", next_id)
        with patch.object(events, "git_value", return_value=self.sha):
            events.bind_sandbox(self.root, "antigravity", next_id, checkout)
        with self.assertRaises(events.Blocked):
            events.verify_sandbox(self.root, checkout)
        events.publish_report(self.root, "antigravity", next_id, report)
        self.assertEqual(len(events.verify_sandbox(self.root, checkout)), 2)

    def legacy_sandbox_fixture(self):
        sandbox = self.root / "legacy-sandbox"
        sandbox.mkdir()
        (sandbox / ".ai-review-sandbox").write_text(str(self.toolkit) + "\nsource_digest=legacy\n")
        (sandbox / "AI-REVIEW-SANDBOX.md").write_text("Snapshot tag: glm-codex-test\n")
        meta = self.root / "legacy-meta.json"
        meta.write_text(json.dumps({"repo": str(self.toolkit), "review_dir": str(sandbox), "name": "test",
                                    "caller": "codex", "opencode_session_id": "synthetic-session", "head": self.sha}))
        report = self.root / "glm-test-original.md"
        report.write_text(f"# GLM review\n| repository | {self.toolkit} |\n| session id | `synthetic-session` |\n\nSynthetic result.\n")
        return sandbox, meta, report

    def test_legacy_exact_session_reconciliation_unlocks_only_saved_evidence(self):
        sandbox, meta, report = self.legacy_sandbox_fixture()
        result = events.reconcile_sandbox(self.root, "glm", sandbox, meta, [report])
        self.assertEqual(result["historical_source_authorization"], "unknown")
        report.unlink()
        self.assertEqual(len(events.verify_sandbox(self.root, sandbox)), 1)
        row = events.invocation(self.root, "glm", result["run_id"])
        self.assertEqual(row["operation"], "local-reconciliation")
        self.assertEqual(row["head"], "")

    def test_legacy_reconciliation_refuses_wrong_session_without_relabeling_marker(self):
        sandbox, meta, report = self.legacy_sandbox_fixture()
        before = (sandbox / ".ai-review-sandbox").read_bytes()
        report.write_text(report.read_text().replace("synthetic-session", "another-session"))
        with self.assertRaises(events.Blocked):
            events.reconcile_sandbox(self.root, "glm", sandbox, meta, [report])
        self.assertEqual((sandbox / ".ai-review-sandbox").read_bytes(), before)

    def test_legacy_reconciliation_recovers_crash_after_marker_publication_idempotently(self):
        sandbox, meta, report = self.legacy_sandbox_fixture()
        result = events.reconcile_sandbox(self.root, "glm", sandbox, meta, [report])
        rows = [json.loads(line) for line in self.ledger.read_text().splitlines()]
        self.ledger.write_text("".join(json.dumps(row) + "\n" for row in rows if row["event"] != "finished"))
        again = events.reconcile_sandbox(self.root, "glm", sandbox, meta, [report])
        self.assertTrue(again["already_reconciled"])
        events.reconcile_sandbox(self.root, "glm", sandbox, meta, [report])
        rows = [json.loads(line) for line in self.ledger.read_text().splitlines()]
        self.assertEqual(len([row for row in rows if row["event"] == "finished"]), 1)
        self.assertEqual(rows[-1]["run_id"], result["run_id"])

    def test_stale_source_finalization_preserves_original_head_without_authorizing_current_head(self):
        original = "b" * 32
        self.invocation(rid=original)
        rid, _, report = self.evidence_fixture()
        rows = [json.loads(line) for line in self.ledger.read_text().splitlines()]
        rows[-1].update(operation="local-finalization", head="f" * 40)
        self.ledger.write_text("".join(json.dumps(row) + "\n" for row in rows))
        (self.root / "evidence" / rid / "required.json").unlink()
        events.require_report(self.root, "antigravity", rid)
        with self.assertRaises(events.Blocked):
            events.publish_report(self.root, "antigravity", rid, report, {"original_invocation_id": original})
        reference = events.publish_report(self.root, "antigravity", rid, report,
                    {"original_invocation_id": original, "recovery_state": "completed-stale-source", "original_head_sha": self.sha})
        self.assertEqual(events.verify_reports(self.root, "antigravity", rid), [reference["reference"]])
        row = json.loads((self.root / "evidence" / rid / (reference["report_sha256"] + ".report.json")).read_text())
        self.assertEqual(row["original_head_sha"], self.sha)
        self.assertEqual(row["recovery_state"], "completed-stale-source")

    def test_recovered_receipt_satisfies_original_missing_publication_without_rewriting_history(self):
        original, sandbox, report = self.evidence_fixture()
        (sandbox / ".ai-review-sandbox").write_text(str(self.toolkit) + "\nevidence_format=1\n")
        with patch.object(events, "git_value", return_value=self.sha):
            events.bind_sandbox(self.root, "antigravity", original, sandbox)
        recovery = "d" * 32
        row = self.invocation(rid=recovery, finish=False)
        rows = [json.loads(line) for line in self.ledger.read_text().splitlines()]
        rows[-1]["operation"] = "local-finalization"
        self.ledger.write_text("".join(json.dumps(item) + "\n" for item in rows))
        events.require_report(self.root, "antigravity", recovery)
        before = self.ledger.read_bytes()
        reference = events.publish_report(self.root, "antigravity", recovery, report, {"original_invocation_id": original})
        self.assertEqual(events.verify_sandbox(self.root, sandbox), [reference["reference"]])
        self.assertEqual(self.ledger.read_bytes(), before)

    def test_failed_local_retry_does_not_poison_later_recovery_cleanup(self):
        original, sandbox, report = self.evidence_fixture()
        marker = sandbox / ".ai-review-sandbox"
        marker.write_text(str(self.toolkit) + "\nevidence_format=1\n")
        with patch.object(events, "git_value", return_value=self.sha):
            events.bind_sandbox(self.root, "antigravity", original, sandbox)
            original_marker = marker.read_bytes()
            for recovery in ("d" * 32, "e" * 32):
                self.invocation(rid=recovery, finish=False)
                rows = [json.loads(line) for line in self.ledger.read_text().splitlines()]
                rows[-1]["operation"] = "local-finalization"
                self.ledger.write_text("".join(json.dumps(item) + "\n" for item in rows))
                events.require_report(self.root, "antigravity", recovery)
                events.bind_sandbox(self.root, "antigravity", recovery, sandbox, original)
                self.assertEqual(marker.read_bytes(), original_marker)
            with self.assertRaises(events.Blocked):
                events.verify_sandbox(self.root, sandbox)
            reference = events.publish_report(self.root, "antigravity", recovery, report,
                                              {"original_invocation_id": original})
            self.assertEqual(events.verify_sandbox(self.root, sandbox), [reference["reference"]])

    def test_implementation_owner_allows_no_paid_cleanup_then_requires_durable_report(self):
        rid = "b" * 32
        self.invocation(rid=rid, finish=False)
        workspace = self.root / "implementation"
        workspace.mkdir()
        owner = self.root / "implementation-owner.json"
        owner.write_text(json.dumps({"repo": str(self.toolkit), "worktree": str(workspace), "state": "active"}))
        events.bind_owner(self.root, "antigravity", rid, owner)
        self.assertEqual(events.verify_owner(self.root, "antigravity", owner), [])
        events.require_report(self.root, "antigravity", rid)
        with self.assertRaises(events.Blocked):
            events.verify_owner(self.root, "antigravity", owner)
        report = self.root / "implementation.md"
        report.write_text("Synthetic incomplete implementation evidence.")
        receipt = events.publish_report(self.root, "antigravity", rid, report)
        self.assertEqual(events.verify_owner(self.root, "antigravity", owner), [receipt["reference"]])
        row = json.loads(owner.read_text())
        row["worktree"] = str(self.root / "other-workspace")
        owner.write_text(json.dumps(row))
        with self.assertRaises(events.Blocked):
            events.verify_owner(self.root, "antigravity", owner)

    def test_prepared_paid_report_cannot_be_replaced_by_failure_summary(self):
        original = self.invocation(rid="e" * 32, provider="muse", finish=False)
        owner = self.root / "owner.json"
        owner.write_text(json.dumps({"repo": str(self.toolkit), "worktree": str(self.root / "workspace")}))
        events.bind_owner(self.root, "muse", original["run_id"], owner)
        events.require_report(self.root, "muse", original["run_id"])
        paid = self.root / "paid.md"; paid.write_text("Original paid result")
        failure = self.root / "failure.md"; failure.write_text("Publication failed")
        events.prepare_owner_artifact(self.root, "muse", original["run_id"], owner, "report", paid)
        events.prepare_owner_artifact(self.root, "muse", original["run_id"], owner, "report", failure)
        events.publish_report(self.root, "muse", original["run_id"], failure)
        with self.assertRaises(events.Blocked):
            events.verify_owner(self.root, "muse", owner)
        events.publish_report(self.root, "muse", original["run_id"], paid)
        self.assertEqual(len(events.verify_owner(self.root, "muse", owner)), 2)
        owner.unlink()
        self.assertEqual(len(events.verify_prepared(self.root, "muse", original["run_id"], "report", paid)), 2)
        paid.write_text("Changed")
        with self.assertRaises(events.Blocked):
            events.verify_prepared(self.root, "muse", original["run_id"], "report", paid)

    def test_patch_publication_failure_blocks_cleanup_after_report_succeeds(self):
        rid, _, report = self.evidence_fixture()
        events.publish_report(self.root, "antigravity", rid, report)
        patch_path = self.root / "missing.patch"
        with self.assertRaises(events.Blocked):
            events.publish_patch(self.root, "antigravity", rid, patch_path)
        with self.assertRaises(events.Blocked):
            events.verify_reports(self.root, "antigravity", rid)
        patch_path.write_text("diff --git a/x b/x\nGIT binary patch\nliteral 1\nIc${Nk000310RR91\n")
        receipt = events.publish_patch(self.root, "antigravity", rid, patch_path)
        patch_path.unlink()
        references = events.verify_reports(self.root, "antigravity", rid)
        self.assertEqual(len(references), 2)
        self.assertIn(receipt["reference"], references)

    def test_same_patch_bytes_at_two_owned_paths_remain_distinct_valid_receipts(self):
        rid, _, report = self.evidence_fixture()
        events.publish_report(self.root, "antigravity", rid, report)
        references = []
        for name in ("complete.patch", "incomplete.patch"):
            path = self.root / name
            path.write_text("diff --git a/x b/x\n--- a/x\n+++ b/x\n@@ -1 +1 @@\n-old\n+new\n")
            references.append(events.publish_patch(self.root, "antigravity", rid, path)["reference"])
        self.assertNotEqual(*references)
        self.assertTrue(set(references).issubset(events.verify_reports(self.root, "antigravity", rid)))

    def test_empty_patch_does_not_replace_required_review_report(self):
        rid, _, report = self.evidence_fixture()
        patch_path = self.root / "no-changes.patch"
        patch_path.write_bytes(b"")
        events.publish_patch(self.root, "antigravity", rid, patch_path)
        with self.assertRaises(events.Blocked):
            events.verify_reports(self.root, "antigravity", rid)
        events.publish_report(self.root, "antigravity", rid, report)
        self.assertEqual(len(events.verify_reports(self.root, "antigravity", rid)), 2)

    def test_shared_publisher_carries_muse_recovery_identity(self):
        original, recovery = "e" * 32, "f" * 32
        self.invocation(rid=original, provider="muse")
        self.invocation(rid=recovery, provider="muse", finish=False)
        rows = [json.loads(line) for line in self.ledger.read_text().splitlines()]
        rows[-1]["operation"] = "local-finalization"
        self.ledger.write_text("".join(json.dumps(row) + "\n" for row in rows))
        report = self.root / "muse-report.md"
        report.write_text("Synthetic retained Muse report.\n")
        env = {**os.environ, "AI_REVIEW_EVENT_DIR": str(self.root), "AI_REVIEW_EVENT_RUN_ID": recovery,
               "MUSE_RECOVERY_EVENT_RUN_ID": original}
        result = subprocess.run([self.bash, "-c", 'source "$1"; reviewer_event_publish_report muse "$2"', "fixture",
                                 str(self.toolkit / "tools/reviewer_event_guard.sh"), str(report)],
                                cwd=self.toolkit, env=env, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(events.verify_reports(self.root, "muse", recovery)), 1)
        receipt = next((self.root / "evidence" / recovery).glob("*.report.json"))
        self.assertEqual(json.loads(receipt.read_text())["original_invocation_id"], original)

    def test_evidence_rejects_wrong_invocation_and_changed_content(self):
        rid, _, report = self.evidence_fixture()
        with self.assertRaises(events.Blocked):
            events.publish_report(self.root, "muse", rid, report)
        reference = events.publish_report(self.root, "antigravity", rid, report)
        path = self.root / "evidence" / rid / (reference["report_sha256"] + ".report.json")
        row = json.loads(path.read_text())
        row["report_text"] += "changed"
        path.write_text(json.dumps(row))
        with self.assertRaisesRegex(events.Blocked, "content changed"):
            events.verify_reports(self.root, "antigravity", rid)

    def test_evidence_changed_source_is_not_sealed(self):
        rid, _, report = self.evidence_fixture()
        original_snapshot = events.snapshot
        def changing_snapshot(path, kind):
            result = original_snapshot(path, kind)
            # Publication canonicalizes Windows DOS aliases before snapshotting.
            if Path(path).resolve() == report.resolve():
                with report.open("a") as output:
                    output.write("late output")
            return result
        with patch.object(events, "snapshot", side_effect=changing_snapshot):
            with self.assertRaisesRegex(events.Blocked, "changed during publication"):
                events.publish_report(self.root, "antigravity", rid, report)
        self.assertTrue(report.read_text().endswith("late output"))
        self.assertEqual(list((self.root / "evidence" / rid).glob("*.report.json")), [])

    def test_evidence_missing_publication_prevents_terminal_success(self):
        rid, _, _ = self.evidence_fixture()
        with patch.dict(os.environ, {"AI_REVIEW_EVENT_DIR": str(self.root)}), \
                patch.object(sys, "argv", ["events", "finish", "antigravity", rid, "0"]):
            with self.assertRaises(events.Blocked):
                events.main()
        rows = [json.loads(line) for line in self.ledger.read_text().splitlines()]
        self.assertEqual([row["event"] for row in rows], ["started", "finished"])
        self.assertNotEqual(rows[-1]["exit_code"], 0)
        self.assertEqual(rows[-1]["evidence_state"], "publication-incomplete")

    def test_completed_invocation_cannot_gain_new_evidence_after_the_fact(self):
        rid, _, report = self.evidence_fixture()
        reference = events.publish_report(self.root, "antigravity", rid, report)
        with patch.dict(os.environ, {"AI_REVIEW_EVENT_DIR": str(self.root)}), \
                patch.object(sys, "argv", ["events", "finish", "antigravity", rid, "0"]):
            events.main()
        self.assertEqual(events.verify_reports(self.root, "antigravity", rid), [reference["reference"]])
        with self.assertRaisesRegex(events.Blocked, "cannot be rewritten"):
            events.publish_report(self.root, "antigravity", rid, report)

    def test_interruption_provenance_does_not_invent_actor_or_remote_state(self):
        for source in ("user-cancellation", "scheduler-interruption", "timeout", "process-death", "unknown"):
            row = events.provenance({"source": source})
            self.assertEqual(row["source"], source)
            self.assertEqual(row["actor_class"], "unknown")
            self.assertEqual(row["last_proven_provider_state"], "unknown")
            self.assertIsNone(row["paid_work_may_exist"])
        with self.assertRaises(events.Blocked):
            events.provenance({"private_prompt": "DO_NOT_COPY"})

    def test_record_candidate_preserves_observed_head(self):
        row = self.invocation()
        record = self.engine.start()
        details = self.root / "details.txt"
        details.write_text("Synthetic incident details.\n")
        with patch.dict(os.environ, {"AI_REVIEWER_BASH": self.bash,
                                    "AI_REVIEWER_STATE_BASE": str(self.root / "state")}):
            result = self.engine.record_incident(record["id"], record["candidates"][0]["id"], "Synthetic failure", details)
        issue = json.loads((self.engine.issues / result["issue_id"] / "issue.json").read_text())
        self.assertEqual(issue["repository"]["head"], row["head"])
        self.assertEqual(issue["join"]["run_id"], row["run_id"])

    def test_record_candidate_preserves_retired_repository_without_nearby_capture(self):
        retired = self.root / "retired-worktree"
        row = {"schema_version": 1, "provider": "antigravity", "event": "started", "run_id": "retired-run",
               "repo": str(retired), "head": self.sha, "caller": "codex", "timestamp": "same-time"}
        self.write(row)
        self.write({**row, "event": "finished", "exit_code": 1})
        record = self.engine.start()
        details = self.root / "details.txt"
        details.write_text("Historical repository was already retired.\n")
        with patch.dict(os.environ, {"AI_REVIEWER_BASH": self.bash,
                                    "AI_REVIEWER_STATE_BASE": str(self.root / "state")}):
            result = self.engine.record_incident(record["id"], record["candidates"][0]["id"],
                                                 "Retired repository failure", details)
        issue = json.loads((self.engine.issues / result["issue_id"] / "issue.json").read_text())
        self.assertEqual(issue["repository"]["root"], str(retired))
        self.assertEqual(issue["repository"]["head"], self.sha)
        self.assertEqual(issue["evidence"]["complete_matching_review_reports_captured"], 0)
        self.assertEqual(issue["evidence"]["recent_provider_logs_captured"], 0)

    @unittest.skipUnless(os.name == "nt", "Windows DOS path aliases")
    def test_record_candidate_accepts_same_repository_short_path(self):
        import ctypes
        buffer = ctypes.create_unicode_buffer(32768)
        size = ctypes.windll.kernel32.GetShortPathNameW(str(self.toolkit), buffer, len(buffer))
        self.assertTrue(0 < size < len(buffer), "cannot obtain native repository path")
        short = buffer.value
        if os.path.normcase(short) == os.path.normcase(str(self.toolkit)):
            self.skipTest("volume does not provide distinct DOS short names")
        self.assertEqual(m.join_digest("repo", short), m.join_digest("repo", self.toolkit))
        row = {"schema_version": 1, "provider": "antigravity", "event": "finished", "run_id": "short-path",
               "repo": short, "head": self.sha, "caller": "codex", "timestamp": "same-time", "exit_code": 1}
        self.write({**row, "event": "started"})
        self.write(row)
        record = self.engine.start()
        details = self.root / "details.txt"
        details.write_text("Synthetic short-path identity fixture.\n")
        with patch.dict(os.environ, {"AI_REVIEWER_BASH": self.bash,
                                    "AI_REVIEWER_STATE_BASE": str(self.root / "state")}):
            result = self.engine.record_incident(record["id"], record["candidates"][0]["id"], "Short-path failure", details)
        issue = json.loads((self.engine.issues / result["issue_id"] / "issue.json").read_text())
        self.assertEqual(m.join_digest("repo", issue["repository"]["root"]), m.join_digest("repo", short))

    def test_repository_canonicalization_never_hides_symlink(self):
        alias = self.root / "repository-alias"
        self.symlink(alias, self.toolkit, True)
        with self.assertRaisesRegex(m.Blocked, "linked path refused"):
            m.join_digest("repo", alias)

    def test_old_scoreboard_event_joins_by_digest_without_invented_run(self):
        self.config["sources"][0].pop("adapter")
        self.engine = m.Maintenance(self.toolkit, self.root / "issues", self.config)
        self.write({"schema_version": 2, "provider": "antigravity", "repo": str(self.toolkit), "head": self.sha,
                    "verdict": "BLOCKED", "failure_class": "legacy-failure"})
        record = self.engine.start()
        details = self.root / "details.txt"
        details.write_text("Synthetic older event, no provider run identifier.\n")
        with patch.dict(os.environ, {"AI_REVIEWER_BASH": self.bash, "AI_REVIEWER_STATE_BASE": str(self.root / "state")}):
            result = self.engine.record_incident(record["id"], record["candidates"][0]["id"], "Older failure", details)
        issue = json.loads((self.engine.issues / result["issue_id"] / "issue.json").read_text())
        self.assertIsNone(issue["join"]["run_id"])
        self.assertEqual(issue["join"]["event_sha256"], record["candidates"][0]["event_sha256"])

    def test_killed_supervisor_leaves_unproven_start(self):
        env = {**os.environ, "AI_REVIEW_EVENT_DIR": str(self.root), "SIGNAL_READY": str(self.root / "ready")}
        command = '''env --default-signal=INT "$1" "$2" antigravity signal & job=$!
trap 'kill -TERM "$job" 2>/dev/null || true' EXIT
for attempt in $(seq 1 200); do [ ! -f "$SIGNAL_READY" ] || break; sleep 0.05; done
[ -f "$SIGNAL_READY" ] || exit 99
owned_child="$(cat "$SIGNAL_READY")"
kill -KILL "$job"
kill -TERM "$owned_child"
wait "$job"
'''
        result = subprocess.run([self.bash, "-c", command, "fixture",
                                 "/usr/bin/bash" if os.name == "nt" else self.bash, str(self.wrapper)],
                                cwd=self.toolkit, env=env, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 137, result.stderr)
        rows = [json.loads(line) for line in self.ledger.read_text().splitlines() if line.strip()]
        starts = [r for r in rows if r.get("event") == "started"]
        self.assertEqual(len(starts), 1)
        self.assertFalse(any(r.get("event") == "finished" for r in rows))
        self.assertEqual(self.engine.start()["candidates"][0]["classification"], "completion-unproven")

    def test_log_prefix_and_json_snapshot_continuity(self):
        path = self.root / "owned.log"
        path.write_bytes(b"binary\\0log fragment")
        boundary, _ = m.snapshot(path, "log")
        with path.open("ab") as output:
            output.write(b"later")
        frozen, _ = m.snapshot(path, "log", boundary, boundary["offset"])
        self.assertEqual(frozen["sha256"], boundary["sha256"])
        path.write_bytes(b'{}')
        boundary, _ = m.snapshot(path, "json")
        path.write_bytes(b'{} ')
        with self.assertRaises(m.Blocked):
            m.snapshot(path, "json", boundary)

    def test_async_submission_needs_a_recorded_worker(self):
        row = {"schema_version": 1, "provider": "muse", "event": "started", "run_id": "submission",
               "operation": "async-submission", "repo": str(self.toolkit), "head": self.sha, "caller": "codex"}
        self.write(row)
        self.write({**row, "event": "finished", "exit_code": 0})
        record = self.engine.start()
        self.assertEqual(record["candidates"][0]["classification"], "completion-unproven")
        self.nondefect(record, "in-progress")
        self.complete(record)
        worker = {**row, "operation": "invocation", "run_id": "worker", "parent_run_id": "submission"}
        self.write(worker)
        self.write({**worker, "event": "finished", "exit_code": 2})
        next_round = self.engine.start()
        self.assertEqual(len(next_round["candidates"]), 1)
        self.assertEqual(next_round["candidates"][0]["classification"], "failed-invocation")

    def test_confirmed_cancelled_start_is_not_rediscovered(self):
        self.invocation(finish=False)
        record = self.engine.start()
        self.nondefect(record, "user-cancellation")
        self.complete(record)
        self.assertFalse(self.engine.start()["candidates"])

    def test_reopened_incident_is_discovered_after_checkpoint(self):
        iid = self.issue({}, "resolved")
        record = self.engine.start()
        self.assertFalse(record["candidates"])
        self.complete(record)
        resolution = self.engine.issues / iid / "resolutions/1.json"
        changed = json.loads(resolution.read_text())
        changed["status"] = "partially-resolved"
        (resolution.parent / "2.json").write_text(json.dumps(changed))
        self.assertEqual(self.engine.start()["candidates"][0]["existing_issue_id"], iid)

    def test_cross_repository_repair_is_verified_in_its_owner(self):
        repo = self.root / "repair-repo"
        subprocess.run(["git", "clone", "-q", str(self.toolkit), str(repo)], check=True)
        for args in (["config", "user.name", "Test"], ["config", "user.email", "test@example.com"]):
            subprocess.run(["git", "-C", str(repo), *args], check=True)
        (repo / "repair.txt").write_text("Separate repository owns this repair.\n")
        subprocess.run(["git", "-C", str(repo), "add", "repair.txt"], check=True)
        subprocess.run(["git", "-C", str(repo), "commit", "-qm", "repair"], check=True)
        sha = subprocess.check_output(["git", "-C", str(repo), "rev-parse", "HEAD"], text=True).strip()
        subprocess.run(["git", "-C", str(repo), "update-ref", "refs/remotes/origin/main", sha], check=True)
        self.invocation()
        record = self.engine.start()
        iid = self.issue(record["candidates"][0], "resolved")
        resolution = self.engine.issues / iid / "resolutions/1.json"
        content = json.loads(resolution.read_text())
        content.update(repair_repository=str(repo), repair_commits=[sha])
        resolution.write_text(json.dumps(content))
        self.engine.outcome(record["id"], record["candidates"][0]["id"], issue_id=iid)
        self.complete(record)

    def test_event_lock_releases_on_death_but_not_while_owner_lives(self):
        script = '''import sys,time
sys.path.insert(0,sys.argv[1])
from reviewer_events import event_lock
with event_lock(sys.argv[2]):
 print("locked",flush=True)
 time.sleep(60)
'''
        child = subprocess.Popen([sys.executable, "-c", script, str(ROOT / "tools"), str(self.root)],
                                 stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        try:
            self.assertEqual(child.stdout.readline().strip(), "locked")
            # The busy deadline is 60 seconds (#1254): a live writer holding
            # the kernel lock past it still refuses; a dead one cannot hold it.
            with patch.object(events.time, "monotonic", side_effect=[0, 61]):
                with self.assertRaises(events.Blocked):
                    with events.event_lock(self.root):
                        self.fail("live owner lock was taken")
            child.kill()
            child.wait(timeout=5)
            with events.event_lock(self.root):
                pass
        finally:
            if child.poll() is None:
                child.kill()
                child.wait(timeout=5)
            child.stdout.close()
            child.stderr.close()

    # ---- evidence-lost: non-GLM providers, proven-dead owner, verify accept ----

    def _lost_sandbox(self, provider, name="lost-test", owner_line=None, reports=()):
        """Build a sandbox + source tree ready for reconcile-lost."""
        source = self.root / "lost-source"
        reviews = source / ".ai" / "reviews"
        reviews.mkdir(parents=True, exist_ok=True)
        for report_name in reports:
            (reviews / report_name).write_text("still here\n")
        sandbox = self.root / f"{provider}-{name}-0123456789ab"
        sandbox.mkdir(exist_ok=True)
        marker = sandbox / ".ai-review-sandbox"
        lines = [str(source)]
        if owner_line:
            lines.append("evidence_format=1")
            lines.append(owner_line)
        marker.write_text("\n".join(lines) + "\n")
        return sandbox, source

    def _finished_lost_invocation(self, provider, rid):
        row = {"schema_version": 1, "provider": provider, "event": "started", "run_id": rid,
               "repo": str(self.toolkit), "head": self.sha, "caller": "codex",
               "timestamp": "2026-10-07T12:00:00+00:00"}
        self.write(row)
        events.require_report(self.root, provider, rid)
        self.write({**row, "event": "finished", "exit_code": 1})

    def test_non_glm_finished_loss_records_when_no_report_exists(self):
        rid = "c" * 32
        self._finished_lost_invocation("codex", rid)
        sandbox, _ = self._lost_sandbox("codex", owner_line=f"evidence_owner=codex:{rid}")
        events.record_lost(self.root, "codex", rid, sandbox, "provider exit 1, report gone")
        path = self.root / "evidence" / rid / "evidence-lost.json"
        self.assertTrue(path.is_file())
        row = json.loads(path.read_text())
        self.assertEqual(row["report_state"], "lost")
        self.assertEqual(row["provider"], "codex")

    def test_loss_still_refuses_when_report_exists(self):
        rid = "d" * 32
        self._finished_lost_invocation("glm", rid)
        report_name = "glm-lost-test-20260911T000000Z-99.md"
        sandbox, _ = self._lost_sandbox("glm", owner_line=f"evidence_owner=glm:{rid}",
                                        reports=(report_name,))
        # reconcile-lost searches the source's .ai/reviews and refuses the loss.
        with self.assertRaises(events.Blocked):
            events.reconcile_lost(self.root, "glm", sandbox, "report still exists")

    def test_loss_still_refuses_when_artifact_exists(self):
        rid = "e" * 32
        self._finished_lost_invocation("muse", rid)
        sandbox, _ = self._lost_sandbox("muse", owner_line=f"evidence_owner=muse:{rid}")
        artifact_dir = self.root / "evidence" / rid / "artifacts"
        artifact_dir.mkdir(parents=True, exist_ok=True)
        (artifact_dir / ("0" * 64 + ".json")).write_text("{}\n")
        with self.assertRaises(events.Blocked):
            events.record_lost(self.root, "muse", rid, sandbox, "artifact exists")

    def test_started_never_finished_requires_proven_dead(self):
        rid = "f" * 32
        self.invocation(rid=rid, code=1, provider="muse", finish=False)
        events.require_report(self.root, "muse", rid)
        sandbox, _ = self._lost_sandbox("muse", owner_line=f"evidence_owner=muse:{rid}")
        # Fresh start, no PID: fail-closed, wrapper may still be alive.
        with self.assertRaisesRegex(events.Blocked, "still active"):
            events.record_lost(self.root, "muse", rid, sandbox, "killed mid-run")
        # Age alone is NEVER proof of death — even 3h with no PID stays fail-closed.
        rows = [json.loads(line) for line in self.ledger.read_text().splitlines()]
        stale = (datetime.datetime.now(datetime.timezone.utc) -
                 datetime.timedelta(hours=3)).isoformat()
        for row in rows:
            if row.get("run_id") == rid and row.get("event") == "started":
                row["timestamp"] = stale
        self.ledger.write_text("".join(json.dumps(r) + "\n" for r in rows))
        with self.assertRaisesRegex(events.Blocked, "still active"):
            events.record_lost(self.root, "muse", rid, sandbox, "killed mid-run")
        self.assertFalse((self.root / "evidence" / rid / "evidence-lost.json").exists())

    def test_child_pending_blocks_loss(self):
        """Fork-handshake gap: child_pending present means a child may still publish."""
        rid = "c5" + "0" * 30
        self.invocation(rid=rid, code=1, provider="glm", finish=False, owner_pid=99999999)
        events.require_report(self.root, "glm", rid)
        (self.root / "evidence" / rid / "child_pending").write_text("pending\n")
        sandbox, _ = self._lost_sandbox("glm", owner_line=f"evidence_owner=glm:{rid}")
        with self.assertRaisesRegex(events.Blocked, "still active"):
            events.record_lost(self.root, "glm", rid, sandbox, "fork gap")
        self.assertFalse((self.root / "evidence" / rid / "evidence-lost.json").exists())

    def test_child_pending_cleared_after_note_child(self):
        """note-child records the PID and clears the pending marker."""
        rid = "c6" + "0" * 30
        root = self.root / "evidence" / rid
        root.mkdir(parents=True, exist_ok=True)
        (root / "child_pending").write_text("pending\n")
        import subprocess, sys
        tool = str(self.toolkit / "tools" / "reviewer_events.py")
        subprocess.check_call([sys.executable, tool, "note-child", "glm", rid, "99999997"],
                              env={**os.environ, "AI_REVIEW_EVENT_DIR": str(self.root)},
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.assertTrue((root / "child_pid").is_file())
        self.assertFalse((root / "child_pending").exists())

    def test_live_owner_pid_blocks_loss_even_if_old(self):
        """Age alone must NEVER mark dead while a live owner PID exists."""
        rid = "c0" + "0" * 30
        self.invocation(rid=rid, code=1, provider="glm", finish=False, owner_pid=os.getpid())
        events.require_report(self.root, "glm", rid)
        sandbox, _ = self._lost_sandbox("glm", owner_line=f"evidence_owner=glm:{rid}")
        # Age the start past the window — PID is alive, so loss must still refuse.
        rows = [json.loads(line) for line in self.ledger.read_text().splitlines()]
        stale = (datetime.datetime.now(datetime.timezone.utc) -
                 datetime.timedelta(hours=3)).isoformat()
        for row in rows:
            if row.get("run_id") == rid and row.get("event") == "started":
                row["timestamp"] = stale
        self.ledger.write_text("".join(json.dumps(r) + "\n" for r in rows))
        with self.assertRaisesRegex(events.Blocked, "still active"):
            events.record_lost(self.root, "glm", rid, sandbox, "live owner blocks loss")

    def test_killed_wrapper_dead_owner_pid_records_loss(self):
        """A wrapper killed before finish: recorded owner PID is dead → loss ok."""
        rid = "c1" + "0" * 30
        # 99999999 is never a live PID on this machine.
        self.invocation(rid=rid, code=1, provider="glm", finish=False, owner_pid=99999999)
        events.require_report(self.root, "glm", rid)
        sandbox, _ = self._lost_sandbox("glm", owner_line=f"evidence_owner=glm:{rid}")
        events.record_lost(self.root, "glm", rid, sandbox, "wrapper killed before publication")
        self.assertTrue((self.root / "evidence" / rid / "evidence-lost.json").is_file())

    def test_live_owner_pid_still_refuses(self):
        """A live review that still owes a report stays fail-closed."""
        rid = "c2" + "0" * 30
        self.invocation(rid=rid, code=1, provider="glm", finish=False, owner_pid=os.getpid())
        events.require_report(self.root, "glm", rid)
        sandbox, _ = self._lost_sandbox("glm", owner_line=f"evidence_owner=glm:{rid}")
        with self.assertRaisesRegex(events.Blocked, "still active"):
            events.record_lost(self.root, "glm", rid, sandbox, "not dead")

    def test_child_publisher_blocks_loss(self):
        """A still-alive child that can publish blocks loss even if owner PID is dead."""
        rid = "c3" + "0" * 30
        # Owner PID is dead (99999999), but a live child PID exists.
        self.invocation(rid=rid, code=1, provider="glm", finish=False, owner_pid=99999999)
        events.require_report(self.root, "glm", rid)
        # Record a live child (the current process) via the sidecar file.
        child_file = self.root / "evidence" / rid / "child_pid"
        child_file.write_text(str(os.getpid()) + "\n")
        sandbox, _ = self._lost_sandbox("glm", owner_line=f"evidence_owner=glm:{rid}")
        with self.assertRaisesRegex(events.Blocked, "still active"):
            events.record_lost(self.root, "glm", rid, sandbox, "child can still publish")

    def test_dead_owner_and_dead_child_records_loss(self):
        """Both owner and child dead → loss is recordable."""
        rid = "c4" + "0" * 30
        self.invocation(rid=rid, code=1, provider="glm", finish=False, owner_pid=99999999)
        events.require_report(self.root, "glm", rid)
        child_file = self.root / "evidence" / rid / "child_pid"
        child_file.write_text("99999998\n")
        sandbox, _ = self._lost_sandbox("glm", owner_line=f"evidence_owner=glm:{rid}")
        events.record_lost(self.root, "glm", rid, sandbox, "all dead")
        self.assertTrue((self.root / "evidence" / rid / "evidence-lost.json").is_file())

    def test_begin_stores_owner_pid(self):
        """Normal begin stores the owner PID from the environment."""
        os.environ["AI_REVIEW_EVENT_OWNER_PID"] = str(os.getpid())
        try:
            import uuid as _uuid
            run_id = _uuid.uuid4().hex
            row = {"schema_version": 1, "event": "started", "provider": "glm",
                   "operation": "invocation", "parent_run_id": None,
                   "run_id": run_id, "timestamp": "2026-10-07T12:00:00+00:00",
                   "repo": str(self.toolkit), "head": self.sha,
                   "owner_pid": events._owner_pid_from_env(),
                   "caller": "test"}
            self.write(row)
            starts = [json.loads(l) for l in self.ledger.read_text().splitlines()
                      if json.loads(l).get("run_id") == run_id]
            self.assertEqual(starts[0].get("owner_pid"), os.getpid())
        finally:
            del os.environ["AI_REVIEW_EVENT_OWNER_PID"]

    def test_verify_accepts_matching_evidence_lost_without_ledger_row(self):
        rid = "b" * 32
        # required.json + evidence-lost.json with matching identity, no ledger row.
        root = self.root / "evidence" / rid
        root.mkdir(parents=True, exist_ok=True)
        required = {"schema_version": 1, "run_id": rid, "provider": "glm",
                    "head": "0" * 40, "caller": "local-recovery"}
        (root / "required.json").write_text(json.dumps(required) + "\n")
        lost = {**required, "sandbox": "glm-x-0123456789ab", "report_state": "lost",
                "reason": "fixture", "recorded_at": "2026-10-07T00:00:00Z",
                "historical_source_authorization": "unknown"}
        (root / "evidence-lost.json").write_text(json.dumps(lost) + "\n")
        self.assertEqual(events.verify_reports(self.root, "glm", rid), [rid + "/evidence-lost"])

    def test_verify_rejects_evidence_lost_identity_mismatch(self):
        rid = "a1" + "0" * 30
        root = self.root / "evidence" / rid
        root.mkdir(parents=True, exist_ok=True)
        required = {"schema_version": 1, "run_id": rid, "provider": "glm",
                    "head": "0" * 40, "caller": "local-recovery"}
        (root / "required.json").write_text(json.dumps(required) + "\n")
        lost = {**required, "head": "1" * 40, "sandbox": "glm-x-0123456789ab",
                "report_state": "lost", "reason": "fixture", "recorded_at": "x",
                "historical_source_authorization": "unknown"}
        (root / "evidence-lost.json").write_text(json.dumps(lost) + "\n")
        with self.assertRaises(events.Blocked):
            events.verify_reports(self.root, "glm", rid)

    def test_verify_rejects_no_ledger_loss_without_historical_markers(self):
        """A live review cannot fabricate a terminal loss with no ledger row."""
        rid = "b1" + "0" * 30
        root = self.root / "evidence" / rid
        root.mkdir(parents=True, exist_ok=True)
        required = {"schema_version": 1, "run_id": rid, "provider": "glm",
                    "head": "a" * 40, "caller": "codex"}
        (root / "required.json").write_text(json.dumps(required) + "\n")
        lost = {**required, "sandbox": "glm-x-0123456789ab", "report_state": "lost",
                "reason": "fabricated", "recorded_at": "2026-10-07T00:00:00Z",
                "historical_source_authorization": "unknown"}
        (root / "evidence-lost.json").write_text(json.dumps(lost) + "\n")
        with self.assertRaises(events.Blocked):
            events.verify_reports(self.root, "glm", rid)

    def test_verify_rejects_historical_loss_when_ledger_row_exists(self):
        """Corrupt/duplicate ledger rows must not fall through to fixture loss."""
        rid = "b2" + "0" * 30
        # Wrong-provider started row: invocation() is Blocked, but a row exists.
        self.write({"schema_version": 1, "provider": "antigravity", "event": "started",
                    "run_id": rid, "repo": str(self.toolkit), "head": self.sha,
                    "caller": "codex", "timestamp": "same-time"})
        root = self.root / "evidence" / rid
        root.mkdir(parents=True, exist_ok=True)
        required = {"schema_version": 1, "run_id": rid, "provider": "glm",
                    "head": "0" * 40, "caller": "local-recovery"}
        (root / "required.json").write_text(json.dumps(required) + "\n")
        lost = {**required, "sandbox": "glm-x-0123456789ab", "report_state": "lost",
                "reason": "fixture", "recorded_at": "2026-10-07T00:00:00Z",
                "historical_source_authorization": "unknown"}
        (root / "evidence-lost.json").write_text(json.dumps(lost) + "\n")
        with self.assertRaises(events.Blocked):
            events.verify_reports(self.root, "glm", rid)

    def test_async_submission_refuses_loss_without_finish(self):
        """A detached worker outlives the supervisor: supervisor death is not loss."""
        rid = "d0" + "0" * 30
        row = {"schema_version": 1, "provider": "muse", "event": "started", "run_id": rid,
               "operation": "async-submission", "repo": str(self.toolkit), "head": self.sha,
               "caller": "muse", "timestamp": "same-time", "owner_pid": 99999999}
        self.write(row)
        events.require_report(self.root, "muse", rid)
        sandbox, _ = self._lost_sandbox("muse", owner_line=f"evidence_owner=muse:{rid}")
        # Owner is dead and the run never finished, but with no recorded
        # worker_pid the publisher cannot be proven gone — fail closed.
        with self.assertRaisesRegex(events.Blocked, "still active|detached worker"):
            events.record_lost(self.root, "muse", rid, sandbox, "supervisor gone, worker may publish")
        self.assertFalse((self.root / "evidence" / rid / "evidence-lost.json").exists())

    def test_async_submission_refuses_loss_while_worker_may_live(self):
        """The launcher's finish is not the detached worker's death."""
        rid = "d1" + "0" * 30
        row = {"schema_version": 1, "provider": "muse", "event": "started", "run_id": rid,
               "operation": "async-submission", "repo": str(self.toolkit), "head": self.sha,
               "caller": "muse", "timestamp": "same-time", "owner_pid": 99999999}
        self.write(row)
        events.require_report(self.root, "muse", rid)
        self.write({**row, "event": "finished", "exit_code": 1})
        # The detached worker recorded a live PID (this process) and can publish.
        (self.root / "evidence" / rid / "worker_pid").write_text(str(os.getpid()) + "\n")
        sandbox, _ = self._lost_sandbox("muse", owner_line=f"evidence_owner=muse:{rid}")
        with self.assertRaisesRegex(events.Blocked, "detached worker"):
            events.record_lost(self.root, "muse", rid, sandbox, "supervisor gone, worker may publish")
        self.assertFalse((self.root / "evidence" / rid / "evidence-lost.json").exists())

    def test_async_submission_refuses_loss_when_worker_pid_unknown(self):
        """Unknown worker_pid fails closed: the worker may still publish."""
        rid = "d2" + "0" * 30
        row = {"schema_version": 1, "provider": "muse", "event": "started", "run_id": rid,
               "operation": "async-submission", "repo": str(self.toolkit), "head": self.sha,
               "caller": "muse", "timestamp": "same-time", "owner_pid": 99999999}
        self.write(row)
        events.require_report(self.root, "muse", rid)
        self.write({**row, "event": "finished", "exit_code": 1})
        sandbox, _ = self._lost_sandbox("muse", owner_line=f"evidence_owner=muse:{rid}")
        with self.assertRaisesRegex(events.Blocked, "detached worker"):
            events.record_lost(self.root, "muse", rid, sandbox, "worker state unknown")
        self.assertFalse((self.root / "evidence" / rid / "evidence-lost.json").exists())

    def test_async_submission_loss_allowed_when_worker_is_gone(self):
        """Finished + recorded worker_pid dead (or terminal-job marker) is loss."""
        rid = "d3" + "0" * 30
        row = {"schema_version": 1, "provider": "muse", "event": "started", "run_id": rid,
               "operation": "async-submission", "repo": str(self.toolkit), "head": self.sha,
               "caller": "muse", "timestamp": "same-time", "owner_pid": 99999999}
        self.write(row)
        events.require_report(self.root, "muse", rid)
        self.write({**row, "event": "finished", "exit_code": 1})
        # 99999998 is never a live PID on this machine: worker proven dead.
        (self.root / "evidence" / rid / "worker_pid").write_text("99999998\n")
        sandbox, _ = self._lost_sandbox("muse", owner_line=f"evidence_owner=muse:{rid}")
        events.record_lost(self.root, "muse", rid, sandbox, "worker finished without a report")
        self.assertTrue((self.root / "evidence" / rid / "evidence-lost.json").is_file())

    def test_async_submission_loss_allowed_on_terminal_job_marker(self):
        """A terminal-job marker is proof the detached worker cannot publish."""
        rid = "d4" + "0" * 30
        row = {"schema_version": 1, "provider": "muse", "event": "started", "run_id": rid,
               "operation": "async-submission", "repo": str(self.toolkit), "head": self.sha,
               "caller": "muse", "timestamp": "same-time", "owner_pid": 99999999}
        self.write(row)
        events.require_report(self.root, "muse", rid)
        self.write({**row, "event": "finished", "exit_code": 1})
        (self.root / "evidence" / rid / "worker_terminal").write_text("terminal\n")
        sandbox, _ = self._lost_sandbox("muse", owner_line=f"evidence_owner=muse:{rid}")
        events.record_lost(self.root, "muse", rid, sandbox, "worker job terminal, no report")
        self.assertTrue((self.root / "evidence" / rid / "evidence-lost.json").is_file())

    def test_async_submission_loss_allowed_when_worker_killed_without_finish(self):
        """A SIGKILL'd worker that never finished is loss once every PID is dead."""
        rid = "d5" + "0" * 30
        row = {"schema_version": 1, "provider": "muse", "event": "started", "run_id": rid,
               "operation": "async-submission", "repo": str(self.toolkit), "head": self.sha,
               "caller": "muse", "timestamp": "same-time", "owner_pid": 99999999}
        self.write(row)
        events.require_report(self.root, "muse", rid)
        # No finished row: the worker was killed before its EXIT trap ran.
        (self.root / "evidence" / rid / "worker_pid").write_text("99999998\n")
        sandbox, _ = self._lost_sandbox("muse", owner_line=f"evidence_owner=muse:{rid}")
        events.record_lost(self.root, "muse", rid, sandbox, "worker killed, report gone")
        self.assertTrue((self.root / "evidence" / rid / "evidence-lost.json").is_file())

    def test_worker_recorded_probe_guards_async_finish(self):
        """worker-recorded is the guard's probe: skip finish only once a worker reserved."""
        rid = "d6" + "0" * 30
        row = {"schema_version": 1, "provider": "muse", "event": "started", "run_id": rid,
               "operation": "async-submission", "repo": str(self.toolkit), "head": self.sha,
               "caller": "muse", "timestamp": "same-time", "owner_pid": 99999999}
        self.write(row)
        root = self.root / "evidence" / rid
        root.mkdir(parents=True, exist_ok=True)
        import subprocess
        tool = str(self.toolkit / "tools" / "reviewer_events.py")
        env = {**os.environ, "AI_REVIEW_EVENT_DIR": str(self.root)}
        missing = subprocess.run([sys.executable, tool, "worker-recorded", "muse", rid], env=env,
                                 capture_output=True, text=True)
        self.assertEqual(missing.returncode, 1)
        (root / "worker_pid").write_text("99999998\n")
        present = subprocess.run([sys.executable, tool, "worker-recorded", "muse", rid], env=env,
                                 capture_output=True, text=True)
        self.assertEqual(present.returncode, 0)
        self.assertTrue(json.loads(present.stdout)["worker_recorded"])

    def test_codex_legacy_loss_allowed_when_no_report_exists(self):
        rid = "a2" + "0" * 30
        self._finished_lost_invocation("codex", rid)
        sandbox, _ = self._lost_sandbox("codex", name="no-owner")
        # No evidence_owner line → legacy local-reconciliation path. Broad
        # provider-wide search finds no report, so the loss is real.
        events.reconcile_lost(self.root, "codex", sandbox, "legacy path, report gone")
        self.assertTrue(any(self.root.glob("evidence/*/evidence-lost.json")))

    def test_codex_broad_search_finds_production_report_names(self):
        rid = "a3" + "0" * 30
        self._finished_lost_invocation("codex", rid)
        # Production Codex report name: codex-{mode}-{ts}-{pid}-{random}.md
        report = "codex-with-report-20260917T152549-12345-6789.md"
        sandbox, _ = self._lost_sandbox("codex", name="with-report", reports=(report,))
        with self.assertRaises(events.Blocked):
            events.reconcile_lost(self.root, "codex", sandbox, "report still on disk")

    def test_glm_broad_search_finds_production_report_names(self):
        rid = "a4" + "0" * 30
        self._finished_lost_invocation("glm", rid)
        # Production GLM report name: glm-{name}-{ts}-{pid}.md
        report = "glm-gem-tag-20260917T152549-99.md"
        sandbox, _ = self._lost_sandbox("glm", name="gem-tag", reports=(report,))
        with self.assertRaises(events.Blocked):
            events.reconcile_lost(self.root, "glm", sandbox, "report still on disk")

    def test_hidden_staging_file_refuses_loss(self):
        """Hidden mktemp staging (no .md, leading dot) is recoverable — refuse loss."""
        rid = "a7" + "0" * 30
        self._finished_lost_invocation("codex", rid)
        # Production staging: mktemp "$REPORT_DIR/.codex-report.XXXXXX"
        sandbox, _ = self._lost_sandbox("codex", name="hidden-stage",
                                        reports=(".codex-report.Xf3Kq2",))
        with self.assertRaises(events.Blocked):
            events.reconcile_lost(self.root, "codex", sandbox, "hidden staging still on disk")

    def test_log_failure_dump_refuses_loss(self):
        """Codex failure dumps are .log files with the run_id in the name."""
        rid = "a8" + "0" * 30
        self._finished_lost_invocation("codex", rid)
        report = f"codex-final-check-failed-{rid}.log"
        sandbox, _ = self._lost_sandbox("codex", name="log-dump", reports=(report,))
        with self.assertRaises(events.Blocked):
            events.reconcile_lost(self.root, "codex", sandbox, "failure log still on disk")

    def test_stale_suffix_move_refuses_loss(self):
        """mv "$OUT" "$OUT.stale" keeps a recoverable report that is not a .md name."""
        rid = "a9" + "0" * 30
        self._finished_lost_invocation("muse", rid)
        report = "muse-final-check-20261007T181703-576761-439.md.stale"
        sandbox, _ = self._lost_sandbox("muse", name="stale-move", reports=(report,))
        with self.assertRaises(events.Blocked):
            events.reconcile_lost(self.root, "muse", sandbox, "stale-moved report still on disk")

    def test_unreadable_review_dir_refuses_loss(self):
        """An incomplete search must refuse loss, never report an empty candidate list."""
        rid = "b1" + "0" * 30
        self._finished_lost_invocation("glm", rid)
        sandbox, source = self._lost_sandbox("glm", name="unreadable")
        reviews = source / ".ai" / "reviews"
        (reviews / "glm-x-20260917T152549-99.md").write_text("maybe here\n")
        # Python 3.13+ Path.rglob swallows nested filesystem errors, so the
        # search walks with os.walk onerror. Drive that hook the way a real
        # nested permission failure does — not a mocked top-level raise.
        original_walk = os.walk

        def walk_with_nested_error(top, *args, **kwargs):
            onerror = kwargs.get("onerror")
            yield from original_walk(top, *args, **kwargs)
            if onerror is not None and Path(top) == reviews:
                onerror(PermissionError(13, "nested directory is unreadable"))

        with patch("reviewer_events.os.walk", walk_with_nested_error):
            with self.assertRaises(events.Blocked):
                events.reconcile_lost(self.root, "glm", sandbox, "search cannot prove absence")

    def test_recorded_report_root_refuses_loss_across_custom_states(self):
        """A worker-recorded report directory outside .ai/reviews is searched too."""
        rid = "b4" + "0" * 30
        self._finished_lost_invocation("muse", rid)
        sandbox, source = self._lost_sandbox("muse", name="recorded-root",
                                             owner_line=f"evidence_owner=muse:{rid}")
        custom_a = self.root / "muse-state-a" / "jobs" / "rid" / "caller--custom"
        custom_a.mkdir(parents=True, exist_ok=True)
        report = custom_a / "muse-review-20261007T120000Z-2.md"
        report.write_text("# Muse review - custom A\n")
        import subprocess
        tool = str(self.toolkit / "tools" / "reviewer_events.py")
        env = {**os.environ, "AI_REVIEW_EVENT_DIR": str(self.root)}
        subprocess.check_call([sys.executable, tool, "note-report-root", "muse", rid, str(custom_a)],
                              env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        with patch.dict(os.environ, {"HOME": str(self.root / "other-home")}):
            with self.assertRaises(events.Blocked):
                events.reconcile_lost(self.root, "muse", sandbox, "report in recorded custom root")

    def test_unreadable_recorded_report_root_refuses_loss(self):
        """An unreadable report_search_roots file is an incomplete search, not an empty one."""
        rid = "b5" + "0" * 30
        self._finished_lost_invocation("muse", rid)
        sandbox, source = self._lost_sandbox("muse", name="unreadable-roots",
                                             owner_line=f"evidence_owner=muse:{rid}")
        marker = self.root / "evidence" / rid / "report_search_roots"
        marker.parent.mkdir(parents=True, exist_ok=True)
        marker.write_text(str(self.root / "somewhere") + "\n")
        original_read = Path.read_text

        def read_that_fails(self, *args, **kwargs):
            if self.name == "report_search_roots":
                raise PermissionError(13, "recorded roots are unreadable")
            return original_read(self, *args, **kwargs)

        with patch.object(Path, "read_text", read_that_fails):
            with self.assertRaises(events.Blocked):
                events.reconcile_lost(self.root, "muse", sandbox, "cannot read recorded roots")

    def test_positive_ledger_references_refuse_loss(self):
        """A finished row with evidence_references is publication proof."""
        rid = "b2" + "0" * 30
        row = {"schema_version": 1, "provider": "codex", "event": "started", "run_id": rid,
               "repo": str(self.toolkit), "head": self.sha, "caller": "codex",
               "timestamp": "2026-10-07T12:00:00+00:00"}
        self.write(row)
        events.require_report(self.root, "codex", rid)
        self.write({**row, "event": "finished", "exit_code": 0,
                    "evidence_references": [rid + "/" + ("a" * 64)]})
        sandbox, _ = self._lost_sandbox("codex", name="positive-ledger")
        with self.assertRaisesRegex(events.Blocked, "published evidence exists"):
            events.record_lost(self.root, "codex", rid, sandbox, "ledger says published")
        self.assertFalse((self.root / "evidence" / rid / "evidence-lost.json").exists())


if __name__ == "__main__":
    suite = unittest.main(verbosity=1, exit=False)
    failed = len(suite.result.failures) + len(suite.result.errors)
    skipped = len(suite.result.skipped)
    print(f"MAINTENANCE_COUNTS passed={suite.result.testsRun - failed - skipped} failed={failed} skipped={skipped}")
    sys.exit(0 if suite.result.wasSuccessful() else 1)

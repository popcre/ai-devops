#!/usr/bin/env python3
"""Lifecycle regressions for #2171; no network or model calls."""
import copy
import importlib.util
import json
import os
import re
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("fixer_state", ROOT / "tools/ci/review-fixer-state.py")
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
HEAD = "a" * 40
NEXT = "b" * 40


class TransportAttribution(unittest.TestCase):
    def test_fixed_label_preserves_shared_transport_environment_and_result(self):
        with patch.dict(os.environ, AI_GH_CALLER="untrusted-caller", GH_HOST="github.com"), patch.object(
                m.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, " result\n", "")) as run:
            self.assertEqual(m.gh("api", "repos/o/r"), "result")
            args, options = run.call_args
            self.assertEqual(args[0], [shutil.which("bash") or "bash", str(ROOT / "bin/ai-gh"), "api", "repos/o/r"])
            self.assertEqual(options["env"]["AI_GH_CALLER"], "review-fixer")
            self.assertEqual(options["env"]["GH_HOST"], "github.com")
            self.assertEqual(os.environ["AI_GH_CALLER"], "untrusted-caller")

    def test_attribution_never_converts_a_transport_failure_to_success(self):
        with patch.object(m.subprocess, "run", return_value=subprocess.CompletedProcess([], 19, "", "failure")):
            with self.assertRaises(subprocess.CalledProcessError) as failure:
                m.gh("api", "repos/o/r")
            self.assertEqual(failure.exception.returncode, 19)
            self.assertEqual(failure.exception.stderr, "failure")


def finding(number=7):
    return {"number": number, "state": "open", "labels": [{"name": "review-finding"}],
            "body": f"PR: https://github.com/o/r/pull/2\nHead SHA: `{HEAD}`\nReviewer: glm\n"}


def source():
    return {"number": 2, "state": "open", "user": {"login": "owner"},
            "head": {"ref": "owner/work", "sha": HEAD, "repo": {"full_name": "o/r"}},
            "base": {"ref": "main"}}


class StateTests(unittest.TestCase):
    def setUp(self):
        self.env = patch.dict(os.environ, GITHUB_REPOSITORY="o/r", GITHUB_EVENT_NAME="workflow_dispatch", AI_GH_SIGNATURE="Posted by test")
        self.env.start(); self.addCleanup(self.env.stop)
        self.issue = finding()
        self.pr = source()
        self.pulls = []
        self.commands = []
        self.fix_detail = {}
        self.graphql_paths = {}
        self.api_patch = patch.object(m, "api", side_effect=self.api)
        self.api_patch.start(); self.addCleanup(self.api_patch.stop)
        self.gh_patch = patch.object(m, "gh", side_effect=self.gh)
        self.gh_patch.start(); self.addCleanup(self.gh_patch.stop)
        self.paged_patch = patch.object(m, "paged", side_effect=self.paged)
        self.paged_patch.start(); self.addCleanup(self.paged_patch.stop)
        self.state = m.State()
        self.data, _ = self.state.source(self.issue)

    def gh(self, *args):
        self.commands.append(args)
        if args[:2] != ("api", "graphql"):
            return ""
        request = json.loads(Path(args[args.index("--input") + 1]).read_text())
        self.assertEqual(request["variables"], {"owner": "o", "name": "r"})
        numbers = [int(n) for n in re.findall(r"p_(\d+): pullRequest", request["query"])]
        self.assertLessEqual(len(numbers), 50)
        repo = {"nameWithOwner": "o/r"}
        for n in numbers:
            paths = self.graphql_paths.get(n, ["file.py"])
            repo[f"p_{n}"] = {"number": n, "files": {"totalCount": len(paths),
                               "nodes": [{"path": path} for path in paths[:100]],
                               "pageInfo": {"hasNextPage": len(paths) > 100}}}
        return json.dumps({"data": {"repository": repo}})

    def api(self, endpoint):
        if endpoint.endswith("/pulls/2"):
            return copy.deepcopy(self.pr)
        fix = re.fullmatch(r"repos/o/r/pulls/(\d+)", endpoint)
        if fix:
            detail = {"number": int(fix[1]), "state": "open", "mergeable": True,
                      "updated_at": m.now().strftime("%Y-%m-%dT%H:%M:%SZ")}
            detail.update(self.fix_detail)
            return detail
        if "/issues/" in endpoint:
            return copy.deepcopy(self.issue)
        if "/git/ref/heads/" in endpoint:
            return {"object": {"sha": HEAD}}
        raise AssertionError(endpoint)

    def paged(self, endpoint):
        if "/pulls?" in endpoint:
            return copy.deepcopy(self.pulls)
        if "/issues?" in endpoint:
            return [copy.deepcopy(self.issue)]
        if "/files?" in endpoint:
            return [{"filename": "file.py"}]
        raise AssertionError(endpoint)

    def test_cleanup_scan_filters_target_without_narrowing_sweep_or_collision_inventory(self):
        with patch.object(m, "paged", return_value=[]) as pages:
            self.state.retire("owner/work")
            pages.assert_called_once_with("repos/o/r/pulls?state=open&per_page=100&base=owner%2Fwork")
            pages.reset_mock()
            self.state.pulls()
            pages.assert_called_once_with("repos/o/r/pulls?state=open&per_page=100")

    def test_cleanup_plan_uses_event_branch_filter(self):
        with tempfile.TemporaryDirectory() as folder:
            event = Path(folder) / "event.json"
            event.write_text(json.dumps({"pull_request": self.pr}))
            with patch.dict(os.environ, GITHUB_EVENT_NAME="pull_request_target", GITHUB_EVENT_PATH=str(event)), patch.object(m, "paged", return_value=[]) as pages:
                self.assertEqual(self.state.plan(), {"include": []})
                pages.assert_called_once_with("repos/o/r/pulls?state=open&per_page=100&base=owner%2Fwork")

    def deferred(self):
        return any("--add-label" in c and "fixer-deferred" in c for c in self.commands)

    def test_current_finding_may_run(self):
        self.assertTrue(self.state.check(self.data))
        self.assertFalse(self.commands)

    def test_invalid_branch_receipts_are_rejected(self):
        for branch in ("", "-bad", "@", "a b", "a\nb", "a?b", "a[b", "a\\b",
                       "a..b", "a@{b", "a.", "/a", "a/", "a//b", ".a", "a/.b", "a.lock/b"):
            with self.subTest(branch=branch), self.assertRaises(ValueError):
                m.validate(dict(self.data, target_branch=branch), "o/r")
        for branch in ("owner/work", "release/v1.2", "feature_test", "fix+one"):
            m.validate(dict(self.data, target_branch=branch), "o/r")

    def test_legitimate_bot_owner_is_valid(self):
        m.validate(dict(self.data, owner="github-actions[bot]"), "o/r")
        for owner in ("--bad", "bad user", "[bot]", "user[other]"):
            with self.assertRaises(ValueError):
                m.validate(dict(self.data, owner=owner), "o/r")

    def test_assignment_failure_preserves_deferral_and_retirement(self):
        self.pr["head"]["sha"] = NEXT
        self.pulls = [self.fixer_pr(), dict(self.fixer_pr(), number=10)]
        def gh(*args):
            if "--add-assignee" in args:
                raise subprocess.CalledProcessError(1, "gh")
            self.commands.append(args)
            return ""
        with patch.object(m, "gh", side_effect=gh):
            self.assertFalse(self.state.check(self.data))
            self.state.retire("owner/work")
        self.assertTrue(self.deferred())
        for number in (9, 10):
            self.assertTrue(any(c[:3] == ("pr", "close", number) for c in self.commands))
        self.assertTrue(any("--body" in c and "@owner" in c[c.index("--body") + 1] for c in self.commands))

    def test_trusted_default_branch_adapters_preserve_github_authentication(self):
        with tempfile.TemporaryDirectory() as trusted:
            script = Path(trusted) / "scripts/review-fixer-lifecycle.mjs"
            script.parent.mkdir()
            script.touch()
            with patch.dict(os.environ, REVIEW_FIXER_TRUSTED_ROOT=trusted, GH_TOKEN="fixture-token", HOME=trusted), patch.object(
                    m.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, "", "")) as run, patch.object(
                    m.subprocess, "check_output", return_value="file.py\0"):
                self.assertTrue(self.state.check(self.data, "/unused"))
                self.pulls = [self.fixer_pr()]
                self.pr["head"]["sha"] = NEXT
                self.state.retire("owner/work")
                self.assertEqual(run.call_count, 2)
                for call in run.call_args_list:
                    env = call.kwargs.get("env", os.environ)
                    self.assertEqual(env["GH_TOKEN"], "fixture-token")
                    self.assertEqual(env["HOME"], trusted)
                    self.assertEqual(call.args[0][1], str(script))

    def test_moved_source_defers_to_owner_without_closing_finding(self):
        self.pr["head"]["sha"] = NEXT
        self.assertFalse(self.state.check(self.data))
        self.assertTrue(self.deferred())
        self.assertTrue(any("--add-assignee" in c and "owner" in c for c in self.commands))
        self.assertFalse(any(c[:2] == ("issue", "close") for c in self.commands))

    def test_closed_source_never_falls_back_to_main(self):
        self.pr["state"] = "closed"
        self.assertFalse(self.state.check(self.data))
        self.assertTrue(self.deferred())

    def test_fork_source_does_not_run(self):
        self.pr["head"]["repo"]["full_name"] = "other/r"
        self.assertFalse(self.state.check(self.data))

    def test_deleted_target_defers(self):
        real = self.api
        def api(endpoint):
            if "/git/ref/" in endpoint:
                raise subprocess.CalledProcessError(1, "gh", stderr="HTTP 404")
            return real(endpoint)
        with patch.object(m, "api", side_effect=api):
            self.assertFalse(self.state.check(self.data))
        self.assertTrue(self.deferred())

    def test_transient_api_failure_is_not_a_permanent_deferral(self):
        real = self.api
        def api(endpoint):
            if "/git/ref/" in endpoint:
                raise subprocess.CalledProcessError(1, "gh", stderr="HTTP 503")
            return real(endpoint)
        with patch.object(m, "api", side_effect=api), self.assertRaises(subprocess.CalledProcessError):
            self.state.check(self.data)
        self.assertFalse(self.deferred())

    def test_target_drift_refuses_publication(self):
        real = self.api
        with patch.object(m, "api", side_effect=lambda endpoint: {"object": {"sha": NEXT}} if "/git/ref/" in endpoint else real(endpoint)):
            self.assertFalse(self.state.check(self.data))

    def test_pending_fixer_defers_additional_finding(self):
        self.pulls = [{"number": 9, "base": {"ref": "owner/work"}, "head": {"ref": "review-fix/8"}}]
        self.assertFalse(self.state.check(self.data))
        self.assertTrue(self.deferred())

    def test_rerun_existing_fix_is_idempotent(self):
        self.pulls = [{"number": 9, "base": {"ref": "owner/work"}, "head": {"ref": "review-fix/7"}}]
        self.assertFalse(self.state.check(self.data))
        self.assertFalse(self.commands)

    def test_deferred_done_failed_and_closed_findings_do_not_rerun(self):
        for label in ("fixer-deferred", "fixer-done", "fixer-failed"):
            self.issue["labels"].append({"name": label})
            self.assertFalse(self.state.check(self.data))
            self.issue["labels"].pop()
        self.issue["state"] = "closed"
        self.assertFalse(self.state.check(self.data))

    def test_unlabelled_issue_cannot_start_fixer(self):
        self.issue["labels"] = []
        self.assertFalse(self.state.check(self.data))

    def test_missing_or_foreign_metadata_refuses(self):
        for body in ("no source", f"PR: https://github.com/foreign/r/pull/2\nHead SHA: `{HEAD}`", "PR: https://github.com/o/r/pull/2\nHead SHA: `bad`"):
            with self.assertRaises(ValueError):
                self.state.source(dict(self.issue, body=body))

    def test_owner_source_pr_is_excluded_from_overlap(self):
        self.pulls = [self.pr]
        with patch.object(m.subprocess, "check_output", return_value="file.py\0"):
            self.assertTrue(self.state.check(self.data, "/unused"))

    def test_other_owner_overlap_defers_not_resolves(self):
        self.pulls = [{"number": 3, "base": {"ref": "main"}, "head": {"ref": "other-work"}}]
        with patch.object(m.subprocess, "check_output", return_value="file.py\0"):
            self.assertFalse(self.state.check(self.data, "/unused"))
        self.assertTrue(self.deferred())

    def test_new_overlap_after_initial_check_still_refuses_publication(self):
        with patch.object(m.subprocess, "check_output", return_value="file.py\0") as git:
            self.assertTrue(self.state.check(self.data, "/unused"))
            self.pulls = [{"number": 3, "base": {"ref": "main"}, "head": {"ref": "owner-new-work"}}]
            self.assertFalse(self.state.check(self.data, "/unused"))
            self.assertIn(HEAD, git.call_args.args[0])
            self.assertIn("-z", git.call_args.args[0])
        self.assertTrue(self.deferred())

    def test_nul_paths_preserve_newlines_and_quotes(self):
        self.pulls = [{"number": 3, "base": {"ref": "main"}, "head": {"ref": "owner-new-work"}}]
        self.graphql_paths[3] = ['odd\n"file.py']
        with patch.object(m.subprocess, "check_output", return_value='odd\n"file.py\0'):
            self.assertFalse(self.state.check(self.data, "/unused"))

    def test_multiple_same_filtered_candidates_use_one_batch_and_same_owner(self):
        self.pulls = [self.pr,
                      {"number": 3, "base": {"ref": "main"}, "head": {"ref": "owner-first"}},
                      {"number": 4, "base": {"ref": "owner/work"}, "head": {"ref": "owner-second"}},
                      {"number": 5, "base": {"ref": "unrelated"}, "head": {"ref": "ignore"}},
                      {"number": 6, "base": {"ref": "other"}, "head": {"ref": "review-fix/6"}}]
        self.graphql_paths[3] = ["not-changed.py"]
        with patch.object(m.subprocess, "check_output", return_value="file.py\0"):
            self.assertFalse(self.state.check(self.data, "/unused"))
        queries = [c for c in self.commands if c[:2] == ("api", "graphql")]
        self.assertEqual(len(queries), 1)
        self.assertTrue(any("--body" in c and "overlapping owner work in PR #4" in c[c.index("--body") + 1] for c in self.commands))
        self.assertTrue(any("--add-assignee" in c and "owner" in c for c in self.commands))

    def test_empty_candidates_do_not_query_file_inventory(self):
        with patch.object(m, "gh", side_effect=AssertionError("empty set needs no query")), patch.object(m, "paged", side_effect=AssertionError("empty set needs no fallback")):
            self.assertEqual(self.state.candidate_files([]), {})

    def test_batches_never_exceed_fifty_aliases(self):
        numbers = list(range(1, 103))
        self.assertEqual(set(self.state.candidate_files([{"number": n} for n in numbers])), set(numbers))
        self.assertEqual(sum(c[:2] == ("api", "graphql") for c in self.commands), 3)

    def test_only_truncated_candidate_uses_complete_rest_fallback(self):
        paths = [f"file-{n}.py" for n in range(101)]
        self.graphql_paths[3] = paths
        with patch.object(m, "paged", return_value=[{"filename": p} for p in paths]) as fallback:
            inventory = self.state.candidate_files([{"number": 3}, {"number": 4}])
        self.assertEqual(inventory, {3: set(paths), 4: {"file.py"}})
        fallback.assert_called_once_with("repos/o/r/pulls/3/files?per_page=100")
        self.assertEqual(sum(c[:2] == ("api", "graphql") for c in self.commands), 1)

    def test_truncated_rest_fallback_cannot_hide_missing_or_invalid_files(self):
        self.graphql_paths[3] = [f"file-{n}.py" for n in range(101)]
        for rows in ([{"filename": "file.py"}], [{"filename": None}], [{"filename": "../file.py"}], None):
            with patch.object(m, "paged", return_value=rows), self.assertRaises(ValueError):
                self.state.candidate_files([{"number": 3}])

    def test_batch_query_input_is_protected_and_removed_after_api_error(self):
        captured = []
        def fail(*args):
            path = Path(args[args.index("--input") + 1]); captured.append(path)
            self.assertTrue(path.is_file())
            if os.name != "nt":
                self.assertEqual(path.stat().st_mode & 0o077, 0)
            raise subprocess.CalledProcessError(1, "gh")
        with patch.object(m, "gh", side_effect=fail), self.assertRaises(subprocess.CalledProcessError):
            self.state.candidate_files([{"number": 3}])
        self.assertFalse(captured[0].exists())

    def test_invalid_candidate_alias_numbers_refuse_before_query(self):
        for candidates in ([{"number": True}], [{"number": -1}], [{"number": "3}"}], [{"number": 2147483648}], [{"number": 3}, {"number": 3}]):
            with patch.object(m, "gh", side_effect=AssertionError("invalid alias must not query")), self.assertRaises(ValueError):
                self.state.candidate_files(candidates)

    def test_malformed_or_partial_graphql_inventory_never_clears_collision(self):
        valid = {"data": {"repository": {"nameWithOwner": "o/r", "p_3": {"number": 3, "files": {
            "totalCount": 1, "nodes": [{"path": "file.py"}], "pageInfo": {"hasNextPage": False}}}}}}
        bad = [None, {}, {"errors": [{"message": "denied"}], "data": valid["data"]},
               {"errors": None, "data": valid["data"]}, {"data": None}, {"data": {"repository": None}}]
        for route, value in ((["nameWithOwner"], "foreign/r"), (["p_3"], None), (["p_3", "number"], 4),
                             (["p_3", "number"], True), (["p_3", "files"], None),
                             (["p_3", "files", "totalCount"], True), (["p_3", "files", "totalCount"], -1),
                             (["p_3", "files", "nodes"], None), (["p_3", "files", "nodes"], [None]),
                             (["p_3", "files", "nodes"], [{"path": None}]),
                             (["p_3", "files", "nodes"], [{"path": ""}]),
                             (["p_3", "files", "nodes"], [{"path": "bad\0path"}]),
                             (["p_3", "files", "nodes"], [{"path": "/file.py"}]),
                             (["p_3", "files", "nodes"], [{"path": "../file.py"}]),
                             (["p_3", "files", "nodes"], [{"path": "a/../file.py"}]),
                             (["p_3", "files", "nodes"], [{"path": "a//file.py"}]),
                             (["p_3", "files", "pageInfo"], None),
                             (["p_3", "files", "pageInfo", "hasNextPage"], 0),
                             (["p_3", "files", "pageInfo", "hasNextPage"], True),
                             (["p_3", "files", "totalCount"], 2)):
            response = copy.deepcopy(valid); obj = response["data"]["repository"]
            for key in route[:-1]: obj = obj[key]
            obj[route[-1]] = value; bad.append(response)
        self.pulls = [{"number": 3, "base": {"ref": "main"}, "head": {"ref": "other-work"}}]
        for response in bad:
            with self.subTest(response=response), patch.object(m, "gh", return_value=json.dumps(response)), patch.object(m.subprocess, "check_output", return_value="file.py\0"), self.assertRaises(ValueError):
                self.state.check(self.data, "/unused")
        self.assertFalse(self.deferred())

    def test_unrelated_target_work_does_not_collide(self):
        self.pulls = [{"number": 3, "base": {"ref": "unrelated"}, "head": {"ref": "other-work"}}]
        with patch.object(m.subprocess, "check_output", return_value="file.py\0"):
            self.assertTrue(self.state.check(self.data, "/unused"))

    def fixer_pr(self):
        return {"number": 9, "base": {"ref": "owner/work"}, "head": {"ref": "review-fix/7", "repo": {"full_name": "o/r"}}, "body": m.encoded_marker(self.data)}

    def test_stale_fix_retires_but_finding_stays_open(self):
        self.pulls = [self.fixer_pr()]
        self.pr["head"]["sha"] = NEXT
        self.state.retire("owner/work")
        self.assertTrue(any(c[:3] == ("pr", "close", 9) for c in self.commands))
        self.assertFalse(any(c[:2] == ("issue", "close") for c in self.commands))

    def test_stale_source_blocks_merge(self):
        # #3384: found by any pull request's verify run, with no fixer run.
        self.pulls = [self.fixer_pr()]
        self.state.retire_moved()
        self.assertFalse(self.commands, "a fix whose source did not change is left alone")
        self.pr["head"]["sha"] = NEXT
        self.state.retire_moved()
        self.assertTrue(any(c[:3] == ("pr", "close", 9) for c in self.commands))
        self.assertTrue(self.deferred())
        self.assertFalse(any(c[:2] == ("issue", "close") for c in self.commands))

    def test_moved_check_leaves_idle_and_conflicting_fixes_to_the_locked_sweep(self):
        self.pulls = [self.fixer_pr()]
        self.fix_detail = {"mergeable": False, "updated_at": "2026-01-01T00:00:00Z"}
        self.state.retire_moved()
        self.assertFalse(self.commands)

    def redispatched(self):
        return any("--add-label" in c and "fixer-redispatched" in c for c in self.commands)

    def test_closed_finding_closes_fix_pr_and_keeps_branch(self):
        self.issue["state"] = "closed"
        self.pulls = [self.fixer_pr()]
        self.state.retire("owner/work")
        self.assertTrue(any(c[:3] == ("pr", "close", 9) for c in self.commands))
        self.assertFalse(self.deferred())
        self.assertFalse(self.redispatched())
        self.assertFalse(any(c[:2] == ("issue", "close") for c in self.commands))
        self.assertFalse(any("branch" in str(c) and "delete" in str(c) for c in self.commands))

    def test_idle_fix_pr_is_retired_and_finding_re_dispatched_once(self):
        self.fix_detail = {"updated_at": (m.now() - m.timedelta(hours=49)).strftime("%Y-%m-%dT%H:%M:%SZ")}
        self.pulls = [self.fixer_pr()]
        self.state.retire("owner/work")
        self.assertTrue(any(c[:3] == ("pr", "close", 9) for c in self.commands))
        self.assertTrue(self.redispatched())
        self.assertFalse(self.deferred())
        self.assertTrue(any(c[:3] == ("issue", "edit", 7) and "--remove-label" in c for c in self.commands))
        self.assertFalse(any(c[:2] == ("issue", "close") for c in self.commands))

    def test_invalid_activity_timestamp_leaves_fix_open(self):
        self.pulls = [self.fixer_pr()]
        for detail in ({}, {"updated_at": None}, {"updated_at": "invalidZ"}):
            self.fix_detail = detail
            self.state.retire("owner/work")
        self.assertFalse(any(c[:2] == ("pr", "close") for c in self.commands))

    def test_closed_unlabelled_issue_cannot_retire_fix(self):
        self.issue.update(state="closed", labels=[])
        self.pulls = [self.fixer_pr()]
        self.state.retire("owner/work")
        self.assertFalse(any(c[:2] == ("pr", "close") for c in self.commands))

    def test_deferred_finding_keeps_its_redispatch_when_fix_conflicts(self):
        self.issue["labels"].append({"name": "fixer-deferred"})
        self.fix_detail = {"mergeable": False}
        self.pulls = [self.fixer_pr()]
        self.state.retire("owner/work")
        self.assertTrue(any(c[:3] == ("pr", "close", 9) for c in self.commands))
        self.assertFalse(self.redispatched())
        self.assertFalse(any("--remove-label" in c for c in self.commands))

    def test_idle_limit_boundary_is_thirty_minutes(self):
        self.pulls = [self.fixer_pr()]
        for mins, stale in ((29, False), (31, True)):
            self.fix_detail = {"updated_at": (m.now() - m.timedelta(minutes=mins)).strftime("%Y-%m-%dT%H:%M:%SZ")}
            self.assertEqual(self.state.fix_pr_stale(self.pulls[0]) is not None, stale, mins)

    def test_conflicting_fix_pr_is_retired_and_finding_re_dispatched_once(self):
        self.fix_detail = {"mergeable": False}
        self.pulls = [self.fixer_pr()]
        self.state.retire("owner/work")
        self.assertTrue(any(c[:3] == ("pr", "close", 9) for c in self.commands))
        self.assertTrue(self.redispatched())
        self.assertFalse(self.deferred())

    def test_second_stale_retirement_defers_instead_of_redispatching(self):
        self.issue["labels"] = [{"name": "review-finding"}, {"name": "fixer-redispatched"}]
        self.fix_detail = {"mergeable": False}
        self.pulls = [self.fixer_pr()]
        self.state.retire("owner/work")
        self.assertTrue(any(c[:3] == ("pr", "close", 9) for c in self.commands))
        self.assertTrue(self.deferred())
        self.assertFalse(self.redispatched())

    def test_fresh_mergeable_fix_pr_is_left_open(self):
        self.pulls = [self.fixer_pr()]
        self.state.retire("owner/work")
        self.assertFalse(self.commands)

    def test_current_and_legacy_fix_prs_are_not_guessed_stale(self):
        self.pulls = [self.fixer_pr()]
        self.state.retire("owner/work")
        self.pulls[0]["body"] = "legacy fix"
        self.state.retire("owner/work")
        self.assertFalse(self.commands)

    def test_generated_legacy_fix_retires_with_exact_issue_source_target(self):
        pr = self.fixer_pr()
        pr["body"] = "Closes #7\n\nPosted by review-fixer workflow run 123"
        self.pulls = [pr]
        self.pr["head"]["sha"] = NEXT
        self.state.retire("owner/work")
        self.assertTrue(any(c[:3] == ("pr", "close", 9) for c in self.commands))
        self.assertTrue(self.deferred())

    def test_lookalike_legacy_manual_pr_is_not_retired(self):
        pr = self.fixer_pr()
        pr["body"] = "Closes #7\n\nPosted by a person"
        self.pulls = [pr]
        self.pr["head"]["sha"] = NEXT
        self.state.retire("owner/work")
        self.assertFalse(self.commands)

    def test_hostile_receipt_cannot_retire_foreign_issue(self):
        pr = self.fixer_pr()
        for bad in (dict(self.data, issue=8), dict(self.data, repository="foreign/r"), dict(self.data, owner="--bad"), dict(self.data, reviewed_head="bad")):
            pr["body"] = m.encoded_marker(bad)
            self.pulls = [pr]
            self.state.retire("owner/work")
        self.assertFalse(self.commands)

    def test_foreign_fork_cannot_forge_same_named_fixer_receipt(self):
        pr = self.fixer_pr()
        pr["head"]["repo"]["full_name"] = "foreign/r"
        self.pulls = [pr]
        self.pr["head"]["sha"] = NEXT
        with patch.object(self.state, "issue", side_effect=AssertionError("foreign PR cannot dereference issue")):
            self.state.retire("owner/work")
        self.assertFalse(self.commands)

    def test_business_issue_cannot_be_deferred_by_forged_fixer(self):
        self.pulls = [self.fixer_pr()]
        self.issue["labels"] = []
        self.pr["head"]["sha"] = NEXT
        self.state.retire("owner/work")
        self.assertFalse(self.commands)

    def test_receipt_must_bind_actual_finding_reviewed_commit(self):
        self.pr["head"]["sha"] = NEXT
        for bad in (dict(self.data, reviewed_head=NEXT, target_head=NEXT),
                    dict(self.data, target_head=NEXT), dict(self.data, owner="other-owner"),
                    dict(self.data, source_pr=8)):
            pr = self.fixer_pr()
            pr["body"] = m.encoded_marker(bad)
            self.pulls = [pr]
            self.state.retire("owner/work")
        self.assertFalse(self.commands)

    def test_receipt_target_commit_must_equal_reviewed_commit(self):
        with self.assertRaises(ValueError):
            m.validate(dict(self.data, target_head=NEXT), "o/r", self.fixer_pr())

    def test_stale_source_at_prepare_defers_to_named_owner(self):
        self.pr["head"]["sha"] = NEXT
        data, _ = self.state.source(self.issue)
        self.assertEqual(data["target_head"], NEXT)
        self.assertFalse(self.state.check(data))
        self.assertTrue(self.deferred())
        self.assertTrue(any("--add-assignee" in c and "owner" in c for c in self.commands))

    def test_retirement_api_failure_still_refuses_visibly(self):
        self.pulls = [self.fixer_pr()]
        with patch.object(self.state, "issue", side_effect=subprocess.CalledProcessError(1, "gh")), self.assertRaises(subprocess.CalledProcessError):
            self.state.retire("owner/work")
        self.assertFalse(self.commands)

    def test_marker_escapes_comment_terminators(self):
        data = dict(self.data, evidence="x --> <script>")
        text = m.encoded_marker(data, m.INVALID)
        self.assertEqual(text.count("-->"), 1)
        self.assertEqual(m.marker(text, m.INVALID), data)

    def test_sweep_groups_all_pending_findings_and_existing_fix_targets(self):
        self.pulls = [{"base": {"ref": "other"}, "head": {"ref": "review-fix/9"}}]
        plan = self.state.plan()
        self.assertEqual({x["target"]: x["issues"] for x in plan["include"]}, {"other": [], "owner/work": [7]})
        self.assertTrue(all(len(x["key"]) == 64 for x in plan["include"]))

    def test_scheduled_fixer_accepts_an_issue_from_live_reporter_code(self):
        with tempfile.TemporaryDirectory() as tmp:
            fixture = ROOT / "tests/fixtures/mock-gh-ci-red.sh"
            mock_gh = Path(tmp) / "gh"
            shutil.copyfile(fixture, mock_gh)
            mock_gh.chmod(0o755)
            issue_body = Path(tmp) / "issue.md"
            environment = dict(os.environ, PATH=tmp + os.pathsep + os.environ["PATH"],
                               GH_LOG=str(Path(tmp) / "gh.log"), GH_BODY_FILE=str(issue_body),
                               GH_FIXTURE_ISSUE="", GH_LOOKUP_FAIL_ONCE="")
            subprocess.run(
                [shutil.which("bash") or "bash", str(ROOT / "tools/ci/report-scheduled-failure.sh"),
                 "--run-url", "https://github.com/o/r/actions/runs/1", "--repo", "o/r",
                 "--per-test", "--results", "windows-offline=failure", "--event", "pull_request",
                 "--pr-number", "2", "--head-sha", HEAD],
                env=environment, check=True, capture_output=True, text=True,
            )
            self.issue.update(body=issue_body.read_text(encoding="utf-8"), labels=[{"name": "ci-red"}])

        with patch.object(m, "paged", side_effect=lambda endpoint:
                          [self.issue] if "labels=ci-red" in endpoint else []):
            plan = self.event_plan("schedule", {})
        self.assertEqual([(item["target"], item["issues"]) for item in plan["include"]],
                         [("owner/work", [7])])
        recorded, _ = self.state.source(self.issue)
        self.assertEqual(recorded["reviewed_head"], HEAD)
        self.assertTrue(self.state.check(recorded))

        self.pulls = [self.fixer_pr()]
        self.pr["head"]["sha"] = NEXT
        self.state.retire("owner/work")
        self.assertTrue(any(c[:3] == ("pr", "close", 9) for c in self.commands))
        self.assertFalse(any(c[:2] == ("issue", "close") for c in self.commands))

    def event_plan(self, event, payload, number=None):
        with tempfile.TemporaryDirectory() as tmp:
            event_path = Path(tmp) / "event.json"
            event_path.write_text(json.dumps(payload), encoding="utf-8")
            with patch.dict(os.environ, GITHUB_EVENT_NAME=event, GITHUB_EVENT_PATH=str(event_path)):
                return self.state.plan(number)

    def test_cleanup_events_only_select_exact_affected_target_without_model_work(self):
        self.pulls = [self.fixer_pr(), {"base": {"ref": "other"}, "head": {"ref": "review-fix/9"}}]
        for event, payload in (("pull_request", {"pull_request": self.pr}),
                               ("pull_request_target", {"pull_request": self.pr})):
            plan = self.event_plan(event, payload)
            self.assertEqual([(x["target"], x["issues"]) for x in plan["include"]], [("owner/work", [])])

    def test_push_and_delete_events_are_unsupported(self):
        with self.assertRaises(ValueError):
            self.event_plan("push", {"ref": "refs/heads/owner/work"})
        with self.assertRaises(ValueError):
            self.event_plan("delete", {"ref": "owner/work", "ref_type": "branch"})

    def test_unrelated_branch_update_selects_no_existing_fixer(self):
        pr = copy.deepcopy(self.pr)
        pr["head"]["ref"] = "unrelated"
        self.pulls = [self.fixer_pr()]
        self.assertEqual(self.event_plan("pull_request_target", {"pull_request": pr}), {"include": []})

    def test_generated_fixer_branch_has_no_jobs(self):
        pr = copy.deepcopy(self.pr)
        pr["head"]["ref"] = "review-fix/7"
        with patch.object(self.state, "pulls", side_effect=AssertionError("unnecessary API query")):
            self.assertEqual(self.event_plan("pull_request_target", {"pull_request": pr}), {"include": []})

    def test_fork_pr_updates_never_target_same_named_local_branch(self):
        pr = copy.deepcopy(self.pr)
        pr["head"]["repo"]["full_name"] = "foreign/r"
        self.pulls = [self.fixer_pr()]
        self.assertEqual(self.event_plan("pull_request_target", {"pull_request": pr}), {"include": []})
        pr["head"]["repo"] = None
        self.assertEqual(self.event_plan("pull_request_target", {"pull_request": pr}), {"include": []})

    def test_explicit_issue_dispatch_cleans_only_its_target(self):
        self.pulls = [self.fixer_pr(), {"base": {"ref": "other"}, "head": {"ref": "review-fix/9"}}]
        for event in ("workflow_dispatch", "issues"):
            plan = self.event_plan(event, {}, 7)
            self.assertEqual([(x["target"], x["issues"]) for x in plan["include"]], [("owner/work", [7])])

    def test_unknown_and_malformed_events_fail_without_broad_sweep(self):
        for event, payload in (("unknown", {}), ("push", {"ref": "refs/heads/x"}), ("delete", {"ref": "x", "ref_type": "branch"}),
                               ("pull_request_target", {}), ("pull_request_target", {"pull_request": {"head": {"repo": {}}}}),
                               ("pull_request_target", {"pull_request": {"head": {}}}),
                               ("issues", {})):
            with patch.object(self.state, "pulls", side_effect=AssertionError("broad sweep is forbidden")), self.assertRaises(ValueError):
                self.event_plan(event, payload)
        with patch.dict(os.environ, GITHUB_EVENT_NAME="push", GITHUB_EVENT_PATH=""), self.assertRaises(ValueError):
            self.state.plan()

    def test_sweep_never_recreates_deferred_work(self):
        self.issue["labels"].append({"name": "fixer-deferred"})
        self.assertEqual(self.state.plan(), {"include": []})

    def test_workflow_conditions_do_not_embed_unquoted_yaml_mapping_values(self):
        workflow = (ROOT / ".github/workflows/review-fixer.yml").read_text()
        for line in workflow.splitlines():
            if not line.lstrip().startswith("if:"):
                continue
            expression = line.split("if:", 1)[1].strip()
            if not expression.startswith(("'", '"', ">", "|")):
                self.assertNotRegex(expression, r":\s", "unquoted colon-space prevents the workflow from registering")

    def test_workflow_serializes_repository_target_for_all_entry_points(self):
        workflow = (ROOT / ".github/workflows/review-fixer.yml").read_text()
        self.assertIn("group: review-fixer-${{ github.repository }}-${{ matrix.key }}", workflow)
        self.assertIn("cancel-in-progress: false", workflow)
        self.assertIn("python3 toolkit/tools/ci/review-fixer-state.py retire", workflow)
        self.assertIn("caller-trusted", workflow)

    def test_push_and_delete_triggers_are_removed(self):
        workflow = (ROOT / ".github/workflows/review-fixer.yml").read_text()
        self.assertNotIn("\n  push:", workflow)
        self.assertNotIn("\n  delete:", workflow)

    def test_pull_requests_start_no_fixer_run_and_verify_checks_moved_sources(self):
        workflow = (ROOT / ".github/workflows/review-fixer.yml").read_text(encoding="utf-8")
        triggers = workflow.split("\non:\n", 1)[1].split("\npermissions:", 1)[0]
        self.assertNotRegex(triggers, r"(?m)^  pull_request")
        verify = (ROOT / ".github/workflows/verify.yml").read_text(encoding="utf-8")
        job = re.search(r"^  stale-fixes:\n(.*?)(?=^  [a-z][a-z-]*:|\Z)", verify, re.M | re.S)[1]
        for text in ("github.event_name == 'merge_group'", "github.event_name == 'pull_request'",
                     "github.event.pull_request.head.repo.full_name == github.repository",
                     "ref: main", "continue-on-error: true", "review-fixer-state.py retire-moved"):
            self.assertIn(text, job)
        self.assertNotIn("stale-fixes", verify.replace("  stale-fixes:\n", "", 1), "no other job waits for it")

    def test_finding_closed_events_fire(self):
        workflow = (ROOT / ".github/workflows/review-fixer.yml").read_text()
        self.assertIn("types: [labeled, closed]", workflow)

    def test_prepare_accepts_ci_red_and_closed_events(self):
        workflow = (ROOT / ".github/workflows/review-fixer.yml").read_text()
        self.assertIn("github.event.label.name == 'ci-red'", workflow)
        self.assertIn("github.event.action == 'closed'", workflow)

    def test_prepare_and_fix_share_the_existing_caller_runner_contract(self):
        workflow = (ROOT / ".github/workflows/review-fixer.yml").read_text()
        expected = "${{ fromJSON(inputs.runner_labels || '[\"self-hosted\", \"ai-devops-ai\"]') }}"
        for job in ("prepare", "fix"):
            block = re.search(r"^  " + job + r":\n(.*?)(?=^  [A-Za-z][A-Za-z0-9_-]*:|\Z)", workflow, re.M | re.S)
            self.assertIsNotNone(block)
            runners = re.findall(r"^    runs-on: (.+)$", block[1], re.M)
            self.assertEqual(runners, [expected])


class MergedFixForward(unittest.TestCase):
    """#2367: a finding whose source PR merged is fixed forward on the default
    branch, lands as its own queued PR, and is never parked on a person for a
    condition that clears by itself."""

    def setUp(self):
        env = patch.dict(os.environ, GITHUB_REPOSITORY="o/r", GITHUB_EVENT_NAME="schedule", AI_GH_SIGNATURE="Posted by test")
        env.start(); self.addCleanup(env.stop)
        self.pr = source()
        self.pr.update(state="closed", merged=True, merge_commit_sha=NEXT)
        self.comparison = {"status": "ahead", "base_commit": {"sha": NEXT}, "merge_base_commit": {"sha": NEXT}}
        self.repository = {"full_name": "o/r", "default_branch": "main"}
        self.issue = finding()
        self.open_pulls, self.commands, self.user_commands = [], [], []
        self.fix_detail = {"state": "open", "mergeable": True, "updated_at": m.now().strftime("%Y-%m-%dT%H:%M:%SZ")}
        self.closing, self.forward = [], (False, False, False)
        self.merge_refusals = 0
        for name, effect in (("api", self.api), ("gh", self.gh), ("gh_user", self.gh_user), ("paged", self.paged)):
            patcher = patch.object(m, name, side_effect=effect)
            patcher.start(); self.addCleanup(patcher.stop)
        self.state = m.State()
        for name, effect in (("closing_prs", lambda issue: list(self.closing)),
                             ("forward_pr_state", lambda number: self.forward)):
            patcher = patch.object(self.state, name, side_effect=effect)
            patcher.start(); self.addCleanup(patcher.stop)
        self.data, _ = self.state.source(self.issue)

    def api(self, endpoint):
        if endpoint == "repos/o/r/pulls/2": return copy.deepcopy(self.pr)
        if endpoint in ("repos/o/r/pulls/9", "repos/o/r/pulls/10"): return {"number": int(endpoint.rsplit("/", 1)[1]), **self.fix_detail}
        if endpoint == "repos/o/r": return copy.deepcopy(self.repository)
        if endpoint == "repos/o/r/git/ref/heads/owner%2Fwork": return {"object": {"sha": HEAD}}
        if endpoint == f"repos/o/r/compare/{NEXT}...main": return copy.deepcopy(self.comparison)
        if endpoint == "repos/o/r/issues/7": return copy.deepcopy(self.issue)
        raise AssertionError(endpoint)

    def gh(self, *args):
        self.commands.append(args)
        return ""

    def gh_user(self, *args):
        self.user_commands.append(args)
        if self.merge_refusals:
            self.merge_refusals -= 1
            raise subprocess.CalledProcessError(1, args, "", "refused")
        return ""

    def paged(self, endpoint):
        if "/pulls?" in endpoint: return copy.deepcopy(self.open_pulls)
        if "labels=review-finding" in endpoint: return [copy.deepcopy(self.issue)]
        if "/issues?" in endpoint: return []
        raise AssertionError(endpoint)

    def labelled(self, name):
        return any("--add-label" in c and name in c for c in self.commands)

    def fix_pr(self, data=None, base="main"):
        return {"number": 9, "base": {"ref": base}, "head": {"ref": "review-fix/7", "repo": {"full_name": "o/r"}},
                "body": m.encoded_marker(data or self.data)}

    def test_merged_source_targets_the_default_branch_at_its_merge(self):
        self.assertIs(self.data["fix_forward"], True)
        self.assertEqual((self.data["target_branch"], self.data["target_head"]), ("main", NEXT))
        self.assertNotIn("analysis_only", self.data)
        self.assertIsNone(self.state.current(self.data))

    def test_commits_pushed_after_the_review_do_not_stop_a_merged_finding(self):
        self.pr["head"]["sha"] = "c" * 40
        self.assertIsNone(self.state.current(self.data))
        self.assertTrue(self.state.check(self.data))
        self.assertFalse(self.labelled("fixer-deferred"))

    def test_closed_unmerged_source_never_falls_back_to_the_default_branch(self):
        self.pr["merged"] = False
        self.assertIn("identity changed", self.state.current(self.data))
        data, _ = self.state.source(self.issue)
        self.assertNotIn("fix_forward", data)
        self.assertEqual(self.state.current(data), "source PR is closed")

    def test_changed_merge_and_default_branch_refuse(self):
        self.pr["merge_commit_sha"] = HEAD
        self.assertIn("identity changed", self.state.current(self.data))
        self.pr["merge_commit_sha"] = NEXT
        self.repository["default_branch"] = "changed"
        self.assertIn("current default branch", self.state.current(self.data))

    def test_source_merged_into_another_branch_is_not_fixed_on_the_default_branch(self):
        self.pr["base"]["ref"] = "release"
        data, _ = self.state.source(self.issue)
        self.assertIn("current default branch", self.state.current(data))

    def test_nonancestor_or_incomplete_comparison_refuses(self):
        for value in ({"status": "diverged", "base_commit": {"sha": NEXT}, "merge_base_commit": {"sha": HEAD}},
                      {"status": "ahead"}, {"status": "behind", "base_commit": {"sha": NEXT}, "merge_base_commit": {"sha": NEXT}}):
            self.comparison = value
            self.assertIn("not an ancestor", self.state.current(self.data))

    def test_forged_receipt_cannot_claim_fix_forward_for_an_unmerged_source(self):
        self.pr.update(state="open", merged=False)
        self.assertIn("identity changed", self.state.current(self.data))
        with self.assertRaises(ValueError):
            m.validate({**self.data, "fix_forward": "yes"}, "o/r")

    def test_other_findings_fix_prs_do_not_block_or_park_this_one(self):
        self.open_pulls = [{"number": 11, "base": {"ref": "main"}, "head": {"ref": "review-fix/8"}},
                           {"number": 12, "base": {"ref": "main"}, "head": {"ref": "someone/work"}}]
        self.assertTrue(self.state.check(self.data))
        self.assertFalse(self.commands)

    def test_existing_own_fix_pr_and_a_pr_already_closing_the_finding_leave_it_pending(self):
        self.open_pulls = [self.fix_pr()]
        self.assertFalse(self.state.check(self.data))
        self.open_pulls, self.closing = [], [41]
        self.assertFalse(self.state.check(self.data))
        self.assertFalse(self.commands, "a self-clearing condition must not label, comment or assign")

    def test_changed_paths_compare_against_the_checkout_start_not_the_merge(self):
        with patch.object(m.subprocess, "check_output", return_value="a.py\0") as output:
            self.assertEqual(self.state.changed_paths(self.data, "/work"), {"a.py"})
            self.assertIn("refs/remotes/origin/" + self.data["target_branch"], output.call_args[0][0])
            self.assertNotIn(NEXT, output.call_args[0][0])

    def test_changed_paths_still_see_the_fix_after_it_is_committed(self):
        branch = self.data["target_branch"]
        with tempfile.TemporaryDirectory() as tmp:
            origin, work = os.path.join(tmp, "origin"), os.path.join(tmp, "work")

            def run(*a, cwd=None):
                subprocess.run(["git", *a], cwd=cwd, check=True, capture_output=True)

            def ident(cwd):
                run("config", "user.email", "t@example.invalid", cwd=cwd)
                run("config", "user.name", "t", cwd=cwd)

            run("init", "-q", "-b", branch, origin)
            ident(origin)
            Path(origin, "base.txt").write_text("x")
            run("add", ".", cwd=origin)
            run("commit", "-qm", "base", cwd=origin)
            run("clone", "-q", "--branch", branch, origin, work)
            ident(work)
            run("checkout", "-qb", "fix", cwd=work)
            Path(work, "fix.py").write_text("y")
            run("add", "fix.py", cwd=work)
            self.assertEqual(self.state.changed_paths(self.data, work), {"fix.py"})
            run("commit", "-qm", "fix", cwd=work)
            self.assertEqual(self.state.changed_paths(self.data, work), {"fix.py"})

    def test_changed_paths_report_both_names_of_a_rename(self):
        with tempfile.TemporaryDirectory() as work:
            def run(*a):
                subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid", *a],
                               cwd=work, check=True, capture_output=True)

            run("init", "-q")
            Path(work, "old.py").write_text("same content\n" * 20)
            run("add", ".")
            run("commit", "-qm", "base")
            run("update-ref", "refs/remotes/origin/" + self.data["target_branch"], "HEAD")
            run("mv", "old.py", "new.py")
            self.assertEqual(self.state.changed_paths(self.data, work), {"old.py", "new.py"})

    def test_trusted_adapter_collision_still_defers_a_fix_forward_change(self):
        with tempfile.TemporaryDirectory() as trusted:
            (Path(trusted) / "scripts").mkdir()
            (Path(trusted) / "scripts/review-fixer-lifecycle.mjs").write_text("")
            refused = subprocess.CompletedProcess([], 3, '{"state":"defer","reason":"claim #5"}', "")
            with patch.dict(os.environ, REVIEW_FIXER_TRUSTED_ROOT=trusted), patch.object(
                    m.subprocess, "check_output", return_value="supabase/migrations/1.sql\0"), patch.object(
                    m.subprocess, "run", return_value=refused):
                self.assertFalse(self.state.check(self.data, "/work"))
        self.assertTrue(self.labelled("fixer-deferred"))

    def test_automerge_uses_the_runner_login_and_falls_back_to_a_strategy(self):
        self.assertTrue(self.state.automerge(9))
        self.assertEqual(self.user_commands, [("pr", "merge", 9, "--repo", "o/r", "--auto")])
        self.user_commands, self.merge_refusals = [], 1
        self.assertTrue(self.state.automerge(9))
        self.assertEqual(self.user_commands[-1], ("pr", "merge", 9, "--repo", "o/r", "--auto", "--squash"))
        self.merge_refusals = 2
        self.assertFalse(self.state.automerge(9))
        self.assertFalse(self.commands, "the read-only workflow token never merges")

    def test_gh_user_drops_the_workflow_token(self):
        fresh = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(fresh)
        done = subprocess.CompletedProcess([], 0, "ok\n", "")
        with patch.dict(os.environ, GH_TOKEN="workflow", GITHUB_TOKEN="workflow"), patch.object(
                fresh.subprocess, "run", return_value=done) as run:
            self.assertEqual(fresh.gh_user("pr", "merge", 9), "ok")
            environment = run.call_args[1]["env"]
            self.assertNotIn("GH_TOKEN", environment)
            self.assertNotIn("GITHUB_TOKEN", environment)
            self.assertEqual(environment["AI_GH_CALLER"], "review-fixer")

    def test_fresh_fix_forward_pr_is_queued_to_merge_and_left_open(self):
        self.open_pulls = [self.fix_pr()]
        self.state.retire("main")
        self.assertEqual(self.user_commands, [("pr", "merge", 9, "--repo", "o/r", "--auto")])
        self.assertFalse(any(c[:2] == ("pr", "close") for c in self.commands))

    def test_fix_forward_pr_already_set_to_merge_is_not_queued_twice(self):
        self.open_pulls, self.forward = [self.fix_pr()], (False, True, False)
        self.state.retire("main")
        self.assertFalse(self.user_commands)
        self.assertFalse(self.commands)

    def test_fix_forward_pr_waiting_in_the_merge_queue_is_never_idle(self):
        self.fix_detail["updated_at"] = (m.now() - m.timedelta(hours=3)).strftime("%Y-%m-%dT%H:%M:%SZ")
        self.open_pulls, self.forward = [self.fix_pr()], (False, True, True)
        self.state.retire("main")
        self.assertFalse(self.commands)

    def test_old_unqueued_fix_forward_pr_is_queued_not_retired(self):
        self.fix_detail["updated_at"] = (m.now() - m.timedelta(hours=3)).strftime("%Y-%m-%dT%H:%M:%SZ")
        self.open_pulls = [self.fix_pr()]
        self.state.retire("main")
        self.assertEqual(self.user_commands, [("pr", "merge", 9, "--repo", "o/r", "--auto")])
        self.assertFalse(any(c[:2] == ("pr", "close") for c in self.commands))

    def test_old_fix_forward_pr_that_cannot_be_queued_is_retired(self):
        self.fix_detail["updated_at"] = (m.now() - m.timedelta(hours=3)).strftime("%Y-%m-%dT%H:%M:%SZ")
        self.open_pulls, self.merge_refusals = [self.fix_pr()], 2
        self.state.retire("main")
        self.assertTrue(any(c[:3] == ("pr", "close", 9) for c in self.commands))

    def test_invalid_evidence_names_the_matrix_job_that_ran(self):
        with tempfile.TemporaryDirectory() as tmp:
            receipt, report = Path(tmp, "r.json"), Path(tmp, "report.txt")
            receipt.write_text(json.dumps(self.data))
            report.write_text("evidence")
            recorded = []
            real = m.encoded_marker
            with patch.object(m, "encoded_marker", side_effect=lambda d, *a: recorded.append(dict(d)) or real(d, *a)), \
                    patch.object(m.State, "check", return_value=True), patch.dict(
                    os.environ, REVIEW_FIXER_JOB_KEY="chunkkey"), patch.object(
                    m.sys, "argv", ["x", "invalid", str(receipt), str(report)]):
                m.main()
        self.assertEqual(recorded[0]["job_name"], "review-fixer-chunkkey")

    def test_idle_or_conflicting_fix_forward_pr_is_retired_and_re_dispatched_once(self):
        self.fix_detail["updated_at"] = (m.now() - m.timedelta(minutes=31)).strftime("%Y-%m-%dT%H:%M:%SZ")
        self.open_pulls, self.forward = [self.fix_pr()], (False, True, False)
        self.state.retire("main")
        self.assertTrue(any(c[:3] == ("pr", "close", 9) for c in self.commands))
        self.assertTrue(self.labelled("fixer-redispatched"))
        self.commands, self.forward = [], (True, True, False)
        self.fix_detail["updated_at"] = m.now().strftime("%Y-%m-%dT%H:%M:%SZ")
        self.issue["labels"].append({"name": "fixer-redispatched"})
        self.state.retire("main")
        self.assertTrue(any(c[:3] == ("pr", "close", 9) for c in self.commands))
        self.assertTrue(self.labelled("fixer-deferred"), "the second stale attempt goes to its owner")

    def test_one_unretirable_fix_pr_does_not_stop_the_sweep(self):
        self.fix_detail["mergeable"] = False
        second = {**self.fix_pr(), "number": 10}
        self.open_pulls = [self.fix_pr(), second]
        calls = []
        def close(pr, issue, comment):
            calls.append(pr["number"])
            if pr["number"] == 9:
                raise m.AdapterRefused("claim #1 has no readable branch ownership")
        with patch.object(self.state, "close_fix_pr", side_effect=close):
            self.state.retire("main")
        self.assertEqual(calls, [9, 10], "the second fix PR is still handled after the first one fails")

    def test_the_adapter_refusal_is_raised_as_its_own_kind(self):
        with tempfile.TemporaryDirectory() as trusted:
            (Path(trusted) / "scripts").mkdir()
            (Path(trusted) / "scripts/review-fixer-lifecycle.mjs").write_text("")
            refused = subprocess.CompletedProcess([], 1, "", "review-fixer lifecycle: claim #7406 has no readable branch ownership\n")
            with patch.dict(os.environ, REVIEW_FIXER_TRUSTED_ROOT=trusted), patch.object(m.subprocess, "run", return_value=refused):
                with self.assertRaisesRegex(m.AdapterRefused, "claim #7406"):
                    self.state.close_fix_pr(self.fix_pr(), 7, "x")
        self.assertFalse(any(c[:2] == ("pr", "close") for c in self.commands), "a refused retirement never closes the PR")

    def test_unreadable_fix_forward_state_is_never_guessed_stale(self):
        self.fix_detail["updated_at"] = (m.now() - m.timedelta(hours=3)).strftime("%Y-%m-%dT%H:%M:%SZ")
        self.open_pulls, self.forward = [self.fix_pr()], None
        self.state.retire("main")
        self.assertFalse(self.commands)
        self.assertFalse(self.user_commands)

    def old_receipt(self):
        return {"issue": 7, "source_pr": 2, "repository": "o/r", "reviewed_head": HEAD,
                "target_branch": "owner/work", "target_head": HEAD, "owner": "owner"}

    def test_fix_pr_retargeted_by_github_after_its_source_merged_is_adopted(self):
        self.open_pulls = [self.fix_pr(self.old_receipt())]
        self.state.retire("main")
        self.assertEqual(self.user_commands, [("pr", "merge", 9, "--repo", "o/r", "--auto")])
        self.assertFalse(any(c[:2] == ("pr", "close") for c in self.commands))

    def test_a_fix_held_for_a_ruling_is_never_queued_or_idle(self):
        self.fix_detail["updated_at"] = (m.now() - m.timedelta(hours=3)).strftime("%Y-%m-%dT%H:%M:%SZ")
        self.forward = (False, False, False)
        # The second receipt is one GitHub retargeted after its source merged.
        for receipt in (m.marker(self.fix_pr()["body"]), self.old_receipt()):
            self.open_pulls = [self.fix_pr({**receipt, "ruling_hold": True})]
            self.state.retire("main")
        self.assertFalse(self.commands)
        self.assertFalse(self.user_commands)

    def test_stale_retargeted_fix_pr_is_retired_for_one_fix_forward_attempt(self):
        self.fix_detail["mergeable"] = False
        self.open_pulls = [self.fix_pr(self.old_receipt())]
        self.state.retire("main")
        self.assertTrue(any(c[:3] == ("pr", "close", 9) for c in self.commands))
        self.assertTrue(self.labelled("fixer-redispatched"))
        self.assertFalse(self.labelled("fixer-deferred"))

    def test_retargeted_receipt_must_still_bind_the_real_finding_and_base(self):
        for receipt in ({**self.old_receipt(), "reviewed_head": NEXT}, {**self.old_receipt(), "owner": "intruder"}):
            self.open_pulls = [self.fix_pr(receipt)]
            self.state.retire("main")
        self.open_pulls = [self.fix_pr(self.old_receipt(), base="elsewhere")]
        self.state.retire("elsewhere")
        self.open_pulls = [self.fix_pr({**self.old_receipt(), "target_branch": "elsewhere"}, base="elsewhere")]
        self.state.retire("elsewhere")
        self.assertFalse(self.commands)
        self.assertFalse(self.user_commands)

    def test_unretargeted_fix_pr_on_kept_merged_source_branch_is_retired_for_revival(self):
        self.issue["labels"] += [{"name": "fixer-done"}]
        self.open_pulls = [self.fix_pr(self.old_receipt(), base="owner/work")]
        self.state.retire("owner/work")
        self.assertTrue(any(c[:3] == ("pr", "close", 9) for c in self.commands))
        self.assertTrue(self.labelled("fixer-deferred"))
        self.assertFalse(self.user_commands)
        self.issue["labels"].append({"name": "fixer-deferred"})
        self.open_pulls = []
        self.assertEqual(self.state.plan()["include"][0]["issues"], [7])
        self.assertTrue(self.state.revive(7))

    def test_retired_fix_of_a_merged_source_is_freed_for_the_same_run(self):
        self.open_pulls = [self.fix_pr(self.old_receipt(), base="owner/work")]
        with tempfile.TemporaryDirectory() as tmp:
            freed = Path(tmp, "freed.txt")
            with patch.object(m.sys, "argv", ["x", "retire", "owner/work", str(freed)]):
                self.assertEqual(m.main(), 0)
            self.assertEqual(freed.read_text(), "7\n")
        self.pr.update(state="closed", merged=False)
        self.assertEqual(self.state.retire("owner/work"), [], "a source closed without merging frees nothing")

    def test_stale_source_after_queue_blocks_merge(self):
        # The fix already waits in the merge queue when its source changes.
        # Closing the PR takes it out of the queue.
        self.pr.update(state="open", merged=False)
        self.open_pulls = [self.fix_pr(self.old_receipt(), base="owner/work")]
        self.forward = (False, True, True)
        with patch.object(m, "State", return_value=self.state), patch.object(m.sys, "argv", ["x", "retire-moved"]):
            m.main()
            self.assertFalse(self.commands, "a current queued fix keeps its place")
            self.pr["head"]["sha"] = NEXT
            m.main()
        self.assertTrue(any(c[:3] == ("pr", "close", 9) for c in self.commands))
        self.assertFalse(self.user_commands, "the check never queues anything")

    def test_moved_check_leaves_merged_sources_to_the_locked_sweep(self):
        # Only a merged source's finding can be restarted, so acting on it
        # without the lock could park an attempt the sweep just restarted.
        for pull in (self.fix_pr(), self.fix_pr(self.old_receipt(), base="owner/work")):
            self.open_pulls, self.comparison["status"] = [pull], "diverged"
            self.state.retire_moved()
            self.assertFalse(self.commands)

    def test_sweep_splits_fix_forward_findings_and_only_the_first_job_retires(self):
        issues = [{**finding(n), "number": n} for n in (15, 9, 12, 7, 20)]
        with patch.object(m, "paged", side_effect=lambda e: [] if "/pulls?" in e or "ci-red" in e else copy.deepcopy(issues)):
            plan = self.state.plan()["include"]
        self.assertEqual([x["issues"] for x in plan], [[7, 15], [9, 20], [12]])
        self.assertEqual([x["retire"] for x in plan], [True, False, False])
        self.assertEqual({x["target"] for x in plan}, {"main"})
        self.assertEqual(len({x["key"] for x in plan}), 3)
        self.assertEqual(plan[0]["key"], m.hashlib.sha256(b"main").hexdigest())

    def test_one_fix_forward_finding_makes_one_job(self):
        plan = self.state.plan()["include"]
        self.assertEqual([(x["issues"], x["retire"]) for x in plan], [([7], True)])

    def test_finding_parked_while_its_source_was_open_is_revived_once_after_merge(self):
        self.issue["labels"] += [{"name": "fixer-deferred"}, {"name": "fixer-done"}]
        self.assertEqual(self.state.plan()["include"][0]["issues"], [7])
        self.assertTrue(self.state.revive(7))
        self.assertTrue(self.labelled("fixer-redispatched"))
        removed = {c[c.index("--remove-label") + 1] for c in self.commands if "--remove-label" in c}
        self.assertEqual(removed, {"fixer-deferred", "fixer-done"})
        self.assertTrue(any(c[:2] == ("issue", "comment") for c in self.commands))

    def test_revival_skips_a_label_the_finding_does_not_carry(self):
        self.issue["labels"] += [{"name": "fixer-deferred"}]
        self.assertTrue(self.state.revive(7))
        removed = {c[c.index("--remove-label") + 1] for c in self.commands if "--remove-label" in c}
        self.assertEqual(removed, {"fixer-deferred"})

    def test_revival_is_spent_failed_or_open_source_findings_stay_parked(self):
        base = self.issue["labels"] + [{"name": "fixer-deferred"}]
        for extra in ("fixer-redispatched", "fixer-failed"):
            self.issue["labels"] = base + [{"name": extra}]
            self.assertFalse(self.state.revive(7))
            self.assertEqual(self.state.plan(), {"include": []})
        self.issue["labels"] = base
        self.pr.update(state="open", merged=False)
        self.assertFalse(self.state.revive(7))
        self.assertEqual(self.state.plan(), {"include": []})
        self.issue["labels"] = [{"name": "review-finding"}, {"name": "fixer-done"}]
        self.pr.update(state="closed", merged=True)
        self.assertFalse(self.state.revive(7), "a finding with a live outcome and no deferral is not revived")
        self.assertFalse(self.commands)

    def test_workflow_hands_each_job_its_retire_flag_time_limit_and_revival(self):
        workflow = (ROOT / ".github/workflows/review-fixer.yml").read_text()
        self.assertIn("RETIRE: ${{ matrix.retire }}", workflow)
        self.assertIn('if [ "$RETIRE" != false ]; then', workflow)
        self.assertIn("REVIEW_FIXER_TIMEOUT_MINUTES", workflow)
        self.assertIn('retire "$TARGET" "$freed"', workflow)
        self.assertRegex(workflow, r"pull_request\|pull_request_target\) ;;\s+\*\) todo=")
        self.assertLess(workflow.index("review-fixer-state.py revive"), workflow.index("issue view \"$n\""))


class GraphqlReads(unittest.TestCase):
    """graphql, closing_prs and forward_pr_state run for real against a fake gh."""

    def setUp(self):
        env = patch.dict(os.environ, GITHUB_REPOSITORY="o/r", AI_GH_SIGNATURE="Posted by test")
        env.start(); self.addCleanup(env.stop)
        self.state = m.State()

    def reply(self, payload):
        def gh(*args):
            sent = json.loads(Path(args[args.index("--input") + 1]).read_text())
            self.assertEqual(sent["variables"], {"owner": "o", "name": "r"})
            return json.dumps(payload)
        return patch.object(m, "gh", side_effect=gh)

    def test_closing_prs_keeps_open_prs_other_than_the_fix_branch(self):
        nodes = [{"number": 4, "state": "OPEN", "headRefName": "feature"},
                 {"number": 5, "state": "OPEN", "headRefName": "review-fix/7"},
                 {"number": 6, "state": "MERGED", "headRefName": "x"}]
        payload = {"data": {"repository": {"issue": {"closedByPullRequestsReferences": {"nodes": nodes}}}}}
        with self.reply(payload):
            self.assertEqual(self.state.closing_prs(7), [4])
        with self.reply({"errors": ["no"]}):
            self.assertEqual(self.state.closing_prs(7), [])

    def test_forward_pr_state_reads_conflict_auto_merge_and_queue(self):
        pr = {"mergeable": "CONFLICTING", "isInMergeQueue": False, "autoMergeRequest": {"enabledAt": "t"}}
        with self.reply({"data": {"repository": {"pullRequest": pr}}}):
            self.assertEqual(self.state.forward_pr_state(9), (True, True, False))
        pr = {"mergeable": "MERGEABLE", "isInMergeQueue": True, "autoMergeRequest": None}
        with self.reply({"data": {"repository": {"pullRequest": pr}}}):
            self.assertEqual(self.state.forward_pr_state(9), (False, True, True))
        with self.reply({"data": {"repository": None}}):
            self.assertIsNone(self.state.forward_pr_state(9))


class WorkingCopy(unittest.TestCase):
    """A real repository to judge fixes in."""
    def setUp(self):
        folder = tempfile.TemporaryDirectory(); self.addCleanup(folder.cleanup)
        self.work, self.out = Path(folder.name, "work"), Path(folder.name, "rulings")
        self.work.mkdir(); self.out.mkdir()
        self.git("init", "-q", "-b", "main")

    def git(self, *args):
        return subprocess.check_output(["git", "-C", str(self.work), "-c", "user.name=t", "-c", "user.email=t@t",
                                        "-c", "core.autocrlf=false", *args], text=True).strip()

    def tree(self, files):
        for name, text in files.items():
            Path(self.work, name).parent.mkdir(parents=True, exist_ok=True)
            Path(self.work, name).write_text(text, encoding="utf-8")
        self.git("add", "-A")
        return self.git("write-tree")


class OwnerRulings(WorkingCopy):
    """#4052: which fixes wait for a session, on a real repository."""
    TEXT = ('Q66: "only if". Q79, Q111 and OPS-14 too. See `pkg/mail_privacy.py`.\n'
            "[a](https://github.com/popcre/shared-db/blob/main/docs/business-rules/ops.md#ops-14) "
            "[b](https://github.com/popcre/shared-db/blob/main/docs/business-rules/ops.md) "
            "[c](https://github.com/someone/else/blob/main/docs/business-rules/ops.md)\n")

    def held(self, before, after):
        base = self.tree(before)
        return m.ruling_files(str(self.work), base, self.tree(after), str(self.out))

    def test_only_a_fix_to_code_that_carries_out_a_ruling_is_held(self):
        (self.out / "owner-rulings.md").write_text(self.TEXT, encoding="utf-8")
        lines = "".join(f"x{n} = {n}\n" for n in range(40))
        held = self.held(
            {"cited.py": '"""Ruling Q79."""\n' + lines, "dropped.py": "# Q111: read them all\n",
             "pkg/mail_privacy.py": lines, "near.py": lines + "# Albert 2026-12-11, #1363\ny = 1\n",
             "app/[id]/near.py": "# owner ruling 2026-12-11\ny = 1\n",
             "far.py": "# owner ruling 2026-12-11\n" + lines, "plain.py": "# see Q1, Q99 and SHA-256\n" + lines},
            {"cited.py": '"""Ruling Q79."""\n' + lines + "y = 1\n", "dropped.py": "a = 1\n",
             "pkg/mail_privacy.py": lines + "y = 1\n", "near.py": lines + "# Albert 2026-12-11, #1363\ny = 2\n",
             "app/[id]/near.py": "# owner ruling 2026-12-11\ny = 2\n",
             "far.py": "# owner ruling 2026-12-11\n" + lines + "y = 1\n", "plain.py": "# see Q1, Q99 and SHA-256\n" + lines + "y = 1\n",
             "new.py": "# OPS-14\n"})
        self.assertEqual(sorted(held), ["app/[id]/near.py", "cited.py", "dropped.py", "near.py", "new.py", "pkg/mail_privacy.py"])
        self.assertEqual(held["cited.py"], "cites Q79")

    def test_a_repository_without_rulings_holds_nothing(self):
        self.assertEqual(self.held({"a.py": "# Q66\n"}, {"a.py": "# Q66\ny = 1\n"}), {})

    def test_rulings_come_from_the_default_branch_with_each_linked_rule_once(self):
        self.tree({m.RULINGS: self.TEXT, "kept.md": self.TEXT})
        self.git("commit", "-qm", "rulings")
        self.git("update-ref", "refs/remotes/origin/HEAD", "HEAD")
        Path(self.work, m.RULINGS).write_text("rewritten by an agent", encoding="utf-8")
        with patch.object(m, "gh", return_value="the rule") as gh:
            m.save_rulings(str(self.work), str(self.out))
        self.assertEqual([call.args[-1] for call in gh.call_args_list],
                         ["repos/popcre/shared-db/contents/docs/business-rules/ops.md?ref=main"])
        self.assertEqual((self.out / "owner-rulings.md").read_bytes(), Path(self.work, "kept.md").read_bytes())
        rule = self.out / "rule-popcre-shared-db-docs-business-rules-ops.md"
        self.assertEqual(rule.read_text(encoding="utf-8"), "the rule")
        missing = subprocess.CalledProcessError(1, "gh", "", "gh: Not Found (HTTP 404)")
        with patch.object(m, "gh", side_effect=missing):
            m.save_rulings(str(self.work), str(self.out))  # stops nothing, and the agent is told
        self.assertIn("could not be read", rule.read_text(encoding="utf-8"))
        with patch.object(m, "gh", side_effect=subprocess.CalledProcessError(1, "gh", "", "HTTP 502")):
            with self.assertRaises(subprocess.CalledProcessError):
                m.save_rulings(str(self.work), str(self.out))


class SourceTests(WorkingCopy):
    """#4248: a fix that takes back what the source PR's own tests expect waits."""
    CASES = ('@pytest.mark.parametrize(\n    ("a", "b", "same"),\n    [\n        ("x/1", "y/2", True),\n'
             '        ("pay 1", "pay 9", False),\n    ],\n)\n')
    BODY = 'def test_only_a_link_may_differ(a, b, same):\n    item = copy(a)\n    assert same_text(a, b) is same\n'
    CHECK = ('\n\ndef test_look():\n    out = run(first=1)\n    assert kinds(out) == [\n        "check",\n'
             '        "rewrite",\n    ]\n')
    PY = CASES + BODY + CHECK
    TWICE = "\n\ndef test_twice():\n    assert limit() == 1\n    grow()\n    assert limit() == 1\n"
    PY += TWICE
    SH = 'run A\ncheck "keeps the tail" \'[ $rc = 0 ]\'\n[ -f x ] || fail "no file"\n'
    TS = "it('allows a read', () => {\n  expect(cost).toBe(`pay # 9`);\n  const u = user();\n  expect(allowed('POST')).toBe(true);\n});\n"
    OLD = "def test_older():\n    assert one() == 1\n"

    def commit(self, files):
        self.tree(files)
        self.git("commit", "-qm", "x")
        return self.git("rev-parse", "HEAD")

    def setUp(self):
        super().setUp()
        self.first = self.commit({"a.py": "a = 1\n", "tests/test_old.py": self.OLD})
        self.source = self.commit({"a.py": "a = 2\n", "tests/test_a.py": self.PY, "tests/test-b.sh": self.SH,
                                   "src/c.test.ts": self.TS})
        self.merged = {"fix_forward": True, "merge_commit": self.source}

    def rewritten(self, path, old, new, more=None):
        text = Path(self.work, path).read_text(encoding="utf-8")
        self.assertIn(old, text)
        tree = self.tree({path: text.replace(old, new), **(more or {})})
        found = m.rewritten_tests(str(self.work), self.source, tree, self.merged)
        self.git("reset", "-q", "--hard", self.source)
        return found

    def test_a_changed_or_removed_expectation_is_held(self):
        for path, old, new in (
                ("tests/test_a.py", '"y/2", True', '"y/2", False'),  # theoracle PRs 2809 and 2972
                ("tests/test_a.py", "test_only_a_link_may_differ", "test_only_tracking_may_differ"),  # 2919
                ("tests/test_a.py", '"rewrite",\n    ]', '"rewrite",\n        "check",\n    ]'),  # 2879
                ("tests/test_a.py", self.CHECK, ""),
                ("tests/test_a.py", "grow()\n    assert limit() == 1\n", "grow()\n    assert limit() == 10\n"),
                ("tests/test_a.py", "def test_look()", "def test_look_again()"),
                ("tests/test_a.py", '"pay 9"', '"pay # 9"'),
                ("tests/test_a.py", "    assert same_text(a, b) is same\n", "    same_text(a, b)\n"),
                ("tests/test-b.sh", "$rc = 0", "$rc = 1"),
                ("tests/test-b.sh", '[ -f x ] || fail "no file"\n', ""),
                ("tests/test_a.py", '        ("pay 1", "pay 9", False),', '        # ("pay 1", "pay 9", False),'),
                ("tests/test_a.py", '("pay 1", "pay 9"', '("pay 1", "pay9"'),
                ("tests/test_a.py", "def test_look()", "@pytest.mark.skip\ndef test_look()"),
                ("src/c.test.ts", "it('allows", "it.skip('allows"),
                ("src/c.test.ts", "`pay # 9`", "`pay # 10`"),
                ("tests/test_a.py", '"check",\n        "rewrite"', '"check",  #\n        "again"'),
                ("src/c.test.ts", "toBe(true)", "toBe(false)")):
            with self.subTest(old=old, new=new):
                self.assertEqual(list(self.rewritten(path, old, new)), [path])

    def test_a_deleted_test_file_is_held(self):
        Path(self.work, "tests/test_a.py").unlink()
        found = m.rewritten_tests(str(self.work), self.source, self.tree({}), self.merged)
        self.assertEqual(list(found), ["tests/test_a.py"])

    def test_an_ordinary_fix_is_not_held(self):
        for path, old, new in (
                ("a.py", "a = 2", "a = 3"),
                ("tests/test_a.py", self.CHECK, self.CHECK + "\n\ndef test_new():\n    assert two() == 2\n"),
                ("tests/test_a.py", '"pay 9", False),\n', '"pay 9", False),\n        ("z", "z", True),\n'),
                ("tests/test_a.py", '"b", "same"),', '"b", "same"),  # as sent'),
                ("tests/test_a.py", "is same\n", "is same  # only (these two\n"),
                ("tests/test_a.py", "copy(a)", "copy(a, box=1)"),
                ("tests/test_a.py", "run(first=1)", "run(first=1, second=2)"),
                ("tests/test_a.py", "may_differ(a, b, same)", "may_differ(\n    a, b, same, db\n)"),
                ("tests/test_a.py", '[\n        "check",\n        "rewrite",\n    ]', '["check", "rewrite"]'),
                ("tests/test_old.py", "== 1", "== 2"),  # not a test of the source pull request
                ("src/c.test.ts", "user()", "user('b')")):
            with self.subTest(old=old, new=new):
                self.assertEqual(self.rewritten(path, old, new), {})

    def test_a_test_moved_to_another_file_is_not_held(self):
        self.assertEqual(self.rewritten("tests/test_a.py", self.CHECK, "", {"tests/test_c.py": self.CHECK}), {})

    def test_an_open_source_pull_request_is_compared_from_where_it_left_the_default_branch(self):
        self.git("update-ref", "refs/remotes/origin/main", self.first)
        self.git("symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main")
        tree = self.tree({"tests/test_a.py": self.PY.replace("True", "False"),
                          "tests/test_old.py": self.OLD.replace("1", "2")})
        self.assertEqual(list(m.rewritten_tests(str(self.work), self.source, tree, {"target_head": self.source})),
                         ["tests/test_a.py"])


if __name__ == "__main__":
    unittest.main(verbosity=2)

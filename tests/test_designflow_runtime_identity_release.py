from contextlib import ExitStack
import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from copy import deepcopy
from unittest.mock import Mock, patch

import designflow_runtime_identity_release as release
from designflow_runtime_identity_release import (
    PROFILE_PATH, RESERVATION, Refused, parse, validate_profile, verify_candidate,
)


class DesignFlowRuntimeIdentityReleaseTests(unittest.TestCase):
    def setUp(self):
        self.profile = parse(PROFILE_PATH.read_text(encoding="utf-8"))
        self.retained = self.profile.pop("retained_activation")
        self.head = "a" * 40
        self.manifest = {
            "schema_version": 1, "operation": "df39-runtime-identity/v1",
            "repository": "popcre/infrastructure", "repository_id": 1184423011,
            "issue": 39, "ref": "refs/heads/main", "head": self.head, "mode": "verify",
        }
        self.inputs = {
            "verified_repo": "popcre/infrastructure", "verified_repo_id": 1184423011,
            "main": self.head, "head": self.head, "dirty": False,
            "effective_class": "infrastructure", "blobs": self.profile["blobs"],
        }
        self.marker = {"ref": RESERVATION, "object": {"type": "commit", "sha": self.head}}

    def test_embedded_private_profile_needs_separate_pinned_read_bound(self):
        fixture = json.dumps({"document": "a" * 8300})
        with self.assertRaisesRegex(Refused, "release descriptor exceeds"):
            parse(fixture)
        self.assertEqual(release.parse_pinned_private_profile(fixture.encode()), json.loads(fixture))
        with self.assertRaisesRegex(Refused, "pinned private profile exceeds"):
            release.parse_pinned_private_profile(json.dumps({"document": "b" * 12288}).encode())

    def test_verify_is_non_consuming_and_cleanup_has_same_exact_receipt(self):
        digest = verify_candidate(self.manifest, self.profile, **self.inputs)
        self.assertEqual(len(digest), 64)
        cleanup = {**self.manifest, "mode": "cleanup"}
        inputs = {**self.inputs, "main": "b" * 40, "mark": self.marker, "run_allowed": True}
        self.assertEqual(verify_candidate(cleanup, self.profile, **inputs), digest)

    def test_candidate_refuses_forged_repository_stale_main_dirty_tree_and_wrong_class(self):
        for changed in (
            {"verified_repo": "popcre/shared-db"}, {"verified_repo_id": 123},
            {"main": "b" * 40}, {"dirty": True}, {"effective_class": "production"},
        ):
            with self.subTest(changed=changed), self.assertRaises(Refused):
                verify_candidate(self.manifest, self.profile, **{**self.inputs, **changed})

    def test_candidate_refuses_a_new_scope_or_different_bytes(self):
        for change in (
            {"operation": "production"}, {"issue": 370}, {"service": "popcre-tracking-prod"},
            {"include_terraform": True}, {"head": "c" * 40},
        ):
            with self.subTest(change=change), self.assertRaises(Refused):
                verify_candidate({**self.manifest, **change}, self.profile, **self.inputs)
        blobs = deepcopy(self.profile["blobs"])
        blobs["scripts/df39_runtime_identity.py"] = "d" * 40
        with self.assertRaisesRegex(Refused, "source"):
            verify_candidate(self.manifest, self.profile, **{**self.inputs, "blobs": blobs})

    def test_profile_rejects_disabled_flag_duplicates_and_additional_files(self):
        with self.assertRaises(Refused):
            validate_profile({**self.profile, "enabled": False})
        with self.assertRaises(Refused):
            parse('{"repository_id": 1184423011, "repository_id": 123}')
        with self.assertRaises(Refused):
            parse(json.dumps({"padding": "x" * 8192}))
        extra = {**self.profile["blobs"], "bin/another-executor": "a" * 40}
        with self.assertRaises(Refused):
            validate_profile({**self.profile, "blobs": extra})

    def test_execute_requires_explicit_mode_and_refuses_reuse(self):
        manifest = {**self.manifest, "mode": "execute"}
        with self.assertRaisesRegex(Refused, "explicit launch"):
            verify_candidate(manifest, self.profile, **self.inputs)
        with self.assertRaisesRegex(Refused, "already been reserved"):
            verify_candidate(manifest, self.profile, **self.inputs, run_allowed=True, mark=self.marker)
        with self.assertRaisesRegex(Refused, "reservation"):
            verify_candidate({**manifest, "mode": "cleanup"}, self.profile, **self.inputs, run_allowed=True)

    def run_mocked_gate(self, mode, existing=None, reservation=None, original=None, authorized=True, previous=None):
        actions = []
        branch = {"ref": "refs/heads/main", "object": {"type": "commit", "sha": self.head}}

        def gh(suffix, **kwargs):
            actions.append(("gh", suffix))
            if suffix == "":
                return {"full_name": "popcre/infrastructure", "id": 1184423011}
            if suffix == "/git/ref/heads/main":
                return branch
            if suffix == "/git/ref/tags/df39-runtime-identity-used":
                return original if mode.startswith(("recovery-", "job-recovery-")) else existing
            if suffix == "/git/ref/tags/df39-runtime-identity-recovery-used":
                return previous if mode.startswith("job-recovery-") else existing
            if suffix == "/git/ref/tags/df39-runtime-identity-job-recovery-used":
                return existing
            assert suffix == "/git/refs"
            tag = release.JOB_RECOVERY_RESERVATION if mode.startswith("job-recovery-") else (
                release.RECOVERY_RESERVATION if mode.startswith("recovery-") else RESERVATION
            )
            assert kwargs["data"] == {"ref": tag, "sha": self.head}
            if reservation is None:
                raise Refused("synthetic conflict")
            return reservation

        private_config = json.dumps({
            "recovery": {"original_reservation_head": self.profile["recovery_from"],
                         "failed_job_reservation_head": self.profile["failed_job_recovery_from"],
                         "failed_activation_reservation_head": self.profile["failed_activation_recovery_from"],
                         "failed_item_iam_reservation_head": self.profile["failed_item_iam_recovery_from"],
                         "failed_item_enable_reservation_head": self.profile["failed_item_enable_recovery_from"],
                         "slot_one_checkpoint": {"reservation_head": self.profile["failed_slot_one_from"]}},
        }).encode()
        sources = {".ai-devops/df39-runtime-identity.json": private_config}
        failed_auth = None if authorized else Refused("synthetic unauthorized direct invocation")
        with patch.object(release, "PROFILE_PATH", Mock(read_text=lambda **kwargs: json.dumps(self.profile))), \
             patch.object(release, "gh_api", gh), patch.object(release, "git", side_effect=lambda _, cmd, *args: {
            "config": b"https://github.com/popcre/infrastructure.git",
            "rev-parse": self.head.encode(), "status": b"",
        }[cmd]), patch.object(release, "source_bytes", return_value=(self.profile["blobs"], sources)), \
                patch.object(release, "verify_installed_toolkit"), \
                patch.object(release, "verify_task_authorization", side_effect=failed_auth), \
                patch.object(release, "launch", side_effect=lambda *args, mode: actions.append(("launch", mode))):
            try:
                release.run(".", "infrastructure", self.head, not mode.endswith("verify"),
                            {**self.manifest, "mode": mode}, "b" * 64)
            except Refused:
                actions.append(("refused", mode))
        return actions

    def test_recovery_needs_original_reserved_source_and_consumes_only_the_new_marker(self):
        original = {"ref": RESERVATION, "object": {"type": "commit", "sha": self.profile["recovery_from"]}}
        recovery = {"ref": release.RECOVERY_RESERVATION, "object": {"type": "commit", "sha": self.head}}
        actions = self.run_mocked_gate("recovery-execute", original=original, reservation=recovery)
        self.assertIn(("launch", "recovery-execute"), actions)
        self.assertLess(actions.index(("launch", "recovery-verify")), actions.index(("gh", "/git/refs")))
        refused = self.run_mocked_gate("recovery-execute", original=self.marker, reservation=recovery)
        self.assertEqual(refused[-1], ("refused", "recovery-execute"))
        self.assertNotIn(("gh", "/git/refs"), refused)
        replay = self.run_mocked_gate("recovery-execute", original=original, reservation=recovery, existing=recovery)
        self.assertIn(("refused", "recovery-execute"), replay)
        self.assertNotIn(("gh", "/git/refs"), replay)

    def test_job_schema_recovery_needs_both_old_markers_and_can_only_claim_its_new_marker(self):
        original = {"ref": RESERVATION, "object": {"type": "commit", "sha": self.profile["recovery_from"]}}
        previous = {"ref": release.RECOVERY_RESERVATION, "object": {
            "type": "commit", "sha": self.profile["failed_job_recovery_from"],
        }}
        newer = {"ref": release.JOB_RECOVERY_RESERVATION, "object": {"type": "commit", "sha": self.head}}
        for wrong in (None, self.marker):
            refused = self.run_mocked_gate("job-recovery-execute", original=original, previous=wrong, reservation=newer)
            self.assertIn(("refused", "job-recovery-execute"), refused)
            self.assertNotIn(("gh", "/git/refs"), refused)
        actions = self.run_mocked_gate("job-recovery-execute", original=original, previous=previous, reservation=newer)
        self.assertLess(actions.index(("launch", "job-recovery-verify")), actions.index(("gh", "/git/refs")))
        self.assertIn(("launch", "job-recovery-execute"), actions)
        replay = self.run_mocked_gate("job-recovery-execute", original=original, previous=previous, existing=newer)
        self.assertIn(("refused", "job-recovery-execute"), replay)
        self.assertNotIn(("gh", "/git/refs"), replay)

    def run_replacement_gate(self, mode, *, markers=None, proof=None, activation_result=None,
                             prior_states=(), next_state="prepared", preflight_error=None, reconciled=True):
        context = {key: value for key, value in self.inputs.items() if key != "main"}
        branch = {"ref": "refs/heads/main", "object": {"type": "commit", "sha": self.head}}
        anchors = {
            release.RESERVATION: self.profile["recovery_from"],
            release.RECOVERY_RESERVATION: self.profile["failed_job_recovery_from"],
            release.JOB_RECOVERY_RESERVATION: self.profile["failed_activation_recovery_from"],
            release.REPLACEMENT_PROOF_USED: self.profile["failed_item_iam_recovery_from"],
            release.ITEM_IAM_RECOVERY_USED: self.profile["failed_item_enable_recovery_from"],
            release.PREPARATION_SLOTS[0][0]: self.profile["failed_slot_one_from"],
            **(markers or {}),
        }
        identity = {key: value for key, value in self.manifest.items() if key != "mode"}
        if mode.startswith(("replacement-activate-", "replacement-continue-")):
            identity["head"] = anchors.get(release.STAGED_JOB_USED, self.head)
        identity.update(replacement_scope=self.profile["failed_activation_recovery_from"],
                        item_enable_recovery_scope=self.profile["failed_item_enable_recovery_from"],
                        first_slot_recovery_scope=self.profile["failed_slot_one_from"])
        expected_receipt = hashlib.sha256(json.dumps(identity, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
        refs = {key: {"ref": key, "object": {"type": "commit", "sha": head}} for key, head in anchors.items() if head}
        events, results = [], {}

        def phase_record(state):
            names = ("item", "sync", "core", "bff")
            return {"schema_version": 1, "rollout": expected_receipt, "state": state, "policy": "b" * 64,
                    "accounts": {name: str(index) * 21 for index, name in enumerate(names, start=1)},
                    "baselines": {name: "a" * 64 for name in ("frontend", *names)}}

        if reconciled:
            refs[release.RECONCILE_USED] = {"ref": release.RECONCILE_USED, "object": {"type": "commit", "sha": self.head}}
            refs[release.RECONCILE_COMPLETE] = {"ref": release.RECONCILE_COMPLETE, "object": {"type": "tag", "sha": "b" * 40}}
            results[release.RECONCILE_COMPLETE] = phase_record("paused")

        for (reservation, result), state in zip(release.PREPARATION_SLOTS[1:], prior_states):
            refs[reservation] = {"ref": reservation, "object": {"type": "commit", "sha": self.head}}
            if state is not None:
                results[result] = phase_record(state)

        def launch(sources, receipt, *, mode, proof_record=None):
            self.assertEqual(receipt, expected_receipt)
            events.append(("launch", mode, proof_record))
            if mode.endswith("-verify") and preflight_error:
                raise Refused(preflight_error)
            if mode in {"replacement-prepare-verify", "replacement-reconcile-verify", "replacement-reconcile-execute", "replacement-reconcile-certify"}:
                return phase_record("paused")
            if mode == "replacement-prepare-execute":
                return phase_record(next_state)
            if mode == "replacement-job-execute":
                return {"verified": "job deleted"}
            if mode.endswith("-execute"):
                return activation_result

        def read_proof(head, receipt):
            self.assertEqual((head, receipt), (identity["head"], expected_receipt))
            if proof is None:
                raise Refused("no completed replacement proof record is published")
            return proof

        def read_stage(ref, head):
            self.assertEqual(head, self.head)
            if ref not in results:
                raise Refused("no scoped release result is published")
            return results[ref]

        def create_ref(suffix, *, data):
            self.assertEqual(suffix, "/git/refs")
            events.append(("rollback", data["ref"]))
            return {"ref": data["ref"], "object": {"type": "commit", "sha": self.head}}

        with ExitStack() as stack:
            for name, behavior in {
                "read_ref": refs.get,
                "reserve": lambda _, __, ___, ref: events.append(("reserve", ref)),
                "launch": launch, "gh_api": create_ref,
                "read_annotated_record": read_stage,
                "publish_annotated_record": lambda ref, _, record: events.append(("stage", ref, record["state"])),
                "read_completed_proof": read_proof,
                "publish_completed_proof": lambda _, record, __: events.append(("publish", record)),
            }.items():
                stack.enter_context(patch.object(release, name, side_effect=behavior))
            try:
                release.run_replacement(".", {**self.manifest, "mode": mode}, self.profile, branch, {},
                                        not mode.endswith("-verify"), context)
            except Refused as error:
                events.append(("refuse", str(error)))
        return events

    def test_preparation_requires_six_exact_prior_anchors(self):
        for anchor in (release.RESERVATION, release.RECOVERY_RESERVATION, release.JOB_RECOVERY_RESERVATION,
                       release.REPLACEMENT_PROOF_USED, release.ITEM_IAM_RECOVERY_USED, release.PREPARATION_SLOTS[0][0]):
            with self.subTest(anchor=anchor):
                refused = self.run_replacement_gate("replacement-prepare-execute", markers={anchor: None})
                self.assertEqual([event[0] for event in refused], ["refuse"])
        old = self.run_replacement_gate("replacement-iam-recovery-execute")
        self.assertEqual(old, [("refuse", "prior replacement proof and IAM recovery reservations are spent")])

    def test_preparation_can_use_only_remaining_two_slots_after_verified_rollback(self):
        _, first, second = release.PREPARATION_SLOTS
        events = self.run_replacement_gate("replacement-prepare-execute", next_state="paused")
        self.assertEqual([event[0] for event in events], ["launch", "reserve", "launch", "stage", "refuse"])
        self.assertEqual(events[1], ("reserve", first[0]))
        self.assertEqual(events[3], ("stage", first[1], "paused"))
        resumed = self.run_replacement_gate("replacement-prepare-execute", prior_states=("paused",))
        self.assertEqual(resumed[1], ("reserve", second[0]))
        self.assertEqual(resumed[3], ("stage", second[1], "prepared"))
        for states in ((None,), ("paused", "paused"), ("prepared",)):
            with self.subTest(states=states):
                refused = self.run_replacement_gate("replacement-prepare-execute", prior_states=states)
                self.assertEqual([event[0] for event in refused], ["refuse"])
        build = self.run_replacement_gate("replacement-prepare-execute", preflight_error="normal build active")
        self.assertEqual([event[0] for event in build], ["launch", "refuse"])

    def test_reconciliation_preserves_spent_slot_and_only_certifies_a_reserved_disable(self):
        prior = self.run_replacement_gate("replacement-prepare-execute", reconciled=False)
        self.assertEqual([event[0] for event in prior], ["refuse"])
        verified = self.run_replacement_gate("replacement-reconcile-verify", reconciled=False)
        self.assertEqual(verified, [("launch", "replacement-reconcile-verify", None)])
        executed = self.run_replacement_gate("replacement-reconcile-execute", reconciled=False)
        self.assertEqual(executed[:2], [("launch", "replacement-reconcile-verify", None), ("reserve", release.RECONCILE_USED)])
        self.assertEqual(executed[2][:2], ("launch", "replacement-reconcile-execute"))
        self.assertEqual(executed[2][2]["state"], "paused")
        self.assertEqual(executed[3:], [("stage", release.RECONCILE_COMPLETE, "paused")])
        first_result = self.run_replacement_gate("replacement-reconcile-execute", reconciled=False,
                                                 markers={release.PREPARATION_SLOTS[0][1]: self.head})
        self.assertEqual([event[0] for event in first_result], ["refuse"])
        claimed = {release.RECONCILE_USED: self.head}
        replay = self.run_replacement_gate("replacement-reconcile-execute", reconciled=False, markers=claimed)
        self.assertEqual([event[0] for event in replay], ["refuse"])
        certified = self.run_replacement_gate("replacement-reconcile-certify", reconciled=False, markers=claimed)
        self.assertEqual(certified, [("launch", "replacement-reconcile-certify", None),
                                    ("stage", release.RECONCILE_COMPLETE, "paused")])
        unclaimed = self.run_replacement_gate("replacement-reconcile-certify", reconciled=False)
        self.assertEqual([event[0] for event in unclaimed], ["refuse"])

    def test_job_cannot_reserve_until_prepared_and_never_reserves_again(self):
        for states in ((), ("paused",), (None,)):
            refused = self.run_replacement_gate("replacement-job-execute", prior_states=states)
            self.assertEqual([event[0] for event in refused], ["refuse"])
        events = self.run_replacement_gate("replacement-job-execute", prior_states=("prepared",))
        self.assertEqual([event[0] for event in events], ["launch", "reserve", "launch", "publish"])
        self.assertEqual(events[1], ("reserve", release.STAGED_JOB_USED))
        self.assertEqual(events[-1], ("publish", {"verified": "job deleted"}))
        for reference in (release.STAGED_JOB_USED, release.REPLACEMENT_PROOF_COMPLETE):
            replay = self.run_replacement_gate("replacement-job-execute", prior_states=("prepared",), markers={reference: self.head})
            self.assertEqual([event[0] for event in replay], ["refuse"])
        drift = self.run_replacement_gate("replacement-job-execute", prior_states=("prepared",), preflight_error="IAM drift")
        self.assertEqual([event[0] for event in drift], ["launch", "refuse"])

    def test_activation_needs_completion_and_only_safe_rollback_grants_one_continuation(self):
        markers = {release.STAGED_JOB_USED: self.head}
        missing = self.run_replacement_gate("replacement-activate-execute", markers=markers)
        self.assertEqual([event[0] for event in missing], ["refuse"])
        proof = {"verified": "job deleted"}
        initial = self.run_replacement_gate("replacement-activate-execute", markers=markers,
                                            proof=proof, activation_result=42)
        self.assertEqual(initial[:-1], [
            ("launch", "replacement-activate-verify", proof), ("reserve", release.ACTIVATION_USED),
            ("launch", "replacement-activate-execute", proof), ("rollback", release.ACTIVATION_FAILED),
        ])
        markers[release.ACTIVATION_USED] = self.head
        unverified = self.run_replacement_gate("replacement-continue-execute", markers=markers, proof=proof)
        self.assertEqual([event[0] for event in unverified], ["refuse"])
        markers[release.ACTIVATION_FAILED] = self.head
        resumed = self.run_replacement_gate("replacement-continue-execute", markers=markers, proof=proof)
        self.assertEqual(resumed, [
            ("launch", "replacement-continue-verify", proof), ("reserve", release.CONTINUATION_USED),
            ("launch", "replacement-continue-execute", proof),
        ])
        markers[release.CONTINUATION_USED] = self.head
        refused = self.run_replacement_gate("replacement-continue-execute", markers=markers, proof=proof)
        self.assertEqual([event[0] for event in refused], ["refuse"])

    def test_activation_after_unrelated_main_change_keeps_proof_receipt(self):
        prior = "b" * 40
        with patch.object(release, "git", return_value=prior.encode()), \
             patch.object(release, "source_bytes") as sources:
            events = self.run_replacement_gate("replacement-activate-execute",
                                               markers={release.STAGED_JOB_USED: prior}, proof={})
            sources.assert_called_once_with(".", prior, self.profile["blobs"])
            self.assertIn(("reserve", release.ACTIVATION_USED), events)

    def test_activation_reuses_original_job_marker_and_tag_but_reserves_only_new_head(self):
        profile = {**self.profile, "retained_activation": self.retained}
        manifest = {**self.manifest, "mode": "replacement-activate-execute"}
        context = {key: value for key, value in self.inputs.items() if key != "main"}
        main = {"ref": "refs/heads/main", "object": {"type": "commit", "sha": self.head}}
        anchors = {
            release.RESERVATION: profile["recovery_from"],
            release.RECOVERY_RESERVATION: profile["failed_job_recovery_from"],
            release.JOB_RECOVERY_RESERVATION: profile["failed_activation_recovery_from"],
            release.REPLACEMENT_PROOF_USED: profile["failed_item_iam_recovery_from"],
            release.ITEM_IAM_RECOVERY_USED: profile["failed_item_enable_recovery_from"],
            release.PREPARATION_SLOTS[0][0]: profile["failed_slot_one_from"],
            release.STAGED_JOB_USED: self.retained["proof_head"],
        }
        refs = {name: {"ref": name, "object": {"type": "commit", "sha": commit}} for name, commit in anchors.items()}
        proof = {"job_deleted": True}
        with patch.object(release, "read_ref", side_effect=refs.get), \
             patch.object(release, "read_completed_proof", return_value=proof) as retained, \
             patch.object(release, "reserve") as reserve, patch.object(release, "launch") as launch:
            release.run_replacement(".", manifest, profile, main, {}, True, context)
            retained.assert_called_once_with(self.retained["proof_head"], self.retained["receipt"],
                                            expected_tag=self.retained["proof_tag"])
            reserve.assert_called_once_with(".", self.head, main, release.ACTIVATION_USED)
            self.assertEqual([call.kwargs["mode"] for call in launch.call_args_list],
                             ["replacement-activate-verify", "replacement-activate-execute"])
            launch.reset_mock()
            reserve.reset_mock()
            with self.assertRaisesRegex(Refused, "admits activation only"):
                release.run_replacement(".", {**manifest, "mode": "replacement-job-execute"}, profile, main, {}, True, context)
            with self.assertRaisesRegex(Refused, "historical release receipt"):
                changed = {**profile, "retained_activation": {**self.retained, "receipt": "c" * 64}}
                release.run_replacement(".", manifest, changed, main, {}, True, context)
            launch.assert_not_called()
            reserve.assert_not_called()

            manifest["mode"] = "replacement-continue-execute"
            prior = "b" * 40
            for ref in (release.ACTIVATION_USED, release.ACTIVATION_FAILED):
                refs[ref] = {"ref": ref, "object": {"type": "commit", "sha": prior}}
            with patch.object(release, "git", return_value=prior.encode()) as git, \
                 patch.object(release, "source_bytes") as sources:
                release.run_replacement(".", manifest, profile, main, {}, True, context)
                git.assert_called_once_with(".", "merge-base", prior, self.head)
                sources.assert_called_once_with(".", prior, profile["blobs"])
                reserve.assert_called_once_with(".", self.head, main, release.CONTINUATION_USED)
                launch.reset_mock()
                reserve.reset_mock()
                refs[release.ACTIVATION_FAILED]["object"]["sha"] = self.head
                with self.assertRaisesRegex(Refused, "reservation does not match"):
                    release.run_replacement(".", manifest, profile, main, {}, True, context)
                refs[release.ACTIVATION_FAILED]["object"]["sha"] = prior
                sources.side_effect = Refused("release source differs")
                with self.assertRaisesRegex(Refused, "release source differs"):
                    release.run_replacement(".", manifest, profile, main, {}, True, context)
                git.return_value = b"c" * 40
                with self.assertRaisesRegex(Refused, "outside the current main history"):
                    release.run_replacement(".", manifest, profile, main, {}, True, context)
                launch.assert_not_called()
                reserve.assert_not_called()

    def test_completed_replacement_proof_ref_is_bound_to_exact_source_scope_and_deletion(self):
        receipt = "b" * 64
        proof_names = ("item", "sync", "core", "bff")
        record = {"schema_version": 1, "rollout": receipt, "job_deleted": True,
                  "frontend_account_id": "5" * 21,
                  "baselines": {name: "a" * 64 for name in ("frontend", *proof_names)},
                  "proofs": {name: {"account_id": str(index) * 21, "execution": f"df39-runtime-denial-replacement-{index}",
                                     "completed_at": "2026-12-28T17:46:00Z"}
                             for index, name in enumerate(proof_names, start=1)}}
        self.assertEqual(release.proof_payload(record, receipt), record)
        for invalid in ({**record, "job_deleted": False}, {**record, "rollout": "c" * 64},
                        {**record, "proofs": {**record["proofs"], "frontend": {}}}):
            with self.subTest(invalid=invalid), self.assertRaises(Refused):
                release.proof_payload(invalid, receipt)
        ref = {"ref": release.REPLACEMENT_PROOF_COMPLETE, "object": {"type": "tag", "sha": "d" * 40}}
        tag = {"sha": "d" * 40, "tag": release.REPLACEMENT_PROOF_COMPLETE.removeprefix("refs/tags/"),
               "object": {"type": "commit", "sha": self.head}, "message": json.dumps(record)}
        with patch.object(release, "read_ref", return_value=ref), patch.object(release, "gh_api", return_value=tag):
            self.assertEqual(release.read_completed_proof(self.head, receipt), record)
            with self.assertRaisesRegex(Refused, "exact recovery source"):
                release.read_completed_proof("e" * 40, receipt)
            with self.assertRaisesRegex(Refused, "exact retained evidence object"):
                release.read_completed_proof(self.head, receipt, expected_tag="e" * 40)

    def test_direct_launcher_cannot_claim_a_recovery_marker_without_managed_authorization(self):
        actions = self.run_mocked_gate("recovery-execute", authorized=False)
        self.assertEqual(actions, [("refused", "recovery-execute")])

    def test_managed_task_state_must_attest_exact_scope_source_and_fresh_descriptor(self):
        head, digest = self.head, "a" * 64
        worktree = "C:/test/infrastructure"
        now = datetime(2030, 1, 1, 0, 0, tzinfo=timezone.utc)
        key = hashlib.sha256(("popcre/infrastructure" + "\0" + worktree).encode()).hexdigest()
        with TemporaryDirectory() as home, patch.object(release, "profile_home", return_value=Path(home)), \
                patch.object(release, "git", return_value=worktree.encode()), \
                patch.dict(release.os.environ, {}, clear=True):
            state = Path(home) / ".local/state/ai-devops/task-gates" / (key + ".json")
            state.parent.mkdir(parents=True)
            with self.assertRaisesRegex(Refused, "missing"):
                release.verify_task_authorization(worktree, head, digest, now=now)
            record = {
                "identity": "popcre/infrastructure", "worktree": worktree, "base": head, "start_head": head,
                "declared_class": "infrastructure", "overrides": [{
                    "kind": "df39-owner-authorization", "action": "production", "observed_class": "infrastructure",
                    "reason": digest, "at": "2030-01-01T00:00:00Z",
                }],
            }
            state.write_text(json.dumps(record), encoding="utf-8")
            state.chmod(0o600)
            release.verify_task_authorization(worktree, head, digest, now=now)
            with self.assertRaisesRegex(Refused, "different action"):
                release.verify_task_authorization(worktree, head, "b" * 64, now=now)
            with self.assertRaisesRegex(Refused, "stale"):
                release.verify_task_authorization(worktree, head, digest,
                    now=datetime(2030, 1, 1, 0, 11, tzinfo=timezone.utc))
    def test_linux_install_manifest_accepts_its_normal_metadata_placeholder(self):
        launcher = Path("/usr/local/bin/ai-task-gates")
        source = Path("/worksp/ai-devops/bin/ai-task-gates")
        digest = "7" * 64
        meta = f"meta\tsource_sha\t{self.head}\t-"
        link = f"symlink\t{launcher}\t{source}\t{digest}"
        self.assertTrue(release.linux_receipt_matches([meta, link], launcher, source, self.head, digest))
        self.assertFalse(release.linux_receipt_matches([meta, meta, link], launcher, source, self.head, digest))
        self.assertFalse(release.linux_receipt_matches([meta, link], launcher, source, self.head, "0" * 64))

    def test_windows_source_accepts_only_expected_text_checkout_conversion(self):
        original, converted = b"first\nsecond\n", b"first\r\nsecond\r\n"
        for path in ("tools/designflow_runtime_identity_release.py", "config/designflow-runtime-identity-release.json"):
            self.assertTrue(release.installed_source_matches(path, converted, original, windows=True))
            self.assertFalse(release.installed_source_matches(path, converted, original, windows=False))
            self.assertFalse(release.installed_source_matches(path, converted + b"changed", original, windows=True))
        self.assertFalse(release.installed_source_matches("bin/ai-task-gates", converted, original, windows=True))

    def test_os_profile_ignores_caller_home_and_refuses_its_matching_task_record(self):
        real = release.profile_home()
        with TemporaryDirectory() as untrusted, patch.dict(release.os.environ, {}, clear=True):
            release.os.environ.update(HOME=untrusted, USERPROFILE=untrusted)
            self.assertEqual(release.profile_home(), real)
            worktree = "C:/synthetic/unmanaged-recovery-attestation-test"
            key = hashlib.sha256(("popcre/infrastructure" + "\0" + worktree).encode()).hexdigest()
            state = Path(untrusted) / ".local/state/ai-devops/task-gates" / (key + ".json")
            state.parent.mkdir(parents=True)
            now = datetime(2030, 1, 1, 0, 0, tzinfo=timezone.utc)
            digest = "a" * 64
            state.write_text(json.dumps({
                "identity": "popcre/infrastructure", "worktree": worktree, "base": self.head,
                "start_head": self.head, "declared_class": "infrastructure", "overrides": [{
                    "kind": "df39-owner-authorization", "action": "production", "observed_class": "infrastructure",
                    "reason": digest, "at": "2030-01-01T00:00:00Z",
                }],
            }), encoding="utf-8")
            state.chmod(0o600)
            with patch.object(release, "git", return_value=worktree.encode()):
                with self.assertRaisesRegex(Refused, "missing"):
                    release.verify_task_authorization(worktree, self.head, digest, now=now)

    def test_preflight_precedes_single_use_reservation_and_execute(self):
        actions = self.run_mocked_gate("execute", reservation=self.marker)
        self.assertLess(actions.index(("launch", "verify")), actions.index(("gh", "/git/refs")))
        self.assertLess(actions.index(("gh", "/git/refs")), actions.index(("launch", "execute")))
        actions = self.run_mocked_gate("execute")
        self.assertNotIn(("launch", "execute"), actions)
        self.assertIn(("refused", "execute"), actions)
        actions = self.run_mocked_gate("verify")
        self.assertNotIn(("gh", "/git/refs"), actions)
        self.assertIn(("launch", "verify"), actions)

    def test_interrupted_recovery_only_launches_cleanup(self):
        actions = self.run_mocked_gate("cleanup", existing=self.marker)
        self.assertIn(("launch", "cleanup"), actions)
        self.assertNotIn(("gh", "/git/refs"), actions)
        self.assertNotIn(("launch", "execute"), actions)


if __name__ == "__main__":
    unittest.main()

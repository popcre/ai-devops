import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from copy import deepcopy
from unittest.mock import patch

import designflow_runtime_identity_release as release
from designflow_runtime_identity_release import (
    PROFILE_PATH, RESERVATION, Refused, parse, validate_profile, verify_candidate,
)


class DesignFlowRuntimeIdentityReleaseTests(unittest.TestCase):
    def setUp(self):
        self.profile = parse(PROFILE_PATH.read_text(encoding="utf-8"))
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
                         "failed_job_reservation_head": self.profile["failed_job_recovery_from"]},
        }).encode()
        sources = {".ai-devops/df39-runtime-identity.json": private_config}
        failed_auth = None if authorized else Refused("synthetic unauthorized direct invocation")
        with patch.object(release, "gh_api", gh), patch.object(release, "git", side_effect=lambda _, cmd, *args: {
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

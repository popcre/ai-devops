import json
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

    def run_mocked_gate(self, mode, existing=None, reservation=None):
        actions = []
        branch = {"ref": "refs/heads/main", "object": {"type": "commit", "sha": self.head}}

        def gh(suffix, **kwargs):
            actions.append(("gh", suffix))
            if suffix == "":
                return {"full_name": "popcre/infrastructure", "id": 1184423011}
            if suffix == "/git/ref/heads/main":
                return branch
            if suffix == "/git/ref/tags/df39-runtime-identity-used":
                return existing
            assert suffix == "/git/refs"
            assert kwargs["data"] == {"ref": RESERVATION, "sha": self.head}
            if reservation is None:
                raise Refused("synthetic conflict")
            return reservation

        with patch.object(release, "gh_api", gh), patch.object(release, "git", side_effect=lambda _, cmd, *args: {
            "config": b"https://github.com/popcre/infrastructure.git",
            "rev-parse": self.head.encode(), "status": b"",
        }[cmd]), patch.object(release, "source_bytes", return_value=(self.profile["blobs"], {})), \
                patch.object(release, "launch", side_effect=lambda *args, mode: actions.append(("launch", mode))):
            try:
                release.run(".", "infrastructure", self.head, mode != "verify", {**self.manifest, "mode": mode})
            except Refused:
                actions.append(("refused", mode))
        return actions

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

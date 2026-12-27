import json
import unittest
from copy import deepcopy

from designflow_runtime_identity_release import (
    PROFILE_PATH, Refused, parse, validate_profile, verify_candidate,
)


class DesignFlowRuntimeIdentityReleaseTests(unittest.TestCase):
    def setUp(self):
        self.profile = parse(PROFILE_PATH.read_text(encoding="utf-8"))
        self.head = "a" * 40
        self.manifest = {
            "schema_version": 1, "operation": "df39-runtime-identity/v1",
            "repository": "popcre/infrastructure", "repository_id": 1184423011,
            "issue": 39, "ref": "refs/heads/main", "head": self.head,
        }
        self.inputs = {
            "verified_repo": "popcre/infrastructure", "verified_repo_id": 1184423011,
            "main": self.head, "head": self.head, "dirty": False,
            "effective_class": "infrastructure", "blobs": self.profile["blobs"],
        }

    def test_candidate_digest_is_canonical_and_the_release_stays_disabled(self):
        digest = verify_candidate(self.manifest, self.profile, **self.inputs)
        reversed_fields = dict(reversed(list(self.manifest.items())))
        self.assertEqual(verify_candidate(reversed_fields, self.profile, **self.inputs), digest)
        self.assertEqual(len(digest), 64)
        self.assertFalse(self.profile["enabled"])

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

    def test_profile_rejects_activation_duplicates_and_additional_files(self):
        with self.assertRaises(Refused):
            validate_profile({**self.profile, "enabled": True})
        with self.assertRaises(Refused):
            parse('{"repository_id": 1184423011, "repository_id": 123}')
        with self.assertRaises(Refused):
            parse(json.dumps({"padding": "x" * 8192}))
        extra = {**self.profile["blobs"], "bin/another-executor": "a" * 40}
        with self.assertRaises(Refused):
            validate_profile({**self.profile, "blobs": extra})


if __name__ == "__main__":
    unittest.main()

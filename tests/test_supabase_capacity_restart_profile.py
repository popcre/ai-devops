#!/usr/bin/env python3
"""Offline unit tests for tools/supabase_capacity_restart_profile.py.

Before updating a source pin, confirm that the reviewed shared-db change
has landed and that the pinned files at the fetched origin/main match the
reviewed source. In a shared-db checkout, hash the committed bytes with Bash:

    set -o pipefail
    git show "<reviewed-commit>:<source-path>" | sha256sum
    git show "origin/main:<source-path>" | sha256sum

Check every path in the installed profile and record the reviewed source
commit and PR in the pin-update commit message.
"""
import hashlib
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "tools"))
import supabase_capacity_restart_profile as mod

SHA = "a" * 40


def make_fixture():
    blobs = {name: f"content:{name}\n".encode() for name in mod.SOURCE_FILES}
    pins = {name: hashlib.sha256(data).hexdigest() for name, data in blobs.items()}
    profile = {
        "schema_version": 1,
        "enabled": True,
        "repository": mod.REPOSITORY,
        "workflow": mod.WORKFLOW,
        "source_files": pins,
    }
    consumer = {
        "gates": {
            "infrastructure": {
                "required": [
                    "repository-branch-and-pr",
                    "current-chat-resource-and-action-authorization",
                    "reviewed-production-dispatch",
                    mod.GATE,
                ]
            }
        }
    }
    manifest = {
        "schema_version": 1,
        "operation": "pgss-capacity-restart/v1",
        "repository": mod.REPOSITORY,
        "workflow": mod.WORKFLOW,
        "ref": "main",
        "head_sha": SHA,
        "work_issue": 5609,
        "mode": "preview_only",
    }
    return manifest, profile, consumer, blobs


class TestSupabaseCapacityRestartProfile(unittest.TestCase):
    def test_installed_pins_match_verified_shared_db_source(self):
        # Issue #2747 verified these blobs at popcre/shared-db main
        # commit 2e5c0fbc13a01103e470ca4184a7bc98db7f4b37.
        profile = mod.parse(mod.PROFILE.read_text(encoding="utf-8"))
        pins = profile["source_files"]
        self.assertEqual(set(pins), mod.SOURCE_FILES)
        self.assertEqual(
            pins["scripts/apply_pgss_capacity_restart.py"],
            "4628d80036606d8982d44010007b3f8e77f95ef3459dc7897a7b4a508a635b8c",
        )
        self.assertEqual(
            pins["config/pgss-capacity-restart.json"],
            "d3835b5b57c02f1217a41c5762e1d34a05f0a31102090106ef70dc3528fcf94c",
        )

    def test_qualifies_both_modes_on_linux_and_windows(self):
        for platform in ("linux", "win32"):
            for mode in ("preview_only", "preview_and_production"):
                manifest, profile, consumer, blobs = make_fixture()
                manifest["mode"] = mode
                digest = mod.qualify(
                    manifest, profile, head=SHA, main=SHA,
                    consumer=consumer, blobs=blobs, platform=platform,
                )
                self.assertEqual(len(digest), 64)

    def test_refuses_disabled_profile_or_drift_or_bad_mode(self):
        manifest, profile, consumer, blobs = make_fixture()
        profile["enabled"] = False
        with self.assertRaisesRegex(mod.Refused, "not enabled"):
            mod.qualify(manifest, profile, head=SHA, main=SHA, consumer=consumer, blobs=blobs, platform="win32")

        manifest, profile, consumer, blobs = make_fixture()
        blobs["config/pgss-capacity-restart.json"] = b"tampered"
        with self.assertRaisesRegex(mod.Refused, "source differs"):
            mod.qualify(manifest, profile, head=SHA, main=SHA, consumer=consumer, blobs=blobs, platform="linux")

        manifest, profile, consumer, blobs = make_fixture()
        manifest["mode"] = "production_only"
        with self.assertRaisesRegex(mod.Refused, "outside the closed"):
            mod.qualify(manifest, profile, head=SHA, main=SHA, consumer=consumer, blobs=blobs, platform="win32")

        manifest, profile, consumer, blobs = make_fixture()
        consumer["gates"]["infrastructure"]["required"] = ["reviewed-production-dispatch"]
        with self.assertRaisesRegex(mod.Refused, "not declared"):
            mod.qualify(manifest, profile, head=SHA, main=SHA, consumer=consumer, blobs=blobs, platform="win32")


if __name__ == "__main__":
    unittest.main()

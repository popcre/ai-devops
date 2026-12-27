"""Verify the source pins for the closed DesignFlow #39 release candidate.

This validator does not grant production permission, reserve a run, or connect
to cloud services. The installed profile remains disabled until the bounded
executor and isolated denial-proof lane have both been approved.
"""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent.parent
PROFILE_PATH = ROOT / "config/designflow-runtime-identity-release.json"
REPOSITORY = "popcre/infrastructure"
REPOSITORY_ID = 1184423011
ISSUE = 39
REF = "refs/heads/main"
SHA = re.compile("[0-9a-f]{40}")
FILES = frozenset({
    ".ai-devops/df39-runtime-identity.json",
    "scripts/df39_runtime_identity.py",
    "scripts/df39-runtime-denial-probe.mjs",
})


class Refused(ValueError):
    pass


def require(condition, message):
    if not condition:
        raise Refused(message)


def strict_object(pairs):
    result = {}
    for field, value in pairs:
        require(field not in result, "duplicate release field")
        result[field] = value
    return result


def parse(text):
    require(len(text.encode("utf-8")) <= 8192, "release descriptor exceeds its size bound")
    return json.loads(text, object_pairs_hook=strict_object)


def canonical_id(record):
    return (
        record["repository"] == REPOSITORY
        and type(record["repository_id"]) is int and record["repository_id"] == REPOSITORY_ID
        and type(record["issue"]) is int and record["issue"] == ISSUE
        and record["ref"] == REF
    )


def validate_profile(profile):
    require(isinstance(profile, dict) and set(profile) == {
        "schema_version", "enabled", "repository", "repository_id", "issue", "ref", "blobs",
    }, "unexpected installed release profile fields")
    require(
        canonical_id(profile)
        and type(profile["schema_version"]) is int and profile["schema_version"] == 1
        and profile["enabled"] is False,
        "installed release profile differs from the disabled #39 release candidate",
    )
    pins = profile["blobs"]
    require(isinstance(pins, dict) and set(pins) == FILES, "unexpected release source paths")
    require(all(isinstance(pin, str) and SHA.fullmatch(pin) for pin in pins.values()),
            "invalid committed blob ID")


def verify_candidate(manifest, profile, *, verified_repo, verified_repo_id, main, head,
                     dirty, effective_class, blobs):
    validate_profile(profile)
    require(verified_repo == REPOSITORY and verified_repo_id == REPOSITORY_ID,
            "repository identity could not be proved")
    require(effective_class == "infrastructure" and dirty is False,
            "candidate requires the protected infrastructure class and a clean checkout")
    require(isinstance(head, str) and SHA.fullmatch(head) and main == head,
            "candidate HEAD differs from freshly verified canonical main")
    require(isinstance(manifest, dict) and set(manifest) == {
        "schema_version", "operation", "repository", "repository_id", "issue", "ref", "head",
    }, "unexpected candidate scope fields")
    require(
        canonical_id(manifest) and manifest["operation"] == "df39-runtime-identity/v1"
        and type(manifest["schema_version"]) is int and manifest["schema_version"] == 1
        and manifest["head"] == head,
        "manifest does not name the closed #39 candidate on canonical main",
    )
    require(blobs == profile["blobs"], "candidate sources differ from the installed pins")
    serialized = json.dumps(manifest, sort_keys=True, separators=(",", ":")).encode()
    return hashlib.sha256(serialized).hexdigest()


if __name__ == "__main__":
    try:
        validate_profile(parse(PROFILE_PATH.read_text(encoding="utf-8")))
    except (ValueError, OSError):
        print("DesignFlow #39 candidate profile invalid.", file=sys.stderr)
        sys.exit(1)
    print("DesignFlow #39 candidate profile validated. Production release is disabled.")

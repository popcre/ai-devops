"""Closed production gate and single-use launcher for infrastructure #39."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
PROFILE_PATH = ROOT / "config/designflow-runtime-identity-release.json"
REPOSITORY = "popcre/infrastructure"
REPOSITORY_ID = 1184423011
ISSUE = 39
REF = "refs/heads/main"
RESERVATION = "refs/tags/df39-runtime-identity-used"
SHA = re.compile("[0-9a-f]{40}")
FILES = frozenset({
    ".ai-devops/task-gates.json",
    ".ai-devops/df39-runtime-identity.json",
    "scripts/df39_runtime_identity.py",
    "scripts/df39_runtime_rollout.py",
    "scripts/df39-runtime-denial-probe.mjs",
})
CONSUMER_GATE = "designflow-df39-one-use-rollout"
ORIGINS = frozenset({
    f"https://github.com/{REPOSITORY}", f"https://github.com/{REPOSITORY}.git",
    f"git@github.com:{REPOSITORY}", f"git@github.com:{REPOSITORY}.git",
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
        and profile["enabled"] is True,
        "the installed profile has not enabled the exact #39 release",
    )
    pins = profile["blobs"]
    require(isinstance(pins, dict) and set(pins) == FILES, "unexpected release source paths")
    require(all(isinstance(pin, str) and SHA.fullmatch(pin) for pin in pins.values()),
            "invalid committed blob ID")


def verify_candidate(manifest, profile, *, verified_repo, verified_repo_id, main, head,
                     dirty, effective_class, blobs, mark=None, run_allowed=False):
    validate_profile(profile)
    require(verified_repo == REPOSITORY and verified_repo_id == REPOSITORY_ID,
            "repository identity could not be proved")
    require(effective_class == "infrastructure" and dirty is False,
            "release requires the protected infrastructure class and a clean checkout")
    require(isinstance(manifest, dict) and set(manifest) == {
        "schema_version", "operation", "repository", "repository_id", "issue", "ref", "head", "mode",
    }, "unexpected bounded release fields")
    mode = manifest["mode"]
    require(
        canonical_id(manifest) and manifest["operation"] == "df39-runtime-identity/v1"
        and type(manifest["schema_version"]) is int and manifest["schema_version"] == 1
        and isinstance(head, str) and SHA.fullmatch(head) and manifest["head"] == head
        and mode in ("verify", "execute", "cleanup"),
        "manifest does not name the closed #39 release",
    )
    require(run_allowed == (mode != "verify"), "mode does not match the explicit launch option")
    if mode == "cleanup":
        check_marker(mark, head)
    else:
        require(main == head, "release HEAD differs from freshly verified canonical main")
        require(mark is None, "one-use production release has already been reserved")
    require(blobs == profile["blobs"], "release sources differ from the installed pins")
    identity = {field: value for field, value in manifest.items() if field != "mode"}
    return hashlib.sha256(json.dumps(identity, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def check_marker(mark, head):
    require(isinstance(mark, dict) and mark.get("ref") == RESERVATION
            and mark.get("object", {}).get("type") == "commit"
            and mark["object"].get("sha") == head,
            "one-use reservation does not match this exact source")


def command(name):
    location = shutil.which(name) or shutil.which(name + ".cmd")
    require(location is not None, f"required executable unavailable: {name}")
    return location


def git(repo, *args):
    env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
    env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull,
               GIT_NO_REPLACE_OBJECTS="1", GIT_OPTIONAL_LOCKS="0", GIT_TERMINAL_PROMPT="0")
    return subprocess.run(
        [command("git"), "-c", "core.fsmonitor=false", "-C", str(repo), *args],
        timeout=20, capture_output=True, check=True, env=env,
    ).stdout


def gh_api(suffix, *, missing=False, data=None):
    require("AI_GH_REAL_GH" not in os.environ, "GitHub client overrides are forbidden")
    # Keep ai-gh's admission controls, but resolve neither it nor its client
    # through the caller's PATH. Pass login context without shell startup hooks.
    env = {key: value for key, value in os.environ.items()
           if key in {"HOME", "USERPROFILE", "APPDATA", "LOCALAPPDATA", "SYSTEMROOT",
                      "GH_CONFIG_DIR", "XDG_CONFIG_HOME", "GH_TOKEN", "GITHUB_TOKEN",
                      "SSH_CONNECTION", "DBUS_SESSION_BUS_ADDRESS", "XDG_RUNTIME_DIR"}}
    if os.name == "nt":
        bash = "C:/Program Files/Git/usr/bin/bash.exe"
        env.update(PATH="C:/Program Files/Git/usr/bin;C:/Windows/System32",
                   AI_GH_REAL_GH="C:/Program Files/GitHub CLI/gh.exe")
    else:
        bash = "/bin/bash"
        env.update(PATH="/usr/bin:/bin", AI_GH_REAL_GH="/usr/bin/gh")
    args = [bash, "-p", (ROOT / "bin/ai-gh").as_posix(),
            "api", "--hostname", "github.com", f"repos/{REPOSITORY}{suffix}"]
    if data is not None:
        args.extend(("--method", "POST", "--input", "-"))
    result = subprocess.run(
        args, input=None if data is None else json.dumps(data).encode(),
        timeout=45, capture_output=True, env=env,
    )
    try:
        response = json.loads(result.stdout, object_pairs_hook=strict_object)
    except (ValueError, UnicodeError):
        raise Refused("canonical GitHub response could not be verified") from None
    if result.returncode:
        if missing and result.returncode == 1 and str(response.get("status")) == "404":
            return None
        raise Refused("canonical GitHub refused the fixed release operation")
    require(isinstance(response, dict), "invalid GitHub release response")
    return response


def source_bytes(repo, head, pins):
    actual = {}
    sources = {}
    for path in sorted(FILES):
        tree = git(repo, "ls-tree", head, "--", path).decode("ascii").strip()
        require(re.fullmatch(r"100644 blob [0-9a-f]{40}\t" + re.escape(path), tree),
                "required release source is not a committed regular file")
        actual[path] = tree.split()[2]
        require(actual[path] == pins[path], "release source differs from its installed pin")
        sources[path] = git(repo, "cat-file", "blob", actual[path])
        require(len(sources[path]) < 131_072, "release source exceeds its size bound")
        header = b"blob " + str(len(sources[path])).encode() + b"\x00"
        require(hashlib.sha1(header + sources[path], usedforsecurity=False).hexdigest() == actual[path],
                "release blob bytes do not match the pinned Git object")
    consumer = parse(sources[".ai-devops/task-gates.json"].decode("utf-8"))
    gates = consumer["gates"]["infrastructure"]
    require(CONSUMER_GATE in gates["required"] and "production" in gates["forbidden_actions"],
            "repository has not opted into the closed release while preserving the production prohibition")
    return actual, sources


def launch(sources, receipt, *, mode):
    with tempfile.TemporaryDirectory(prefix="df39-pinned-") as staging:
        path = Path(staging)
        for name, contents in sources.items():
            destination = path / name
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(contents)
        loader = (
            "import sys; sys.path.insert(0, sys.argv[1]); "
            "from df39_runtime_rollout import run; run(sys.argv[2], cleanup=sys.argv[3] == 'cleanup', verify_only=sys.argv[3] == 'verify')"
        )
        result = subprocess.run(
            [sys.executable, "-I", "-B", "-c", loader, str(path / "scripts"), receipt,
             mode],
            cwd=staging, check=False,
        )
        require(result.returncode == 0, "bounded executor did not complete; inspect the existing release marker")


def run(repo, class_name, base, execute, manifest):
    profile = parse(PROFILE_PATH.read_text(encoding="utf-8"))
    validate_profile(profile)
    require(git(repo, "config", "--local", "--get", "remote.origin.url").decode().strip() in ORIGINS,
            "checkout origin is not the canonical infrastructure repository")
    head = git(repo, "rev-parse", "HEAD").decode().strip()
    require(base == head, "recorded release starting commit no longer matches HEAD")
    dirty = bool(git(repo, "status", "--porcelain", "--untracked-files=all", "--ignored"))
    metadata = gh_api("")
    main = gh_api("/git/ref/heads/main")
    require(main.get("ref") == REF and main.get("object", {}).get("type") == "commit",
            "canonical main reference unavailable")
    actual, sources = source_bytes(repo, head, profile["blobs"])
    mark = gh_api("/git/ref/tags/df39-runtime-identity-used", missing=True)
    receipt = verify_candidate(
        manifest, profile, verified_repo=metadata.get("full_name"), verified_repo_id=metadata.get("id"),
        main=main["object"].get("sha"), head=head, dirty=dirty, effective_class=class_name,
        blobs=actual, mark=mark, run_allowed=execute,
    )
    if manifest["mode"] in ("verify", "execute"):
        launch(sources, receipt, mode="verify")
    if manifest["mode"] == "verify":
        print("DesignFlow #39 production gate passed for the exact reviewed executor. No reservation consumed.")
        return
    if manifest["mode"] == "execute":
        require(gh_api("/git/ref/heads/main") == main, "canonical main moved before reservation")
        require(git(repo, "rev-parse", "HEAD").decode().strip() == head, "checkout moved before reservation")
        check_marker(gh_api("/git/refs", data={"ref": RESERVATION, "sha": head}), head)
    launch(sources, receipt, mode=manifest["mode"])


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--repo", type=Path, required=True)
    cli.add_argument("--class", dest="class_name", required=True)
    cli.add_argument("--base", required=True)
    cli.add_argument("--execute", action="store_true")
    args = cli.parse_args()
    try:
        run(args.repo, args.class_name, args.base, args.execute, parse(sys.stdin.read(8193)))
    except Refused as error:
        print(f"ai-task-gates: STOP. {error}", file=sys.stderr)
        sys.exit(3)
    except (ValueError, OSError, subprocess.SubprocessError, KeyError, TypeError):
        print("ai-task-gates: STOP. The exact DesignFlow #39 release could not be verified.", file=sys.stderr)
        sys.exit(3)

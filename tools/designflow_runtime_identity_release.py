"""Closed production gate and single-use launcher for infrastructure #39."""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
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
RECOVERY_RESERVATION = "refs/tags/df39-runtime-identity-recovery-used"
JOB_RECOVERY_RESERVATION = "refs/tags/df39-runtime-identity-job-recovery-used"
MODES = frozenset(prefix + mode for prefix in ("", "recovery-", "job-recovery-")
                  for mode in ("verify", "execute", "cleanup"))
STATE_OVERRIDES = frozenset({"AI_TASK_GATES_DIR", "AI_TASK_GATES_FILE", "AI_REPO_POLICY_BIN", "BASH_ENV", "ENV"})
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
        "schema_version", "enabled", "repository", "repository_id", "issue", "ref", "blobs", "recovery_from",
        "failed_job_recovery_from",
    }, "unexpected installed release profile fields")
    require(
        canonical_id(profile)
        and type(profile["schema_version"]) is int and profile["schema_version"] == 1
        and profile["enabled"] is True and SHA.fullmatch(profile["recovery_from"])
        and SHA.fullmatch(profile["failed_job_recovery_from"]),
        "the installed profile has not enabled the exact #39 release",
    )
    pins = profile["blobs"]
    require(isinstance(pins, dict) and set(pins) == FILES, "unexpected release source paths")
    require(all(isinstance(pin, str) and SHA.fullmatch(pin) for pin in pins.values()),
            "invalid committed blob ID")


def verify_candidate(manifest, profile, *, verified_repo, verified_repo_id, main, head,
                     dirty, effective_class, blobs, mark=None, original_mark=None, failed_job_mark=None,
                     run_allowed=False):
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
        and isinstance(mode, str) and mode in MODES,
        "manifest does not name the closed #39 release",
    )
    job_recovery = mode.startswith("job-recovery-")
    recovery = job_recovery or mode.startswith("recovery-")
    operation = mode.removeprefix("job-").removeprefix("recovery-")
    require(run_allowed == (operation != "verify"), "mode does not match the explicit launch option")
    if recovery:
        check_marker(original_mark, profile["recovery_from"], RESERVATION)
    if job_recovery:
        check_marker(failed_job_mark, profile["failed_job_recovery_from"], RECOVERY_RESERVATION)
    if operation == "cleanup":
        reference = JOB_RECOVERY_RESERVATION if job_recovery else RECOVERY_RESERVATION if recovery else RESERVATION
        check_marker(mark, head, reference)
    else:
        require(main == head, "release HEAD differs from freshly verified canonical main")
        require(mark is None, "one-use production release has already been reserved")
    require(blobs == profile["blobs"], "release sources differ from the installed pins")
    identity = {field: value for field, value in manifest.items() if field != "mode"}
    if recovery:
        identity["recovery_from"] = profile["recovery_from"]
    if job_recovery:
        identity["failed_job_recovery_from"] = profile["failed_job_recovery_from"]
    return hashlib.sha256(json.dumps(identity, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def check_marker(mark, head, reference=RESERVATION):
    require(isinstance(mark, dict) and mark.get("ref") == reference
            and mark.get("object", {}).get("type") == "commit"
            and mark["object"].get("sha") == head,
            "one-use reservation does not match this exact source")


def git(repo, *args):
    env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
    env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull,
               GIT_NO_REPLACE_OBJECTS="1", GIT_OPTIONAL_LOCKS="0", GIT_TERMINAL_PROMPT="0")
    git_binary = "C:/Program Files/Git/cmd/git.exe" if os.name == "nt" else "/usr/bin/git"
    return subprocess.run(
        [git_binary, "-c", "core.fsmonitor=false", "-C", str(repo), *args],
        timeout=20, capture_output=True, check=True, env=env,
    ).stdout


def profile_home():
    if os.name != "nt":
        from pwd import getpwuid

        return Path(getpwuid(os.getuid()).pw_dir).resolve(strict=True)

    from ctypes import POINTER, WinDLL, byref, create_unicode_buffer
    from ctypes.wintypes import BOOL, DWORD, HANDLE, LPWSTR

    kernel = WinDLL("kernel32.dll", winmode=0x800)
    security = WinDLL("advapi32.dll", winmode=0x800)
    userenv = WinDLL("userenv.dll", winmode=0x800)
    kernel.GetCurrentProcess.restype = HANDLE
    kernel.CloseHandle.argtypes = (HANDLE,)
    security.OpenProcessToken.argtypes = (HANDLE, DWORD, POINTER(HANDLE))
    security.OpenProcessToken.restype = BOOL
    userenv.GetUserProfileDirectoryW.argtypes = (HANDLE, LPWSTR, POINTER(DWORD))
    userenv.GetUserProfileDirectoryW.restype = BOOL
    token = HANDLE()
    require(security.OpenProcessToken(kernel.GetCurrentProcess(), 0x0008, byref(token)),
            "could not verify the current Windows user profile")
    try:
        length = DWORD()
        userenv.GetUserProfileDirectoryW(token, None, byref(length))
        require(1 < length.value < 32768, "invalid Windows user profile path")
        result = create_unicode_buffer(length.value)
        require(userenv.GetUserProfileDirectoryW(token, result, byref(length)),
                "could not resolve the current Windows user profile")
        return Path(result.value).resolve(strict=True)
    finally:
        kernel.CloseHandle(token)


def linux_receipt_matches(rows, launcher, source, head, digest):
    fields = [line.split("\t") for line in rows]
    metadata = [row[2] for row in fields if len(row) >= 3 and row[:2] == ["meta", "source_sha"]]
    links = [row[2:4] for row in fields
             if len(row) >= 4 and row[:2] == ["symlink", str(launcher)]]
    return metadata == [head] and links == [[str(source), digest]]

def installed_source_matches(path, working, committed, *, windows):
    if windows and path in ("tools/designflow_runtime_identity_release.py",
                            "config/designflow-runtime-identity-release.json"):
        working = working.replace(b"\r\n", b"\n")
    return working == committed

def verify_task_authorization(repo, head, digest, *, now=None):
    require(not STATE_OVERRIDES.intersection(os.environ), "task state or shell overrides are forbidden")
    worktree = git(repo, "rev-parse", "--show-toplevel").decode().strip()
    home = profile_home()
    key = hashlib.sha256((REPOSITORY + "\0" + worktree).encode()).hexdigest()
    state = home / ".local/state/ai-devops/task-gates" / (key + ".json")
    require(state.is_file() and not state.is_symlink() and state.stat().st_size <= 65536
            and state.resolve().is_relative_to(home),
            "managed workspace task authorization is missing")
    if os.name != "nt":
        require(state.stat().st_uid == os.getuid() and not state.stat().st_mode & 0o077,
                "managed workspace task authorization is not private")
    auth = json.loads(state.read_text(encoding="utf-8"), object_pairs_hook=strict_object)
    require(auth["identity"] == REPOSITORY and auth["worktree"] == worktree
            and auth["base"] == head and auth["start_head"] == head
            and auth["declared_class"] == "infrastructure",
            "managed task authorization does not match the protected workspace and exact source")
    current = now or datetime.now(timezone.utc)
    require(isinstance(auth["overrides"], list), "managed task authorization records are invalid")
    for row in reversed(auth["overrides"]):
        if isinstance(row, dict) and row.get("kind") == "df39-owner-authorization" and row.get("action") == "production":
            require(isinstance(row.get("at"), str), "managed task authorization time is invalid")
            elapsed = (current - datetime.fromisoformat(row["at"].replace("Z", "+00:00"))).total_seconds()
            require(row.get("observed_class") == "infrastructure" and row.get("reason") == digest
                    and 0 <= elapsed <= 600, "exact gate authorization is stale or names a different action")
            return
    raise Refused("explicit managed gate authorization was not independently recorded")


def verify_installed_toolkit():
    require(git(ROOT, "symbolic-ref", "HEAD").decode().strip() == REF
            and git(ROOT, "rev-parse", "--path-format=absolute", "--git-dir")
            == git(ROOT, "rev-parse", "--path-format=absolute", "--git-common-dir"),
            "production launch requires the canonical installed toolkit checkout")
    head = git(ROOT, "rev-parse", "HEAD").decode().strip()
    gate = git(ROOT, "cat-file", "blob", f"{head}:bin/ai-task-gates")
    digest = hashlib.sha256(gate).hexdigest()
    if os.name == "nt":
        launcher = profile_home() / ".local/bin/ai-task-gates"
        require(launcher.is_file(), "managed toolkit launcher unavailable")
        receipt = launcher.read_text(encoding="utf-8").splitlines()
        command_receipt = launcher.with_suffix(".cmd").read_text(encoding="utf-8").splitlines()
        gate_path = (ROOT / "bin/ai-task-gates").as_posix()
        shell_path = f"/{gate_path[0]}{gate_path[2:]}"
        require(f"# source-sha={head}" in receipt and f"# source-hash={digest}" in receipt
                and f"rem source-sha={head}" in command_receipt and f"rem source-hash={digest}" in command_receipt
                and f'exec "{shell_path}" "$@"'.casefold() in [line.casefold() for line in receipt],
                "managed Windows launch receipts do not attest this source and route")
    else:
        launcher = Path("/usr/local/bin/ai-task-gates")
        manifest = Path("/etc/ai-devops/install-manifest.tsv").read_text(encoding="utf-8").splitlines()
        source = ROOT / "bin/ai-task-gates"
        require(launcher.is_symlink() and launcher.resolve() == source.resolve()
                and linux_receipt_matches(manifest, launcher, source, head, digest),
                "managed Linux launch receipt does not attest this source")
    for path in ("bin/ai-task-gates", "tools/designflow_runtime_identity_release.py",
                 "config/designflow-runtime-identity-release.json"):
        committed = git(ROOT, "cat-file", "blob", f"{head}:{path}")
        working = (ROOT / path).read_bytes()
        require(installed_source_matches(path, working, committed, windows=os.name == "nt"),
                "managed toolkit release source changed on disk")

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
            "from df39_runtime_rollout import run; "
            "run(sys.argv[2], cleanup=sys.argv[3].endswith('cleanup'), "
            "verify_only=sys.argv[3].endswith('verify'), "
            "recovery=sys.argv[3].startswith(('recovery-', 'job-recovery-')), "
            "job_recovery=sys.argv[3].startswith('job-recovery-'))"
        )
        result = subprocess.run(
            [sys.executable, "-I", "-B", "-c", loader, str(path / "scripts"), receipt,
             mode],
            cwd=staging, check=False,
        )
        require(result.returncode == 0, "bounded executor did not complete; inspect the existing release marker")


def run(repo, class_name, base, execute, manifest, descriptor_digest=None):
    profile = parse(PROFILE_PATH.read_text(encoding="utf-8"))
    validate_profile(profile)
    require(git(repo, "config", "--local", "--get", "remote.origin.url").decode().strip() in ORIGINS,
            "checkout origin is not the canonical infrastructure repository")
    head = git(repo, "rev-parse", "HEAD").decode().strip()
    require(base == head, "recorded release starting commit no longer matches HEAD")
    if execute:
        require(isinstance(descriptor_digest, str) and re.fullmatch(r"[0-9a-f]{64}", descriptor_digest),
                "release descriptor digest unavailable")
        verify_installed_toolkit()
        verify_task_authorization(repo, head, descriptor_digest)
    dirty = bool(git(repo, "status", "--porcelain", "--untracked-files=all", "--ignored"))
    metadata = gh_api("")
    main = gh_api("/git/ref/heads/main")
    require(main.get("ref") == REF and main.get("object", {}).get("type") == "commit",
            "canonical main reference unavailable")
    actual, sources = source_bytes(repo, head, profile["blobs"])
    mode = manifest["mode"]
    require(isinstance(mode, str) and isinstance(mode, str) and mode in MODES, "mode is outside the exact release descriptors")
    job_recovery = mode.startswith("job-recovery-")
    recovery = job_recovery or mode.startswith("recovery-")
    operation = mode.removeprefix("job-").removeprefix("recovery-")
    original = gh_api("/git/ref/tags/df39-runtime-identity-used", missing=True)
    prior_recovery = gh_api("/git/ref/tags/df39-runtime-identity-recovery-used", missing=True) if recovery else None
    if job_recovery:
        mark = gh_api("/git/ref/tags/df39-runtime-identity-job-recovery-used", missing=True)
        reference = JOB_RECOVERY_RESERVATION
    elif recovery:
        mark, reference = prior_recovery, RECOVERY_RESERVATION
    else:
        mark, reference = original, RESERVATION
    private = parse(sources[".ai-devops/df39-runtime-identity.json"].decode("utf-8"))
    require(private["recovery"]["original_reservation_head"] == profile["recovery_from"]
            and private["recovery"]["failed_job_reservation_head"] == profile["failed_job_recovery_from"],
            "installed recovery source disagrees with the private checkpoint")
    receipt = verify_candidate(
        manifest, profile, verified_repo=metadata.get("full_name"), verified_repo_id=metadata.get("id"),
        main=main["object"].get("sha"), head=head, dirty=dirty, effective_class=class_name,
        blobs=actual, mark=mark, original_mark=original, failed_job_mark=prior_recovery, run_allowed=execute,
    )
    if operation in ("verify", "execute"):
        prefix = mode.removesuffix(operation)
        launch(sources, receipt, mode=prefix + "verify")
    if operation == "verify":
        print("DesignFlow #39 production gate passed for the exact reviewed executor. No reservation consumed.")
        return
    if operation == "execute":
        require(gh_api("/git/ref/heads/main") == main, "canonical main moved before reservation")
        require(git(repo, "rev-parse", "HEAD").decode().strip() == head, "checkout moved before reservation")
        check_marker(gh_api("/git/refs", data={"ref": reference, "sha": head}), head, reference)
    launch(sources, receipt, mode=mode)

if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--repo", type=Path, required=True)
    cli.add_argument("--class", dest="class_name", required=True)
    cli.add_argument("--base", required=True)
    cli.add_argument("--execute", action="store_true")
    args = cli.parse_args()
    try:
        descriptor = sys.stdin.buffer.read(8193)
        run(args.repo, args.class_name, args.base, args.execute, parse(descriptor.decode("utf-8")),
            hashlib.sha256(descriptor).hexdigest())
    except Refused as error:
        print(f"ai-task-gates: STOP. {error}", file=sys.stderr)
        sys.exit(3)
    except (ValueError, OSError, subprocess.SubprocessError, KeyError, TypeError):
        print("ai-task-gates: STOP. The exact DesignFlow #39 release could not be verified.", file=sys.stderr)
        sys.exit(3)

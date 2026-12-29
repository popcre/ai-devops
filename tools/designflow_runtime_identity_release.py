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
REPLACEMENT_PROOF_USED = "refs/tags/df39-runtime-identity-four-proof-used"
ITEM_IAM_RECOVERY_USED = "refs/tags/df39-runtime-identity-item-iam-recovery-used"
STAGED_JOB_USED = "refs/tags/df39-runtime-identity-prepared-job-used"
RECONCILE_USED = "refs/tags/df39-runtime-identity-slot-one-reconcile-used"
RECONCILE_COMPLETE = "refs/tags/df39-runtime-identity-slot-one-reconciled"
PREPARATION_SLOTS = tuple((f"refs/tags/df39-runtime-identity-prepare-{index}-used",
                           f"refs/tags/df39-runtime-identity-prepare-{index}-result") for index in range(1, 4))
RECONCILE_MODES = frozenset({"replacement-reconcile-verify", "replacement-reconcile-execute", "replacement-reconcile-certify"})
STAGED_MODES = frozenset({"replacement-prepare-verify", "replacement-prepare-execute",
                          "replacement-job-verify", "replacement-job-execute", "replacement-job-cleanup"}) | RECONCILE_MODES
REPLACEMENT_PROOF_COMPLETE = "refs/tags/df39-runtime-identity-four-proof-complete"
ACTIVATION_USED = "refs/tags/df39-runtime-identity-activation-used"
ACTIVATION_FAILED = "refs/tags/df39-runtime-identity-activation-rolled-back"
CONTINUATION_USED = "refs/tags/df39-runtime-identity-activation-continuation-used"
REPLACEMENT_MODES = frozenset({
    "replacement-proof-verify", "replacement-proof-execute", "replacement-cleanup",
    "replacement-iam-recovery-verify", "replacement-iam-recovery-execute", "replacement-iam-recovery-cleanup",
    "replacement-activate-verify", "replacement-activate-execute",
    "replacement-continue-verify", "replacement-continue-execute",
}) | STAGED_MODES
MODES = frozenset(prefix + mode for prefix in ("", "recovery-", "job-recovery-")
                  for mode in ("verify", "execute", "cleanup"))
STATE_OVERRIDES = frozenset({"AI_TASK_GATES_DIR", "AI_TASK_GATES_FILE", "AI_REPO_POLICY_BIN", "BASH_ENV", "ENV"})
SHA = re.compile("[0-9a-f]{40}")
FILES = frozenset({
    ".ai-devops/task-gates.json",
    ".ai-devops/df39-runtime-identity.json",
    "scripts/df39_runtime_identity.py",
    "scripts/df39_runtime_rollout.py",
    "scripts/df39_replacement_runtime.py",
    "scripts/df39_staged_runtime.py",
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


def parse_pinned_private_profile(source):
    require(len(source) <= 12288, "pinned private profile exceeds its size bound")
    return json.loads(source.decode("utf-8"), object_pairs_hook=strict_object)


def canonical_id(record):
    return (
        record["repository"] == REPOSITORY
        and type(record["repository_id"]) is int and record["repository_id"] == REPOSITORY_ID
        and type(record["issue"]) is int and record["issue"] == ISSUE
        and record["ref"] == REF
    )


def validate_profile(profile):
    require(isinstance(profile, dict) and set(profile) - {"retained_activation"} == {
        "schema_version", "enabled", "repository", "repository_id", "issue", "ref", "blobs", "recovery_from",
        "failed_job_recovery_from", "failed_activation_recovery_from", "failed_item_iam_recovery_from",
        "failed_item_enable_recovery_from", "failed_slot_one_from",
    }, "unexpected installed release profile fields")
    require(
        canonical_id(profile)
        and type(profile["schema_version"]) is int and profile["schema_version"] == 1
        and profile["enabled"] is True and SHA.fullmatch(profile["recovery_from"])
        and SHA.fullmatch(profile["failed_job_recovery_from"])
        and SHA.fullmatch(profile["failed_activation_recovery_from"])
        and SHA.fullmatch(profile["failed_item_iam_recovery_from"])
        and SHA.fullmatch(profile["failed_item_enable_recovery_from"]) and SHA.fullmatch(profile["failed_slot_one_from"]),
        "the installed profile has not enabled the exact #39 release",
    )
    retained = profile.get("retained_activation")
    if "retained_activation" in profile:
        require(isinstance(retained, dict) and set(retained) == {"proof_head", "proof_tag", "receipt"}
                and all(SHA.fullmatch(retained[key]) for key in ("proof_head", "proof_tag"))
                and re.fullmatch(r"[0-9a-f]{64}", retained["receipt"]), "invalid retained production proof pin")
    pins = profile["blobs"]
    require(isinstance(pins, dict) and set(pins) == FILES, "unexpected release source paths")
    require(all(isinstance(pin, str) and SHA.fullmatch(pin) for pin in pins.values()),
            "invalid committed blob ID")


def verify_context(manifest, profile, *, verified_repo, verified_repo_id, head, dirty, effective_class, blobs):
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
        and isinstance(mode, str) and mode in (MODES | REPLACEMENT_MODES),
        "manifest does not name the closed #39 release",
    )
    require(blobs == profile["blobs"], "release sources differ from the installed pins")


def verify_candidate(manifest, profile, *, main, mark=None, original_mark=None,
                     failed_job_mark=None, run_allowed=False, **context):
    verify_context(manifest, profile, **context)
    mode = manifest["mode"]
    require(mode in MODES, "use the separate four-login replacement release")
    head = context["head"]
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


def launch(sources, receipt, *, mode, proof_record=None):
    with tempfile.TemporaryDirectory(prefix="df39-pinned-") as staging:
        path = Path(staging)
        for name, contents in sources.items():
            destination = path / name
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(contents)
        proof_path = path / "proof.json"
        result_path = path / "result.json"
        if proof_record is not None:
            proof_path.write_text(json.dumps(proof_record), encoding="utf-8")
        loader = (
            "import sys; sys.path.insert(0, sys.argv[1]); "
            "from df39_runtime_rollout import run; "
            "run(sys.argv[2], cleanup=sys.argv[3].endswith('cleanup'), "
            "verify_only=sys.argv[3].endswith('verify'), "
            "recovery=sys.argv[3].startswith(('recovery-', 'job-recovery-')), "
            "job_recovery=sys.argv[3].startswith('job-recovery-'))"
        )
        if mode in REPLACEMENT_MODES:
            loader = ("import sys; sys.path.insert(0, sys.argv[1]); "
                      "from df39_replacement_runtime import run_phase; run_phase(sys.argv[2], sys.argv[3], sys.argv[4])")
        if mode in STAGED_MODES:
            loader = ("import sys; sys.path.insert(0, sys.argv[1]); "
                      "from df39_staged_runtime import run_staged_phase; "
                      "run_staged_phase(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5])")
        result = subprocess.run(
            [sys.executable, "-I", "-B", "-c", loader, str(path / "scripts"), receipt,
             mode, str(proof_path), str(result_path)],
            cwd=staging, check=False,
        )
        if result.returncode == 42 and mode in {"replacement-activate-execute", "replacement-continue-execute"}:
            return 42
        require(result.returncode == 0, "bounded executor did not complete; inspect the existing release marker")
        if mode in {"replacement-prepare-verify", "replacement-prepare-execute", "replacement-job-execute",
                    "replacement-reconcile-verify", "replacement-reconcile-execute", "replacement-reconcile-certify"}:
            require(result_path.is_file() and not result_path.is_symlink() and result_path.stat().st_size <= 8192,
                    "staged executor did not emit its bounded receipt")
            return parse(result_path.read_text(encoding="utf-8"))
        return None


def read_ref(reference):
    return gh_api("/git/ref/" + reference.removeprefix("refs/"), missing=True)


def reserve(repo, head, main, reference):
    require(gh_api("/git/ref/heads/main") == main, "canonical main moved before reservation")
    require(git(repo, "rev-parse", "HEAD").decode().strip() == head, "checkout moved before reservation")
    check_marker(gh_api("/git/refs", data={"ref": reference, "sha": head}), head, reference)


def proof_payload(record, receipt):
    require(isinstance(record, dict) and set(record) == {
        "schema_version", "rollout", "job_deleted", "frontend_account_id", "baselines", "proofs",
    } and record["schema_version"] == 1 and record["rollout"] == receipt and record["job_deleted"] is True
        and re.fullmatch(r"[0-9]{21}", record["frontend_account_id"])
        and set(record["baselines"]) == {"frontend", "item", "sync", "core", "bff"}
        and set(record["proofs"]) == {"item", "sync", "core", "bff"},
        "replacement proof record is outside the exact release")
    require(all(re.fullmatch(r"[0-9a-f]{64}", value) for value in record["baselines"].values()),
            "replacement proof record contains invalid baseline commitments")
    require(all(set(proof) == {"account_id", "execution", "completed_at"}
                and re.fullmatch(r"[0-9]{21}", proof["account_id"])
                and re.fullmatch(r"df39-runtime-denial-replacement-[a-z0-9]+", proof["execution"])
                and re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z", proof["completed_at"])
                for proof in record["proofs"].values()), "replacement proof record has invalid execution metadata")
    require(len({entry["execution"] for entry in record["proofs"].values()}) == 4
            and len({entry["account_id"] for entry in record["proofs"].values()} | {record["frontend_account_id"]}) == 5,
            "replacement proof record repeats an execution or identity")
    return record


def read_annotated_record(reference, head, *, expected_tag=None):
    ref = read_ref(reference)
    require(ref and ref.get("ref") == reference and ref.get("object", {}).get("type") == "tag"
            and SHA.fullmatch(ref["object"].get("sha", "")), "no scoped release result is published")
    require(expected_tag is None or ref["object"]["sha"] == expected_tag,
            "completed proof tag differs from the exact retained evidence object")
    tag = gh_api("/git/tags/" + ref["object"]["sha"])
    require(tag.get("sha") == ref["object"]["sha"] and tag.get("tag") == reference.removeprefix("refs/tags/")
            and tag.get("object", {}).get("type") == "commit" and tag["object"].get("sha") == head,
            "published record is not attached to the exact recovery source")
    return parse(tag["message"])


def publish_annotated_record(reference, head, record):
    message = json.dumps(record, sort_keys=True, separators=(",", ":"))
    tag = gh_api("/git/tags", data={"tag": reference.removeprefix("refs/tags/"), "message": message,
                                   "object": head, "type": "commit"})
    require(SHA.fullmatch(tag.get("sha", "")) and tag.get("object", {}).get("sha") == head,
            "could not publish the exact release evidence object")
    ref = gh_api("/git/refs", data={"ref": reference, "sha": tag["sha"]})
    require(ref.get("ref") == reference and ref.get("object", {}).get("type") == "tag"
            and ref["object"].get("sha") == tag["sha"], "could not reserve the release result reference")


def read_completed_proof(head, receipt, *, expected_tag=None):
    return proof_payload(read_annotated_record(REPLACEMENT_PROOF_COMPLETE, head, expected_tag=expected_tag), receipt)


def publish_completed_proof(head, record, receipt):
    publish_annotated_record(REPLACEMENT_PROOF_COMPLETE, head, proof_payload(record, receipt))


def preparation_payload(record, receipt):
    names = {"item", "sync", "core", "bff"}
    require(isinstance(record, dict) and set(record) == {"schema_version", "rollout", "state", "accounts", "baselines", "policy"}
            and record["schema_version"] == 1 and record["rollout"] == receipt and record["state"] in {"paused", "prepared"},
            "invalid scoped preparation result")
    accounts = record["accounts"]
    require(isinstance(accounts, dict) and "item" in accounts and set(accounts) <= names
            and (record["state"] == "paused" or set(accounts) == names)
            and all(re.fullmatch(r"[0-9]{21}", uid) for uid in accounts.values())
            and len(set(accounts.values())) == len(accounts), "invalid scoped preparation accounts")
    require(set(record["baselines"]) == names | {"frontend"}
            and all(re.fullmatch(r"[0-9a-f]{64}", value) for value in (*record["baselines"].values(), record["policy"])),
            "invalid scoped preparation commitments")
    return record


def preparation_checkpoint(head, receipt):
    check_marker(read_ref(RECONCILE_USED), head, RECONCILE_USED)
    prior = preparation_payload(read_annotated_record(RECONCILE_COMPLETE, head), receipt)
    require(prior["state"] == "paused" and set(prior["accounts"]) == {"item", "sync", "core", "bff"},
            "first slot reconciliation does not cover four exact rollback logins")
    for reservation, result in PREPARATION_SLOTS[1:]:
        used = read_ref(reservation)
        if used is None:
            require(read_ref(result) is None, "preparation result has no matching reservation")
            return reservation, result, prior
        check_marker(used, head, reservation)
        prior = preparation_payload(read_annotated_record(result, head), receipt)
        if prior["state"] == "prepared":
            return None, None, prior
    return None, None, prior


def reserved_release_head(repo, reference, head, pins):
    mark = read_ref(reference)
    prior = (mark or {}).get("object", {}).get("sha", "")
    require(isinstance(prior, str) and SHA.fullmatch(prior), "missing release reservation commit")
    check_marker(mark, prior, reference)
    if prior != head:
        require(git(repo, "merge-base", prior, head).decode().strip() == prior,
                "reservation is outside the current main history")
        source_bytes(repo, prior, pins)
    return prior


def run_replacement(repo, manifest, profile, main, sources, execute, context):
    verify_context(manifest, profile, **context)
    mode, head = manifest["mode"], context["head"]
    require(execute == (not mode.endswith("-verify")), "mode does not match the explicit launch option")
    for reference, field in ((RESERVATION, "recovery_from"),
                             (RECOVERY_RESERVATION, "failed_job_recovery_from"),
                             (JOB_RECOVERY_RESERVATION, "failed_activation_recovery_from")):
        check_marker(read_ref(reference), profile[field], reference)
    for reference, field in ((REPLACEMENT_PROOF_USED, "failed_item_iam_recovery_from"),
                             (ITEM_IAM_RECOVERY_USED, "failed_item_enable_recovery_from")):
        check_marker(read_ref(reference), profile[field], reference)
    first_reservation, first_result = PREPARATION_SLOTS[0]
    check_marker(read_ref(first_reservation), profile["failed_slot_one_from"], first_reservation)
    require(read_ref(first_result) is None, "first preparation receipt exists outside the known rollback")
    require(mode in (STAGED_MODES | {"replacement-activate-verify", "replacement-activate-execute",
                                     "replacement-continue-verify", "replacement-continue-execute"}),
            "prior replacement proof and IAM recovery reservations are spent")
    identity = {field: value for field, value in manifest.items() if field != "mode"}
    identity["replacement_scope"] = profile["failed_activation_recovery_from"]
    identity["item_enable_recovery_scope"] = profile["failed_item_enable_recovery_from"]
    identity["first_slot_recovery_scope"] = profile["failed_slot_one_from"]
    retained = profile.get("retained_activation")
    if retained is not None:
        require(mode not in STAGED_MODES, "the completed proof is immutable and this release admits activation only")
        identity["head"] = retained["proof_head"]
    elif mode not in STAGED_MODES:
        identity["head"] = reserved_release_head(repo, STAGED_JOB_USED, head, profile["blobs"])
    receipt = hashlib.sha256(json.dumps(identity, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
    if mode == "replacement-job-cleanup":
        check_marker(read_ref(STAGED_JOB_USED), head, STAGED_JOB_USED)
        launch(sources, receipt, mode=mode)
        return
    require(main["object"].get("sha") == head, "release HEAD differs from freshly verified canonical main")
    if mode in STAGED_MODES:
        require(read_ref(STAGED_JOB_USED) is None and read_ref(REPLACEMENT_PROOF_COMPLETE) is None,
                "the sole replacement Job has already been reserved")
        if mode in RECONCILE_MODES:
            require(read_ref(RECONCILE_COMPLETE) is None, "first preparation rollback already reconciled")
            require(all(read_ref(reference) is None for pair in PREPARATION_SLOTS[1:] for reference in pair),
                    "later preparation activity prevents first-slot reconciliation")
            claimed = read_ref(RECONCILE_USED)
            verified = None
            if mode != "replacement-reconcile-certify":
                if execute:
                    require(claimed is None, "BFF disable reconciliation already reserved; certify a verified disable only")
                verified = preparation_payload(launch(sources, receipt, mode="replacement-reconcile-verify"), receipt)
                require(verified["state"] == "paused" and set(verified["accounts"]) == {"item", "sync", "core", "bff"},
                        "reconciliation preflight requires all four exact rollback accounts")
                if not execute:
                    return
                reserve(repo, head, main, RECONCILE_USED)
            else:
                check_marker(claimed, head, RECONCILE_USED)
            record = preparation_payload(launch(sources, receipt, mode=mode, proof_record=verified), receipt)
            require(record["state"] == "paused" and set(record["accounts"]) == {"item", "sync", "core", "bff"},
                    "first slot reconciliation must cover four exact rollback accounts")
            publish_annotated_record(RECONCILE_COMPLETE, head, record)
            return
        reservation, result, prior = preparation_checkpoint(head, receipt)
        if mode in {"replacement-prepare-verify", "replacement-prepare-execute"}:
            require(reservation is not None, "preparation already completed or all bounded attempts are spent")
            verified = preparation_payload(launch(sources, receipt, mode="replacement-prepare-verify", proof_record=prior), receipt)
            require(verified["state"] == "paused", "read-only preparation must not claim prepared state")
            if execute:
                reserve(repo, head, main, reservation)
                record = preparation_payload(launch(sources, receipt, mode=mode, proof_record=verified), receipt)
                publish_annotated_record(result, head, record)
                require(record["state"] == "prepared", "preparation paused safely before Job reservation")
        else:
            require(prior is not None and prior["state"] == "prepared", "all four prepared logins must be verified before Job reservation")
            launch(sources, receipt, mode="replacement-job-verify", proof_record=prior)
            if execute:
                reserve(repo, head, main, STAGED_JOB_USED)
                record = launch(sources, receipt, mode=mode, proof_record=prior)
                publish_completed_proof(head, record, receipt)
        return
    if retained is None:
        record = read_completed_proof(identity["head"], receipt)
    else:
        require(receipt == retained["receipt"], "retained proof does not match the exact historical release receipt")
        check_marker(read_ref(STAGED_JOB_USED), retained["proof_head"], STAGED_JOB_USED)
        record = read_completed_proof(retained["proof_head"], receipt, expected_tag=retained["proof_tag"])
    if mode.startswith("replacement-continue-"):
        activation_head = reserved_release_head(repo, ACTIVATION_USED, head, profile["blobs"])
        check_marker(read_ref(ACTIVATION_FAILED), activation_head, ACTIVATION_FAILED)
        reference = CONTINUATION_USED
    else:
        reference = ACTIVATION_USED
    require(read_ref(reference) is None, "this bounded activation attempt has already been reserved")
    launch(sources, receipt, mode=mode.removesuffix("-execute") + "-verify"
           if execute else mode, proof_record=record)
    if execute:
        reserve(repo, head, main, reference)
        result = launch(sources, receipt, mode=mode, proof_record=record)
        if result == 42:
            if reference == ACTIVATION_USED:
                check_marker(gh_api("/git/refs", data={"ref": ACTIVATION_FAILED, "sha": head}),
                             head, ACTIVATION_FAILED)
            raise Refused("activation stopped after verified rollback; the proof job remains deleted")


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
    require(isinstance(mode, str) and mode in (MODES | REPLACEMENT_MODES), "mode is outside the exact release descriptors")
    private = parse_pinned_private_profile(sources[".ai-devops/df39-runtime-identity.json"])
    checkpoint = private["recovery"]
    require(checkpoint["original_reservation_head"] == profile["recovery_from"]
            and checkpoint["failed_job_reservation_head"] == profile["failed_job_recovery_from"]
            and checkpoint["failed_activation_reservation_head"] == profile["failed_activation_recovery_from"]
            and checkpoint["failed_item_iam_reservation_head"] == profile["failed_item_iam_recovery_from"]
            and checkpoint["failed_item_enable_reservation_head"] == profile["failed_item_enable_recovery_from"]
            and checkpoint["slot_one_checkpoint"]["reservation_head"] == profile["failed_slot_one_from"],
            "installed recovery source disagrees with the private checkpoint")
    retained = profile.get("retained_activation")
    private_retained = checkpoint.get("retained_activation")
    require((retained is None and private_retained is None) or (retained is not None and isinstance(private_retained, dict)
            and all(private_retained.get(key) == value for key, value in retained.items())),
            "installed retained-proof pin disagrees with the private activation checkpoint")
    require(retained is None or mode not in MODES, "the completed proof is immutable and this release admits activation only")
    context = dict(verified_repo=metadata.get("full_name"), verified_repo_id=metadata.get("id"),
                   head=head, dirty=dirty, effective_class=class_name, blobs=actual)
    if mode in REPLACEMENT_MODES:
        run_replacement(repo, manifest, profile, main, sources, execute, context)
        if not execute:
            print("DesignFlow #39 passed the exact scoped phase preflight. No reservation consumed.")
        return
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
    receipt = verify_candidate(
        manifest, profile, main=main["object"].get("sha"), mark=mark, original_mark=original,
        failed_job_mark=prior_recovery, run_allowed=execute, **context,
    )
    if operation in ("verify", "execute"):
        prefix = mode.removesuffix(operation)
        launch(sources, receipt, mode=prefix + "verify")
    if operation == "verify":
        print("DesignFlow #39 production gate passed for the exact reviewed executor. No reservation consumed.")
        return
    if operation == "execute":
        reserve(repo, head, main, reference)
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

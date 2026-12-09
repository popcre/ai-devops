#!/usr/bin/env python3
"""Supplemental, read-only proofs for exact Linux sandbox source releases.

This module cannot approve, deploy, or publish a receipt. Backend deliberately
does not enter this supplemental path; its existing admission remains unchanged.
"""
import argparse
from fnmatch import fnmatchcase
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile

NEW_REPOSITORIES = {
    "popcre/designflow-tracking", "popcre/designflow-frontend",
    "popcre/designflow-item-master",
}
FRONTEND = "popcre/designflow-frontend"
DATA_SYNCING = "popcre/designflow-data-syncing"
BACKEND = "popcre/designflow-backend"
BFF = "popcre/designflow-bff"
ITEM_MASTER = "popcre/designflow-item-master"
ITEM_HTS_MODEL = "models/db/itemHeader.js"
ITEM_HTS_TEST = "tests/unit/item-detail-hts-source.test.js"
ITEM_HTS_CA = "700723581420dd1ac98fd7e9ac529f0ef210eadcaf87fc868a3ad7d114c2f3b7"
ITEM_HTS_SANDBOX_IDENTITY = "ad2cc0d93ea95aad78a45de1c858273b3b1e3e1c0e1d7859ead0a98d718b8c78"
# #691 authorizes only these reviewed model and regression-test bytes. Git
# commit IDs may change when the two published parents need to be refreshed.
ITEM_HTS_DELTA = {
    ITEM_HTS_MODEL: ("680e526b0cddc03220a5381a09214686ecbd7de1",
                     "25835a296ee475bea67af3d9b4c08dd57b908945"),
    ITEM_HTS_TEST: (None, "902348f923d5398bd8cba925b958f9aa0eef04b8"),
}
# Sandbox commit a699b791 published the same field with two explanatory comments.
ITEM_HTS_PUBLISHED_MODEL = "05a8bcbcdd9371a4ac5b25362801547798d0796d"
ITEM_HTS_SCHEMA_ASSERTION = b"""    expect(statement).toContain('FROM "plm"."itemHeader" AS "itemHeader"');\n"""
TRACKING = "popcre/designflow-tracking"
REFRESH_TARGETS = {
    FRONTEND: ("pop-dflow-frontend", "popcre-albert-frontend-sandbox", "popcre-frontend-dev"),
    DATA_SYNCING: ("pop-dflow-data-syncing", "popcre-albert-sync-sandbox", "popcre-sync-dev"),
    BACKEND: ("pop-dflow-backend", "popcre-albert-core-sandbox", "popcre-core-dev"),
    BFF: ("pop-dflow-bff", "popcre-albert-bff-sandbox", "popcre-bff-dev"),
    ITEM_MASTER: ("pop-dflow-item-master", "popcre-albert-item-sandbox", "popcre-item-dev"),
    TRACKING: ("pop-dflow-tracking", "popcre-albert-tracking-sandbox", "popcre-tracking-dev"),
}
REFRESH_BRANCHES = ("sandbox-albert", "develop")
MIRROR_TRIGGER_IGNORE = ["shared-db/**"]
UNIT_TEST_STEPS = {
    BACKEND: ("node:24-bookworm", 'test "$(yarn --version)" = "1.22.22" && yarn install --cache-folder .yarn-cache --production=false --frozen-lockfile --non-interactive && npm test'),
    BFF: ("node:24-alpine", "yarn install --frozen-lockfile --cache-folder .yarn-cache --production=false && npm test"),
    ITEM_MASTER: ("node:24-alpine", 'test "$(yarn --version)" = "1.22.22" && yarn install --frozen-lockfile --non-interactive --cache-folder .yarn-cache --production=false && npm test'),
    DATA_SYNCING: ("node:24-alpine", 'test "$(npm --version)" = "11.19.1" && npm ci --include=dev && npm test'),
}
MANIFEST = ".ai-devops/application-release-target.json"
GIT = "/usr/bin/git"
GH = "/usr/bin/gh"
SHA = re.compile(r"[0-9a-f]{40}\Z")
UNSAFE = {
    "GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_INDEX_FILE",
    "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_NAMESPACE",
    "GIT_CEILING_DIRECTORIES", "GIT_DISCOVERY_ACROSS_FILESYSTEM", "GIT_CONFIG",
    "GIT_CONFIG_SYSTEM", "GIT_CONFIG_GLOBAL", "GIT_CONFIG_NOSYSTEM",
    "GIT_CONFIG_COUNT", "GIT_CONFIG_PARAMETERS", "GIT_REPLACE_REF_BASE",
    "GIT_GRAFT_FILE",
    "GIT_SHALLOW_FILE", "GIT_EXEC_PATH", "LD_PRELOAD", "LD_LIBRARY_PATH", "LD_AUDIT",
}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def unique(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, "duplicate JSON key")
        result[key] = value
    return result


def parse(raw):
    require(len(raw) <= 262144, "oversized proof input")
    def constant(_):
        raise ValueError("nonstandard JSON constant")
    return json.loads(raw, object_pairs_hook=unique, parse_constant=constant)


def digest(raw):
    return hashlib.sha256(raw).hexdigest()


def public_binary(path):
    actual = Path(path).resolve(strict=True)
    require(str(actual).startswith("/usr/") or str(actual).startswith("/lib/"),
            "untrusted executable origin")
    require(actual.is_file() and os.access(actual, os.X_OK), "executable unavailable")
    for entry in (actual, *actual.parents):
        info = entry.stat()
        require(info.st_uid == 0 and not info.st_mode & 0o022,
                "executable origin is writable or not root-owned")
    return str(actual)


def confined_environment(env):
    require(sys.platform.startswith("linux"), "new source-release targets require qualified Linux")
    for key, value in env.items():
        require(not value or not (key in UNSAFE or key.startswith("GIT_CONFIG_KEY_")
                                 or key.startswith("GIT_CONFIG_VALUE_")),
                "Git context environment override refused")
    require(not env.get("AI_GH_REAL_GH"), "caller-selected GitHub executable refused")
    require(shutil.which("git", path=env.get("PATH")) is not None,
            "Git executable unavailable")
    require(Path(shutil.which("git", path=env.get("PATH"))).resolve() == Path(GIT).resolve(),
            "PATH-selected Git executable refused")
    public_binary(GIT)
    return dict(env)


def discriminator(root):
    """No Git discovery. Not an authorization: final target/source binding is mandatory."""
    try:
        path = Path(root) / MANIFEST
        require(not path.parent.is_symlink() and path.is_file() and not path.is_symlink()
                and path.stat().st_size <= 262144, "manifest unavailable")
        value = parse(path.read_bytes())
        repo = value.get("repository") if type(value) is dict else None
        return repo if repo in NEW_REPOSITORIES else ""
    except (OSError, ValueError, TypeError):
        return ""


def run(argv, root, env, timeout_seconds=30, max_stdout=262144, stdin=None):
    completed = subprocess.run(argv, cwd=root, env=env, capture_output=True, timeout=timeout_seconds,
                               check=False, input=stdin)
    require(completed.returncode == 0, "read-only source-release proof command failed")
    require(len(completed.stdout) <= max_stdout, "oversized proof response")
    return completed.stdout


def git(root, env, *args):
    return run([GIT, "-C", str(root), *args], root, env).decode().strip()


def origin_forms(repo):
    return {f"https://github.com/{repo}{suffix}" for suffix in ("", ".git")} | {
        f"git@github.com:{repo}{suffix}" for suffix in ("", ".git")
    } | {f"ssh://git@github.com/{repo}{suffix}" for suffix in ("", ".git")}


def local_context(root, repo, base, env, promote=False):
    require(repo in NEW_REPOSITORIES, "supplemental target refused")
    require(SHA.fullmatch(base), "recorded base unavailable")
    root = Path(root).resolve(strict=True)
    require(Path.cwd().resolve() == root, "source root differs from selected context")
    require(Path(git(root, env, "rev-parse", "--show-toplevel")).resolve() == root,
            "Git source root differs")
    common = Path(git(root, env, "rev-parse", "--path-format=absolute", "--git-common-dir"))
    common = common.resolve(strict=True)
    require(git(root, env, "rev-parse", "--is-shallow-repository") == "false",
            "shallow history refused")
    require(not git(root, env, "replace", "-l"), "replacement ancestry refused")
    graft = common / "info/grafts"
    require(not graft.exists() or graft.stat().st_size == 0, "grafted ancestry refused")
    raw_origin = git(root, env, "config", "--get-all", "remote.origin.url")
    effective_origin = git(root, env, "remote", "get-url", "origin")
    require(raw_origin in origin_forms(repo) and effective_origin in origin_forms(repo),
            "canonical origin required")
    branch = git(root, env, "symbolic-ref", "--short", "HEAD")
    # A promote/* branch is accepted only with the model-only develop lane, which
    # separately proves it is one commit on develop whose tree is the exact
    # sandbox-albert head minus lane-forbidden deletions (tools/model_only_release.py).
    require(branch == "sandbox-albert" or (promote and re.fullmatch(r"promote/[a-z0-9][a-z0-9._-]{0,80}", branch)),
            "actual sandbox source branch required")
    head = git(root, env, "rev-parse", "HEAD")
    develop = git(root, env, "rev-parse", "refs/remotes/origin/develop")
    require(SHA.fullmatch(head) and SHA.fullmatch(develop), "source ref unavailable")
    require(git(root, env, "merge-base", "--all", "HEAD", "refs/remotes/origin/develop") == base,
            "recorded base differs from unique honest merge-base")
    git(root, env, "merge-base", "--is-ancestor", "refs/remotes/origin/develop", "HEAD")
    # Config bytes are hashed only; no values are returned or logged.
    config = run([GIT, "-C", str(root), "config", "--null", "--list", "--show-origin"], root, env)
    return {"repository": repo, "root": str(root), "common": str(common), "head": head,
            "develop": develop, "base": base, "config_sha256": digest(config)}


def installed_helper(root, env):
    """Use the genuine installed helper/closure, not a source checkout or PATH shim."""
    launcher = Path("/usr/local/bin/ai-gh")
    require(launcher.is_symlink(), "installed managed GitHub helper unavailable")
    helper = launcher.resolve(strict=True)
    toolkit = helper.parent.parent
    require(helper == toolkit / "bin/ai-gh", "installed helper path invalid")
    receipt = Path("/etc/ai-devops/install-manifest.tsv")
    require(receipt.is_file() and not receipt.is_symlink(), "installed toolkit receipt unavailable")
    rows = [line.split("\t") for line in receipt.read_text().splitlines()]
    sources = [row[2] for row in rows if len(row) == 4 and row[:2] == ["meta", "source_sha"]]
    require(len(sources) == 1 and SHA.fullmatch(sources[0]), "installed source receipt invalid")
    source = sources[0]
    def pinned_git(*args):
        # A fixed commit SHA still follows refs/replace unless explicitly
        # disabled. Read receipt-pinned objects, never substituted tree bytes.
        return run([GIT, "--no-replace-objects", "-C", str(toolkit), *args], root, env)
    require(pinned_git("rev-parse", "HEAD").decode().strip() == source, "installed source moved")
    identity = [row for row in rows if len(row) == 4 and row[:2] == ["symlink", str(launcher)]]
    require(len(identity) == 1 and identity[0][2] == str(helper)
            and identity[0][3] == digest(helper.read_bytes()), "installed helper receipt differs")
    closure = {}
    paths = pinned_git("ls-tree", "-r", "--name-only", source, "--",
                       "bin/ai-gh", "tools/github-requests").decode().splitlines()
    require("bin/ai-gh" in paths and "tools/github-requests/telemetry.sh" in paths
            and "tools/github-requests/pr-status-context" in paths, "helper closure incomplete")
    for relative in paths:
        # These are Windows-only custody/fixture programs, unreachable from
        # the qualified Linux helper. Their checkout legitimately uses CRLF.
        # Backend Windows admission never enters this Linux proof.
        if relative.endswith(".ps1"):
            continue
        path = toolkit / relative
        require(path.is_file() and not path.is_symlink(), "helper closure file unavailable")
        raw = path.read_bytes()
        expected = pinned_git("show", f"{source}:{relative}")
        require(raw == expected, "installed helper closure differs")
        closure[relative] = digest(raw)
    public_binary(GH)
    return helper, {"source": source, "closure": closure,
                    "gh_sha256": digest(Path(GH).read_bytes())}


def remote_ref(root, repo, helper, env, branch="develop"):
    require(branch in REFRESH_BRANCHES, "unexpected exact-ref target")
    child = {key: value for key, value in env.items()
             if key not in {"BASH_ENV", "ENV", "SHELLOPTS", "BASHOPTS", "LD_PRELOAD",
                            "LD_LIBRARY_PATH", "LD_AUDIT", "PYTHONPATH", "PYTHONHOME"}
             and not key.startswith("BASH_FUNC_")}
    child["PATH"] = "/usr/bin:/bin"
    child["AI_GH_REAL_GH"] = GH  # only the provenance-verified native path, never caller input
    public_binary("/usr/bin/python3")
    child["PYTHON_RUNNER"] = "/usr/bin/python3"
    public_binary("/bin/bash")
    # Give this genuine shared-gate read a finite ten-minute queue allowance;
    # this is not a guarantee about queue duration. Local commands stay short.
    raw = run(["/bin/bash", "--noprofile", "--norc", str(helper),
               "api", "--hostname", "github.com", "--method", "GET",
               f"repos/{repo}/git/ref/heads/{branch}"], root, child, timeout_seconds=600)
    value = parse(raw)
    require(type(value) is dict and set(value) <= {"ref", "node_id", "url", "object"}
            and {"ref", "object"} <= set(value), "malformed exact-ref response")
    require("node_id" not in value or type(value["node_id"]) is str,
            "malformed ref identity")
    obj = value["object"]
    require(value["ref"] == f"refs/heads/{branch}" and type(obj) is dict
            and set(obj) <= {"type", "sha", "url"} and {"type", "sha"} <= set(obj)
            and obj["type"] == "commit" and type(obj["sha"]) is str
            and SHA.fullmatch(obj["sha"]), "exact branch commit proof unavailable")
    if "url" in value:
        require(value["url"] == f"https://api.github.com/repos/{repo}/git/refs/heads/{branch}",
                "foreign ref response refused")
    if "url" in obj:
        require(obj["url"] == f"https://api.github.com/repos/{repo}/git/commits/{obj['sha']}",
                "foreign commit response refused")
    return obj["sha"]


def refresh_context(root, repo, base, env, item_hts=False):
    require(repo in REFRESH_TARGETS and SHA.fullmatch(base), "refresh target or base refused")
    root = Path(root).resolve(strict=True)
    require(Path.cwd().resolve() == root
            and Path(git(root, env, "rev-parse", "--show-toplevel")).resolve() == root,
            "refresh source root differs from selected context")
    common = Path(git(root, env, "rev-parse", "--path-format=absolute", "--git-common-dir"))
    common = common.resolve(strict=True)
    require(git(root, env, "rev-parse", "--is-shallow-repository") == "false"
            and not git(root, env, "replace", "-l"), "incomplete or replaced history refused")
    graft = common / "info/grafts"
    require(not graft.exists() or graft.stat().st_size == 0, "grafted ancestry refused")
    raw_origin = git(root, env, "config", "--get-all", "remote.origin.url")
    require(raw_origin in origin_forms(repo)
            and git(root, env, "remote", "get-url", "origin") in origin_forms(repo)
            and git(root, env, "remote", "get-url", "--push", "--all", "origin") in origin_forms(repo),
            "canonical fetch and push origin required")
    require(not git(root, env, "-c", "core.fsmonitor=false", "--no-optional-locks",
                    "status", "--porcelain=v1", "--untracked-files=all"),
            "published refresh worktree must be clean")
    flags = run([GIT, "-C", str(root), "ls-files", "-v", "-z"], root, env, max_stdout=8 * 1024 * 1024)
    require(not any(path[:1] == b"S" or path[:1].islower() for path in flags.split(b"\0")),
            "hidden working-copy differences refused")
    branch = git(root, env, "rev-parse", "--abbrev-ref", "HEAD")
    worktree = Path(git(root, env, "rev-parse", "--absolute-git-dir")).resolve(strict=True)
    require(worktree != common and branch in {"HEAD", "sandbox-albert"},
            "refresh must use an isolated sandbox-albert or detached worktree")
    sandbox = git(root, env, "rev-parse", "refs/remotes/origin/sandbox-albert")
    develop = git(root, env, "rev-parse", "refs/remotes/origin/develop")
    head = git(root, env, "rev-parse", "HEAD")
    require(sandbox == base and head != sandbox and all(map(SHA.fullmatch, (sandbox, develop, head))),
            "refresh base or source ref is unavailable, differs, or has no update")
    source_head = head
    if item_hts:
        require(repo == ITEM_MASTER, "HTS sandbox release is Item Master only")
        parents = git(root, env, "show", "-s", "--format=%P", head).split()
        require(len(parents) == 1, "HTS source must be one change after the published sync")
        source_head, = parents
        verify_item_hts_delta(root, source_head, head, env)
    if source_head == sandbox and item_hts:
        git(root, env, "merge-base", "--is-ancestor", develop, sandbox)
    elif source_head == develop:
        git(root, env, "merge-base", "--is-ancestor", sandbox, develop)
    else:
        parents = git(root, env, "show", "-s", "--format=%P", source_head).split()
        require(parents == [sandbox, develop], "refresh must merge only the two published heads")
    if repo == DATA_SYNCING:
        require(git(root, env, "rev-parse", f"{head}^{{tree}}") == git(root, env, "rev-parse", f"{develop}^{{tree}}"),
                "refresh tree differs from the exact published develop tree")
        paths = {"changed_paths": data_syncing_refresh_paths(root, sandbox, develop, env)}
    else:
        # Preserve sandbox-only application files and take the published mirror
        # byte for byte. A merge cannot author its own change in either half.
        handoffs = ":(glob)HANDOFF.d/*.md"
        git(root, env, "diff", "--ignore-submodules=none", "--quiet", sandbox, source_head, "--", ".", ":(exclude)shared-db",
            ":(exclude,glob)HANDOFF.d/*.md")
        git(root, env, "diff", "--ignore-submodules=none", "--quiet", develop, source_head, "--", "shared-db")
        # Handoff notes may only arrive as exact published develop files.
        # NUL-separated names and literal pathspecs: a note named like a glob
        # (HANDOFF.d/a[1].md) must be checked as itself, not as a pattern.
        notes = [os.fsdecode(n) for n in run([GIT, "-C", str(root), "diff", "--no-renames", "--name-only", "-z",
                                              sandbox, source_head, "--", handoffs], root, env).split(b"\0") if n]
        if notes:
            git(root, env, "--literal-pathspecs", "diff", "--quiet", develop, source_head, "--", *notes)
            listing = [e for e in run([GIT, "--literal-pathspecs", "-C", str(root), "ls-tree", "-z", source_head,
                                       "--", *notes], root, env).decode().split("\0") if e]
            require(len(listing) == len(notes) and all(e.startswith("100644 blob ") for e in listing),
                    "published handoff notes must be regular files")
        require(item_hts or git(root, env, "diff", "--name-only", sandbox, source_head, "--", "shared-db").strip(),
                "published mirror did not change")
        if not item_hts:
            merge_base = git(root, env, "merge-base", "--all", sandbox, develop)
            require(SHA.fullmatch(merge_base), "unique published merge base unavailable")
            changed = run([GIT, "-C", str(root), "diff", "--name-only", "-z", "--no-renames",
                           "--ignore-submodules=none", merge_base, develop, "--",
                           ".", ":(exclude)shared-db"], root, env)
            if changed:
                paths = [os.fsdecode(path) for path in changed.rstrip(b"\0").split(b"\0")]
                dropped = run([GIT, "--literal-pathspecs", "-C", str(root), "diff", "--name-only", "-z",
                               "--no-renames", "--ignore-submodules=none", develop, source_head,
                               "--", *paths], root, env)
                require(not dropped, "refresh would discard published develop changes outside the mirror")
        paths = {}
    config = run([GIT, "-C", str(root), "config", "--null", "--list", "--show-origin"], root, env)
    return {"repository": repo, "head": head, "sandbox-albert": sandbox, "develop": develop,
            "config_sha256": digest(config), **paths}


def verify_item_hts_delta(root, base, head, env):
    paths = git(root, env, "diff", "--ignore-submodules=none", "--no-renames", "--name-only",
                base, head).splitlines()
    expected = ITEM_HTS_DELTA
    if paths == [ITEM_HTS_TEST]:
        model_entry = git(root, env, "ls-tree", base, "--", ITEM_HTS_MODEL)
        verified_models = (ITEM_HTS_DELTA[ITEM_HTS_MODEL][1], ITEM_HTS_PUBLISHED_MODEL)
        require(any(model_entry == f"100644 blob {blob}\t{ITEM_HTS_MODEL}" for blob in verified_models),
                "the published HTS model does not match an authorized source")
        expected = {ITEM_HTS_TEST: ITEM_HTS_DELTA[ITEM_HTS_TEST]}
        published_test = ITEM_HTS_DELTA[ITEM_HTS_TEST][1]
        if git(root, env, "ls-tree", base, "--", ITEM_HTS_TEST) == f"100644 blob {published_test}\t{ITEM_HTS_TEST}":
            # Allow the already published test to become schema-independent.
            # Derive the permitted blob from its exact original bytes.
            test = run([GIT, "-C", str(root), "show", f"{base}:{ITEM_HTS_TEST}"], root, env)
            require(test.count(ITEM_HTS_SCHEMA_ASSERTION) == 1, "expected HTS schema assertion is unavailable")
            corrected = test.replace(ITEM_HTS_SCHEMA_ASSERTION, b"", 1)
            corrected_blob = run([GIT, "-C", str(root), "hash-object", "--stdin"], root, env,
                                 stdin=corrected).decode().strip()
            expected = {ITEM_HTS_TEST: (published_test, corrected_blob)}
    require(sorted(paths) == sorted(expected), "unexpected HTS release paths")
    for path, (old_blob, new_blob) in expected.items():
        old_entry = f"100644 blob {old_blob}\t{path}" if old_blob else ""
        new_entry = f"100644 blob {new_blob}\t{path}"
        require(git(root, env, "ls-tree", base, "--", path) == old_entry
                and git(root, env, "ls-tree", head, "--", path) == new_entry,
                "HTS model or companion test differs from the authorized source")


def policy_path_regex(glob):
    wildcards = {"**/": "(?:.*/)?", "**": ".*", "*": "[^/]*", "?": "[^/]"}
    return re.compile("".join(wildcards.get(token, re.escape(token))
                              for token in re.findall(r"\*\*/|\*\*|\*|\?|.", glob)))


def data_syncing_refresh_paths(root, sandbox, develop, env):
    policy = parse((Path(__file__).resolve().parents[1] / "config/task-gates.json").read_bytes())
    ranks = {name: entry["rank"] for name, entry in policy["change_classes"].items()}
    rules = list(policy["default"]["paths"])
    for rule in policy["rules"]:
        if fnmatchcase(DATA_SYNCING, rule["match"]):
            rules.extend(rule.get("paths", []))
    # These release inputs remain protected even when the general classifier
    # treats them as ordinary source.
    rules.extend({"glob": glob, "class": "deployment"} for glob in (
        ".github/workflows/**", ".github/actions/**", ".ai-devops/**",
        "**/Dockerfile.*", "**/*.Dockerfile", "**/*.dockerignore",
        "**/docker-compose*.yaml", "**/compose*.yml", "**/compose*.yaml",
        "**/cloudbuild*.yml", "**/.dockerignore", "**/package.json", "**/package-lock.json",
        "scripts/validate-db-deploy-contract.js",
    ))
    compiled = [(policy_path_regex(rule["glob"]), rule["class"]) for rule in rules]
    raw = run([GIT, "-C", str(root), "diff", "--raw", "-z", "--no-renames",
               "--ignore-submodules=none", sandbox, develop], root, env)
    fields = raw.rstrip(b"\0").split(b"\0") if raw else []
    require(len(fields) % 2 == 0, "malformed refresh path inventory")
    for header, path in zip(fields[::2], fields[1::2]):
        old_mode, new_mode, *_ = header[1:].split()
        require(header.startswith(b":") and {old_mode, new_mode} <= {b"000000", b"100644", b"100755"}
                and re.fullmatch(rb"[a-zA-Z0-9_./~+@=,\-]+", path),
                "unclassifiable refresh path or file type")
        name = path.decode("ascii")
        cls = max((cls for pattern, cls in compiled if pattern.fullmatch(name)),
                  key=ranks.__getitem__, default=policy["default"]["fallback_class"])
        require(not name.startswith("supabase/") and (
                cls in {"code", "prose"}
                or (cls == "shared-db" and name.startswith("shared-db/"))
                or (cls == "reviewer-safety" and re.fullmatch(r"HANDOFF\.d/[^/]+\.md", name))),
                f"protected Data Syncing refresh path: {name}")
    # Even an exact develop tree must not overwrite sandbox-only work.
    merge_base = git(root, env, "merge-base", "--all", sandbox, develop)
    require(SHA.fullmatch(merge_base), "unique published merge base unavailable")
    if merge_base != sandbox:
        changed = run([GIT, "-C", str(root), "diff", "--name-only", "-z", "--no-renames",
                       merge_base, sandbox], root, env)
        if changed:
            paths = [os.fsdecode(path) for path in changed.rstrip(b"\0").split(b"\0")]
            git(root, env, "--literal-pathspecs", "diff", "--quiet", sandbox, develop, "--", *paths)
    return len(fields) // 2


def cloud_refresh_proof(root, repo, source_head, env, item_hts=False):
    import grp
    import pwd  # The maintained exact GitHub ref verifier is Linux-only.

    project, region, connection = "lithe-breaker-323913", "us-east4", "popcre"
    source_repo, sandbox_service, develop_service = REFRESH_TARGETS[repo]
    cloud_repo = f"projects/{project}/locations/{region}/connections/{connection}/repositories/{source_repo}"
    github = f"https://github.com/{repo}.git"
    gcloud = public_binary("/usr/bin/gcloud")
    account = pwd.getpwuid(os.getuid())
    home = Path(account.pw_dir).resolve(strict=True)
    # Use the account's standard SDK profile and system trust. No caller
    # process environment can select a proxy, endpoint, CA or SDK executable.
    child = {"HOME": str(home), "PATH": "/usr/bin:/bin"}
    for directory in (home / ".config", home / ".config/gcloud"):
        metadata = directory.lstat()
        require(stat.S_ISDIR(metadata.st_mode) and metadata.st_uid == os.getuid() and not metadata.st_mode & 0o002,
                "standard Cloud SDK configuration path is not under account custody")
        if metadata.st_mode & 0o020:
            members = set(grp.getgrgid(metadata.st_gid).gr_mem)
            members.update(user.pw_name for user in pwd.getpwall() if user.pw_gid == metadata.st_gid)
            require(members == {account.pw_name}, "Cloud SDK configuration is writable by another account")

    def cloud(*args):
        return parse(run([gcloud, "--quiet", *args, f"--project={project}", f"--region={region}"],
                         root, child))

    settings = parse(run([gcloud, "--quiet", "config", "list",
                          "--format=json(api_endpoint_overrides,core.custom_ca_certs_file,proxy)"], root, child))
    require(not settings, "alternate Cloud Build endpoint, proxy or certificate authority refused")
    linked_repo = cloud("builds", "repositories", "describe", source_repo, f"--connection={connection}",
                        "--format=json(name,remoteUri)")
    require(linked_repo == {"name": cloud_repo, "remoteUri": github}, "Cloud Build source repository differs")
    db_secret_fields = "".join(f",substitutions._DB_{part}_SECRET,substitutions._DB_{part}_SECRET_VERSION"
                               for part in ("HOST", "PORT", "NAME", "USER", "PASSWORD")) if item_hts else ""
    triggers = cloud("builds", "triggers", "list",
                     "--format=json(id,name,disabled,filename,filter,ignoredFiles,includedFiles,repositoryEventConfig,"
                     "substitutions._SERVICE_NAME,substitutions._APP_ENV,substitutions._REGION,"
                     "substitutions._DB_PROVIDER,substitutions._DB_NETWORK_PATH,substitutions._DB_SCHEMA,"
                     f"substitutions._DB_EXPECTED_PORT,substitutions._DB_SSL{db_secret_fields})")

    def trigger_id(branch, service, allowed_ignored_files, extra=None):
        substitutions = {"_SERVICE_NAME": service, "_APP_ENV": branch, "_REGION": region, **(extra or {})}
        matches = [entry["id"] for entry in triggers if not entry.get("disabled")
                   and entry.get("name") == service and entry.get("filename") == "cloudbuild.yaml"
                   and not entry.get("filter") and not entry.get("includedFiles")
                   and entry.get("ignoredFiles", []) in allowed_ignored_files
                   and entry.get("repositoryEventConfig") == {"repository": cloud_repo,
                       "repositoryType": "GITHUB", "push": {"branch": f"^{branch}$"}}
                   and all(entry.get("substitutions", {}).get(key) == value for key, value in substitutions.items())]
        require(len(matches) == 1 and re.fullmatch(r"[a-f0-9-]{36}", matches[0]),
                "exact enabled Cloud Build target is unavailable")
        return matches[0]

    database_apps = {BACKEND, ITEM_MASTER, TRACKING, DATA_SYNCING}
    sandbox_db = None
    if repo in database_apps:
        sandbox_db = {"_DB_PROVIDER": "supabase", "_DB_NETWORK_PATH": "public-pooler",
                      "_DB_SCHEMA": "dflow", "_DB_EXPECTED_PORT": "6543", "_DB_SSL": "true"}
    sandbox_filters = (MIRROR_TRIGGER_IGNORE,) if item_hts else ([], MIRROR_TRIGGER_IGNORE)
    sandbox_trigger = trigger_id("sandbox-albert", sandbox_service, sandbox_filters, sandbox_db)
    if item_hts:
        trigger = next(entry for entry in triggers if entry.get("id") == sandbox_trigger)

        def secret(name, version):
            return run([gcloud, "--quiet", "secrets", "versions", "access", version,
                        f"--secret={name}", f"--project={project}"], root, child).decode().strip()

        return {"sandbox_trigger": sandbox_trigger,
                "hts_column": verify_item_hts_column(root, home, trigger["substitutions"], secret, env)}
    use_develop = repo == DATA_SYNCING
    tested_trigger = sandbox_trigger
    if repo in {FRONTEND, DATA_SYNCING}:
        develop_trigger = trigger_id("develop", develop_service, (MIRROR_TRIGGER_IGNORE,))
        if use_develop:
            tested_trigger = develop_trigger
    if repo == FRONTEND:
        docker_ignore = git(root, env, "show", f"{source_head}:.dockerignore").splitlines()
        require(docker_ignore.count("shared-db") == 1 and not any(line.lstrip().startswith("!") for line in docker_ignore),
                "frontend build does not exclude the mirrored tree")
    if repo in {FRONTEND, TRACKING}:
        dockerfile = git(root, env, "show", f"{source_head}:Dockerfile").splitlines()
        require("RUN yarn test" in dockerfile, "Docker build lacks its pinned unit tests")
        if repo == FRONTEND:
            require("RUN yarn build:${NODE_ENV}" in dockerfile, "frontend build lacks its pinned application build")
    builds = cloud("builds", "list", "--limit=10", f"--filter=buildTriggerId={tested_trigger} AND status=SUCCESS",
                   "--format=json(id,status,buildTriggerId,sourceProvenance.resolvedGitSource,substitutions.COMMIT_SHA)")
    tested_paths = ["."] if use_develop else [".", ":(exclude)shared-db"]
    for entry in builds:
        source = entry.get("sourceProvenance", {}).get("resolvedGitSource", {})
        revision = source.get("revision", "")
        build_id = entry.get("id", "")
        if not (entry.get("status") == "SUCCESS" and entry.get("buildTriggerId") == tested_trigger
                and source.get("url") == github and SHA.fullmatch(revision)
                and entry.get("substitutions", {}).get("COMMIT_SHA") == revision
                and re.fullmatch(r"[a-f0-9-]{36}", build_id)):
            continue
        try:
            git(root, env, "merge-base", "--is-ancestor", revision, source_head)
            git(root, env, "diff", "--ignore-submodules=none", "--quiet", revision, source_head,
                "--", *tested_paths)
        except ValueError:
            continue
        build = cloud("builds", "describe", build_id, "--format=json(id,status,buildTriggerId,steps)")
        require(build.get("id") == build_id and build.get("status") == "SUCCESS"
                and build.get("buildTriggerId") == tested_trigger
                and any(step.get("id") == ("Build" if repo == FRONTEND else "Build the image")
                        and step.get("status") == "SUCCESS"
                        and step.get("name") == "gcr.io/cloud-builders/docker"
                        and {"build", "."} <= set(step.get("args", [])) for step in build.get("steps", [])),
                "successful application test-and-build step unavailable")
        steps = {step.get("id"): step for step in build.get("steps", [])}
        if repo in database_apps:
            contract = steps.get("Validate database deployment contract", {})
            require(contract.get("status") == "SUCCESS" and contract.get("name") == "node:24-alpine"
                    and contract.get("entrypoint") == "node"
                    and contract.get("args") == ["scripts/validate-db-deploy-contract.js"],
                    "database contract or unit test step unavailable")
        if repo in UNIT_TEST_STEPS:
            unit = steps.get("Run unit tests", {})
            image, command = UNIT_TEST_STEPS[repo]
            unit_commands = [command]
            if repo == DATA_SYNCING:
                unit_commands.append("npm install --global npm@11.19.1 && " + command)
            require(unit.get("status") == "SUCCESS" and unit.get("name") == image and unit.get("entrypoint") == "sh"
                    and unit.get("args") in [["-c", allowed] for allowed in unit_commands],
                    "database contract or unit test step unavailable")
        branch = "develop" if use_develop else "sandbox"
        return {"sandbox_trigger": sandbox_trigger, f"tested_{branch}_build": build_id,
                f"tested_{branch}_source": revision}
    scope = "including the shared-db mirror" if use_develop else "outside the shared-db mirror"
    raise ValueError(f"no successful Cloud Build with the exact application files {scope}")


def item_hts_ca(root, env):
    # Reuse Item Master's release-verified Supabase trust anchor. Parse its
    # committed literal as data and check the independently recorded fingerprint.
    source = git(root, env, "show", "HEAD:config/certificates/supabase-root-2021.js")
    match = re.search(r'^module\.exports = ("[^"]+");$', source, re.MULTILINE)
    require(match, "Item Master Supabase CA literal unavailable")
    certificate = json.loads(match[1]).encode()
    require(digest(certificate) == ITEM_HTS_CA, "Item Master Supabase CA fingerprint differs")
    return certificate


def verify_item_hts_column(root, home, substitutions, secret, git_env):
    import grp
    import pwd

    names = {key: f"DB_{key}_SANDBOX" for key in ("HOST", "PORT", "NAME", "USER", "PASSWORD")}
    versions = {key: substitutions.get(f"_DB_{key}_SECRET_VERSION") for key in names}
    require(all(substitutions.get(f"_DB_{key}_SECRET") == name
                and isinstance(versions[key], str) and re.fullmatch(r"latest|[1-9][0-9]*", versions[key])
                for key, name in names.items()), "Item Master build does not use the exact sandbox secrets")
    certificate = item_hts_ca(root, git_env)
    values = {key: secret(names[key], versions[key]) for key in names if key != "PASSWORD"}
    require(values["PORT"] == "6543"
            and re.fullmatch(r"[a-z0-9-]+\.pooler\.supabase\.(?:com|co)", values["HOST"])
            and all(values.values()), "Item Master credentials are not for a Supabase pooler")
    identity = digest(json.dumps(values, sort_keys=True).encode())
    require(identity == ITEM_HTS_SANDBOX_IDENTITY, "Item Master sandbox database identity differs")
    password = secret(names["PASSWORD"], versions["PASSWORD"])
    require(password and "\n" not in password and "\r" not in password, "Item Master sandbox password unavailable")
    psql = Path("/usr/bin/psql")
    if psql.exists():
        psql = public_binary(psql)
    else:
        # Some qualified Linux desktops use the user-space client. Resolve
        # only the account's standard helper, never a PATH-selected client.
        psql = home / ".local/bin/psql"
        for entry in (psql, psql.parent, psql.parent.parent):
            info = entry.lstat()
            require(info.st_uid == os.getuid() and not info.st_mode & 0o002
                    and not entry.is_symlink(), "sandbox PostgreSQL client outside account custody")
            if info.st_mode & 0o020:
                members = set(grp.getgrgid(info.st_gid).gr_mem)
                members.update(user.pw_name for user in pwd.getpwall() if user.pw_gid == info.st_gid)
                require(members == {pwd.getpwuid(os.getuid()).pw_name},
                        "sandbox PostgreSQL client is writable by another account")
        require(psql.is_file() and os.access(psql, os.X_OK), "sandbox PostgreSQL client unavailable")
    env = {"HOME": str(home), "PATH": "/usr/bin:/bin",
           **{f"PG{key}": value for key, value in values.items() if key != "NAME"},
           "PGDATABASE": values["NAME"], "PGSSLMODE": "verify-full", "PGCONNECT_TIMEOUT": "10",
           "PGAPPNAME": "ai-task-gates-item-691"}
    sql = (
        "BEGIN READ ONLY;\n"
        "SELECT current_setting('transaction_read_only');\n"
        "SELECT pg_catalog.format_type(a.atttypid,a.atttypmod), a.attnotnull "
        "FROM pg_catalog.pg_attribute a "
        "JOIN pg_catalog.pg_class c ON c.oid = a.attrelid "
        "JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace "
        "WHERE n.nspname = 'plm' AND c.relname = 'itemHeader' AND c.relkind IN ('r','p') "
        "AND a.attname = 'hts_auto_source' AND a.attnum > 0 AND NOT a.attisdropped;\n"
        "ROLLBACK;\n"
    )
    with tempfile.NamedTemporaryFile() as ca, tempfile.NamedTemporaryFile() as passfile:
        ca.write(certificate)
        ca.flush()
        passfile.write(("*:*:*:*:" + password.replace("\\", "\\\\").replace(":", "\\:") + "\n").encode())
        passfile.flush()
        env["PGSSLROOTCERT"] = ca.name
        env["PGPASSFILE"] = passfile.name
        results = run([str(psql), "-X", "-q", "-A", "-t", "-w", "-v", "ON_ERROR_STOP=1", "-f", "-"],
                      root, env, stdin=sql.encode())
    require(results.splitlines() == [b"on", b"text|f"], "expected nullable text column unavailable")
    return {"column": "plm.itemHeader.hts_auto_source", "type": "text", "nullable": True,
            "transaction_read_only": True, "database_identity_sha256": identity}


def prove_refresh(root, repo, base, env, item_hts=False):
    env = confined_environment(env)
    before = refresh_context(root, repo, base, env, item_hts)
    helper, closure = installed_helper(root, env)
    for branch in REFRESH_BRANCHES:
        require(remote_ref(root, repo, helper, env, branch) == before[branch],
                "local refresh parent differs from fresh canonical remote")
    tested_source = before["develop"] if repo == DATA_SYNCING else before["sandbox-albert"]
    cloud = cloud_refresh_proof(root, repo, tested_source, env, item_hts)
    after = refresh_context(root, repo, base, env, item_hts)
    _, closure_after = installed_helper(root, env)
    require(before == after and closure == closure_after, "refresh source or helper moved during proof")
    for branch in reversed(REFRESH_BRANCHES):
        require(remote_ref(root, repo, helper, env, branch) == after[branch],
                "canonical remote refresh parent moved during proof")
    return {**before, **cloud}


def prove(root, repo, base, env, promote=False):
    env = confined_environment(env)
    before = local_context(root, repo, base, env, promote)
    helper, closure = installed_helper(root, env)
    require(remote_ref(root, repo, helper, env) == before["develop"],
            "local develop differs from fresh canonical remote")
    after = local_context(root, repo, base, env, promote)
    _, closure_after = installed_helper(root, env)
    require(before == after and closure == closure_after, "source or helper moved during proof")
    return {**after, "helper": closure}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=("preflight", "prove", "refresh-preflight", "prove-refresh",
                                         "prove-item-hts"))
    parser.add_argument("root")
    parser.add_argument("repository", nargs="?")
    parser.add_argument("base", nargs="?")
    parser.add_argument("--promote-branch", action="store_true")
    args = parser.parse_args()
    try:
        if args.mode == "preflight":
            repo = discriminator(args.root)
            if repo:
                confined_environment(os.environ)
            print(repo)
        elif args.mode == "refresh-preflight":
            confined_environment(os.environ)
        elif args.mode in {"prove-refresh", "prove-item-hts"}:
            print(json.dumps(prove_refresh(args.root, args.repository, args.base, os.environ,
                                           item_hts=args.mode == "prove-item-hts"), sort_keys=True))
        else:
            print(json.dumps(prove(args.root, args.repository, args.base, os.environ, args.promote_branch), sort_keys=True))
        return 0
    except (OSError, ValueError, TypeError, KeyError, subprocess.SubprocessError):
        # Never echo remote output, environment/configuration or credentials.
        print("application source release: supplemental read-only proof refused", file=sys.stderr)
        return 3


if __name__ == "__main__":
    sys.exit(main())

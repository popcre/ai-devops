"""Build a single subject view from pinned blobs, never a copied checkout."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import stat
import subprocess

APPS = {"crm": "popcrm", "mg": "designflow-item-master",
        "dam": "popdam", "oracle": "oracle"}
REPOS = {"popcrm": "u2giants/popcrm-web", "popdam": "u2giants/popdam3",
         "oracle": "u2giants/theoracle", "shared-db": "popcre/shared-db",
         "ai-devops": "popcre/ai-devops",
         "designflow-item-master": "popcre/designflow-item-master",
         "designflow-backend": "popcre/designflow-backend"}
TOP = {"AGENTS.md", "CLAUDE.md", "GEMINI.md", "docs/INDEX.md", "README.md"}
GLOBAL = {"codex": ("AGENTS-global-codex.md", "AGENTS.md", ".agents"),
          "claude": ("CLAUDE-global.md", "CLAUDE.md", ".claude"),
          "agy": ("AGENTS-global-antigravity.md", "GEMINI.md", ".agents")}


def git(repo, *args):
    return subprocess.check_output(["git", "-C", str(repo), *args], timeout=60)


def blobs(repo, name, revision):
    remote = git(repo, "remote", "get-url", "origin").decode().strip()
    if remote.removesuffix(".git") not in (
            "https://github.com/" + REPOS[name], "git@github.com:" + REPOS[name]):
        raise ValueError("wrong origin")
    if not re.fullmatch("[0-9a-f]{40}", revision):
        raise ValueError("full commit required")
    tree = git(repo, "ls-tree", "-rz", revision)
    for entry in tree.split(b"\0"):
        if not entry:
            continue
        meta, path = entry.split(b"\t", 1)
        mode, kind, oid = meta.split()
        if kind == b"blob" and mode in (b"100644", b"100755"):
            yield path.decode(), oid.decode()


def write(root, relative, data):
    if any(part in ("", ".", "..", ".git") or ":" in part or "\\" in part
           for part in relative.split("/")):
        raise ValueError("unsafe snapshot path")
    path = root / relative
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("xb") as out:
        out.write(data)


def stage_case(root, app, case):
    for path in sorted(case.rglob("*")):
        info = path.lstat()
        if stat.S_ISDIR(info.st_mode) and not path.is_symlink():
            continue
        if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
            raise ValueError("linked or special input")
        if path == case / "prompt.txt":
            continue
        rel = path.relative_to(case).as_posix()
        if (path.suffix not in (".txt", ".csv", ".xlsx", ".md", ".json")
                or path.name in TOP or any(x.startswith(".") for x in rel.split("/"))):
            raise ValueError("unexpected case material")
        write(root, app + "/" + rel, path.read_bytes())


def digest(root):
    files = {p.relative_to(root).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
             for p in root.rglob("*") if p.is_file()}
    return hashlib.sha256(json.dumps(files, sort_keys=True).encode()).hexdigest()


def build(root, repos, versions, workflow, client, case):
    root.mkdir(mode=0o700)
    app = APPS[workflow]
    template, guide, skill_dir = GLOBAL[client]
    names = [app, "shared-db", "ai-devops"]
    if workflow == "mg":
        names.append("designflow-backend")
    for name in names:
        repo = (repos / "dflow_plm" if name.startswith("designflow-") else repos) / name
        for path, oid in blobs(repo, name, versions[name]):
            if name == "ai-devops":
                if path == "templates/system/" + template:
                    target = guide
                elif re.fullmatch(r"skills/shared/[\w-]+/SKILL.md", path):
                    target = f"{app}/{skill_dir}/skills/" + path.removeprefix("skills/shared/")
                else:
                    continue
            elif name == "shared-db":
                if not re.fullmatch(r"docs/business-rules/[\w-]+\.md", path):
                    continue
                target = name + "/" + path
            elif path in TOP:
                target = name + "/" + path
            else:
                continue
            write(root, target, git(repo, "cat-file", "blob", oid))
    for required in (guide, app + "/AGENTS.md", "shared-db/docs/business-rules/application-map.md",
                     f"{app}/{skill_dir}/skills/pop-business-rules/SKILL.md"):
        if not (root / required).is_file():
            raise ValueError("missing startup material " + required)
    stage_case(root, app, case)
    return digest(root)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    for arg in ("root", "repos", "versions", "case"):
        parser.add_argument("--" + arg, required=True, type=Path)
    parser.add_argument("--workflow", required=True, choices=APPS)
    parser.add_argument("--client", required=True, choices=GLOBAL)
    args = parser.parse_args()
    print(build(args.root, args.repos, json.loads(args.versions.read_text()),
                args.workflow, args.client, args.case))

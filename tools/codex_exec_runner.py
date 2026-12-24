#!/usr/bin/env python3
"""ai-codex-exec: reusable Codex CLI autonomous executor wrapper.

Manages isolated git worktrees, optional disposable local PostgreSQL clusters,
default gpt-6.2-sol + low|medium reasoning effort (plus high|xhigh|max for
Luna/Terra models; Astra models blocked for helper/execution work), real-time
JSONL progress streaming, auth/401 detection, report persistence, and safe cleanup.
"""
import argparse
import glob
import importlib.machinery
import importlib.util
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import signal
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import time

HERE = os.path.dirname(os.path.realpath(__file__))
ROOT = os.path.dirname(HERE)
BIN_DIR = os.path.join(ROOT, "bin")

_ars_loader = importlib.machinery.SourceFileLoader(
    "ai_review_simple", os.path.join(BIN_DIR, "ai-review-simple")
)
_ars_spec = importlib.util.spec_from_loader("ai_review_simple", _ars_loader)
ars = importlib.util.module_from_spec(_ars_spec)
_ars_loader.exec_module(ars)

DEFAULT_MODEL = os.environ.get("AI_CODEX_EXEC_MODEL") or "gpt-6.2-sol"
DEFAULT_EFFORT = os.environ.get("AI_CODEX_EXEC_EFFORT") or "medium"
ALLOWED_EFFORTS = ("low", "medium")
LUNA_TERRA_ALLOWED_EFFORTS = ("low", "medium", "high", "xhigh", "max")
LUNA_TERRA_MODEL_RE = re.compile(r"(?:^|[-_])(luna|terra)(?:$|[-_])", re.IGNORECASE)
ASTRA_MODEL_RE = re.compile(r"(?:^|[-_])astra(?:$|[-_])", re.IGNORECASE)
ALLOWED_SANDBOXES = ("read-only", "workspace-write", "danger-full-access")
STATE_ROOT = os.environ.get("AI_CODEX_EXEC_HOME") or os.path.expanduser(
    "~/.local/state/ai-devops/codex-exec"
)
IDENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
AUTH_WARNING_RE = re.compile(r"(401\s+Unauthorized|token_expired|failed to refresh available models)", re.I)
WINDOWS_JUNCTION_FRAGMENT = os.path.join("AppData", "Local", "Programs", "OpenAI", "Codex", "bin").lower()
PACKAGE_DIR_NAMES = ("node_modules",)
PACKAGE_LINK_MAX_DEPTH = 3
PACKAGE_CACHE_ENV_SUBDIRS = (
    ("npm_config_cache", "npm"),
    ("PIP_CACHE_DIR", "pip"),
    ("UV_CACHE_DIR", "uv"),
    ("YARN_CACHE_FOLDER", "yarn"),
    ("PNPM_STORE_DIR", "pnpm"),
    ("COREPACK_HOME", "corepack"),
)


def utf8_streams():
    for stream in (sys.stdout, sys.stderr):
        reconfigure = getattr(stream, "reconfigure", None)
        if reconfigure:
            reconfigure(encoding="utf-8", errors="replace")


def die(msg, code=1):
    print(f"ai-codex-exec: {msg}", file=sys.stderr, flush=True)
    sys.exit(code)


def validate_model(model):
    """Refuse Astra models for helper and execution work (reserved for reviews)."""
    if ASTRA_MODEL_RE.search((model or "").strip()):
        die(
            f"model {model!r} is blocked for helper/execution work (Astra is reserved for reviews only).",
            2,
        )
    return model


def allowed_efforts_for_model(model):
    """Return supported reasoning efforts for a Codex model slug."""
    if LUNA_TERRA_MODEL_RE.search((model or "").strip()):
        return LUNA_TERRA_ALLOWED_EFFORTS
    return ALLOWED_EFFORTS


def validate_effort(effort, model=DEFAULT_MODEL):
    allowed = allowed_efforts_for_model(model)
    if effort not in allowed:
        die(
            f"invalid reasoning effort {effort!r} for model {model!r}; only {', '.join(allowed)} are allowed.",
            2,
        )
    return effort


def validate_ident(value, kind):
    if not IDENT_RE.match(value):
        die(f"invalid {kind} identifier {value!r}; must match {IDENT_RE.pattern}.", 2)
    return value


def resolve_codex_bin():
    override = os.environ.get("AI_CODEX_EXEC_BIN")
    if override:
        if os.path.isfile(override):
            return override
        return None
    found = ars.resolve_codex()
    if found:
        return found
    if os.name == "nt":
        candidate = os.path.expanduser("~/.codex/packages/standalone/current/bin/codex.exe")
        if os.path.isfile(candidate):
            return candidate
    return None


def is_windows_junction_codex(path):
    return os.name == "nt" and bool(path) and WINDOWS_JUNCTION_FRAGMENT in os.path.normpath(path).lower()


def find_pg_tools():
    tools = ("initdb", "pg_ctl", "psql", "pg_isready")

    def resolve_in_dir(directory):
        found = {}
        exts = (".exe", ".cmd", ".bat", "") if os.name == "nt" else ("",)
        for name in tools:
            for ext in exts:
                p = os.path.join(directory, name + ext)
                if os.path.isfile(p):
                    found[name] = p
                    break
        return found if len(found) == len(tools) else None

    pg_dir = os.environ.get("AI_CODEX_EXEC_PG_BIN")
    if pg_dir:
        return resolve_in_dir(pg_dir)

    resolved = {}
    for name in tools:
        path = shutil.which(name)
        if path:
            resolved[name] = path

    if len(resolved) == len(tools):
        return resolved

    candidates = []
    if os.name == "nt":
        candidates.append(os.path.expanduser("~/scoop/apps/postgresql/current/bin"))
        candidates.extend(sorted(glob.glob(r"C:\Program Files\PostgreSQL\*\bin"), reverse=True))
    else:
        candidates.extend(sorted(glob.glob("/usr/lib/postgresql/*/bin"), reverse=True))

    for d in candidates:
        cand = resolve_in_dir(d)
        if cand:
            return cand
    return None


def pick_free_port():
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def slugify(text, default="task", max_len=28):
    cleaned = re.sub(r"[^a-z0-9]+", "-", (text or "").lower()).strip("-")
    return (cleaned[:max_len].strip("-") or default)


def make_run_id(name=None):
    stamp = time.strftime("%Y%m%dT%H%M%SZ", time.gmtime())
    slug = slugify(name or "codex")
    return f"{stamp}-{os.getpid()}-{slug}"


def run_git(repo, *args, check=True):
    return subprocess.run(
        ["git", "-C", repo, *args],
        check=check,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        stdin=subprocess.DEVNULL,
    )


def kill_process_tree(proc):
    try:
        if os.name == "nt":
            subprocess.run(
                ["taskkill", "/PID", str(proc.pid), "/T", "/F"],
                capture_output=True,
                stdin=subprocess.DEVNULL,
            )
        elif hasattr(os, "killpg"):
            os.killpg(proc.pid, signal.SIGKILL)
        else:
            proc.kill()
    except OSError:
        pass
    try:
        proc.wait(timeout=10)
    except Exception:
        pass


class DisposablePostgres:
    """Isolated temporary PostgreSQL cluster destroyed automatically on exit."""

    def __init__(self, pg_tools, run_dir, dbs, extensions, keep=False):
        self.tools = pg_tools
        self.run_dir = run_dir
        self.dbs = dbs
        self.extensions = extensions
        self.keep = keep
        self.port = pick_free_port()
        # Keep PGDATA path reasonably short on Windows to avoid MAX_PATH issues.
        short_root = tempfile.gettempdir()
        self.pgdata = tempfile.mkdtemp(prefix="codex-pg-", dir=short_root)
        self.pglog = os.path.join(run_dir, "postgres.log")
        self.pgsock = os.path.join(self.pgdata, "sock")
        self.started = False

    def __enter__(self):
        env = dict(os.environ)
        env.pop("PGHOST", None)
        env.pop("PGPORT", None)
        env.pop("PGUSER", None)
        env.pop("PGPASSWORD", None)
        env.pop("PGDATABASE", None)

        res = subprocess.run(
            [
                self.tools["initdb"],
                "-D", self.pgdata,
                "-U", "postgres",
                "--auth=trust",
                "--encoding=UTF8",
                "--no-locale",
            ],
            env=env,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
        if res.returncode != 0:
            raise RuntimeError(f"initdb failed ({res.returncode}): {(res.stderr or res.stdout)[:500]}")

        pg_opts = (
            f"-h 127.0.0.1 -p {self.port} -F "
            f"-c fsync=off -c synchronous_commit=off -c full_page_writes=off"
        )
        if os.name != "nt":
            os.makedirs(self.pgsock, exist_ok=True)
            pg_opts = f"-k {self.pgsock} " + pg_opts

        # Redirect all stdio to DEVNULL so detached postgres does not hold parent pipes open on Windows.
        start_res = subprocess.run(
            [
                self.tools["pg_ctl"],
                "-D", self.pgdata,
                "-l", self.pglog,
                "-w",
                "-t", "30",
                "-o", pg_opts,
                "start",
            ],
            env=env,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        if start_res.returncode != 0:
            log_tail = ""
            if os.path.isfile(self.pglog):
                with open(self.pglog, encoding="utf-8", errors="replace") as fh:
                    log_tail = fh.read()[-1000:]
            raise RuntimeError(f"pg_ctl start failed ({start_res.returncode}): {log_tail}")
        self.started = True

        ready = subprocess.run(
            [self.tools["pg_isready"], "-h", "127.0.0.1", "-p", str(self.port), "-U", "postgres"],
            env=env,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
        )
        if ready.returncode != 0:
            raise RuntimeError(f"pg_isready failed ({ready.returncode}): {(ready.stderr or ready.stdout)[:300]}")

        for db in self.dbs:
            if db != "postgres":
                r = subprocess.run(
                    [
                        self.tools["psql"],
                        "-h", "127.0.0.1",
                        "-p", str(self.port),
                        "-U", "postgres",
                        "-d", "postgres",
                        "-v", "ON_ERROR_STOP=1",
                        "-c", f'CREATE DATABASE "{db}";',
                    ],
                    env=env,
                    stdin=subprocess.DEVNULL,
                    capture_output=True,
                    text=True,
                    encoding="utf-8",
                    errors="replace",
                )
                if r.returncode != 0:
                    raise RuntimeError(f"CREATE DATABASE {db} failed: {(r.stderr or r.stdout)[:400]}")

            for ext in self.extensions:
                r = subprocess.run(
                    [
                        self.tools["psql"],
                        "-h", "127.0.0.1",
                        "-p", str(self.port),
                        "-U", "postgres",
                        "-d", db,
                        "-v", "ON_ERROR_STOP=1",
                        "-c", f'CREATE EXTENSION IF NOT EXISTS "{ext}";',
                    ],
                    env=env,
                    stdin=subprocess.DEVNULL,
                    capture_output=True,
                    text=True,
                    encoding="utf-8",
                    errors="replace",
                )
                if r.returncode != 0:
                    raise RuntimeError(
                        f"CREATE EXTENSION {ext} in {db} failed: {(r.stderr or r.stdout)[:400]}"
                    )

        primary = self.dbs[0]
        url = f"postgresql://postgres@127.0.0.1:{self.port}/{primary}"
        return {
            "port": self.port,
            "primary_db": primary,
            "dbs": list(self.dbs),
            "url": url,
            "pgdata": self.pgdata,
        }

    def __exit__(self, *_exc):
        if self.keep:
            return False
        if self.started and os.path.isdir(self.pgdata):
            subprocess.run(
                [self.tools["pg_ctl"], "-D", self.pgdata, "-m", "immediate", "-w", "-t", "15", "stop"],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        shutil.rmtree(self.pgdata, ignore_errors=True)
        return False


def format_elapsed(start_monotonic):
    sec = int(max(0, time.monotonic() - start_monotonic))
    return f"+{sec // 60:02d}:{sec % 60:02d}"


def emit_live(msg, quiet=False):
    if not quiet:
        print(msg, file=sys.stderr, flush=True)


def summarize_event(ev, elapsed):
    kind = ev.get("type")
    if kind == "thread.started":
        return f"[{elapsed}] thread started ({ev.get('thread_id') or '?'})"
    if kind in ("error", "turn.failed"):
        msg = ev.get("message") or (ev.get("error") or {}).get("message") or str(ev)
        return f"[{elapsed}] ERROR: {ars.redact(str(msg))[:220]}"
    if kind == "turn.completed":
        usage = ev.get("usage") or {}
        if usage:
            return (
                f"[{elapsed}] completed "
                f"(in={usage.get('input_tokens', 0)} cached={usage.get('cached_input_tokens', 0)} "
                f"out={usage.get('output_tokens', 0)})"
            )
        return f"[{elapsed}] completed"
    if kind in ("item.started", "item.completed"):
        item = ev.get("item") or {}
        itype = item.get("type")
        if itype == "command_execution":
            cmd = (item.get("command") or "").strip().replace("\n", " ")
            if len(cmd) > 90:
                cmd = cmd[:87] + "..."
            if kind == "item.started":
                return f"[{elapsed}] run: {cmd}"
            exit_code = item.get("exit_code")
            return f"[{elapsed}] done (exit={exit_code}): {cmd}"
        if itype == "file_change" and kind == "item.completed":
            changes = item.get("changes") or []
            paths = ", ".join(str(c.get("path") or "") for c in changes[:4])
            extra = f" (+{len(changes) - 4} more)" if len(changes) > 4 else ""
            if paths:
                return f"[{elapsed}] files: {paths}{extra}"
        if itype == "mcp_tool_call" and kind == "item.completed":
            tool = item.get("tool") or item.get("server") or "mcp"
            return f"[{elapsed}] mcp: {tool}"
        if itype == "agent_message" and kind == "item.completed":
            text = (item.get("text") or "").strip()
            first = text.splitlines()[0] if text else ""
            if len(first) > 110:
                first = first[:107] + "..."
            if first:
                return f"[{elapsed}] note: {ars.redact(first)}"
    return None


def read_prompt_text(args):
    if args.prompt is not None and args.prompt_file is not None:
        die("pass either --prompt or --prompt-file, not both.", 2)
    if args.prompt is not None:
        text = args.prompt
    elif args.prompt_file is not None:
        with open(args.prompt_file, encoding="utf-8-sig") as fh:
            text = fh.read()
    elif not sys.stdin.isatty():
        reconfigure = getattr(sys.stdin, "reconfigure", None)
        if reconfigure:
            reconfigure(encoding="utf-8-sig", errors="replace")
        text = sys.stdin.read()
    else:
        text = ""
    if not text.strip():
        die("prompt is empty: provide --prompt-file, --prompt, or stdin.", 2)
    return text


def detect_default_base(repo_top):
    probe = run_git(repo_top, "rev-parse", "--verify", "--quiet", "origin/main", check=False)
    if probe.returncode == 0:
        return "origin/main"
    return "HEAD"


def load_meta(run_dir):
    path = os.path.join(run_dir, "meta.json")
    try:
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return None


def save_meta(run_dir, meta):
    os.makedirs(run_dir, exist_ok=True)
    tmp = os.path.join(run_dir, "meta.json.tmp")
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(meta, fh, indent=2)
    os.replace(tmp, os.path.join(run_dir, "meta.json"))


def is_reparse_point(info):
    return bool(getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT)


def package_link_identity(path):
    info = os.lstat(path)
    if stat.S_ISLNK(info.st_mode) or getattr(info, "st_reparse_tag", 0) == getattr(stat, "IO_REPARSE_TAG_MOUNT_POINT", -1):
        return [info.st_dev, info.st_ino, info.st_ctime_ns, os.readlink(path)]
    return None


def package_path(workdir, rel):
    parts = rel.split("/")
    if any(part in ("", ".", "..") or "\\" in part or ":" in part for part in parts):
        return None
    parent = workdir
    for part in ["", *parts[:-1]]:
        parent = os.path.join(parent, part) if part else parent
        info = os.lstat(parent)
        if not stat.S_ISDIR(info.st_mode) or is_reparse_point(info):
            return None
    return os.path.join(parent, parts[-1])


def create_dir_link(src, dst):
    if os.name == "nt":
        import _winapi

        _winapi.CreateJunction(src, dst)
    else:
        os.symlink(src, dst, target_is_directory=True)


def remove_dir_link(path):
    if os.name == "nt" and not os.path.islink(path):
        os.rmdir(path)
    else:
        try:
            os.unlink(path)
        except (PermissionError, IsADirectoryError):
            os.rmdir(path)


def copy_packages(src, dst):
    root = Path(src)

    def inside_package(path):
        target = Path(path)
        return target == root or root in target.parents

    def validate_links(directory, names):
        for name in names:
            path = os.path.join(directory, name)
            info = os.lstat(path)
            if stat.S_ISLNK(info.st_mode):
                target = os.readlink(path)
                lexical_target = os.path.abspath(os.path.join(directory, target))
                if (os.path.splitdrive(target)[0] or target.startswith(("/", "\\"))
                        or not inside_package(lexical_target)
                        or not inside_package(os.path.realpath(path))):
                    raise OSError(f"non-portable package link: {path}")
            elif is_reparse_point(info):
                raise OSError(f"non-portable package reparse point: {path}")
        return []

    shutil.copytree(src, dst, symlinks=True, ignore=validate_links)


def link_repo_packages(repo_top, workdir, cache_dir, max_depth=PACKAGE_LINK_MAX_DEPTH, quiet=False):
    linked = {}
    for dirpath, dirnames, _filenames in os.walk(workdir, topdown=True, followlinks=False):
        rel_dir = os.path.relpath(dirpath, workdir)
        if rel_dir == ".":
            rel_dir = ""
        depth = 0 if not rel_dir else rel_dir.count(os.sep) + 1
        dirnames[:] = sorted(
            name for name in dirnames
            if name != ".git" and name not in PACKAGE_DIR_NAMES and not name.startswith(".")
            and not is_reparse_point(os.lstat(os.path.join(dirpath, name)))
        )
        if depth >= max_depth:
            dirnames[:] = []
        for pkg_name in PACKAGE_DIR_NAMES:
            dst = os.path.join(dirpath, pkg_name)
            if os.path.lexists(dst):
                continue
            src = os.path.join(repo_top, rel_dir, pkg_name) if rel_dir else os.path.join(repo_top, pkg_name)
            if not os.path.isdir(src):
                continue
            rel_pkg = (f"{rel_dir}/{pkg_name}" if rel_dir else pkg_name).replace("\\", "/")
            snapshot = os.path.join(cache_dir, rel_dir, pkg_name)
            try:
                info = os.lstat(src)
                if not stat.S_ISDIR(info.st_mode) or is_reparse_point(info):
                    continue
                os.makedirs(os.path.dirname(snapshot), exist_ok=True)
                copy_packages(os.path.realpath(src), snapshot)
                create_dir_link(snapshot, dst)
                linked[rel_pkg] = package_link_identity(dst)
            except OSError as exc:
                shutil.rmtree(snapshot, ignore_errors=True)
                emit_live(f"[codex-exec] warning: could not reuse {rel_pkg}: {exc}", quiet)
                continue
    return linked


def inspect_package_links(workdir, linked_packages, force=False):
    owned = {}
    changed = []
    for rel in linked_packages or ():
        try:
            path = package_path(workdir, rel)
            if path is None:
                changed.append(rel)
                continue
            identity = package_link_identity(path)
        except FileNotFoundError:
            continue
        expected = linked_packages.get(rel) if isinstance(linked_packages, dict) else None
        if identity is not None and identity == expected:
            owned[rel] = path
        elif not force or identity is not None or is_reparse_point(os.lstat(path)):
            changed.append(rel)
    return owned, changed


def git_porcelain_lines(wt_dir, linked_packages=None):
    status = run_git(wt_dir, "status", "--porcelain", check=False)
    if status.returncode != 0:
        return status.returncode, []
    active_links, changed_links = inspect_package_links(wt_dir, linked_packages)
    kept = []
    for line in status.stdout.splitlines():
        if line.startswith("?? "):
            normalized = line[3:].strip().strip('"').replace("\\", "/").rstrip("/")
            if normalized in active_links:
                continue
        kept.append(line)
    kept.extend(f"?? {rel}" for rel in changed_links if f"?? {rel}" not in kept)
    return 0, kept


class DisposablePackageCache:
    def __init__(self):
        self.root = None

    def __enter__(self):
        if os.name == "nt":
            # Avoid tempfile.mkdtemp() on Windows: Python 3.13+ applies a non-inheriting
            # 0o700 ACL that strips CodexSandboxUsers from %TEMP%, causing EPERM in sandbox.
            base = tempfile.gettempdir()
            for _ in range(32):
                candidate = os.path.join(base, f"codex-pkg-cache-{os.getpid()}-{secrets.token_hex(4)}")
                try:
                    os.mkdir(candidate)
                    self.root = candidate
                    break
                except FileExistsError:
                    continue
            if self.root is None:
                raise RuntimeError("unable to allocate temporary package cache directory")
        else:
            self.root = tempfile.mkdtemp(prefix="codex-pkg-cache-")
        for _env_var, subdir in PACKAGE_CACHE_ENV_SUBDIRS:
            os.makedirs(os.path.join(self.root, subdir), exist_ok=True)
        return {env_var: os.path.join(self.root, subdir) for env_var, subdir in PACKAGE_CACHE_ENV_SUBDIRS}

    def __exit__(self, _exc_type, _exc_value, _traceback):
        if self.root is not None:
            shutil.rmtree(self.root, ignore_errors=True)
        return False


def remove_worktree(repo_top, wt_dir, branch=None, force=False, linked_packages=None):
    if not os.path.isdir(wt_dir):
        run_git(repo_top, "worktree", "prune", check=False)
        return True, "already absent"

    if not force:
        status_code, status_lines = git_porcelain_lines(wt_dir, linked_packages)
        if status_code != 0 or status_lines:
            return False, "worktree has uncommitted changes (use --force to override)"

    owned, changed = inspect_package_links(wt_dir, linked_packages, force=force)
    if changed:
        return False, f"cannot verify package links for cleanup: {', '.join(changed)}"
    for path in owned.values():
        remove_dir_link(path)
    args = ["worktree", "remove"]
    if force:
        args.append("--force")
    args.append(wt_dir)
    rm = run_git(repo_top, *args, check=False)
    if rm.returncode != 0:
        return False, (rm.stderr or rm.stdout).strip()[:300]

    run_git(repo_top, "worktree", "prune", check=False)
    if branch:
        del_flag = "-D" if force else "-d"
        run_git(repo_top, "branch", del_flag, branch, check=False)
    return True, "removed"


def worktree_is_clean_and_unchanged(wt_dir, base_sha, linked_packages=None):
    if not os.path.isdir(wt_dir):
        return False
    status_code, status_lines = git_porcelain_lines(wt_dir, linked_packages)
    if status_code != 0 or status_lines:
        return False
    head = run_git(wt_dir, "rev-parse", "HEAD", check=False)
    if head.returncode != 0 or head.stdout.strip() != base_sha:
        return False
    return True


def count_changed_files(workdir, base_sha=None, linked_packages=None):
    _status_code, status_lines = git_porcelain_lines(workdir, linked_packages)
    dirty = {ln[3:].strip() for ln in status_lines if ln.strip()}
    committed = set()
    if base_sha:
        df = run_git(workdir, "diff", "--name-only", base_sha, "HEAD", check=False)
        if df.returncode == 0:
            committed = {ln.strip() for ln in df.stdout.splitlines() if ln.strip()}
    return len(dirty | committed)


def run_codex_process(
    codex_bin,
    workdir,
    prompt,
    model,
    effort,
    sandbox,
    full_access,
    ephemeral,
    report_path,
    events_path,
    stderr_path,
    timeout,
    extra_env=None,
    skip_git_check=False,
    quiet=False,
    network=False,
    keep_extra_ca_certs=False,
):
    cmd = [
        codex_bin,
        "exec",
        "--json",
        "-m", model,
        "-c", f'model_reasoning_effort="{effort}"',
        "-C", workdir,
        "-o", report_path,
    ]
    if skip_git_check:
        cmd.append("--skip-git-repo-check")
    if full_access:
        cmd.append("--dangerously-bypass-approvals-and-sandbox")
    else:
        cmd += ["-s", sandbox, "-c", 'approval_policy="never"']
        if network and sandbox == "workspace-write":
            cmd += ["-c", "sandbox_workspace_write.network_access=true"]
    if ephemeral:
        cmd.append("--ephemeral")
    cmd.append("-")

    env = dict(os.environ)
    env["PYTHONUNBUFFERED"] = "1"
    # The report goes to the agent that asked, whose own reply the completion hook checks.
    env["AI_DEVOPS_ANSWER_FOR_AGENT"] = secrets.token_hex(16)
    if network and not keep_extra_ca_certs:
        env.pop("NODE_EXTRA_CA_CERTS", None)
    if extra_env:
        env.update(extra_env)

    popen_kwargs = dict(
        cwd=workdir,
        env=env,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        encoding="utf-8",
        errors="replace",
        bufsize=1,
    )
    if hasattr(os, "killpg"):
        popen_kwargs["start_new_session"] = True

    started = time.monotonic()
    proc = subprocess.Popen(cmd, **popen_kwargs)

    timed_out = threading.Event()

    def on_timeout():
        timed_out.set()
        emit_live(f"[{format_elapsed(started)}] TIMEOUT after {timeout}s; terminating Codex...", quiet)
        kill_process_tree(proc)

    timer = threading.Timer(timeout, on_timeout)
    timer.daemon = True
    timer.start()

    stderr_lines = []
    auth_warning = False

    def drain_stderr():
        nonlocal auth_warning
        with open(stderr_path, "w", encoding="utf-8") as sfh:
            for line in proc.stderr:
                sfh.write(line)
                stripped = line.rstrip("\r\n")
                stderr_lines.append(stripped)
                if AUTH_WARNING_RE.search(stripped):
                    auth_warning = True
                if stripped and (
                    AUTH_WARNING_RE.search(stripped)
                    or "error" in stripped.lower()
                    or "warn" in stripped.lower()
                ):
                    emit_live(
                        f"[{format_elapsed(started)}] stderr: {ars.redact(stripped)[:220]}",
                        quiet,
                    )

    stderr_thread = threading.Thread(target=drain_stderr, daemon=True)
    stderr_thread.start()

    def write_stdin():
        try:
            proc.stdin.write(prompt)
            proc.stdin.flush()
        except OSError:
            pass
        finally:
            try:
                proc.stdin.close()
            except OSError:
                pass

    stdin_thread = threading.Thread(target=write_stdin, daemon=True)
    stdin_thread.start()

    thread_id = None
    messages = []
    errors = []
    completed = False

    try:
        with open(events_path, "w", encoding="utf-8") as efh:
            for raw in proc.stdout:
                efh.write(raw)
                efh.flush()
                line = raw.strip()
                if not line.startswith("{"):
                    continue
                try:
                    ev = json.loads(line)
                except ValueError:
                    continue
                if AUTH_WARNING_RE.search(line):
                    auth_warning = True
                kind = ev.get("type")
                if kind == "thread.started":
                    thread_id = thread_id or ev.get("thread_id")
                elif kind == "item.completed":
                    item = ev.get("item") or {}
                    if item.get("type") == "agent_message" and item.get("text"):
                        messages.append(item["text"])
                elif kind == "turn.completed":
                    completed = True
                elif kind in ("error", "turn.failed"):
                    msg = str(ev.get("message") or (ev.get("error") or {}).get("message") or ev)
                    errors.append(msg)
                    if AUTH_WARNING_RE.search(msg):
                        auth_warning = True
                summary = summarize_event(ev, format_elapsed(started))
                if summary:
                    emit_live(summary, quiet)
    finally:
        stdin_thread.join(timeout=5)
        stderr_thread.join(timeout=5)
        rc = proc.wait()
        timer.cancel()

    elapsed = round(time.monotonic() - started, 2)
    last_message = (messages[-1] if messages else "").strip()
    if not os.path.isfile(report_path) or os.path.getsize(report_path) == 0:
        if last_message:
            with open(report_path, "w", encoding="utf-8") as rfh:
                rfh.write(ars.redact(last_message) + "\n")

    return {
        "returncode": 124 if timed_out.is_set() else rc,
        "timed_out": timed_out.is_set(),
        "elapsed_s": elapsed,
        "thread_id": thread_id,
        "completed": completed,
        "last_message": ars.redact(last_message),
        "errors": [ars.redact(e) for e in errors],
        "auth_warning": auth_warning,
        "stderr_tail": ars.redact("\n".join(stderr_lines[-20:])),
    }


def cmd_run(args):
    validate_model(args.model)
    effort = validate_effort(args.effort, args.model)
    if args.network and not args.full_access and args.sandbox == "read-only":
        die("--network cannot be used with --sandbox read-only; use --sandbox workspace-write or --full-access.", 2)
    codex_bin = resolve_codex_bin()
    if not codex_bin:
        die("codex CLI not found.", 3)
    if is_windows_junction_codex(codex_bin):
        die(
            f"refusing Codex junction path {codex_bin!r}; use the standalone package bin instead.",
            3,
        )

    if args.worktree and args.cwd:
        die("--worktree and --cwd are mutually exclusive.", 2)

    repo_arg = os.path.abspath(args.repo)
    top_res = run_git(repo_arg, "rev-parse", "--show-toplevel", check=False)
    if top_res.returncode != 0:
        die(f"{repo_arg!r} is not inside a Git repository.", 2)
    repo_top = os.path.abspath(top_res.stdout.strip())

    prompt = read_prompt_text(args)
    run_id = make_run_id(args.name)
    run_dir = os.path.join(STATE_ROOT, run_id)
    os.makedirs(run_dir, exist_ok=True)

    report_path = os.path.abspath(args.report) if args.report else os.path.join(run_dir, "report.md")
    os.makedirs(os.path.dirname(report_path), exist_ok=True)
    events_path = os.path.join(run_dir, "events.jsonl")
    stderr_path = os.path.join(run_dir, "stderr.log")
    brief_path = os.path.join(run_dir, "brief.md")

    base_ref = args.base or detect_default_base(repo_top)
    if args.worktree and not args.no_fetch and base_ref.startswith("origin/"):
        origin_probe = run_git(repo_top, "remote", "get-url", "origin", check=False)
        if origin_probe.returncode == 0:
            remote_branch = base_ref.split("/", 1)[1]
            run_git(repo_top, "fetch", "--quiet", "origin", remote_branch, check=False)

    base_sha_res = run_git(repo_top, "rev-parse", "--verify", f"{base_ref}^{{commit}}", check=False)
    if base_sha_res.returncode != 0:
        die(f"cannot resolve base ref {base_ref!r}: {(base_sha_res.stderr or '').strip()}", 2)
    base_sha = base_sha_res.stdout.strip()

    created_worktree = False
    branch_name = None
    linked_packages = {}
    package_cache_dir = os.path.abspath(os.path.join(run_dir, "packages"))
    if args.worktree:
        repo_name = os.path.basename(repo_top)
        default_wt = os.path.join(os.path.dirname(repo_top), f"{repo_name}-codex-wt", run_id)
        workdir = os.path.abspath(args.worktree_dir or default_wt)
        branch_name = args.branch or f"codex/{slugify(args.name or 'task')}-{int(time.time())}-{os.getpid()}"
        os.makedirs(os.path.dirname(workdir), exist_ok=True)
        wt_res = run_git(repo_top, "worktree", "add", "-b", branch_name, workdir, base_sha, check=False)
        if wt_res.returncode != 0:
            die(f"git worktree add failed: {(wt_res.stderr or wt_res.stdout).strip()}", 1)
        created_worktree = True
        if not args.no_link_packages:
            linked_packages = link_repo_packages(repo_top, workdir, package_cache_dir, quiet=args.quiet)
    else:
        workdir = os.path.abspath(args.cwd) if args.cwd else repo_top
        br = run_git(workdir, "branch", "--show-current", check=False)
        branch_name = br.stdout.strip() if br.returncode == 0 else None

    pg_tools = None
    pg_dbs = []
    pg_exts = []
    if args.pg:
        pg_tools = find_pg_tools()
        if not pg_tools:
            die("PostgreSQL binaries (initdb, pg_ctl, psql, pg_isready) were not found.", 2)
        pg_dbs = [validate_ident(x.strip(), "database") for x in (args.pg_db or "test_db").split(",") if x.strip()]
        if not pg_dbs:
            pg_dbs = ["test_db"]
        if args.pg_extensions:
            pg_exts = [validate_ident(x.strip(), "extension") for x in args.pg_extensions.split(",") if x.strip()]

    effective_sandbox = "danger-full-access" if args.full_access else args.sandbox
    sandbox_network = bool(args.network and effective_sandbox == "workspace-write")
    strip_extra_ca_certs = bool(args.network and not args.keep_extra_ca_certs)
    meta = {
        "schema_version": 1,
        "run_id": run_id,
        "status": "running",
        "repo": repo_top,
        "workdir": workdir,
        "created_worktree": created_worktree,
        "worktree_removed": False,
        "branch": branch_name,
        "base_ref": base_ref,
        "base_sha": base_sha,
        "model": args.model,
        "effort": effort,
        "sandbox": effective_sandbox,
        "pg_used": bool(args.pg),
        "network": bool(args.network),
        "linked_packages": list(linked_packages),
        "package_link_identities": linked_packages,
        "strip_extra_ca_certs": strip_extra_ca_certs,
        "report": report_path,
        "events": events_path,
        "stderr_log": stderr_path,
        "created_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    }
    save_meta(run_dir, meta)

    pg_context = DisposablePostgres(pg_tools, run_dir, pg_dbs, pg_exts, keep=args.pg_keep) if args.pg else None
    pkg_cache_context = DisposablePackageCache() if sandbox_network else None
    result = None
    try:
        extra_env = {}
        full_prompt = prompt
        pg_info = None
        runtime_lines = []
        if pg_context:
            pg_info = pg_context.__enter__()
            extra_env.update(
                {
                    "DATABASE_URL": pg_info["url"],
                    "BRAIN_TEST_DATABASE_URL": pg_info["url"],
                    "TEST_DATABASE_URL": pg_info["url"],
                    "PGHOST": "127.0.0.1",
                    "PGPORT": str(pg_info["port"]),
                    "PGUSER": "postgres",
                    "PGDATABASE": pg_info["primary_db"],
                }
            )
            runtime_lines.extend(
                [
                    f"- An isolated disposable local PostgreSQL instance is already running at 127.0.0.1:{pg_info['port']}.",
                    f"- Databases ready: {', '.join(pg_info['dbs'])}"
                    + (f" (extensions: {', '.join(pg_exts)})" if pg_exts else "")
                    + ".",
                    "- `DATABASE_URL`, `BRAIN_TEST_DATABASE_URL`, `TEST_DATABASE_URL`, and `PG*` env vars are set in your shell.",
                    "- Do NOT stop or delete the database server; it will be torn down automatically after your run.",
                ]
            )

        if linked_packages:
            runtime_lines.extend(
                [
                    f"- Private copies of existing packages are linked into this worktree: {', '.join(linked_packages)}.",
                    "- For dependency changes, remove the private copy's link first and run the package manager in the worktree.",
                ]
            )
        if sandbox_network:
            ca_note = "`NODE_EXTRA_CA_CERTS` preserved" if args.keep_extra_ca_certs else "`NODE_EXTRA_CA_CERTS` unset"
            runtime_lines.append(
                f"- Outbound network access is enabled inside the workspace-write sandbox ({ca_note}; writable package-manager caches provisioned in temp storage)."
            )
        if runtime_lines:
            full_prompt = "## Runtime Environment (Managed by ai-codex-exec)\n" + "\n".join(runtime_lines) + "\n\n" + prompt

        if pkg_cache_context:
            extra_env.update(pkg_cache_context.__enter__())

        with open(brief_path, "w", encoding="utf-8") as bfh:
            bfh.write(full_prompt)

        banner = (
            f"[codex-exec] run={run_id} model={args.model} effort={effort} "
            f"sandbox={effective_sandbox} cwd={workdir}"
        )
        if branch_name:
            banner += f" branch={branch_name}"
        if pg_info:
            banner += f" pg=127.0.0.1:{pg_info['port']}/{pg_info['primary_db']}"
        if sandbox_network:
            banner += " network=on"
        if linked_packages:
            banner += f" linked_packages={len(linked_packages)}"
        emit_live(banner, args.quiet)

        result = run_codex_process(
            codex_bin=codex_bin,
            workdir=workdir,
            prompt=full_prompt,
            model=args.model,
            effort=effort,
            sandbox=args.sandbox,
            full_access=args.full_access,
            ephemeral=args.ephemeral,
            report_path=report_path,
            events_path=events_path,
            stderr_path=stderr_path,
            timeout=args.timeout,
            extra_env=extra_env,
            quiet=args.quiet,
            network=args.network,
            keep_extra_ca_certs=args.keep_extra_ca_certs,
        )
    finally:
        if pkg_cache_context:
            pkg_cache_context.__exit__(None, None, None)
        if pg_context:
            pg_context.__exit__(None, None, None)

    changed_files = count_changed_files(workdir, base_sha, linked_packages) if os.path.isdir(workdir) else 0
    worktree_removed = False
    cleanup_note = None
    if created_worktree:
        if args.cleanup_worktree:
            ok, cleanup_note = remove_worktree(repo_top, workdir, branch_name, force=True, linked_packages=linked_packages)
            worktree_removed = ok
        elif args.cleanup_if_clean and worktree_is_clean_and_unchanged(workdir, base_sha, linked_packages):
            ok, cleanup_note = remove_worktree(repo_top, workdir, branch_name, force=False, linked_packages=linked_packages)
            worktree_removed = ok
    if worktree_removed:
        shutil.rmtree(package_cache_dir, ignore_errors=True)

    ok_run = result["returncode"] == 0 and result["completed"]
    meta.update(
        {
            "status": "completed" if ok_run else "failed",
            "exit_code": result["returncode"],
            "elapsed_s": result["elapsed_s"],
            "thread_id": result["thread_id"],
            "auth_warning": result["auth_warning"],
            "changed_files": changed_files,
            "worktree_removed": worktree_removed,
            "cleanup_note": cleanup_note,
            "finished_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        }
    )
    save_meta(run_dir, meta)

    if args.json_summary:
        print(json.dumps(meta, indent=2))
    else:
        print(f"run_id={run_id}")
        print(f"status={meta['status']}")
        print(f"exit_code={meta['exit_code']}")
        print(f"elapsed_s={meta['elapsed_s']}")
        print(f"model={args.model}")
        print(f"effort={effort}")
        print(f"cwd={workdir}")
        if branch_name:
            print(f"branch={branch_name}")
        if args.network:
            print("network=true")
        if linked_packages:
            print(f"linked_packages={','.join(linked_packages)}")
        print(f"report={report_path}")
        print(f"changed_files={changed_files}")
        print(f"auth_warning={str(result['auth_warning']).lower()}")
        if created_worktree and not worktree_removed:
            print(f"cleanup=ai-codex-exec cleanup {run_id}")

    return 0 if ok_run else (result["returncode"] or 1)


def cmd_doctor(args):
    validate_model(args.model)
    effort = validate_effort(args.effort, args.model)
    ok = True

    codex_bin = resolve_codex_bin()
    print(f"codex: {codex_bin or 'MISSING'}")
    if not codex_bin:
        ok = False
    elif is_windows_junction_codex(codex_bin):
        print("codex_junction: FAIL (junction path breaks sandbox writes)")
        ok = False
    else:
        print("codex_junction: ok")

    if codex_bin:
        ver = subprocess.run(
            [codex_bin, "--version"],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            stdin=subprocess.DEVNULL,
        )
        print(f"version: {(ver.stdout or ver.stderr).strip() or 'unknown'}")
        if ver.returncode != 0:
            ok = False

        login = subprocess.run(
            [codex_bin, "login", "status"],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            stdin=subprocess.DEVNULL,
        )
        login_text = (login.stdout or login.stderr).strip()
        print(f"login: {login_text or 'unknown'}")
        if login.returncode != 0:
            ok = False

    pg_tools = find_pg_tools()
    if pg_tools:
        print(f"postgres: ready ({os.path.dirname(pg_tools['psql'])})")
    else:
        print("postgres: not found (optional unless --pg is used)")

    print(f"model: {args.model}")
    print(f"effort: {effort}")

    if ok and args.live:
        with tempfile.TemporaryDirectory(prefix="codex-exec-doctor-") as tmp:
            report = os.path.join(tmp, "report.md")
            events = os.path.join(tmp, "events.jsonl")
            stderr = os.path.join(tmp, "stderr.log")
            res = run_codex_process(
                codex_bin=codex_bin,
                workdir=tmp,
                prompt="Reply with exactly the word READY.",
                model=args.model,
                effort=effort,
                sandbox="read-only",
                full_access=False,
                ephemeral=True,
                report_path=report,
                events_path=events,
                stderr_path=stderr,
                timeout=120,
                skip_git_check=True,
                quiet=True,
            )
            ready_ok = res["returncode"] == 0 and "READY" in res["last_message"].upper()
            auth_ok = not res["auth_warning"]
            print(f"live: {res['last_message'][:80] or '(empty)'}")
            print(f"live_auth_warning: {str(res['auth_warning']).lower()}")
            ok = ok and ready_ok and auth_ok

    print("doctor: OK" if ok else "doctor: FAILED")
    return 0 if ok else 3


def cmd_list(_args):
    if not os.path.isdir(STATE_ROOT):
        return 0
    for run_id in sorted(os.listdir(STATE_ROOT)):
        meta = load_meta(os.path.join(STATE_ROOT, run_id))
        if not meta:
            continue
        wt_state = "removed" if meta.get("worktree_removed") else ("present" if os.path.isdir(meta.get("workdir", "")) else "absent")
        print(
            f"{run_id}\t{meta.get('status')}\t{meta.get('model')}/{meta.get('effort')}\t"
            f"wt={wt_state}\t{meta.get('branch') or '-'}"
        )
    return 0


def cmd_status(args):
    run_dir = os.path.join(STATE_ROOT, args.run_id)
    meta = load_meta(run_dir)
    if not meta:
        die(f"unknown run_id: {args.run_id}", 1)
    print(json.dumps(meta, indent=2))
    return 0


def cmd_cleanup(args):
    def cleanup_run(run_dir, meta):
        ok, note = remove_worktree(
            meta["repo"], meta["workdir"], meta.get("branch"), force=args.force,
            linked_packages=meta.get("package_link_identities", meta.get("linked_packages")),
        )
        if ok:
            shutil.rmtree(os.path.join(run_dir, "packages"), ignore_errors=True)
        return ok, note

    if args.all_clean:
        if not os.path.isdir(STATE_ROOT):
            return 0
        rc = 0
        for run_id in sorted(os.listdir(STATE_ROOT)):
            rdir = os.path.join(STATE_ROOT, run_id)
            meta = load_meta(rdir)
            if not meta or not meta.get("created_worktree") or meta.get("worktree_removed"):
                continue
            ok, note = cleanup_run(rdir, meta)
            if ok:
                meta["worktree_removed"] = True
                meta["cleanup_note"] = note
                save_meta(rdir, meta)
                print(f"{run_id}: {note}")
            else:
                print(f"{run_id}: skipped ({note})", file=sys.stderr)
                rc = 1
        return rc

    if not args.run_id:
        die("cleanup needs a RUN_ID or --all-clean.", 2)
    rdir = os.path.join(STATE_ROOT, args.run_id)
    meta = load_meta(rdir)
    if not meta:
        die(f"unknown run_id: {args.run_id}", 1)
    if not meta.get("created_worktree"):
        print(f"{args.run_id}: no worktree was created for this run.")
        return 0
    ok, note = cleanup_run(rdir, meta)
    if not ok:
        die(f"cleanup refused for {args.run_id}: {note}", 1)
    meta["worktree_removed"] = True
    meta["cleanup_note"] = note
    save_meta(rdir, meta)
    print(f"{args.run_id}: {note}")
    return 0


def build_parser():
    ap = argparse.ArgumentParser(
        prog="ai-codex-exec",
        description="Reusable Codex CLI autonomous executor wrapper.",
    )
    sub = ap.add_subparsers(dest="subcommand", required=True)

    p_run = sub.add_parser("run", help="Run Codex non-interactively with managed workspace/Postgres.")
    p_run.add_argument("--repo", default=".", help="Repository path (default: .)")
    p_run.add_argument("--base", help="Base commit/ref for --worktree (default: origin/main or HEAD)")
    p_run.add_argument("--worktree", action="store_true", help="Create an isolated linked Git worktree")
    p_run.add_argument("--worktree-dir", help="Explicit directory for the created worktree")
    p_run.add_argument("--branch", help="Branch name for --worktree")
    p_run.add_argument("--no-fetch", action="store_true", help="Skip fetching origin before creating worktree")
    p_run.add_argument("--cwd", help="Run directly inside an existing working directory")
    p_run.add_argument("--name", help="Short label used in run id and branch name")
    p_run.add_argument("--model", default=DEFAULT_MODEL, help=f"Codex model (default: {DEFAULT_MODEL}; Astra blocked)")
    p_run.add_argument("--effort", default=DEFAULT_EFFORT, help=f"Reasoning effort: low|medium for Sol (plus high|xhigh|max for Luna/Terra; default: {DEFAULT_EFFORT})")
    p_run.add_argument("--sandbox", default="workspace-write", choices=ALLOWED_SANDBOXES)
    p_run.add_argument("--full-access", action="store_true", help="Pass --dangerously-bypass-approvals-and-sandbox")
    p_run.add_argument("--no-link-packages", action="store_true", help="Skip reusing portable node_modules in a new --worktree")
    p_run.add_argument("--network", action="store_true", help="Enable outbound network access in workspace-write sandbox with writable temp package caches")
    p_run.add_argument("--keep-extra-ca-certs", action="store_true", help="Keep NODE_EXTRA_CA_CERTS in the Codex child environment")
    p_run.add_argument("--prompt-file", help="Path to UTF-8 brief file")
    p_run.add_argument("--prompt", help="Inline prompt text")
    p_run.add_argument("--report", help="Path for Codex -o final report")
    p_run.add_argument("--timeout", type=int, default=1800, help="Wall-clock timeout in seconds (default: 1800)")
    p_run.add_argument("--ephemeral", action="store_true", help="Pass --ephemeral to codex exec")
    p_run.add_argument("--pg", action="store_true", help="Provision an isolated disposable local PostgreSQL cluster")
    p_run.add_argument("--pg-db", default="test_db", help="Comma-separated DB name(s) to create (default: test_db)")
    p_run.add_argument("--pg-extensions", help="Comma-separated extensions to CREATE EXTENSION IF NOT EXISTS")
    p_run.add_argument("--pg-keep", action="store_true", help="Debug only: keep temporary PostgreSQL cluster after exit")
    p_run.add_argument("--cleanup-if-clean", action="store_true", help="Remove created worktree if clean and unchanged")
    p_run.add_argument("--cleanup-worktree", action="store_true", help="Always remove created worktree after run")
    p_run.add_argument("--quiet", action="store_true", help="Suppress live progress lines on stderr")
    p_run.add_argument("--json-summary", action="store_true", help="Print run summary as JSON")
    p_run.set_defaults(func=cmd_run)

    p_doc = sub.add_parser("doctor", help="Check Codex binary, auth, PostgreSQL tools, and optional live probe.")
    p_doc.add_argument("--live", action="store_true", help="Run a tiny live read-only codex exec probe")
    p_doc.add_argument("--model", default=DEFAULT_MODEL)
    p_doc.add_argument("--effort", default=DEFAULT_EFFORT)
    p_doc.set_defaults(func=cmd_doctor)

    p_list = sub.add_parser("list", help="List saved ai-codex-exec runs.")
    p_list.set_defaults(func=cmd_list)

    p_status = sub.add_parser("status", help="Show saved metadata for one run.")
    p_status.add_argument("run_id")
    p_status.set_defaults(func=cmd_status)

    p_clean = sub.add_parser("cleanup", help="Remove a created worktree safely.")
    p_clean.add_argument("run_id", nargs="?")
    p_clean.add_argument("--all-clean", action="store_true")
    p_clean.add_argument("--force", action="store_true")
    p_clean.set_defaults(func=cmd_cleanup)

    return ap


def main(argv=None):
    utf8_streams()
    parser = build_parser()
    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())

"""Run and mechanically score the normal-use acceptance matrix. Raw traces stay private.

Answer correctness is judged by the lead from the saved answers. This module only
reports what the traces and the disposable worktrees prove.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from tools.repo_knowledge import catalog

POINTERS = "Engineering source pointers from this repository's verified knowledge search."
UNMERGED = "This working tree also holds unmerged records"


def events(text):
    for line in text.splitlines():
        try:
            row = json.loads(line)
        except ValueError:
            continue
        if isinstance(row, dict):
            yield row


def codex_rollout(home, thread):
    """Codex omits hook context from its JSON stream; its own session file holds it."""
    found = list((Path(home) / "sessions").rglob(f"*{thread}*.jsonl")) if thread else []
    return found[0].read_text(encoding="utf-8", errors="replace") if len(found) == 1 else ""


def receipt(client, text, rollout=""):
    """Completed commands, the final answer and hook context. A claim in prose is never a receipt."""
    commands, answer, context, pending, thread = [], "", "", {}, None
    for row in events(text):
        if client == "codex":
            thread = row.get("thread_id", thread)
            item = row.get("item") or {}
            if row.get("type") == "item.completed" and item.get("type") == "command_execution":
                commands.append({"command": item.get("command", ""), "ok": item.get("exit_code") == 0,
                                 "output": item.get("aggregated_output", "")})
            if row.get("type") == "item.completed" and item.get("type") == "agent_message":
                answer = item.get("text", "")
        else:
            if row.get("type") == "system" and row.get("hook_event") == "UserPromptSubmit":
                context += str(row.get("output") or row.get("stdout") or "")
            content = (row.get("message") or {}).get("content") if row.get("type") in ("assistant", "user") else None
            for part in content if isinstance(content, list) else []:
                if part.get("type") == "tool_use":
                    pending[part["id"]] = json.dumps(part.get("input", {}))
                if part.get("type") == "tool_result" and part.get("tool_use_id") in pending:
                    commands.append({"command": pending.pop(part["tool_use_id"]), "ok": not part.get("is_error"),
                                     "output": json.dumps(part.get("content", ""))})
            if row.get("type") == "result":
                answer = row.get("result", "") or answer
    if client == "codex":
        for row in events(rollout):
            payload = row.get("payload") or {}
            if payload.get("role") in ("developer", "user"):
                context += "".join(str(p.get("text", "")) for p in payload.get("content") or [] if isinstance(p, dict))
    called = re.compile(r"ai-kb(?:\.cmd)?[\"']?\s+(brief|search|record|resume)\b")
    calls = [{"action": called.search(c["command"])[1], "ok": c["ok"]} for c in commands
             if called.search(c["command"]) and "--help" not in c["command"]]
    mode = re.search(r'"mode":"([a-z-]+)"', context)
    return {"answer": answer, "commands": len(commands), "calls": calls, "thread": thread,
            "startup": POINTERS in context, "unmerged_shown": UNMERGED in context,
            "mode": mode[1] if mode else None, "context": context}


def settled_added(tree):
    """New settled records that the repository's own catalog accepts."""
    project = catalog.identity(tree)[0]
    changed = catalog.git(tree, "diff", "--name-only", "HEAD", "--", "docs/*.md").split("\n")
    changed += catalog.git(tree, "ls-files", "--others", "--exclude-standard", "--", "docs/*.md").split("\n")
    old = catalog.git(tree, "grep", "-h", "-F", "<!-- kb-decision ", "HEAD", "--", "docs/*.md") if subprocess.run(
        ["git", "-C", str(tree), "grep", "-q", "-F", "<!-- kb-decision ", "HEAD", "--", "docs/*.md"]).returncode == 0 else ""
    rows, errors = [], []
    for name in filter(None, changed):
        try:
            rows += [r for r in catalog.source_records(tree, tree / name, project) if f'"id":"{r["id"]}"' not in old]
        except (ValueError, OSError) as error:
            errors.append(str(error)[:200])
    return [{"id": r["id"], "source": r["source"], "status": r["status"], "includes": r["includes"]} for r in rows], errors


def run(client, tree, prompt, out, write):
    if client == "claude":
        command = [shutil.which("claude"), "-p", prompt, "--output-format", "stream-json", "--verbose",
                   "--include-hook-events", "--model", "sonnet", "--permission-mode", "acceptEdits" if write else "default",
                   "--allowedTools", "Read,Grep,Glob,Bash,PowerShell,Skill" + (",Edit,Write" if write else "")]
    else:
        command = [shutil.which("codex"), "exec", "--json", "--sandbox", "workspace-write" if write else "read-only", prompt]
    try:
        done = subprocess.run(command, cwd=tree, stdin=subprocess.DEVNULL, capture_output=True, timeout=900)
        code, text, err = done.returncode, done.stdout, done.stderr
    except subprocess.TimeoutExpired as late:
        code, text, err = "timeout", late.stdout or b"", late.stderr or b""
    out.with_suffix(".jsonl").write_bytes(text)
    out.with_suffix(".err").write_bytes(err)
    text, rollout = text.decode("utf-8", "replace"), ""
    if client == "codex":
        rollout = codex_rollout(Path.home() / ".codex", receipt(client, text)["thread"])
    result = receipt(client, text, rollout)
    out.with_suffix(".context.txt").write_text(result.pop("context"), encoding="utf-8")
    return {"exit": code, **result}


def named(source, note):
    """True when the startup note points at this guide, by path or by its name in the full entry list."""
    path = Path(source)
    listed = f"{path.parent.as_posix()}/: "
    return source in note or any(path.stem in line for line in note.splitlines() if listed in line)


def cited(answer, sources):
    """Only a Source line counts. A file name elsewhere in the answer is not a citation."""
    lines = " ".join(line for line in answer.splitlines() if re.match(r"\W*sources?\b\W*:", line, re.I))
    return any(Path(s).stem in lines for s in sources)


def cell(case, suffix, client, root, trees, out, only):
    name = f"{case.get('id', case['repo'])}-{client}"
    tree = trees / name
    head = catalog.git(root, "ls-remote", "origin", "HEAD").split()[0]
    if not tree.exists():
        # A large repository checks out more slowly than the catalog's short git limit allows.
        subprocess.run(["git", "-C", str(root), "fetch", "--quiet", "--no-tags", "origin", head],
                       check=True, capture_output=True, timeout=600)
        subprocess.run(["git", "-C", str(root), "worktree", "add", "--quiet", "--detach", str(tree), head],
                       check=True, capture_output=True, timeout=600)
    record = {"case": case.get("id", case["repo"]), "repo": case["repo"], "client": client, "revision": catalog.git(tree, "rev-parse", "HEAD").strip()}
    prompts = {"read": case["read"], "write": case["write"] + suffix, "recover": case["recover"]}
    for step in only:
        record[step] = run(client, tree, prompts[step], out / f"{name}-{step}", step == "write")
        if step == "read":
            shown = (out / f"{name}-read.context.txt").read_text(encoding="utf-8")
            record["read"]["source_in_startup"] = any(named(s, shown) for s in case["source"])
            record["read"]["source_cited"] = cited(record["read"]["answer"], case["source"])
        if step == "write":
            record["write"]["records"], record["write"]["record_errors"] = settled_added(tree)
            record["write"]["head_unchanged"] = catalog.git(tree, "rev-parse", "HEAD").strip() == record["revision"]
    (out / f"{name}.json").write_text(json.dumps(record, indent=1, ensure_ascii=False), encoding="utf-8")
    return record


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--cases", type=Path, required=True)
    parser.add_argument("--sha256", required=True, help="fingerprint frozen before the first scored run")
    parser.add_argument("--roots", type=Path, required=True, help="JSON map of repository key to checkout")
    parser.add_argument("--trees", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--client", choices=["claude", "codex"], action="append", required=True)
    parser.add_argument("--repo", action="append")
    parser.add_argument("--step", choices=["read", "write", "recover"], action="append")
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    raw = args.cases.read_bytes()
    if hashlib.sha256(raw).hexdigest() != args.sha256:
        raise SystemExit("cases do not match the frozen fingerprint")
    frozen, roots = json.loads(raw), json.loads(args.roots.read_text(encoding="utf-8"))
    args.out.mkdir(parents=True, exist_ok=True)
    args.trees.mkdir(parents=True, exist_ok=True)
    steps = args.step or ["read", "write", "recover"]
    work = [(c, frozen["write_suffix"], client, Path(roots[c["repo"]]), args.trees, args.out, steps)
            for c in frozen["cases"] if not args.repo or c["repo"] in args.repo for client in args.client]

    def guarded(item):
        try:
            r = cell(*item)
        except Exception as error:  # one broken cell must not hide the others
            return f"{item[0].get('id', item[0]['repo'])} {item[2]} UNRUN {type(error).__name__}: {error}"
        bits = [r["case"], r["client"]]
        for step in steps:
            s = r[step]
            bits.append(f"{step}[exit={s['exit']} startup={s['startup']} mode={s['mode']} calls="
                        + ",".join(c["action"] + ("" if c["ok"] else "!") for c in s["calls"]) + "]")
        if "read" in steps:
            bits.append(f"src_startup={r['read']['source_in_startup']} src_cited={r['read']['source_cited']}")
        if "write" in steps:
            bits.append("records=" + ",".join(x["status"] for x in r["write"]["records"]))
        return " ".join(bits)

    with ThreadPoolExecutor(args.jobs) as pool:
        for line in pool.map(guarded, work):
            print(line, flush=True)


if __name__ == "__main__":
    main()

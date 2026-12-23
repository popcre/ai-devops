#!/usr/bin/env bash
# bin/ai-transcript-query against a synthetic store and pointer (plan step 8,
# popcre/ai-devops#2050, #2062). Synthetic fixtures only.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PYTHONDONTWRITEBYTECODE=1
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
store="$work/transcript-store"
export AI_TRANSCRIPT_STORE_ROOT="$store" AI_TRANSCRIPT_STORE_CACHE="$work/cache"
mkdir -p "$store/db" "$store/inbox"
q() { bash "$ROOT/bin/ai-transcript-query" --no-wait "$@"; }
fail() { printf 'FAIL: %s\n' "$1" >&2; if [ $# -gt 1 ]; then printf '%s\n' "$2" >&2; fi; exit 1; }

python3 - "$ROOT" "$store" <<'PY'
import hashlib, json, sqlite3, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1] + "/tools/transcript_store")
import build
store = Path(sys.argv[2])
def make(name, segs):
    p = store / "db" / name
    c = sqlite3.connect(p)
    c.executescript(build.SCHEMA)
    c.executemany("INSERT INTO sessions (path, machine, last_ts) VALUES (?,?,?)", [
        ("edge-dev3/a.jsonl", "edge-dev3", "2026-10-29T14:00:00Z"),
        ("old-box/b.jsonl", "old-box", "2026-10-20T14:00:00Z")])
    c.execute("INSERT INTO chunks (chunk_id, path, first_turn_key, last_turn_key) VALUES ('c1','edge-dev3/a.jsonl','t3','t9')")
    for sid, topics, repo, subj, text in segs:
        cur = c.execute("INSERT INTO segments (id, chunk_id, section_no, path, topic_slugs, subject, repo, text, created)"
                        " VALUES (?,?,?,?,?,?,?,?,?)", (sid, "c1", 0, "edge-dev3/a.jsonl", topics, subj, repo, text, "2026-10-29"))
        c.execute("INSERT INTO segments_fts(rowid, subject, text) VALUES (?,?,?)", (cur.lastrowid, subj, text))
    c.commit()
    c.execute("PRAGMA journal_mode=DELETE")
    c.close()
    return p
segs = [("seg1", "reviewer-tooling,billing", "designflow", "Reviewer hit 402", "the provider answered HTTP 402 payment required"),
        ("seg2", "ci", "ai-devops", "Merge queue", "queue ejected the PR"),
        ("seg3", "encoding", "ai-devops", "Arrow subject", "caf\u00e9 \u2192 done")]
make("store-20261028T000000Z.db", segs[:1] + [("segold", "ci", "ai-devops", "older version", "x")])
cur = make("store-20261029T000000Z.db", segs)
data = cur.read_bytes()
ptr = {"file": "db/" + cur.name, "sha256": hashlib.sha256(data).hexdigest(), "size": len(data), "built": "x", "schema": 1}
(store / "CURRENT.json").write_text(json.dumps(ptr))
ptr["size"] += 1  # names the current file with the wrong size
(store / "BAD.json").write_text(json.dumps(ptr))
PY

# search: topic + repo + since + text
out="$(q --topic reviewer-tooling --repo designflow --since 2026-10-01 --text 402)"
printf '%s\n' "$out" | grep -q '^== seg1 ' || fail "search did not find seg1" "$out"
if printf '%s\n' "$out" | grep -q 'seg2'; then fail "search returned a non-matching segment" "$out"; fi
out="$(q --topic billing)"
printf '%s\n' "$out" | grep -q 'seg1' || fail "second topic slug not matched" "$out"
out="$(q --text nosuchword)"
[ "$out" = "no matching segments" ] || fail "empty search" "$out"
[ -z "$(find "$store" -name '*-journal' -o -name '*-wal')" ] || fail "sqlite touched a file inside the store folder"

# output redirected to a file is UTF-8 even where Python would pick a legacy code page
# (Windows default cp1252, which has no U+2192). Forced here so every platform proves it.
PYTHONUTF8=0 PYTHONIOENCODING=cp1252 q --topic encoding >"$work/redirected.txt" 2>"$work/redirected.err" ||
  fail "redirected output crashed" "$(cat "$work/redirected.err")"
grep -Fq "$(printf 'caf\303\251 \342\206\222 done')" "$work/redirected.txt" || fail "redirected output is not UTF-8" "$(cat "$work/redirected.txt")"

# stats: topics, repos, machine state in New York time. #2358 replaced the old
# per-machine STALE flag with the upload state the writer recorded.
out="$(q --stats --now 2026-10-29T18:00:00Z)"
printf '%s\n' "$out" | grep -q '^  reviewer-tooling: 1$' || fail "stats topic count" "$out"
printf '%s\n' "$out" | grep -q '^  designflow: 1$' || fail "stats repo count" "$out"
printf '%s\n' "$out" | grep -q '^by machine: state UNKNOWN, writer has not recorded upload status$' || fail "machine state head" "$out"
printf '%s\n' "$out" | grep -q '^  edge-dev3: 1 sessions, last 2026-10-29 10:00 AM EDT  UNKNOWN$' || fail "fresh machine line" "$out"
printf '%s\n' "$out" | grep -q '^  old-box: 1 sessions, last 2026-10-20 10:00 AM EDT  UNKNOWN$' || fail "machine without recorded upload status is UNKNOWN" "$out"
if printf '%s\n' "$out" | grep -q '^skill check'; then fail "skill check printed when alerts file absent" "$out"; fi

# stats prints counts-only skill alert line when reports/skill-alerts-latest.json exists
mkdir -p "$store/reports"
printf '%s\n' '{"schema_version":1,"checked":"2026-10-29","active_alerts":[]}' > "$store/reports/skill-alerts-latest.json"
out="$(q --stats --now 2026-10-29T18:00:00Z)"
printf '%s\n' "$out" | grep -q '^skill check (2026-10-29): 0 active alerts$' || fail "zero active skill alerts line" "$out"
printf '%s\n' "$out" | grep -q 'active_alerts' && fail "raw json leaked" "$out"
printf '%s\n' '{"schema_version":1,"checked":"2026-10-30","active_alerts":[{"skill":"dflow-ship","sessions":4,"protected":false}]}' > "$store/reports/skill-alerts-latest.json"
out="$(q --stats --now 2026-10-29T18:00:00Z)"
printf '%s\n' "$out" | grep -q '^skill check (2026-10-30): 1 active alert(s): dflow-ship (4 sessions) (details in private reports/)$' || fail "active skill alerts line" "$out"
rm -rf "$store/reports"

# raw: a pointer into the reader's own archive, never transcript text
# MSYS would rewrite /arch to a Windows path for native Python; keep it literal.
out="$(MSYS2_ENV_CONV_EXCL=AI_TRANSCRIPT_ARCHIVE AI_TRANSCRIPT_ARCHIVE=/arch q --raw seg1)"
printf '%s\n' "$out" | grep -Eq '^file: [/\\]arch[/\\]edge-dev3[/\\]a\.jsonl$' || fail "raw path" "$out"
printf '%s\n' "$out" | grep -q '^turns: t3 .. t9$' || fail "raw turn range" "$out"

# size mismatch: falls back to the older verified version
rm -rf -- "$work/cache"
cp "$store/CURRENT.json" "$work/good.json"
cp "$store/BAD.json" "$store/CURRENT.json"
out="$(q --stats)"
printf '%s\n' "$out" | grep -q 'store: db/store-20261028T000000Z.db  (FALLBACK' || fail "size mismatch did not fall back" "$out"
cp "$work/good.json" "$store/CURRENT.json"

# placeholder (0-byte) and missing pointer stop with the offline message
: > "$store/CURRENT.json"
set +e; out="$(q --stats 2>&1)"; rc=$?; set -e
{ [ "$rc" = 2 ] && printf '%s\n' "$out" | grep -q 'store not available locally'; } || fail "placeholder pointer" "$out"
rm "$store/CURRENT.json"
set +e; out="$(q --text x 2>&1)"; rc=$?; set -e
{ [ "$rc" = 2 ] && printf '%s\n' "$out" | grep -q 'store not available locally'; } || fail "missing pointer" "$out"

# add-labels: a valid file is queued under the inbox naming rule; a bad one is refused
printf '%s\n' '{"question":"review-value","src":"edge-dev3/a.jsonl","prompt_version":"v1","fields":{"value":3}}' > "$work/l.jsonl"
out="$(q --add-labels "$work/l.jsonl")"
printf '%s\n' "$out" | grep -Eq '^queued: review-value__[0-9]{8}T[0-9]{6}Z__[a-z0-9-]+\.jsonl$' || fail "add-labels" "$out"
[ "$(find "$store/inbox" -maxdepth 1 -name 'review-value__*.jsonl' | wc -l)" = 1 ] || fail "inbox file missing"
printf '%s\n' '{"question":"review-value","src":"../etc/passwd","prompt_version":"v1","fields":{}}' > "$work/bad.jsonl"
set +e; out="$(q --add-labels "$work/bad.jsonl" 2>&1)"; rc=$?; set -e
{ [ "$rc" = 1 ] && printf '%s\n' "$out" | grep -q '^rejected:'; } || fail "traversal label accepted" "$out"
[ "$(find "$store/inbox" -maxdepth 1 -type f | wc -l)" = 1 ] || fail "rejected file reached the inbox"

# Prompt routing keeps ordinary search, live backup, and historical archive
# reconciliation on distinct routes. Local Codex recovery is explicit-only.
query_skill="$ROOT/skills/shared/transcript-query/SKILL.md"
grep -Fq 'ordinary historical searches' "$query_skill" || fail "ordinary search trigger missing"
grep -Fq 'only when explicitly asked to recover or inspect' "$query_skill" || fail "local recovery is not explicit-only"
grep -Fq 'claude-transcript-backup' "$query_skill" || fail "live backup route missing"
grep -Fq 'transcript-to-dropbox' "$query_skill" || fail "hetz backup route missing"
grep -Fq 'explicitly requested reconciliation' "$query_skill" || fail "archive reconciliation is not explicit"
grep -Fq 'ai-transcript-destination-check' "$query_skill" || fail "destination safety check missing"
grep -Fq 'generic or live local backup request' "$ROOT/skills/shared/transcript-dropbox-upload/SKILL.md" || fail "archive route trigger boundary missing"
grep -Fq 'upload my local Codex sessions to Dropbox' "$ROOT/skills/shared/claude-transcript-backup/SKILL.md" || fail "live Codex backup trigger missing"
grep -Fq 'back up transcripts to Dropbox' "$ROOT/skills/shared/claude-transcript-backup/SKILL.md" || fail "normal backup trigger missing"
[[ -f "$ROOT/skills/shared/transcript-to-dropbox/SKILL.md" ]] || fail "hetz backup skill missing"
[[ ! -e "$ROOT/skills/shared/codex-transcript-miner" ]] || fail "retired Codex miner remains discoverable"
[[ -f "$ROOT/bin/ai-transcript-destination-check" ]] || fail "destination safety check missing"

# Dropbox moved off the home folder (e.g. D:\Dropbox): the reader follows
# Dropbox's own info.json instead of assuming <home>/Dropbox.
fake_home="$work/home"; moved="$work/elsewhere/Dropbox"
mkdir -p "$fake_home/.dropbox" "$moved/ai/transcript-store"
printf '{}' >"$moved/ai/transcript-store/CURRENT.json"
ROOT="$ROOT" PYTHONDONTWRITEBYTECODE=1 MOVED="$moved" python3 - "$fake_home" <<'PY' || fail "moved Dropbox folder not found"
import json, os, sys
from pathlib import Path
home = Path(sys.argv[1]); moved = os.environ["MOVED"]
(home / ".dropbox" / "info.json").write_text(json.dumps({"personal": {"path": moved}}))
os.environ.pop("AI_TRANSCRIPT_STORE_ROOT", None)
for v in ("LOCALAPPDATA", "APPDATA"): os.environ.pop(v, None)
os.environ["USERPROFILE"] = os.environ["HOME"] = str(home)
sys.path.insert(0, os.path.join(os.environ["ROOT"], "tools", "transcript_store"))
import reader
got = reader.default_store_root()
assert Path(got) == Path(moved) / "ai" / "transcript-store", got
PY
printf 'PASS: ai-transcript-query\n'

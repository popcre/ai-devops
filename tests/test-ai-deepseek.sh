#!/usr/bin/env bash
# Keep test runs out of the live reviewer events ledger (#1435).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-reviewer-events-isolation.sh"
# bin/ai-deepseek after the direct DeepSeek account was retired (owner ruling
# 2026-12-08): implementation runs go through `ai-second-opinion deepseek
# implement` (OpenRouter); this tool refuses new direct turns offline but keeps
# the local commands that recover work from an existing clone.
set -uo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$REPO_ROOT/bin/ai-deepseek"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
check() { if eval "$2"; then echo "PASS: $1"; else echo "FAIL: $1" >&2; fail=1; fi; }

for cmd in implement ask; do
  out="$(bash "$BIN" "$cmd" x 2>&1)"; rc=$?
  check "$cmd is refused as retired" '[ "$rc" = 2 ] && grep -q "retired" <<<"$out" && grep -q "ai-second-opinion deepseek implement" <<<"$out"'
done
check "help still exits 0" 'bash "$BIN" --help >/dev/null 2>&1'

# An existing task, as an earlier direct run left it: a remote-less clone on
# deepseek/<name> with one commit, plus its metadata.
export AI_DEEPSEEK_STATE_DIR="$T/state"
git init -q -b main "$T/src"
echo base > "$T/src/readme"; git -C "$T/src" add readme
git -C "$T/src" -c user.name=t -c user.email=t@t commit -qm base
base="$(git -C "$T/src" rev-parse HEAD)"
git clone -q "$T/src" "$T/state/work/t1" 2>/dev/null
git -C "$T/state/work/t1" remote remove origin
git -C "$T/state/work/t1" checkout -qb deepseek/t1
echo change > "$T/state/work/t1/file.txt"; git -C "$T/state/work/t1" add file.txt
git -C "$T/state/work/t1" -c user.name=t -c user.email=t@t commit -qm change
mkdir -p "$T/state/tasks/t1"
jq -n --arg repo "$T/src" --arg clone "$T/state/work/t1" --arg base "$base" \
  '{repo:$repo,clone:$clone,branch:"deepseek/t1",base:$base,model:"deepseek-flash",created:"2026-12-01",session:"ses_old"}' \
  > "$T/state/tasks/t1/meta.json"

check "list shows the existing task" 'bash "$BIN" list | grep -q "^t1"'
check "show prints its metadata" 'bash "$BIN" show t1 | jq -e ".branch==\"deepseek/t1\"" >/dev/null'
check "diff shows the commit" 'bash "$BIN" diff t1 | grep -q "+change"'
check "cleanup refuses unlanded commits" '! bash "$BIN" cleanup t1 2>/dev/null && [ -d "$T/state/work/t1" ]'
check "land fetches the branch into the repository" 'bash "$BIN" land t1 >/dev/null && [ "$(git -C "$T/src" rev-parse deepseek/t1)" = "$(git -C "$T/state/work/t1" rev-parse HEAD)" ]'
echo recovered > "$T/state/work/t1/notes.txt"
check "cleanup refuses an untracked file" '! bash "$BIN" cleanup t1 2>/dev/null && [ -f "$T/state/work/t1/notes.txt" ]'
rm -f "$T/state/work/t1/notes.txt"
check "cleanup after land removes the clone" 'bash "$BIN" cleanup t1 >/dev/null && [ ! -d "$T/state/work/t1" ] && [ ! -d "$T/state/tasks/t1" ]'
exit "$fail"

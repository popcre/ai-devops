#!/usr/bin/env bash
# Regression (#2820): a corrected memory note must replace the old one on every
# machine instead of forking a `name--<host>.md` copy.
#
# Covers: the corrected note reaches a second machine; a stale copy is
# overwritten; a copy edited on both sides still forks (no text is lost);
# --dry-run changes nothing; the ai-memory-sync wrapper commits and pushes it.
# Uses temporary folders only; never the live hub or memory folders.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

HUB="$TMP/hub"
A="$TMP/claude-a"
B="$TMP/claude-b"
C="$TMP/claude-c"
MA="$A/projects/C--repos-sample/memory"
MB="$B/projects/C--repos-sample/memory"
MC="$C/projects/C--repos-sample/memory"
mkdir -p "$HUB/memory/sample" "$MA" "$MB" "$MC"
cat > "$HUB/memory/sample/MEMORY.md" <<'EOF'
# Memory index - sample

- [fact](fact.md) - a fact.
EOF
printf 'port is 8080\nowner is ops\n' > "$HUB/memory/sample/fact.md"

sync_as() {
  CLAUDE_HOME="$1" AI_MEMORY_HUB_ROOT="$HUB" bash "$ROOT/bin/ai-sync-memory" "$2" >/dev/null
}
# Every machine starts with the original text.
for home in "$A" "$B" "$C"; do sync_as "$home" pull; done
for m in "$MA" "$MB" "$MC"; do
  [[ "$(cat "$m/fact.md")" == $'port is 8080\nowner is ops' ]] || fail "seed did not reach $m"
done

# Machine C edits its copy on its own (not through replace).
printf 'port is 8080\nowner is c-team\n' > "$MC/fact.md"

# The correction changes one line and removes another: not a superset.
printf 'port is 9090\n' > "$TMP/fixed.md"

# (1) --dry-run changes nothing.
snapshot() { (cd "$HUB" && find . -type f -exec sha256sum {} + | sort); }
snapshot > "$TMP/before"
AI_MEMORY_HUB_ROOT="$HUB" bash "$ROOT/bin/ai-sync-memory" replace sample fact.md "$TMP/fixed.md" --dry-run \
  > "$TMP/dry.out"
grep -Fq '[dry-run]' "$TMP/dry.out" || fail "dry run did not say what it would do"
snapshot > "$TMP/after"
cmp -s "$TMP/before" "$TMP/after" || fail "dry run changed the hub"

# Record the replacement in the hub.
AI_MEMORY_HUB_ROOT="$HUB" bash "$ROOT/bin/ai-sync-memory" replace sample fact.md "$TMP/fixed.md" >/dev/null
cmp -s "$TMP/fixed.md" "$HUB/memory/sample/fact.md" || fail "replace did not update the hub"
[[ -f "$HUB/memory/sample/.replaced" ]] || fail "replace did not record itself"

# (2) Machine A still holds the old text and pushes before pulling: the hub keeps
# the correction and no machine copy is forked.
sync_as "$A" push
cmp -s "$TMP/fixed.md" "$HUB/memory/sample/fact.md" || fail "a stale push undid the correction"
ls "$HUB/memory/sample/" | grep -q -- '^fact--' && fail "a stale push forked a machine copy"

# (3) The corrected note reaches machines A and B; their stale copies are overwritten.
sync_as "$A" pull
sync_as "$B" pull
cmp -s "$TMP/fixed.md" "$MA/fact.md" || fail "machine A kept its stale copy"
cmp -s "$TMP/fixed.md" "$MB/fact.md" || fail "machine B did not receive the correction"
ls "$MA" "$MB" | grep -q -- '^fact--' && fail "pull forked a machine copy"

# A stale copy saved with Windows line endings is still recognized.
printf 'port is 8080\r\nowner is ops\r\n' > "$MB/fact.md"
sync_as "$B" pull
cmp -s "$TMP/fixed.md" "$MB/fact.md" || fail "a CRLF stale copy was not overwritten"

# A Windows hub checkout must stay byte-for-byte unchanged when a machine
# with the same replacement record in LF pushes and pulls.
HUB_SAMPLE="$HUB/memory/sample"
awk '{ sub(/\r$/, ""); printf "%s\r\n", $0 }' "$HUB_SAMPLE/MEMORY.md" > "$TMP/index-crlf"
awk '{ printf "%s\r\n", $0 }' "$MB/.replaced" > "$TMP/replaced-crlf"
cp "$MB/.replaced" "$TMP/replaced-lf"
cp "$TMP/index-crlf" "$HUB_SAMPLE/MEMORY.md"
cp "$TMP/replaced-crlf" "$HUB_SAMPLE/.replaced"
sync_as "$B" push
cmp -s "$TMP/index-crlf" "$HUB_SAMPLE/MEMORY.md" || fail "no-op push changed the CRLF hub index"
cmp -s "$TMP/replaced-crlf" "$HUB_SAMPLE/.replaced" || fail "no-op push changed the CRLF hub replacement records"
sync_as "$B" pull
cmp -s "$TMP/replaced-lf" "$MB/.replaced" || fail "no-op pull changed the LF machine replacement records"

# (4) Machine C edited its copy separately: it matches neither text, so it forks
# and both texts survive.
sync_as "$C" pull
grep -Fq 'c-team' "$MC/fact.md" || fail "machine C lost its own edit"
fork="$(ls "$MC" | grep -- '^fact--' || true)"
[[ -n "$fork" ]] || fail "an edited-on-both-sides copy did not fork"
cmp -s "$TMP/fixed.md" "$MC/$fork" || fail "the forked copy is not the hub correction"
sync_as "$C" push
grep -Fq 'port is 9090' "$HUB/memory/sample/fact.md" || fail "machine C overwrote the hub correction"
ls "$HUB/memory/sample/" | grep -q -- '^fact--' || fail "machine C's separate edit did not reach the hub as a fork"

# (5) A later correction replaces the earlier one too.
printf 'port is 9191\n' > "$TMP/fixed2.md"
AI_MEMORY_HUB_ROOT="$HUB" bash "$ROOT/bin/ai-sync-memory" replace sample fact.md "$TMP/fixed2.md" >/dev/null
sync_as "$A" pull
cmp -s "$TMP/fixed2.md" "$MA/fact.md" || fail "a second correction did not replace the first"

# (6) A forgotten note cannot come back through replace.
AI_MEMORY_HUB_ROOT="$HUB" bash "$ROOT/bin/ai-sync-memory" forget sample fact.md "test" >/dev/null
if AI_MEMORY_HUB_ROOT="$HUB" bash "$ROOT/bin/ai-sync-memory" replace sample fact.md "$TMP/fixed.md" 2>/dev/null; then
  fail "replace revived a forgotten note"
fi

# (7) The ai-memory-sync wrapper: dry run pushes nothing; a real run commits,
# pushes, and updates this machine.
REMOTE="$TMP/private.git"
# (#2817) Claude names project folders after their path, so many start with a
# dash. replace must accept them, and must still refuse a path that climbs out.
mkdir -p "$HUB/memory/-home-sample"
printf 'old dash fact\n' > "$HUB/memory/-home-sample/dash.md"
printf 'new dash fact\n' > "$TMP/dash-fixed.md"
AI_MEMORY_HUB_ROOT="$HUB" bash "$ROOT/bin/ai-sync-memory" replace -home-sample dash.md "$TMP/dash-fixed.md" \
  >/dev/null || fail "replace refused a project folder that starts with a dash"
cmp -s "$TMP/dash-fixed.md" "$HUB/memory/-home-sample/dash.md" || fail "dash project was not replaced"
for bad in .. ../sample -..; do
  if AI_MEMORY_HUB_ROOT="$HUB" bash "$ROOT/bin/ai-sync-memory" replace "$bad" dash.md "$TMP/dash-fixed.md" \
      >/dev/null 2>&1; then fail "replace accepted unsafe project name $bad"; fi
done

SEED="$TMP/seed"
W="$TMP/claude-w"
MW="$W/projects/C--repos-sample/memory"
git init -q --bare "$REMOTE"
git init -q "$SEED"
git -C "$SEED" config user.name test
git -C "$SEED" config user.email test@example.invalid
mkdir -p "$SEED/memory/sample" "$MW"
cat > "$SEED/memory/sample/MEMORY.md" <<'EOF'
# Memory index - sample

- [fact](fact.md) - a fact.
EOF
printf 'port is 8080\nowner is ops\n' > "$SEED/memory/sample/fact.md"
cp "$SEED/memory/sample/"* "$MW/"
mkdir -p "$SEED/memory/-home-sample"
printf 'old dash fact\n' > "$SEED/memory/-home-sample/dash.md"
printf '# Memory index - -home-sample\n\n- [dash](dash.md) - a dash fact.\n' > "$SEED/memory/-home-sample/MEMORY.md"
git -C "$SEED" add memory
git -C "$SEED" commit -qm seed
git -C "$SEED" branch -M main
git -C "$SEED" remote add origin "$REMOTE"
git -C "$SEED" push -q -u origin main
git --git-dir="$REMOTE" symbolic-ref HEAD refs/heads/main
wrapper() {
  HOME="$TMP/home-w" CLAUDE_HOME="$W" \
  AI_MEMORY_TEST_MODE=1 AI_MEMORY_TEST_PRIVATE=1 \
  AI_MEMORY_TOOL_ROOT="$ROOT" AI_MEMORY_REMOTE="$REMOTE" \
  AI_MEMORY_HUB="$TMP/hub-w" AI_MEMORY_LOG="$TMP/w.log" \
  AI_MEMORY_STAMP="$TMP/w.stamp" \
    bash "$ROOT/bin/ai-memory-sync" "$@"
}
mkdir -p "$TMP/home-w"
head_before="$(git --git-dir="$REMOTE" rev-parse main)"
wrapper replace sample fact.md "$TMP/fixed.md" --dry-run > "$TMP/wdry.out" 2>&1 ||
  { cat "$TMP/wdry.out" >&2; fail "wrapper dry run failed"; }
[[ "$(git --git-dir="$REMOTE" rev-parse main)" == "$head_before" ]] || fail "wrapper dry run pushed"
grep -Fq 'owner is ops' "$MW/fact.md" || fail "wrapper dry run changed machine memory"
wrapper replace sample fact.md "$TMP/fixed.md" > "$TMP/w.out" 2>&1 ||
  { cat "$TMP/w.out" >&2; fail "wrapper replace failed"; }
git --git-dir="$REMOTE" show main:memory/sample/fact.md | cmp -s - "$TMP/fixed.md" ||
  fail "wrapper did not push the correction"
git --git-dir="$REMOTE" show main:memory/sample/.replaced >/dev/null 2>&1 ||
  fail "wrapper did not push the replacement record"
cmp -s "$TMP/fixed.md" "$MW/fact.md" || fail "wrapper did not update this machine's copy"
if wrapper replace sample fact.md >/dev/null 2>&1; then fail "wrapper accepted a missing argument"; fi
printf 'wrapper dash fact\n' > "$TMP/wdash.md"
wrapper replace -home-sample dash.md "$TMP/wdash.md" --dry-run > "$TMP/wdash.out" 2>&1 &&
  ! grep -Fq 'usage:' "$TMP/wdash.out" || { cat "$TMP/wdash.out" >&2; fail "wrapper refused a dash project"; }
if wrapper replace .. dash.md "$TMP/wdash.md" --dry-run >/dev/null 2>&1; then
  fail "wrapper accepted .. as a project"
fi

# (8) Dry-run preview on an unpulled machine reports replacement, not a fork.
DRY_CLAUDE="$TMP/claude-dry-preview"
DRY_HOME="$TMP/home-dry-preview"
DRY_MW="$DRY_CLAUDE/projects/C--repos-sample/memory"
mkdir -p "$DRY_MW" "$DRY_HOME"
cat > "$DRY_MW/MEMORY.md" <<'EOF'
# Memory index - sample

- [fact](fact.md) - a fact.
EOF
printf 'port is 8080\nowner is ops\n' > "$DRY_MW/fact.md"
HOME="$DRY_HOME" CLAUDE_HOME="$DRY_CLAUDE" \
AI_MEMORY_TEST_MODE=1 AI_MEMORY_TEST_PRIVATE=1 \
AI_MEMORY_TOOL_ROOT="$ROOT" AI_MEMORY_REMOTE="$REMOTE" \
AI_MEMORY_HUB="$TMP/hub-dry-preview" AI_MEMORY_LOG="$TMP/dry-preview.log" \
AI_MEMORY_STAMP="$TMP/dry-preview.stamp" \
  bash "$ROOT/bin/ai-memory-sync" --dry-run > "$TMP/preview.out" 2>&1 ||
  { cat "$TMP/preview.out" >&2; fail "wrapper --dry-run preview failed"; }
grep -Fq 'replace hub/fact.md' "$TMP/preview.out" ||
  { cat "$TMP/preview.out" >&2; fail "dry-run preview did not report replacement"; }
! grep -Fq 'fact--' "$TMP/preview.out" ||
  { cat "$TMP/preview.out" >&2; fail "dry-run preview misreported replacement as a fork"; }
grep -Fq 'owner is ops' "$DRY_MW/fact.md" || fail "dry-run preview modified machine memory"
[[ ! -e "$DRY_MW/.replaced" ]] || fail "dry-run preview wrote .replaced on machine"

# (9) Concurrent replacements: X replaces H1->H2 (push rejected), Y replaces
# H1->H3 (push succeeds). X's next plain sync must converge on H3 and keep H3
# as latest in .replaced so Z (still at H1) does not fork.
RACE_REMOTE="$TMP/race.git"
RACE_SEED="$TMP/race-seed"
git init -q --bare "$RACE_REMOTE"
git init -q "$RACE_SEED"
git -C "$RACE_SEED" config user.name test
git -C "$RACE_SEED" config user.email test@example.invalid
mkdir -p "$RACE_SEED/memory/sample"
cat > "$RACE_SEED/memory/sample/MEMORY.md" <<'EOF'
# Memory index - sample

- [fact](fact.md) - a fact.
EOF
printf 'port is 8080\nowner is ops\n' > "$RACE_SEED/memory/sample/fact.md"
git -C "$RACE_SEED" add memory
git -C "$RACE_SEED" commit -qm seed
git -C "$RACE_SEED" branch -M main
git -C "$RACE_SEED" remote add origin "$RACE_REMOTE"
git -C "$RACE_SEED" push -q -u origin main
git --git-dir="$RACE_REMOTE" symbolic-ref HEAD refs/heads/main

for m in x y z; do
  mkdir -p "$TMP/home-$m" "$TMP/claude-$m/projects/C--repos-sample/memory"
done
race_sync() {
  local m="$1"; shift
  HOME="$TMP/home-$m" CLAUDE_HOME="$TMP/claude-$m" \
  AI_MEMORY_TEST_MODE=1 AI_MEMORY_TEST_PRIVATE=1 \
  AI_MEMORY_TOOL_ROOT="$ROOT" AI_MEMORY_REMOTE="$RACE_REMOTE" \
  AI_MEMORY_HUB="$TMP/hub-$m" AI_MEMORY_LOG="$TMP/$m.log" \
  AI_MEMORY_STAMP="$TMP/$m.stamp" \
    bash "$ROOT/bin/ai-memory-sync" "$@"
}
for m in x y z; do
  race_sync "$m" sync >/dev/null
done

printf 'port is 8282\n' > "$TMP/h2.md"
printf 'port is 8383\n' > "$TMP/h3.md"
mkdir -p "$RACE_REMOTE/hooks"
cat > "$RACE_REMOTE/hooks/pre-receive" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$RACE_REMOTE/hooks/pre-receive"
if race_sync x replace sample fact.md "$TMP/h2.md" >/dev/null 2>&1; then
  fail "expected rejected push for X"
fi
rm -f "$RACE_REMOTE/hooks/pre-receive"

race_sync y replace sample fact.md "$TMP/h3.md" >/dev/null || fail "Y replace failed"
race_sync x sync >/dev/null || fail "X plain sync failed after rejected replace"
[[ "$(tr -d '\r' < "$TMP/claude-x/projects/C--repos-sample/memory/fact.md")" == "port is 8383" ]] ||
  fail "X did not converge to H3"
git --git-dir="$RACE_REMOTE" show main:memory/sample/fact.md | cmp -s - "$TMP/h3.md" ||
  fail "hub fact.md was overwritten after X synced"
h3_hash="$(tr -d '\r' < "$TMP/h3.md" | sha256sum | awk '{print $1}')"
latest_hub_hash="$(git --git-dir="$RACE_REMOTE" show main:memory/sample/.replaced | awk -F'\t' '$1 == "fact.md" && $2 != "" {h = $2} END {print h}')"
[[ "$latest_hub_hash" == "$h3_hash" ]] ||
  fail "hub .replaced crowned an older hash ($latest_hub_hash != $h3_hash)"
race_sync z sync >/dev/null || fail "Z plain sync failed"
[[ "$(tr -d '\r' < "$TMP/claude-z/projects/C--repos-sample/memory/fact.md")" == "port is 8383" ]] ||
  fail "Z did not receive H3"
ls "$TMP/claude-x/projects/C--repos-sample/memory" "$TMP/claude-z/projects/C--repos-sample/memory" |
  grep -q -- '^fact--' && fail "concurrent replacement caused a machine fork"
git --git-dir="$RACE_REMOTE" ls-tree --name-only main:memory/sample |
  grep -q -- '^fact--' && fail "concurrent replacement caused a hub fork"

# (10) Forgotten-note guard must not be skipped by SIGPIPE on a large .forgotten.
BIG_FORGET="$HUB/memory/sigpipe"
mkdir -p "$BIG_FORGET"
{
  printf 'fact.md\t2026-12-01\tforgotten first\n'
  awk 'BEGIN { for (i = 1; i <= 5000; i++) printf "noise-%05d.md\t2026-12-01\tfiller reason to exceed pipe buffer\n", i }'
} > "$BIG_FORGET/.forgotten"
if AI_MEMORY_HUB_ROOT="$HUB" bash "$ROOT/bin/ai-sync-memory" replace sigpipe fact.md "$TMP/fixed.md" 2>/dev/null; then
  fail "replace revived a forgotten note when .forgotten exceeded pipe buffer"
fi
[[ ! -e "$BIG_FORGET/fact.md" && ! -e "$BIG_FORGET/.replaced" ]] ||
  fail "SIGPIPE guard bypass created files in hub"

echo "PASS: memory replace propagates corrections without forking"

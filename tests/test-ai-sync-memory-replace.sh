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

echo "PASS: memory replace propagates corrections without forking"

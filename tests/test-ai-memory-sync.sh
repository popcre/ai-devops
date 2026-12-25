#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

REMOTE="$TMP/private.git"
SEED="$TMP/seed"
HOME_A="$TMP/home-a"
CLAUDE_A="$TMP/claude-a"
HUB_A="$TMP/hub-a"
LOG_A="$TMP/a.log"

git init -q --bare "$REMOTE"
git init -q "$SEED"
git -C "$SEED" config user.name test
git -C "$SEED" config user.email test@example.invalid
mkdir -p "$SEED/memory/sample"
cat > "$SEED/memory/sample/MEMORY.md" <<'EOF'
# Memory index - sample

- [hub](hub.md) - hub fact.
- [stay](stay.md) — fact that keeps project health active after forget.
EOF
printf 'hub fact\n' > "$SEED/memory/sample/hub.md"
printf 'stay fact\n' > "$SEED/memory/sample/stay.md"
git -C "$SEED" add memory
git -C "$SEED" commit -qm seed
git -C "$SEED" branch -M main
git -C "$SEED" remote add origin "$REMOTE"
git -C "$SEED" push -q -u origin main
git --git-dir="$REMOTE" symbolic-ref HEAD refs/heads/main

mkdir -p "$CLAUDE_A/projects/C--repos-sample/memory" "$HOME_A"
cat > "$CLAUDE_A/projects/C--repos-sample/memory/MEMORY.md" <<'EOF'
# Memory index - sample

- [local](local.md) - local fact.
EOF
printf 'local fact\n' > "$CLAUDE_A/projects/C--repos-sample/memory/local.md"

sync_a() {
  HOME="$HOME_A" CLAUDE_HOME="$CLAUDE_A" \
  AI_MEMORY_TEST_MODE=1 AI_MEMORY_TEST_PRIVATE=1 \
  AI_MEMORY_TOOL_ROOT="$ROOT" AI_MEMORY_REMOTE="$REMOTE" \
  AI_MEMORY_HUB="$HUB_A" AI_MEMORY_LOG="$LOG_A" \
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.autocrlf GIT_CONFIG_VALUE_0=true \
    bash "$ROOT/bin/ai-memory-sync" "$@"
}

# The navigation-only transaction preserves descriptions, links, fact bytes,
# and the machine index. It never stamps a normal sync as completed.
COMPACT_REMOTE="$TMP/compact-private.git"
cp -a "$REMOTE" "$COMPACT_REMOTE"
compact_hub() {
  HOME="$HOME_A" CLAUDE_HOME="${COMPACT_CLAUDE:-$CLAUDE_A}" \
  AI_MEMORY_TEST_MODE=1 AI_MEMORY_TEST_PRIVATE=1 \
  AI_MEMORY_TOOL_ROOT="$ROOT" AI_MEMORY_REMOTE="$COMPACT_REMOTE" \
  AI_MEMORY_HUB="$TMP/compact-hub" AI_MEMORY_LOG="$TMP/compact.log" \
    bash "$ROOT/bin/ai-memory-sync" "$@"
}
if compact_hub compact-index ../sample > "$TMP/compact.out" 2>&1; then
  fail "navigation compaction accepted an escaping project"
fi
cp "$CLAUDE_A/projects/C--repos-sample/memory/MEMORY.md" "$TMP/machine-index.before"
compact_hub compact-index sample > "$TMP/compact.out"
compact_head="$(git --git-dir="$COMPACT_REMOTE" rev-parse main)"
compact_paths="$(git --git-dir="$COMPACT_REMOTE" diff-tree --no-commit-id --name-only -r "$compact_head")"
[[ "$compact_paths" == "memory/sample/MEMORY.md" ]] ||
  fail "navigation compaction modified non-index content"
cat > "$TMP/compact.expected" <<'EOF'
# Memory index - sample

- [hub](hub.md): hub fact.
- [stay](stay.md): fact that keeps project health active after forget.
EOF
git --git-dir="$COMPACT_REMOTE" show main:memory/sample/MEMORY.md > "$TMP/compact.actual"
cmp -s "$TMP/compact.expected" "$TMP/compact.actual" ||
  fail "navigation compaction did not preserve the exact links and descriptions"
cmp -s "$TMP/machine-index.before" "$CLAUDE_A/projects/C--repos-sample/memory/MEMORY.md" ||
  fail "navigation compaction changed machine memory"
[[ ! -e "$HOME_A/.cache/ai-memory-sync.last-success" ]] ||
  fail "navigation compaction marked ordinary sync successful"
compact_hub compact-index sample > "$TMP/compact.out"
[[ "$(git --git-dir="$COMPACT_REMOTE" rev-parse main)" == "$compact_head" ]] ||
  fail "navigation compaction was not idempotent"

COMPACT_CLAUDE="$TMP/compact-claude"
cp -a "$CLAUDE_A" "$COMPACT_CLAUDE"
compact_machine_memory="$COMPACT_CLAUDE/projects/C--repos-sample/memory"
printf '\n- [hub](hub.md) - stale hub wording.\n' >> "$compact_machine_memory/MEMORY.md"
printf 'unindexed fact\n' > "$compact_machine_memory/orphan.md"
cat >> "$TMP/compact.expected" <<'EOF'

## Local entries preserved during migration

- [local](local.md): local fact.
- [orphan](orphan.md)
EOF
compact_hub sync > "$TMP/compact.out"
git --git-dir="$COMPACT_REMOTE" show main:memory/sample/MEMORY.md > "$TMP/compact.actual"
cmp -s "$TMP/compact.expected" "$TMP/compact.actual" ||
  fail "ordinary sync changed compacted entries or appended a legacy separator"
synced_head="$(git --git-dir="$COMPACT_REMOTE" rev-parse main)"
compact_hub sync > "$TMP/compact.out"
[[ "$(git --git-dir="$COMPACT_REMOTE" rev-parse main)" == "$synced_head" ]] ||
  fail "ordinary sync did not converge after compaction"

# A restore-from-zero home has managed skills but no Claude project memory yet.
# Pulling must validate the hub and succeed without inventing project paths or
# attempting an empty upload. An unrecognized empty home still fails closed so
# the historical wrong-HOME regression remains visible.
FRESH_HOME="$TMP/home-fresh"
FRESH_CLAUDE="$TMP/claude-fresh"
FRESH_HUB="$TMP/hub-fresh"
FRESH_LOG="$TMP/fresh.log"
FRESH_REMOTE="$TMP/fresh-private.git"
cp -a "$REMOTE" "$FRESH_REMOTE"
mkdir -p "$FRESH_HOME" "$FRESH_CLAUDE/skills"
fresh_remote_before="$(git --git-dir="$FRESH_REMOTE" rev-parse main)"
HOME="$FRESH_HOME" CLAUDE_HOME="$FRESH_CLAUDE" \
AI_MEMORY_TEST_MODE=1 AI_MEMORY_TEST_PRIVATE=1 \
AI_MEMORY_TOOL_ROOT="$ROOT" AI_MEMORY_REMOTE="$FRESH_REMOTE" \
AI_MEMORY_HUB="$FRESH_HUB" AI_MEMORY_LOG="$FRESH_LOG" \
  bash "$ROOT/bin/ai-memory-sync" sync > "$TMP/fresh.out"
[[ -d "$FRESH_HUB/.git" ]] || fail "fresh-machine seed did not clone the private hub"
grep -Fq 'fresh-machine seed complete' "$FRESH_LOG" ||
  fail "fresh-machine seed did not report its no-project state"
[[ "$(git --git-dir="$FRESH_REMOTE" rev-parse main)" == "$fresh_remote_before" ]] ||
  fail "fresh-machine seed uploaded a change despite having no project memory"
[[ "$(git --git-dir="$FRESH_REMOTE" rev-parse main)" == "$(git -C "$FRESH_HUB" rev-parse HEAD)" ]] ||
  fail "fresh-machine seed changed or diverged from the private hub"

# Forget is a hub operation and must still commit/push from a fresh machine.
# The fresh-seed early exit must never turn a tombstone into false success.
HOME="$FRESH_HOME" CLAUDE_HOME="$FRESH_CLAUDE" \
AI_MEMORY_TEST_MODE=1 AI_MEMORY_TEST_PRIVATE=1 \
AI_MEMORY_TOOL_ROOT="$ROOT" AI_MEMORY_REMOTE="$FRESH_REMOTE" \
AI_MEMORY_HUB="$FRESH_HUB" AI_MEMORY_LOG="$FRESH_LOG" \
  bash "$ROOT/bin/ai-memory-sync" forget sample hub.md 'fresh-machine deletion test' \
  > "$TMP/fresh-forget.out"
git --git-dir="$FRESH_REMOTE" show main:memory/sample/hub.md >/dev/null 2>&1 &&
  fail "fresh-machine forget reported success without removing the fact"
git --git-dir="$FRESH_REMOTE" show main:memory/sample/.forgotten |
  grep -Fq $'hub.md\t' || fail "fresh-machine forget did not publish its tombstone"
fresh_index="$(git --git-dir="$FRESH_REMOTE" show main:memory/sample/MEMORY.md)"
[[ "$fresh_index" != *'(hub.md)'* ]] ||
  fail "fresh-machine forget left a broken index line"
git --git-dir="$FRESH_REMOTE" show main:memory/sample/stay.md >/dev/null ||
  fail "fresh-machine forget damaged an unrelated fact"

EMPTY_CLAUDE="$TMP/claude-unrecognized-empty"
mkdir -p "$EMPTY_CLAUDE"
set +e
CLAUDE_HOME="$EMPTY_CLAUDE" AI_MEMORY_HUB_ROOT="$SEED" \
  bash "$ROOT/bin/ai-sync-memory" pull > "$TMP/unrecognized-empty.out" 2>&1
empty_status=$?
set -e
[[ "$empty_status" -ne 0 ]] || fail "unrecognized empty Claude home did not fail closed"
grep -Fq 'almost certainly not the home Claude Code uses' "$TMP/unrecognized-empty.out" ||
  fail "unrecognized empty Claude home lost the wrong-home diagnosis"

MISMATCHED_CLAUDE="$TMP/claude-mismatched-with-skills"
mkdir -p "$MISMATCHED_CLAUDE/skills" \
  "$MISMATCHED_CLAUDE/projects/C--repos-not-in-hub/memory"
set +e
CLAUDE_HOME="$MISMATCHED_CLAUDE" AI_MEMORY_HUB_ROOT="$SEED" \
  bash "$ROOT/bin/ai-sync-memory" pull > "$TMP/mismatched-with-skills.out" 2>&1
mismatched_status=$?
set -e
[[ "$mismatched_status" -ne 0 ]] ||
  fail "managed home with only nonmatching project memory did not fail closed"
grep -Fq 'Every project was skipped' "$TMP/mismatched-with-skills.out" ||
  fail "managed mismatched home lost the wrong-home diagnosis"

# Exercise the wrapper's own managed-home guard independently of the child.
WRAPPER_TOOL="$TMP/wrapper-tool"
WRAPPER_HOME="$TMP/wrapper-home"
WRAPPER_HUB="$TMP/wrapper-hub"
mkdir -p "$WRAPPER_TOOL/bin" "$WRAPPER_HOME"
printf '#!/usr/bin/env bash\nexit 0\n' > "$WRAPPER_TOOL/bin/ai-sync-memory"
printf '#!/usr/bin/env bash\nexit 0\n' > "$WRAPPER_TOOL/bin/ai-memory-health"
chmod +x "$WRAPPER_TOOL/bin/ai-sync-memory" "$WRAPPER_TOOL/bin/ai-memory-health"
set +e
HOME="$WRAPPER_HOME" CLAUDE_HOME="$WRAPPER_HOME/.claude" \
AI_MEMORY_TEST_MODE=1 AI_MEMORY_TEST_PRIVATE=1 \
AI_MEMORY_TOOL_ROOT="$WRAPPER_TOOL" AI_MEMORY_REMOTE="$REMOTE" \
AI_MEMORY_HUB="$WRAPPER_HUB" AI_MEMORY_LOG="$TMP/wrapper.log" \
  bash "$ROOT/bin/ai-memory-sync" sync > "$TMP/wrapper-guard.out" 2>&1
wrapper_guard_status=$?
set -e
[[ "$wrapper_guard_status" -ne 0 ]] || fail "wrapper accepted an unmanaged empty Claude home"
grep -Fq 'is not a toolkit-managed Claude home' "$TMP/wrapper-guard.out" ||
  fail "wrapper managed-home guard lost its diagnosis"

# Reproduce a Windows working-tree index while the private Git hub stores LF.
# A hidden trailing CR must not make the same entry look new on every run.
awk '{ printf "%s\r\n", $0 }' \
  "$CLAUDE_A/projects/C--repos-sample/memory/MEMORY.md" \
  > "$CLAUDE_A/projects/C--repos-sample/memory/MEMORY.md.crlf"
mv "$CLAUDE_A/projects/C--repos-sample/memory/MEMORY.md.crlf" \
  "$CLAUDE_A/projects/C--repos-sample/memory/MEMORY.md"

sync_a sync >/dev/null
INDEX="$CLAUDE_A/projects/C--repos-sample/memory/MEMORY.md"
grep -Fq '(hub.md)' "$INDEX" || fail "machine did not receive hub index entry"
grep -Fq '(local.md)' "$INDEX" || fail "machine lost local index entry"
git --git-dir="$REMOTE" show main:memory/sample/MEMORY.md | grep -Fq '(hub.md)' || fail "hub entry vanished"
git --git-dir="$REMOTE" show main:memory/sample/MEMORY.md | grep -Fq '(local.md)' || fail "local entry did not reach hub"

converged_head="$(git --git-dir="$REMOTE" rev-parse main)"
# A private hub must be checked again on every sync through the shared
# transport. The fixture remote is local; only the fake visibility read runs.
cat > "$TMP/fake-gh" <<'GH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$GH_LOG"
[ "$*" = 'api repos/u2giants/ai-devops-memory --jq .private' ] || exit 2
case "${FAKE_VISIBILITY:-}" in true|false) printf '%s\n' "$FAKE_VISIBILITY" ;; *) exit 1 ;; esac
GH
chmod +x "$TMP/fake-gh"
# The hub was built by sync_a with core.autocrlf=true (a Windows machine), so
# its CRLF working files match LF blobs only under that same setting. Without
# it, Git's racy-index content check (same-second mtime) intermittently sees a
# CRLF diff and the proof would commit a spurious change. Keep one machine's
# Git configuration consistent across both syncs.
private_sync() {
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.autocrlf GIT_CONFIG_VALUE_0=true \
  HOME="$HOME_A" CLAUDE_HOME="$CLAUDE_A" \
  AI_MEMORY_TEST_MODE=1 AI_MEMORY_TEST_PRIVATE=0 \
  AI_MEMORY_TOOL_ROOT="$ROOT" AI_MEMORY_REMOTE="$REMOTE" \
  AI_MEMORY_HUB="$HUB_A" AI_MEMORY_LOG="$LOG_A" \
  AI_GH_REAL_GH="$TMP/fake-gh" AI_GH_STATE_DIR="$TMP/gh-state" \
  AI_GH_MIN_SPACING_SECONDS=0 AI_GH_QUOTA_PROBE_SECONDS=off \
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.autocrlf GIT_CONFIG_VALUE_0=true \
  GH_LOG="$TMP/gh.log" FAKE_VISIBILITY="$1" \
    bash "$ROOT/bin/ai-memory-sync" sync
}
private_sync true >/dev/null || fail 'fresh private hub proof failed through shared admission'
[ -f "$TMP/gh-state/last_call_ms" ] || fail 'private hub read bypassed shared admission'
if private_sync false >/dev/null 2>&1; then
  fail 'newly public memory hub was accepted'
fi
[ "$(wc -l < "$TMP/gh.log")" -eq 2 ] || fail 'private hub visibility proof reused stale response'
[[ "$(git --git-dir="$REMOTE" rev-parse main)" == "$converged_head" ]] ||
  fail 'private hub proof altered the repository'
# A slow GitHub defers the sync (exit 75) quickly: nothing changed, no push,
# no clone (#2887).
cat > "$TMP/slow-gh" <<'GH'
#!/usr/bin/env bash
sleep 30
GH
chmod +x "$TMP/slow-gh"
set +e
s=$SECONDS
HOME="$HOME_A" CLAUDE_HOME="$CLAUDE_A" AI_MEMORY_TEST_MODE=1 AI_MEMORY_TEST_PRIVATE=0 \
  AI_MEMORY_TOOL_ROOT="$ROOT" AI_MEMORY_REMOTE="$REMOTE" \
  AI_MEMORY_HUB="$TMP/slow-hub" AI_MEMORY_LOG="$TMP/slow.log" \
  AI_GH_REAL_GH="$TMP/slow-gh" AI_GH_STATE_DIR="$TMP/slow-gh-state" \
  AI_GH_MIN_SPACING_SECONDS=0 AI_GH_QUOTA_PROBE_SECONDS=off AI_GH_TOOL_DEADLINE_SECONDS=2 \
  bash "$ROOT/bin/ai-memory-sync" sync > "$TMP/slow.out" 2>&1
slow_rc=$?; took=$(( SECONDS - s ))
set -e
[[ "$slow_rc" -eq 75 ]] || fail "slow GitHub did not defer with 75 (got $slow_rc)"
(( took < 15 )) || fail "slow GitHub deferral took ${took}s"
grep -Fq 'DEFERRED' "$TMP/slow.out" || fail 'slow GitHub deferral did not say DEFERRED'
[[ ! -e "$TMP/slow-hub" ]] || fail 'slow GitHub deferral cloned the hub'
[[ "$(git --git-dir="$REMOTE" rev-parse main)" == "$converged_head" ]] ||
  fail 'slow GitHub deferral changed the hub'
# The plain-git path (no ai-gh, probes under timeout) defers the same way.
mkdir -p "$TMP/slowbin"
cat > "$TMP/slowbin/git" <<'GIT'
#!/usr/bin/env bash
for a in "$@"; do [ "$a" = ls-remote ] && exec sleep 30; done
exec "$REAL_GIT" "$@"
GIT
chmod +x "$TMP/slowbin/git"
set +e
s=$SECONDS
REAL_GIT="$(command -v git)" PATH="$TMP/slowbin:$PATH" HOME="$HOME_A" CLAUDE_HOME="$CLAUDE_A" \
  AI_MEMORY_TOOL_ROOT="$ROOT" AI_MEMORY_REMOTE="git@github.com:u2giants/ai-devops-memory.git" \
  AI_MEMORY_HUB="$TMP/slow-hub" AI_MEMORY_LOG="$TMP/slow.log" AI_GH_TOOL_DEADLINE_SECONDS=2 \
  bash "$ROOT/bin/ai-memory-sync" sync > "$TMP/slow2.out" 2>&1
slow_rc=$?; took=$(( SECONDS - s ))
set -e
[[ "$slow_rc" -eq 75 ]] || fail "slow git probe did not defer with 75 (got $slow_rc): $(tail -2 "$TMP/slow2.out")"
(( took < 15 )) || fail "slow git probe deferral took ${took}s"
[[ ! -e "$TMP/slow-hub" ]] || fail 'slow git probe deferral cloned the hub'
sync_a sync >/dev/null
[[ "$(git --git-dir="$REMOTE" rev-parse main)" == "$converged_head" ]] ||
  fail "second CRLF sync created another commit"
[[ "$(git --git-dir="$REMOTE" show main:memory/sample/MEMORY.md | grep -Fc '(local.md)')" -eq 1 ]] ||
  fail "CRLF sync duplicated the local index entry"

# A duplicate-storm index must merge in one pass. The previous implementation
# launched one full-file grep per local entry, turning this fixture (and the
# 19.9 MB shared-db incident index) into quadratic work.
LARGE_CLAUDE="$TMP/claude-large"
LARGE_HUB="$TMP/hub-large"
mkdir -p "$LARGE_CLAUDE/projects/C--repos-large/memory" "$LARGE_HUB/memory/large"
for i in $(seq 1 20000); do
  printf -- '- [fact-%05d](fact-%05d.md) - fact.\n' "$i" "$i"
done > "$LARGE_HUB/memory/large/MEMORY.md"
awk '{ printf "%s\r\n", $0 }' "$LARGE_HUB/memory/large/MEMORY.md" \
  > "$LARGE_CLAUDE/projects/C--repos-large/memory/MEMORY.md"
printf '%s\r\n' '- [local-only](local-only.md) - local fact.' \
  >> "$LARGE_CLAUDE/projects/C--repos-large/memory/MEMORY.md"
printf 'local only\n' > "$LARGE_CLAUDE/projects/C--repos-large/memory/local-only.md"
if ! CLAUDE_HOME="$LARGE_CLAUDE" AI_MEMORY_HUB_ROOT="$LARGE_HUB" \
  timeout 60 bash "$ROOT/bin/ai-sync-memory" pull >/dev/null; then
  fail "large CRLF index merge did not complete within 60 seconds"
fi
LARGE_INDEX="$LARGE_CLAUDE/projects/C--repos-large/memory/MEMORY.md"
[[ "$(grep -Fc '(fact-00001.md)' "$LARGE_INDEX")" -eq 1 ]] ||
  fail "large CRLF merge duplicated an existing hub entry"
[[ "$(grep -Fc '(local-only.md)' "$LARGE_INDEX")" -eq 1 ]] ||
  fail "large CRLF merge lost or duplicated the local-only entry"

# Project matching must also be linear. Historical reviewer runs can leave
# hundreds of local memory directories and matching hub projects. The former
# nested loop canonicalized every possible pair and took hours on T16.
MANY_CLAUDE="$TMP/claude-many-projects"
MANY_HUB="$TMP/hub-many-projects"
mkdir -p "$MANY_CLAUDE/projects" "$MANY_HUB/memory"
for i in $(seq 1 500); do
  mkdir -p "$MANY_CLAUDE/projects/C--repos-local-$i/memory" \
    "$MANY_HUB/memory/hub-$i"
done
mkdir -p "$MANY_CLAUDE/projects/C--repos-shared/memory" \
  "$MANY_CLAUDE/projects/D--repos-shared/memory" \
  "$MANY_HUB/memory/shared"
printf '# Local shared\n' \
  > "$MANY_CLAUDE/projects/C--repos-shared/memory/MEMORY.md"
printf '# Second local shared\n' \
  > "$MANY_CLAUDE/projects/D--repos-shared/memory/MEMORY.md"
printf '# Hub shared\n' > "$MANY_HUB/memory/shared/MEMORY.md"
if ! CLAUDE_HOME="$MANY_CLAUDE" AI_MEMORY_HUB_ROOT="$MANY_HUB" \
  timeout 30 bash "$ROOT/bin/ai-sync-memory" pull > "$TMP/many-projects.out"; then
  fail "500-by-500 memory lookup did not complete within 30 seconds"
fi
grep -Fq '# Hub shared' \
  "$MANY_CLAUDE/projects/C--repos-shared/memory/MEMORY.md" ||
  fail "linear project lookup missed the final matching project"
grep -Fq '# Hub shared' \
  "$MANY_CLAUDE/projects/D--repos-shared/memory/MEMORY.md" ||
  fail "linear project lookup dropped a second checkout for one project"

# Explicit aliases retain the old first-declaration-wins behavior and include a
# final mapping line even when a hand-edited file has no trailing newline.
MAP_TOOL="$TMP/map-tool"
MAP_CLAUDE="$TMP/claude-map"
MAP_HUB="$TMP/hub-map"
mkdir -p "$MAP_TOOL/bin" "$MAP_TOOL/memory" \
  "$MAP_CLAUDE/projects/C--mapped/memory" \
  "$MAP_CLAUDE/projects/C--last/memory" \
  "$MAP_HUB/memory/first-project" "$MAP_HUB/memory/final-project"
cp "$ROOT/bin/ai-sync-memory" "$MAP_TOOL/bin/ai-sync-memory"
printf 'C--mapped\tfirst-project\r\nC--mapped\tsecond-project\r\nC--last\tfinal-project\r' \
  > "$MAP_TOOL/memory/project-map.tsv"
printf '# Local mapped\n' > "$MAP_CLAUDE/projects/C--mapped/memory/MEMORY.md"
printf '# Local final\n' > "$MAP_CLAUDE/projects/C--last/memory/MEMORY.md"
printf '# First wins\n' > "$MAP_HUB/memory/first-project/MEMORY.md"
printf '# Final line works\n' > "$MAP_HUB/memory/final-project/MEMORY.md"
CLAUDE_HOME="$MAP_CLAUDE" AI_MEMORY_HUB_ROOT="$MAP_HUB" \
  bash "$MAP_TOOL/bin/ai-sync-memory" pull >/dev/null
grep -Fq '# First wins' "$MAP_CLAUDE/projects/C--mapped/memory/MEMORY.md" ||
  fail "duplicate explicit map entries no longer keep the first declaration"
grep -Fq '# Final line works' "$MAP_CLAUDE/projects/C--last/memory/MEMORY.md" ||
  fail "explicit map ignored a final line without a newline"

# Empty files are valid intermediate states. Awk's NR==FNR idiom misclassifies
# the entire second file when the first file has zero records, so exercise both
# data-flow directions explicitly.
ZERO_PULL_CLAUDE="$TMP/claude-zero-pull"
ZERO_PULL_HUB="$TMP/hub-zero-pull"
mkdir -p "$ZERO_PULL_CLAUDE/projects/C--repos-zero-pull/memory" \
  "$ZERO_PULL_HUB/memory/zero-pull"
printf '%s\n' '- [local-survives](local-survives.md) - local fact.' \
  > "$ZERO_PULL_CLAUDE/projects/C--repos-zero-pull/memory/MEMORY.md"
printf 'local survives\n' \
  > "$ZERO_PULL_CLAUDE/projects/C--repos-zero-pull/memory/local-survives.md"
: > "$ZERO_PULL_HUB/memory/zero-pull/MEMORY.md"
CLAUDE_HOME="$ZERO_PULL_CLAUDE" AI_MEMORY_HUB_ROOT="$ZERO_PULL_HUB" \
  bash "$ROOT/bin/ai-sync-memory" pull >/dev/null
grep -Fq '(local-survives.md)' \
  "$ZERO_PULL_CLAUDE/projects/C--repos-zero-pull/memory/MEMORY.md" ||
  fail "empty hub index erased the local index"

ZERO_PUSH_CLAUDE="$TMP/claude-zero-push"
ZERO_PUSH_HUB="$TMP/hub-zero-push"
mkdir -p "$ZERO_PUSH_CLAUDE/projects/C--repos-zero-push/memory" \
  "$ZERO_PUSH_HUB/memory/zero-push"
: > "$ZERO_PUSH_CLAUDE/projects/C--repos-zero-push/memory/MEMORY.md"
printf '%s\n' '- [hub-survives](hub-survives.md) - hub fact.' \
  > "$ZERO_PUSH_HUB/memory/zero-push/MEMORY.md"
printf 'interrupted merge scratch\n' \
  > "$ZERO_PUSH_CLAUDE/projects/C--repos-zero-push/memory/MEMORY.md.merge.123"
printf 'interrupted additions scratch\n' \
  > "$ZERO_PUSH_CLAUDE/projects/C--repos-zero-push/memory/MEMORY.md.additions.123"
printf 'interrupted tombstone scratch\n' \
  > "$ZERO_PUSH_CLAUDE/projects/C--repos-zero-push/memory/MEMORY.md.tombstone.123"
printf 'interrupted forgotten scratch\n' \
  > "$ZERO_PUSH_CLAUDE/projects/C--repos-zero-push/memory/.forgotten.tmp"
CLAUDE_HOME="$ZERO_PUSH_CLAUDE" AI_MEMORY_HUB_ROOT="$ZERO_PUSH_HUB" \
  bash "$ROOT/bin/ai-sync-memory" push >/dev/null
grep -Fq '(hub-survives.md)' "$ZERO_PUSH_HUB/memory/zero-push/MEMORY.md" ||
  fail "empty machine index erased the hub index"
[[ ! -e "$ZERO_PUSH_HUB/memory/zero-push/MEMORY.md.merge.123" &&
   ! -e "$ZERO_PUSH_HUB/memory/zero-push/MEMORY.md.additions.123" &&
   ! -e "$ZERO_PUSH_HUB/memory/zero-push/MEMORY.md.tombstone.123" &&
   ! -e "$ZERO_PUSH_HUB/memory/zero-push/.forgotten.tmp" ]] ||
  fail "interrupted merge scratch was copied as a memory fact"

# Offline fetch is a visible failure and leaves the only local fact untouched.
printf 'offline fact\n' > "$CLAUDE_A/projects/C--repos-sample/memory/offline.md"
printf '%s\n' '- [offline](offline.md) - must survive fetch failure.' >> "$INDEX"
mv "$REMOTE" "$REMOTE.offline"
set +e
sync_a sync >/dev/null 2>&1
offline_status=$?
set -e
mv "$REMOTE.offline" "$REMOTE"
[[ "$offline_status" -ne 0 ]] || fail "offline fetch returned success"
[[ -f "$CLAUDE_A/projects/C--repos-sample/memory/offline.md" ]] || fail "offline failure lost the only copy"

# A server rejection preserves the committed tree and does not perform a later
# reset/pull. The following run retries that exact commit successfully.
mkdir -p "$REMOTE/hooks"
cat > "$REMOTE/hooks/pre-receive" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$REMOTE/hooks/pre-receive"
set +e
sync_a sync >/dev/null 2>&1
reject_status=$?
set -e
[[ "$reject_status" -ne 0 ]] || fail "rejected push returned success"
[[ "$(git -C "$HUB_A" rev-list --count origin/main..HEAD)" -eq 1 ]] || fail "rejected commit was not preserved"
git --git-dir="$REMOTE" show main:memory/sample/offline.md >/dev/null 2>&1 && fail "rejected fact reached remote"
rm -f "$REMOTE/hooks/pre-receive"
sync_a sync >/dev/null
git --git-dir="$REMOTE" show main:memory/sample/offline.md >/dev/null || fail "preserved commit was not retried"

# Same-name conflicts retain both byte-distinct facts; an orphan is indexed
# automatically; a tombstone is the only operation that deletes across copies.
printf 'machine version\n' > "$CLAUDE_A/projects/C--repos-sample/memory/hub.md"
printf 'orphan fact\n' > "$CLAUDE_A/projects/C--repos-sample/memory/orphan.md"
sync_a sync >/dev/null
remote_files="$(git --git-dir="$REMOTE" ls-tree --name-only main:memory/sample)"
[[ "$remote_files" == *"hub.md"* && "$remote_files" == *"hub--"* ]] || fail "same-name conflict was overwritten"
git --git-dir="$REMOTE" show main:memory/sample/MEMORY.md | grep -Fq '(orphan.md)' || fail "orphan was not indexed"

printf 'local.md\t2026-08-21\ttest deletion\n' > "$CLAUDE_A/projects/C--repos-sample/memory/.forgotten"
rm -f "$CLAUDE_A/projects/C--repos-sample/memory/local.md"
sync_a sync >/dev/null
git --git-dir="$REMOTE" show main:memory/sample/local.md >/dev/null 2>&1 && fail "tombstoned fact survived in hub"
[[ ! -e "$CLAUDE_A/projects/C--repos-sample/memory/local.md" ]] || fail "tombstoned fact survived locally"

# Lock contention fails closed without touching either side.
mkdir "$HUB_A.lock"
set +e
sync_a sync >/dev/null 2>&1
lock_status=$?
set -e
rmdir "$HUB_A.lock"
[[ "$lock_status" -ne 0 ]] || fail "duplicate lock returned success"

# Index entries merge by TARGET FILE, not by line text. After a hub
# consolidation a machine still holding old wordings of the same memory files
# must drop those lines instead of re-adding every entry and re-growing the
# index until the health gate blocks the sync.
TARGET_CLAUDE="$TMP/claude-index-target"
TARGET_HUB="$TMP/hub-index-target"
mkdir -p "$TARGET_CLAUDE/projects/C--repos-target/memory" \
  "$TARGET_HUB/memory/target"
cat > "$TARGET_HUB/memory/target/MEMORY.md" <<'EOF'
# Memory index - target

- [alpha](alpha.md) - consolidated alpha wording.
- [beta](beta.md) - consolidated beta wording.
EOF
printf 'alpha\n' > "$TARGET_HUB/memory/target/alpha.md"
printf 'beta\n' > "$TARGET_HUB/memory/target/beta.md"
cat > "$TARGET_CLAUDE/projects/C--repos-target/memory/MEMORY.md" <<'EOF'
# Memory index - target

- [alpha-old](alpha.md) - stale machine wording for alpha.
- [beta-old](beta.md) - stale machine wording for beta.
- [gamma](gamma.md) - genuinely new local memory.
EOF
printf 'gamma\n' > "$TARGET_CLAUDE/projects/C--repos-target/memory/gamma.md"

target_pull() {
  CLAUDE_HOME="$TARGET_CLAUDE" AI_MEMORY_HUB_ROOT="$TARGET_HUB" \
    bash "$ROOT/bin/ai-sync-memory" pull >/dev/null
}
target_push() {
  CLAUDE_HOME="$TARGET_CLAUDE" AI_MEMORY_HUB_ROOT="$TARGET_HUB" \
    bash "$ROOT/bin/ai-sync-memory" push >/dev/null
}

# (1) Stale reworded local lines are dropped; the hub wording wins.
target_pull
TINDEX="$TARGET_CLAUDE/projects/C--repos-target/memory/MEMORY.md"
grep -Fq 'consolidated alpha wording' "$TINDEX" ||
  fail "target merge dropped the hub's alpha wording"
if grep -Fq 'stale machine wording for alpha' "$TINDEX"; then
  fail "target merge re-added a stale reworded alpha line"
fi
if grep -Fq 'stale machine wording for beta' "$TINDEX"; then
  fail "target merge re-added a stale reworded beta line"
fi
[[ "$(grep -Fc '(alpha.md)' "$TINDEX")" -eq 1 ]] ||
  fail "target merge left more than one alpha.md index line"
[[ "$(grep -Fc '(beta.md)' "$TINDEX")" -eq 1 ]] ||
  fail "target merge left more than one beta.md index line"

# (2) A new local memory's line is kept.
grep -Fq '(gamma.md)' "$TINDEX" ||
  fail "target merge dropped a genuinely new local memory line"
grep -Fq 'genuinely new local memory' "$TINDEX" ||
  fail "target merge rewrote a new local memory's index wording"

# Push publishes gamma without reviving stale wordings or rewriting the hub.
target_push
HINDEX="$TARGET_HUB/memory/target/MEMORY.md"
grep -Fq '(gamma.md)' "$HINDEX" ||
  fail "target merge did not publish a new local memory to the hub"
grep -Fq 'consolidated alpha wording' "$HINDEX" ||
  fail "push overwrote the hub's consolidated alpha wording"
if grep -Fq 'stale machine wording' "$HINDEX"; then
  fail "push published a stale reworded line to the hub"
fi

# (3) A tombstoned target is not revived.
printf 'delta\n' > "$TARGET_HUB/memory/target/delta.md"
printf '%s\n' '- [delta](delta.md) - delta to be forgotten.' >> "$HINDEX"
printf '%s\n' '- [delta-old](delta.md) - stale delta wording.' >> "$TINDEX"
printf 'delta stale\n' > "$TARGET_CLAUDE/projects/C--repos-target/memory/delta.md"
printf 'delta.md\t2026-10-12\ttest tombstone\n' \
  > "$TARGET_HUB/memory/target/.forgotten"
rm -f "$TARGET_HUB/memory/target/delta.md"
awk 'index($0, "(delta.md)") == 0' "$HINDEX" > "$HINDEX.tomb" &&
  mv -f "$HINDEX.tomb" "$HINDEX"
target_pull
if grep -Fq '(delta.md)' "$TINDEX"; then
  fail "pull revived a tombstoned target line"
fi
target_push
if grep -Fq '(delta.md)' "$HINDEX"; then
  fail "push revived a tombstoned target line"
fi
[[ ! -e "$TARGET_HUB/memory/target/delta.md" ]] ||
  fail "push resurrected a tombstoned memory file"

# (4) A second sync converges with no change.
cp -a "$TINDEX" "$TMP/target-machine.before"
cp -a "$HINDEX" "$TMP/target-hub.before"
target_pull
target_push
cmp -s "$TMP/target-machine.before" "$TINDEX" ||
  fail "second sync changed the machine index after convergence"
cmp -s "$TMP/target-hub.before" "$HINDEX" ||
  fail "second sync changed the hub index after convergence"

# #1646 L2: the unauthenticated public-read probe must not be fooled by a
# url.*.insteadOf rewrite. Fixture global gitconfig rewrites the probe URL to
# a local bare repo (old code: probe "succeeds" anonymously -> false
# "publicly readable") and rewrites the SSH-form remote to a missing path so
# the second check fails fast without touching the network.
L2_HOME="$TMP/l2-home"
L2_PUB="$TMP/l2-pub"
L2_NOWHERE="$TMP/l2-nowhere"
mkdir -p "$L2_HOME" "$L2_PUB/u2giants" "$L2_NOWHERE"
git init -q --bare "$L2_PUB/u2giants/ai-devops-memory.git"
cat > "$L2_HOME/.gitconfig" <<EOF
[url "file://$L2_PUB/"]
	insteadOf = https://github.com/
[url "file://$L2_NOWHERE/"]
	insteadOf = git@github.com:
EOF
set +e
# A long visibility limit: this fixture is about the insteadOf diagnosis, not
# timing, so a slow real github.com must not turn it into a deferral (#2887).
timeout 90 env HOME="$L2_HOME" USERPROFILE="$L2_HOME" CLAUDE_HOME="$L2_HOME/.claude" \
  AI_GH_TOOL_DEADLINE_SECONDS=60 \
  AI_MEMORY_REMOTE="git@github.com:u2giants/ai-devops-memory.git" \
  AI_MEMORY_TOOL_ROOT="$ROOT" AI_MEMORY_HUB="$TMP/l2-hub" AI_MEMORY_LOG="$TMP/l2.log" \
  bash "$ROOT/bin/ai-memory-sync" sync > "$TMP/l2.out" 2>&1
l2_status=$?
set -e
[[ "$l2_status" -ne 0 ]] || fail "insteadOf fixture unexpectedly synced (status 0)"
grep -Fq 'publicly readable' "$TMP/l2.out" &&
  fail "public-read probe false-positived under insteadOf rewrite"
grep -Fq 'could not verify private hub visibility' "$TMP/l2.out" ||
  fail "insteadOf fixture lost its diagnosis: $(tail -3 "$TMP/l2.out")"

# --- the installed launcher is a symlink (#2818) ------------------------------
# Both launchers need the checkout root. The wrapper needs the child tool
# there, and the child needs the project map to resolve aliases.
mkdir -p "$TMP/launcher-bin" "$CLAUDE_A/projects/-/memory"
if ln -s "$ROOT/bin/ai-memory-sync" "$TMP/launcher-bin/ai-memory-sync" &&
   [[ -L "$TMP/launcher-bin/ai-memory-sync" ]]; then
  ln -s "$ROOT/bin/ai-sync-memory" "$TMP/launcher-bin/sync-target"
  ln -s sync-target "$TMP/launcher-bin/ai-sync-memory"
  printf '# Memory index\n\n- [alias](alias.md) - fact under a mapped folder.\n' > "$CLAUDE_A/projects/-/memory/MEMORY.md"
  printf -- '---\nname: alias\ndescription: a fact in a folder the project map renames\n---\n\nfact\n' > "$CLAUDE_A/projects/-/memory/alias.md"
  # No AI_MEMORY_TOOL_ROOT here on purpose: the root must come from the link.
  HOME="$HOME_A" CLAUDE_HOME="$CLAUDE_A" \
  AI_MEMORY_TEST_MODE=1 AI_MEMORY_TEST_PRIVATE=1 \
  AI_MEMORY_REMOTE="$REMOTE" AI_MEMORY_HUB="$HUB_A" AI_MEMORY_LOG="$LOG_A" \
    bash "$TMP/launcher-bin/ai-memory-sync" --dry-run > "$TMP/launcher.out" 2>&1 ||
    fail "sync through a symlinked launcher failed: $(tail -3 "$TMP/launcher.out")"
  grep -Fq 'push  -  ->  memory/hetz-root' "$TMP/launcher.out" ||
    fail "launcher run ignored the project map: $(grep -E '^  (push|pull|skip) +- ' "$TMP/launcher.out" | tr '\n' ';')"
  ! grep -Eq '^  push  -  ->  memory/-$' "$TMP/launcher.out" ||
    fail "launcher preview would push a mapped folder under its unmapped name"
  (
    cd "$TMP"
    CLAUDE_HOME="$CLAUDE_A" AI_MEMORY_HUB_ROOT="$HUB_A" \
      ./launcher-bin/ai-sync-memory push --dry-run
  ) > "$TMP/direct-launcher.out" 2>&1 ||
    fail "copy tool through a relative launcher failed: $(tail -3 "$TMP/direct-launcher.out")"
  grep -Fq 'push  -  ->  memory/hetz-root' "$TMP/direct-launcher.out" ||
    fail "copy tool preview did not resolve the alias through the relative launcher"

  (
    readlink() { return 1; }
    export -f readlink
    for launcher in ai-memory-sync ai-sync-memory; do
      if bash "$TMP/launcher-bin/$launcher" --dry-run > "$TMP/readlink.out" 2>&1; then
        fail "$launcher accepted an unreadable symlink"
      fi
      grep -Fq "$launcher: cannot read launcher symlink" "$TMP/readlink.out" ||
        fail "$launcher did not diagnose the unreadable symlink"
    done
  )
else
  echo "SKIP: the launcher alias check needs real symlinks"
fi

# --- shapes the secret gate must refuse (#2819) -------------------------------
# Two notes holding a bare hex token after `token=`, a `Secret Key:` value and
# a provider token the list did not name passed the gate on 2026-11-24.
secret_lines="$(grep -E '^SECRET_RE\+?=' "$ROOT/bin/ai-memory-sync")"
secret_re="$(bash -c "$secret_lines"'; printf "%s" "$SECRET_RE"')"
[[ ${#secret_re} -gt 400 && "$secret_re" == *'ops_[A-Za-z0-9]{20}'* && "$secret_re" == *'[Aa]dmin[_-]?[Tt]oken'* && "$secret_re" == *'[A-Z][A-Za-z0-9]{31,}'* ]] ||
  fail "could not read the whole secret pattern list from bin/ai-memory-sync"
must_refuse=(
  'Admin token: 0123456789abcdef0123456789abcdef0123456789abcdef'
  'https://example.invalid/admin?admin_token=0123456789abcdef0123456789abcdef'
  '- Pat: token=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef'
  '- Secret Key: `AbCdEf0123456789AbCdEf0123456789AbCd0123`'
  '**Admin token:** 0123456789abcdef0123456789abcdef0123456789abcdef'
  '- API Token: `prfx_0123456789abcdefABCDEF0123456789AbCd0123456789Ef`'
  'CLOUDFLARE_API_TOKEN=Z0123456789abcdef0123456789abcdefZ'
)
must_allow=(
  'ADMIN_TOKEN=$(op read "op://vibe_coding/an item/credential")'
  'The admin token is in 1Password; read it through a pipe.'
  'password: use a long passphrase and keep it in the vault'
  'API key: stored-in-the-vibe_coding-vault-under-its-own-item-name'
  'ADMIN_TOKEN=your-admin-token-here'
  'token=<the value from the vault>'
  'CLOUDFLARE_API_TOKEN="$CF_TOKEN" wrangler deploy'
  'see handoff_20261124T0216Z and commit_838267b7c3c33f6f0a99d21cf4d6b4e7a2d41a0c'
)
for line in "${must_refuse[@]}"; do
  printf '%s\n' "$line" | grep -Eq "$secret_re" ||
    fail "the secret gate would let through: $line"
done
for line in "${must_allow[@]}"; do
  if printf '%s\n' "$line" | grep -Eq "$secret_re"; then
    fail "the secret gate would refuse: $line"
  fi
done
# The gate also refuses every format in the shared list (#3981), and still
# refuses by its own patterns every shorter shape it refused before.
shared_re="$(awk -f "$ROOT/tools/credential-patterns.awk" "$ROOT/config/credential-patterns.tsv")"
[[ -n "$shared_re" ]] || fail "could not read the shared credential patterns"
grep -Fq 'grep -Eq -e "$SECRET_RE" -e "$SHARED_RE"' "$ROOT/bin/ai-memory-sync" ||
  fail "the secret gate does not use both pattern lists"
while IFS=$'\t' read -r kind sample; do
  [[ "$kind" != near ]] || continue
  printf 'value: %s\n' "$sample" | grep -Eq -e "$secret_re" -e "$shared_re" ||
    fail "the secret gate would let through a $kind key"
done < <(awk -f "$ROOT/tests/credential_samples.awk" "$ROOT/tests/credential-samples.tsv")
body=Ab1Ab1Ab1Ab1Ab1Ab1Ab
for line in "ops""_$body" "gh""p_$body" "github""_pat_$body" "AK""IAQ7Q7Q7Q7Q7Q7Q7Q7" \
  "-----BEGIN"" RSA PRIVATE KEY" "xo""xb-Ab1Ab1Ab1A" "s""k-$body" "ey""J$body.$body.x"; do
  printf '%s\n' "$line" | grep -Eq "$secret_re" || fail "the secret gate dropped one of its own shapes: ${line:0:4}"
done
for line in "${must_allow[@]}"; do
  if printf '%s\n' "$line" | grep -Eq -e "$shared_re"; then fail "the shared patterns would refuse: $line"; fi
done
# And through the real transaction: a note with a bare token never reaches the hub.
printf -- '---\nname: leaky\ndescription: a note that must never reach the hub\n---\n\nadmin_token=0123456789abcdef0123456789abcdef0123456789abcdef\n' \
  > "$CLAUDE_A/projects/C--repos-sample/memory/leaky.md"
if sync_a sync > "$TMP/leak.out" 2>&1; then
  fail "the secret gate let a bare token through"
fi
grep -Fq 'secret-pattern detector rejected' "$TMP/leak.out" ||
  fail "the sync failed for another reason: $(tail -3 "$TMP/leak.out")"
if git -C "$HUB_A" cat-file -e origin/main:memory/sample/leaky.md 2>/dev/null; then
  fail "the note with a bare token reached the remote hub"
fi
# The same note holding a format that only the shared list knows.
printf -- '---\nname: leaky\ndescription: a note that must never reach the hub\n---\n\nthe key is %s%s\n' \
  "s""k-or-" "v1-0a9f0a9f0a9f0a9f0a9f0a9f0a9f0a9f" > "$CLAUDE_A/projects/C--repos-sample/memory/leaky.md"
if sync_a sync > "$TMP/leak.out" 2>&1; then
  fail "the secret gate let a key through that only the shared list knows"
fi
grep -Fq 'secret-pattern detector rejected' "$TMP/leak.out" ||
  fail "the sync failed for another reason: $(tail -3 "$TMP/leak.out")"
rm -f "$CLAUDE_A/projects/C--repos-sample/memory/leaky.md"

# An index that crosses the 12KB cap only because of filler is compacted before
# the health gate, so one project no longer refuses the whole upload
# (dflow-plm, 2026-12-15). Every link target survives, machine copies fold onto
# their plain entry, and a re-sync does not bring the filler or fork lines back.
FILL_REMOTE="$TMP/fill-private.git"
FILL_SEED="$TMP/fill-seed"
FILL_CLAUDE="$TMP/fill-claude"
FILL_HUB="$TMP/fill-hub"
git init -q --bare "$FILL_REMOTE"
git init -q "$FILL_SEED"
git -C "$FILL_SEED" config user.name test
git -C "$FILL_SEED" config user.email test@example.invalid
fill_dir="$FILL_SEED/memory/filler"
mkdir -p "$fill_dir"
{
  printf '# Memory index - filler\n\n'
  for i in $(seq -w 1 150); do
    printf -- '- [note-%s](note-%s.md): Portable fact preserved by lossless sync.\n' "$i" "$i"
    printf 'fact %s\n' "$i" > "$fill_dir/note-$i.md"
  done
  printf -- '- [cut](cut.md) — a description that was cut off before the end of its…\n'
  printf -- '- [keep](keep.md): owner ruling; never shortened\n'
} > "$fill_dir/MEMORY.md"
printf 'cut fact\n' > "$fill_dir/cut.md"
printf 'keep fact\n' > "$fill_dir/keep.md"
git -C "$FILL_SEED" add memory
git -C "$FILL_SEED" commit -qm seed
git -C "$FILL_SEED" branch -M main
git -C "$FILL_SEED" remote add origin "$FILL_REMOTE"
git -C "$FILL_SEED" push -q -u origin main
git --git-dir="$FILL_REMOTE" symbolic-ref HEAD refs/heads/main
fill_machine="$FILL_CLAUDE/projects/C--repos-filler/memory"
mkdir -p "$fill_machine" "$FILL_CLAUDE/skills"
cp "$fill_dir"/*.md "$fill_machine/"
# A diverging note-001 and 25 new notes push the union past 12KB.
printf 'fact 001 as this machine knows it\n' > "$fill_machine/note-001.md"
for i in $(seq -w 1 25); do
  printf -- '- [extra-%s](extra-%s.md): Portable fact preserved by lossless sync.\n' "$i" "$i" >> "$fill_machine/MEMORY.md"
  printf 'extra %s\n' "$i" > "$fill_machine/extra-$i.md"
done
sync_fill() {
  HOME="$HOME_A" CLAUDE_HOME="$FILL_CLAUDE" \
  AI_MEMORY_TEST_MODE=1 AI_MEMORY_TEST_PRIVATE=1 \
  AI_MEMORY_TOOL_ROOT="$ROOT" AI_MEMORY_REMOTE="$FILL_REMOTE" \
  AI_MEMORY_HUB="$FILL_HUB" AI_MEMORY_LOG="$TMP/fill.log" \
  AI_MEMORY_STAMP="$TMP/fill.stamp" \
    bash "$ROOT/bin/ai-memory-sync" "$@"
}
# Without compaction this union is over the cap (the precondition of the bug).
{ cat "$fill_dir/MEMORY.md"; printf '\n## Local entries preserved during migration\n\n'
  for i in $(seq -w 1 25); do printf -- '- [extra-%s](extra-%s.md): Portable fact preserved by lossless sync.\n' "$i" "$i"; done
  printf -- '- [note-001--machine](note-001--machine.md): Portable fact preserved by lossless sync.\n'
} > "$TMP/fill-uncompacted.md"
(( $(wc -c < "$TMP/fill-uncompacted.md") > 12288 )) ||
  fail "filler fixture does not cross the 12KB cap"
sync_fill sync > "$TMP/fill.out" 2>&1 ||
  fail "a union over 12KB only because of filler still blocked the sync: $(tail -3 "$TMP/fill.out")"
grep -Fq 'compacted oversized index memory/filler/MEMORY.md' "$TMP/fill.log" ||
  fail "the oversized index was not compacted before the health gate"
git --git-dir="$FILL_REMOTE" show main:memory/filler/MEMORY.md > "$TMP/fill.actual"
(( $(wc -c < "$TMP/fill.actual") <= 12288 )) || fail "compacted index is still over the cap"
! grep -Fq 'Portable fact' "$TMP/fill.actual" || fail "filler descriptions survived compaction"
grep -Fxq -- '- [keep](keep.md): owner ruling; never shortened' "$TMP/fill.actual" ||
  fail "compaction changed a complete description"
grep -Fxq -- '- [cut](cut.md)' "$TMP/fill.actual" ||
  fail "a cut-off description was not dropped: $(grep -F '(cut.md)' "$TMP/fill.actual")"
git --git-dir="$FILL_REMOTE" ls-tree --name-only main memory/filler/ |
  sed 's#^memory/filler/##' | grep -v '^MEMORY.md$' | sort > "$TMP/fill.files"
for f in $(cat "$TMP/fill.files"); do
  grep -Fq "($f)" "$TMP/fill.actual" || fail "compaction lost the index target $f"
done
forks=($(grep -E '^note-001--.+\.md$' "$TMP/fill.files"))
((${#forks[@]})) || fail "fixture did not produce a machine copy of note-001"
plain_line="$(grep -E '^- \[note-001\]\(note-001\.md\)' "$TMP/fill.actual")"
for fork in "${forks[@]}"; do
  [[ "$plain_line" == *" [+"*"]($fork)"* ]] ||
    fail "machine copy $fork was not folded onto the plain entry: $plain_line"
  ! grep -Eq "^- \[[^]]*\]\($fork\)" "$TMP/fill.actual" ||
    fail "machine copy $fork kept its own index line"
done
fill_head="$(git --git-dir="$FILL_REMOTE" rev-parse main)"
sync_fill sync > "$TMP/fill.out" 2>&1 || fail "second filler sync failed: $(tail -3 "$TMP/fill.out")"
[[ "$(git --git-dir="$FILL_REMOTE" rev-parse main)" == "$fill_head" ]] ||
  fail "filler or fork lines grew back on the next sync"
for fork in "${forks[@]}"; do
  grep -Fq "($fork)" "$fill_machine/MEMORY.md" || fail "machine index lost the folded machine copy $fork"
done
# Forgetting the machine copies removes only their folded links, never the plain entry.
# The machine first takes the hub text, so the twins are truly reconciled.
printf 'fact 001\n' > "$fill_machine/note-001.md"
for fork in "${forks[@]}"; do
  printf 'filler\t%s\ttest: twin reconciled\n' "$fork"
done > "$TMP/fill-forget.tsv"
sync_fill forget --batch "$TMP/fill-forget.tsv" > "$TMP/fill.out" 2>&1 ||
  fail "forgetting folded machine copies failed: $(tail -3 "$TMP/fill.out")"
git --git-dir="$FILL_REMOTE" show main:memory/filler/MEMORY.md > "$TMP/fill.actual"
grep -Fxq -- '- [note-001](note-001.md)' "$TMP/fill.actual" ||
  fail "forgetting machine copies damaged the plain entry: $(grep -F 'note-001' "$TMP/fill.actual")"

bash -n "$ROOT/bin/ai-memory-sync"
bash -n "$ROOT/bin/ai-sync-memory"
echo "PASS: private memory sync converges losslessly and preserves every failure state"

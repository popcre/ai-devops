#!/usr/bin/env bash
# Regression: MEMORY.md index entries merge by TARGET FILE, not by line text.
#
# A machine whose local index still has OLD wordings of entries must not re-add
# every one of them after the hub was consolidated. vps2 re-grew a 4KB popdam
# index to 11KB on its first sync after consolidation; al8960ofc and edge-dev
# pushed 19-25KB ai-devops indexes until the 12KB health gate blocked sync.
# forget --prune-index only dedupes the hub copy; the next machine sync used to
# re-add the lines. Hub wording wins for any target the hub already lists;
# genuinely new local memories are still added; tombstoned targets are not
# revived; a second sync converges with no change.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

TARGET_CLAUDE="$TMP/claude-index-target"
TARGET_HUB="$TMP/hub-index-target"
mkdir -p "$TARGET_CLAUDE/projects/C--repos-target/memory" \
  "$TARGET_HUB/memory/target"
cat > "$TARGET_HUB/memory/target/MEMORY.md" <<'EOF'
# Memory index - target

- [alpha](alpha.md) - consolidated alpha wording. See [gamma](gamma.md).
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
grep -Fq 'genuinely new local memory' "$HINDEX" ||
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

cat > "$HINDEX" <<'EOF'
- [meeting](meeting notes.md): Decisions. See [next](next.md) for…
- [copy](meeting notes--desk.md)
EOF
AI_MEMORY_HUB_ROOT="$TARGET_HUB" bash "$ROOT/bin/ai-sync-memory" compact-index "$HINDEX"
grep -Fq '[meeting](meeting notes.md) [+desk](meeting notes--desk.md)' "$HINDEX" ||
  fail "compaction lost a machine copy with spaces"
grep -Fq '[next](next.md)' "$HINDEX" ||
  fail "compaction lost a link in a cut-off description"

# A link found only on a repeated or folded line moves to the kept entry (#3547).
cat > "$HINDEX" <<'EOF'
- [one](one.md): First wording.
- [one-again](one.md) [+desk](one--desk.md): Repeat. See [two](two.md).
- [one-laptop](one--laptop.md): Machine copy. See [three](three.md).
EOF
AI_MEMORY_HUB_ROOT="$TARGET_HUB" bash "$ROOT/bin/ai-sync-memory" compact-index "$HINDEX"
[[ "$(grep -c '(one.md)' "$HINDEX")" == 1 ]] || fail "repeat entry was not merged"
grep -Fq '[one](one.md) [+desk](one--desk.md)' "$HINDEX" ||
  fail "compaction lost the only machine link on a repeated entry"
grep -Fq '[two](two.md)' "$HINDEX" || fail "compaction lost a link on a repeated entry"
grep -Fq '[three](three.md)' "$HINDEX" || fail "compaction lost a link on a folded entry"
cp -a "$HINDEX" "$TMP/refs.once"
AI_MEMORY_HUB_ROOT="$TARGET_HUB" bash "$ROOT/bin/ai-sync-memory" compact-index "$HINDEX"
cmp -s "$TMP/refs.once" "$HINDEX" || fail "carried links do not converge"

printf '%s\n' '- [guide](guide.md): Read [chapter two](two.md) first.' >> "$HINDEX"
AI_MEMORY_HUB_ROOT="$TARGET_HUB" bash "$ROOT/bin/ai-sync-memory" forget target two.md test >/dev/null
grep -Fxq -- '- [guide](guide.md): Read chapter two first.' "$HINDEX" ||
  fail "forgetting an inline reference damaged the surrounding sentence"
grep -Fxq -- '- [one](one.md) [+desk](one--desk.md) [+laptop](one--laptop.md): First wording. See [three](three.md).' "$HINDEX" ||
  fail "forgetting a carried reference changed its owner or the other links"
AI_MEMORY_HUB_ROOT="$TARGET_HUB" bash "$ROOT/bin/ai-sync-memory" forget target one--desk.md test >/dev/null
grep -Fxq -- '- [one](one.md) [+laptop](one--laptop.md): First wording. See [three](three.md).' "$HINDEX" ||
  fail "forgetting a folded copy damaged the surviving entry"

# An index still over the cap after compaction sheds descriptions, longest
# first, only when the note repeats the description, and keeps every link.
SHED="$TMP/shed"; mkdir -p "$SHED"
echo 'short note' > "$SHED/a.md"
long="$(printf 'x%.0s' $(seq 1 200))"
printf '%s\n' '---' "description: $long" '---' > "$SHED/b.md"
echo "See [b](b.md) $(printf 'z%.0s' $(seq 1 100))" > "$SHED/c.md"
{ echo '- [a](a.md): short note'
  echo "- [b](b.md): $long"
  echo "- [gone](gone.md): $(printf 'y%.0s' $(seq 1 300))"
  echo "- [c](c.md): See [b](b.md) $(printf 'z%.0s' $(seq 1 100))"; } > "$SHED/MEMORY.md"
AI_MEMORY_INDEX_CAP_BYTES=500 AI_MEMORY_HUB_ROOT="$TARGET_HUB" \
  bash "$ROOT/bin/ai-sync-memory" compact-index "$SHED/MEMORY.md"
grep -Fxq -- '- [b](b.md)' "$SHED/MEMORY.md" || fail "longest existing-file description was not shed"
grep -Fxq -- '- [a](a.md): short note' "$SHED/MEMORY.md" || fail "shedding went past the cap"
grep -q 'gone.md): yyy' "$SHED/MEMORY.md" || fail "description of a missing file was shed"
grep -q "c.md): See \[b\](b.md) zzz" "$SHED/MEMORY.md" || fail "a description holding a link was shed"

# Even with no room left, keep unique wording and all reference forms.
: > "$SHED/b.md"
echo 'different wording' > "$SHED/a.md"
echo 'See [[other-note]]' > "$SHED/wiki.md"
echo 'See [other][id]' > "$SHED/ref.md"
cat > "$TMP/keep" <<'EOF'
- [a](a.md): unique wording
- [b](b.md): only description
- [wiki](wiki.md): See [[other-note]]
- [ref](ref.md): See [other][id]
EOF
cp "$TMP/keep" "$SHED/MEMORY.md"
AI_MEMORY_INDEX_CAP_BYTES=1 AI_MEMORY_HUB_ROOT="$TARGET_HUB" \
  bash "$ROOT/bin/ai-sync-memory" compact-index "$SHED/MEMORY.md"
cmp "$TMP/keep" "$SHED/MEMORY.md" || fail "lost unique wording or a reference"

# Still over the cap (#4082): only a label that repeats its file name is cut,
# longest first, and only until the index fits. Links and unique words stay.
cat > "$SHED/MEMORY.md" <<'EOF'
- [long label that repeats its file name](long-label-that-repeats-its-file-name.md) [+x](long-label-that-repeats-its-file-name--x.md): unique wording
- [Unique words nobody else has here](some-other-file.md)
- [short label here](short_label_here.md)
EOF
cp "$SHED/MEMORY.md" "$SHED/before"
AI_MEMORY_INDEX_CAP_BYTES=$(( $(wc -c < "$SHED/before") - 5 )) AI_MEMORY_HUB_ROOT="$TARGET_HUB" \
  bash "$ROOT/bin/ai-sync-memory" compact-index "$SHED/MEMORY.md"
sed 's/^- \[long label that repeats its file name\]/- [long label]/' "$SHED/before" |
  cmp - "$SHED/MEMORY.md" || fail "label shortening lost a link, unique words, or went past the cap"

printf '# Index\r\n' > "$SHED/MEMORY.md"
AI_MEMORY_INDEX_CAP_BYTES=8 AI_MEMORY_HUB_ROOT="$TARGET_HUB" \
  bash "$ROOT/bin/ai-sync-memory" compact-index "$SHED/MEMORY.md"
printf '# Index\n' | cmp - "$SHED/MEMORY.md" || fail "oversized CRLF index survived"

bash -n "$ROOT/bin/ai-sync-memory"
echo "PASS: MEMORY.md index entries merge by target file and converge"

#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT
# Full-mode defaults (audit log and writer lock) must also stay in this fixture.
export HOME="$TMP_ROOT/home"
mkdir -p "$HOME"

fail() { echo "FAIL: $*" >&2; exit 1; }
assert_file() { [[ -f "$1" ]] || fail "missing file $1"; }
assert_dir() { [[ -d "$1" ]] || fail "missing directory $1"; }
assert_absent() { [[ ! -e "$1" ]] || fail "unexpected path $1"; }

[[ -f "$REPO_ROOT/skills/shared/ask-antigravity/SKILL.md" ]] || fail "current Gemini skill is not discoverable"
[[ ! -e "$REPO_ROOT/skills/shared/gemini-code-delegation" ]] || fail "retired Gemini skill is still shipped"
[[ ! -e "$REPO_ROOT/skills/shared/codex-transcript-miner" ]] || fail "retired Codex miner is still shipped"
[[ ! -e "$REPO_ROOT/skills/shared/codex-sync-dotfiles" ]] || fail "duplicate Codex sync skill is still shipped"

make_fixture() {
  local fixture="$1"
  mkdir -p "$fixture/bin" "$fixture/skills/claude/client-claude" \
    "$fixture/skills/codex/client-codex" "$fixture/skills/shared/shared-one" \
    "$fixture/skills/shared/synology-sharesync-triage" "$fixture/templates/system"
  cp "$REPO_ROOT/bin/ai-install-skills" "$fixture/bin/ai-install-skills"
  mkdir -p "$fixture/tools/lib"
  cp "$REPO_ROOT/tools/lib/"{globals-common,path-identity}.sh "$fixture/tools/lib/"
  printf '%s\n' '---' 'name: client-claude' 'description: test' '---' > "$fixture/skills/claude/client-claude/SKILL.md"
  printf '%s\n' '---' 'name: client-codex' 'description: test' '---' > "$fixture/skills/codex/client-codex/SKILL.md"
  printf '%s\n' '---' 'name: shared-one' 'description: test' '---' > "$fixture/skills/shared/shared-one/SKILL.md"
  printf '%s\n' '---' 'name: synology-sharesync-triage' 'description: test' '---' > "$fixture/skills/shared/synology-sharesync-triage/SKILL.md"
  mkdir -p "$fixture/config"
  cp "$REPO_ROOT/config/retired-skills.txt" "$fixture/config/retired-skills.txt"
  printf '%s\n' '# test Claude global' > "$fixture/templates/system/CLAUDE-global.md"
  printf '%s\n' '# test Codex global' > "$fixture/templates/system/AGENTS-global-codex.md"
  printf '%s\n' '# test ZCode global' > "$fixture/templates/system/AGENTS-global-zcode.md"
  printf '%s\n' '# test MiMo global' > "$fixture/templates/system/AGENTS-global-mimo.md"
  # Default: no repository-scoped skills. Individual tests opt in.
  printf '%s\n' '{' '  "schema_version": 1,' '  "skills": {}' '}' > "$fixture/config/skill-scope.json"
  printf '%s\n' '{' '  "schema_version": 1,' '  "protected_skills": ["handoff-writer"]' '}' > "$fixture/config/skill-trigger-policy.json"
  printf '%s\n' 'demo-app	github.com/example/demo-app' > "$fixture/config/repo-identities.tsv"
}

make_demo_clone() {
  local root="$1"
  mkdir -p "$root/demo-app"
  git -C "$root/demo-app" init -q
  git -C "$root/demo-app" remote add origin https://github.com/example/demo-app.git
}

run_installer() {
  local fixture="$1" claude_home="$2" codex_home="$3"
  local fixture_root
  fixture_root="$(dirname "$fixture")"
  shift 3
  mkdir -p "$codex_home"
  AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE=1 USERPROFILE="$HOME" \
    CLAUDE_HOME="$claude_home" CODEX_HOME="$codex_home" \
    ZCODE_HOME="$fixture_root/zcode" MIMO_HOME="$fixture_root/mimo" \
    bash "$fixture/bin/ai-install-skills" "$@"
}

# Exercise default client-root discovery with a synthetic Windows profile.
# USERPROFILE deliberately differs from HOME, as it does on affected Git Bash
# installs; every default root and installer log remains inside this fixture.
run_installer_defaults() {
  local fixture="$1" profile_home="$2" home_override="$3"
  shift 3
  AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE=1 HOME="$home_override" USERPROFILE="$profile_home" \
    CLAUDE_HOME= CODEX_HOME= ZCODE_HOME= MIMO_HOME= \
    AI_INSTALL_LOG="$profile_home/.cache/ai-devops/install-log.tsv" \
    bash "$fixture/bin/ai-install-skills" "$@"
}

echo "1/13 shared directory absent"
fixture="$TMP_ROOT/absent/repo"; claude="$TMP_ROOT/absent/claude"; codex="$TMP_ROOT/absent/codex"
make_fixture "$fixture"
rm -rf "$fixture/skills/shared"
output="$(run_installer "$fixture" "$claude" "$codex")"
assert_file "$claude/skills/client-claude/SKILL.md"
assert_file "$codex/skills/client-codex/SKILL.md"
grep -Fq '1 Claude skills + 0 shared skills installed for Claude.' <<<"$output" || fail "wrong absent-shared count"

echo "2/13 dual-client install and counts"
fixture="$TMP_ROOT/dual/repo"; claude="$TMP_ROOT/dual/claude"; codex="$TMP_ROOT/dual/codex"
make_fixture "$fixture"
output="$(run_installer "$fixture" "$claude" "$codex")"
assert_file "$claude/skills/shared-one/SKILL.md"
assert_file "$codex/skills/shared-one/SKILL.md"
grep -Fq '1 Claude skills + 2 shared skills installed for Claude.' <<<"$output" || fail "wrong Claude count"
grep -Fq '1 Codex skills + 2 shared skills installed for Codex.' <<<"$output" || fail "wrong Codex count"

echo "Shared-only checkout installs sync and transcript skills for both clients"
fixture="$TMP_ROOT/shared-only/repo"; claude="$TMP_ROOT/shared-only/claude"; codex="$TMP_ROOT/shared-only/codex"
make_fixture "$fixture"
rm -r "$fixture/skills/claude" "$fixture/skills/codex"
for skill in sync-dotfiles claude-transcript-backup zcode-transcript-backup mimo-transcript-backup transcript-to-dropbox wrap-up; do
  cp -R "$REPO_ROOT/skills/shared/$skill" "$fixture/skills/shared/"
done
run_installer "$fixture" "$claude" "$codex" >/dev/null
for client_home in "$claude" "$codex"; do
  for skill in sync-dotfiles claude-transcript-backup zcode-transcript-backup mimo-transcript-backup transcript-to-dropbox wrap-up; do
    assert_file "$client_home/skills/$skill/SKILL.md"
  done
  assert_file "$client_home/skills/wrap-up/references/shared-db-ownership.md"
  assert_file "$client_home/skills/wrap-up/references/workspace-and-paths.md"
  assert_absent "$client_home/skills/codex-sync-dotfiles"
done

echo "3/13 dry-run makes no changes"
fixture="$TMP_ROOT/dry/repo"; claude="$TMP_ROOT/dry/claude"; codex="$TMP_ROOT/dry/codex"
make_fixture "$fixture"
mkdir -p "$codex"
output="$(run_installer "$fixture" "$claude" "$codex" --dry-run)"
assert_absent "$claude/skills"
assert_absent "$codex/skills"
grep -Fq '[dry-run]' <<<"$output" || fail "dry-run actions not reported"
# Installed launchers are symlinks (/usr/local/bin/ai-install-skills); the
# checkout must be found through the link, not from the link's directory.
# Without symlink privilege (seen on windows-offline-section self-hosted) ln -s
# copies instead, leaving no resolution to test — same skip as
# test-ai-adopt-globals.sh's linked fixture.
mkdir -p "$TMP_ROOT/dry/linkbin"
if ln -s "$fixture/bin/ai-install-skills" "$TMP_ROOT/dry/linkbin/ai-install-skills" &&
   [[ -L "$TMP_ROOT/dry/linkbin/ai-install-skills" ]]; then
  linked="$(AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE=1 USERPROFILE="$HOME" CLAUDE_HOME="$claude" CODEX_HOME="$codex" \
    ZCODE_HOME="$TMP_ROOT/dry/zcode" MIMO_HOME="$TMP_ROOT/dry/mimo" \
    bash "$TMP_ROOT/dry/linkbin/ai-install-skills" --dry-run 2>&1)" || true
  grep -Fq 'globals-common.sh: No such file' <<<"$linked" && fail "symlinked launcher could not find its checkout"
  grep -Fq '[dry-run]' <<<"$linked" || fail "symlinked launcher did not reach the checkout"
else
  echo "SKIP: symlinked launcher resolution requires actual symlink support"
fi

echo "4/13 collision fails before mutation"
fixture="$TMP_ROOT/collision/repo"; claude="$TMP_ROOT/collision/claude"; codex="$TMP_ROOT/collision/codex"
make_fixture "$fixture"
mkdir -p "$fixture/skills/shared/client-claude"
cp "$fixture/skills/claude/client-claude/SKILL.md" "$fixture/skills/shared/client-claude/SKILL.md"
mkdir -p "$codex"
if run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/collision.out" 2>&1; then
  fail "collision unexpectedly succeeded"
fi
assert_absent "$claude/skills"
assert_absent "$codex/skills"
grep -Fq "refusing to overwrite" "$TMP_ROOT/collision.out" || fail "collision error missing"
fixture="$TMP_ROOT/collision-codex/repo"; claude="$TMP_ROOT/collision-codex/claude"; codex="$TMP_ROOT/collision-codex/codex"
make_fixture "$fixture"
mkdir -p "$fixture/skills/shared/client-codex"
cp "$fixture/skills/codex/client-codex/SKILL.md" "$fixture/skills/shared/client-codex/SKILL.md"
mkdir -p "$codex"
if run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/collision-codex.out" 2>&1; then
  fail "Codex collision unexpectedly succeeded"
fi
assert_absent "$claude/skills"
assert_absent "$codex/skills"
grep -Fq "skills/codex" "$TMP_ROOT/collision-codex.out" || fail "Codex collision error missing"

echo "5/13 orphans quarantine by default, marker-scoped, including Gemini retirement"
fixture="$TMP_ROOT/migrate/repo"; claude="$TMP_ROOT/migrate/claude"; codex="$TMP_ROOT/migrate/codex"
make_fixture "$fixture"
# Three kinds of installed skill the repo no longer ships:
#   pre-marker  - unmarked, but named in config/retired-skills.txt (migration list)
#   marked      - stamped by an earlier ai-devops run, so ours to retire
#   vendor      - unmarked and unknown (e.g. Codex's own playwright): never touched
for home in "$claude" "$codex"; do
  for skill in synology-sharesync-stuck-triage marked-orphan vendor-skill gemini-code-delegation; do
    mkdir -p "$home/skills/$skill"
    echo old > "$home/skills/$skill/SKILL.md"
  done
  : > "$home/skills/marked-orphan/.ai-devops-managed"
done
# A managed legacy Gemini copy must be quarantined by a full install. An
# unmanaged copy with the same name belongs to the user and must stay active.
: > "$claude/skills/gemini-code-delegation/.ai-devops-managed"
rm -f "$codex/skills/gemini-code-delegation/.ai-devops-managed"

# --keep-orphans opts out: everything stays active and the warning is loud.
run_installer "$fixture" "$claude" "$codex" --keep-orphans >"$TMP_ROOT/keep.out" 2>&1
grep -Fq 'retired Claude skill left active' "$TMP_ROOT/keep.out" || fail "keep-orphans Claude warning missing"
grep -Fq 'retired Codex skill left active' "$TMP_ROOT/keep.out" || fail "keep-orphans Codex warning missing"
for home in "$claude" "$codex"; do
  assert_dir "$home/skills/synology-sharesync-stuck-triage"
  assert_dir "$home/skills/marked-orphan"
  assert_absent "$home/skills-quarantine"
done

# --dry-run previews the moves and changes nothing. --migrate-obsolete is a
# retired flag kept as an accepted no-op, so older docs/scripts still work.
run_installer "$fixture" "$claude" "$codex" --dry-run --migrate-obsolete >"$TMP_ROOT/preview.out" 2>&1
grep -Fq '[dry-run] mv' "$TMP_ROOT/preview.out" || fail "quarantine preview missing"
for home in "$claude" "$codex"; do
  assert_dir "$home/skills/synology-sharesync-stuck-triage"
  assert_dir "$home/skills/marked-orphan"
  assert_absent "$home/skills-quarantine"
done

# Default run (no flag): both of ours are quarantined, the vendor skill is not.
run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/prune.out" 2>&1
for home in "$claude" "$codex"; do
  assert_absent "$home/skills/synology-sharesync-stuck-triage"
  assert_absent "$home/skills/marked-orphan"
  assert_file "$home/skills-quarantine/synology-sharesync-stuck-triage/SKILL.md"
  assert_file "$home/skills-quarantine/marked-orphan/SKILL.md"
  assert_file "$home/skills/vendor-skill/SKILL.md"
  assert_file "$home/skills/synology-sharesync-triage/SKILL.md"
  assert_file "$home/skills/shared-one/SKILL.md"
done
assert_absent "$claude/skills/gemini-code-delegation"
assert_file "$claude/skills-quarantine/gemini-code-delegation/SKILL.md"
assert_file "$codex/skills/gemini-code-delegation/SKILL.md"
assert_absent "$codex/skills-quarantine/gemini-code-delegation"

# Re-running must be safe even though the quarantine destinations now exist.
run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/prune2.out" 2>&1
for home in "$claude" "$codex"; do
  assert_file "$home/skills-quarantine/synology-sharesync-stuck-triage/SKILL.md"
  assert_file "$home/skills/vendor-skill/SKILL.md"
done

echo "6/13 reconciliation fixture matrix: absent, identical, extended, conflicting"
fixture="$TMP_ROOT/matrix/repo"; claude="$TMP_ROOT/matrix/claude"; codex="$TMP_ROOT/matrix/codex"
make_fixture "$fixture"
# absent: nothing installed yet -> full install, and the marker records hashes.
run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/m1.out" 2>&1
grep -Fq '+ client-claude (Claude) install' "$TMP_ROOT/m1.out" || fail "absent not classified as install"
grep -q '^[0-9a-f]\{64\}  SKILL.md$' "$claude/skills/client-claude/.ai-devops-managed" ||
  fail "marker does not record the installed file hash"

# identical: a second run must classify everything as up to date and write nothing.
before="$(find "$claude/skills" "$codex/skills" -type f -exec sha256sum {} + | sort)"
run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/m2.out" 2>&1
grep -Fq '= client-claude (Claude) up to date' "$TMP_ROOT/m2.out" || fail "identical not classified"
grep -Fq '~ ' "$TMP_ROOT/m2.out" && fail "second apply reported an update"
after="$(find "$claude/skills" "$codex/skills" -type f -exec sha256sum {} + | sort)"
[[ "$before" == "$after" ]] || fail "second apply changed files (not idempotent)"

# Current content with a stale nonempty marker must refresh only its metadata.
marker="$claude/skills/client-claude/.ai-devops-managed"
content_before="$(sha256sum "$claude/skills/client-claude/SKILL.md")"
printf '%064d  SKILL.md\n' 0 > "$marker"
run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/stale-marker.out" 2>&1
grep -Fq '= client-claude (Claude) up to date' "$TMP_ROOT/stale-marker.out" || fail "current content not classified identical"
expected_hash="$(sha256sum "$claude/skills/client-claude/SKILL.md" | cut -d ' ' -f1)"
grep -Fxq "$expected_hash  SKILL.md" "$marker" || fail "stale nonempty marker not reconciled"
[[ "$content_before" == "$(sha256sum "$claude/skills/client-claude/SKILL.md")" ]] || fail "metadata reconciliation changed content"
[[ ! -e "$claude/skills-backup/client-claude" ]] || fail "unchanged content unnecessarily backed up"

# locally extended: a file the repo does not ship must survive an update.
echo 'local note' > "$claude/skills/client-claude/LOCAL-NOTES.md"
printf '%s\n' '---' 'name: client-claude' 'description: test v2' '---' \
  > "$fixture/skills/claude/client-claude/SKILL.md"
run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/m3.out" 2>&1
grep -Fq '~ client-claude (Claude) update' "$TMP_ROOT/m3.out" || fail "source change not classified as update"
assert_file "$claude/skills/client-claude/LOCAL-NOTES.md"
grep -Fq 'description: test v2' "$claude/skills/client-claude/SKILL.md" || fail "update did not land"
assert_absent "$claude/skills-backup/client-claude"

# locally conflicting: an edited installed file is backed up before replacement.
echo 'hand edited' >> "$claude/skills/client-claude/SKILL.md"
printf '%s\n' '---' 'name: client-claude' 'description: test v3' '---' \
  > "$fixture/skills/claude/client-claude/SKILL.md"
run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/m4.out" 2>&1
grep -Fq 'LOCAL EDITS' "$TMP_ROOT/m4.out" || fail "local edit not detected"
grep -Fq 'hand edited' "$claude/skills-backup/client-claude/SKILL.md" || fail "local edit not backed up"
grep -Fq 'description: test v3' "$claude/skills/client-claude/SKILL.md" || fail "conflicting update did not land"
assert_file "$claude/skills-backup/client-claude/LOCAL-NOTES.md"

echo "7/13 unmanaged directory is backed up before adoption, dropped files removed"
fixture="$TMP_ROOT/unmanaged/repo"; claude="$TMP_ROOT/unmanaged/claude"; codex="$TMP_ROOT/unmanaged/codex"
make_fixture "$fixture"
mkdir -p "$claude/skills/client-claude"
echo 'someone elses copy' > "$claude/skills/client-claude/SKILL.md"
run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/u1.out" 2>&1
grep -Fq 'ai-devops never installed it' "$TMP_ROOT/u1.out" || fail "unmanaged directory not reported"
grep -Fq 'someone elses copy' "$claude/skills-backup/client-claude/SKILL.md" || fail "unmanaged copy not backed up"
# A file we installed and the repo later dropped is removed; unowned files are not.
echo 'x' > "$fixture/skills/claude/client-claude/EXTRA.md"
run_installer "$fixture" "$claude" "$codex" >/dev/null 2>&1
assert_file "$claude/skills/client-claude/EXTRA.md"
rm "$fixture/skills/claude/client-claude/EXTRA.md"
echo 'mine' > "$claude/skills/client-claude/UNOWNED.md"
run_installer "$fixture" "$claude" "$codex" >/dev/null 2>&1
assert_absent "$claude/skills/client-claude/EXTRA.md"
assert_file "$claude/skills/client-claude/UNOWNED.md"

echo "8/13 dry-run previews the classification and writes nothing"
fixture="$TMP_ROOT/preview2/repo"; claude="$TMP_ROOT/preview2/claude"; codex="$TMP_ROOT/preview2/codex"
make_fixture "$fixture"
run_installer "$fixture" "$claude" "$codex" >/dev/null 2>&1
echo 'hand edited' >> "$claude/skills/client-claude/SKILL.md"
printf '%s\n' '---' 'name: client-claude' 'description: preview' '---' \
  > "$fixture/skills/claude/client-claude/SKILL.md"
before="$(find "$claude" -type f -exec sha256sum {} + | sort)"
run_installer "$fixture" "$claude" "$codex" --dry-run >"$TMP_ROOT/p1.out" 2>&1
grep -Fq 'LOCAL EDITS' "$TMP_ROOT/p1.out" || fail "dry-run did not classify the local edit"
grep -Fq 'backup:' "$TMP_ROOT/p1.out" || fail "dry-run did not name the backup path"
after="$(find "$claude" -type f -exec sha256sum {} + | sort)"
[[ "$before" == "$after" ]] || fail "dry-run wrote to disk"
assert_absent "$claude/skills-backup"

echo "9/13 globals: never clobbered without --adopt-globals, backed up with it"
fixture="$TMP_ROOT/globals/repo"; claude="$TMP_ROOT/globals/claude"; codex="$TMP_ROOT/globals/codex"
make_fixture "$fixture"
run_installer "$fixture" "$claude" "$codex" >/dev/null 2>&1
grep -Fq '# test Claude global' "$claude/CLAUDE.md" || fail "global not seeded when absent"
printf '%s\n' '# test Claude global' '## machine-specific section' > "$claude/CLAUDE.md"
run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/g1.out" 2>&1
grep -Fq 'NOT overwriting' "$TMP_ROOT/g1.out" || fail "differing global was not protected"
grep -Fq 'machine-specific section' "$claude/CLAUDE.md" || fail "global was clobbered by default"
run_installer "$fixture" "$claude" "$codex" --adopt-globals --dry-run >"$TMP_ROOT/g2.out" 2>&1
grep -Fq 'machine-specific section' "$claude/CLAUDE.md" || fail "dry-run adopted the global"
assert_absent "$claude/globals-backup"
run_installer "$fixture" "$claude" "$codex" --adopt-globals >"$TMP_ROOT/g3.out" 2>&1
grep -Fq 'machine-specific section' "$claude/globals-backup/CLAUDE.md" || fail "old global not backed up"
grep -Fq 'machine-specific section' "$claude/CLAUDE.md" && fail "--adopt-globals did not replace the global"
grep -Fq 'restore with' "$TMP_ROOT/g3.out" || fail "restore hint missing"

echo "globals: an unmodified older template version is refreshed; a real edit is kept"
fixture="$TMP_ROOT/oldglobal/repo"; claude="$TMP_ROOT/oldglobal/claude"; codex="$TMP_ROOT/oldglobal/codex"
make_fixture "$fixture"
git -C "$fixture" init -q
git -C "$fixture" -c user.name=T -c user.email=t@example.com add -A
git -C "$fixture" -c user.name=T -c user.email=t@example.com commit -qm v1
run_installer "$fixture" "$claude" "$codex" >/dev/null 2>&1
printf '\n---\n\n## Machine facts — testbox\nlocal fact\n' >> "$claude/CLAUDE.md"
cp "$codex/AGENTS.md" "$TMP_ROOT/oldglobal/codex-v1.md"
printf '%s\n' '# test Codex global' 'locally edited line' > "$codex/AGENTS.md"
printf '%s\n' '# test Claude global v2' > "$fixture/templates/system/CLAUDE-global.md"
printf '%s\n' '# test Codex global v2' > "$fixture/templates/system/AGENTS-global-codex.md"
git -C "$fixture" -c user.name=T -c user.email=t@example.com commit -qam v2
run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/og1.out" 2>&1
grep -Fq '# test Claude global v2' "$claude/CLAUDE.md" || fail "unmodified old global was not refreshed"
grep -Fq 'local fact' "$claude/CLAUDE.md" || fail "machine section lost during refresh"
grep -Fq 'local fact' "$claude/globals-backup/CLAUDE.md" || fail "refreshed global not backed up"
grep -Fq 'locally edited line' "$codex/AGENTS.md" || fail "locally edited global was overwritten"
grep -Fq 'NOT overwriting' "$TMP_ROOT/og1.out" || fail "edited global not reported"
run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/og2.out" 2>&1
grep -Fq 'Claude global instructions already up to date (machine section kept).' "$TMP_ROOT/og2.out" \
  || fail "refreshed global with machine section not seen as current"

echo "globals: default ZCode/MiMo roots seed and safely refresh generated templates"
fixture="$TMP_ROOT/client-globals/repo"; profile="$TMP_ROOT/client-globals/profile"
make_fixture "$fixture"
mkdir -p "$profile/.codex" "$profile/.zcode" "$profile/.config/mimocode"
git -C "$fixture" init -q
git -C "$fixture" -c user.name=T -c user.email=t@example.com add -A
git -C "$fixture" -c user.name=T -c user.email=t@example.com commit -qm globals-v1
run_installer_defaults "$fixture" "$profile" "$TMP_ROOT/client-globals/redirected-home" \
  >"$TMP_ROOT/client-globals-seed.out" 2>&1
assert_file "$profile/.claude/CLAUDE.md"
assert_file "$profile/.codex/AGENTS.md"
assert_file "$profile/.zcode/AGENTS.md"
assert_file "$profile/.config/mimocode/AGENTS.md"
grep -Fq '# test ZCode global' "$profile/.zcode/AGENTS.md" || fail 'ZCode global not seeded at default root'
grep -Fq '# test MiMo global' "$profile/.config/mimocode/AGENTS.md" || fail 'MiMo global not seeded at default root'

# The installed machine section is CRLF data owned by the host. Its bytes must
# survive an older-template refresh and a dry-run preview unchanged.
printf '## Machine facts — testbox\r\nlocal fact\r\n' > "$TMP_ROOT/client-globals/machine-tail"
for client_global in "$profile/.zcode/AGENTS.md" "$profile/.config/mimocode/AGENTS.md"; do
  printf '\r\n---\r\n\r\n' >> "$client_global"
  cat "$TMP_ROOT/client-globals/machine-tail" >> "$client_global"
done
printf '%s\n' '# test ZCode global v2' > "$fixture/templates/system/AGENTS-global-zcode.md"
printf '%s\n' '# test MiMo global v2' > "$fixture/templates/system/AGENTS-global-mimo.md"
git -C "$fixture" -c user.name=T -c user.email=t@example.com add -A
git -C "$fixture" -c user.name=T -c user.email=t@example.com commit -qm globals-v2
cp "$profile/.zcode/AGENTS.md" "$TMP_ROOT/client-globals/zcode-before-dry-run"
cp "$profile/.config/mimocode/AGENTS.md" "$TMP_ROOT/client-globals/mimo-before-dry-run"
run_installer_defaults "$fixture" "$profile" "$TMP_ROOT/client-globals/redirected-home" --dry-run \
  >"$TMP_ROOT/client-globals-dry.out" 2>&1
cmp -s "$TMP_ROOT/client-globals/zcode-before-dry-run" "$profile/.zcode/AGENTS.md" || fail 'dry-run changed ZCode global'
cmp -s "$TMP_ROOT/client-globals/mimo-before-dry-run" "$profile/.config/mimocode/AGENTS.md" || fail 'dry-run changed MiMo global'
assert_absent "$profile/.zcode/globals-backup"
assert_absent "$profile/.config/mimocode/globals-backup"
run_installer_defaults "$fixture" "$profile" "$TMP_ROOT/client-globals/redirected-home" \
  >"$TMP_ROOT/client-globals-refresh.out" 2>&1
for client_global in "$profile/.zcode/AGENTS.md" "$profile/.config/mimocode/AGENTS.md"; do
  tail -c "$(wc -c < "$TMP_ROOT/client-globals/machine-tail")" "$client_global" \
    > "$TMP_ROOT/client-globals/actual-tail"
  if ! cmp -s "$TMP_ROOT/client-globals/machine-tail" "$TMP_ROOT/client-globals/actual-tail"; then
    echo "expected machine-tail bytes: $(od -An -tx1 "$TMP_ROOT/client-globals/machine-tail")" >&2
    echo "actual final bytes: $(od -An -tx1 "$TMP_ROOT/client-globals/actual-tail")" >&2
    fail "machine-tail bytes changed in $client_global"
  fi
done
grep -Fq '# test ZCode global v2' "$profile/.zcode/AGENTS.md" || fail 'ZCode managed body not refreshed'
grep -Fq '# test MiMo global v2' "$profile/.config/mimocode/AGENTS.md" || fail 'MiMo managed body not refreshed'

# Changes outside a recognized machine section are not template-managed.
sed -i 's/test ZCode global v2/local ZCode edit/' "$profile/.zcode/AGENTS.md"
sed -i 's/test MiMo global v2/local MiMo edit/' "$profile/.config/mimocode/AGENTS.md"
printf '%s\n' '# test ZCode global v3' > "$fixture/templates/system/AGENTS-global-zcode.md"
printf '%s\n' '# test MiMo global v3' > "$fixture/templates/system/AGENTS-global-mimo.md"
git -C "$fixture" -c user.name=T -c user.email=t@example.com add -A
git -C "$fixture" -c user.name=T -c user.email=t@example.com commit -qm globals-v3
run_installer_defaults "$fixture" "$profile" "$TMP_ROOT/client-globals/redirected-home" \
  >"$TMP_ROOT/client-globals-local-edit.out" 2>&1
grep -Fq 'local ZCode edit' "$profile/.zcode/AGENTS.md" || fail 'unknown ZCode edit was overwritten'
grep -Fq 'local MiMo edit' "$profile/.config/mimocode/AGENTS.md" || fail 'unknown MiMo edit was overwritten'
grep -Fq 'NOT overwriting' "$TMP_ROOT/client-globals-local-edit.out" || fail 'unknown edits were not reported'

echo "globals: absent ZCode/MiMo homes stay absent; explicit roots with spaces work"
fixture="$TMP_ROOT/absent-clients/repo"; profile="$TMP_ROOT/absent-clients/profile"
make_fixture "$fixture"
mkdir -p "$profile/.codex"
run_installer_defaults "$fixture" "$profile" "$TMP_ROOT/absent-clients/redirected-home" >/dev/null 2>&1
assert_absent "$profile/.zcode"
assert_absent "$profile/.config/mimocode"

echo "globals: a missing ZCode template does not stop the MiMo install"
mkdir -p "$profile/.zcode" "$profile/.config/mimocode"
rm "$fixture/templates/system/AGENTS-global-zcode.md"
run_installer_defaults "$fixture" "$profile" "$TMP_ROOT/absent-clients/redirected-home" \
  >"$TMP_ROOT/missing-global.out" 2>&1
grep -Fq 'Missing source for ZCode global instructions' "$TMP_ROOT/missing-global.out" \
  || fail 'missing ZCode template was not reported'
assert_absent "$profile/.zcode/AGENTS.md"
assert_file "$profile/.config/mimocode/AGENTS.md"

fixture="$TMP_ROOT/space-roots/repo"; profile="$TMP_ROOT/space-roots/profile"
zcode="$TMP_ROOT/space-roots/ZCode Home"; mimo="$TMP_ROOT/space-roots/MiMo Home"
make_fixture "$fixture"
mkdir -p "$profile/.codex" "$zcode" "$mimo"
AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE=1 HOME="$TMP_ROOT/space-roots/redirected-home" USERPROFILE="$profile" \
  CLAUDE_HOME= CODEX_HOME= ZCODE_HOME="$zcode" MIMO_HOME="$mimo" \
  AI_INSTALL_LOG="$profile/.cache/ai-devops/install-log.tsv" \
  bash "$fixture/bin/ai-install-skills" >"$TMP_ROOT/space-roots.out" 2>&1
grep -Fq '# test ZCode global' "$zcode/AGENTS.md" || fail 'explicit ZCode root with spaces failed'
grep -Fq '# test MiMo global' "$mimo/AGENTS.md" || fail 'explicit MiMo root with spaces failed'

echo "scoped install preserves all unrelated state"
fixture="$TMP_ROOT/scoped/repo"; claude="$TMP_ROOT/scoped/claude"; codex="$TMP_ROOT/scoped/codex"
make_fixture "$fixture"
export AI_INSTALL_LOG="$TMP_ROOT/scoped/install.tsv"
mkdir -p "$claude/skills/retired" "$codex/skills/retired"
for client_home in "$claude" "$codex"; do
  printf 'retired\n' > "$client_home/skills/retired/SKILL.md"
  touch "$client_home/skills/retired/.ai-devops-managed"
done
printf 'exit 99\n' > "$fixture/bin/ai-git-identity"
snapshot() { (cd "$1" && find . -type f -print0 | sort -z | xargs -0 -r sha256sum); }
before="$(snapshot "$TMP_ROOT/scoped")"
run_installer "$fixture" "$claude" "$codex" --only shared-one --dry-run >/dev/null
[[ "$before" == "$(snapshot "$TMP_ROOT/scoped")" ]] || fail 'scoped dry run wrote files'
for invalid in missing '../shared-one' 'shared-*'; do
  if run_installer "$fixture" "$claude" "$codex" --only shared-one --only "$invalid" >/dev/null 2>&1; then
    fail "accepted invalid selection $invalid"
  fi
  [[ "$before" == "$(snapshot "$TMP_ROOT/scoped")" ]] || fail 'invalid selection wrote files'
done
if run_installer "$fixture" "$claude" "$codex" --only >/dev/null 2>&1; then fail 'accepted missing name'; fi
if run_installer "$fixture" "$claude" "$codex" --only shared-one --adopt-globals >/dev/null 2>&1; then fail 'accepted globals'; fi
# No AI-review approval is required (#2041), but an undeclared fixture task
# still cannot pass the scoped installation gate.
if CLAUDE_HOME="$claude" CODEX_HOME="$codex" bash "$fixture/bin/ai-install-skills" --only shared-one > "$TMP_ROOT/scoped.out" 2>&1; then
  fail 'undeclared scoped installation succeeded'
fi
grep -q 'requires --reviewer-approval' "$TMP_ROOT/scoped.out" && fail 'scoped install still demands reviewer approval'
assert_absent "$claude/skills/shared-one"
assert_absent "$codex/skills/shared-one"
# Reviewed scoped behavior and adversarial gate cases use committed private
# fixtures in test-scoped-skills-install.py; no production gate bypass exists.

echo "10/13 repository-scoped skill lands only in the owning repo"
fixture="$TMP_ROOT/reposcope/repo"; claude="$TMP_ROOT/reposcope/claude"; codex="$TMP_ROOT/reposcope/codex"
clones="$TMP_ROOT/reposcope/clones"
make_fixture "$fixture"
make_demo_clone "$clones"
git -C "$clones/demo-app" -c user.name=Fixture -c user.email=fixture@example.invalid \
  -c commit.gpgSign=false commit -q --allow-empty -m fixture
linked="$TMP_ROOT/reposcope/linked worktree"
git -C "$clones/demo-app" worktree add -q --detach "$linked" HEAD
mkdir -p "$fixture/skills/shared/repo-only-skill"
printf '%s\n' '---' 'name: repo-only-skill' 'description: test' '---' > "$fixture/skills/shared/repo-only-skill/SKILL.md"
printf '%s\n' '{' '  "schema_version": 1,' '  "skills": {' '    "repo-only-skill": ["demo-app"]' '  }' '}' > "$fixture/config/skill-scope.json"
AI_SKILL_CLONE_ROOTS="$clones:$clones/." run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/reposcope.out"
assert_absent "$claude/skills/repo-only-skill"
assert_absent "$codex/skills/repo-only-skill"
assert_file "$clones/demo-app/.claude/skills/repo-only-skill/SKILL.md"
assert_file "$clones/demo-app/.agents/skills/repo-only-skill/SKILL.md"
assert_file "$linked/.claude/skills/repo-only-skill/SKILL.md"
assert_file "$linked/.agents/skills/repo-only-skill/SKILL.md"
for client in repo-claude repo-codex; do
  [[ "$(grep -Fc "repo-only-skill ($client)" "$TMP_ROOT/reposcope.out")" == 2 ]] \
    || fail "expected one $client check per distinct working folder"
done
grep -qxF '.claude/skills/' "$clones/demo-app/.git/info/exclude" || fail "claude skills not excluded from git"
grep -qxF '.agents/skills/' "$clones/demo-app/.git/info/exclude" || fail "codex skills not excluded from git"
grep -Fq 'repo-scoped' "$TMP_ROOT/reposcope.out" || fail "repo-scoped install not reported"

echo "10b/13 nested multi-repo parent receives scoped skills and tracked copy stays untouched"
nested_clones="$TMP_ROOT/nested/clones"
nested_parent="$nested_clones/dflow_plm"
nested_child="$nested_parent/demo-app"
mkdir -p "$nested_child/.agents/skills/repo-only-skill"
git -C "$nested_child" init -q
git -C "$nested_child" remote add origin https://github.com/example/demo-app.git
printf '%s\n' '---' 'name: repo-only-skill' 'description: tracked-upstream' '---' > "$nested_child/.agents/skills/repo-only-skill/SKILL.md"
git -C "$nested_child" -c user.name=Fixture -c user.email=fixture@example.invalid -c commit.gpgSign=false add .agents/skills/repo-only-skill/SKILL.md
git -C "$nested_child" -c user.name=Fixture -c user.email=fixture@example.invalid -c commit.gpgSign=false commit -qm "track repo skill"
AI_SKILL_CLONE_ROOTS="$nested_clones" run_installer "$fixture" "$TMP_ROOT/nested/claude" "$TMP_ROOT/nested/codex" >"$TMP_ROOT/nested.out"
assert_file "$nested_parent/.claude/skills/repo-only-skill/SKILL.md"
assert_file "$nested_parent/.agents/skills/repo-only-skill/SKILL.md"
assert_file "$nested_child/.claude/skills/repo-only-skill/SKILL.md"
grep -Fq 'description: tracked-upstream' "$nested_child/.agents/skills/repo-only-skill/SKILL.md" || fail "git-tracked skill was overwritten"
[[ -z "$(git -C "$nested_child" status --porcelain)" ]] || fail "nested repo working tree is dirty after scoped install"
assert_absent "$nested_clones/.claude/skills/repo-only-skill"

echo "11/13 protected skill in the scope file is rejected"
fixture="$TMP_ROOT/protect/repo"; claude="$TMP_ROOT/protect/claude"; codex="$TMP_ROOT/protect/codex"
make_fixture "$fixture"
printf '%s\n' '{' '  "schema_version": 1,' '  "skills": {' '    "handoff-writer": ["demo-app"]' '  }' '}' > "$fixture/config/skill-scope.json"
if run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/protect.out" 2>&1; then
  fail "protected skill in scope was accepted"
fi
grep -Eqi 'protected' "$TMP_ROOT/protect.out" || fail "protected-scope error missing"
assert_absent "$claude/skills"

echo "12/13 global copy of a repo-scoped skill is quarantined, not deleted"
fixture="$TMP_ROOT/quar/repo"; claude="$TMP_ROOT/quar/claude"; codex="$TMP_ROOT/quar/codex"
clones="$TMP_ROOT/quar/clones"
make_fixture "$fixture"
make_demo_clone "$clones"
mkdir -p "$fixture/skills/shared/repo-only-skill"
printf '%s\n' '---' 'name: repo-only-skill' 'description: test' '---' > "$fixture/skills/shared/repo-only-skill/SKILL.md"
# Seed a previously global install of the same skill.
for home in "$claude" "$codex"; do
  mkdir -p "$home/skills/repo-only-skill"
  echo 'old global copy' > "$home/skills/repo-only-skill/SKILL.md"
  : > "$home/skills/repo-only-skill/.ai-devops-managed"
done
printf '%s\n' '{' '  "schema_version": 1,' '  "skills": {' '    "repo-only-skill": ["demo-app"]' '  }' '}' > "$fixture/config/skill-scope.json"
AI_SKILL_CLONE_ROOTS="$clones" run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/quar.out"
for home in "$claude" "$codex"; do
  assert_absent "$home/skills/repo-only-skill"
  assert_file "$home/skills-quarantine/repo-only-skill/SKILL.md"
  grep -Fq 'old global copy' "$home/skills-quarantine/repo-only-skill/SKILL.md" || fail "quarantined copy lost content"
done
assert_file "$clones/demo-app/.claude/skills/repo-only-skill/SKILL.md"

echo "12b/13 all-scoped source still quarantines old global copies (Windows parity)"
fixture="$TMP_ROOT/allscoped/repo"; claude="$TMP_ROOT/allscoped/claude"; codex="$TMP_ROOT/allscoped/codex"
clones="$TMP_ROOT/allscoped/clones"
make_fixture "$fixture"
make_demo_clone "$clones"
for home in "$claude" "$codex"; do
  mkdir -p "$home/skills/shared-one"
  echo 'old global copy' > "$home/skills/shared-one/SKILL.md"
  : > "$home/skills/shared-one/.ai-devops-managed"
done
printf '%s\n' '{' '  "schema_version": 1,' '  "skills": {' \
  '    "client-claude": ["demo-app"],' '    "client-codex": ["demo-app"],' \
  '    "shared-one": ["demo-app"],' '    "synology-sharesync-triage": ["demo-app"]' \
  '  }' '}' > "$fixture/config/skill-scope.json"
AI_SKILL_CLONE_ROOTS="$clones" run_installer "$fixture" "$claude" "$codex" >"$TMP_ROOT/allscoped.out" 2>&1 \
  || { cat "$TMP_ROOT/allscoped.out"; fail "all-scoped install failed"; }
grep -Fq 'skipping orphan pruning' "$TMP_ROOT/allscoped.out" && fail "all-scoped source skipped pruning"
for home in "$claude" "$codex"; do
  assert_absent "$home/skills/shared-one"
  assert_file "$home/skills-quarantine/shared-one/SKILL.md"
done

echo "13/13 repo-scoped dry-run writes nothing and reports the planned move"
fixture="$TMP_ROOT/repodry/repo"; claude="$TMP_ROOT/repodry/claude"; codex="$TMP_ROOT/repodry/codex"
clones="$TMP_ROOT/repodry/clones"
make_fixture "$fixture"
make_demo_clone "$clones"
mkdir -p "$fixture/skills/shared/repo-only-skill"
printf '%s\n' '---' 'name: repo-only-skill' 'description: test' '---' > "$fixture/skills/shared/repo-only-skill/SKILL.md"
for home in "$claude" "$codex"; do
  mkdir -p "$home/skills/repo-only-skill"
  echo 'old global copy' > "$home/skills/repo-only-skill/SKILL.md"
  : > "$home/skills/repo-only-skill/.ai-devops-managed"
done
printf '%s\n' '{' '  "schema_version": 1,' '  "skills": {' '    "repo-only-skill": ["demo-app"]' '  }' '}' > "$fixture/config/skill-scope.json"
snapshot() { (cd "$1" && find . -type f -print0 | sort -z | xargs -0 -r sha256sum); }
before="$(snapshot "$TMP_ROOT/repodry")"
AI_SKILL_CLONE_ROOTS="$clones" run_installer "$fixture" "$claude" "$codex" --dry-run >"$TMP_ROOT/repodry.out"
after="$(snapshot "$TMP_ROOT/repodry")"
[[ "$before" == "$after" ]] || fail "repo-scoped dry-run wrote files"
grep -Fq 'repo-scoped repo-only-skill' "$TMP_ROOT/repodry.out" || fail "repo-scoped plan not reported"
grep -Fq 'repo-only-skill' "$TMP_ROOT/repodry.out" || fail "scoped skill name missing from dry-run"
assert_absent "$clones/demo-app/.claude/skills/repo-only-skill"
assert_file "$claude/skills/repo-only-skill/SKILL.md"

# The protected scoped host route is currently qualified on Linux with flock.
if [[ "$(uname -s)" == Linux ]]; then
  python3 "$REPO_ROOT/tests/test-scoped-skills-install.py" || exit 1
fi
echo "PASS: ai-install-skills"

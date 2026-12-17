#!/usr/bin/env bash
# Offline tests for bin/ai-adopt-globals.
#
# The behaviour that matters is NOT "did it exit 0" — it is:
#   * a machine section is detected, saved, and restored byte-identically;
#   * a machine with no machine section is handled without inventing one;
#   * an undetectable boundary never causes a silent guess;
#   * the installed body ends up exactly equal to the repo template.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT
export ZCODE_HOME= MIMO_HOME= ANTIGRAVITY_HOME=

fail() { echo "FAIL: $*" >&2; exit 1; }

TEMPLATE_CLAUDE=$'# Global rules\n\nBody line one.\nBody line two.\n'
TEMPLATE_CODEX=$'# Codex global rules\n\nCodex body.\n'
TEMPLATE_ZCODE=$'# ZCode global rules\n\nZCode body.\n'
TEMPLATE_MIMO=$'# MiMo global rules\n\nMiMo body.\n'
SECTION_CLAUDE=$'## testbox — dev machine (machine-specific; not from the hub template)\n\n- A fact that exists nowhere else.\n- Another one.\n'
SECTION_CODEX=$'# Machine facts — testbox\n\n- Codex-side machine fact.\n'
SECTION_ZCODE=$'# Machine atlas — testbox\r\n\r\n- ZCode reads this only on this box.'

make_fixture() {
  local fixture=$1
  mkdir -p "$fixture/bin" "$fixture/templates/system" "$fixture/config" \
           "$fixture/skills/shared/shared-one"
  cp "$REPO_ROOT/bin/ai-install-skills" "$fixture/bin/ai-install-skills"
  mkdir -p "$fixture/tools/lib" && cp "$REPO_ROOT/tools/lib/"{globals-common,path-identity}.sh "$fixture/tools/lib/"
  cp "$REPO_ROOT/bin/ai-adopt-globals"  "$fixture/bin/ai-adopt-globals"
  cp "$REPO_ROOT/config/retired-skills.txt" "$fixture/config/retired-skills.txt"
  printf '%s\n' '---' 'name: shared-one' 'description: test' '---' \
    > "$fixture/skills/shared/shared-one/SKILL.md"
  printf '%s' "$TEMPLATE_CLAUDE" > "$fixture/templates/system/CLAUDE-global.md"
  printf '%s' "$TEMPLATE_CODEX"  > "$fixture/templates/system/AGENTS-global-codex.md"
  printf '%s' "$TEMPLATE_ZCODE"  > "$fixture/templates/system/AGENTS-global-zcode.md"
  printf '%s' "$TEMPLATE_MIMO"   > "$fixture/templates/system/AGENTS-global-mimo.md"
  cp "$REPO_ROOT/templates/system/AGENTS-global-antigravity.md" \
    "$fixture/templates/system/AGENTS-global-antigravity.md"
}

run_adopt() {
  local fixture=$1 claude_home=$2 codex_home=$3 zcode_home=$4 mimo_home=$5; shift 5
  mkdir -p "$claude_home" "$codex_home" "$zcode_home" "$mimo_home"
  AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE=1 HOME="$BASE_BACKUP_HOME" USERPROFILE= \
  CLAUDE_HOME="$claude_home" CODEX_HOME="$codex_home" ZCODE_HOME="$zcode_home" MIMO_HOME="$mimo_home" \
    bash "$fixture/bin/ai-adopt-globals" "$@" 2>&1
}

# The script derives the machine name from `hostname`. Put a stub first on PATH
# so the fixture headings are recognisable on any real machine.
BASE_BACKUP_HOME="$TMP_ROOT/fakehome"
mkdir -p "$BASE_BACKUP_HOME"
STUB_BIN="$TMP_ROOT/stub-bin"
mkdir -p "$STUB_BIN"
printf '%s\n' '#!/usr/bin/env bash' 'echo testbox' > "$STUB_BIN/hostname"
chmod +x "$STUB_BIN/hostname"
export PATH="$STUB_BIN:$PATH"

echo "1/13 machine section is detected, saved and restored byte-identically"
fixture="$TMP_ROOT/keep/repo"; claude="$TMP_ROOT/keep/claude"; codex="$TMP_ROOT/keep/codex"; zcode="$TMP_ROOT/keep/zcode"; mimo="$TMP_ROOT/keep/mimo"
make_fixture "$fixture"; mkdir -p "$claude" "$codex" "$zcode" "$mimo"
printf '%s\n---\n\n%s' "$TEMPLATE_CLAUDE" "$SECTION_CLAUDE" > "$claude/CLAUDE.md"
printf '%s\n---\n\n%s' "$TEMPLATE_CODEX"  "$SECTION_CODEX"  > "$codex/AGENTS.md"
output="$(run_adopt "$fixture" "$claude" "$codex" "$zcode" "$mimo")" || fail "adopt exited non-zero: $output"
grep -Fq 'machine section restored and diffs CLEAN' <<<"$output" \
  || fail "no clean-restore line: $output"
grep -Fq 'A fact that exists nowhere else.' "$claude/CLAUDE.md" \
  || fail "Claude machine section lost"
grep -Fq 'Codex-side machine fact.' "$codex/AGENTS.md" \
  || fail "Codex machine section lost"
grep -Fq 'Body line two.' "$claude/CLAUDE.md" || fail "repo body not installed"

echo "2/13 installed body equals the repo template exactly"
grep -Fq 'installed body matches the repo template exactly' <<<"$output" \
  || fail "body verification did not run or did not pass: $output"

echo "3/13 a machine with no machine section is handled without inventing one"
fixture="$TMP_ROOT/none/repo"; claude="$TMP_ROOT/none/claude"; codex="$TMP_ROOT/none/codex"; zcode="$TMP_ROOT/none/zcode"; mimo="$TMP_ROOT/none/mimo"
make_fixture "$fixture"; mkdir -p "$claude" "$codex" "$zcode" "$mimo"
printf '%s\nAn old locally-edited line.\n' "$TEMPLATE_CLAUDE" > "$claude/CLAUDE.md"
printf '%s' "$TEMPLATE_CODEX" > "$codex/AGENTS.md"
output="$(run_adopt "$fixture" "$claude" "$codex" "$zcode" "$mimo")" || fail "adopt exited non-zero: $output"
grep -Fq 'no machine section found' <<<"$output" || fail "did not report the absent section: $output"
grep -Fq 'An old locally-edited line.' <<<"$output" \
  || fail "did not show the tail so a human can judge it: $output"
grep -Fq 'nothing to re-append' <<<"$output" || fail "did not say it appended nothing: $output"
diff "$claude/CLAUDE.md" "$fixture/templates/system/CLAUDE-global.md" >/dev/null \
  || fail "installed global is not exactly the template when there is no section"

echo "4/13 --dry-run changes nothing"
fixture="$TMP_ROOT/dry/repo"; claude="$TMP_ROOT/dry/claude"; codex="$TMP_ROOT/dry/codex"; zcode="$TMP_ROOT/dry/zcode"; mimo="$TMP_ROOT/dry/mimo"
make_fixture "$fixture"; mkdir -p "$claude" "$codex" "$zcode" "$mimo"
printf '%s\n---\n\n%s' "$TEMPLATE_CLAUDE" "$SECTION_CLAUDE" > "$claude/CLAUDE.md"
before="$(cat "$claude/CLAUDE.md")"
output="$(run_adopt "$fixture" "$claude" "$codex" "$zcode" "$mimo" --dry-run)" || fail "dry-run exited non-zero: $output"
grep -Fq 'Nothing was changed.' <<<"$output" || fail "dry-run did not say so: $output"
[[ "$(cat "$claude/CLAUDE.md")" == "$before" ]] || fail "dry-run modified the global"
[[ ! -d "$claude/skills" ]] || fail "dry-run installed skills"

echo "5/13 originals are always recoverable"
fixture="$TMP_ROOT/backup/repo"; claude="$TMP_ROOT/backup/claude"; codex="$TMP_ROOT/backup/codex"
home="$TMP_ROOT/backup/home"
make_fixture "$fixture"; mkdir -p "$claude" "$codex" "$home"
printf '%s\n---\n\n%s' "$TEMPLATE_CLAUDE" "$SECTION_CLAUDE" > "$claude/CLAUDE.md"
printf '%s' "$TEMPLATE_CODEX" > "$codex/AGENTS.md"
AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE=1 HOME="$home" USERPROFILE= \
  CLAUDE_HOME="$claude" CODEX_HOME="$codex" \
  bash "$fixture/bin/ai-adopt-globals" >/dev/null 2>&1 || fail "adopt exited non-zero"
found="$(find "$home/.ai-globals-backup" -name 'Claude-BEFORE.md' | head -n 1)"
[[ -n "$found" ]] || fail "no timestamped backup of the original Claude global"
grep -Fq 'A fact that exists nowhere else.' "$found" || fail "backup does not hold the original"

echo "6/13 an interleaved tail keeps machine facts and drops re-synced template blocks"
# This is albt16's real shape: machine atlas, a local standing addition, then
# several blocks pasted in by earlier template syncs whose text the repo
# template now carries. Note the atlas heading names OTHER machines, so hostname
# matching alone would report "no machine section" on a file that has one.
fixture="$TMP_ROOT/interleaved/repo"; claude="$TMP_ROOT/interleaved/claude"; codex="$TMP_ROOT/interleaved/codex"
make_fixture "$fixture"; mkdir -p "$claude" "$codex"
printf '%s\n' '# Codex global rules' '' 'Codex body.' '' \
  '# Machine atlas - 916 ("916-alien") and t16 and 4837 - Windows 11 dev machines' '' \
  '- dflow working copies live on D: here.' '' \
  '# Local standing addition retained from previous AGENTS.md' '' \
  '## Host changes route through Ansible' '' \
  '- Never hand-edit the box.' '' \
  '## Production infrastructure safety (absolute rule - added from ai-devops template sync)' '' \
  '- Duplicated safety text the template already carries.' '' \
  '# Response Style' '' \
  '## Rules' '' \
  '- A sub-section of a block the template owns.' \
  > "$codex/AGENTS.md"
printf '%s\n' '# Codex global rules' '' 'Codex body.' '' '# Response Style' '' 'Talk plainly.' \
  > "$fixture/templates/system/AGENTS-global-codex.md"
interleaved_home="$TMP_ROOT/interleaved/home"; mkdir -p "$interleaved_home"
output="$(AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE=1 HOME="$interleaved_home" USERPROFILE= \
  CLAUDE_HOME="$claude" CODEX_HOME="$codex" \
  bash "$fixture/bin/ai-adopt-globals" 2>&1)" || fail "adopt exited non-zero: $output"
grep -Fq 'KEPT:    # Machine atlas' <<<"$output" || fail "machine atlas not kept: $output"
grep -Fq 'KEPT:    # Local standing addition' <<<"$output" || fail "local addition not kept: $output"
grep -Fq 'KEPT:    ## Host changes route through Ansible' <<<"$output" || fail "local sub-section not kept"
grep -Fq 'DROPPED (declares itself a template sync): ## Production infrastructure safety' <<<"$output" \
  || fail "self-declared template sync not dropped: $output"
grep -Fq 'DROPPED (the hub template now owns this heading): # Response Style' <<<"$output" \
  || fail "template-owned heading not dropped: $output"
grep -Fq 'dflow working copies live on D: here.' "$codex/AGENTS.md" || fail "machine fact lost"
grep -Fq 'Never hand-edit the box.' "$codex/AGENTS.md" || fail "local standing addition lost"
grep -Fq 'Duplicated safety text' "$codex/AGENTS.md" && fail "re-synced template block was re-appended"
grep -Fq 'A sub-section of a block the template owns.' "$codex/AGENTS.md" \
  && fail "sub-section of a dropped heading was re-appended"

echo "7/13 a dropped block is still recoverable in the backup"
found="$(find "$interleaved_home/.ai-globals-backup" -name 'Codex-BEFORE.md' | head -n 1)"
[[ -n "$found" ]] || fail "no backup of the original Codex global"
grep -Fq 'Duplicated safety text' "$found" || fail "backup does not hold the dropped block"

echo "8/13 an old installed sync skill adopts globals on its first post-pull install"
fixture="$TMP_ROOT/bootstrap/repo"; claude="$TMP_ROOT/bootstrap/claude"; codex="$TMP_ROOT/bootstrap/codex"
home="$TMP_ROOT/bootstrap/home"
make_fixture "$fixture"
mkdir -p "$fixture/skills/shared/sync-dotfiles" "$claude/skills/sync-dotfiles" "$codex" "$home"
printf '%s\n' '---' 'name: sync-dotfiles' 'description: current test skill' '---' \
  'Run bin/ai-adopt-globals during every sync.' \
  > "$fixture/skills/shared/sync-dotfiles/SKILL.md"
printf '%s\n' '---' 'name: sync-dotfiles' 'description: old test skill' '---' \
  'Run bin/ai-install-skills during every sync.' \
  > "$claude/skills/sync-dotfiles/SKILL.md"
: > "$claude/skills/sync-dotfiles/.ai-devops-managed"
printf '%s\n' '# Old Claude global' 'stale body' > "$claude/CLAUDE.md"
printf '%s\n' '# Old Codex global' 'stale body' > "$codex/AGENTS.md"
output="$(AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE=1 HOME="$home" USERPROFILE= \
  CLAUDE_HOME="$claude" CODEX_HOME="$codex" \
  bash "$fixture/bin/ai-install-skills" 2>&1)" || fail "bootstrap install failed: $output"
grep -Fq 'First-sync bridge: adopting current global instructions safely.' <<<"$output" \
  || fail "first-sync bridge did not run: $output"
diff "$claude/CLAUDE.md" "$fixture/templates/system/CLAUDE-global.md" >/dev/null \
  || fail "first-sync bridge did not adopt the Claude global"
diff "$codex/AGENTS.md" "$fixture/templates/system/AGENTS-global-codex.md" >/dev/null \
  || fail "first-sync bridge did not adopt the Codex global"
for optional_home in "$home/.zcode" "$home/.config/mimocode" "$home/.gemini/config"; do
  [[ ! -e "$optional_home" ]] || fail "first-sync bridge created an absent client home"
done
output="$(AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE=1 HOME="$home" USERPROFILE= \
  CLAUDE_HOME="$claude" CODEX_HOME="$codex" \
  bash "$fixture/bin/ai-install-skills" 2>&1)" || fail "second install failed: $output"
grep -Fq 'First-sync bridge:' <<<"$output" && fail "one-time bridge ran again"

# Refresh an existing Antigravity home, including an older managed guide.
agy="$home/.gemini/config"
mkdir -p "$agy"
for revision in first updated; do
  echo "$revision" >> "$fixture/skills/shared/shared-one/SKILL.md"
  output="$(AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE=1 HOME="$home" USERPROFILE= \
    CLAUDE_HOME="$claude" CODEX_HOME="$codex" ANTIGRAVITY_HOME="$agy" \
    bash "$fixture/bin/ai-install-skills" 2>&1)" || fail "Antigravity refresh failed: $output"
  cmp "$fixture/skills/shared/shared-one/SKILL.md" "$agy/skills/shared-one/SKILL.md" || fail "stale Antigravity skill"
done

echo "9/13 an existing ZCode global is refreshed from a changed template, machine section kept"
# 4837's shape: the file exists with a STALE body plus a machine section, and
# the repo template has moved on. Refreshing must replace the body, keep the
# section byte-identically, and still exit 0 (issue #810: it used to exit 1 and
# leave the stale body in place).
fixture="$TMP_ROOT/zrefresh/repo"; claude="$TMP_ROOT/zrefresh/claude"; codex="$TMP_ROOT/zrefresh/codex"
zcode="$TMP_ROOT/zrefresh/zcode"; mimo="$TMP_ROOT/zrefresh/mimo"
make_fixture "$fixture"; mkdir -p "$claude" "$codex" "$zcode" "$mimo"
printf '%s\n' '# ZCode global rules (STALE)' '' 'Old body naming u2giants/shared-db.' \
  > "$zcode/AGENTS.md"
printf '\n---\n\n%s' "$SECTION_ZCODE" >> "$zcode/AGENTS.md"
printf '%s\n---\n\n%s' "$TEMPLATE_CLAUDE" "$SECTION_CLAUDE" > "$claude/CLAUDE.md"
printf '%s' "$TEMPLATE_CODEX" > "$codex/AGENTS.md"
output="$(run_adopt "$fixture" "$claude" "$codex" "$zcode" "$mimo" --dry-run)" \
  || fail "dry-run exited non-zero: $output"
grep -Fq 'STALE' "$zcode/AGENTS.md" || fail "dry-run touched the ZCode global"
output="$(run_adopt "$fixture" "$claude" "$codex" "$zcode" "$mimo")" \
  || fail "adopt exited non-zero with a stale existing ZCode global: $output"
grep -Fq 'ZCode: refreshed existing' <<<"$output" || fail "no refresh announcement: $output"
grep -Fq 'ZCode reads this only on this box.' "$zcode/AGENTS.md" || fail "ZCode machine section lost"
grep -Fq 'STALE' "$zcode/AGENTS.md" && fail "stale ZCode body survived the refresh"
grep -Fq 'ZCode body.' "$zcode/AGENTS.md" || fail "template body not installed for ZCode"
cmp -s <(printf '%s\n---\n\n%s' "$TEMPLATE_ZCODE" "$SECTION_ZCODE") "$zcode/AGENTS.md" \
  || { od -c "$zcode/AGENTS.md" | tail -n 8 >&2; printf '%s\n' "$output" | tail -n 20 >&2
       fail "ZCode's CRLF machine section or unterminated last line changed"; }
# run_adopt pins HOME to the shared fake home, so the timestamped backup lands
# there — and only this test ever writes a ZCode-BEFORE.md.
found="$(find "$BASE_BACKUP_HOME/.ai-globals-backup" -name 'ZCode-BEFORE.md' | head -n 1)"
[[ -n "$found" ]] || fail "no backup of the original ZCode global"
grep -Fq 'Old body naming u2giants/shared-db.' "$found" || fail "backup does not hold the stale original"

echo "10/13 an existing MiMo global with no machine section is refreshed, not failed"
# The exact 4837 failure: no machine section at all, so the only defence was
# the body-verification exit 1. Now the refresh happens first and the body
# verification passes.
fixture="$TMP_ROOT/mrefresh/repo"; claude="$TMP_ROOT/mrefresh/claude"; codex="$TMP_ROOT/mrefresh/codex"
zcode="$TMP_ROOT/mrefresh/zcode"; mimo="$TMP_ROOT/mrefresh/mimo"
make_fixture "$fixture"; mkdir -p "$claude" "$codex" "$zcode" "$mimo"
printf '%s\n' '# MiMo global rules (STALE)' '' 'Old body naming u2giants/shared-db.' \
  > "$mimo/AGENTS.md"
printf '%s\n---\n\n%s' "$TEMPLATE_CLAUDE" "$SECTION_CLAUDE" > "$claude/CLAUDE.md"
printf '%s' "$TEMPLATE_CODEX" > "$codex/AGENTS.md"
output="$(run_adopt "$fixture" "$claude" "$codex" "$zcode" "$mimo")" \
  || fail "adopt exited non-zero with a stale existing MiMo global: $output"
grep -Fq 'MiMo: refreshed existing' <<<"$output" || fail "no refresh announcement: $output"
grep -Fq 'STALE' "$mimo/AGENTS.md" && fail "stale MiMo body survived the refresh"
grep -Fq 'MiMo body.' "$mimo/AGENTS.md" || fail "template body not installed for MiMo"
diff "$mimo/AGENTS.md" "$fixture/templates/system/AGENTS-global-mimo.md" >/dev/null \
  || fail "refreshed MiMo global is not exactly the template"

echo "11/13 --check reports drift with the machine section stripped, then clean after adopt (#1881)"
fixture="$TMP_ROOT/check/repo"; claude="$TMP_ROOT/check/claude"; codex="$TMP_ROOT/check/codex"
zcode="$TMP_ROOT/check/zcode"; mimo="$TMP_ROOT/check/mimo"
make_fixture "$fixture"; mkdir -p "$claude" "$codex" "$zcode" "$mimo"
printf '%s\n---\n\n%s' "$TEMPLATE_CLAUDE" "$SECTION_CLAUDE" > "$claude/CLAUDE.md"
printf '%s\nA stale line.\n\n---\n\n%s' "$TEMPLATE_CODEX" "$SECTION_CODEX" > "$codex/AGENTS.md"
output="$(run_adopt "$fixture" "$claude" "$codex" "$zcode" "$mimo" --check)" \
  && fail "--check passed a drifted Codex global: $output"
grep -Fq 'Claude: CLEAN' <<<"$output" || fail "machine section counted as drift: $output"
grep -Fq 'Codex: DRIFT' <<<"$output" || fail "Codex drift not reported: $output"
grep -Fq 'A stale line.' "$codex/AGENTS.md" || fail "--check wrote to the installed global"
run_adopt "$fixture" "$claude" "$codex" "$zcode" "$mimo" >/dev/null || fail "adopt failed"
output="$(run_adopt "$fixture" "$claude" "$codex" "$zcode" "$mimo" --check)" \
  || fail "--check still reports drift after adopt: $output"

echo "12/13 Entire trial ended notice installed and machine section preserved"
fixture="$TMP_ROOT/entire-adoption/repo"
clients="$TMP_ROOT/entire adoption/client homes"
claude="$clients/Claude Home"; codex="$clients/Codex Home"
zcode="$clients/ZCode Home"; mimo="$clients/MiMo Home"
make_fixture "$fixture"
cp "$REPO_ROOT/templates/system/CLAUDE-global.md" "$fixture/templates/system/CLAUDE-global.md"
cp "$REPO_ROOT/templates/system/AGENTS-global-codex.md" "$fixture/templates/system/AGENTS-global-codex.md"
cp "$REPO_ROOT/templates/system/AGENTS-global-zcode.md" "$fixture/templates/system/AGENTS-global-zcode.md"
cp "$REPO_ROOT/templates/system/AGENTS-global-mimo.md" "$fixture/templates/system/AGENTS-global-mimo.md"
git -C "$fixture" init -q
git -C "$fixture" add templates/system/AGENTS-global-codex.md
git -C "$fixture" -c user.name=fixture -c user.email=fixture@example.invalid \
  -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm 'Recognized Codex template'
mkdir -p "$claude" "$codex" "$zcode" "$mimo"
sed 's/$/\r/' "$fixture/templates/system/AGENTS-global-codex.md" > "$codex/AGENTS.md"
printf '\r\n---\r\n\r\n## Machine facts — synthetic adoption fixture\r\n\r\n- Preserve this machine-only sentinel byte for byte.\r\n' \
  >> "$codex/AGENTS.md"
codex_machine_line="$(grep -an '^## Machine facts' "$codex/AGENTS.md" | cut -d: -f1)"
[[ -n "$codex_machine_line" ]] || fail "fixture did not create the Codex machine section"
sed -n "${codex_machine_line},\$p" "$codex/AGENTS.md" > "$TMP_ROOT/adoption-machine-before"

sentinel_files=(
  "$claude/capture-config.sentinel"
  "$codex/capture-config.sentinel"
  "$zcode/capture-config.sentinel"
  "$mimo/capture-config.sentinel"
)
sentinel_hashes=()
for i in "${!sentinel_files[@]}"; do
  printf 'client_%s_capture_enabled = false\n' "$i" > "${sentinel_files[$i]}"
  sentinel_hashes[$i]="$(sha256sum "${sentinel_files[$i]}" | awk '{print $1}')"
done

output="$(run_adopt "$fixture" "$claude" "$codex" "$zcode" "$mimo")" \
  || fail "Entire adoption fixture failed: $output"
for global_file in "$claude/CLAUDE.md" "$codex/AGENTS.md" "$zcode/AGENTS.md" "$mimo/AGENTS.md"; do
  grep -qF '## Entire trial ended (#2022)' "$global_file" \
    || fail "$(basename "$(dirname "$global_file")") global lacks the Entire ended notice"
done
codex_machine_line="$(grep -an '^## Machine facts' "$codex/AGENTS.md" | cut -d: -f1)"
sed -n "${codex_machine_line},\$p" "$codex/AGENTS.md" > "$TMP_ROOT/adoption-machine-after"
cmp -s "$TMP_ROOT/adoption-machine-before" "$TMP_ROOT/adoption-machine-after" \
  || fail "Codex machine section changed during Entire policy adoption"
for i in "${!sentinel_files[@]}"; do
  after_hash="$(sha256sum "${sentinel_files[$i]}" | awk '{print $1}')"
  [[ "$after_hash" == "${sentinel_hashes[$i]}" ]] \
    || fail "synthetic capture-off config changed for client $i"
done

echo "13/13 chained linked entrypoint finds repo templates from an unrelated cwd"
LINK_HOME="$TMP_ROOT/linked-home"
mkdir -p "$TMP_ROOT/link-one/bin" "$TMP_ROOT/link-two" "$TMP_ROOT/unrelated" \
         "$LINK_HOME/.claude" "$LINK_HOME/.codex" "$LINK_HOME/.zcode" "$LINK_HOME/.config/mimocode"
if ln -s "$REPO_ROOT/bin/ai-adopt-globals" "$TMP_ROOT/link-two/ai-adopt-globals" &&
   ln -s ../../link-two/ai-adopt-globals "$TMP_ROOT/link-one/bin/ai-adopt-globals" &&
   [[ -L "$TMP_ROOT/link-one/bin/ai-adopt-globals" && -L "$TMP_ROOT/link-two/ai-adopt-globals" ]]; then
  cp "$REPO_ROOT/templates/system/CLAUDE-global.md" "$LINK_HOME/.claude/CLAUDE.md"
  cp "$REPO_ROOT/templates/system/AGENTS-global-codex.md" "$LINK_HOME/.codex/AGENTS.md"
  cp "$REPO_ROOT/templates/system/AGENTS-global-zcode.md" "$LINK_HOME/.zcode/AGENTS.md"
  cp "$REPO_ROOT/templates/system/AGENTS-global-mimo.md" "$LINK_HOME/.config/mimocode/AGENTS.md"
  output="$(cd "$TMP_ROOT/unrelated" && env HOME="$LINK_HOME" USERPROFILE= \
    CLAUDE_HOME="$LINK_HOME/.claude" CODEX_HOME="$LINK_HOME/.codex" \
    ZCODE_HOME="$LINK_HOME/.zcode" MIMO_HOME="$LINK_HOME/.config/mimocode" \
    "$TMP_ROOT/link-one/bin/ai-adopt-globals" --check 2>&1)" \
    || fail "linked --check failed from unrelated cwd: $output"
  for label in Claude Codex ZCode MiMo; do
    grep -Fq "$label: CLEAN" <<<"$output" || fail "linked --check did not report $label CLEAN: $output"
  done
else
  echo "SKIP: linked --check fixture requires actual symlink support"
fi

echo "ALL TESTS PASSED"

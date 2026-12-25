#!/usr/bin/env bash
# Proves ordinary Windows selection is fail-closed and preserves suite failures.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
SUITES="$TMP/suites"; mkdir -p "$SUITES"
MANIFEST="$TMP/manifest.json"
pass=0; fail=0
ok() { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1" >&2; }
check() {
  if eval "$2" >/dev/null 2>&1; then ok "$1"
  else
    bad "$1"
    [ "$#" -lt 3 ] || cat "$3" >&2
  fi
}
run() { AI_TEST_SUITE_DIR="$SUITES" AI_CI_SUITE_MANIFEST="$MANIFEST" AI_CI_SUITE_DIR="$CONFIGS" bash "$ROOT/tests/test-all.sh" "$@"; }

help="$(bash "$ROOT/tests/test-all.sh" --help)"
check 'help lists the guarded reviewer exclusion and list mode' \
  "printf '%s' \"\$help\" | grep -q -- '--exclude-reviewer-safety' && printf '%s' \"\$help\" | grep -q -- '--list'"

printf '#!/usr/bin/env bash\nexit 0\n' >"$SUITES/test-linux-only.sh"
printf '#!/usr/bin/env bash\nexit 17\n' >"$SUITES/test-windows-defect.sh"
# Per-suite manifest files (#1001): the global file declares the section-less
# slim shape; membership lives in each suite's own file.
CONFIGS="$TMP/ci-suites"; mkdir -p "$CONFIGS"
printf '%s\n' '{"windows_offline_section_count":0}' >"$MANIFEST"
printf '%s\n' '{"kind":"bash","windows":["offline"]}' >"$CONFIGS/test-linux-only.sh.json"
printf '%s\n' '{"kind":"bash","windows":["offline","reviewer-safety"]}' >"$CONFIGS/test-windows-defect.sh.json"
chmod +x "$SUITES"/*.sh

listed="$(run --windows-offline --list 2>"$TMP/list.err")"; list_rc=$?
if [ "$list_rc" -eq 0 ] && [ "$(printf '%s\n' "$listed" | grep -c '^test-')" -eq 2 ]; then
  ok 'ordinary Windows selection contains every declared suite'
else
  printf '       rc=%s got=%q error=%s\n' "$list_rc" "$listed" "$(cat "$TMP/list.err")" >&2
  bad 'ordinary Windows selection contains every declared suite'
fi
omitted="$(run --windows-offline --exclude-reviewer-safety --list 2>"$TMP/omit.err")"; omitted_rc=$?
if [ "$omitted_rc" -eq 0 ] && [ "$(printf '%s\n' "$omitted" | tail -1)" = 'test-linux-only.sh' ] &&
   ! printf '%s\n' "$omitted" | grep -q '^test-windows-defect.sh$'; then
  ok 'hosted split omits exactly the reviewer-owned suite'
else
  bad 'hosted split omits exactly the reviewer-owned suite'
fi
run --windows-offline >/dev/null 2>&1; selected_rc=$?
check 'an injected Windows-suite defect fails the selected run' '[ "$selected_rc" -ne 0 ]'
run --windows-offline --exclude-reviewer-safety >/dev/null 2>&1; split_rc=$?
check 'the hosted split passes only because fallback owns the injected reviewer defect' '[ "$split_rc" -eq 0 ]'
run >/dev/null 2>&1; complete_rc=$?
check 'the unchanged no-argument complete run still sees the defect' '[ "$complete_rc" -ne 0 ]'

rm -f "$CONFIGS/test-linux-only.sh.json" "$CONFIGS/test-windows-defect.sh.json"
printf '%s\n' '{"kind":"bash","windows":["offline"]}' >"$CONFIGS/test-missing.sh.json"
run --windows-offline --list >/dev/null 2>&1; stale_rc=$?
check 'a stale Windows mapping fails instead of dropping coverage' '[ "$stale_rc" -eq 2 ]'
rm -f "$CONFIGS/test-missing.sh.json"

# A duplicate Windows assignment is unrepresentable in the per-suite layout
# (exactly one file per suite, one windows membership list per file), so the
# old duplicate-array case is covered by the loader's duplicate-tag refusal
# in tests/test-ci-suite-loader.sh instead.

printf '%s\n' '{"kind":"bash","windows":["offline"]}' >"$CONFIGS/test-linux-only.sh.json"
run --exclude-reviewer-safety --list >/dev/null 2>&1; unsafe_rc=$?
check 'reviewer exclusion without Windows lane context fails closed' '[ "$unsafe_rc" -eq 2 ]'

rm -f "$CONFIGS/test-linux-only.sh.json"
run --windows-offline --exclude-reviewer-safety --list >/dev/null 2>&1; missing_reviewer_rc=$?
check 'missing reviewer assignment fails instead of creating a coverage gap' '[ "$missing_reviewer_rc" -eq 2 ]'
printf '%s\n' '{"kind":"bash","windows":["offline"]}' >"$CONFIGS/test-linux-only.sh.json"

if command -v pwsh >/dev/null 2>&1; then
  powershell_guard_output="$(pwsh -NoProfile -File "$ROOT/tests/test-all.ps1" -ExcludeReviewerSafety 2>&1)"
  powershell_guard_rc=$?
  check 'PowerShell reviewer exclusion requires pull-request selection' \
    '[ "$powershell_guard_rc" -ne 0 ] && printf "%s" "$powershell_guard_output" | grep -Fq -- "-ExcludeReviewerSafety requires -WindowsPullRequest."'
else
  ok 'PowerShell reviewer exclusion guard skipped because pwsh is unavailable'
fi

# Sections divide the ordinary pull-request lane across independent machines
# (issue #210). The properties that matter are that the sections reconstitute
# the lane exactly, that a defect anywhere in the lane still fails the run that
# owns it, and that a bad declaration is a configuration error rather than quiet
# coverage loss.
printf '#!/usr/bin/env bash\nexit 0\n' >"$SUITES/test-sec-a.sh"
printf '#!/usr/bin/env bash\nexit 0\n' >"$SUITES/test-sec-c.sh"
chmod +x "$SUITES"/*.sh
# lane_manifest <count> <owner> [suite:section ...]: declares <count> hosted
# sections; every listed pair owns its section. A suite with no per-suite JSON
# now self-registers onto both systems (plan step 1.3), so the fixture's
# Linux-only suite carries an explicit {"kind":"bash"} exception instead of
# relying on omission to keep it off the Windows lane.
lane_manifest() {
  local count="$1" owner="$2" pair suite section
  shift 2
  printf '{"windows_offline_section_count":%s,"windows_offline_powershell_shard":%s}\n' "$count" "$owner" >"$MANIFEST"
  printf '%s\n' '{"kind":"bash","windows":["offline","reviewer-safety"]}' >"$CONFIGS/test-windows-defect.sh.json"
  printf '%s\n' '{"kind":"bash"}' >"$CONFIGS/test-linux-only.sh.json"
  rm -f "$CONFIGS/test-sec-a.sh.json" "$CONFIGS/test-sec-c.sh.json"
  for pair in "$@"; do
    suite="${pair%%:*}"; section="${pair##*:}"
    printf '{"kind":"bash","windows":["offline"],"windows_section":%s}\n' "$section" >"$CONFIGS/$suite.json"
  done
}

lane_manifest 2 1 test-sec-a.sh:1 test-sec-c.sh:2
first="$(run --windows-offline --exclude-reviewer-safety --shard 1/2 --list 2>/dev/null | grep '^test-')"
second="$(run --windows-offline --exclude-reviewer-safety --shard 2/2 --list 2>/dev/null | grep '^test-')"
check 'the declared sections partition the ordinary lane with nothing lost or repeated' \
  '[ "$first" = "test-sec-a.sh" ] && [ "$second" = "test-sec-c.sh" ]'

run --windows-offline --exclude-reviewer-safety --shard 1/2 >/dev/null 2>&1; sec_clean_rc=$?
run --windows-offline --exclude-reviewer-safety --shard 2/2 >/dev/null 2>&1; sec_clean2_rc=$?
check 'a clean lane passes in every section' '[ "$sec_clean_rc" -eq 0 ] && [ "$sec_clean2_rc" -eq 0 ]'

# An injected defect must fail the section that owns it, and only that section,
# so the aggregate goes red and the failure names where it happened.
printf '#!/usr/bin/env bash\nexit 19\n' >"$SUITES/test-sec-c.sh"; chmod +x "$SUITES/test-sec-c.sh"
run --windows-offline --exclude-reviewer-safety --shard 2/2 >/dev/null 2>&1; sec_defect_rc=$?
run --windows-offline --exclude-reviewer-safety --shard 1/2 >/dev/null 2>&1; sec_other_rc=$?
run --windows-offline --exclude-reviewer-safety >/dev/null 2>&1; sec_unsharded_rc=$?
check 'an injected defect fails its own section, leaving the others honest' \
  '[ "$sec_defect_rc" -ne 0 ] && [ "$sec_other_rc" -eq 0 ] && [ "$sec_unsharded_rc" -ne 0 ]'
run >/dev/null 2>&1; sec_complete_rc=$?
check 'the complete scheduled backstop still sees a defect no section could hide' \
  '[ "$sec_complete_rc" -ne 0 ]'
printf '#!/usr/bin/env bash\nexit 0\n' >"$SUITES/test-sec-c.sh"; chmod +x "$SUITES/test-sec-c.sh"

lane_manifest 1 1 test-sec-a.sh:1
printf '%s\n' '{"kind":"bash","windows":["offline"]}' >"$CONFIGS/test-sec-c.sh.json"
run --windows-offline --exclude-reviewer-safety --shard 1/1 --list >/dev/null 2>&1; sec_gap_rc=$?
check 'sections that do not cover the lane fail instead of dropping a suite' '[ "$sec_gap_rc" -eq 2 ]'

lane_manifest 2 1 test-sec-a.sh:1 test-sec-c.sh:3
run --windows-offline --exclude-reviewer-safety --shard 1/2 --list >/dev/null 2>&1; sec_dup_rc=$?
check 'a suite assigned beyond the declared sections fails instead of running anywhere' '[ "$sec_dup_rc" -eq 2 ]'

lane_manifest 2 1 test-sec-a.sh:1 test-sec-c.sh:2
run --windows-offline --exclude-reviewer-safety --shard 1/3 --list >/dev/null 2>&1; sec_count_rc=$?
run --windows-offline --exclude-reviewer-safety --shard 0/2 --list >/dev/null 2>&1; sec_zero_rc=$?
run --windows-offline --shard 1/2 --list >/dev/null 2>&1; sec_context_rc=$?
check 'a section request that disagrees with the declaration fails closed' \
  '[ "$sec_count_rc" -eq 2 ] && [ "$sec_zero_rc" -eq 2 ] && [ "$sec_context_rc" -eq 2 ]'

# Splitting on the first and last slash independently would read `1/2/2` as
# section 1 of 2 and run a real but wrong selection instead of failing.
run --windows-offline --exclude-reviewer-safety --shard 1/2/2 --list >/dev/null 2>&1; sec_slash_rc=$?
run --windows-offline --exclude-reviewer-safety --shard /2 --list >/dev/null 2>&1; sec_head_rc=$?
run --windows-offline --exclude-reviewer-safety --shard 1/ --list >/dev/null 2>&1; sec_tail_rc=$?
check 'a section argument with anything but one <i>/<n> pair is refused' \
  '[ "$sec_slash_rc" -eq 2 ] && [ "$sec_head_rc" -eq 2 ] && [ "$sec_tail_rc" -eq 2 ]'

printf '%s\n' '{"windows_offline_section_count":0}' >"$MANIFEST"
printf '%s\n' '{"kind":"bash","windows":["offline"]}' >"$CONFIGS/test-sec-a.sh.json"
printf '%s\n' '{"kind":"bash","windows":["offline"]}' >"$CONFIGS/test-sec-c.sh.json"
run --windows-offline --exclude-reviewer-safety --shard 1/2 --list >/dev/null 2>&1; sec_absent_rc=$?
check 'a manifest with no declared sections refuses to run one' '[ "$sec_absent_rc" -eq 2 ]'

# The PowerShell suites are not divisible by this mapping, so exactly one
# section owns them and every other section skips them by declaration.
if command -v pwsh >/dev/null 2>&1; then
  lane_manifest 2 1 test-sec-a.sh:1 test-sec-c.sh:2
  owner_out="$(AI_TEST_SUITE_DIR="$SUITES" AI_CI_SUITE_MANIFEST="$MANIFEST" AI_CI_SUITE_DIR="$CONFIGS" AI_CI_TEST_DIR="$SUITES" pwsh -NoProfile -File "$ROOT/tests/test-all.ps1" -WindowsPullRequest -ExcludeReviewerSafety -Shard 2/2 2>&1)"
  check 'a section that does not own the PowerShell suites says so and skips them' \
    'printf "%s" "$owner_out" | grep -Fq "POWERSHELL SUITES run in section 1 of 2"'
  guard_out="$(AI_TEST_SUITE_DIR="$SUITES" AI_CI_SUITE_MANIFEST="$MANIFEST" AI_CI_SUITE_DIR="$CONFIGS" AI_CI_TEST_DIR="$SUITES" pwsh -NoProfile -File "$ROOT/tests/test-all.ps1" -WindowsPullRequest -Shard 1/2 2>&1)"
  guard_rc=$?
  check 'PowerShell ordinary Windows sectioning still requires the reviewer split' \
    '[ "$guard_rc" -ne 0 ] && printf "%s" "$guard_out" | grep -Fq -- "Windows -Shard requires -ExcludeReviewerSafety."'
else
  ok 'PowerShell section ownership skipped because pwsh is unavailable'
fi

# Complete sections discover all names independently of the PR manifest.
# An unlisted suite self-registers onto both systems (plan step 1.3); a suite
# that must stay off Windows opts out with an explicit {"kind":"bash"}.
lane_manifest 2 1 test-sec-a.sh:1 test-sec-c.sh:2
printf '#!/usr/bin/env bash\nexit 0\n' > "$SUITES/test-000-future.sh"
printf '#!/usr/bin/env bash\nexit 0\n' > "$SUITES/test-z-nonwindows.sh"
printf '%s\n' '{"kind":"bash"}' >"$CONFIGS/test-z-nonwindows.sh.json"
complete_all="$(run --list | grep '^test-' | LC_ALL=C sort)"
complete_one="$(run --shard 1/3 --list | grep '^test-')"
complete_two="$(run --shard 2/3 --list | grep '^test-')"
complete_three="$(run --shard 3/3 --list | grep '^test-')"
complete_union="$(printf '%s\n' "$complete_one" "$complete_two" "$complete_three" | LC_ALL=C sort)"
check 'complete sections cover every dynamic suite exactly once' \
  '[ "$complete_union" = "$complete_all" ] && [ "$(printf "%s\n" "$complete_union" | sort -u)" = "$complete_union" ]'
check 'complete sections retain reviewer, non-Windows and future suite names' \
  'printf "%s\n" "$complete_union" | grep -Fxq test-windows-defect.sh && printf "%s\n" "$complete_union" | grep -Fxq test-z-nonwindows.sh && printf "%s\n" "$complete_union" | grep -Fxq test-000-future.sh'
check 'complete assignment is sorted round-robin and deterministic' \
  '[ "$complete_one" = "$(printf "test-000-future.sh\ntest-sec-c.sh")" ] && [ "$complete_two" = "$(printf "test-linux-only.sh\ntest-windows-defect.sh")" ] && [ "$complete_three" = "$(printf "test-sec-a.sh\ntest-z-nonwindows.sh")" ] && [ "$complete_one" = "$(run --shard 1/3 --list | grep "^test-")" ]'
run --shard 1/3 > "$TMP/complete-one.log" 2>&1; complete_rc1=$?
run --shard 2/3 > "$TMP/complete-two.log" 2>&1; complete_rc2=$?
run --shard 3/3 > "$TMP/complete-three.log" 2>&1; complete_rc3=$?
check 'a complete-section defect fails exactly its owning section' \
  '[ "$complete_rc1" -eq 0 ] && [ "$complete_rc2" -ne 0 ] && [ "$complete_rc3" -eq 0 ] && grep -q "tests=2 failures=1" "$TMP/complete-two.log"'
for invalid_shard in '' 1 1/2/3 /2 1/ 0/2 3/2 1/0 1/7 999999999999999999999/2; do
  run --shard "$invalid_shard" --list >/dev/null 2>&1; invalid_complete_rc=$?
  check "complete section refuses malformed or empty assignment: $invalid_shard" '[ "$invalid_complete_rc" -eq 2 ]'
done
run --shard 1/3 --only sec --list >/dev/null 2>&1; complete_only_rc=$?
run --shard 1/3 --shard 2/3 --list >/dev/null 2>&1; complete_duplicate_rc=$?
check 'complete sectioning rejects --only and duplicate --shard' \
  '[ "$complete_only_rc" -eq 2 ] && [ "$complete_duplicate_rc" -eq 2 ]'
# Issue #805: --changed-since composes with --shard so a section runs only
# the affected suites that land in it. An empty section is justified, not an
# error, when the filter is active.
run --shard 1/3 --changed-since HEAD --list >/dev/null 2>&1; complete_changed_rc=$?
check 'complete sectioning accepts an affected-suite filter' \
  '[ "$complete_changed_rc" -eq 0 ]'
check 'an unlisted suite joins the Windows sections instead of skipping them' \
  '[ "$(for section in 1 2; do run --windows-offline --exclude-reviewer-safety --shard "$section/2" --list; done | grep -Fxc test-000-future.sh)" = 1 ]'

# Every suite's result is written by name as it ends (#3383).
RESULT_SUITES="$TMP/result-suites"; mkdir -p "$RESULT_SUITES"
printf 'exit 0\n' > "$RESULT_SUITES/test-passes.sh"
printf 'exit 1\n' > "$RESULT_SUITES/test-breaks.sh"
printf 'exit 143\n' > "$RESULT_SUITES/test-killed.sh"
# A suite that runs a runner of its own would otherwise add its fixtures.
printf '[ -z "${AI_SUITE_RESULTS_FILE:-}" ]\n' > "$RESULT_SUITES/test-nested.sh"
AI_SUITE_RESULTS_FILE="$TMP/results.tsv" AI_TEST_SUITE_DIR="$RESULT_SUITES" AI_CI_SUITE_MANIFEST="$TMP/none.json" \
  bash "$ROOT/tests/test-all.sh" > "$TMP/results.log" 2>&1; results_rc=$?
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) here=windows ;; *) here=linux ;; esac
printf '%s\t'"$here"'\t%s\n' test-breaks.sh failure test-killed.sh cancelled test-nested.sh success test-passes.sh success > "$TMP/results.expected"
check 'a run with one failure records every suite, its platform and its result' \
  '[ "$results_rc" -ne 0 ] && cmp "$TMP/results.expected" "$TMP/results.tsv"' "$TMP/results.log"

if command -v pwsh >/dev/null 2>&1; then
  # Copy only the existing entry points into an isolated miniature repository.
  # Its PowerShell discovery must never invoke this repository's real suites.
  ps_fixture="$TMP/ps-fixture/tests"; mkdir -p "$ps_fixture"
  cp "$ROOT/tests/test-all.ps1" "$ROOT/tests/test-all.sh" "$ROOT/tests/lib-selection.sh" "$ps_fixture/"
  # The miniature repository carries its own copy of the per-suite loader
  # (#1001): test-all.sh reaches it relative to its own root.
  mkdir -p "$TMP/ps-fixture/tools/ci-suites"
  cp "$ROOT/tools/ci-suites/load-manifest" "$ROOT/tools/ci-suites/load-manifest.jq" "$TMP/ps-fixture/tools/ci-suites/"
  # Assert on the actual exception message, not PowerShell's host-dependent
  # colored/wrapped error display. Keep exit status and suite execution intact.
  cat > "$ps_fixture/invoke-selection.ps1" <<'PS'
param([string]$Shard, [switch]$WindowsPullRequest, [switch]$ExcludeReviewerSafety)
try {
  & "$PSScriptRoot/test-all.ps1" @PSBoundParameters
  exit $LASTEXITCODE
} catch {
  [Console]::Error.WriteLine($_.Exception.Message)
  exit 1
}
PS
  cat > "$ps_fixture/test-alpha.ps1" <<'PS'
Add-Content -LiteralPath $env:AI_TEST_EXEC_TRACE -Value 'POWERSHELL-alpha'
exit 0
PS
  cat > "$ps_fixture/test-beta.ps1" <<'PS'
Add-Content -LiteralPath $env:AI_TEST_EXEC_TRACE -Value 'POWERSHELL-beta'
exit 0
PS
  cat > "$SUITES/test-000-future.sh" <<'BASH'
printf 'BASH\n' >> "$AI_TEST_EXEC_TRACE"
exit 0
BASH
  export AI_TEST_EXEC_TRACE="$TMP/ps-execution.log"
  if command -v cygpath >/dev/null 2>&1; then AI_TEST_EXEC_TRACE="$(cygpath -m "$AI_TEST_EXEC_TRACE")"; fi
  ps_run(){ AI_TEST_SUITE_DIR="$SUITES" AI_CI_SUITE_MANIFEST="$MANIFEST" AI_CI_SUITE_DIR="$CONFIGS" AI_CI_TEST_DIR="$ps_fixture" pwsh -NoProfile -File "$ps_fixture/invoke-selection.ps1" "$@"; }
  : > "$AI_TEST_EXEC_TRACE"
  ps_run -Shard 1/3 > "$TMP/ps-complete-1.log" 2>&1; ps_complete1=$?
  ps_run -Shard 2/3 > "$TMP/ps-complete-2.log" 2>&1; ps_complete2=$?
  ps_run -Shard 3/3 > "$TMP/ps-complete-3.log" 2>&1; ps_complete3=$?
  check 'complete PowerShell sections run every PowerShell suite exactly once' \
    '[ "$ps_complete1" -eq 0 ] && [ "$ps_complete2" -ne 0 ] && [ "$ps_complete3" -eq 0 ] && [ "$(grep -c POWERSHELL-alpha "$AI_TEST_EXEC_TRACE")" -eq 1 ] && [ "$(grep -c POWERSHELL-beta "$AI_TEST_EXEC_TRACE")" -eq 1 ]'
  printf '\nexit 9\n' >> "$ps_fixture/test-beta.ps1"
  # Replace the fixture's terminal status; the original earlier exit must not hide it.
  sed -i '/^exit 0$/d' "$ps_fixture/test-beta.ps1"
  ps_results="$TMP/ps-results.tsv"
  if command -v cygpath >/dev/null 2>&1; then ps_results="$(cygpath -w "$ps_results")"; fi
  AI_SUITE_RESULTS_FILE="$ps_results" ps_run -Shard 1/3 > "$TMP/ps-complete-failed.log" 2>&1; ps_failure_rc=$?
  check 'the Windows runner records both languages in one result file' \
    'tr -d "\r" < "$TMP/ps-results.tsv" > "$TMP/ps-results.txt" && grep -qx "test-alpha.ps1	$here	success" "$TMP/ps-results.txt" && grep -qx "test-beta.ps1	$here	failure" "$TMP/ps-results.txt" && grep -q "^test-.*\.sh	$here	" "$TMP/ps-results.txt"' "$TMP/ps-complete-failed.log"
  check 'complete PowerShell owner propagates an injected PowerShell failure' \
    '[ "$ps_failure_rc" -ne 0 ] && grep -q "powershell=2 failures=1" "$TMP/ps-complete-failed.log"'
  for owner in null 0 4 1.5 '"bad"'; do
    jq --argjson owner "$owner" '.windows_offline_powershell_shard=$owner' "$MANIFEST" > "$TMP/bad-owner.json"
    : > "$AI_TEST_EXEC_TRACE"
    AI_TEST_SUITE_DIR="$SUITES" AI_CI_SUITE_MANIFEST="$TMP/bad-owner.json" pwsh -NoProfile -File "$ps_fixture/test-all.ps1" -Shard 1/3 > "$TMP/ps-invalid-owner.log" 2>&1; ps_invalid_owner_rc=$?
    check "invalid PowerShell owner refuses before any suite: $owner" '[ "$ps_invalid_owner_rc" -ne 0 ] && [ ! -s "$AI_TEST_EXEC_TRACE" ]'
  done
  : > "$AI_TEST_EXEC_TRACE"
  ps_run -Shard 1/999 > "$TMP/ps-oversized-selection.log" 2>&1; ps_oversized_rc=$?
  check 'oversized complete selection refuses before either language executes a suite' \
    '[ "$ps_oversized_rc" -ne 0 ] && [ ! -s "$AI_TEST_EXEC_TRACE" ] && grep -q "complete section count exceeds discovered suites" "$TMP/ps-oversized-selection.log"' "$TMP/ps-oversized-selection.log"
  jq '.windows_offline_section_count=1' "$MANIFEST" > "$TMP/incomplete-pr-selection.json"
  : > "$AI_TEST_EXEC_TRACE"
  AI_TEST_SUITE_DIR="$SUITES" AI_CI_SUITE_MANIFEST="$TMP/incomplete-pr-selection.json" pwsh -NoProfile -File "$ps_fixture/invoke-selection.ps1" -WindowsPullRequest -ExcludeReviewerSafety -Shard 1/1 > "$TMP/ps-incomplete-pr.log" 2>&1; ps_incomplete_pr_rc=$?
  check 'incomplete PR selection refuses before either language executes a suite' \
    '[ "$ps_incomplete_pr_rc" -ne 0 ] && [ ! -s "$AI_TEST_EXEC_TRACE" ] && grep -q "Bash section selection is invalid" "$TMP/ps-incomplete-pr.log"' "$TMP/ps-incomplete-pr.log"
  unset AI_TEST_EXEC_TRACE
fi

printf '{' >"$MANIFEST"
run --windows-offline --list >/dev/null 2>&1; invalid_rc=$?
check 'invalid manifest JSON fails with a configuration error' '[ "$invalid_rc" -eq 2 ]'

printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]

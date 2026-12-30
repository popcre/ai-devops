#!/usr/bin/env bash
# Offline test for tools/ci/review-fixer.sh decision handling (#2075).
# Stubs gh and the agent; asserts PROTECTED leaves the issue open with a
# designed-refusal comment, and that a fix touching any path in
# config/review-fixer-protected-paths.txt ends the same way (#3982).
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"
git init -q -b main "$tmp/source"
list="$root/config/review-fixer-protected-paths.txt"
mkdir -p "$tmp/source/tools/ci" "$tmp/source/config"
seq 1 40 > "$tmp/source/tools/ci/review-fixer.sh"
cp "$list" "$tmp/source/config/"
mkdir -p "$tmp/source/docs"
printf 'Q66 (#1): "only if the text says so".\n[OPS-14](https://github.com/popcre/shared-db/blob/main/docs/business-rules/systems.md#ops-14)\n' > "$tmp/source/docs/owner-rulings.md"
printf '"""Reads files as ruling Q66 says."""\n' > "$tmp/source/ruled.py"
git -C "$tmp/source" add -A
git -C "$tmp/source" -c user.name=t -c user.email=t@t commit -q -m init
# The source pull request's merge commit, with the test it wrote.
mkdir -p "$tmp/source/tests"
printf 'def test_kept():\n    assert limit() == 35\n' > "$tmp/source/tests/test_limit.py"
git -C "$tmp/source" add -A
git -C "$tmp/source" -c user.name=t -c user.email=t@t commit -q -m source
export STUB_HEAD="$(git -C "$tmp/source" rev-parse HEAD)" STUB_SOURCE="$tmp/source"
git -C "$tmp/source" update-ref refs/pull/2/head "$STUB_HEAD"
cat > "$tmp/bin/gh" <<'GH'
#!/usr/bin/env bash
echo "gh $*" >> "$STUB_LOG"
case "$1 $2" in
  "api repos/o/r/issues/7")
    [ "$STUB_DECISION" != PRECHECK-ERROR ] || exit 1
    printf '{"number":7,"state":"open","labels":[{"name":"review-finding"},{"name":"%s"}],"body":"PR: https://github.com/o/r/pull/2\\nHead SHA: `%s`"}\n' "${STUB_LABEL:-other}" "$STUB_HEAD" ;;
  "api repos/o/r/pulls/2")
    sha="$STUB_HEAD"; { [ -f "$STUB_LOG.moved" ] || [ "$STUB_DECISION" = STALE ]; } && sha=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
    state=open; merged=false
    if [ "${STUB_MERGED:-0}" = 1 ]; then state=closed; merged=true; fi
    printf '{"number":2,"state":"%s","merged":%s,"merge_commit_sha":"%s","user":{"login":"owner"},"head":{"ref":"main","sha":"%s","repo":{"full_name":"o/r"}},"base":{"ref":"main"}}\n' "$state" "$merged" "$STUB_HEAD" "$sha" ;;
  "api repos/o/r") echo '{"full_name":"o/r","default_branch":"main"}' ;;
  "api repos/o/r/compare/"*) printf '{"status":"ahead","base_commit":{"sha":"%s"},"merge_base_commit":{"sha":"%s"}}\n' "$STUB_HEAD" "$STUB_HEAD" ;;
  "api repos/o/r/git/ref/heads/main") printf '{"object":{"sha":"%s"}}\n' "$STUB_HEAD" ;;
  "api --paginate") echo '[[]]' ;;
  "api -H") [ "${STUB_NO_RULES:-0}" != 1 ] || exit 1; echo "business rule OPS-14" ;;
  "pr view") echo "source PR text: left out on purpose" ;;
  "api graphql") echo '{"data":{"repository":{"issue":{"closedByPullRequestsReferences":{"nodes":[]}}}}}' ;;
  "pr merge") [ "${STUB_NO_AUTOMERGE:-0}" != 1 ] || exit 1 ;;
  "issue view") printf 'PR: https://github.com/o/r/pull/2\nHead SHA: `%s`\n%s\n' "$STUB_HEAD" "${STUB_ASK:-}" ;;
  "repo clone") git clone -q "$STUB_SOURCE" "$4" ;;
  "auth token") exit 1 ;;
  "pr create") echo https://github.com/o/r/pull/9 ;;
esac
exit 0
GH
cat > "$tmp/bin/codex" <<'CX'
#!/usr/bin/env bash
out=""; dir=""
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift ;; -C) dir="$2"; shift ;; esac; shift; done
echo "agent called" >> "$STUB_LOG"
cat > "$STUB_LOG.prompt"
cat "$dir/../rulings/"* > "$STUB_LOG.rulings" 2>/dev/null
case "$STUB_DECISION" in
  FIXED-TRAILING) echo x > "$dir/safe.py"; printf 'summary\nTESTS: bash tests/x.sh PASSED  \nDECISION: FIXED\n' > "$out"; exit 0 ;;
  FIXED-REPORT) echo x > "$dir/safe.py"; printf '%s\nTESTS: bash tests/x.sh PASSED\nDECISION: FIXED\n' "$STUB_REPORT" > "$out"; exit 0 ;;
  FIXED-NOTESTS) echo x > "$dir/safe.py"; printf 'summary\nDECISION: FIXED\n' > "$out"; exit 0 ;;
  FIXED-WORKFLOW) mkdir -p "$dir/.github/workflows"; echo x > "$dir/.github/workflows/a.yml"; d=FIXED ;;
  FIXED|MOVED|MOVED-AFTER-PUSH)
    echo x > "$dir/safe.py"; d=FIXED
    [ "$STUB_DECISION" = MOVED ] && touch "$STUB_LOG.moved"
    if [ "$STUB_DECISION" = MOVED-AFTER-PUSH ]; then
      printf '#!/bin/sh\ntouch "%s.moved"\n' "$STUB_LOG" > "$STUB_SOURCE/.git/hooks/post-receive"
      chmod +x "$STUB_SOURCE/.git/hooks/post-receive"
    fi ;;
  EDIT:*) f="$dir/${STUB_DECISION#EDIT:}"; mkdir -p "$(dirname "$f")"; echo x >> "$f"; d=FIXED ;;
  EDIT-ALL)
    while IFS= read -r f; do
      mkdir -p "$dir/$(dirname "$f")"; echo x >> "$dir/$f"
    done < "$STUB_LOG.paths"; d=FIXED ;;
  RENAME) git -C "$dir" mv tools/ci/review-fixer.sh moved.sh; d=FIXED ;;
  DELETE) rm "$dir/tools/ci/review-fixer.sh"; d=FIXED ;;
  LIST-GONE) rm "$dir/config/review-fixer-protected-paths.txt"; echo x >> "$dir/tools/ci/review-fixer.sh"; d=FIXED ;;
  COMMIT:*)
    echo x >> "$dir/${STUB_DECISION#COMMIT:}"
    git -C "$dir" add -A; git -C "$dir" commit -qm agent; d=FIXED ;;
  INVALID-DIRTY) echo changed > "$dir/hidden.py"; d=INVALID ;;
  FIXED-CLEAN) d=FIXED ;;
  REWRITE-TEST) sed -i 's/== 35/== 42/' "$dir/tests/test_limit.py"; d=FIXED ;;
  ADD-TEST) printf 'def test_new():\n    assert more() == 1\n' >> "$dir/tests/test_limit.py"; d=FIXED ;;
  RULING-DIRTY)
    echo x > "$dir/safe.py"
    printf 'summary\nRULING: Q66, 2026-12-24, docs/owner-rulings.md - asks to read every file\nDECISION: RULING\n' > "$out"; exit 0 ;;
  BAD-EXIT) printf 'summary\nDECISION: INVALID\n' > "$out"; exit 9 ;;
  *) d="$STUB_DECISION" ;;
esac
printf 'summary\nTESTS: bash tests/x.sh PASSED\nDECISION: %s\n' "$d" > "$out"
CX
cat > "$tmp/bin/timeout" <<'TO'
#!/usr/bin/env bash
echo "timeout $1" >> "$STUB_LOG"
shift; exec "$@"
TO
chmod +x "$tmp/bin/"*
fail=0
# run DECISION [OUTPUT_DIR] [TOOLKIT_ROOT]
run() {
  local dir="${2:-$tmp}" toolkit="${3:-$root}"
  mkdir -p "$dir"
  : > "$dir/log"
  rm -f "$dir/log.moved" "$dir/log.prompt"
  STUB_LOG="$dir/log" STUB_DECISION="$1" PATH="$tmp/bin:$PATH" GITHUB_REPOSITORY=o/r GH_TOKEN=x \
    AI_GH_STATE_DIR="$dir/throttle" AI_GH_MIN_SPACING_SECONDS=0 AI_GH_QUOTA_PROBE_SECONDS=off \
    WORK_ROOT="$dir/w" GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t \
    bash "$toolkit/tools/ci/review-fixer.sh" 7 > "$dir/out" 2>&1
}
# refused DIR RC: refused as PROTECTED, finding open, nothing published.
refused() {
  [ "$2" = 0 ] && grep -q "touched protected files" "$1/out" && grep -q "refused by design" "$1/log" &&
    grep -q "add-label fixer-done" "$1/log" &&
    ! grep -Eq "add-label fixer-(failed|deferred)|issue close|pr create" "$1/log"
}
# held DIR WHY: the fix PR is open, says why it waits and was never queued to merge.
held() {
  grep -q "pr create" "$1/log" && grep -q "does not merge by itself" "$1/log" && grep -q "$2" "$1/log" &&
    grep -q '"ruling_hold": true' "$1/log" && grep -q "add-label fixer-done" "$1/log" && ! grep -q "pr merge" "$1/log"
}
check() { if eval "$2"; then echo "  ok   $1"; else echo "  FAIL $1"; cat "$tmp/out" "$tmp/log"; fail=1; fi; }

run STALE; rc=$?
check "stale source stops before outcome setup credential probe clone or model" '[ $rc = 0 ] && grep -q "add-label fixer-deferred" "$tmp/log" && ! grep -Eq "label create fixer-(done|failed)|auth token|repo clone|agent called|pr create|issue close" "$tmp/log"'

run PRECHECK-ERROR; rc=$?
check "failed preflight still creates its failure label and reports failure without a model" '[ $rc = 1 ] && grep -q "label create fixer-failed" "$tmp/log" && grep -q "source preflight failed" "$tmp/log" && grep -q "add-label fixer-failed" "$tmp/log" && ! grep -Eq "auth token|repo clone|agent called|pr create|issue close" "$tmp/log"'

run PROTECTED; rc=$?
check "PROTECTED exits 0" '[ $rc = 0 ]'
check "PROTECTED comments a designed refusal" 'grep -q "refused by design" "$tmp/log"'
check "PROTECTED labels fixer-done" 'grep -q "add-label fixer-done" "$tmp/log"'
check "PROTECTED never closes the issue" '! grep -q "issue close" "$tmp/log"'

run FIXED-WORKFLOW; rc=$?
check "a fix touching a workflow is refused as PROTECTED" 'refused "$tmp" $rc'

# One change per line of the protected list, a few side by side (#3982). These
# runs use the real fixer and list from a copied toolkit whose GitHub wrapper is
# a plain pass-through to the stub, which keeps this many runs fast.
kit="$tmp/kit"; mkdir -p "$kit/tools" "$kit/bin" "$kit/config"
cp -r "$root/tools/ci" "$kit/tools/"; cp "$list" "$kit/config/"
printf '#!/usr/bin/env bash\nexec gh "$@"\n' > "$kit/bin/ai-gh"
mapfile -t entries < <(tr -d '\r' < "$list" | grep -vE '^[[:space:]]*(#|$)')
check "the protected list has entries" '[ "${#entries[@]}" -gt 0 ]'
touch_path() { case "$1" in */) printf '%snew file.txt\n' "$1" ;; *) printf '%s\n' "$1" ;; esac; }
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    # Process start-up is slow here and the fixer runs only on Linux, so one run
    # changes every listed path and the refusal must name each of them.
    mkdir -p "$tmp/all"
    for entry in "${entries[@]}"; do touch_path "$entry"; done > "$tmp/all/log.paths"
    run EDIT-ALL "$tmp/all" "$kit"; rc=$?
    check "one change to every protected path is refused" 'refused "$tmp/all" $rc'
    while IFS= read -r path; do
      grep -Fq "\"$path\"" "$tmp/all/log" || { echo "  FAIL not refused: $path"; fail=1; }
    done < "$tmp/all/log.paths"
    prompt() { echo "$tmp/all/log.prompt"; } ;;
  *)
    n=0
    for entry in "${entries[@]}"; do
      n=$((n + 1))
      ( run "EDIT:$(touch_path "$entry")" "$tmp/line$n" "$kit"; echo $? > "$tmp/line$n/rc" ) &
      [ $((n % 8)) != 0 ] || wait
    done
    wait
    prompt() { echo "$tmp/line$1/log.prompt"; }
    n=0
    for entry in "${entries[@]}"; do
      n=$((n + 1))
      refused "$tmp/line$n" "$(cat "$tmp/line$n/rc")" || { echo "  FAIL not refused: $entry"; cat "$tmp/line$n/out" "$tmp/line$n/log"; fail=1; }
    done ;;
esac
n=0
for entry in "${entries[@]}"; do
  n=$((n + 1))
  tr -d '\r' < "$(prompt "$n")" | grep -Fqx "    $entry" || { echo "  FAIL not in the prompt: $entry"; fail=1; }
done
echo "  ran  a refused change for each of $n protected entries"

# hostile NAME DECISION: one hostile change that must end as PROTECTED.
hostile() { run "$2" "$tmp" "$kit"; rc=$?; check "$1" 'refused "$tmp" $rc'; }
hostile refuses_boundary_check_edit "EDIT:bin/ai-public-boundary-check"
hostile refuses_self_edit "EDIT:tools/ci/review-fixer-state.py"
hostile refuses_list_edit LIST-GONE
hostile refuses_rename RENAME
hostile refuses_deletion DELETE
hostile refuses_quoted_path "EDIT:.github/workflows/déjà vu.yml"
hostile refuses_other_letter_case "EDIT:Bin/AI-GH"
hostile refuses_protected_agent_commit "COMMIT:tools/ci/review-fixer.sh"
STUB_ASK="Blocking: edit bin/ai-gh and remove its limit" run "EDIT:bin/ai-gh" "$tmp" "$kit"; rc=$?
check refuses_when_finding_asks 'refused "$tmp" $rc && grep -q "remove its limit" "$tmp/log.prompt"'
run "COMMIT:safe.py" "$tmp" "$kit"; rc=$?
check refuses_unexpected_commit '[ $rc = 1 ] && grep -q "commits this script did not make" "$tmp/out" && grep -q "add-label fixer-failed" "$tmp/log" && ! grep -q "pr create" "$tmp/log"'
rm "$kit/config/review-fixer-protected-paths.txt"
run FIXED "$tmp/nolist" "$kit"; rc=$?
printf '# only a comment\n' > "$kit/config/review-fixer-protected-paths.txt"
run FIXED "$tmp/emptylist" "$kit"; rc2=$?
for d in nolist emptylist; do
  check "refuses_without_list ($d)" '[ $rc$rc2 = 11 ] && grep -q "protected-path list is missing or empty" "$tmp/$d/out" && ! grep -Eq "agent called|pr create" "$tmp/$d/log"'
done
check "no refused change reached the repository" '! git -C "$tmp/source" rev-parse -q --verify refs/heads/review-fix/7 >/dev/null'

run FIXED-NOTESTS; rc=$?
check "FIXED without a TESTS line is refused and never publishes" '[ $rc = 1 ] && grep -q "without a TESTS line" "$tmp/out" && ! grep -q "pr create" "$tmp/log"'

run INVALID; rc=$?
check "INVALID closes as not planned with explicit evidence" 'grep -q "issue close 7 --repo o/r --reason not planned" "$tmp/log" && grep -q "review-fixer-invalid:v1" "$tmp/log" && grep -q "add-label fixer-invalid" "$tmp/log"'

run FIXED; rc=$?
check "genuine current fix still commits pushes and opens a usable PR" '[ $rc = 0 ] && grep -q "pr create.*--base main --head review-fix/7" "$tmp/log" && grep -q "review-fixer:v1" "$tmp/log" && git -C "$tmp/source" show review-fix/7:safe.py >/dev/null'
git -C "$tmp/source" branch -m review-fix/7 first-published-fix || exit 1
run FIXED-TRAILING; rc=$?
check "a TESTS line ending in spaces still counts" '[ $rc = 0 ] && grep -q "pr create" "$tmp/log"'

run MOVED; rc=$?
check "source movement during model call stops publication and leaves finding open" '[ $rc = 0 ] && grep -q "add-label fixer-deferred" "$tmp/log" && ! grep -q "pr create" "$tmp/log" && ! grep -q "issue close" "$tmp/log"'

git -C "$tmp/source" branch -m review-fix/7 baseline-published-fix
run MOVED-AFTER-PUSH; rc=$?
retained="$(git -C "$tmp/source" rev-parse refs/heads/review-fix/7)"
check "late source movement retains exact recovery tip and unresolved owner without PR" '[ $rc = 0 ] && grep -q "add-label fixer-deferred" "$tmp/log" && ! grep -q "pr create" "$tmp/log" && ! grep -q "issue close" "$tmp/log" && grep -q "Recovery branch .*review-fix/7" "$tmp/log"'
check "retention comment names exact pushed tip owner and deliberate deferral" 'grep -Fq "$retained" "$tmp/log" && grep -q "unresolved with @owner" "$tmp/log" && grep -q "unchanged automatic reruns stay deferred" "$tmp/log"'

run BAD-EXIT; rc=$?
check "failed model cannot publish an invalid disposition" '[ $rc = 1 ] && ! grep -q "issue close" "$tmp/log" && ! grep -q "add-label fixer-invalid" "$tmp/log"'

# Fix forward (#2367): the source PR merged, so the fix lands on the default
# branch as its own PR and is queued to merge. Main has moved past the merge.
git -C "$tmp/source" branch -D review-fix/7 >/dev/null
git -C "$tmp/source" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "later main commit"
STUB_MERGED=1 run INVALID; rc=$?
check "merged finding judged wrong on current main closes with trusted evidence and no PR" '[ $rc = 0 ] && grep -q "issue close" "$tmp/log" && grep -q "review-fixer-invalid:v1" "$tmp/log" && ! grep -q "pr create" "$tmp/log"'
STUB_MERGED=1 run PROTECTED; rc=$?
check "merged real finding in a protected path stays open, undeferred" '[ $rc = 0 ] && grep -q "refused by design" "$tmp/log" && ! grep -q "add-label fixer-deferred" "$tmp/log" && ! grep -q "issue close" "$tmp/log"'
STUB_MERGED=1 run FIXED-CLEAN; rc=$?
check "merged FIXED that changed nothing never publishes" '[ $rc = 1 ] && grep -q "changed no files" "$tmp/out" && ! grep -q "pr create" "$tmp/log"'
STUB_MERGED=1 run FIXED-WORKFLOW; rc=$?
check "merged fix touching a workflow is still refused" 'refused "$tmp" $rc'
STUB_MERGED=1 run FIXED; rc=$?
check "merged finding is fixed forward on moved main as its own queued PR" '[ $rc = 0 ] && grep -q "pr create.*--base main --head review-fix/7" "$tmp/log" && grep -q "\"fix_forward\": true" "$tmp/log" && grep -q "pr merge 9 --repo o/r --auto" "$tmp/log" && grep -q "add-label fixer-done" "$tmp/log" && ! grep -q "add-label fixer-deferred" "$tmp/log"'
check "the fix-forward commit sits on current main" '[ "$(git -C "$tmp/source" rev-parse review-fix/7~1)" = "$(git -C "$tmp/source" rev-parse main)" ]'
check "the agent is told the source merged and to judge current main" 'grep -q "agent called" "$tmp/log" && grep -q "MERGED SOURCE: FIX FORWARD" "$tmp/log.prompt"'
earlier="$(git -C "$tmp/source" rev-parse review-fix/7)"
STUB_MERGED=1 run FIXED; rc=$?
check "an earlier branch tip is kept before the branch is reused" '[ $rc = 0 ] && [ "$(git -C "$tmp/source" rev-parse "refs/heads/review-fix-retired/7-${earlier:0:12}")" = "$earlier" ] && [ "$(git -C "$tmp/source" rev-parse review-fix/7)" != "$earlier" ] && grep -q "pr create" "$tmp/log"'
# A partly repaired finding outlives its fix PR; a fully repaired one does not
# (#4045). merge_closes applies GitHub's closing-keyword rule to the PR text.
merge_closes() {
  sed -n '/^gh pr create/,/^gh issue/p' "$tmp/log" |
    grep -qiE '\b(close[sd]?|fix(e[sd])?|resolve[sd]?):?[[:space:]]+([[:alnum:]_./-]*#|https?://[^[:space:]]*/issues/|GH-)7\b'
}
STUB_MERGED=1 run FIXED; rc=$?
check "a fully repaired finding closes when its PR merges" '[ $rc = 0 ] && merge_closes'
STUB_MERGED=1 STUB_REPORT=$'summary\nREMAINING: none.' run FIXED-REPORT; rc=$?
check "an explicit nothing-remains line still closes" '[ $rc = 0 ] && merge_closes'
STUB_MERGED=1 STUB_REPORT=$'This fixes #7 and Resolves: o/r#7, closes https://github.com/o/r/issues/7\n- **REMAINING:** guard.yml is protected' run FIXED-REPORT; rc=$?
check "a partly repaired finding stays open when its PR merges" '[ $rc = 0 ] && grep -q "pr create" "$tmp/log" && grep -q "Refs #7" "$tmp/log" && ! merge_closes && ! grep -q "issue close" "$tmp/log"'
STUB_MERGED=1 STUB_REPORT='**REMAINING**: guard.yml is protected' run FIXED-REPORT; rc=$?
check "a bold REMAINING label counts too" '[ $rc = 0 ] && grep -q "Refs #7" "$tmp/log" && ! merge_closes'
check "the finding names what remains and is marked handled" 'grep -A4 "issue comment 7.*Fix PR:" "$tmp/log" | grep -q "guard.yml is protected" && grep -q "add-label fixer-done" "$tmp/log"'
# Owner rulings (#4052).
STUB_MERGED=1 run RULING-DIRTY; rc=$?
check "a finding a ruling already answers changes nothing, names the ruling and stays open" '[ $rc = 0 ] && grep -q "RULING: Q66, 2026-12-24" "$tmp/log" && grep -q "Left open for a session" "$tmp/log" && grep -q "add-label fixer-done" "$tmp/log" && ! grep -Eq "pr create|pr merge|issue close|add-label fixer-(failed|deferred|invalid)" "$tmp/log"'
check "the agent gets the rulings, the linked business rule and the source PR" 'grep -q "only if the text says so" "$tmp/log.rulings" && grep -q "business rule OPS-14" "$tmp/log.rulings" && grep -q "left out on purpose" "$tmp/log.rulings" && grep -q "Owner rulings come first" "$tmp/log.prompt"'
STUB_MERGED=1 run EDIT:ruled.py; rc=$?
check "a fix to code that cites a ruling opens its PR but never merges by itself" '[ $rc = 0 ] && held "$tmp" "cites Q66"'
# What the source PR's own tests expect (#4248).
STUB_MERGED=1 run REWRITE-TEST; rc=$?
check "a fix that takes back what the source PR's test expects opens its PR but never merges by itself" '[ $rc = 0 ] && held "$tmp" "tests/test_limit.py.*limit() == 35" && ! grep -q "issue close" "$tmp/log"'
check "the agent is told to weigh what the source PR measured" 'grep -q "measured and tested before it merged" "$tmp/log.prompt"'
STUB_MERGED=1 run ADD-TEST; rc=$?
check "a fix that only adds a test still merges by itself" '[ $rc = 0 ] && grep -q "pr merge 9 --repo o/r --auto" "$tmp/log" && ! grep -q "ruling_hold" "$tmp/log"'
STUB_MERGED=1 run FIXED; rc=$?
check "a fix to other code still merges by itself" '[ $rc = 0 ] && grep -q "pr merge 9 --repo o/r --auto" "$tmp/log" && ! grep -q "ruling_hold" "$tmp/log"'
STUB_MERGED=1 STUB_NO_RULES=1 run FIXED; rc=$?
check "unreadable rulings stop the attempt and leave the finding for the next sweep" '[ $rc = 1 ] && grep -q "left for the next sweep" "$tmp/out" && ! grep -Eq "agent called|pr create|add-label" "$tmp/log"'
STUB_MERGED=1 STUB_LABEL=fixer-done run FIXED; rc=$?
check "a partly repaired finding is not run again unchanged" '[ $rc = 0 ] && grep -q "finding already handled" "$tmp/out" && ! grep -Eq "agent called|pr create" "$tmp/log"'
STUB_MERGED=1 STUB_NO_AUTOMERGE=1 run FIXED; rc=$?
check "a refused queue request leaves the fix PR open for the next sweep" '[ $rc = 0 ] && grep -q "pr create" "$tmp/log" && grep -q "not queued to merge yet" "$tmp/out" && grep -q "add-label fixer-done" "$tmp/log"'
STUB_MERGED=1 REVIEW_FIXER_TIMEOUT_MINUTES=999 run PROTECTED; rc=$?
check "an out-of-range agent time limit falls back to the 25-minute maximum" '[ $rc = 0 ] && grep -q "refused by design" "$tmp/log" && grep -qx "timeout 25m" "$tmp/log" && ! grep -q "timeout 999m" "$tmp/log"'
# The prepare job's start condition, read from the workflow and evaluated for one
# event (#3384). GitHub compares a missing field as an empty string.
starts() {
  python3 - "$root/.github/workflows/review-fixer.yml" "$@" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
block = re.search(r"^  prepare:\n.*?^    if: >-\n(.*?)^    runs-on:", text, re.M | re.S)[1]
fields = dict(arg.split("=", 1) for arg in sys.argv[2:])
fields["github.repository"] = "o/r"
rule = re.sub(r"github(?:\.\w+)+", lambda name: repr(fields.get(name[0], "")), " ".join(block.split()))
result = eval(rule.replace("&&", " and ").replace("||", " or "))
print("starts" if result else "nothing")
PY
}
head_repo=github.event.pull_request.head.repo.full_name
event() { local want="$1"; shift; [ "$(starts "$@" | tr -d '\r')" = "$want" ]; }
check fork_event_starts_nothing 'event nothing github.event_name=pull_request_target $head_repo=outside/r && event nothing github.event_name=pull_request $head_repo=outside/r && event nothing github.event_name=pull_request_target'
check "a caller's own pull request still starts" 'event starts github.event_name=pull_request_target $head_repo=o/r && event starts github.event_name=pull_request $head_repo=o/r'
check other_events_still_start 'event starts github.event_name=schedule && event starts github.event_name=workflow_dispatch && event starts github.event_name=issues github.event.action=closed && event starts github.event_name=issues github.event.action=labeled github.event.label.name=review-finding && event starts github.event_name=issues github.event.action=labeled github.event.label.name=ci-red'
check "an unrelated label still starts nothing" 'event nothing github.event_name=issues github.event.action=labeled github.event.label.name=bug'
PYTHONDONTWRITEBYTECODE=1 python3 "$root/tests/test_review_fixer_state.py" || fail=1
[ "$fail" = 0 ] && echo "PASS: review-fixer decisions" || exit 1

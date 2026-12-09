#!/usr/bin/env bash
# Offline tests for bin/ai-blocker-watch: GitHub and every harness are stubs.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; SCRIPT="$ROOT/bin/ai-blocker-watch"
PASS=0; FAIL=0; ok(){ printf '  ok   %s\n' "$1"; PASS=$((PASS+1)); }; bad(){ printf '  FAIL %s\n' "$1"; FAIL=$((FAIL+1)); }
check(){ if eval "$2" >/dev/null 2>&1; then ok "$1"; else bad "$1"; fi; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
# Git Bash can spell one temp folder as /tmp/... or /c/...; use the form a cd reports.
if command -v cygpath >/dev/null 2>&1; then TMP="$(cygpath -u "$(cygpath -w "$TMP")")"; fi
mkdir -p "$TMP/work" "$TMP/fake"
cat > "$TMP/brief.md" <<'BRIEF'
Improve how the product description extractor pulls the specific description out of the full description.
Done: the parser handles the single-paragraph case.
Next: handle multi-paragraph descriptions, then add a regression test.
BRIEF

# Fake GitHub: state files under $TMP/fake decide answers; every call is logged.
cat > "$TMP/gh" <<'EOF'
#!/usr/bin/env bash
F="$FAKE"; printf '%s\n' "$*" >> "$F/calls"
# Optional one-shot: drop a catch-up marker mid-tick, as a concurrent fire would.
[ -f "$F/write-misd" ] && { rm -f "$F/write-misd"; : > "$AI_BLOCKER_WATCH_HOME/tick.misd"; }
printf '%s\n' "${AI_GH_CALLER:-unset}" >> "$F/callers"
printf '%s\n' "${AI_GH_OPERATION:-unset}" >> "$F/operations"
kind=other
case "$*" in
  *graphql*states:OPEN*) kind=snapshot ;;
  *dependencies/blocking*) kind=dependents ;;
esac
printf '%s\t%s\n' "${AI_GH_OPERATION:-unset}" "$kind" >> "$F/operation-kinds"
[ -f "$F/fail" ] && exit 1
jqarg=""; args=("$@"); for i in "${!args[@]}"; do [ "${args[$i]}" = --jq ] && jqarg="${args[$((i+1))]}"; done
out(){ if [ -n "$jqarg" ]; then jq -r "$jqarg" <<<"$1"; else printf '%s\n' "$1"; fi; }
bodyfile=""; for i in "${!args[@]}"; do [ "${args[$i]}" = --body-file ] && bodyfile="${args[$((i+1))]}"; done
[ -n "$bodyfile" ] && cp "$bodyfile" "$F/body"
case "$*" in
  "auth token"*)
    if [ -f "$F/unsafe-file" ]; then
      cached="$(find "$AI_BLOCKER_WATCH_HOME/tick.lock" -regextype posix-extended -type f -regex '.*/[0-9a-f]{64}' 2>/dev/null | head -1)"
      if [ -n "$cached" ]; then chmod 644 "$cached"; rm -f "$F/unsafe-file"; fi
    fi
    if [ -f "$F/symlink-file" ]; then
      cached="$(find "$AI_BLOCKER_WATCH_HOME/tick.lock" -regextype posix-extended -type f -regex '.*/[0-9a-f]{64}' 2>/dev/null | head -1)"
      if [ -n "$cached" ]; then rm -f -- "$cached"; ln -s "$F/foreign-response" "$cached"; rm -f "$F/symlink-file"; fi
    fi
    printf '%s\n' "${GH_TOKEN:-$(cat "$F/auth-token" 2>/dev/null || echo '')}" ;;
  "label create"*) rm -f "$F/nolabel"; exit 0 ;;
  "repo view"*) out '{"nameWithOwner":"o/r"}' ;;
  "search issues"*--label*) out "$(cat "$F/find.json" 2>/dev/null || echo '[]')" ;;
  "issue comment"*) printf '%s\n' "$*" >> "$F/comments"; exit 0 ;;
  "issue create"*) [ -f "$F/nolabel" ] && exit 1; printf '%s\n' "$*" >> "$F/created"; echo 'https://github.com/o/r/issues/31'; exit 0 ;;
  "issue edit"*) [ -f "$F/nolabel" ] && exit 1; printf '%s\n' "$*" >> "$F/edited"; echo '{}'; exit 0 ;;
  "search issues"*) out "$(cat "$F/digest_search.json" 2>/dev/null || echo '[]')" ;;
  *graphql*states:OPEN*)
    [ -f "$F/gql_errors" ] && { out '{"data":{"repository":null},"errors":[{"type":"RATE_LIMITED","message":"x"}]}'; exit 0; }
    # One open-issue query serves both scans: merge the links and parents
    # fixtures by issue number, as GitHub would answer the combined query, and
    # page it 100 at a time (the cursor is the next offset).
    after=0; for i in "${!args[@]}"; do case "${args[$i]}" in after=*) after="${args[$i]#after=}" ;; esac; done
    empty='{"data":{"repository":{"issues":{"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[]}}}}'
    [ -f "$F/gql_links.json" ] && lf="$F/gql_links.json" || { lf="$F/empty.json"; echo "$empty" > "$lf"; }
    [ -f "$F/gql_parents.json" ] && pf="$F/gql_parents.json" || { pf="$F/empty.json"; echo "$empty" > "$pf"; }
    out "$(jq -cn --argjson off "$after" --slurpfile l "$lf" --slurpfile p "$pf" '$l[0] as $l | $p[0] as $p |
      $l * {data:{repository:{issues:{nodes:
        ([$l.data.repository.issues.nodes[], $p.data.repository.issues.nodes[]] | group_by(.number)
         | map(reduce .[] as $x ({}; . + ($x | del(.blockedBy)) | .blockedBy.nodes = ((.blockedBy.nodes // []) + ($x.blockedBy.nodes // []) | group_by(.number) | map(add)))))}}}}
      | .data.repository.issues |= (.nodes as $all | .nodes = $all[$off:$off+100]
          | .pageInfo = {hasNextPage: ($all | length > $off+100), endCursor: (if ($all | length > $off+100) then ($off+100 | tostring) else null end)})')" ;;
  *graphql*)
    n=""
    for i in "${!args[@]}"; do
      [ "${args[$i]}" = -F ] || continue
      v="${args[$((i+1))]:-}"
      case "$v" in n=*) n="${v#n=}" ;; esac
    done
    out "$(cat "$F/gql_issue_$n.json" 2>/dev/null || echo '{"data":{"repository":{"issue":{"updatedAt":"2000-01-01T00:00:00Z","createdAt":"2000-01-01T00:00:00Z","body":"","comments":{"nodes":[]},"timelineItems":{"nodes":[]},"blocking":{"nodes":[]}}}}}')" ;;
  *search/issues*) out "$(cat "$F/closed.json" 2>/dev/null || echo '{"items":[]}')" ;;
  *dependencies/blocking*) out "$(cat "$F/blocking.json" 2>/dev/null || echo '[]')" ;;
  *"-X POST"*blocked_by*) printf 'linked\n' >> "$F/links"; echo '{}' ;;
  *dependencies/blocked_by*) out '[]' ;;
  *labels=ready-for-fixer*) out "$(cat "$F/fixer.json" 2>/dev/null || echo '[]')" ;;
  *issues/31/comments*) out "$(cat "$F/comments31.json" 2>/dev/null || echo '[]')" ;;
  *repos/o/r/pulls/5*) out "$(cat "$F/pull5.json" 2>/dev/null || echo '{"merged":true}')" ;;
  *repos/o/r/issues/5*)
    if [ -f "$F/read-fail-once" ]; then rm -f "$F/read-fail-once"; exit 1; fi
    if [ -f "$F/switch-token" ]; then mv "$F/switch-token" "$F/auth-token"; fi
    if [ -f "$F/drop-app" ]; then mv "$F/drop-app" "$F/app-unavailable"; fi
    if [ -f "$F/unsafe-cache" ]; then
      cache="$(find "$AI_BLOCKER_WATCH_HOME/tick.lock" -mindepth 1 -maxdepth 1 -type d -name 'wake.*' | head -1)"
      chmod 755 "$cache"
      rm -f "$F/unsafe-cache"
    fi
    pr=null; [ -f "$F/is_pr" ] && pr='{"url":"x"}'; out "{\"id\":55,\"state\":\"$(cat "$F/state5" 2>/dev/null || echo open)\",\"title\":\"gate bug\",\"pull_request\":$pr}" ;;
  *) out '{"id":1,"state":"open","title":"x"}' ;;
esac
EOF
# Fake harness: records how it was resumed.
cat > "$TMP/harness" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${AI_GH_CALLER:-unset}" >> "$FAKE/resumed-callers"
printf '%s|%s\n' "$PWD" "$*" >> "$FAKE/resumed"
if [ -f "$FAKE/active_writer" ] && [ "${1:-}" = codex ]; then
  printf 'Error: the thread already has an active writer (code -32600)\n' >&2
  exit 1
fi
[ -f "$FAKE/harness_fail" ] && exit 7; exit 0
EOF
chmod +x "$TMP/gh" "$TMP/harness"
# The fixture config drops propagate_on_host so the suite is machine-independent:
# the shipped value names one real machine, and on any other host (CI runners)
# propagation would be skipped and every propagation check below would fail.
jq --arg h "$TMP/harness" '.repos=["o/r"] | del(.propagate_on_host) | .stuck_watchdog_enabled=false | .fixer_enabled=false | .harness.claude=[$h,"claude","{session}","{prompt}"] | .harness.codex=[$h,"codex","{session}"] | .max_wake_attempts=2 | .transcript_glob={claude:"",codex:"",zcode:"",mimo:""}' \
  "$ROOT/config/blocker-watch.json" > "$TMP/config.json"
export FAKE="$TMP/fake" AI_BLOCKER_WATCH_HOME="$TMP/home" AI_BLOCKER_WATCH_CONFIG="$TMP/config.json" AI_DEVOPS_TEST_MODE=1 AI_BLOCKER_WATCH_TEST_GH="$TMP/gh"
unset CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID ZCODE_SESSION_ID
BW(){ "$SCRIPT" "$@"; }
# Wait fixtures are written directly: registration is no longer required
# (coord-del Step 4B), so `wait` no longer creates them. The wake/propagate
# machinery is kept for legacy waits and is tested against these fixtures.
mkwait(){ # mkwait <id> <blocker> <harness> <session> [state] [attempts] [for] [parked_issue] [cwd] [waits_dir] [main_checkout]
  local wdir="${10:-$TMP/home/waits}"
  mkdir -p "$wdir"
  jq -n --arg id "$1" --arg blocker "$2" --arg h "$3" --arg s "$4" \
    --arg state "${5:-waiting}" --argjson attempts "${6:-0}" \
    --arg for "${7:-}" --arg pi "${8:-}" --arg cwd "${9:-$TMP/work}" \
    --arg mc "${11:-}" \
    '{id:$id, blocker:$blocker, for:$for, note:"", harness:$h, session:$s, cwd:$cwd,
      parked_issue:$pi, parked_url:(if $pi!="" then "https://github.com/"+($pi|sub("#";"/issues/")) else "" end), main_checkout:$mc, until:"",
      registered_at:"2026-09-29T00:00:00Z", state:$state, attempts:$attempts}' > "$wdir/$1.json"
  printf '%s\n' "$1"
}

# A failed GraphQL command can still carry a charged rateLimit observation.
# Exercise the real ai-gh transport here; the regular suite uses a direct stub.
cat > "$TMP/charged-error-gh" <<'EOF'
#!/usr/bin/env bash
case " $* " in
  *' graphql '*) printf '%s\n' '{"data":{"rateLimit":{"cost":3,"remaining":4997,"resetAt":"2026-09-28T05:00:00Z"}},"errors":[{"message":"fixture failure"}]}' ; exit 1 ;;
esac
exit 2
EOF
chmod +x "$TMP/charged-error-gh"
env -u AI_BLOCKER_WATCH_TEST_GH AI_BLOCKER_WATCH_HOME="$TMP/charged-error-home" \
  AI_GH_REAL_GH="$TMP/charged-error-gh" AI_GH_STATE_DIR="$TMP/charged-error-state" \
  AI_GH_QUOTA_PROBE_SECONDS=off AI_GH_MIN_SPACING_SECONDS=0 \
  "$SCRIPT" alarm --dry-run > "$TMP/charged-error-out" 2> "$TMP/charged-error-err"; charged_rc=$?
check 'failed alarm GraphQL read still records the charged upstream response' \
  "[ $charged_rc -eq 1 ] && jq -se 'any(.[]; .measurement == \"observed_graphql_cost\" and .workflow == \"blocker_watch_alarm\" and .graphql_points == 3)' '$TMP/charged-error-state/measurements/'*.jsonl && grep -q 'could not list open issues' '$TMP/charged-error-err'"
check 'legacy GitHub command override fails visibly before any work' \
  "! AI_BLOCKER_WATCH_GH='$TMP/gh' BW list"
check 'fake transport cannot be selected by a normal scheduler' \
  "! AI_DEVOPS_TEST_MODE=0 AI_BLOCKER_WATCH_TEST_GH='$TMP/gh' BW list"
mkdir -p "$TMP/default-fake"
default_out="$(FAKE="$TMP/default-fake" AI_BLOCKER_WATCH_TEST_GH= AI_DEVOPS_TEST_MODE=0 \
  AI_GH_REAL_GH="$TMP/gh" AI_GH_STATE_DIR="$TMP/default-gate" \
  AI_GH_MIN_SPACING_SECONDS=0 AI_GH_QUOTA_PROBE_SECONDS=off \
  "$SCRIPT" find no-such-work 2>&1)"; default_rc=$?
check 'normal default source uses shared admission with a fake real CLI' \
  '[ "$default_rc" -eq 0 ] && [ -f "$TMP/default-gate/last_call_ms" ] && [ -s "$TMP/default-fake/calls" ]'

check 'shipped config is valid and names all four programs' "jq -e '.harness|has(\"claude\") and has(\"codex\") and has(\"zcode\") and has(\"mimo\")' '$ROOT/config/blocker-watch.json'"
check 'shipped config names exactly one propagating machine' "jq -e '(.propagate_on_host | type == \"string\" and length > 0)' '$ROOT/config/blocker-watch.json'"
check 'wait prints registration is no longer required and exits 0' "BW wait o/r#5 --harness claude --session s1 2>&1 | grep -q 'registration is no longer required'"
check 'wait exits 0 even with no arguments' "BW wait"
check 'has-wait prints registration is no longer required and exits 0' "BW has-wait anything 2>&1 | grep -q 'registration is no longer required'"
check 'has-wait exits 0' "BW has-wait anything"
# Legacy wait fixtures for the wake/propagate tests below (machinery kept).
id="$(mkwait w1 o/r#5 codex thread-abc)"
id2="$(mkwait w2 o/r#5 claude claude-1)"
echo linked > "$FAKE/links"

check 'tick while the blocker is open resumes nobody' "BW tick && [ ! -f '$FAKE/resumed' ]"
echo closed > "$FAKE/state5"
check 'dry run resumes nobody' "BW tick --dry-run && [ ! -f '$FAKE/resumed' ]"
check 'tick after the blocker closes succeeds' "AI_GH_CALLER=interactive BW tick"
check 'every BlockerWatch transport call has its own caller label' "[ -s '$FAKE/callers' ] && ! grep -vx ai-blocker-watch '$FAKE/callers'"
check 'resumed sessions retain their own caller instead of inheriting BlockerWatch' "[ \"\$(grep -c '^interactive$' '$FAKE/resumed-callers')\" = 2 ] && ! grep -q ai-blocker-watch '$FAKE/resumed-callers'"
check 'the Codex session was resumed with its own session ID' "grep -q '|codex thread-abc' '$FAKE/resumed'"
check 'the Claude session got a prompt naming the closed blocker and its note-free wait' "grep -q '|claude claude-1 ai-blocker-watch: the blocker you registered a wait on, o/r#5' '$FAKE/resumed'"
check 'resume runs in the registered directory' "grep -q \"^$(cd "$TMP/work" && pwd)|\" '$FAKE/resumed' || grep -q 'work|' '$FAKE/resumed'"
check 'both waits are marked woken' "[ \"\$(jq -s 'map(select(.state==\"woken\"))|length' '$TMP/home/waits/'*.json)\" = 2 ]"
: > "$FAKE/resumed"
check 'a woken session is never resumed twice' "BW tick && [ ! -s '$FAKE/resumed' ]"

# Propagation up the chain.
echo '{"items":[{"number":5,"repository_url":"https://api.github.com/repos/o/r"}]}' > "$FAKE/closed.json"
echo '[{"number":9,"state":"open","repository_url":"https://api.github.com/repos/o/r"},{"number":8,"state":"closed","repository_url":"https://api.github.com/repos/o/r"}]' > "$FAKE/blocking.json"
rm -f "$TMP/home/last-scan"
check 'tick tells the open issue a closed blocker was blocking' "BW tick && grep -q 'issue comment 9 -R o/r' '$FAKE/comments'"
check 'closed dependents are not commented on' "! grep -q 'issue comment 8' '$FAKE/comments'"
check 'the comment carries a machine marker' "grep -q 'ai-blocker-watch:o/r#5' '$FAKE/comments'"
rm -f "$TMP/home/last-scan"
check 'the same closure is never announced twice' "BW tick && [ \"\$(grep -c 'issue comment 9' '$FAKE/comments')\" = 1 ]"

# One batched search query per tick, never one per repo (issue #549).
: > "$FAKE/calls"
jq '.repos=["o/r","o/r2","o/r3"]' "$TMP/config.json" > "$TMP/config-many.json"
rm -f "$TMP/home/last-scan"
AI_BLOCKER_WATCH_CONFIG="$TMP/config-many.json" BW tick >/dev/null 2>&1
check 'one search query per tick covers every configured repo' "[ \"\$(grep -c 'search/issues' '$FAKE/calls')\" = 1 ]"

# Exactly one machine propagates; every machine still wakes its own sessions.
: > "$FAKE/calls"; : > "$FAKE/comments"
id4="$(mkwait w9 o/r#5 claude s9)"
# The outcome comment on a parked issue is a separate mechanism (#617);
# mark it already posted so this check sees only propagation's own writes.
jq -n --arg m "<!-- ai-blocker-watch:woke:$id4 -->" '[{body:$m}]' > "$FAKE/comments31.json"
jq '.propagate_on_host="some-other-machine"' "$TMP/config.json" > "$TMP/config-off.json"
rm -f "$TMP/home/last-scan"
# Run to completion into a file: `BW tick | grep -q` would SIGPIPE the tick at
# its first output line and never reach the wake.
AI_BLOCKER_WATCH_CONFIG="$TMP/config-off.json" BW tick >"$TMP/off-tick.out" 2>&1
check 'a non-propagating machine says so and still exits zero' "grep -q 'only local wakes run here' '$TMP/off-tick.out'"
check 'a non-propagating machine never searches or comments' "[ \"\$(grep -c 'search/issues' '$FAKE/calls')\" = 0 ] && [ ! -s '$FAKE/comments' ]"
check 'a non-propagating machine still wakes its own sessions' "grep -q '|claude s9' '$FAKE/resumed'"
rm -f "$FAKE/comments31.json"
this_host="$(hostname | tr '[:upper:]' '[:lower:]' | cut -d. -f1)"
: > "$FAKE/calls"; : > "$FAKE/resumed"
jq --arg h "$this_host" '.propagate_on_host=($h | ascii_upcase)' "$TMP/config.json" > "$TMP/config-host.json"
rm -f "$TMP/home/last-scan"
AI_BLOCKER_WATCH_CONFIG="$TMP/config-host.json" BW tick >/dev/null 2>&1
check 'the propagating machine is matched case-insensitively' "[ \"\$(grep -c 'search/issues' '$FAKE/calls')\" -ge 1 ]"

# Failures must be loud and bounded.
id3="$(mkwait wbroken o/r#5 claude broken)"
touch "$FAKE/harness_fail"
check 'a failed resume makes tick exit non-zero' "! BW tick"
check 'a failed resume is retried later' "jq -e '.state==\"waiting\" and .attempts==1' '$TMP/home/waits/$id3.json'"
BW tick >/dev/null 2>&1
check 'after max attempts the wait is left failed for a human' "jq -e '.state==\"failed\" and .attempts==2 and .exit==7' '$TMP/home/waits/$id3.json'"

# A harness program this machine does not have is skipped with a visible error,
# never retried, and never starts a session (issue #549).
jq '.harness.claude=["/nonexistent-machines/claude-bin","{session}"]' "$TMP/config.json" > "$TMP/config-noharness.json"
id5="$(mkwait w10 o/r#5 claude s10)"
: > "$FAKE/resumed"
check 'a missing harness program makes tick exit non-zero' "! AI_BLOCKER_WATCH_CONFIG='$TMP/config-noharness.json' BW tick"
check 'the wait is marked unrunnable without burning attempts' "jq -e '.state==\"unrunnable\" and .attempts==0 and (.error | contains(\"not found on this machine\"))' '$TMP/home/waits/$id5.json'"
check 'an unrunnable wake never starts a session' "[ ! -s '$FAKE/resumed' ]"
rm -f "$FAKE/harness_fail"; touch "$FAKE/fail"; rm -f "$TMP/home/last-scan"
check 'an unreachable GitHub makes tick exit non-zero' "! BW tick"
check 'a failed scan does not advance the scan window' "[ ! -f '$TMP/home/last-scan' ]"
rm -f "$FAKE/fail"
check 'list shows registered waits' "BW list | grep -q \"$id\""
check 'cancel removes a wait' "BW cancel '$id3' && [ ! -f '$TMP/home/waits/$id3.json' ]"

# has-wait is inert (coord-del Step 4B): registration is no longer required.
check 'has-wait is inert and exits 0 for any session' "BW has-wait nobody-at-all"
check 'has-wait says registration is no longer required' "BW has-wait nobody-at-all 2>&1 | grep -q 'registration is no longer required'"
# Unowned-blocker alarm (#550).
old3d="$(date -u -d '3 days ago' +%Y-%m-%dT%H:%M:%SZ)"
fresh="$(date -u -d '10 minutes ago' +%Y-%m-%dT%H:%M:%SZ)"
mkissue(){ # mkissue <n> <body> <comments> <timeline> <blocking> [updatedAt]
  jq -n --arg up "${6:-$old3d}" --arg created "$old3d" --arg body "$2" --argjson comments "$3" --argjson timeline "$4" --argjson blocking "$5" \
    '{data:{repository:{issue:{updatedAt:$up,createdAt:$created,body:$body,comments:{nodes:$comments},timelineItems:{nodes:$timeline},blocking:{nodes:$blocking}}}}}' > "$FAKE/gql_issue_$1.json"
}
jq -n --arg old "$old3d" --arg fresh "$fresh" '{data:{repository:{issues:{pageInfo:{hasNextPage:false,endCursor:null},nodes:[
  {number:20,blockedBy:{nodes:[{number:7,state:"OPEN",title:"gate bug",repository:{nameWithOwner:"o/r"},assignees:{totalCount:0}}]}},
  {number:21,blockedBy:{nodes:[{number:6,state:"OPEN",title:"assigned blocker",repository:{nameWithOwner:"o/r"},assignees:{totalCount:1}}]}},
  {number:25,blockedBy:{nodes:[{number:20,state:"OPEN",title:"chain parent",repository:{nameWithOwner:"o/r"},assignees:{totalCount:1}}]}},
  {number:30,blockedBy:{nodes:[{number:8,state:"OPEN",title:"marker blocker",repository:{nameWithOwner:"o/r"},assignees:{totalCount:0}}]}},
  {number:31,blockedBy:{nodes:[{number:9,state:"OPEN",title:"pr blocker",repository:{nameWithOwner:"o/r"},assignees:{totalCount:0}}]}},
  {number:32,blockedBy:{nodes:[{number:10,state:"OPEN",title:"fresh blocker",repository:{nameWithOwner:"o/r"},assignees:{totalCount:0}}]}}
]}}}}' > "$FAKE/gql_parents.json"
mkissue 7 "gate bug" '[]' '[{"source":{"number":1,"state":"CLOSED"}}]' '[{"number":20,"state":"OPEN","repository":{"nameWithOwner":"o/r"}}]'
mkissue 20 "" '[]' '[]' '[{"number":25,"state":"OPEN","repository":{"nameWithOwner":"o/r"}}]'
mkissue 25 "" '[]' '[]' '[]'
mkissue 8 "" '[{"body":"owner: claude/session-9","createdAt":"2000-01-01T00:00:00Z"}]' '[]' '[]'
mkissue 9 "" '[]' '[{"source":{"number":2,"state":"OPEN"}}]' '[]'
mkissue 10 "" '[]' '[]' '[]' "$fresh"
day="$(date -u +%Y-%m-%d)"
check 'finding an unowned stalled blocker is not a failure' "BW alarm"
check 'the stalled blocker gets one marked request-for-owner comment' "grep -q 'ai-blocker-watch:unowned:o/r#7' '$FAKE/comments'"
check 'an assignee, an owner line, an open pull request and fresh activity each prevent the alarm' "! grep -qE 'unowned:o/r#(6|8|9|10)\b' '$FAKE/comments'"
check 'the stalled blocker is listed in a newly opened digest issue' "grep -q 'issue create' '$FAKE/calls' && grep -q \"ai-blocker-watch digest $day\" '$FAKE/calls'"
check 'a chain three deep is escalated in the digest' "grep -q 'Priority' '$TMP/home/digest-$day.md' && grep -q 'chain 3 deep' '$TMP/home/digest-$day.md'"
check 'owned or active blockers stay out of the digest' "! grep -qE 'o/r#(6|8|9|10)\b' '$TMP/home/digest-$day.md'"

# Second scan: GitHub now holds our comment on #7 — no re-post, no digest churn.
# updatedAt describes the same comment, so a separate clock read would invent activity.
alarm_at="$(date -u -d '2 hours ago' +%Y-%m-%dT%H:%M:%SZ)"
alarmcmt="$(jq -n --arg at "$alarm_at" '[{body:"<!-- ai-blocker-watch:unowned:o/r#7 --> take it",createdAt:$at}]')"
mkissue 7 "gate bug" "$alarmcmt" '[{"source":{"number":1,"state":"CLOSED"}}]' '[{"number":20,"state":"OPEN","repository":{"nameWithOwner":"o/r"}}]' "$alarm_at"
echo "[{\"number\":31,\"title\":\"ai-blocker-watch digest $day\"}]" > "$FAKE/digest_search.json"
rm -f "$FAKE/edited"
c_before="$(grep -c 'issue comment' "$FAKE/comments")"
la_before="$(cat "$TMP/home/last-alarm")"
# The scan clock has whole-second resolution; without this sleep the second
# alarm can start inside the same second as the first and "advanced" reads
# as "unchanged" (seen failing a merge-group run exactly that way).
sleep 1.1
if BW alarm && [ "$(grep -c 'issue comment' "$FAKE/comments")" = "$c_before" ] && [ ! -e "$FAKE/edited" ] && [ "$(cat "$TMP/home/last-alarm")" != "$la_before" ]; then
  ok 'a re-scan neither re-posts nor edits an unchanged digest, but advances the scan clock'
else bad 'a re-scan neither re-posts nor edits an unchanged digest, but advances the scan clock'; fi

dry_before="$(grep -cE 'issue (create|edit|comment)' "$FAKE/calls")"
la_dry="$(cat "$TMP/home/last-alarm")"
check 'dry run neither posts nor advances the scan clock' "BW alarm --dry-run && [ \"\$(grep -cE 'issue (create|edit|comment)' "$FAKE/calls")\" = \"\$dry_before\" ] && [ \"\$(cat "$TMP/home/last-alarm")\" = \"\$la_dry\" ]"

# The blocker gains an owner: the digest is updated to all clear, not duplicated.
jq '(.data.repository.issues.nodes[0].blockedBy.nodes[0].assignees.totalCount)=1' "$FAKE/gql_parents.json" > "$FAKE/gql_parents.json.new" && mv "$FAKE/gql_parents.json.new" "$FAKE/gql_parents.json"
check 'a stall that gains an owner updates the digest to all clear' "BW alarm && grep -q 'issue edit 31' '$FAKE/edited' && grep -q 'No open blocker older than' '$TMP/home/digest-$day.md'"

la_fail="$(cat "$TMP/home/last-alarm")"
touch "$FAKE/fail"
check 'a failed scan exits non-zero and does not advance the scan clock' "! BW alarm && [ \"\$(cat "$TMP/home/last-alarm")\" = \"\$la_fail\" ]"
rm -f "$FAKE/fail"

g_before="$(grep -c graphql "$FAKE/calls")"
check 'a tick inside the alarm interval does not rescan' "BW tick && [ \"\$(grep -c graphql "$FAKE/calls")\" = \"\$g_before\" ]"

jq '.alarm_enabled=false' "$TMP/config.json" > "$TMP/config-noalarm.json"
check 'a disabled alarm refuses to run standalone' "! AI_BLOCKER_WATCH_CONFIG='$TMP/config-noalarm.json' BW alarm"

# Only the machine named by propagate_on_host may post alarm comments and
# digests; every other machine must leave GitHub untouched.
jq '.propagate_on_host="not-this-machine-xyz"' "$TMP/config.json" > "$TMP/config-foreign.json"
gate_before="$(grep -cE 'issue (create|edit|comment)' "$FAKE/calls")"
la_gate="$(cat "$TMP/home/last-alarm" 2>/dev/null || printf none)"
check 'a foreign host runs no alarm posting and advances no clock' "AI_BLOCKER_WATCH_CONFIG='$TMP/config-foreign.json' BW alarm && [ \"\$(grep -cE 'issue (create|edit|comment)' "$FAKE/calls")\" = \"\$gate_before\" ] && [ \"\$(cat "$TMP/home/last-alarm")\" = \"\$la_gate\" ]"

# Blocked-by link maintenance from db-work-scope depends_on fences (#596).
fence(){ printf '```db-work-scope\nstatus: ready\nwork_type: repo-maintenance\nroute: repo-maintenance\npriority: 100\ndepends_on: %s\nobjects:\n```\n' "$1"; }
lnode(){ jq -n --argjson n "$1" --argjson did "$2" --arg body "$3" --argjson bb "$4" \
  '{number:$n,databaseId:$did,body:$body,blockedBy:{nodes:($bb|map({number:.}))}}'; }
lnodes(){ rm -f "$FAKE/gql_parents.json"; jq -n --argjson nodes "$1" '{data:{repository:{issues:{pageInfo:{hasNextPage:false,endCursor:null},nodes:$nodes}}}}' > "$FAKE/gql_links.json"; }
check 'shipped config enables link maintenance' "jq -e '.links_enabled == true and (.links_interval_minutes | type == \"number\" and . > 0)' '$ROOT/config/blocker-watch.json'"
: > "$FAKE/calls"; rm -f "$FAKE/links" "$TMP/home/last-links"
lnodes "[$(lnode 20 220 "$(fence 7)" '[]'), $(lnode 7 207 'gate bug' '[]')]"
check 'a tick records a missing blocked-by link from a depends_on fence' "BW tick && grep -q linked '$FAKE/links'"
check 'the link used the blocker id found in the open-issue scan' "grep -q 'issue_id=207' '$FAKE/calls'"
check 'the links scan clock advanced' "[ -f '$TMP/home/last-links' ]"

: > "$FAKE/calls"; rm -f "$FAKE/links" "$TMP/home/last-links"
lnodes "[$(lnode 20 220 "$(fence 7)" '[7]'), $(lnode 7 207 'gate bug' '[]')]"
check 'a present link is left alone' "BW tick && [ ! -f '$FAKE/links' ]"

: > "$FAKE/calls"; rm -f "$FAKE/links" "$TMP/home/last-links"
lnodes "[$(lnode 21 221 "$(fence soon)" '[]'), $(lnode 22 222 'two fences
```db-work-scope
depends_on: 7
```
```db-work-scope
depends_on: 8
```' '[]')]"
BW tick > /dev/null 2> "$TMP/links-err.out"
check 'malformed fences are skipped and counted, never a failure' "grep -q 'malformed db-work-scope' '$TMP/links-err.out' && [ ! -f '$FAKE/links' ]"
check 'the malformed count is reported in the tick log' "grep -q 'skipped 2 malformed' '$TMP/links-err.out'"

: > "$FAKE/calls"; rm -f "$FAKE/links" "$TMP/home/last-links"
lnodes "[$(lnode 23 223 "$(fence '#7, 12')" '[]'), $(lnode 7 207 'gate bug' '[]')]"
check '#-prefixed and comma-listed deps each get a link' "BW tick && [ \"\$(grep -c linked '$FAKE/links')\" = 2 ]"
check 'an open blocker resolves its id without an extra read' "grep -q 'issue_id=207' '$FAKE/calls'"
check 'a closed or absent blocker falls back to one REST read' "grep -q 'repos/o/r/issues/12' '$FAKE/calls' && grep -q 'issue_id=1' '$FAKE/calls'"

: > "$FAKE/calls"; rm -f "$FAKE/links" "$TMP/home/last-links"
lnodes "[$(lnode 24 224 "$(fence 24)" '[]')]"
BW tick > /dev/null 2> "$TMP/links-err.out"
check 'a self-dependency is skipped, not posted' "[ ! -f '$FAKE/links' ] && grep -q 'names itself' '$TMP/links-err.out'"

: > "$FAKE/calls"; rm -f "$FAKE/links"
lnodes "[$(lnode 20 220 "$(fence 7)" '[]'), $(lnode 7 207 'gate bug' '[]')]"
check 'a dry run records no link' "BW links --dry-run 2> '$TMP/links-dry.out' && [ ! -f '$FAKE/links' ] && grep -q 'would record o/r#20 is blocked by o/r#7' '$TMP/links-dry.out'"
check 'a standalone links run creates the link' "BW links && grep -q linked '$FAKE/links'"
ll_before="$(grep -c databaseId "$FAKE/calls")"
check 'a tick inside the links interval does not rescan' "BW tick && [ \"\$(grep -c databaseId '$FAKE/calls')\" = \"\$ll_before\" ]"
jq '.links_enabled=false' "$TMP/config.json" > "$TMP/config-nolinks.json"
check 'a disabled links config refuses a standalone run' "! AI_BLOCKER_WATCH_CONFIG='$TMP/config-nolinks.json' BW links"
gate_before="$(grep -c databaseId "$FAKE/calls")"
ll_gate="$(cat "$TMP/home/last-links" 2>/dev/null || printf none)"
# The standalone run above created $FAKE/links; remove it so absence below
# proves the foreign host posted nothing.
rm -f "$FAKE/links"
check 'a foreign host neither reads nor posts links' "AI_BLOCKER_WATCH_CONFIG='$TMP/config-foreign.json' BW links && [ \"\$(grep -c databaseId '$FAKE/calls')\" = \"\$gate_before\" ] && [ ! -f '$FAKE/links' ] && [ \"\$(cat "$TMP/home/last-links")\" = \"\$ll_gate\" ]"
touch "$FAKE/fail"
check 'an unreachable GitHub fails the links run and writes no clock' "! BW links && [ \"\$(cat "$TMP/home/last-links")\" = \"\$ll_gate\" ]"
rm -f "$FAKE/fail"

mkdir -p "$TMP/transcripts" "$TMP/mainco" "$TMP/gone"
jq --arg t "$TMP/transcripts/{session}.jsonl" --arg h "$TMP/harness" \
  '.transcript_glob.claude=$t | .transcript_glob.codex=$t
   | .harness_fresh.claude=[$h,"fresh-claude","{prompt}"]
   | .harness_fresh.codex=[$h,"fresh-codex","{prompt}"]
   | .alarm_enabled=false | .links_enabled=false' \
  "$TMP/config.json" > "$TMP/config-modes.json"
BW2(){ AI_BLOCKER_WATCH_HOME="$TMP/home2" AI_BLOCKER_WATCH_CONFIG="$TMP/config-modes.json" "$SCRIPT" "$@"; }
W2="$TMP/home2/waits"

check 'shipped config carries the parked labels, fresh commands and transcript globs' \
  "jq -e '.parked_label and .resumed_label and (.find_owners|length>0) and (.harness_fresh|has(\"claude\") and has(\"codex\") and has(\"zcode\") and has(\"mimo\")) and (.transcript_glob|has(\"claude\"))' '$ROOT/config/blocker-watch.json'"
# wait is inert (coord-del Step 4B): registration and --park are gone.
check 'wait is inert under the modes config too' "BW2 wait o/r#5 --harness claude --session x --park 'y' 2>&1 | grep -q 'registration is no longer required'"
: > "$FAKE/created"
check 'wait creates no registration and no parked issue' "BW2 wait o/r#5 --harness claude --session x --park 'y' && [ ! -s '$FAKE/created' ]"

# Legacy wait fixtures for the wake-mode tests below (machinery kept).
rm -f "$W2"/*.json 2>/dev/null

# Wake/propagate machinery is kept for legacy waits.

# Mode 1: the folder and the transcript are both still there.
echo closed > "$FAKE/state5"
busy_id="$(mkwait busy-1 o/r#5 codex busy-1 waiting 0 '' 'o/r#31' "$TMP/work" "$W2")"
touch "$TMP/transcripts/busy-1.jsonl" "$FAKE/active_writer"
: > "$FAKE/comments"
check 'active Codex writer leaves the wait queued without spending an attempt' \
  "BW2 tick && jq -e '.state==\"waiting\" and .attempts==0 and .active_writer_at!=null' '$W2/$busy_id.json' && ! grep -q 'issue comment 31' '$FAKE/comments'"
check 'repeated active writer responses remain queued' \
  "BW2 tick && jq -e '.state==\"waiting\" and .attempts==0' '$W2/$busy_id.json'"
rm -f "$FAKE/active_writer"
check 'queued Codex wait resumes after the writer releases' \
  "BW2 tick && jq -e '.state==\"woken\" and .attempts==1' '$W2/$busy_id.json'"
rm -f "$W2/$busy_id.json"

# A Codex multi-agent v2 child has a real transcript and folder, but the CLI
# refuses to resume it through its parent. The parked brief must start a new
# independent session in the main checkout instead.
child_id="$(mkwait child-1 o/r#5 codex child-1 waiting 0 '' 'o/r#31' "$TMP/work" "$W2" "$TMP/mainco")"
printf '%s\n' '{"type":"session_meta","payload":{"id":"child-1","source":{"subagent":{"thread_spawn":{"parent_thread_id":"parent-1"}}}}}' > "$TMP/transcripts/child-1.jsonl"
: > "$FAKE/resumed"; : > "$FAKE/comments"
BW2 tick >/dev/null 2>&1
check 'Codex child starts a fresh session with its parked context' \
  "grep -q '^$TMP/mainco|fresh-codex' '$FAKE/resumed' && grep -q 'issues/31' '$FAKE/resumed' && grep -q 'Read that issue and all of its comments first' '$FAKE/resumed' && grep -q 'own worktree from current upstream before you edit anything' '$FAKE/resumed' && grep -q 'comment the result on that issue' '$FAKE/resumed' && grep -q 'cannot be resumed independently' '$FAKE/resumed' && jq -e '.mode==\"fresh\" and .state==\"woken\" and .attempts==1' '$W2/$child_id.json'"
check 'Codex child is never falsely resumed or invoked twice' \
  "! grep -q '|codex child-1' '$FAKE/resumed' && [ \"\$(wc -l < '$FAKE/resumed')\" = 1 ] && [ \"\$(grep -c 'issue comment 31' '$FAKE/comments')\" = 1 ] && grep -q 'Started a fresh codex session' '$FAKE/comments' && ! grep -q 'Resumed the original codex session' '$FAKE/comments'"
rm -f "$W2/$child_id.json"

top_id="$(mkwait top-1 o/r#5 codex top-1 waiting 0 '' 'o/r#31' "$TMP/work" "$W2")"
printf '%s\n' '{"type":"session_meta","payload":{"id":"top-1","source":{"cli":{}}}}' > "$TMP/transcripts/top-1.jsonl"
: > "$FAKE/resumed"
BW2 tick >/dev/null 2>&1
check 'top-level Codex still resumes its exact session' \
  "grep -q '|codex top-1' '$FAKE/resumed' && jq -e '.mode==\"resumed\" and .state==\"woken\"' '$W2/$top_id.json'"
rm -f "$W2/$top_id.json"

unsafe_id="$(mkwait child-no-fresh o/r#5 codex child-no-fresh waiting 0 '' 'o/r#31' "$TMP/work" "$W2")"
printf '%s\n' '{"type":"session_meta","payload":{"id":"child-no-fresh","source":{"subagent":{"thread_spawn":{"parent_thread_id":"parent-1"}}}}}' > "$TMP/transcripts/child-no-fresh.jsonl"
: > "$FAKE/resumed"; : > "$FAKE/comments"
check 'Codex child without a safe fresh route fails visibly' \
  "! BW2 tick && jq -e '.state==\"orphaned\" and .attempts==0' '$W2/$unsafe_id.json' && grep -q 'cannot be resumed independently' '$FAKE/comments' && [ ! -s '$FAKE/resumed' ]"
rm -f "$W2/$unsafe_id.json"

rid="$(mkwait live-1 o/r#5 claude live-1 waiting 0 '' 'o/r#31' "$TMP/work" "$W2")"
touch "$TMP/transcripts/live-1.jsonl"
: > "$FAKE/resumed"; : > "$FAKE/comments"; : > "$FAKE/edited"
BW2 tick >/dev/null 2>&1
check 'wake resumes the original session when the folder and transcript exist' \
  "grep -q '|claude live-1' '$FAKE/resumed' && jq -e '.mode==\"resumed\" and .state==\"woken\"' '$W2/$rid.json'"
check 'a wake writes one outcome comment on the parked issue and swaps its label' \
  "[ \"\$(grep -c 'issue comment 31' '$FAKE/comments')\" = 1 ] && grep -q 'Resumed the original claude session' '$FAKE/comments' && grep -q -- '--remove-label parked' '$FAKE/edited' && grep -q -- '--add-label resumed' '$FAKE/edited'"

# Mode 2: the worktree was deleted, so a brand-new session starts in the main checkout.
gid="$(mkwait gone-1 o/r#5 claude gone-1 waiting 0 '' 'o/r#31' "$TMP/gone" "$W2" "$TMP/mainco")"
rm -rf "$TMP/gone"
: > "$FAKE/resumed"; : > "$FAKE/comments"
BW2 tick >/dev/null 2>&1
check 'wake starts a fresh session in the main checkout when the folder is gone' \
  "grep -q 'fresh-claude' '$FAKE/resumed' && grep -q \"^$TMP/mainco|\" '$FAKE/resumed' && jq -e '.mode==\"fresh\" and .state==\"woken\"' '$W2/$gid.json'"
check 'the fresh session is told to read the parked issue and make its own worktree' \
  "grep -q 'issues/31' '$FAKE/resumed' && grep -q 'own worktree from current upstream' '$FAKE/resumed'"
check 'the fresh outcome is reported on the parked issue' \
  "grep -q 'Started a fresh claude session' '$FAKE/comments'"

# The same outcome is never posted twice.
jq '.state="waiting"' "$W2/$gid.json" > "$W2/$gid.new" && mv "$W2/$gid.new" "$W2/$gid.json"
jq -n --arg m "<!-- ai-blocker-watch:woke:$gid -->" '[{body:$m}]' > "$FAKE/comments31.json"
: > "$FAKE/comments"
BW2 tick >/dev/null 2>&1
check 'an outcome already on the parked issue is never posted twice' "[ ! -s '$FAKE/comments' ]"
rm -f "$FAKE/comments31.json" "$W2/$gid.json"

# Mode 3: nothing can restart it — say so on the issue and fail the tick.
mkdir -p "$TMP/vanished"
oid="$(mkwait orph-1 o/r#5 claude orph-1 waiting 0 '' 'o/r#31' "$TMP/vanished" "$W2" '')"
rm -rf "$TMP/vanished"
: > "$FAKE/comments"; : > "$FAKE/resumed"
check 'a wait nothing can restart fails the tick' "! BW2 tick"
check 'an orphaned wait is marked and explained on its parked issue' \
  "jq -e '.state==\"orphaned\"' '$W2/$oid.json' && grep -q 'A person must pick it up' '$FAKE/comments' && [ ! -s '$FAKE/resumed' ]"
rm -f "$W2/$oid.json"

# An old record, registered before parked issues existed, still resumes as before.
jq -n --arg cwd "$TMP/work" '{id:"old-1",blocker:"o/r#5",for:"",note:"",harness:"claude",session:"old-1",cwd:$cwd,registered_at:"2026-01-01T00:00:00Z",state:"waiting",attempts:0}' > "$W2/old-1.json"
touch "$TMP/transcripts/old-1.jsonl"
: > "$FAKE/resumed"; : > "$FAKE/comments"
BW2 tick >/dev/null 2>&1
check 'an old record without a parked issue still resumes and comments nowhere' \
  "grep -q '|claude old-1' '$FAKE/resumed' && [ ! -s '$FAKE/comments' ] && jq -e '.state==\"woken\"' '$W2/old-1.json'"

# A wait on a time, and a wait released by whichever comes first.
echo open > "$FAKE/state5"
soon="$(date -u -d '+2 hours' +%Y-%m-%dT%H:%M:%SZ)"; past="$(date -u -d '-2 hours' +%Y-%m-%dT%H:%M:%SZ)"
tid="$(mkwait time-1 '' claude time-1 waiting 0 '' '' "$TMP/work" "$W2")"
jq --arg u "$soon" '.until=$u' "$W2/$tid.json" > "$W2/$tid.new" && mv "$W2/$tid.new" "$W2/$tid.json"
touch "$TMP/transcripts/time-1.jsonl"
: > "$FAKE/resumed"
check 'a time-only wait has no blocker and a deadline' "jq -e '.blocker==\"\" and .until!=\"\"' '$W2/$tid.json'"
check 'a time wait does not wake early' "BW2 tick && [ ! -s '$FAKE/resumed' ]"
jq --arg u "$past" '.until=$u' "$W2/$tid.json" > "$W2/$tid.new" && mv "$W2/$tid.new" "$W2/$tid.json"
BW2 tick >/dev/null 2>&1
check 'a time wait wakes once its time has passed' \
  "grep -q '|claude time-1' '$FAKE/resumed' && grep -q 'called back at' '$FAKE/resumed'"
cid="$(mkwait both-1 o/r#5 claude both-1 waiting 0 '' '' "$TMP/work" "$W2")"
jq --arg u "$soon" '.until=$u' "$W2/$cid.json" > "$W2/$cid.new" && mv "$W2/$cid.new" "$W2/$cid.json"
touch "$TMP/transcripts/both-1.jsonl"
: > "$FAKE/resumed"
check 'a combined wait waits for whichever comes first' "BW2 tick && [ ! -s '$FAKE/resumed' ]"
echo closed > "$FAKE/state5"
BW2 tick >/dev/null 2>&1
check 'a combined wait wakes when the blocker closes first' \
  "grep -q '|claude both-1' '$FAKE/resumed' && jq -e '.state==\"woken\"' '$W2/$cid.json'"

# A blocking pull request that closed unmerged must say so.
echo '{"merged":false}' > "$FAKE/pull5.json"
echo pr > "$FAKE/is_pr"
prid="$(mkwait pr-1 o/r#5 claude pr-1 waiting 0 '' 'o/r#31' "$TMP/work" "$W2")"
touch "$TMP/transcripts/pr-1.jsonl"
: > "$FAKE/resumed"
BW2 tick >/dev/null 2>&1
check 'wake says when a blocking pull request closed unmerged' \
  "grep -q 'WITHOUT being merged' '$FAKE/resumed'"
rm -f "$FAKE/is_pr" "$W2/$prid.json"

# Plain-language search across the configured owners.
jq -n '[{repository:{nameWithOwner:"o/r"},number:31,title:"product description extraction",state:"OPEN",updatedAt:"2026-09-18T10:00:00Z",url:"https://github.com/o/r/issues/31"}]' > "$FAKE/find.json"
check 'find prints matching parked work' "BW2 find description extraction | grep -q 'o/r#31'"
check 'find searches the configured owners and both labels' \
  "[ \"\$(BW2 find description extraction >/dev/null 2>&1; grep -c 'search issues' '$FAKE/calls')\" -ge 2 ]"
echo '[]' > "$FAKE/find.json"
check 'find reports no match plainly' "BW2 find nothing here 2>&1 | grep -q 'no parked work matches'"
check 'list shows registered waits' "BW2 list | grep -qE 'woken|waiting|failed|orphaned|unrunnable'"

# Replay (#658 P5): 240 open issues over three pages, 60 missing depends_on
# links (to owned blockers, which the alarm must skip) and 60 parents of
# unowned blockers. One tick with both scans due must walk each repo's open
# issues once, create every link, and alarm on every unowned blocker. Set
# AI_BLOCKER_WATCH_OLD to a previous build to compare outcomes and calls.
AI_BLOCKER_WATCH_OLD="${AI_BLOCKER_WATCH_OLD:-}"
# The node budget is raised so every candidate is read; the budget has its own path.
jq '.alarm_max_nodes = 500' "$TMP/config.json" > "$TMP/config-replay.json"
replay(){ # replay <script>: fresh state, both scans due, one tick
  rm -rf "$TMP/home" "$FAKE/links" "$FAKE/comments" "$FAKE/created" "$FAKE/edited" "$FAKE"/gql_issue_*.json "$FAKE/digest_search.json"; : > "$FAKE/calls"
  AI_BLOCKER_WATCH_CONFIG="$TMP/config-replay.json" "$1" tick > "$TMP/replay.out" 2>&1
}
rnodes=""; pnodes=""
for i in $(seq 101 220); do
  if [ "$i" -le 160 ]; then rnodes="$rnodes$(lnode "$i" "$((i+1000))" "$(fence "$((i+120))")" '[]'),"
    rnodes="$rnodes{\"number\":$((i+120)),\"databaseId\":$((i+1120)),\"title\":\"owned $((i+120))\",\"assignees\":{\"totalCount\":1},\"body\":\"\",\"blockedBy\":{\"nodes\":[]}},"
  else rnodes="$rnodes$(lnode "$i" "$((i+1000))" "blocker $i" '[]'),"
    pnodes="$pnodes{\"number\":$((i-120)),\"blockedBy\":{\"nodes\":[{\"number\":$i,\"state\":\"OPEN\",\"title\":\"blocker $i\",\"repository\":{\"nameWithOwner\":\"o/r\"},\"assignees\":{\"totalCount\":0}}]}},"; fi
done
lnodes "[${rnodes%,}]"
jq -n --argjson nodes "[${pnodes%,}]" '{data:{repository:{issues:{pageInfo:{hasNextPage:false,endCursor:null},nodes:$nodes}}}}' > "$FAKE/gql_parents.json"
replay "$SCRIPT"
check 'replay: every one of 60 missing links is created once' "[ \"\$(grep -c linked '$FAKE/links')\" = 60 ]"
check 'replay: every one of 60 unowned blockers gets its owner request' "[ \"\$(grep -c 'ai-blocker-watch:unowned:' '$FAKE/comments')\" = 60 ]"
check 'replay: both scans share one three-page open-issue walk' "[ \"\$(grep -c 'states:OPEN' '$FAKE/calls')\" = 3 ] && grep -q 'after=200' '$FAKE/calls'"
if [ -n "$AI_BLOCKER_WATCH_OLD" ]; then # compare against a previous build
  sort "$FAKE/comments" > "$TMP/new.comments"; cp "$FAKE/links" "$TMP/new.links"; new_calls="$(wc -l < "$FAKE/calls")"
  replay "$AI_BLOCKER_WATCH_OLD"; sort "$FAKE/comments" > "$TMP/old.comments"
  check 'replay: outcomes match the previous build' "cmp -s '$TMP/new.comments' '$TMP/old.comments' && cmp -s '$TMP/new.links' '$FAKE/links'"
  printf '  replay calls: previous %s, now %s\n' "$(wc -l < "$FAKE/calls")" "$new_calls"
fi

# A link created this tick is seen by the same tick's alarm without a re-read.
lnodes "[$(lnode 50 250 "$(fence 51)" '[]'), {\"number\":51,\"databaseId\":251,\"title\":\"new unowned blocker\",\"assignees\":{\"totalCount\":0},\"body\":\"\",\"blockedBy\":{\"nodes\":[]}}]"
replay "$SCRIPT"
check 'a new link to an unowned blocker is alarmed in the same tick' "grep -q linked '$FAKE/links' && grep -q 'ai-blocker-watch:unowned:o/r#51' '$FAKE/comments' && [ \"\$(grep -c 'states:OPEN' '$FAKE/calls')\" = 1 ]"
check 'a failed snapshot edit drops the copy instead of crashing' "grep -q '^snapshot_drop()' '$SCRIPT'"

# Scans share a tick: a due scan pulls the other forward from half its interval, never sooner.
mkdir -p "$TMP/home"; rm -f "$FAKE/links"
date -u -d '70 minutes ago' +%Y-%m-%dT%H:%M:%SZ > "$TMP/home/last-alarm"
date -u -d '35 minutes ago' +%Y-%m-%dT%H:%M:%SZ > "$TMP/home/last-links"; ll="$(cat "$TMP/home/last-links")"
AI_BLOCKER_WATCH_CONFIG="$TMP/config-replay.json" BW tick >/dev/null 2>&1
check 'a due alarm pulls the links scan forward past half its interval' "[ \"\$(cat '$TMP/home/last-links')\" != \"$ll\" ]"
date -u -d '70 minutes ago' +%Y-%m-%dT%H:%M:%SZ > "$TMP/home/last-alarm"
date -u -d '20 minutes ago' +%Y-%m-%dT%H:%M:%SZ > "$TMP/home/last-links"; ll="$(cat "$TMP/home/last-links")"
AI_BLOCKER_WATCH_CONFIG="$TMP/config-replay.json" BW tick >/dev/null 2>&1
check 'a links scan inside half its interval is not pulled forward' "[ \"\$(cat '$TMP/home/last-links')\" = \"$ll\" ]"

# A depends_on naming a pull request is skipped, never a failed scan (the
# refused link otherwise re-ran the full scan every tick).
: > "$FAKE/calls"; rm -f "$FAKE/links" "$TMP/home/last-links"; touch "$FAKE/is_pr"
lnodes "[$(lnode 24 224 "$(fence 5)" '[]')]"
check 'a pull request named in depends_on is skipped without failing the scan' "BW tick 2>'$TMP/pr-links.err' && [ ! -f '$FAKE/links' ] && [ -f '$TMP/home/last-links' ] && grep -q 'is a pull request' '$TMP/pr-links.err'"
rm -f "$FAKE/is_pr"

mkdir "$TMP/home/tick.lock"
check 'a running tick blocks a second one without doing work' "BW tick 2>&1 | grep -q 'another tick is running'"
check 'a fire that hits a live tick leaves a catch-up marker' "[ -f '$TMP/home/tick.misd' ]"
rmdir "$TMP/home/tick.lock"
# A marker left from a killed run is consumed once, not treated as new demand.
: > "$TMP/home/tick.misd"
BW tick >"$TMP/tick-catchup.out" 2>&1
check 'a successful tick consumes a leftover catch-up marker' "[ ! -f '$TMP/home/tick.misd' ]"
check 'the leftover marker does not request a second body run' \
  "[ \"\$(grep -c 'tick catch-up' '$TMP/tick-catchup.out' || true)\" = 0 ]"
# A fire that lands while this tick holds the lock is owed work now.
touch "$FAKE/write-misd"
BW tick >"$TMP/tick-concurrent.out" 2>&1
check 'a concurrent fire during a tick triggers one catch-up body' \
  "grep -q 'tick catch-up after a concurrent fire hit the live lock' '$TMP/tick-concurrent.out'"
check 'catch-up clears the marker' "[ ! -f '$TMP/home/tick.misd' ]"
check 'catch-up does not leak the tick lock' "[ ! -d '$TMP/home/tick.lock' ]"
BW tick >"$TMP/tick-after.out" 2>&1
check 'a tick after catch-up can take the lock' \
  "! grep -q 'another tick is running' '$TMP/tick-after.out'"

# Scheduler commands are always stubbed. A repair can register once, and the
# following read has to observe the change before ensure succeeds.
SCHED="$TMP/scheduler"
mkdir -p "$SCHED/windows" "$SCHED/unix"

cat > "$SCHED/windows/schtasks.exe" <<'STUB'
#!/bin/sh
echo 'unexpected real scheduler fallback' >&2
exit 2
STUB
cat > "$SCHED/windows/cygpath" <<'STUB'
#!/bin/sh
printf '%s\n' "$2"
STUB
cat > "$SCHED/windows/powershell.exe" <<'STUB'
#!/bin/sh
printf '%s\n' "$@" > "$SCHED/native-args"
for arg do
  if [ "$arg" = -Check ]; then
    printf 'read\n' >> "$SCHED/calls"
    case "$(cat "$SCHED/task")" in
      current) exit 0 ;;
      absent|stale) exit 3 ;;
      inaccessible) echo 'Access denied by scheduler' >&2; exit 2 ;;
    esac
  fi
done
printf 'write\n' >> "$SCHED/calls"
case "$SCHED_WRITE" in
  refused) echo 'Registration refused' >&2; exit 2 ;;
  ignored) exit 0 ;;
  *) printf current > "$SCHED/task" ;;
esac
STUB
cat > "$SCHED/unix/crontab" <<'STUB'
#!/bin/sh
if [ "$1" = -l ]; then
  printf 'read\n' >> "$SCHED/calls"
  [ "$SCHED_READ" != refused ] || { echo 'crontab: permission denied' >&2; exit 1; }
  [ -f "$SCHED/crontab" ] || { echo 'no crontab for tester' >&2; exit 1; }
  cat "$SCHED/crontab"
  exit 0
fi
printf 'write\n' >> "$SCHED/calls"
cat "$1" > "$SCHED/crontab"
STUB
chmod +x "$SCHED/windows/"* "$SCHED/unix/crontab"
bw_timer() {
  local platform="$1"
  shift
  PATH="$SCHED/$platform:$PATH" SCHED="$SCHED" AI_BLOCKER_WATCH_HOME="$SCHED/watcher" "$SCRIPT" "$@"
}
schedule_result() {
  local expected_rc="$1" expected_calls="$2"
  shift 2
  local rc=0
  bw_timer "$@" > "$SCHED/output" 2>&1 || rc=$?
  [ "$rc" -eq "$expected_rc" ] && [ "$(paste -sd ' ' "$SCHED/calls")" = "$expected_calls" ]
}
for state in current absent stale inaccessible; do
  printf '%s' "$state" > "$SCHED/task"
  : > "$SCHED/calls"
  case "$state" in
    current) check 'Windows current BlockerWatch only reads' "schedule_result 0 'read' windows schedule-ensure" ;;
    absent|stale) check "Windows $state BlockerWatch registers once and verifies" "schedule_result 0 'read write read' windows schedule-ensure" ;;
    inaccessible) check 'Windows access failure stays visible without a write' "schedule_result 2 'read' windows schedule-ensure && grep -q 'Access denied' '$SCHED/output'" ;;
  esac
done
for outcome in refused ignored; do
  printf stale > "$SCHED/task"
  : > "$SCHED/calls"
  case "$outcome" in
    refused) check 'Windows registration refusal is visible without a retry' "SCHED_WRITE=refused schedule_result 2 'read write' windows schedule-ensure && grep -q 'Registration refused' '$SCHED/output'" ;;
    ignored) check 'Windows healthy write response cannot replace a recheck' "SCHED_WRITE=ignored schedule_result 2 'read write read' windows schedule-ensure && grep -q 'could not be verified' '$SCHED/output'" ;;
  esac
done
check 'Windows checker invokes native read-only mode for this launcher' \
  "grep -qFx -- '-Check' '$SCHED/native-args' && grep -qFx '$SCRIPT' '$SCHED/native-args' && [ ! -d '$SCHED/watcher' ]"

case "$OSTYPE" in
  msys*|cygwin*|win*) ;;
  *)
    : > "$SCHED/calls"
    check 'Unix absent BlockerWatch gets one repair and a recheck' "schedule_result 0 'read read write read' unix schedule-ensure"
    job="$(tail -n 1 "$SCHED/crontab")"
    foreign="3 4 * * * echo \"$job\""
    printf '%s\n' "$foreign" >> "$SCHED/crontab"
    : > "$SCHED/calls"
    check 'Unix correct BlockerWatch and unrelated mention only read' "schedule_result 0 'read' unix schedule-ensure"
    sed -i 's@/bin/ai-blocker-watch@/standalone/bin/ai-blocker-watch@' "$SCHED/crontab"
    foreign="$(tail -n 1 "$SCHED/crontab")"
    : > "$SCHED/calls"
    check 'Unix stale launcher is replaced without changing other entries' \
      "schedule_result 0 'read read write read' unix schedule-ensure && grep -qFx \"\$job\" '$SCHED/crontab' && grep -qFx \"\$foreign\" '$SCHED/crontab'"
    : > "$SCHED/calls"
    check 'Unix inaccessible crontab is visible without a write' \
      "SCHED_READ=refused schedule_result 2 'read' unix schedule-ensure && grep -q 'permission denied' '$SCHED/output'"
    ;;
esac

rmdir "$TMP/home/tick.lock" 2>/dev/null || true

# Per-tick read cache and node budget (#809). issue_json runs under $(...), so
# both must survive that subshell: a repeated read is served from the cache, and
# a budget below the candidate count reads up to the budget and notes the rest.
rm -f "$FAKE"/gql_issue_*.json "$FAKE/gql_links.json" "$FAKE/gql_parents.json" "$FAKE/comments" "$FAKE/created" "$FAKE/edited"
rm -f "$TMP/home/last-alarm"
mkissue 7 "gate bug" '[]' '[{"source":{"number":1,"state":"CLOSED"}}]' '[{"number":20,"state":"OPEN","repository":{"nameWithOwner":"o/r"}}]'
mkissue 20 "" '[]' '[]' '[{"number":25,"state":"OPEN","repository":{"nameWithOwner":"o/r"}}]'
mkissue 25 "" '[]' '[]' '[]'
jq -n '{data:{repository:{issues:{pageInfo:{hasNextPage:false,endCursor:null},nodes:[
  {number:40,blockedBy:{nodes:[{number:7,state:"OPEN",title:"gate bug",repository:{nameWithOwner:"o/r"},assignees:{totalCount:0}}]}}
]}}}}' > "$FAKE/gql_parents.json"
: > "$FAKE/calls"
BW alarm >/dev/null 2>&1 || true
check 'a repeated issue read is served from the per-tick cache' "[ \"\$(grep -c -- '-F n=7$' '$FAKE/calls')\" = 1 ]"
check 'the chain still reads each uncached issue once' "[ \"\$(grep -c -- '-F n=20$' '$FAKE/calls')\" = 1 ] && [ \"\$(grep -c -- '-F n=25$' '$FAKE/calls')\" = 1 ]"
check 'the cache hit is what unblocks the depth walk' "grep -q 'chain 3 deep' '$TMP/home/digest-$(date -u +%Y-%m-%d).md'"

# Three unowned candidates, budget 1: one read (and one owner request), the
# other two are noted and never read.
mkissue 8 "" '[]' '[]' '[]'
mkissue 11 "" '[]' '[]' '[]'
jq -n '{data:{repository:{issues:{pageInfo:{hasNextPage:false,endCursor:null},nodes:[
  {number:41,blockedBy:{nodes:[{number:7,state:"OPEN",title:"gate bug",repository:{nameWithOwner:"o/r"},assignees:{totalCount:0}}]}},
  {number:42,blockedBy:{nodes:[{number:8,state:"OPEN",title:"b8",repository:{nameWithOwner:"o/r"},assignees:{totalCount:0}}]}},
  {number:43,blockedBy:{nodes:[{number:11,state:"OPEN",title:"b11",repository:{nameWithOwner:"o/r"},assignees:{totalCount:0}}]}}
]}}}}' > "$FAKE/gql_parents.json"
# Rewrite #7/#8/#11 with no blocking children so depth_of spends no extra reads.
mkissue 7 "gate bug" '[]' '[{"source":{"number":1,"state":"CLOSED"}}]' '[]'
jq '.alarm_max_nodes = 1' "$TMP/config.json" > "$TMP/config-budget.json"
: > "$FAKE/calls"; rm -f "$FAKE/comments" "$TMP/home/last-alarm"
AI_BLOCKER_WATCH_CONFIG="$TMP/config-budget.json" BW alarm >"$TMP/budget.out" 2>"$TMP/budget.err" || true
check 'the budget stops reads when exhausted' "[ \"\$(grep -c -- '-F n=' '$FAKE/calls')\" = 1 ]"
check 'a budget below the candidate count posts only what it read' "[ \"\$(grep -c 'ai-blocker-watch:unowned:' '$FAKE/comments' 2>/dev/null || echo 0)\" = 1 ]"
check 'the rest of the candidates are noted, not silently dropped' "[ \"\$(grep -c 'node budget reached before' '$TMP/budget.err')\" = 2 ]"

# P5 snapshot reuse: a tick whose scans are due reads the open-issue snapshot
# first, then propagate and wake answer from it instead of per-item REST.
export AI_BLOCKER_WATCH_HOME="$TMP/home-snap"
rm -f "$FAKE/gql_links.json" "$FAKE/comments" "$FAKE/resumed" "$FAKE/state5" "$FAKE/is_pr"
jq -n '{data:{repository:{issues:{pageInfo:{hasNextPage:false,endCursor:null},nodes:[
  {number:9,databaseId:909,title:"waits on 5",assignees:{totalCount:1},body:"",blockedBy:{nodes:[{number:5,state:"CLOSED",title:"gate bug",repository:{nameWithOwner:"o/r"},assignees:{totalCount:1}}]}},
  {number:40,databaseId:4040,title:"still open blocker",assignees:{totalCount:1},body:"",blockedBy:{nodes:[]}}
]}}}}' > "$FAKE/gql_parents.json"
snapid="$(mkwait snap-1 o/r#40 claude snap-1 waiting 0 '' '' "$TMP/work" "$AI_BLOCKER_WATCH_HOME/waits")"
missid="$(mkwait snap-2 o/r#5 claude snap-2 waiting 0 '' '' "$TMP/work" "$AI_BLOCKER_WATCH_HOME/waits")"
echo '{"items":[{"number":5,"repository_url":"https://api.github.com/repos/o/r"}]}' > "$FAKE/closed.json"
echo closed > "$FAKE/state5"; : > "$FAKE/calls"
BW tick >/dev/null 2>&1 || true
check 'propagate_snapshot_dependents_no_rest' "grep -q 'issue comment 9 -R o/r' '$FAKE/comments' && ! grep -q 'dependencies/blocking' '$FAKE/calls'"
check 'wake_open_snapshot_hit_skips_rest_but_stays_waiting' "! grep -q 'repos/o/r/issues/40' '$FAKE/calls' && jq -e '.state==\"waiting\"' '$AI_BLOCKER_WATCH_HOME/waits/$snapid.json'"
check 'wake_snapshot_miss_falls_back_to_rest' "grep -q 'repos/o/r/issues/5 ' '$FAKE/calls' && grep -q '|claude snap-2' '$FAKE/resumed'"
check 'the open-issue snapshot is read once per repo per tick' "[ \"\$(grep -c 'states:OPEN' '$FAKE/calls')\" = 1 ]"

# The closed issue has no dependents in the index → REST is still asked.
export AI_BLOCKER_WATCH_HOME="$TMP/home-snap2"
echo '{"items":[{"number":6,"repository_url":"https://api.github.com/repos/o/r"}]}' > "$FAKE/closed.json"
: > "$FAKE/calls"
BW tick >/dev/null 2>&1 || true
check 'propagate_snapshot_empty_falls_back_to_rest' "[ \"\$(grep -c 'issues/6/dependencies/blocking' '$FAKE/calls')\" = 1 ]"

# GraphQL 200 with errors is not a snapshot: nothing is indexed, REST answers.
export AI_BLOCKER_WATCH_HOME="$TMP/home-snap3"
touch "$FAKE/gql_errors"
echo '{"items":[{"number":5,"repository_url":"https://api.github.com/repos/o/r"}]}' > "$FAKE/closed.json"
snapid3="$(mkwait snap-3 o/r#40 claude snap-3 waiting 0 '' '' "$TMP/work" "$AI_BLOCKER_WATCH_HOME/waits")"
: > "$FAKE/calls"
BW tick >/dev/null 2>&1 || true
check 'snapshot_graphql_errors_are_not_success' "grep -q 'issues/5/dependencies/blocking' '$FAKE/calls' && grep -q 'repos/o/r/issues/40' '$FAKE/calls'"
rm -f "$FAKE/gql_errors"

# Two pages (150 open issues, all waiting on #5): every page is indexed, every
# dependent is told, and no per-issue REST read is spent.
export AI_BLOCKER_WATCH_HOME="$TMP/home-snap4"
jq -n '{data:{repository:{issues:{pageInfo:{hasNextPage:false,endCursor:null},nodes:[range(100;250) | {number:.,databaseId:.,title:"d",assignees:{totalCount:1},body:"",blockedBy:{nodes:[{number:5,state:"CLOSED",title:"gate bug",repository:{nameWithOwner:"o/r"},assignees:{totalCount:1}}]}}]}}}}' > "$FAKE/gql_parents.json"
: > "$FAKE/calls"; rm -f "$FAKE/comments"
BW tick >/dev/null 2>&1 || true
check 'blocker_snapshot_pagination_indexes_every_page' "[ \"\$(grep -c 'states:OPEN' '$FAKE/calls')\" = 2 ] && [ \"\$(grep -c 'ai-blocker-watch:o/r#5' '$FAKE/comments')\" = 150 ] && ! grep -q 'dependencies/blocking' '$FAKE/calls'"

# Digest lookup and link() ids come from the same snapshot (#658 P5 REST savings).
export AI_BLOCKER_WATCH_HOME="$TMP/home-snap5"
day="$(date -u +%Y-%m-%d)"
mkdir -p "$TMP/home-snap5"
jq '.alarm_digest_repo="o/r" | .alarm_max_nodes=500' "$TMP/config.json" > "$TMP/config-snap5.json"
export AI_BLOCKER_WATCH_CONFIG="$TMP/config-snap5.json"
# digest already open in the snapshot; a depends_on edge to an open blocker.
jq -n --arg t "ai-blocker-watch digest $day" '{data:{repository:{issues:{pageInfo:{hasNextPage:false,endCursor:null},nodes:[
  {number:31,databaseId:231,title:$t,assignees:{totalCount:0},body:"",blockedBy:{nodes:[]}},
  {number:20,databaseId:220,title:"work",assignees:{totalCount:0},body:"```db-work-scope\ndepends_on: 7\nobjects:\n```",blockedBy:{nodes:[]}},
  {number:7,databaseId:207,title:"gate bug",assignees:{totalCount:0},body:"",blockedBy:{nodes:[]}}
]}}}}' > "$FAKE/gql_links.json"
rm -f "$FAKE/gql_parents.json" "$FAKE/digest_search.json"
: > "$FAKE/calls"; rm -f "$FAKE/links" "$FAKE/edited"
date -u -d '90 minutes ago' +%Y-%m-%dT%H:%M:%SZ > "$TMP/home-snap5/last-alarm"
date -u -d '90 minutes ago' +%Y-%m-%dT%H:%M:%SZ > "$TMP/home-snap5/last-links"
# Stall #7 so the digest path runs, and let the links scan create the missing edge.
jq -n --arg old "$(date -u -d '3 days ago' +%Y-%m-%dT%H:%M:%SZ)" '{data:{repository:{issue:{updatedAt:$old,createdAt:$old,body:"",comments:{nodes:[]},timelineItems:{nodes:[]},blocking:{nodes:[]}}}}}' > "$FAKE/gql_issue_7.json"
echo '[]' > "$FAKE/digest_search.json"
BW tick >/dev/null 2>&1 || true
check 'digest_lookup_uses_snapshot_not_search' "! grep -q 'search issues' '$FAKE/calls' && grep -q 'issue edit 31' '$FAKE/edited'"
check 'link_id_comes_from_snapshot' "grep -q 'issue_id=207' '$FAKE/calls' && ! grep -q 'repos/o/r/issues/7' '$FAKE/calls'"

# An edge already in the snapshot skips both the GET and the POST.
export AI_BLOCKER_WATCH_HOME="$TMP/home-snap6"
mkdir -p "$TMP/home-snap6"
jq -n '{data:{repository:{issues:{pageInfo:{hasNextPage:false,endCursor:null},nodes:[
  {number:20,databaseId:220,title:"work",assignees:{totalCount:0},body:"",blockedBy:{nodes:[{number:7,state:"OPEN",title:"gate bug",repository:{nameWithOwner:"o/r"},assignees:{totalCount:0}}]}},
  {number:7,databaseId:207,title:"gate bug",assignees:{totalCount:0},body:"",blockedBy:{nodes:[]}}
]}}}}' > "$FAKE/gql_links.json"
rm -f "$FAKE/gql_parents.json"
: > "$FAKE/calls"; rm -f "$FAKE/links"
date -u -d '90 minutes ago' +%Y-%m-%dT%H:%M:%SZ > "$TMP/home-snap6/last-links"
date -u -d '5 minutes ago' +%Y-%m-%dT%H:%M:%SZ > "$TMP/home-snap6/last-alarm"
# Force the links scan only (alarm not due) via standalone command.
AI_BLOCKER_WATCH_CONFIG="$TMP/config.json" BW links >/dev/null 2>&1 || true
check 'an edge already in the snapshot is not re-fetched or re-posted' \
  "[ ! -f '$FAKE/links' ] && ! grep -q 'dependencies/blocked_by' '$FAKE/calls' && ! grep -q 'issue_id=' '$FAKE/calls'"

# Fixed telemetry labels must reach the CLI subprocess across gh_api/gh_call,
# and each may identify only its intended request category.
for op in bw.snapshot bw.dependents bw.wake_miss bw.alarm_issue bw.link_issue; do
  check "fixed telemetry label $op reaches the CLI" "grep -qx '$op' '$FAKE/operations'"
done
check 'snapshot label identifies only open-issue GraphQL walks' \
  "awk -F '\t' '\$2 == \"snapshot\" && \$1 != \"bw.snapshot\" { bad=1 } \$2 != \"snapshot\" && \$1 == \"bw.snapshot\" { bad=1 } END { exit bad }' '$FAKE/operation-kinds'"
check 'dependent label identifies only blocking REST reads' \
  "awk -F '\t' '\$2 == \"dependents\" && \$1 != \"bw.dependents\" { bad=1 } \$2 != \"dependents\" && \$1 == \"bw.dependents\" { bad=1 } END { exit bad }' '$FAKE/operation-kinds'"
AI_GH_OPERATION=bw.snapshot BW find no-such-wait >/dev/null 2>&1 || true
check 'an inherited label does not classify unrelated calls' \
  "[ \"\$(tail -2 '$FAKE/operation-kinds' | cut -f1 | sort -u)\" = unset ]"

# Machines must not all tick on the same minute (burst tripped GitHub's limit).
sed -n '/^tick_offset()/,/^}/p' "$SCRIPT" > "$FAKE/tick_offset.sh"
check 'tick offset is stable and inside the interval' \
  ". '$FAKE/tick_offset.sh'; a=\$(tick_offset 10); [ \"\$a\" = \"\$(tick_offset 10)\" ] && [ \"\$a\" -ge 0 ] && [ \"\$a\" -lt 10 ] && [ \"\$(tick_offset 1)\" = 0 ]"

sed -n '/^gh_owner()/,/^}/p' "$SCRIPT" > "$FAKE/gh_owner.sh"
check 'app owner is read from every call shape the tick uses' \
  ". '$FAKE/gh_owner.sh'; [ \"\$(gh_owner issue comment 5 -R Popcre/x)\" = Popcre ] && [ \"\$(gh_owner api repos/u2giants/y/issues/1)\" = u2giants ] && [ \"\$(gh_owner api graphql -f query=q -f owner=popcre -f name=z)\" = popcre ] && [ \"\$(gh_owner api -X GET search/issues -f 'q=repo:u2giants/a repo:u2giants/b is:issue')\" = u2giants ] && ! gh_owner api rate_limit"

# --- fixer deleted (coord-del Step 4B) ---------------------------------------
check 'shipped config has fixer_enabled false' "jq -e '.fixer_enabled == false' '$ROOT/config/blocker-watch.json'"
check 'tick does not start fixer sessions' "! grep -q 'fixer_scan' '$SCRIPT'"

# --- stuck-work watchdog trigger (#1011) -------------------------------------
printf '%s\n' '#!/usr/bin/env bash' 'echo app-token' > "$TMP/fake-app-auth"
printf '%s\n' 'const fs=require("fs");fs.appendFileSync(process.env.FAKE+"/watchdog-runs",process.argv.slice(2).join(" ")+"|"+process.env.GH_TOKEN+"\n");console.log("Stuck-work watchdog fake - 0 stuck");' > "$TMP/fake-watchdog.cjs"
chmod +x "$TMP/fake-app-auth"
fx_host="$(hostname 2>/dev/null | tr '[:upper:]' '[:lower:]' | cut -d. -f1)"
jq --arg host "$fx_host" '.stuck_watchdog_enabled=true | .stuck_watchdog_interval_minutes=15 | .fixer_enabled=false | .fixer_on_host=$host' "$TMP/config.json" > "$TMP/config-sw.json"
rm -f "$FAKE/watchdog-runs"
swrun(){ AI_BLOCKER_WATCH_HOME="$TMP/home-sw" AI_BLOCKER_WATCH_CONFIG="$1" AI_BLOCKER_WATCH_TEST_APP_AUTH="$TMP/fake-app-auth" AI_BLOCKER_WATCH_TEST_STUCK_SCRIPT="$TMP/fake-watchdog.cjs" BW tick >/dev/null 2>&1; }
swrun "$TMP/config-sw.json"
check 'tick runs the stuck watchdog on fixer_on_host with the app token' \
  "[ \"\$(wc -l < '$FAKE/watchdog-runs')\" = 1 ] && grep -q '^--json .*stuck-report.json|app-token\$' '$FAKE/watchdog-runs'"
swrun "$TMP/config-sw.json"
check 'the watchdog runs at most once per interval' "[ \"\$(wc -l < '$FAKE/watchdog-runs')\" = 1 ]"
jq '.fixer_on_host="some-other-machine"' "$TMP/config-sw.json" > "$TMP/config-sw-off.json"
rm -f "$TMP/home-sw/last-stuck-watchdog"
swrun "$TMP/config-sw-off.json"
check 'the watchdog runs only on fixer_on_host' "[ \"\$(wc -l < '$FAKE/watchdog-runs')\" = 1 ]"
check 'shipped config enables the 15-minute watchdog trigger' \
  "jq -e '.stuck_watchdog_enabled == true and .stuck_watchdog_interval_minutes == 15' '$ROOT/config/blocker-watch.json'"
check 'the watchdog workflow has no GitHub schedule (dropped runs); manual dispatch stays' \
  "! grep -q '^  schedule:' '$ROOT/.github/workflows/stuck-work-watchdog.yml' && grep -q '^  workflow_dispatch:' '$ROOT/.github/workflows/stuck-work-watchdog.yml'"

# --- delete waiters as a class (#1183 child 3) --------------------------------
# Required registration is OUT. Operative rules must not reintroduce it.
check 'AGENTS.md does not require REGISTERED waits' \
  "! grep -q 'REGISTERED with' '$ROOT/AGENTS.md'"
check 'standing-rules-details does not require REGISTERED waits' \
  "! grep -q 'REGISTERED with' '$ROOT/docs/standing-rules-details.md'"
check 'task-router does not make registration the default' \
  "! grep -q 'Registration is the DEFAULT' '$ROOT/docs/task-router.md'"
check 'task-router records registration as OUT' \
  "grep -q 'Registration is OUT' '$ROOT/docs/task-router.md'"
check 'wake prompts do not tell sessions to re-register' \
  "! grep -q 'register a new wait' '$SCRIPT'"
check 'skills do not require BlockerWatch registration' \
  "! grep -RIn --include='SKILL.md' -E 'ai-blocker-watch wait|REGISTERED with' '$ROOT/skills'"
# Owner ruling 2026-10-21 (#1962): the 60-minute background form in every
# client global; no template may still mandate an explicit deadline.
check 'global templates show the background wait form' \
  "for f in CLAUDE-global AGENTS-global-codex AGENTS-global-zcode AGENTS-global-mimo; do grep -q 'ai-pr-wait <pr>\` in the background' \"$ROOT/templates/system/\$f.md\" && ! grep -q 'ai-pr-wait <pr> --timeout-minutes N' \"$ROOT/templates/system/\$f.md\" || exit 1; done"
check 'install.sh does not require BlockerWatch registration' \
  "! grep -q 'hold an \`ai-blocker-watch wait\`' '$ROOT/install.sh'"
check 'traffic plan does not mandate long-wait registration' \
  "! grep -q 'are registered with \`ai-blocker-watch wait\`' '$ROOT/plan_cut-unneeded-github-traffic.md'"
check 'session-conduct policy matches the explicit-deadline router text' \
  "grep -q 'ai-pr-wait <pr> --timeout-minutes N' '$ROOT/tests/test-session-conduct-policy.sh'"
check 'ai-pr-wait defaults to a 60-minute background wait' \
  "grep -q '^TIMEOUT_MINUTES=60$' '$ROOT/bin/ai-pr-wait'"
check 'ai-gh-wait requires an explicit --timeout-minutes deadline' \
  "grep -q 'explicit deadline only' '$ROOT/bin/ai-gh-wait' && ! grep -q '^INTERVAL=300; TIMEOUT=120' '$ROOT/bin/ai-gh-wait'"
check 'sync skills do not force BlockerWatch registration' \
  "! grep -RIn --include='SKILL.md' -E 'forces BlockerWatch registration|wakes parked cross-issue waits|waits on that machine must not be parked' '$ROOT/skills'"

# Same-target fallback sharing is qualified only for private POSIX tick caches.
if [ "$(uname -s)" = Linux ]; then
  old_home="$AI_BLOCKER_WATCH_HOME"; old_config="$AI_BLOCKER_WATCH_CONFIG"
  export AI_BLOCKER_WATCH_HOME="$TMP/home-wake-share" AI_GH_REAL_GH="$TMP/gh" AI_GH_STATE_DIR="$TMP/wake-identity"
  jq '.links_enabled=false | .alarm_enabled=false | .propagate_on_host="other-host"' "$TMP/config.json" > "$TMP/wake-config.json"
  export AI_BLOCKER_WATCH_CONFIG="$TMP/wake-config.json"
  mkdir -p "$AI_GH_STATE_DIR/identities"; chmod 700 "$AI_GH_STATE_DIR" "$AI_GH_STATE_DIR/identities"
  printf '%064d' 1 > "$AI_GH_STATE_DIR/principal-salt"; chmod 600 "$AI_GH_STATE_DIR/principal-salt"
  for credential in fixture-a fixture-b; do
    token_hash="$(printf '%s\n' "$credential" | sha256sum | cut -d' ' -f1)"
    identity_key="$(printf '3 github.com %s' "$token_hash" | sha256sum | cut -d' ' -f1)"
    printf '123 1\n' > "$AI_GH_STATE_DIR/identities/$identity_key"; chmod 600 "$AI_GH_STATE_DIR/identities/$identity_key"
  done
  printf 'fixture-a\n' > "$FAKE/auth-token"; echo open > "$FAKE/state5"
  rm -f "$FAKE/is_pr" "$FAKE/fail"
  for number in 1 2 3; do mkwait "share-$number" o/r#5 claude "share-$number" waiting 0 '' '' "$TMP/work" "$AI_BLOCKER_WATCH_HOME/waits" >/dev/null; done
  : > "$FAKE/calls"; BW tick >/dev/null 2>&1
  check 'three same-target waits share one successful fallback read' "[ \"\$(grep -c 'api repos/o/r/issues/5 ' '$FAKE/calls')\" = 1 ] && jq -se 'all(.[]; .state==\"waiting\")' '$AI_BLOCKER_WATCH_HOME/waits/'*.json"
  : > "$FAKE/calls"; touch "$FAKE/read-fail-once"; BW tick >/dev/null 2>&1 || true
  check 'failed fallback read is retried rather than shared' "[ \"\$(grep -c 'api repos/o/r/issues/5 ' '$FAKE/calls')\" = 2 ]"
  printf 'fixture-b\n' > "$FAKE/switch-token"; : > "$FAKE/calls"; BW tick >/dev/null 2>&1
  check 'credential change invalidates a successful fallback observation' "[ \"\$(grep -c 'api repos/o/r/issues/5 ' '$FAKE/calls')\" = 2 ]"
  rm -f "$FAKE/auth-token"; : > "$FAKE/calls"; BW tick >/dev/null 2>&1
  check 'unknown access context keeps all fallback reads' "[ \"\$(grep -c 'api repos/o/r/issues/5 ' '$FAKE/calls')\" = 3 ]"
  printf 'fixture-a\n' > "$FAKE/auth-token"; echo closed > "$FAKE/state5"; : > "$FAKE/calls"; : > "$FAKE/resumed"
  BW tick >/dev/null 2>&1
  check 'fresh next-tick closure wakes every same-target waiter' "[ \"\$(grep -c 'api repos/o/r/issues/5 ' '$FAKE/calls')\" = 1 ] && [ \"\$(grep -c '|claude share-' '$FAKE/resumed')\" = 3 ] && jq -se 'all(.[]; .state==\"woken\")' '$AI_BLOCKER_WATCH_HOME/waits/'*.json"
  check 'tick cache is removed after successful completion' "[ ! -e '$AI_BLOCKER_WATCH_HOME/tick.lock' ]"
  mkdir -p "$AI_BLOCKER_WATCH_HOME/tick.lock/wake.ABCDEF"; chmod 700 "$AI_BLOCKER_WATCH_HOME/tick.lock/wake.ABCDEF"
  printf '%s\n' blocker-watch-wake-cache-v1 > "$AI_BLOCKER_WATCH_HOME/tick.lock/wake.ABCDEF/.owner"; chmod 600 "$AI_BLOCKER_WATCH_HOME/tick.lock/wake.ABCDEF/.owner"
  touch -d '2 days ago' "$AI_BLOCKER_WATCH_HOME/tick.lock"
  BW tick >/dev/null 2>&1
  check 'stale tick cache cannot prevent lock recovery' "[ ! -e '$AI_BLOCKER_WATCH_HOME/tick.lock' ]"
  mkdir -p "$AI_BLOCKER_WATCH_HOME/tick.lock/wake.FOREGN"; echo preserve > "$AI_BLOCKER_WATCH_HOME/tick.lock/wake.FOREGN/foreign"
  touch -d '2 days ago' "$AI_BLOCKER_WATCH_HOME/tick.lock"
  BW tick >/dev/null 2>&1 || true
  check 'unowned stale tick entries are preserved' "grep -qx preserve '$AI_BLOCKER_WATCH_HOME/tick.lock/wake.FOREGN/foreign'"
  rm -rf -- "$AI_BLOCKER_WATCH_HOME/tick.lock"
  for number in 1 2 3; do mkwait "share-$number" o/r#5 claude "share-$number" waiting 0 '' '' "$TMP/work" "$AI_BLOCKER_WATCH_HOME/waits" >/dev/null; done
  echo open > "$FAKE/state5"; touch "$FAKE/unsafe-cache"; : > "$FAKE/calls"
  BW tick >/dev/null 2>&1
  check 'unsafe tick cache protection disables sharing and preserves entries' "[ \"\$(grep -c 'api repos/o/r/issues/5 ' '$FAKE/calls')\" = 3 ] && [ -d '$AI_BLOCKER_WATCH_HOME/tick.lock' ]"
  rm -rf -- "$AI_BLOCKER_WATCH_HOME/tick.lock"
  touch "$FAKE/unsafe-file"; : > "$FAKE/calls"; BW tick >/dev/null 2>&1
  check 'unsafe response file protection disables cache reads' "[ \"\$(grep -c 'api repos/o/r/issues/5 ' '$FAKE/calls')\" = 3 ]"
  rm -rf -- "$AI_BLOCKER_WATCH_HOME/tick.lock"
  echo foreign > "$FAKE/foreign-response"; touch "$FAKE/symlink-file"; : > "$FAKE/calls"; BW tick >/dev/null 2>&1
  check 'foreign response symlink is never read or removed' "[ \"\$(grep -c 'api repos/o/r/issues/5 ' '$FAKE/calls')\" = 3 ] && grep -qx foreign '$FAKE/foreign-response' && find '$AI_BLOCKER_WATCH_HOME/tick.lock' -type l | grep -q ."
  rm -rf -- "$AI_BLOCKER_WATCH_HOME/tick.lock"
  # A disposable toolkit copy exercises the real app-selection branch with
  # synthetic tokens; production has no transport or app-auth bypass knob.
  mkdir -p "$TMP/app-toolkit/bin" "$TMP/app-toolkit/tools/github-requests"
  sed 's/\[ "${AI_DEVOPS_TEST_MODE:-0}" = 1 \] || BW_APP=1/BW_APP=1/' "$SCRIPT" > "$TMP/app-toolkit/bin/ai-blocker-watch"
  chmod +x "$TMP/app-toolkit/bin/ai-blocker-watch"
  cp "$ROOT/tools/github-requests/pr-status-context" "$TMP/app-toolkit/tools/github-requests/pr-status-context"
  export APP_CONTEXT_HELPER="$ROOT/bin/ai-gh-app-auth" AI_GH_APP_DIR="$TMP/app-context"
  mkdir -p "$AI_GH_APP_DIR"; chmod 700 "$AI_GH_APP_DIR"
  app_expiry="$(( $(date +%s) + 3600 ))"
  printf '%s ghs_app_fixture\n' "$app_expiry" > "$AI_GH_APP_DIR/token-o"
  app_hash="$(printf ghs_app_fixture | sha256sum | cut -d' ' -f1)"
  jq -cn --arg hash "$app_hash" --argjson expiry "$app_expiry" \
    '{schema:1,host:"github.com",owner:"o",app_id:5112061,installation_id:42,expires_epoch:$expiry,permissions:{issues:"write"},repository_selection:"all",repository_ids:null,token_sha256:$hash}' > "$AI_GH_APP_DIR/context-o"
  chmod 600 "$AI_GH_APP_DIR/token-o" "$AI_GH_APP_DIR/context-o"
  cat > "$TMP/app-toolkit/bin/ai-gh-app-auth" <<'APP'
#!/usr/bin/env bash
if [ "$1" = context ]; then exec "$APP_CONTEXT_HELPER" "$@"; fi
[ ! -f "$FAKE/app-unavailable" ] || exit 1
printf 'ghs_app_fixture\n'
APP
  chmod +x "$TMP/app-toolkit/bin/ai-gh-app-auth"
  old_script="$SCRIPT"; SCRIPT="$TMP/app-toolkit/bin/ai-blocker-watch"
  printf 'fixture-a\n' > "$FAKE/auth-token"; : > "$FAKE/calls"; BW tick >/dev/null 2>&1
  check 'same selected App credential shares one fallback read' "[ \"\$(grep -c 'api repos/o/r/issues/5 ' '$FAKE/calls')\" = 1 ]"
  check 'App sharing works without a fabricated numeric user identity' "! GH_TOKEN=ghs_app_fixture '$ROOT/tools/github-requests/pr-status-context'"
  touch "$FAKE/drop-app"; : > "$FAKE/calls"; BW tick >/dev/null 2>&1
  check 'App to personal fallback never reuses App response' "[ \"\$(grep -c 'api repos/o/r/issues/5 ' '$FAKE/calls')\" = 2 ]"
  SCRIPT="$old_script"; rm -f "$FAKE/app-unavailable"
  unset APP_CONTEXT_HELPER AI_GH_APP_DIR
  export AI_BLOCKER_WATCH_HOME="$old_home" AI_BLOCKER_WATCH_CONFIG="$old_config"
  unset AI_GH_REAL_GH AI_GH_STATE_DIR
fi
# CR handling (#1355): raw jq/gh output keeps the CR strip, non-raw skips it.
eval "$(sed -n '/^bw_raw(){/,/^}/p' "$SCRIPT")"
raw_all(){ local a; for a in -r -j -q -t -rc -er --jq --raw-output0 --join-output --template; do bw_raw "$a" || return 1; done; }
check 'raw flags keep the CR strip: -r -j -q -t -rc --jq --raw-output0' raw_all
check 'non-raw flags skip the CR strip: -c -e -n --arg' '! bw_raw -c && ! bw_raw -e && ! bw_raw -n && ! bw_raw --arg x y'
printf '{"x":"a\\rb"}' > "$TMP/cr.json"
check 'raw jq output still has its CR stripped off Windows' "[ \"\$(bash -c 'eval \"\$(sed -n \"/^case \\\"\\\${OSTYPE/,/^jq(){/p\" \"$SCRIPT\")\"; jq -r .x \"$TMP/cr.json\"' | od -An -c | tr -d ' ')\" = 'ab\\n' ]"

# Reuse this registered suite for the finite #658 active-boundary packet.
# Resolve the actual interpreter as the waiter does, including Windows shims.
active_python=''
for candidate in python3 python; do
  command -v "$candidate" >/dev/null 2>&1 || continue
  executable="$("$candidate" -c 'import sys; print(sys.executable) if sys.version_info >= (3, 10) else sys.exit(1)' 2>/dev/null | tr -d '\r')" || continue
  if command -v cygpath >/dev/null 2>&1; then executable="$(cygpath -u "$executable")" || continue; fi
  [ -x "$executable" ] || continue
  active_python="$executable"; break
done
if [ -n "$active_python" ] && "$active_python" "$ROOT/tests/test-blocker-watch-active-receipts.py" -q; then
  ok 'active scan/process receipts preserve outcomes, costs, privacy and legacy shapes'
else
  bad 'active scan/process receipts preserve outcomes, costs, privacy and legacy shapes'
fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"; [ "$FAIL" -eq 0 ]

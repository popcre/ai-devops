#!/usr/bin/env bash
# Offline tests for bin/ai-runner-pool-watch: roster fixtures 0 / 1 / 2+ online.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/bin/ai-runner-pool-watch"
PASS=0; FAIL=0
ok(){ printf '  ok   %s\n' "$1"; PASS=$((PASS+1)); }
bad(){ printf '  FAIL %s\n' "$1"; FAIL=$((FAIL+1)); }
check(){ if eval "$2" >/dev/null 2>&1; then ok "$1"; else bad "$1"; fi; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/home"

# Stub ai-local-watch claim → always leader.
cat > "$TMP/bin/ai-local-watch" <<'EOF'
#!/usr/bin/env bash
[ "$1" = claim ] && exit 0
exit 0
EOF
# Stub gh with a fixture roster.
cat > "$TMP/bin/ai-gh" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  *actions/runners*) cat "$ROSTER_FILE" ;;
  *) echo '{}' ;;
esac
EOF
chmod +x "$TMP/bin/ai-local-watch" "$TMP/bin/ai-gh"

jq '.tools={}' "$ROOT/config/local-watch.json" > "$TMP/config.json"
export PATH="$TMP/bin:$PATH" AI_RUNNER_POOL_WATCH_HOME="$TMP/home" \
  AI_RUNNER_POOL_WATCH_CONFIG="$TMP/config.json" AI_RUNNER_POOL_WATCH_GH="$TMP/bin/ai-gh" \
  AI_LOCAL_WATCH_BIN="$TMP/bin/ai-local-watch" \
  RUNNER_POOL_READ_TOKEN=dummy

roster(){
  local n="$1" status="$2"
  echo '{"runners":[' > "$TMP/roster.json"
  local i=0
  while [ $i -lt "$n" ]; do
    [ $i -gt 0 ] && echo ',' >> "$TMP/roster.json"
    printf '{"name":"win-%s","status":"%s","busy":false,"labels":[{"name":"ai-devops-windows-qualified"}]}' "$i" "$status" >> "$TMP/roster.json"
    i=$((i+1))
  done
  echo ']}' >> "$TMP/roster.json"
  export ROSTER_FILE="$TMP/roster.json"
}

echo 'fixtures'
roster 0 online
check '0 online is an alarm' "bash $SCRIPT check; [ \$? -eq 1 ]"
check '0 online is logged' "grep -q 'ALARM' '$TMP/home/tick.log'"

roster 1 online
check '1 online is a warning but exit 0' "bash $SCRIPT check; [ \$? -eq 0 ]"
check '1 online logs WARN' "grep -q 'WARN' '$TMP/home/tick.log'"

roster 3 online
check '3 online is ok' "bash $SCRIPT check; [ \$? -eq 0 ]"
check 'online count is logged' "grep -q 'online=3' '$TMP/home/tick.log'"

roster 2 offline
check 'offline hosts do not count' "bash $SCRIPT check; [ \$? -eq 1 ]"

echo 'token'
unset RUNNER_POOL_READ_TOKEN
check 'missing token is an alarm' "bash $SCRIPT check; [ \$? -eq 1 ]"
export RUNNER_POOL_READ_TOKEN=dummy

echo 'secrets env file'
roster 1 online
unset RUNNER_POOL_READ_TOKEN
printf 'export RUNNER_POOL_READ_TOKEN=dummy\n' > "$TMP/watchdog.env"
chmod 600 "$TMP/watchdog.env"
check 'secrets env file supplies the token' "AI_DEVOPS_SECRETS_ENV='$TMP/watchdog.env' bash $SCRIPT check; [ \$? -eq 0 ]"
check 'missing secrets file still alarms' "AI_DEVOPS_SECRETS_ENV='$TMP/missing.env' bash $SCRIPT check; [ \$? -eq 1 ]"
export RUNNER_POOL_READ_TOKEN=dummy

echo 'claim gate'
cat > "$TMP/bin/ai-local-watch" <<'EOF'
#!/usr/bin/env bash
[ "$1" = claim ] && exit 3
exit 0
EOF
check 'tick skips when not leader' "bash $SCRIPT tick; [ \$? -eq 3 ]"

echo 'host health (step 3.2)'
export CALL_LOG="$TMP/calls.log" PUT_BODY="$TMP/put-body.json" \
  RUNS_FILE="$TMP/runs.json" JOBS_FILE="$TMP/jobs.json" \
  RUN_LIST_JSON="$TMP/run-list.json" RUN_VIEW_JSON="$TMP/run-view.json"
cat > "$TMP/bin/ai-gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CALL_LOG"
case "$*" in
  *"api -X PUT repos/popcre/ai-devops/actions/runners/"*)
    cat > "$PUT_BODY"
    echo '{"ok":true}' ;;
  *"workflows/verify.yml/runs"*) cat "$RUNS_FILE" ;;
  *"actions/runs/"*"/jobs"*)
    if [ "${FAIL_JOBS:-0}" = 1 ]; then exit 1; fi
    cat "$JOBS_FILE" ;;
  *"workflows/windows-host-canary.yml/dispatches"*) echo "${DISPATCH_RESPONSE}" ;;
  *"run list"*) cat "$RUN_LIST_JSON" ;;
  *"run view"*) cat "$RUN_VIEW_JSON" ;;
  *"actions/runners --paginate"*) cat "$ROSTER_FILE" ;;
  *"actions/runners"*) echo '{"runners":[]}' ;;
  *) echo '{}' ;;
esac
EOF
chmod +x "$TMP/bin/ai-gh"
cat > "$RUNS_FILE" <<'EOF'
{"workflow_runs":[{"id":100}]}
EOF
export DISPATCH_RESPONSE='{"workflow_run_id":777}'
cat > "$RUN_LIST_JSON" <<'EOF'
[{"databaseId":888,"displayTitle":"canary other-host"},{"databaseId":901,"displayTitle":"canary win-new"}]
EOF
cat > "$RUN_VIEW_JSON" <<'EOF'
{"status":"completed","conclusion":"success"}
EOF

host_roster(){
  # $1 host, $2 runner id, $3 json labels array (names; emitted as label objects)
  printf '{"runners":[{"id":%s,"name":"%s","status":"online","busy":false,"labels":%s}]}\n' \
    "$2" "$1" "$(printf '%s' "$3" | jq -c 'map({name: .})')" > "$ROSTER_FILE"
}
reset_calls(){ : > "$CALL_LOG"; rm -f "$PUT_BODY"; rm -f "$TMP/home"/canary-*.json; }

reset_calls
host_roster win-bad 5 '["ai-devops-windows","ai-devops-windows-qualified"]'
cat > "$JOBS_FILE" <<'EOF'
{"jobs":[{"name":"windows-offline-section (2)","runner_id":5,"runner_name":"win-bad","started_at":null,"conclusion":"timed_out","status":"completed"}]}
EOF
check 'never-started evidence pauses the host' "AI_RUNNER_POOL_WATCH_SETTLE=0 bash $SCRIPT health; [ \$? -eq 0 ]"
check 'pause writes the paused label and remembers the work label' \
  "jq -e '.labels == [\"ai-devops-windows\",\"ai-devops-windows-paused\",\"was-ai-devops-windows-qualified\",\"canary-win-bad\"]' '$PUT_BODY'"
check 'pause is reported' "grep -q 'PAUSED host=win-bad' '$TMP/home/tick.log'"

reset_calls
host_roster win-slow 7 '["ai-devops-windows","ai-devops-windows-section"]'
cat > "$JOBS_FILE" <<'EOF'
{"jobs":[
  {"name":"windows-offline-section (3)","runner_id":7,"runner_name":"win-slow","started_at":"2026-11-06T10:00:00Z","conclusion":"timed_out","status":"completed"},
  {"name":"windows-offline-section (9)","runner_id":7,"runner_name":"win-slow","started_at":"2026-11-06T10:20:00Z","conclusion":"timed_out","status":"completed"}
]}
EOF
check 'two section timeouts pause the host' "AI_RUNNER_POOL_WATCH_SETTLE=0 bash $SCRIPT health; [ \$? -eq 0 ]"
check 'section host remembers was-ai-devops-windows-section' \
  "jq -e '.labels == [\"ai-devops-windows\",\"ai-devops-windows-paused\",\"was-ai-devops-windows-section\",\"canary-win-slow\"]' '$PUT_BODY'"

reset_calls
cat > "$JOBS_FILE" <<'EOF'
{"jobs":[
  {"name":"windows-offline-section (3)","runner_id":7,"runner_name":"win-slow","started_at":"2026-11-06T10:00:00Z","conclusion":"timed_out","status":"completed"}
]}
EOF
check 'one section timeout does not pause' "AI_RUNNER_POOL_WATCH_SETTLE=0 bash $SCRIPT health; [ \$? -eq 0 ]"
check 'no label write without enough evidence' "[ ! -f '$PUT_BODY' ]"

cut_off_jobs(){
  # $1 end time of the second job: 30 minutes is a cut-off, less is a plain cancel
  cat > "$JOBS_FILE" <<EOF
{"jobs":[
  {"name":"windows-offline-section (2, qualified-self-hosted)","runner_id":7,"runner_name":"win-slow","started_at":"2026-11-06T10:00:00Z","completed_at":"2026-11-06T10:30:12Z","conclusion":"cancelled","status":"completed"},
  {"name":"windows-offline-section (2, qualified-self-hosted)","runner_id":7,"runner_name":"win-slow","started_at":"2026-11-06T11:00:00Z","completed_at":"$1","conclusion":"cancelled","status":"completed"}
]}
EOF
}
reset_calls
cut_off_jobs 2026-11-06T11:30:12Z
check 'two sections GitHub cut off at the limit (reported cancelled) pause the host (#4047)' \
  "bash $SCRIPT health && jq -e '.labels | index(\"ai-devops-windows-paused\")' '$PUT_BODY'"
reset_calls
echo 2026-11-06T12:00:00Z > "$TMP/home/restored-win-slow"
check 'cut-offs from before the last restore do not pause it again' "bash $SCRIPT health && [ ! -f '$PUT_BODY' ]"
echo 2026-11-06T09:00:00Z > "$TMP/home/restored-win-slow"
check 'cut-offs after the last restore pause it' "bash $SCRIPT health && [ -f '$PUT_BODY' ]"
rm -f "$TMP/home/restored-win-slow"
reset_calls
cut_off_jobs 2026-11-06T11:12:00Z
check 'a section cancelled before the limit is not a timeout' "bash $SCRIPT health && [ ! -f '$PUT_BODY' ]"

reset_calls
host_roster win-restored 9 '["ai-devops-windows","ai-devops-windows-paused","was-ai-devops-windows-qualified","canary-win-restored","ai-devops-restored-1"]'
printf '{"dispatch_bound": true, "run_id": "901", "dispatched_at": 0}\n' > "$TMP/home/canary-win-restored.json"
cat > "$JOBS_FILE" <<'EOF'
{"jobs":[]}
EOF
check 'a passing canary restores the work label' "AI_RUNNER_POOL_WATCH_SETTLE=0 bash $SCRIPT health; [ \$? -eq 0 ]"
check 'restore removes the paused markers' \
  "jq -e '.labels[:2] == [\"ai-devops-windows\",\"ai-devops-windows-qualified\"]' '$PUT_BODY'"
check 'restore clears the canary state' "[ ! -f '$TMP/home/canary-win-restored.json' ]"
check 'restore replaces the old cutoff on the shared roster' \
  "jq -e '(.labels | length) == 3 and (.labels[2] | test(\"^ai-devops-restored-[0-9]{10}$\"))' '$PUT_BODY'"
check 'restore is reported' "grep -q 'RESTORED host=win-restored work=ai-devops-windows-qualified' '$TMP/home/tick.log'"

host_roster win-restored 9 "$(jq -c .labels "$PUT_BODY")"
reset_calls
retake_health(){ AI_RUNNER_POOL_WATCH_HOME="$TMP/second-duty" bash "$SCRIPT" health; }
for year in 2000 2099; do
  printf '{"jobs":[{"name":"verify","runner_id":9,"runner_name":"win-restored","started_at":null,"completed_at":"%s-01-01T00:00:00Z","conclusion":"failure"}]}\n' "$year" > "$JOBS_FILE"
  if [ "$year" = 2000 ]; then
    check 'a new duty host ignores pre-restore failures' 'retake_health && [ ! -f "$PUT_BODY" ]'
  else
    check 'the new duty host still pauses on a fresh failure' 'retake_health && grep -q ai-devops-windows-paused "$PUT_BODY"'
  fi
done
echo '{"jobs":[]}' > "$JOBS_FILE"

reset_calls
host_roster win-new 10 '["ai-devops-windows","ai-devops-windows-paused","was-ai-devops-windows-qualified","canary-win-new"]'
check 'a paused host with no canary gets one dispatched' "AI_RUNNER_POOL_WATCH_SETTLE=0 bash $SCRIPT health; [ \$? -eq 0 ]"
check 'the canary dispatch names the per-host label' \
  "grep -Fq 'windows-host-canary.yml/dispatches -f ref=main -f inputs[host_label]=canary-win-new -F return_run_details=true' '$CALL_LOG'"
check 'the canary run id is recorded' "grep -q '\"run_id\": \"777\"' '$TMP/home/canary-win-new.json'"

reset_calls
printf '{"run_id":"901","dispatched_at":0}\n' > "$TMP/home/canary-win-new.json"
check 'legacy run IDs get replaced by a fresh dispatch' "bash $SCRIPT health && ! grep -q 'run view 901' '$CALL_LOG' && grep -q '777' '$TMP/home/canary-win-new.json'"

reset_calls
check 'missing dispatch ID never adopts a listed run' "DISPATCH_RESPONSE='{}' bash $SCRIPT health && [ ! -f '$TMP/home/canary-win-new.json' ] && ! grep -q 'run list' '$CALL_LOG'"

reset_calls
host_roster win-manual 11 '["ai-devops-windows","ai-devops-windows-paused"]'
check 'manual pause stays intact without dispatching' "bash $SCRIPT health && ! grep -Eq 'dispatches|run view|api -X PUT' '$CALL_LOG' && grep -q 'win-manual remains manually paused' '$TMP/home/tick.log'"

reset_calls
host_roster win-bad 5 '["ai-devops-windows","ai-devops-windows-qualified"]'
cat > "$JOBS_FILE" <<'EOF'
{"jobs":[{"name":"windows-offline-section (2)","runner_id":5,"runner_name":"win-bad","started_at":null,"conclusion":"timed_out","status":"completed"}]}
EOF
check 'report-only never writes labels' "AI_RUNNER_POOL_WATCH_SETTLE=0 bash $SCRIPT --report-only health; [ \$? -eq 0 ]"
check 'report-only wrote no PUT' "! grep -q 'api -X PUT' '$CALL_LOG'"
check 'report-only says what it would do' "grep -q 'report-only' '$TMP/home/tick.log'"

cache_health(){
  PATH="$cache_jq_path" AI_RUNNER_POOL_WATCH_HOME="$cache_home" bash "$SCRIPT" --report-only health
}
write_cache_runs(){
  jq -n --arg status "$1" --argjson attempt "$2" '{workflow_runs: (
    [{id: 100, run_attempt: $attempt, status: $status}] +
    [range(101; 120) | {id: ., run_attempt: 1, status: "completed"}]
  )}' > "$RUNS_FILE"
}
export REAL_JQ="$(command -v jq)"
mkdir -p "$TMP/crlf-bin"
cat > "$TMP/crlf-bin/jq" <<'EOF'
#!/usr/bin/env bash
set -o pipefail
# Emit one CR per line even if the underlying jq already uses CRLF.
"$REAL_JQ" "$@" | sed $'s/\r$//; s/$/\r/'
EOF
chmod +x "$TMP/crlf-bin/jq"

for cache_output in default CRLF; do
  echo "completed job cache (#4113, $cache_output jq output)"
  cache_home="$TMP/cache-$cache_output"
  cache_jq_path="$PATH"
  [ "$cache_output" != CRLF ] || cache_jq_path="$TMP/crlf-bin:$PATH"
  host_roster win-bad 5 '["ai-devops-windows","ai-devops-windows-qualified"]'
  cat > "$JOBS_FILE" <<'EOF'
{"jobs":[{"name":"windows-offline-section (2)","runner_id":5,"runner_name":"win-bad","started_at":null,"conclusion":"timed_out","status":"completed","completed_at":"2026-11-06T10:30:00Z"}]}
EOF
  write_cache_runs in_progress 1
  : > "$CALL_LOG"
  check 'a cold scan fetches all 20 job lists' 'cache_health && [ "$(grep -c /jobs "$CALL_LOG")" -eq 20 ]'
  echo '{"jobs":[]}' > "$JOBS_FILE"
  : > "$CALL_LOG"
  check 'the next scan fetches only the unfinished run and reuses never-started evidence' \
    'cache_health 2> "$TMP/cache.out" && [ "$(grep /jobs "$CALL_LOG")" = "api repos/popcre/ai-devops/actions/runs/100/jobs?per_page=100" ] && grep -q "PAUSED win-bad" "$TMP/cache.out"'
  check 'cached signal has an LF-terminated timestamp' \
    'grep -q "2026-11-06T10:30:00Z$" "$cache_home/verify-signals-v1/popcre/ai-devops/101-1.tsv"'

  write_cache_runs completed 1
  : > "$CALL_LOG"
  check 'a newly completed attempt whose request fails is still eligible for retry' \
    'FAIL_JOBS=1 cache_health && [ "$(grep /jobs "$CALL_LOG")" = "api repos/popcre/ai-devops/actions/runs/100/attempts/1/jobs?per_page=100" ]'
  echo '{"jobs":[]}' > "$JOBS_FILE"
  : > "$CALL_LOG"
  check 'the failed request retries and a successful empty result is cached' \
    'cache_health && cache_health && [ "$(grep -c /jobs "$CALL_LOG")" -eq 1 ] &&
     [ -f "$cache_home/verify-signals-v1/popcre/ai-devops/100-1.tsv" ] &&
     [ ! -s "$cache_home/verify-signals-v1/popcre/ai-devops/100-1.tsv" ]'

  write_cache_runs completed 2
  : > "$CALL_LOG"
  check 'a rerun fetches its own attempt and drops the superseded cache entry' \
    'cache_health && [ "$(grep /jobs "$CALL_LOG")" = "api repos/popcre/ai-devops/actions/runs/100/attempts/2/jobs?per_page=100" ] && [ ! -e "$cache_home/verify-signals-v1/popcre/ai-devops/100-1.tsv" ]'
done

echo 'help'
check 'help mentions never Blacksmith' "bash $SCRIPT --help | grep -qi blacksmith"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]

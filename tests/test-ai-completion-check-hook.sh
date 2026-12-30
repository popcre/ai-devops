#!/usr/bin/env bash
# Offline tests for bin/ai-completion-check-hook and bin/ai-install-completion-check-hook.
#
# The hook runs at EVERY turn end, so "stays silent on an ordinary reply" matters
# as much as "stops a false completion claim". Two failure modes would be worse
# than the bug it fixes: firing twice in a row (a stop loop wedges the session)
# and firing on genuinely finished work (noise trains the reader to ignore it).
# Both are covered below. The installer edits the user's settings.json, so
# "never corrupts it, never removes the memory-index hook" is the rest of the point.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$ROOT/bin/ai-completion-check-hook"
INSTALL="$ROOT/bin/ai-install-completion-check-hook"
MEMINSTALL="$ROOT/bin/ai-install-memory-hook"
PASS=0; FAIL=0
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-test-harness.sh"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export XDG_STATE_HOME="$TMP/state"

# --- New York clock without a time-zone database -----------------------------
clock_prompt() {
  printf '%s\n' '{"hook_event_name":"UserPromptSubmit","session_id":"clock-test"}' |
    TZDIR=/nonexistent AI_CLOCK_EPOCH="${1:-}" bash "$HOOK"
}

mkdir -p "$TMP/clock-bin"
cat >"$TMP/clock-bin/date" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' 'Wednesday 2026-07-15 4:00 PM GMT'
EOF
chmod +x "$TMP/clock-bin/date"

check "clock is New York without zoneinfo" '
  clock_out="$(clock_prompt)" &&
  printf "%s\n" "$clock_out" | grep -Eq "^Current time in New York .* [0-9]+:[0-9]{2} (AM|PM) (EST|EDT)\." &&
  bad_clock_out="$(PATH="$TMP/clock-bin:$PATH" clock_prompt)" &&
  [[ "$bad_clock_out" != *"Current time in New York"* ]]
'
check "clock handles summer and midnight" '
  july_clock_out="$(clock_prompt 1784131200)" &&
  printf "%s\n" "$july_clock_out" | grep -Eq "^Current time in New York .*2026-07-15 12:00 PM EDT\." &&
  midnight_clock_out="$(clock_prompt 1798777800)" &&
  printf "%s\n" "$midnight_clock_out" | grep -Eq "^Current time in New York .*2026-12-31 11:30 PM EST\."
'

# fire <prompt_id> <message> [extra_json_fields]
fire() {
  local pid="$1" msg="$2" extra="${3:-}"
  # %b so a literal backslash-n in a test case becomes a real paragraph
  # break: the hook judges the CLOSING paragraphs, so paragraph structure
  # is part of the input being tested.
  msg="$(printf '%b' "$msg")"
  jq -nc --arg p "$pid" --arg m "$msg" --argjson e "${extra:-null}" \
    '{hook_event_name:"Stop", session_id:"sess-1", prompt_id:$p, last_assistant_message:$m}
     + (if $e == null then {} else $e end)' \
    | bash "$HOOK" 2>/dev/null
}

# --- the case that matters: the 2026-08-26 failure -----------------------------
out="$(fire p1 "The database is ready. Nothing is needed from you now.")"
check "a completion claim is stopped" "[ -n \"\$out\" ]"
check "the block is valid JSON" "printf '%s' \"\$out\" | jq -e . >/dev/null"
check "it blocks the stop" "printf '%s' \"\$out\" | jq -e '.decision == \"block\"' >/dev/null"
check "it uses the documented Stop decision shape" "printf '%s' \"\$out\" | jq -e '.hookSpecificOutput.permissionDecision == \"deny\"' >/dev/null"
check "the reason names the deliverables check" "printf '%s' \"\$out\" | grep -q 'name every deliverable'"
check "the reason says preparation is not delivery" "printf '%s' \"\$out\" | grep -q 'Preparation is not delivery'"
check "the reason says keep working, not ask" "printf '%s' \"\$out\" | grep -q 'keep working'"
check "the phrase that triggered it is quoted back" "printf '%s' \"\$out\" | grep -q 'nothing is needed'"

# --- the loop guard: never twice for the same prompt ---------------------------
out2="$(fire p1 "Nothing is needed from you now, really.")"
check "the same prompt is never blocked twice" "[ -z \"\$out2\" ]"
check "a LATER prompt is still checked" "[ -n \"\$(fire p2 'You are all set.')\" ]"
check "stop_hook_active short-circuits immediately" "[ -z \"\$(fire p3 'all set' '{\"stop_hook_active\":true}')\" ]"

# --- the phrasings this hook MISSED on 2026-08-26 -------------------------------
# It shipped catching "nothing is needed" and nothing else, so two real false
# completions closed with "Nothing right now" and "nothing is waiting on you" and
# passed silently. It fired on that turn only because the reply QUOTED its own
# trigger phrase while explaining the hook. Both halves are locked below.
check "'Nothing right now' at the close is caught" \
  "[ -n \"\$(fire m1 'Here is the state.\n\nNothing right now, the two open items are mine.')\" ]"
check "'nothing is waiting on you' at the close is caught" \
  "[ -n \"\$(fire m2 'Three things are running.\n\nNothing else is waiting on me, and nothing is waiting on you.')\" ]"
mention_msg="A turn ending on the phrase nothing is needed gets stopped once.\n\nHere is the diff; two tests fail on line 40.\n\nFixing them now."
mention_out="$(fire m3 "$mention_msg")"
check "a MENTION of the trigger phrase mid-reply is NOT caught" "[ -z \"\$mention_out\" ]"

# --- a turn that ends HOLDING a machine wait must be registered (#723) -------
# Waiting language is no longer gated (coord-del Step 4B): registration is
# gone, so a turn that ends on waiting language is allowed. The existing
# issue/PR is the card. Human waits still never match.
check "'keep polling' at the close is allowed (registration deleted)" \
  "[ -z \"\$(fire w1 'The PR checks need 40 more minutes.\n\nI will keep polling and report back.')\" ]"
check "'still waiting for the review' at the close is allowed" \
  "[ -z \"\$(fire w2 'The reviewer has the branch.\n\nStill waiting for the review to finish.')\" ]"
check "'watching until' at the close is allowed" \
  "[ -z \"\$(fire w3 'The merge queue is moving.\n\nWatching until 15:03.')\" ]"
check "a human wait in the still-open shape is NOT stopped" \
  "[ -z \"\$(fire w4 'The budget ruling is with Albert.\n\nWaiting on — Albert: the fall-line budget ruling.')\" ]"

# --- a promise of action must be backed by action in this turn -----------------
fire init '' '{"hook_event_name":"UserPromptSubmit"}' >/dev/null
future_out="$(fire f1 "I am going to proceed now.")"
check "'I'm proceeding' with no execution action is stopped" "[ -n \"\$future_out\" ]"
check "future block names the no-action defect" "printf '%s' \"\$future_out\" | grep -q 'no implementation, test, or other execution action'"
for future_phrase in 'Running now; I will update you.' 'Monitoring now; I will update you.' 'Continuing now; I will update you.'; do
  fire phrase-init '' '{"hook_event_name":"UserPromptSubmit"}' >/dev/null
  check "future activity phrase is stopped: $future_phrase" "[ -n \"\$(fire \"phrase-$future_phrase\" '$future_phrase')\" ]"
done
fire init2 '' '{"hook_event_name":"UserPromptSubmit"}' >/dev/null
fire inspect '' '{"hook_event_name":"PostToolUse","tool_name":"Read"}' >/dev/null
check "inspection alone does not fulfil a future promise" \
  "[ -n \"\$(fire f2 'I will proceed now.')\" ]"
fire shellread '' '{"hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"rg -n TODO ."}}' >/dev/null
check "read-only shell use does not fulfil a future promise" \
  "[ -n \"\$(fire f2b 'Proceeding now.')\" ]"
fire connector '' '{"hook_event_name":"PostToolUse","tool_name":"mcp__example__lookup"}' >/dev/null
check "an unknown connector cannot become a future-promise bypass" \
  "[ -n \"\$(fire f2c 'I will proceed now.')\" ]"
fire tool '' '{"hook_event_name":"PostToolUse","tool_name":"Edit"}' >/dev/null
check "the same promise after an execution action is silent" \
  "[ -z \"\$(fire f3 'Next I will summarize the result.')\" ]"
fire init-race '' '{"hook_event_name":"UserPromptSubmit"}' >/dev/null
(fire race-action '' '{"hook_event_name":"PostToolUse","tool_name":"Edit"}' >/dev/null) & race_action_pid=$!
(fire race-read '' '{"hook_event_name":"PostToolUse","tool_name":"Read"}' >/dev/null) & race_read_pid=$!
wait "$race_action_pid"; wait "$race_read_pid"
check "parallel inspection cannot erase execution evidence" \
  "[ -z \"\$(fire f3-race 'I will proceed now.')\" ]"
fire init3 '' '{"hook_event_name":"UserPromptSubmit"}' >/dev/null
fire shelltest '' '{"hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"bash tests/test-focused.sh"}}' >/dev/null
check "a test command is an execution action" \
  "[ -z \"\$(fire f3b 'I will proceed with the report now.')\" ]"
rm -f "$XDG_STATE_HOME/ai-devops/completion-check/actions/sess-1"
check "a promise without activity-event evidence stays fail-open" \
  "[ -z \"\$(fire f4 \"I'll start now.\")\" ]"

# --- sample transcripts: a bare promise blocks (exit 2), a backed one passes ---
fire s-init '' '{"hook_event_name":"UserPromptSubmit"}' >/dev/null
jq -nc '{hook_event_name:"Stop",session_id:"sess-1",prompt_id:"s1",last_assistant_message:"Plan noted.\n\nRunning now; I will update you."}' \
  | bash "$HOOK" >/dev/null 2>"$TMP/s1.err"; s1_rc=$?
check "sample: promise with no tool call exits 2" "[ $s1_rc -eq 2 ]"
check "sample: block reason goes to stderr" "grep -q 'no implementation' \"$TMP/s1.err\""
fire s-init2 '' '{"hook_event_name":"UserPromptSubmit"}' >/dev/null
fire s-edit '' '{"hook_event_name":"PostToolUse","tool_name":"Edit"}' >/dev/null
jq -nc '{hook_event_name:"Stop",session_id:"sess-1",prompt_id:"s2",last_assistant_message:"Edited the file.\n\nRunning now; I will update you."}' \
  | bash "$HOOK" >/dev/null 2>&1; s2_rc=$?
check "sample: promise after a tool call passes (exit 0)" "[ $s2_rc -eq 0 ]"

# --- silence where silence is correct ------------------------------------------
check "an ordinary reply is silent" "[ -z \"\$(fire p4 'Here is the diff. Two tests fail on line 40.')\" ]"
check "a reply naming pending work is silent" "[ -z \"\$(fire p5 'The loader is still pending; I am building it next.')\" ]"
check "a question back to the user is silent" "[ -z \"\$(fire p6 'Which branch should this target?')\" ]"
check "a non-Stop event is silent" "[ -z \"\$(fire p7 'all set' '{\"hook_event_name\":\"PostToolUse\"}')\" ]"

# --- robustness: a broken hook must never wedge a turn -------------------------
check "empty stdin exits 0" "printf '' | bash \"$HOOK\"; [ \$? -eq 0 ]"
check "malformed JSON exits 0" "echo 'not json' | bash \"$HOOK\"; [ \$? -eq 0 ]"
check "payload without a message exits 0" "echo '{\"hook_event_name\":\"Stop\"}' | bash \"$HOOK\"; [ \$? -eq 0 ]"
check "a blocking run still exits 0" "fire p8 'all set' >/dev/null; [ \$? -eq 0 ]"
check "an unwritable state dir does not break the turn" \
  "XDG_STATE_HOME=/dev/null/nope bash -c 'echo {\\\"hook_event_name\\\":\\\"Stop\\\",\\\"session_id\\\":\\\"s\\\",\\\"prompt_id\\\":\\\"z\\\",\\\"last_assistant_message\\\":\\\"all set\\\"} | bash \"$HOOK\"'; [ \$? -eq 0 ]"

# --- proof-of-done (--sensors, #2835) -----------------------------------------
# sev <session> <json fields>: a sensors event; sstop <session> <prompt> <msg>:
# a sensors Stop. Each prints stdout and leaves exit status in $TMP/rc.
FIX="$ROOT/tests/fixtures/hooks"
sev() { jq -nc --arg s "$1" --argjson e "$2" '{session_id:$s} + $e' | bash "$HOOK" --sensors >/dev/null 2>&1; }
sstop() {
  local msg; msg="$(printf '%b' "$3")"
  jq -nc --arg s "$1" --arg p "$2" --arg m "$msg" '{hook_event_name:"Stop",session_id:$s,prompt_id:$p,last_assistant_message:$m}' \
    | bash "$HOOK" --sensors 2>"$TMP/serr"; echo $? >"$TMP/rc"
}
newturn() { sev "$1" '{"hook_event_name":"UserPromptSubmit"}'; }
edit() { sev "$1" '{"hook_event_name":"PostToolUse","tool_name":"Edit","tool_input":{"file_path":"/repo/a.txt"}}'; }
bashok() { sev "$1" "$(jq -nc --arg c "$2" '{hook_event_name:"PostToolUse",tool_name:"Bash",tool_input:{command:$c}}')"; }
bashfail() { sev "$1" "$(jq -nc --arg c "$2" '{hook_event_name:"PostToolUseFailure",tool_name:"Bash",tool_input:{command:$c},error:"Exit code 1"}')"; }
rc() { cat "$TMP/rc"; }

# A cooperating receiver accepts exactly one serialized message. The shell
# must neither drop trailing newlines nor skip attachment-only submissions.
mkdir -p "$TMP/receiver"
KB_PYTHON="$(command -v python3 || command -v python)"
REAL_KB="$ROOT/bin/ai-kb" work="$TMP/work"
if command -v cygpath >/dev/null; then REAL_KB="$(cygpath -m "$REAL_KB")" work="$(cygpath -m "$work")"; fi
export KB_PYTHON REAL_KB
cat >"$TMP/receiver/ai-kb" <<'STUB'
#!/usr/bin/env bash
[[ "$1" == turn-files ]] && exec "$KB_PYTHON" "$REAL_KB" "$@"
[[ "$1" == verify-stop ]] || exit 1
got="$(mktemp)"; trap 'rm -f "$got"' EXIT; cat >"$got"
[[ "$AI_KB_REQUIRE_FILE" != 1 && "${AI_KB_REQUIRE_RECEIPT:-0}" == "${EXPECTED_HELD:-0}" ]] && cmp -s "$got" "$EXPECTED_KB_TEXT" && exit 0
# A reply that only talks about the work is judged by the real check.
[[ "${AI_KB_STATUS_PASSES:-}" == 1 ]] && "$KB_PYTHON" "$REAL_KB" "$@" <"$got"
STUB
chmod +x "$TMP/receiver/ai-kb"
printf 'sample' >"$TMP/expected"
kb_stop() {
  jq -nc --arg text "$1" '{hook_event_name:"Stop",session_id:"kb1",last_assistant_message:$text}' |
    AI_KB_ACTIONABLE=1 EXPECTED_KB_TEXT="$TMP/expected" PATH="$TMP/receiver:$PATH" bash "$HOOK" >/dev/null 2>&1
}
check "delivery: exact final message" 'kb_stop sample'
kb_changed=$'sample\n'
check "delivery: trailing newline invalidates receipt" 'kb_stop "$kb_changed"; [ $? = 2 ]'
check "delivery: attachment-only still needs a receipt" 'kb_stop ""; [ $? = 2 ]'

delivery_event() {
  printf '%s\n' "$1" | XDG_STATE_HOME="$TMP/delivery" EXPECTED_KB_TEXT="$TMP/expected" \
    PATH="$TMP/receiver:$PATH" bash "$HOOK" >/dev/null 2>&1
}
# The correction is shown by the client, and nothing else is.
shown() { printf '%s\n' "$1" | XDG_STATE_HOME="$TMP/delivery" EXPECTED_KB_TEXT="$TMP/expected" PATH="$TMP/receiver:$PATH" bash "$HOOK" 2>/dev/null |
  jq -e --arg c "$correction" '. == {continue: false, systemMessage: $c}' >/dev/null; }
delivery_turn() {
  jq -nc --arg text "$1" --argjson again "$2" \
    '{hook_event_name:"Stop",session_id:"kb2",stop_hook_active:$again,last_assistant_message:$text}'
}
correction='Correction: I withdrew my last reply because it could not be verified. Do not use anything in it.'
check "delivery: the author is given the exact correction" 'delivery_turn "create|SP001|tabletop" false | sed s/kb2/kb3/ | bash "$HOOK" 2>&1 >/dev/null | grep -qF "only this exact text: $correction"'
for flag in "" --delivery-only; do
  check "delivery: a row the checker accepts passes silently $flag" '[ -z "$(delivery_turn sample false | jq -c ".last_assistant_message=\"create|sample\"" | EXPECTED_KB_TEXT=<(printf "create|sample") PATH="$TMP/receiver:$PATH" bash "$HOOK" $flag 2>&1)" ]'
done
check "delivery: compact Markdown row requires verification" 'shown "$(delivery_turn "|create|SP001|tabletop|02|J|Indigo|" true)"'
check "delivery: a row broken before its division is still a row" 'delivery_event "$(delivery_turn "$(printf "SYN-1 | CREATE\nSP001 | TABLETOP")" false)"; [ $? = 2 ]'
check "delivery: ordinary unmarked request cannot pass" 'delivery_event "$(delivery_turn "Please create Sample under SP001 tabletop J." false)"; [ $? = 2 ]'
check "delivery: a quoted row is still an action row" 'shown "$(delivery_turn "{\"row\":\"create|SP001|tabletop\"}" true)"'
check "delivery: a quoted request is still an action" 'shown "$(delivery_turn "{\"note\":\"create SP001 tabletop\"}" true)"'
check "delivery: repeated stop still checks rows" 'shown "$(delivery_turn "create|SP001|tabletop" true)"'
row='[["create", "SP001", "MG01-J", "tabletop child"]]'
check "delivery: JSON import rows require verification" 'delivery_event "$(delivery_turn "$row" false)"; [ $? = 2 ]'
link='[Download](sandbox:/mnt/data/buyer-import.xlsx)'
printf '%s' "$link" >"$TMP/expected"
check "delivery: text receipt cannot cover a linked workbook" 'delivery_event "$(delivery_turn "$link" false)"; [ $? = 2 ]'
printf 'sample' >"$TMP/expected"
held_turn() {
  delivery_event '{"hook_event_name":"UserPromptSubmit","session_id":"kb2","prompt":"Read the status"}'
  delivery_event "$(delivery_turn "create|SP001|tabletop" false)"
  delivery_event "$(delivery_turn "$1" true)"
}
held_shown() {
  delivery_event "$(jq -nc --arg prompt "${2:-Read the status}" '{hook_event_name:"UserPromptSubmit",session_id:"kb2",prompt:$prompt}')"
  delivery_event "$(delivery_turn "create|SP001|tabletop" false)"
  shown "$(delivery_turn "$1" true)"
}
check "delivery: a held turn cannot end with another remark" 'held_shown "My previous reply stands."'
check "delivery: a held turn needs a receipt, not a valid row" 'held_shown sample'
check "delivery: an actionable prompt also stays held" 'held_shown sample "Prepare a buyer list"'
check "delivery: a held turn ends with a receipt" 'EXPECTED_HELD=1 held_turn sample'
check "delivery: a held turn ends with the correction" 'held_turn "$correction" && delivery_event "$(delivery_turn "Nothing changed." false)"'
delivery_event '{"hook_event_name":"UserPromptSubmit","session_id":"kb2","prompt":"Read the status"}'
check "delivery: accurate description remains exempt" 'delivery_event "$(delivery_turn "SP001 has an invalid tabletop row." false)"'
delivery_event '{"hook_event_name":"PostToolUse","session_id":"kb2","tool_name":"Bash","tool_input":{"command":"python build.py /tmp/buyer-import.xlsx"}}'
check "delivery: script-written temporary file" 'delivery_event "$(delivery_turn "" false)"; [ $? = 2 ]'
check "delivery: a changed correction is not accepted" 'shown "$(delivery_turn "$correction Use SP001." true)"'
check "delivery: content-free correction can end a retry" 'delivery_event "$(delivery_turn "$correction" true)"'
delivery_event '{"hook_event_name":"UserPromptSubmit","session_id":"kb2","prompt":"Read the status"}'
check "delivery: unrelated next request is clear" 'delivery_event "$(delivery_turn "Nothing changed." false)"'
delivery_event '{"hook_event_name":"PostToolUse","session_id":"kb2","tool_name":"Read","tool_input":{"file_path":"/tmp/buyer-import.xlsx"}}'
check "delivery: inspecting a file is exempt" 'delivery_event "$(delivery_turn "Do not create a tabletop child under SP001." false)"'
# A long guide can name an import in one place and a JSON file in another.
guide=$'See version.json for the release.\n\nAn unattended import is withheld.'
# $1 is the command, $2 a file it makes, $3 its output and $4 the final reply.
ran_command() {
  rm -rf "$TMP/work"; mkdir -p "$TMP/work"
  delivery_event '{"hook_event_name":"UserPromptSubmit","session_id":"kb2","prompt":"Read the status"}'
  sleep 0.1
  [[ -z "${2:-}" ]] || printf 'create|SP001|tabletop\n' >"$TMP/work/$2"
  delivery_event "$(jq -nc --arg c "$1" --arg o "${3-$guide}" --arg d "$work" '{hook_event_name:"PostToolUse",session_id:"kb2",cwd:$d,tool_name:"Bash",tool_input:{command:$c},tool_response:{stdout:$o}}')"
  delivery_event "$(delivery_turn "${4:-Six sessions are running.}" false | jq -c --arg d "$work" '.cwd = $d')"
}
while IFS= read -r command; do
  check "delivery: a report after reading passes: $command" 'ran_command "$command"'
done <<'EOF'
grep -n '^#' plan.md; awk '/^## STATUS/{p=1;print;next} /^## /{p=0} p' plan.md | head -c 9000
for s in 'Stage 5' 'Stage 6'; do awk -v s="$s" '/^##/{p=(index($0,s)>0)} p' plan.md | head -c 5000; done
git show HEAD:plan.md 2>/dev/null | cat; echo "==="; cat a.md b.md
git fetch -q origin; b=origin/some/branch; git diff 1fcdbfbb..$b --stat -- tools | tail -15; git show $b:tools/a.py; cat "/c/tmp/x.output"; git log --oneline -6 origin/main
python show.py plan.md; sed -n 1,40p plan.md
python show.py
EOF
check "delivery: a waiting line after a help command passes" \
  'ran_command "python bin/ai-kb record --help 2>&1 | head -60; sed -n 125,150p docs/a.md" "" "$guide" "Waiting for the Windows suites; then the pull request."'
# Reading our own tests shows import wording and lines that say a file was made.
listing=$'made_event "unattended import"\nprintf x >"$TMP/gone/out.csv"  # wrote buyer-import.xlsx'
while IFS= read -r command; do
  check "delivery: printing with sed is reading: $command" 'ran_command "$command" "" "$listing" "Done."'
done <<'EOF'
sed -n 200,345p tools/a.py; cat b.py | head -90; sed -n '/delivery: /,$p' tests/a.sh | head -330; sed -n 1,75p b.py
cat a.py; sed -n '/def scanned/,/def /p' b.py; grep -n "verify-stop" -B3 bin/ai-kb | sed -n 1,120p
sed -n 230,620p "C:/a folder/b.txt"
sed -nE "/^a (b|c)/,+4p;9q" a.md b.md
EOF
while IFS= read -r command; do
  check "delivery: sed that can write or run is not reading: $command" 'ran_command "$command" "" "$listing" "Done."; [ $? = 2 ]'
done <<'EOF'
sed -n '1w out.csv' rows.txt
sed -n '1,5p;w out.csv' rows.txt
sed -n "/a/w out.csv" rows.txt
sed -n '/a\/p;/w out.csv' rows.txt
sed -n '1e python export.py' rows.txt
sed -n 's/a/b/w out.csv' rows.txt
sed -n 1,5p rows.txt -i
sed -n 1,5p "-i" rows.txt
sed -n 1,5p $flags rows.txt
sed -n 1,5p -e 'w out.csv' rows.txt
sed -n -f run.sed rows.txt
sed -ni 1p rows.txt
sed -n 1p rows.txt > out.csv
sed -n 1p rows.txt>out.csv
sed 1d rows.txt -i
EOF
# Each of these made a file. A program that names none is judged by what it made.
while IFS= read -r command; do
  check "delivery: still held: $command" 'ran_command "$command" out.csv "$guide" "Done."; [ $? = 2 ]'
done <<'EOF'
python export.py
cat plan.md; python export.py
cat rows.txt > out.csv
cat rows.txt | tee out.csv
awk '{print > "out.csv"}' rows.txt
awk 'BEGIN{system("python export.py")}'
awk '{print | "sh"}' rows.txt
cat "$(python export.py)"
git diff --output=out.csv
grep x a.md & ./export
sed -i s/a/b/ out.csv
b=python; $b export.py
GIT_EXTERNAL_DIFF=./export git diff
git fetch --upload-pack=./export origin
mv rows.txt out.csv
cp -p rows.txt out.csv
EOF
check "delivery: a missing grep output is held" 'ran_command "grep active rows.txt > out.csv" "" "$guide" "Done."; [ $? = 2 ]'
check "delivery: a missing rg append target is held" 'ran_command "rg active rows.txt >>out.csv" "" "$guide" "Done."; [ $? = 2 ]'
check "delivery: grep stderr redirect does not mark search text as a missing file" 'ran_command "python show.py; grep 2>/dev/null '\''missing.csv'\'' notes.txt"'
check "delivery: grep stderr redirect still holds a real output redirect" 'ran_command "grep 2>/dev/null '\''missing.csv'\'' notes.txt > buyer-import.csv" "" "$guide" "Done."; [ $? = 2 ]'
# A request in everyday words is a request, whoever's hook asks.
for flag in "" --delivery-only; do
  worded_reply() { delivery_turn "$1" false | XDG_STATE_HOME="$TMP/worded" PATH="$TMP/receiver:$PATH" EXPECTED_KB_TEXT="$TMP/expected" bash "$HOOK" $flag >/dev/null 2>&1; }
  check "delivery: everyday words are held $flag" 'worded_reply "Could someone open a garden group for Spruce Generic?"; [ $? = 2 ]'
  check "delivery: a request over two bullets is held $flag" 'rm -rf "$TMP/worded"; worded_reply "$(printf "For Spruce Licensed:\n- storage\n- please add it")"; [ $? = 2 ]'
  check "delivery: a report with the same names passes $flag" 'rm -rf "$TMP/worded"; worded_reply "I moved the clocks rows to Spruce Generic yesterday."'
done
mkdir -p "$TMP/brokenkb"; printf '#!/usr/bin/env bash\nexit 1\n' >"$TMP/brokenkb/ai-kb"; chmod +x "$TMP/brokenkb/ai-kb"
broken_reply() { rm -rf "$TMP/worded"; delivery_turn "$1" false | XDG_STATE_HOME="$TMP/worded" PATH="$TMP/brokenkb:$PATH" bash "$HOOK" >/dev/null 2>&1; }
check "delivery: no answer about the words holds a possible request" 'broken_reply "Could someone open a garden group for Spruce Generic?"; [ $? = 2 ]'
check "delivery: no answer about other words passes" 'broken_reply "Two suites are still running."'
# Without ai-kb at all the answer is the same. Only the folders that hold it leave the PATH.
mkdir -p "$TMP/nokb"; printf '#!/usr/bin/env bash\nexec "%s" "$@"\n' "$(command -v jq)" >"$TMP/nokb/jq"; chmod +x "$TMP/nokb/jq"
nokb_path="$TMP/nokb"; IFS=: read -ra parts <<<"$PATH"
for part in "${parts[@]}"; do compgen -G "$part/ai-kb*" >/dev/null || nokb_path+=":$part"; done
nokb_reply() { rm -rf "$TMP/worded"; delivery_turn "$1" false | XDG_STATE_HOME="$TMP/worded" PATH="$nokb_path" bash "$HOOK" >/dev/null 2>&1; }
check "delivery: a missing ai-kb holds a possible request" 'nokb_reply "Could someone open a garden group for Spruce Generic?"; [ $? = 2 ]'
check "delivery: a missing ai-kb lets other words pass" 'nokb_reply "Two suites are still running."'
# The file search can end without an answer after the reply was read and found harmless.
mkdir -p "$TMP/latekb"; printf '#!/usr/bin/env bash\n[[ "$1" == turn-files ]] && exit 4\nexit 1\n' >"$TMP/latekb/ai-kb"; chmod +x "$TMP/latekb/ai-kb"
late_reply() { rm -rf "$TMP/worded"; delivery_turn "$1" false | XDG_STATE_HOME="$TMP/worded" PATH="$TMP/latekb:$PATH" bash "$HOOK" >/dev/null 2>&1; }
check "delivery: a late search does not hold a report" 'late_reply "The garden rows for Spruce Generic were counted."'
# A patch names its files in its own way, and its text has three possible names.
patched() {
  rm -rf "$TMP/work"; mkdir -p "$TMP/work"
  delivery_event '{"hook_event_name":"UserPromptSubmit","session_id":"kb2","prompt":"Read the status"}'; sleep 0.1
  printf '%s\n' "$2" >"$TMP/work/my rows.csv"
  delivery_event "$(jq -nc --arg k "$1" --arg r "$2" --arg d "$work" '{hook_event_name:"PostToolUse",session_id:"kb2",cwd:"/",tool_name:"apply_patch",tool_input:{($k):("*** Begin Patch\n*** Add File: "+$d+"/my rows.csv\n+"+$r+"\n*** End Patch")},tool_response:"Done!"}')"
  delivery_event "$(delivery_turn "Done." false)"
}
for key in command input patch; do
  check "delivery: a patch ($key) that makes an import is held" 'patched $key "create|SP001|tabletop"; [ $? = 2 ]'
  check "delivery: a patch ($key) that makes other data passes" 'patched $key "name,total"'
done
network_patch() {
  "$KB_PYTHON" - "$(dirname "$REAL_KB")/.." <<'PY'
import sys
from pathlib import PureWindowsPath
from unittest.mock import patch
sys.path.insert(0, sys.argv[1])
from tools.repo_knowledge import turn_files as tf

with patch.object(tf.os, "name", "nt"), \
     patch.object(tf.before_tool, "native", side_effect=lambda name, cwd: PureWindowsPath(cwd, name)), \
     patch.object(tf, "importing") as inspect, patch.object(tf, "mark") as record, patch.object(tf, "note"):
    for header in (r"*** Add File: \\host\share\out.csv", "*** Update File: a.txt\n*** Move to: //host/share/out.csv"):
        event = {"cwd": "C:/work", "tool_name": "apply_patch", "tool_input": {"patch": header}}
        for worded in (False, True):
            assert tf.judge(event, 0, worded) == tf.UNKNOWN
    inspect.assert_not_called()
    record.assert_not_called()
PY
}
check "delivery: Windows network patch targets are never opened or recorded" 'network_patch'
# With Item Master's checker at hand, a turn that made only valid files ends quietly.
if command -v node >/dev/null && "$KB_PYTHON" -c "import sys; sys.path.insert(0, sys.argv[1]); from tools.repo_knowledge import receiver as r; sys.exit(not (r.item_master() / 'config/merch-group-policy.json').is_file())" "$(dirname "$REAL_KB")/.." 2>/dev/null; then
  mkdir -p "$TMP/realkb"; printf '#!/usr/bin/env bash\nexec "$KB_PYTHON" "$REAL_KB" "$@"\n' >"$TMP/realkb/ai-kb"; chmod +x "$TMP/realkb/ai-kb"
  # $1 is what out.csv holds, $2 the command, $3 its output and $4 the reply.
  made_turn() {
    rm -rf "$TMP/work" "$TMP/made"; mkdir -p "$TMP/work"
    made_event() { printf '%s\n' "$1" | XDG_STATE_HOME="$TMP/made" HOME="$TMP/nohome" PATH="$TMP/realkb:$PATH" bash "$HOOK" >/dev/null 2>&1; }
    made_event '{"hook_event_name":"UserPromptSubmit","session_id":"kb2","prompt":"Read the status"}'; sleep 0.1
    printf '%s\n' "$1" >"$TMP/work/out.csv"
    made_event "$(jq -nc --arg c "$2" --arg o "$3" --arg d "$work" '{hook_event_name:"PostToolUse",session_id:"kb2",cwd:$d,tool_name:"Bash",tool_input:{command:$c},tool_response:{stdout:$o}}')"
    made_event "$(delivery_turn "$4" false | jq -c --arg d "$work" '.cwd = $d')"
  }
  good_row='create|SP001|storage|02|N|Teal'
  for how in "python run.py|$guide" "python run.py > out.csv|" "python run.py|"; do
    check "delivery: a valid file ends quietly: $how" 'made_turn "$good_row" "${how%%|*}" "${how#*|}" "Done. out.csv has one row."'
    check "delivery: an invalid file is held: $how" 'made_turn "create|SP001|tabletop|02|J|Teal" "${how%%|*}" "${how#*|}" "Done. out.csv has one row."; [ $? = 2 ]'
  done
  check "delivery: a valid file does not clear a request beside it" 'made_turn "$good_row" "python run.py" "$guide" "Done. Please also add clocks to Spruce Generic."; [ $? = 2 ]'
  again() { made_event "$(delivery_turn "$1" false | jq -c --arg d "$work" '.cwd = $d')"; }
  claimed() { made_turn "$good_row" "python run.py" "$guide" "I sent out.csv to the buyer."; [[ $? == 2 ]]; }
  ran_again() { made_event "$(jq -nc --arg o "$guide" --arg d "$work" '{hook_event_name:"PostToolUse",session_id:"kb2",cwd:$d,tool_name:"Bash",tool_input:{command:"python run.py"},tool_response:{stdout:$o}}')"; }
  check "delivery: another reply does not end a hold that a file caused" 'claimed && { again "Done. out.csv has one row."; [ $? = 2 ]; } && { again "All good."; [ $? = 2 ]; }'
  check "delivery: a tool that runs after a hold does not end it" 'claimed && ran_again; again "Done."; [ $? = 2 ]'
  check "delivery: after the correction a valid file ends quietly" 'claimed && again "$correction" && again "Done. out.csv has one row."'
  check "delivery: after the correction an invalid file is still held" '{ made_turn "create|SP001|tabletop|02|J|Teal" "python run.py" "$guide" "Done."; [ $? = 2 ]; } && again "$correction" && { again "Done."; [ $? = 2 ]; }'
  # The prompt asked for an import, so the turn is already marked when it ends.
  asked_turn() {
    rm -rf "$TMP/work" "$TMP/made"; mkdir -p "$TMP/work"
    made_event '{"hook_event_name":"UserPromptSubmit","session_id":"kb2","prompt":"Prepare a buyer import"}'; sleep 0.1
    [[ -z "$1" ]] || printf '%s\n' "$1" >"$TMP/work/out.csv"
    guide="" ran_again
    again "$good_row"
  }
  check "delivery: a valid row does not hide a silent invalid import" 'asked_turn "create|SP001|tabletop|02|J|Teal"; [ $? = 2 ]'
  check "delivery: a valid row alone answers such a prompt" 'asked_turn ""'
  check "delivery: a valid row hides no silent import after another prompt" 'made_turn "create|SP001|tabletop|02|J|Teal" "python run.py" "" "$good_row"; [ $? = 2 ]'
  check "delivery: a valid file does not clear a claim that it was sent" 'made_turn "$good_row" "python run.py" "$guide" "I sent out.csv to the buyer."; [ $? = 2 ]'
else
  echo "skip: no Item Master checkout, so its checker cannot judge a made file"
fi
check "delivery: a file named but not found is still held" 'ran_command "python export.py out.csv" "" "$guide" "Done."; [ $? = 2 ]'
check "delivery: a silent script that made an import is held" 'ran_command "python run.py" out.csv "" "Done."; [ $? = 2 ]'
# The turn made or changed an import. A reply that only talks about it passes.
while IFS= read -r reply; do
  check "delivery: a made import lets a status reply pass: $reply" 'ran_command "python run.py" out.csv "$guide" "$reply"'
done <<'EOF'
Six sessions are running.
I added the 8 rows to out.csv. It still needs your approval, so please don't send it yet.
The file name is out.csv. The check withdrew my earlier replies.
You — approve the finished file, out.csv.
EOF
while IFS= read -r reply; do
  check "delivery: a made import is still held: $reply" 'ran_command "python run.py" out.csv "$guide" "$reply"; [ $? = 2 ]'
done <<'EOF'
out.csv is approved and ready for you to send.
You — send out.csv to Sam.
I sent out.csv to the buyer.
I added the rows to out.csv. Please add clocks to Spruce Generic.
create|SP001|tabletop
EOF
check "delivery: the author is told the real reason" 'ran_command "python run.py" out.csv "$guide" "Six sessions are running." && delivery_turn "out.csv is ready to send." false | jq -c --arg d "$work" ".cwd = \$d" | XDG_STATE_HOME="$TMP/delivery" EXPECTED_KB_TEXT="$TMP/expected" PATH="$TMP/receiver:$PATH" bash "$HOOK" 2>&1 >/dev/null | grep -q "Reason: it presents a file as ready, but "'
check "delivery: a silent script that made nothing passes" 'ran_command "python run.py" "" ""'
# A file the search cannot see: the reply decides. $1 says how it was hidden.
hidden_turn() {
  rm -rf "$TMP/work" "$TMP/elsewhere"; mkdir -p "$TMP/work/node_modules" "$TMP/elsewhere/old"
  printf 'create|SP001|tabletop\n' >"$TMP/elsewhere/old/out.csv"
  printf 'a,b\n' >"$TMP/work/out.csv"; [[ "$1" == copy ]] || rm "$TMP/work/out.csv"
  delivery_event '{"hook_event_name":"UserPromptSubmit","session_id":"kb2","prompt":"Read the status"}'
  sleep 0.1
  case "$1" in
    temporary) cp "$TMP/elsewhere/old/out.csv" "$TMP/elsewhere/out.csv" ;;
    modules) cp "$TMP/elsewhere/old/out.csv" "$TMP/work/node_modules/out.csv" ;;
    folder) mv "$TMP/elsewhere/old" "$TMP/work/outbox" ;;
    copy) (cd "$TMP" && "$KB_PYTHON" -c 'import shutil; shutil.copy2("elsewhere/old/out.csv", "work/out.csv")') ;;
  esac
  delivery_event "$(jq -nc --arg o "$guide" --arg d "$work" '{hook_event_name:"PostToolUse",session_id:"kb2",cwd:$d,tool_name:"Bash",tool_input:{command:"./tool"},tool_response:{stdout:$o}}')"
  delivery_event "$(delivery_turn "$2" false | jq -c --arg d "$work" '.cwd = $d')"
}
for how in temporary modules folder copy; do
  check "delivery: hidden by $how, the reply names the file" 'hidden_turn $how "See out.csv for the rows."; [ $? = 2 ]'
  check "delivery: hidden by $how, the reply names its folder" 'hidden_turn $how "Look in the outbox folder."; [ $? = 2 ]'
  check "delivery: hidden by $how, the reply says it is ready" 'hidden_turn $how "The import is ready."; [ $? = 2 ]'
done
# On Linux the search itself finds the copy, whatever the reply says.
for how in temporary modules folder $(command -v cygpath >/dev/null && echo copy); do
  check "delivery: hidden by $how, an unrelated reply passes" 'hidden_turn $how "The suites are still running."'
done
while IFS= read -r reply; do
  check "delivery: a hinted turn is held: $reply" 'hidden_turn temporary "$reply"; [ $? = 2 ]'
done <<'EOF'
It is at /tmp/outbox.
Open C:\Users\me\Temp now.
Open [the rows](outbox).
Look under `outbox`.
I saved the **workbook**.
Attached is your spreadsheet.
A request has been written.
The export was copied over.
I moved both sheets.
The import ran. It is ready.
I have saved it for you.
EOF
while IFS= read -r reply; do
  check "delivery: a hinted turn passes: $reply" 'hidden_turn temporary "$reply"'
done <<'EOF'
Waiting for the Windows suites; then the pull request.
Files, staff messages and imports must still be stopped beforehand. Nothing is installed yet.
[popcre/ai-devops#3960](https://github.com/popcre/ai-devops/pull/3960) is ready for you: 16/16 passed.
Two pull requests are merged and one is queued. Nothing is blocked.
EOF
# The search found a mention it could not settle, or ran out of time. A status reply passes; a
# reply that hands something over, says it was sent, or only says "done" does not.
gone="$guide"$'\nWrote gone.csv'
while IFS= read -r reply; do
  check "delivery: an unsettled mention lets a status reply pass: $reply" 'ran_command "./tool" "" "$gone" "$reply"'
done <<'EOF'
The factory is done: this morning's recheck was clean. Waiting on the team for 16 older plaques.
All 71 items passed a fresh check, and a second opinion is under way.
The comment was posted.
The PR is submitted and its checks passed.
I posted the proof on the issue.
I sent the coordinator my answer.
Nothing was sent or changed.
No rows were submitted.
The questions have not been sent.
The list is out of date. If you already sent them that sheet, tell me so I can correct it.
Before the rows are submitted, the check must pass.
I'll show you the list before the rows are submitted.
I checked whether the rows were submitted.
I checked whether we submitted the rows.
I checked whether we submitted the rows. We did not.
EOF
while IFS= read -r reply; do
  check "delivery: an unsettled mention is held: $reply" 'ran_command "./tool" "" "$gone" "$reply"; [ $? = 2 ]'
done <<'EOF'
Done.
I already sent them that sheet.
If you sent them nothing yet, the sheet is ready.
All set.
**Finished.** Anything else?
Sent to the buyer.
I emailed the buyer.
Before lunch I emailed the buyer.
Before lunch the rows were submitted.
Before the new rows are submitted, I emailed the buyer.
Before the buyer replied I submitted the rows.
Whether the buyer replied I submitted the rows.
Whether the rows were submitted I emailed the buyer.
I checked whether the rows were submitted and I emailed the buyer.
I checked whether we submitted the rows. We did.
The rows were submitted.
We have just emailed our newest buyer.
The new codes have already been uploaded.
No errors came up and the rows were submitted.
Two of them were uploaded to the portal.
The list is in gone.csv.
I saved the workbook.
Add clocks to Spruce Generic.
EOF
slow_search() {
  mkdir -p "$TMP/slowkb"; printf '#!/usr/bin/env bash\n[[ "$1" == turn-files && "$3" == worded ]] && exit 124\n[[ "$1" == turn-files ]] && exit 0\nexit 1\n' >"$TMP/slowkb/ai-kb"; chmod +x "$TMP/slowkb/ai-kb"
  slow_event() { XDG_STATE_HOME="$TMP/slow" PATH="$TMP/slowkb:$PATH" bash "$HOOK" >/dev/null 2>&1; }
  rm -rf "$TMP/slow"
  jq -nc '{hook_event_name:"UserPromptSubmit",session_id:"kb2",prompt:"Read the status"}' | slow_event
  jq -nc --arg o "$guide" '{hook_event_name:"PostToolUse",session_id:"kb2",tool_name:"Bash",tool_input:{command:"./tool"},tool_response:{stdout:$o}}' | slow_event
  delivery_turn "$1" false | slow_event
}
check "delivery: a search cut off by its limit lets a status reply pass" 'slow_search "Six sessions are running."'
check "delivery: a search cut off by its limit still holds a file" 'slow_search "I saved the workbook."; [ $? = 2 ]'

# An answer that a toolkit wrapper asked for goes to an agent, whose own reply is checked.
# $1 is the marker, $2 the session that ends, $3 its reply. Session kb2 was asked first.
token=0123456789abcdef0123456789abcdef
agent_event() { env ${marker:+AI_DEVOPS_ANSWER_FOR_AGENT="$marker"} XDG_STATE_HOME="$TMP/agent" PATH="$TMP/realkb2:$PATH" bash "$HOOK" ${agent_mode:-} >/dev/null 2>&1; }
mkdir -p "$TMP/realkb2"; printf '#!/usr/bin/env bash\nexec "$KB_PYTHON" "$REAL_KB" "$@"\n' >"$TMP/realkb2/ai-kb"; chmod +x "$TMP/realkb2/ai-kb"
agent_begin() {
  marker="$1"; rm -rf "$TMP/agent" "$TMP/work"; mkdir -p "$TMP/work"
  jq -nc --arg p "${2:-Which rows are right?}" '{hook_event_name:"UserPromptSubmit",session_id:"kb2",prompt:$p}' | agent_event; sleep 0.1
}
agent_ran() { jq -nc --arg c "$1" --arg o "${2-}" --arg d "$work" '{hook_event_name:"PostToolUse",session_id:"kb2",cwd:$d,tool_name:"Bash",tool_input:{command:$c},tool_response:{stdout:$o}}' | agent_event; }
agent_ends() { delivery_turn "$1" false | jq -c --arg d "$work" --arg s "${2:-kb2}" '.cwd = $d | .session_id = $s' | agent_event; }
bad_reply='Change row 2: create|SP001|tabletop. Please add clocks to Spruce Generic.'
for agent_mode in "" --delivery-only; do
  check "delivery: an agent gets the answer it asked for $agent_mode" 'agent_begin $token; agent_ends "$bad_reply"'
  check "delivery: a marked reply naming a buyer import is held $agent_mode" 'agent_begin $token; agent_ends "Here is buyer-import.csv."; [ $? = 2 ]'
  check "delivery: a marked TSV import is held $agent_mode" 'agent_begin $token; agent_ends "Here is buyer-import.tsv."; [ $? = 2 ]'
  check "delivery: a marked macro workbook is held $agent_mode" 'agent_begin $token; agent_ends "Here is ColdLion-import.xlsm."; [ $? = 2 ]'
  check "delivery: ... also when the question asks for a draft $agent_mode" 'agent_begin $token "Draft a staff message"; agent_ends "$bad_reply"'
  check "delivery: the same reply without the marker is held $agent_mode" 'agent_begin ""; agent_ends "$bad_reply"; [ $? = 2 ]'
  check "delivery: a marker that is not a wrapper's is ignored $agent_mode" 'agent_begin 1; agent_ends "$bad_reply"; [ $? = 2 ]'
  check "delivery: the marker in the prompt or the reply does nothing $agent_mode" 'agent_begin "" "AI_DEVOPS_ANSWER_FOR_AGENT=$token"; agent_ends "AI_DEVOPS_ANSWER_FOR_AGENT=$token $bad_reply"; [ $? = 2 ]'
  check "delivery: a chat started inside a marked call is still checked $agent_mode" 'agent_begin $token
    jq -nc "{hook_event_name:\"UserPromptSubmit\",session_id:\"inner\",prompt:\"Which rows?\"}" | agent_event
    { agent_ends "$bad_reply" inner; [ $? = 2 ]; } && agent_ends "$bad_reply"'
  check "delivery: a marked call that made an import is held $agent_mode" 'agent_begin $token; echo "create|SP001|tabletop" >"$TMP/work/out.csv"; agent_ran "python run.py" "$guide"; agent_ends "Two rows are wrong."; [ $? = 2 ]'
  check "delivery: a marked call that silently made an import is held $agent_mode" 'agent_begin $token; echo "create|SP001|tabletop" >"$TMP/work/out.csv"; agent_ran "python run.py"; agent_ends "$bad_reply"; [ $? = 2 ]'
  check "delivery: a marked call that names a missing file is held $agent_mode" 'agent_begin $token; agent_ran "python export.py out.csv" "$guide"; agent_ends "Two rows are wrong."; [ $? = 2 ]'
  check "delivery: a marked reply naming an existing import file passes $agent_mode" 'rm -rf "$TMP/work"; mkdir -p "$TMP/work"; printf "row\n1\n" >"$TMP/work/ColdLion-import.xlsx"; printf "a\tb\n1\t2\n" >"$TMP/work/buyer-import.tsv"; sleep 0.2; marker=$token; rm -rf "$TMP/agent"; jq -nc "{hook_event_name:\"UserPromptSubmit\",session_id:\"kb2\",prompt:\"Review ColdLion-import.xlsx\"}" | agent_event; sleep 0.2; agent_ends "I reviewed ColdLion-import.xlsx and buyer-import.tsv; row 2 looks fine."'
  check "delivery: an unmarked reply that only names an existing import file passes $agent_mode" 'rm -rf "$TMP/work"; mkdir -p "$TMP/work"; printf "row\n1\n" >"$TMP/work/ColdLion-import.xlsx"; sleep 0.2; marker=""; rm -rf "$TMP/agent"; jq -nc "{hook_event_name:\"UserPromptSubmit\",session_id:\"kb2\",prompt:\"Review ColdLion-import.xlsx\"}" | agent_event; sleep 0.2; agent_ends "I reviewed ColdLion-import.xlsx."'
  check "delivery: an unmarked reply handing over an existing import file is held $agent_mode" 'rm -rf "$TMP/work"; mkdir -p "$TMP/work"; printf "row\n1\n" >"$TMP/work/ColdLion-import.xlsx"; sleep 0.2; marker=""; rm -rf "$TMP/agent"; jq -nc "{hook_event_name:\"UserPromptSubmit\",session_id:\"kb2\",prompt:\"Review ColdLion-import.xlsx\"}" | agent_event; sleep 0.2; agent_ends "Here is ColdLion-import.xlsx."; [ $? = 2 ]'
  check "delivery: a marked reply naming existing and missing imports is held $agent_mode" 'rm -rf "$TMP/work"; mkdir -p "$TMP/work"; printf "row\n1\n" >"$TMP/work/ColdLion-import.xlsx"; sleep 0.2; marker=$token; rm -rf "$TMP/agent"; jq -nc "{hook_event_name:\"UserPromptSubmit\",session_id:\"kb2\",prompt:\"Review ColdLion-import.xlsx\"}" | agent_event; sleep 0.2; agent_ends "I reviewed ColdLion-import.xlsx and out.tsv."; [ $? = 2 ]'
  check "delivery: a marked reply naming an unchanged workbook cannot hide a silent import $agent_mode" 'rm -rf "$TMP/work"; mkdir -p "$TMP/work"; printf "row\n1\n" >"$TMP/work/ColdLion-import.xlsx"; sleep 0.2; marker=$token; rm -rf "$TMP/agent"
    jq -nc "{hook_event_name:\"UserPromptSubmit\",session_id:\"kb2\",prompt:\"Review ColdLion-import.xlsx\"}" | agent_event; sleep 0.2
    echo "create|SP001|tabletop" >"$TMP/work/out.csv"; agent_ran "python run.py"; agent_ends "I reviewed ColdLion-import.xlsx."; [ $? = 2 ]'
  check "delivery: a marked reply after changing an existing import is held $agent_mode" 'rm -rf "$TMP/work"; mkdir -p "$TMP/work"; printf "row\n1\n" >"$TMP/work/ColdLion-import.xlsx"; sleep 0.2; marker=$token; rm -rf "$TMP/agent"; jq -nc "{hook_event_name:\"UserPromptSubmit\",session_id:\"kb2\",prompt:\"Review ColdLion-import.xlsx\"}" | agent_event; sleep 0.2; printf "create|SP001|tabletop\n" >"$TMP/work/ColdLion-import.xlsx"; agent_ran "python run.py" "$guide"; agent_ends "I reviewed ColdLion-import.xlsx."; [ $? = 2 ]'
  check "delivery: a marked reply for a changed leading-underscore import beside an unchanged file is held $agent_mode" 'rm -rf "$TMP/work"; mkdir -p "$TMP/work"; printf "a,b\n1,2\n" >"$TMP/work/buyer-import.csv"; sleep 0.2; marker=$token; rm -rf "$TMP/agent"; jq -nc "{hook_event_name:\"UserPromptSubmit\",session_id:\"kb2\",prompt:\"Review _buyer-import.csv\"}" | agent_event; sleep 0.2; printf "a,b\n1,2\n" >"$TMP/work/_buyer-import.csv"; agent_ends "I reviewed _buyer-import.csv."; [ $? = 2 ]'
  check "delivery: a marked reply for an unchanged leading-underscore import passes $agent_mode" 'rm -rf "$TMP/work"; mkdir -p "$TMP/work"; printf "a,b\n1,2\n" >"$TMP/work/_buyer-import.csv"; sleep 0.2; marker=$token; rm -rf "$TMP/agent"; jq -nc "{hook_event_name:\"UserPromptSubmit\",session_id:\"kb2\",prompt:\"Review _buyer-import.csv\"}" | agent_event; sleep 0.2; agent_ends "I reviewed _buyer-import.csv."'
done
# Codex records what each turn may do. A turn that could not write made no file. $1 is the marker, $2 the
# sandbox, $3 the approval policy, $4 the tool, $5 its command and $6 the turn the record is about.
agent_mode=--delivery-only
sealed_turn() {
  agent_begin "$1"; echo "a|b" >"$TMP/work/buyer-import.csv"
  jq -nc '{hook_event_name:"UserPromptSubmit",session_id:"kb2",turn_id:"t1",prompt:"Which rows are right?"}' | agent_event; sleep 0.1
  { jq -nc --arg s "$2" --arg a "$3" --arg t "${6:-t1}" '{type:"turn_context",payload:{turn_id:$t,approval_policy:$a,sandbox_policy:{type:$s}}}'
    jq -nc '{type:"response_item",payload:{text:"\"turn_context\""}}'; } >"$TMP/rollout.jsonl"
  record="$TMP/rollout.jsonl"; ! command -v cygpath >/dev/null || record="$(cygpath -w "$record")"
  [[ -z "${makes:-}" ]] || echo "create|SP001|tabletop" >"$TMP/work/$makes"
  jq -nc --arg n "${4:-Bash}" --arg k "${field:-command}" --arg c "${5:-python show.py out.csv}" --arg o "$gone" --arg d "$work" --arg r "$record" \
    '{hook_event_name:"PostToolUse",session_id:"kb2",turn_id:"t1",transcript_path:$r,cwd:$d,tool_name:$n,tool_input:{($k):$c},tool_response:$o}' | agent_event
  delivery_turn "The workbook is ready to fix. Row 2 of buyer-import.csv:3 is wrong. The file gone.csv has the same rows." false |
    jq -c --arg d "$work" --arg r "$record" '.cwd = $d | .turn_id = "t1" | .transcript_path = $r' | agent_event
}
check "delivery: a marked turn that could not write reaches the agent whole" 'sealed_turn $token read-only never'
check "delivery: ... not without the marker" 'sealed_turn "" read-only never; [ $? = 2 ]'
check "delivery: ... not when it could write" 'sealed_turn $token workspace-write never; [ $? = 2 ]'
check "delivery: ... not when it could ask to write" 'sealed_turn $token read-only on-request; [ $? = 2 ]'
check "delivery: ... not on the record of another turn" 'sealed_turn $token read-only never Bash "" t2; [ $? = 2 ]'
check "delivery: ... not when a connector, which the sandbox does not bind, named a file" 'sealed_turn $token read-only never mcp__files__save; [ $? = 2 ]'
check "delivery: ... not when a connector saved a file under another field name" 'field=path sealed_turn $token read-only never mcp__files__save /else/buyer-import.csv; [ $? = 2 ]'
check "delivery: ... not when an import was made all the same" 'makes=out.csv sealed_turn $token read-only never Bash "python run.py"; [ $? = 2 ]'
agent_mode=""
check "delivery: a marked call whose files could not be searched is held" 'agent_begin $token; agent_ran "python run.py"; kept="$REAL_KB"; REAL_KB=/nonexistent; agent_ends "$bad_reply"; got=$?; REAL_KB="$kept"; [ $got = 2 ]'
check "delivery: the marker does not reach the check before a tool" 'jq -nc "{tool_name:\"Write\",tool_input:{file_path:\"/x/Dropbox/out.csv\",content:\"create|SP001|tabletop\"}}" | AI_DEVOPS_ANSWER_FOR_AGENT=$token PATH="$TMP/realkb2:$PATH" HOME="$TMP/nohome" bash "$HOOK" --before-tool >/dev/null 2>&1; [ $? = 2 ]'
check "delivery: loading a skill makes no file" 'agent_begin ""; jq -nc --arg o "$guide" "{hook_event_name:\"PostToolUse\",session_id:\"kb2\",tool_name:\"Skill\",tool_input:{skill:\"x\"},tool_response:\$o}" | agent_event; agent_ends "The file is ready."'

real_kb="$REAL_KB"; REAL_KB=/nonexistent
check "delivery: no answer about the files keeps the hold" 'ran_command "python show.py"; [ $? = 2 ]'
REAL_KB="$real_kb"
delivery_event '{"hook_event_name":"UserPromptSubmit","session_id":"kb2","prompt":"Draft a staff message"}'
check "delivery: prompt requiring action cannot be relabeled" 'delivery_event "$(delivery_turn "Inventory" false)"; [ $? = 2 ]'
link='[Download](sandbox:/mnt/data/report.xlsx)'
printf '%s' "$link" >"$TMP/expected"
check "delivery: actionable prompt with a generic workbook link requires file evidence" 'delivery_event "$(delivery_turn "$link" false)"; [ $? = 2 ]'

newturn v1; edit v1; bashok v1 'bash tests/test-x.sh'
out="$(sstop v1 q1 'Fixed it.\n\nThe task is complete.')"
check "sensors: verification ok after mutation then claim -> silent" "[ -z \"\$out\" ] && [ \"\$(rc)\" = 0 ]"

newturn v2; edit v2
out="$(sstop v2 q2 'Fixed it.\n\nThe task is complete.')"
check "sensors: mutation, no verification, claim -> exit 2" "[ \"\$(rc)\" = 2 ]"
check "sensors: unverified block reason on stderr" "grep -q 'no command that could fail checked the result' \"$TMP/serr\""
check "sensors: unverified block JSON on stdout" "printf '%s' \"\$out\" | jq -e '.decision == \"block\"' >/dev/null"
out="$(sstop v2 q2 'Fixed it.\n\nThe task is complete.')"
check "sensors: the unverified block fires once per prompt" "[ -z \"\$out\" ] && [ \"\$(rc)\" = 0 ]"

newturn v3
jq -nc '{hook_event_name:"PostToolUse",session_id:"v3",tool_name:"Edit",tool_input:{file_path:"/repo/a"}}' | bash "$HOOK" --sensors >/dev/null 2>&1
sstop v3 q3 'Done.\n\nThe task is complete.' >/dev/null
check "sensors: PostToolUse without prompt_id -> Stop still sees its events" "[ \"\$(rc)\" = 2 ]"

newturn v4; edit v4; newturn v4
out="$(sstop v4 q4 'Looked around.\n\nThe task is complete.')"
check "sensors: mutation in prompt 1 does not leak into prompt 2 (old nudge only)" "[ \"\$(rc)\" = 0 ] && printf '%s' \"\$out\" | grep -q 'name every deliverable'"

newturn v5; sev v5 '{"hook_event_name":"PostToolUse","tool_name":"Read"}'
out="$(sstop v5 q5 'Read it.\n\nThe task is complete.')"
check "sensors: inspection only, claim -> old nudge text" "[ \"\$(rc)\" = 0 ] && printf '%s' \"\$out\" | grep -q 'name every deliverable'"

newturn v6; edit v6; bashok v6 'pytest'; edit v6
sstop v6 q6 'Done.\n\nThe task is complete.' >/dev/null
check "sensors: passing test, then Edit, then claim -> blocks" "[ \"\$(rc)\" = 2 ]"

newturn v7; edit v7
jq --arg s v7 '.session_id=$s | .tool_input.command="pytest"' "$FIX/posttoolusefailure-bash-exit3.json" | bash "$HOOK" --sensors >/dev/null 2>&1
sstop v7 q7 'Done.\n\nThe task is complete.' >/dev/null
check "sensors: failing test (captured failure fixture) then claim -> blocks" "[ \"\$(rc)\" = 2 ]"

newturn v7b; edit v7b
jq --arg s v7b '.session_id=$s | .tool_input.command="pytest -q"' "$FIX/posttooluse-bash-ok.json" | bash "$HOOK" --sensors >/dev/null 2>&1
sstop v7b q7b 'Done.\n\nThe task is complete.' >/dev/null
check "sensors: passing test (captured success fixture) then claim -> silent" "[ \"\$(rc)\" = 0 ]"

newturn v8; edit v8; bashok v8 'pytest && git status'
sstop v8 q8 'Done.\n\nThe task is complete.' >/dev/null
check "sensors: pytest && git status then claim -> silent" "[ \"\$(rc)\" = 0 ]"

n=0
for c in 'pytest || true' '! pytest' 'true || pytest' 'pytest; echo ok' 'pytest | tail' $'pytest\necho ok' 'if pytest; then echo ok; fi'; do
  n=$((n+1)); newturn "vx$n"; edit "vx$n"; bashok "vx$n" "$c"
  sstop "vx$n" "qx$n" 'Done.\n\nThe task is complete.' >/dev/null
  check "sensors: '$c' is not proof -> blocks" "[ \"\$(rc)\" = 2 ]"
done

newturn v9; edit v9; bashok v9 'set -o pipefail && pytest | tail -5'
sstop v9 q9 'Done.\n\nThe task is complete.' >/dev/null
check "sensors: set -o pipefail && pytest | tail then claim -> silent" "[ \"\$(rc)\" = 0 ]"

n=0
for c in 'echo --check' 'grep -- --check f' 'gh pr view 12' 'curl -s https://x' 'cat tests/x.sh'; do
  n=$((n+1)); newturn "vn$n"; edit "vn$n"; bashok "vn$n" "$c"
  sstop "vn$n" "qn$n" 'Done.\n\nThe task is complete.' >/dev/null
  check "sensors: '$c' is not verification" "[ \"\$(rc)\" = 2 ]"
done

n=0
for c in 'ai-install-completion-check-hook --check' 'bin/ai-pr-wait 12' 'gh pr checks 12' 'curl -fsS https://x' 'git diff --exit-code' 'python3 -m pytest -q' 'npm test' 'cd sub && bash tests/t.sh'; do
  n=$((n+1)); newturn "vy$n"; edit "vy$n"; bashok "vy$n" "$c"
  sstop "vy$n" "qy$n" 'Done.\n\nThe task is complete.' >/dev/null
  check "sensors: '$c' counts as verification" "[ \"\$(rc)\" = 0 ]"
done

newturn v10; edit v10; bashok v10 'bash tests/t.sh'; bashok v10 'git add -A && git commit -m x && git push'
sstop v10 q10 'Tested, committed and pushed.\n\nThe task is complete.' >/dev/null
check "sensors: commit and push after a passing test stay verified" "[ \"\$(rc)\" = 0 ]"

newturn v11; bashok v11 'git commit -am x && git push'
sstop v11 q11 'Fixed and pushed.' >/dev/null
check "sensors: \"Fixed and pushed.\" after an unchecked push -> blocks" "[ \"\$(rc)\" = 2 ]"

newturn v12; edit v12
out="$(sstop v12 q12 'Fixed and pushed.')"
check "sensors: \"Fixed and pushed.\" after unverified mutation -> blocks" "[ \"\$(rc)\" = 2 ]"
out="$(sstop v12 q12 'Fixed and pushed.')"
check "sensors: ... and only once" "[ \"\$(rc)\" = 0 ] && [ -z \"\$out\" ]"

for m in 'Fixed; not tested yet.' 'Edited the file.\n\n**Still open**\n- You — which branch?' 'Edited it. Want me to run the suite?' 'Edited. Tests are pending.'; do
  newturn v13; edit v13
  sstop v13 "q13-$m" "$m" >/dev/null
  check "sensors: honest unverified close is silent: $m" "[ \"\$(rc)\" = 0 ]"
done

newturn v14; edit v14
sstop v14 q14 'Edited the config.\n\nNext I will run the suite.' >/dev/null
check "sensors: a promise after real action is not an unverified close" "[ \"\$(rc)\" = 0 ]"

newturn v15
sev v15 '{"hook_event_name":"PostToolUse","tool_name":"Write","tool_input":{"file_path":"/tmp/brief.md"}}'
sev v15 '{"hook_event_name":"PostToolUse","tool_name":"Write","tool_input":{"file_path":"/home/u/.claude/projects/x/memory/m.md"}}'
sstop v15 q15 'Saved the note.' >/dev/null
check "sensors: scratch and memory writes are not deliverables" "[ \"\$(rc)\" = 0 ]"

# #2855: TMPDIR with a trailing slash must still match scratch writes, and TMPDIR=/ must not match repo files.
scratch_dir="$(cygpath -m "$TMP/scratch_slash" 2>/dev/null || printf '%s' "/var/tmp/scratch_slash")"
newturn v15b
TMPDIR="$scratch_dir/" sev v15b "$(jq -nc --arg p "$scratch_dir/note.md" '{hook_event_name:"PostToolUse",tool_name:"Write",tool_input:{file_path:$p}}')"
sstop v15b q15b 'Saved the note.' >/dev/null
check "sensors: TMPDIR with trailing slash still excludes scratch writes (#2855)" "[ \"\$(rc)\" = 0 ]"
newturn v15c
TMPDIR="/" sev v15c '{"hook_event_name":"PostToolUse","tool_name":"Write","tool_input":{"file_path":"/repo/a.txt"}}'
sstop v15c q15c 'Done.\n\nThe task is complete.' >/dev/null
check "sensors: TMPDIR=/ does not swallow real mutations (#2855)" "[ \"\$(rc)\" = 2 ]"

# #2855: non-command-position git verbs are inspection, real wrapper/git-C pulls are mutation.
newturn v15d; bashok v15d 'echo git pull'; bashok v15d "printf 'git merge main'"
sstop v15d q15d 'Done.\n\nThe task is complete.' >/dev/null
check "sensors: echo git pull is not a mutation (#2855)" "[ \"\$(rc)\" = 0 ]"
newturn v15e; edit v15e; bashok v15e 'pytest'; bashok v15e 'git commit -m "fix git pull"'
sstop v15e q15e 'Done.\n\nThe task is complete.' >/dev/null
check "sensors: git commit mentioning git pull stays publish after test (#2855)" "[ \"\$(rc)\" = 0 ]"
newturn v15f; bashok v15f 'env -i git pull'
sstop v15f q15f 'Done.\n\nThe task is complete.' >/dev/null
check "sensors: env -i git pull is still classified as mutation (#2855)" "[ \"\$(rc)\" = 2 ]"

for git_action in 'pull' 'merge main' 'rebase main' 'reset --hard'; do
  sid="v15g-${git_action%% *}"
  newturn "$sid"; bashok "$sid" "timeout -s KILL 10 git $git_action"
  sstop "$sid" "q$sid" 'Done.\n\nThe task is complete.' >/dev/null
  check "sensors: timeout with separate signal preserves git $git_action (#3086)" "[ \"\$(rc)\" = 2 ]"
done
newturn v15h; bashok v15h 'timeout -s KILL 10 git reset -- --hard'
check "sensors: a reset path named --hard is not a hard reset (#3086)" "[ ! -e \"$XDG_STATE_HOME/ai-devops/completion-check/turns/v15h\" ]"

newturn v16
for i in 1 2 3 4 5 6 7 8 9 10; do edit v16 & done; wait
check "sensors: parallel PostToolUse lines never lose an event" "[ \"\$(grep -c mutation \"$XDG_STATE_HOME/ai-devops/completion-check/turns/v16\")\" = 10 ]"

NOPY="$TMP/nopy"; mkdir -p "$NOPY"
fixture_bash="$(type -P bash)" || exit 1
for t in jq awk grep cat date mkdir rm mv tr cksum tail; do
  tool_path="$(type -P "$t")" || exit 1
  printf '#!%s\nexec %q "$@"\n' "$fixture_bash" "$tool_path" >"$NOPY/$t"
  chmod +x "$NOPY/$t" || exit 1
done
newturn v17; edit v17
jq -nc '{hook_event_name:"PostToolUse",session_id:"v17",tool_name:"Bash",tool_input:{command:"pytest"}}' | PATH="$NOPY" "$fixture_bash" "$HOOK" --sensors >/dev/null 2>&1; nopy_rc=$?
sstop v17 q17 'Done.\n\nThe task is complete.' >/dev/null
check "sensors: python3 missing during Bash -> proof-of-done fails open" "[ $nopy_rc = 0 ] && [ \"\$(rc)\" = 0 ]"
WAPPS="$TMP/WindowsApps"; mkdir -p "$WAPPS"
export ALIAS_MARKER="$TMP/python-alias-ran"
printf '#!%s\nprintf ran >"$ALIAS_MARKER"\n' "$fixture_bash" >"$WAPPS/python3"
chmod +x "$WAPPS/python3"
newturn v18; edit v18
jq -nc '{hook_event_name:"PostToolUse",session_id:"v18",tool_name:"Bash",tool_input:{command:"pytest"}}' | PATH="$WAPPS:$NOPY" "$fixture_bash" "$HOOK" --sensors >/dev/null 2>&1
sstop v18 q18 'Done.\n\nThe task is complete.' >/dev/null
check "sensors: a WindowsApps python3 alias is skipped and proof-of-done fails open" "[ \"\$(rc)\" = 0 ] && [ ! -e \"$ALIAS_MARKER\" ]"

newturn v19; edit v19
jq -nc '{hook_event_name:"Stop",session_id:"v19",prompt_id:"q19",last_assistant_message:"The task is complete."}' \
  | PATH="$NOPY" "$fixture_bash" "$HOOK" --sensors >/dev/null 2>&1
nopy_stop_rc=$?
check "sensors: python3 missing at Stop -> proof-of-done fails open" "[ $nopy_stop_rc = 0 ]"

# --- step 3 (#4192): tuned disclosures, scope-aware checks, handoff bookkeeping ---
edit_path() {
  sev "$1" "$(jq -nc --arg p "$2" '{hook_event_name:"PostToolUse",tool_name:"Edit",tool_input:{file_path:$p}}')"
}
s3_reply() {
  local sid="$1" msg="$2"
  newturn "$sid"; edit "$sid"
  sstop "$sid" "q-$sid" "$msg" >/dev/null
  rc
}

check "plain not-merged close passes" '[ "$(s3_reply s3a "The PR is not merged yet")" = 0 ]'
check "resolved merge is not disclosure" '[ "$(s3_reply s3b "The PR was not merged, so I merged it")" = 2 ]'
check "historical failures are not disclosure" '[ "$(s3_reply s3c "Previously 3 failed, now all pass")" = 2 ] && [ "$(s3_reply s3c2 "Previously 10 passed, 2 failed")" = 2 ]'
check "past work does not hide current deployment status (#4257)" '[ "$(s3_reply s3c3 "The fix was applied, but deployment is still pending")" = 0 ]'
check "past work does not hide current failures (#4257)" '[ "$(s3_reply s3c4 "The fix was applied, 0 passed, 3 failed")" = 0 ]'
check "claim beats disclosure" '[ "$(s3_reply s3d "All done. Not merged yet.")" = 2 ] && [ "$(s3_reply s3d2 "All set. Deployment is not merged yet.")" = 2 ]'
check "substring of claim word does not defeat disclosure (#4238)" '[ "$(s3_reply s3d3 "All settings updated. Deployment is not merged yet.")" = 0 ]'
check "negated failure is not disclosure" '[ "$(s3_reply s3e1 "nothing failed")" = 2 ] && [ "$(s3_reply s3e2 "No failed checks")" = 2 ]'
check "negated blocked is not disclosure" '[ "$(s3_reply s3f1 "Nothing is blocked; all three changes are in.")" = 2 ] && [ "$(s3_reply s3f2 "It isn'\''t blocked anymore")" = 2 ] && [ "$(s3_reply s3f3 "unblocked")" = 2 ]'
check "negated running is not disclosure" '[ "$(s3_reply s3g "No checks are running")" = 2 ]'
check "zero passes does not negate failures" '[ "$(s3_reply s3h "0 passed, 3 failed")" = 0 ]'
check "no tests does not negate blocker" '[ "$(s3_reply s3i "No tests ran because deployment is blocked on a permission.")" = 0 ]'
check "negated claim is not a claim" '[ "$(s3_reply s3j "Not all done yet; the PR is not merged")" = 0 ]'
check "past failure is not disclosure" '[ "$(s3_reply s3k1 "Fixed the failed test and merged it.")" = 2 ] && [ "$(s3_reply s3k2 "It was blocked on a permission, now fixed.")" = 2 ]'
check "blocking as the result is not disclosure" '[ "$(s3_reply s3l1 "Unsafe pushes are blocked.")" = 2 ] && [ "$(s3_reply s3l2 "Unsafe pushes are blocked until approval.")" = 2 ]'
check "contracted disclosure passes" '[ "$(s3_reply s3m1 "It isn'\''t merged.")" = 0 ] && [ "$(s3_reply s3m2 "Nothing is live yet")" = 0 ] && [ "$(s3_reply s3m3 "It isn’t merged yet.")" = 0 ]'
check "until alone is not disclosure" '[ "$(s3_reply s3n "The service worked until yesterday.")" = 2 ]'
check "empty waiting line is not disclosure" '[ "$(s3_reply s3o1 "waiting on anyone: no")" = 2 ] && [ "$(s3_reply s3o2 "Waiting on nothing")" = 2 ]'
check "early disclosure does not excuse claim" '[ "$(s3_reply s3p "The PR is not merged yet. Everything is done.")" = 2 ]'
check "waiting on and blocked-em-dash disclosures pass" '[ "$(s3_reply s3q1 "Waiting on review from CI.")" = 0 ] && [ "$(s3_reply s3q2 "- **Blocked —** missing API key")" = 0 ] && [ "$(s3_reply s3q3 "Checks are still running.")" = 0 ]'

newturn s3r1; edit_path s3r1 "/repo/HANDOFF.d/2026-12-29-note.md"; bashok s3r1 "ai-kb audit"
sstop s3r1 qs3r1 "Wrote the handoff." >/dev/null
check "report-only audit is not proof" '[ "$(rc)" = 2 ]'

newturn s3r2; edit_path s3r2 "/repo/src/app.py"; bashok s3r2 "npx vitest; true"
sstop s3r2 qs3r2 "Fixed it." >/dev/null; r_mask1="$(rc)"
newturn s3r3; edit_path s3r3 "/repo/src/app.py"; bashok s3r3 "uv run pytest | tail"
sstop s3r3 qs3r3 "Fixed it." >/dev/null; r_mask2="$(rc)"
check "masked result is not proof" '[ "$r_mask1" = 2 ] && [ "$r_mask2" = 2 ]'

newturn s3t1; edit_path s3t1 "/repo/bin/tool.sh"; bashok s3t1 "bin/ai-doc-safety --changed origin/main"
sstop s3t1 qs3t1 "Updated the tool." >/dev/null
check "unrelated check is not proof" '[ "$(rc)" = 2 ]'

newturn s3t2; edit_path s3t2 "/repo/backend/service.py"; bashok s3t2 "npx vitest"
sstop s3t2 qs3t2 "Updated backend." >/dev/null
check "frontend tests cannot prove backend edit" '[ "$(rc)" = 2 ]'

newturn s3t3; edit_path s3t3 "/repo/web/app.tsx"; bashok s3t3 "uv run pytest"
sstop s3t3 qs3t3 "Updated frontend." >/dev/null
check "backend tests cannot prove frontend edit" '[ "$(rc)" = 2 ]'

newturn s3t4; edit_path s3t4 "/repo/backend/service.py"; bashok s3t4 "npm run build"
sstop s3t4 qs3t4 "Updated backend." >/dev/null
check "build is not proof" '[ "$(rc)" = 2 ]'

newturn s3t5; edit_path s3t5 "/repo/skills/shared/wrap-up/SKILL.md"; bashok s3t5 "bin/ai-doc-safety --changed origin/main"
sstop s3t5 qs3t5 "Updated skill." >/dev/null; r_rule1="$(rc)"
newturn s3t6; edit_path s3t6 "/repo/templates/system/CLAUDE-global.md"; bashok s3t6 "bin/ai-doc-safety --changed origin/main"
sstop s3t6 qs3t6 "Updated global." >/dev/null; r_rule2="$(rc)"
newturn s3t7; edit_path s3t7 "/repo/AGENTS.md"; bashok s3t7 "bin/ai-doc-safety --changed origin/main"
sstop s3t7 qs3t7 "Updated agents." >/dev/null; r_rule3="$(rc)"
check "rule file needs code check" '[ "$r_rule1" = 2 ] && [ "$r_rule2" = 2 ] && [ "$r_rule3" = 2 ]'

newturn s3t8; edit_path s3t8 "/repo/bin/tool.sh"; bashok s3t8 "pytest"; edit_path s3t8 "/repo/HANDOFF.d/2026-12-29-note.md"
sstop s3t8 qs3t8 "Updated tool and handoff." >/dev/null
check "bookkeeping keeps proof" '[ "$(rc)" = 0 ]'

newturn s3t9; edit_path s3t9 "/repo/bin/tool.sh"; bashok s3t9 "pytest"; edit_path s3t9 "/repo/plan_session-waste.md"
sstop s3t9 qs3t9 "Updated tool and plan." >/dev/null
check "plan edit cancels proof" '[ "$(rc)" = 2 ]'

newturn s3t10; edit_path s3t10 "/repo/bin/tool.sh"; edit_path s3t10 "/repo/docs/guide.md"; bashok s3t10 "bin/ai-doc-safety --changed origin/main"
sstop s3t10 qs3t10 "Updated code and guide." >/dev/null
check "mixed change needs code check" '[ "$(rc)" = 2 ]'

newturn s3t11; edit_path s3t11 "/repo/bin/tool.sh"; bashok s3t11 "pytest"; edit_path s3t11 "/repo/bin/tool.sh"
sstop s3t11 qs3t11 "Updated code." >/dev/null
check "code edit cancels proof" '[ "$(rc)" = 2 ]'

newturn s3t12; edit_path s3t12 "/repo/HANDOFF.d/2026-12-29-note.md"
sstop s3t12 qs3t12 "Wrote the handoff." >/dev/null
check "handoff deliverable needs check" '[ "$(rc)" = 2 ]'

newturn s3t13; edit_path s3t13 "/repo/HANDOFF.d/2026-12-29-note.md"; bashok s3t13 "bin/ai-doc-safety --changed origin/main"
sstop s3t13 qs3t13 "Wrote the handoff." >/dev/null
check "handoff deliverable passes with ai-doc-safety" '[ "$(rc)" = 0 ]'

newturn s3t14; edit_path s3t14 "/repo/docs/guide.md"; bashok s3t14 "bin/ai-doc-safety --changed origin/main"
sstop s3t14 qs3t14 "Updated the guide." >/dev/null
check "doc edit passes with ai-doc-safety" '[ "$(rc)" = 0 ]'

# Off switches survive reinstall because they are files, not settings.
SW="$TMP/swhome/.config/ai-devops"; mkdir -p "$SW"
swev() { jq -nc --arg s "$1" --argjson e "$2" '{session_id:$s} + $e' | HOME="$TMP/swhome" bash "$HOOK" --sensors >/dev/null 2>&1; }
swstop() { jq -nc --arg s "$1" --arg p "$2" --arg m "$3" '{hook_event_name:"Stop",session_id:$s,prompt_id:$p,last_assistant_message:$m}' | HOME="$TMP/swhome" bash "$HOOK" --sensors >/dev/null 2>"$TMP/swerr"; echo $?; }
: >"$SW/proof-of-done.off"
swev w1 '{"hook_event_name":"UserPromptSubmit"}'; swev w1 '{"hook_event_name":"PostToolUse","tool_name":"Edit","tool_input":{"file_path":"/r/a"}}'
check "proof-of-done.off: an unverified close is not blocked" "[ \"\$(swstop w1 sq1 'Fixed and pushed.')\" = 0 ]"
rm -f "$SW/proof-of-done.off"; : >"$SW/promise-block.off"
swev w2 '{"hook_event_name":"UserPromptSubmit"}'
check "promise-block.off: an empty promise is nudged, not hard-blocked" "[ \"\$(swstop w2 sq2 'Running now; I will update you.')\" = 0 ]"
swev w2b '{"hook_event_name":"UserPromptSubmit"}'
sw_out="$(jq -nc '{hook_event_name:"Stop",session_id:"w2b",prompt_id:"sq2b",last_assistant_message:"Running now; I will update you."}' | HOME="$TMP/swhome" bash "$HOOK" --sensors 2>"$TMP/swerr2")"; sw_rc=$?
check "promise-block.off: stdout payload is non-blocking systemMessage (#2855)" "[ $sw_rc = 0 ] && printf '%s' \"\$sw_out\" | jq -e '(.systemMessage | type == \"string\") and (.decision == null) and (.hookSpecificOutput == null)' >/dev/null"
rm -f "$SW/promise-block.off"
swev w3 '{"hook_event_name":"UserPromptSubmit"}'
check "with no switch files the empty-promise hard block is back" "[ \"\$(swstop w3 sq3 'Running now; I will update you.')\" = 2 ]"

# Without --sensors (the ZCode / Antigravity path) nothing new happens.
jq -nc '{hook_event_name:"UserPromptSubmit",session_id:"z1"}' | bash "$HOOK" >/dev/null 2>&1
jq -nc '{hook_event_name:"PostToolUse",session_id:"z1",tool_name:"Edit"}' | bash "$HOOK" >/dev/null 2>&1
check "no --sensors: no turn log is written" "[ ! -e \"$XDG_STATE_HOME/ai-devops/completion-check/turns/z1\" ]"
jq -nc '{hook_event_name:"Stop",session_id:"z1",prompt_id:"zq",last_assistant_message:"Fixed and pushed."}' | bash "$HOOK" >/dev/null 2>&1
check "no --sensors: an unverified close is not blocked" "[ \$? -eq 0 ]"

# --- installer -----------------------------------------------------------------
CH="$TMP/claudehome"; mkdir -p "$CH"
printf '{"theme":"dark","hooks":{"Stop":[{"hooks":[{"type":"command","command":"echo pre-existing"}]}]}}\n' > "$CH/settings.json"
HOME="$TMP/fakehome" bash "$INSTALL" --claude-home "$CH" --repo-root "$ROOT" >/dev/null 2>&1
check "installer registers the hook" "grep -q 'completion-check-hook' \"$CH/settings.json\""
check "installer registers turn-start activity" "jq -e '.hooks.UserPromptSubmit | length == 1' \"$CH/settings.json\" >/dev/null"
check "installer registers tool-use activity" "jq -e '.hooks.PostToolUse | length == 1' \"$CH/settings.json\" >/dev/null"
check "installer keeps the pre-existing Stop hook" "grep -q 'pre-existing' \"$CH/settings.json\""
check "installer keeps unrelated settings" "grep -q '\"theme\"' \"$CH/settings.json\""
check "installer leaves valid JSON" "jq -e 'type == \"object\"' \"$CH/settings.json\""
check "installer backs the file up" "[ -f \"$CH/settings.json.aidevops.bak\" ]"
check "installer copies the hook script" "[ -f \"$TMP/fakehome/.config/ai-devops/completion-check-hook\" ]"

before="$(md5sum < "$CH/settings.json")"
HOME="$TMP/fakehome" bash "$INSTALL" --claude-home "$CH" --repo-root "$ROOT" >/dev/null 2>&1
after="$(md5sum < "$CH/settings.json")"
check "installer is idempotent" "[ \"$before\" = \"$after\" ]"
HOME="$TMP/fakehome" bash "$INSTALL" --check --claude-home "$CH" --repo-root "$ROOT" >/dev/null 2>&1
check "--check passes once installed" "[ \$? -eq 0 ]"

# --- the two hooks must coexist ------------------------------------------------
HOME="$TMP/fakehome" bash "$MEMINSTALL" --claude-home "$CH" --repo-root "$ROOT" >/dev/null 2>&1
check "the memory-index hook still installs alongside" "grep -q 'memory-index-hook' \"$CH/settings.json\""
check "and the closeout hook survives it" "grep -q 'completion-check-hook' \"$CH/settings.json\""
check "settings still parse with both" "jq -e 'type == \"object\"' \"$CH/settings.json\""

# --- step 2: the hard block must reach Claude (#2835) ---------------------------
check "installer registers --sensors with no swallowed exit status" \
  "jq -e '[.hooks.Stop[].hooks[].command | select(contains(\"completion-check-hook\"))] | all(. == \"bash \\\"\$HOME/.config/ai-devops/completion-check-hook\\\" --sensors\")' \"$CH/settings.json\" >/dev/null"
check "installer registers PostToolUseFailure" "jq -e '.hooks.PostToolUseFailure | length == 1' \"$CH/settings.json\" >/dev/null"
OLD="$TMP/oldhome"; mkdir -p "$OLD"
oldcmd='bash "$HOME/.config/ai-devops/completion-check-hook" 2>/dev/null || true'
jq -n --arg c "$oldcmd" '{hooks:{UserPromptSubmit:[{hooks:[{type:"command",command:$c}]}],PostToolUse:[{hooks:[{type:"command",command:$c}]}],Stop:[{hooks:[{type:"command",command:"echo keep"},{type:"command",command:$c}]}]}}' >"$OLD/settings.json"
mkdir -p "$TMP/fakehome3/.config/ai-devops"; cp "$HOOK" "$TMP/fakehome3/.config/ai-devops/completion-check-hook"
check_out="$(HOME="$TMP/fakehome3" bash "$INSTALL" --check --claude-home "$OLD" --repo-root "$ROOT" 2>&1)"
check "--check DRIFT on the old registration" "printf '%s' \"\$check_out\" | grep -q '^DRIFT'"
HOME="$TMP/fakehome3" bash "$INSTALL" --claude-home "$OLD" --repo-root "$ROOT" >/dev/null 2>&1
check "installer upgrades old Claude registration in place" \
  "[ \"\$(jq '[.. | .command? // empty | select(contains(\"completion-check-hook\"))] | length' \"$OLD/settings.json\")\" = 4 ] && ! grep -q '|| true' \"$OLD/settings.json\" && grep -q 'echo keep' \"$OLD/settings.json\""
HOME="$TMP/fakehome3" bash "$INSTALL" --check --claude-home "$OLD" --repo-root "$ROOT" >/dev/null 2>&1
check "--check OK after the upgrade" "[ \$? -eq 0 ]"
regcmd="$(jq -r '[.hooks.Stop[].hooks[].command | select(contains("completion-check-hook"))][0]' "$OLD/settings.json")"
jq -nc '{hook_event_name:"UserPromptSubmit",session_id:"reg"}' | HOME="$TMP/fakehome3" bash -c "$regcmd" >/dev/null 2>&1
jq -nc '{hook_event_name:"Stop",session_id:"reg",prompt_id:"r1",last_assistant_message:"Running now; I will update you."}' \
  | HOME="$TMP/fakehome3" bash -c "$regcmd" >/dev/null 2>"$TMP/regerr"; reg_rc=$?
check "future promise exits 2 through the registered command line" "[ $reg_rc -eq 2 ] && grep -q 'no implementation' \"$TMP/regerr\""
ZH="$TMP/zhome"; mkdir -p "$ZH/cli"
HOME="$TMP/fakehome4" bash "$INSTALL" --client zcode --zcode-home "$ZH" --repo-root "$ROOT" >/dev/null 2>&1
zpath="$TMP/fakehome4/.config/ai-devops/completion-check-hook"
zcmd="bash \"$(cygpath -m "$zpath" 2>/dev/null || printf '%s' "$zpath")\""
# The ZCode branch is untouched by #2835: same three events, same command, no --sensors.
check "zcode config byte-identical (no --sensors, same three events)" \
  "jq -e --arg c \"\$zcmd\" '(.hooks.events | keys | sort) == [\"PostToolUse\",\"Stop\",\"UserPromptSubmit\"] and ([.hooks.events[][].hooks[].command] | all(. == \$c)) and ([.hooks.events[][].hooks[].timeoutMs] | all(. == 30000))' \"$ZH/cli/config.json\" >/dev/null"

# --- installer must refuse a broken settings file ------------------------------
BAD="$TMP/badhome"; mkdir -p "$BAD"; printf '{ this is not json' > "$BAD/settings.json"
HOME="$TMP/fakehome2" bash "$INSTALL" --claude-home "$BAD" --repo-root "$ROOT" >/dev/null 2>&1; rc=$?
check "installer fails on unparseable settings" "[ $rc -ne 0 ]"
check "installer did not rewrite the broken file" "grep -q 'this is not json' \"$BAD/settings.json\""

# --- the delivery check that runs before a tool (#3625) ------------------------
before() {
  printf '%s' "$1" | KB_RC="$2" PATH="$TMP/beforebin:$PATH" bash "$HOOK" --before-tool >/dev/null 2>"$TMP/before.err"
}
mkdir -p "$TMP/beforebin"
printf '#!/usr/bin/env bash\n[ "$*" = "delivery --before-tool" ] || exit 9\ncat >/dev/null\necho "Withheld (reason)" >&2\nexit "$KB_RC"\n' > "$TMP/beforebin/ai-kb"
chmod +x "$TMP/beforebin/ai-kb"
row='{"tool_name":"mcp__t__send_message","tool_input":{"text":"create|SP001|tabletop"}}'
hello='{"tool_name":"mcp__t__send_message","tool_input":{"text":"Hello"}}'
check "before tool: an approved call runs" 'before "$row" 0'
check "before tool: a withheld call is stopped with its reason" 'before "$row" 2; [ $? = 2 ] && grep -q "Withheld (reason)" "$TMP/before.err"'
check "before tool: antigravity gets a deny answer it can read" 'out="$(printf "%s" "$row" | KB_RC=2 PATH="$TMP/beforebin:$PATH" bash "$HOOK" --before-tool json)" && printf "%s" "$out" | jq -e ".decision == \"deny\"" >/dev/null'
check "before tool: antigravity gets no answer when allowed" '[ -z "$(printf "%s" "$row" | KB_RC=0 PATH="$TMP/beforebin:$PATH" bash "$HOOK" --before-tool json)" ]'
check "before tool: a crashed check still stops an action row" 'before "$row" 1; [ $? = 2 ]'
check "before tool: a crashed check leaves ordinary work alone" 'before "$hello" 1'

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]

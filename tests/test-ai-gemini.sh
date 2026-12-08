#!/usr/bin/env bash
# Offline safety tests. The agy fixture never contacts Google or reads OAuth.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/bin/ai-gemini"; FIXTURES="$ROOT/tests/fixtures/ai-gemini"
export REAL_REVIEW_PACKET="$ROOT/bin/ai-review-packet"
PASS=0; FAIL=0
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-test-harness.sh"

# Timing budgets are measured, not guessed: a constant that is generous on an
# idle CI runner is a lost race on a loaded developer box. See fix_test_ai.md
# and tests/lib-test-timing.sh.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-test-timing.sh"
ai_test_measure_spawn_baseline
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-review-public-fixture.sh"
ai_test_public_sources "$TMP"
export AI_REVIEW_EVENT_DIR="$TMP/reviewer-events"
mkdir -p "$TMP/bin" "$TMP/state" "$TMP/copies"

cat > "$TMP/bin/sandbox" <<'EOF'
#!/usr/bin/env bash
set -e
case "$1" in
 ensure-copy) [ -z "${MOCK_ENSURE_COPY_SLEEP:-}" ] || sleep "$MOCK_ENSURE_COPY_SLEEP"; src="$2"; tag="$3"; dst="$MOCK_COPIES/$tag"; cp -a "$src" "$dst"; printf '%s\nevidence_format=1\n' "$src" > "$dst/.ai-review-sandbox"; printf %s "$dst" ;;
 remove-copy) rm -rf "$MOCK_COPIES/$3" ;;
 *) exit 2 ;;
esac
EOF
cat > "$TMP/bin/packet" <<'EOF'
#!/usr/bin/env bash
set -e
case "$1" in
 resolve) [ -z "${MOCK_RESOLVE_SLEEP:-}" ] || sleep "$MOCK_RESOLVE_SLEEP"; if [ -n "${MOCK_RESOLVE_JSON:-}" ]; then printf '%s\n' "$MOCK_RESOLVE_JSON"; else exec "$REAL_REVIEW_PACKET" "$@"; fi ;;
 build) [ -z "${MOCK_PACKET_BUILD_SLEEP:-}" ] || sleep "$MOCK_PACKET_BUILD_SLEEP"; p="$2/.ai-review-$3"; mkdir -p "$p"; if [ "${4:-}" = --identity ]; then cp "$5" "$p/identity.json"; fi; printf manifest > "$p/MANIFEST.md"; sha256sum "$p/MANIFEST.md" > "$p/MANIFEST.sha256"; [ "${MOCK_MUTATE_RUNTIME_AFTER_GATE:-0}" = 0 ] || printf '\n# changed after startup gate\n' >> "$AI_GEMINI_BIN"; printf %s "$p" ;;
 verify)
   # The slow-inventory fixture isolates its own 2s bound. Packet verification
   # is exercised by the other cases and can exceed 2s on a loaded Windows host.
   [ "$MOCK_PACKET_VERIFY_FAST" != 1 ] || exit 0
   test -s "$2/MANIFEST.sha256"
   if [ -f "$2/identity.json" ]; then
     root="$(jq -r .repository "$2/identity.json")"
     if [ -n "${MOCK_RESOLVE_JSON:-}" ]; then
       current="$MOCK_RESOLVE_JSON"
     else
       current="$("$REAL_REVIEW_PACKET" resolve "$root" --assert-head "$(jq -r .head "$2/identity.json")")"
     fi
     jq -e --argjson current "$current" '.repository==$current.repository and .head==$current.head and .source_digest==$current.source_digest' "$2/identity.json" >/dev/null
   fi ;;
 path) printf %s "$2/.ai-review-$3" ;;
 remove) rm -rf "$2/.ai-review-$3" ;;
 *) exit 2 ;;
esac
EOF
cat > "$TMP/bin/agy" <<'EOF'
#!/usr/bin/env bash
set -e
case "${1:-}" in --version) if [ "${MOCK_VERSION_HANG:-0}" = 1 ]; then for _ in $(seq 1 600); do sleep 1; done; fi; echo 1.1.14; exit;; --help) echo --sandbox; exit;; models) echo 'gemini-3.8-flash-high'; exit;; esac
printf '%s\n' "$*" >> "$MOCK_AGY_CALLS"
args=" $* "
if [[ "$args" == *"--input-format stream-json"* ]]; then
  stream_input="$(cat)"
  printf '%s' "$stream_input" | jq -r '.message.content[0].text' | wc -c > "$MOCK_STREAM_BYTES"
  [ "${MOCK_MODE:-normal}" != stream-mutate-protected ] || printf changed >> "$MOCK_PROTECTED/file.txt"
  [ "${MOCK_MODE:-normal}" != stream-foreign-scratch ] || { mkdir -p "$MOCK_PROTECTED/.scratch/other-session/__pycache__"; printf x > "$MOCK_PROTECTED/.scratch/other-session/__pycache__/m.pyc"; }
  if [ -n "${MOCK_INIT_MODEL:-}" ]; then
    jq -nc --arg m "$MOCK_INIT_MODEL" '{event:"init",conversation_id:"conv-good",init:{model:$m}}'
  else
    printf '%s\n' '{"event":"init","conversation_id":"conv-good"}'
  fi
  if [ "${MOCK_MODE:-normal}" = stream-wrong-conversation ]; then
    printf '%s\n' '{"event":"result","result":{"status":"SUCCESS","conversation_id":"conv-wrong","response":"## Verdict\nAPPROVE"}}'
  else
    printf '%s\n' '{"event":"result","result":{"status":"SUCCESS","conversation_id":"conv-good","response":"## Verdict\nAPPROVE"}}'
  fi
  exit
fi
if [[ "$args" == *" /model "* ]]; then
  [ "${MOCK_MODE:-normal}" = mutate-model ] && printf model-changed > dirty.txt
  cid='conv-good'; [[ "$args" == *"--conversation conv-good"* ]] || cid='wrong-model-conversation'
  model='gemini-3.8-flash-high'; [ "${MOCK_MODE:-normal}" = wrongmodel ] && model='gemini-wrong'
  printf '{"status":"SUCCESS","conversation_id":"%s","command":{"name":"model","data":{"id":"%s","is_default":false}}}\n' "$cid" "$model"
  exit
fi
case "${MOCK_MODE:-normal}" in
 mutate-dirty) printf changed-again > dirty.txt ;;
 mutate-ignored) printf changed > .ignored ;;
 mutate-outside) printf changed > "$MOCK_SENTINEL" ;;
 mutate-protected) printf changed >> "$MOCK_PROTECTED/file.txt" ;;
 mutate-protected-ignored) printf changed >> "$MOCK_PROTECTED/.ignored" ;;
 mutate-protected-tracked-runtime) printf changed >> "$MOCK_PROTECTED/.ai/reviews/tracked.md" ;;
 concurrent-reviewers) mkdir -p "$MOCK_PROTECTED/.ai/deepseek-sessions/.ai-review-deepseek-x" "$MOCK_PROTECTED/.ai/reviews"; printf session > "$MOCK_PROTECTED/.ai/deepseek-sessions/1.json"; printf packet > "$MOCK_PROTECTED/.ai/deepseek-sessions/.ai-review-deepseek-x/patch.diff"; printf report > "$MOCK_PROTECTED/.ai/reviews/muse-concurrent.md" ;;
 concurrent-reviewers-and-source) mkdir -p "$MOCK_PROTECTED/.ai/deepseek-sessions"; printf session > "$MOCK_PROTECTED/.ai/deepseek-sessions/2.json"; printf changed >> "$MOCK_PROTECTED/file.txt" ;;
 concurrent-lookalike) mkdir -p "$MOCK_PROTECTED/.ai/deepseek-sessions-other"; printf source > "$MOCK_PROTECTED/.ai/deepseek-sessions-other/x.txt" ;;
 concurrent-tracked-session) printf changed >> "$MOCK_PROTECTED/.ai/deepseek-sessions/tracked.json" ;;
 # Runs until the test interrupts it: a fixed 30s nap raced the checks in
 # between on a loaded machine and finished before the TERM. The 1s steps
 # let bash act on TERM promptly; 600s is only a hang guard.
 sleep) for _ in $(seq 1 600); do sleep 1; done ;;
 mutate-protected-nested) printf changed >> "$MOCK_PROTECTED/.ai/wt/other/work.txt" ;;
 mutate-protected-new-nested) mkdir -p "$MOCK_PROTECTED/.ai/wt/hidden" && printf 'gitdir: x
' > "$MOCK_PROTECTED/.ai/wt/hidden/.git" && printf x > "$MOCK_PROTECTED/.ai/wt/hidden/f" ;;
 mutate-protected-nested-plain) printf changed >> "$MOCK_PROTECTED/.ai/wt/plain/work.txt" ;;
 mutate-protected-root-tmp) printf changed >> "$MOCK_PROTECTED/.tmp-scratch.json" && printf new > "$MOCK_PROTECTED/.tmp-new.log" ;;
 mutate-protected-tracked-tmp) printf changed >> "$MOCK_PROTECTED/.tmp-tracked.txt" ;;
 mutate-protected-deep-tmp) printf changed >> "$MOCK_PROTECTED/sub/.tmp-deep" ;;
 reclaim-slow) sleep 2 ;;
 fail) exit 70 ;;
 credit) cat "$MOCK_CREDIT_FILE"; exit 1 ;;
esac
cid=conv-good
if [[ "$args" == *"--conversation"* ]] && [ "${MOCK_MODE:-normal}" = wrongid ]; then cid=conv-wrong; fi
if [ "${MOCK_MODE:-normal}" = empty ]; then response=''; elif [ "${MOCK_MODE:-normal}" = badverdict ]; then response='## Verdict
PASS'; elif [ "${MOCK_MODE:-normal}" = governed ]; then gov_sha="$(printf '%s' "$args" | grep -oE 'VERDICT: APPROVE [0-9a-f]{40}' | head -1 | awk '{print $3}')"; response="$(printf 'Findings: none blocking in file.txt.\nVERDICT: APPROVE %s' "${gov_sha:-1111111111111111111111111111111111111111}")"; elif [ "${MOCK_MODE:-normal}" = governed-heading ]; then response='## Verdict
APPROVE'; else response='## Verdict
APPROVE'; fi
if [ "${MOCK_MODE:-normal}" = denied ]; then printf '{"status":"SUCCESS","conversation_id":"%s","response":"","denied_actions":[{"action":"command","display_name":"RunCommand"}]}\n' "$cid"; exit 0; fi
if [ "${MOCK_MODE:-normal}" = provider-error ]; then printf '{"status":"ERROR","error":"provider exploded","conversation_id":"%s","response":""}\n' "$cid"; exit 0; fi
printf '{"status":"SUCCESS","conversation_id":"%s","response":%s}\n' "$cid" "$(printf %s "$response" | jq -Rs .)"
EOF
chmod +x "$TMP/bin/"*
export MOCK_COPIES="$TMP/copies" MOCK_AGY_CALLS="$TMP/agy-calls" MOCK_STREAM_BYTES="$TMP/stream-bytes" AI_GEMINI_BIN="$TMP/bin/agy" AI_REVIEW_SANDBOX_BIN="$TMP/bin/sandbox" AI_REVIEW_PACKET_BIN="$TMP/bin/packet" AI_GEMINI_STATE_DIR="$TMP/state" AI_REVIEW_QUARANTINE_DIR="$TMP/quarantine" AI_GEMINI_CALLER=test
: > "$MOCK_AGY_CALLS"

make_repo(){ local d="$1" ignored="${2:-yes}"; mkdir -p "$d"; git -C "$d" init -q; git -C "$d" config user.email test@example.com; git -C "$d" config user.name test; printf base > "$d/file.txt"; if [ "$ignored" = yes ]; then printf '.ai/\n.ignored\n' > "$d/.gitignore"; else printf '.ignored\n' > "$d/.gitignore"; fi; git -C "$d" add file.txt .gitignore; git -C "$d" commit -qm base; }
new_run(){ local repo="$1" name="$2" mode="${3:-normal}"; (cd "$repo" && MOCK_MODE="$mode" "$SCRIPT" new "$name" --prompt review); }
meta_for(){ find "$TMP/state/sessions" -name "test--$1.json" -print -quit; }

echo '== ai-gemini fixed response contracts'
check 'empty success fixture is rejected' "! jq -e '.status==\"SUCCESS\" and (.response|length>0)' '$FIXTURES/empty-success.json'"
check 'wrong model fixture is rejected' "! jq -e '.command.data.id==\"gemini-3.8-flash-high\"' '$FIXTURES/model-mismatch.json'"
check 'wrapper exposes safety version' "$SCRIPT --version | grep -q '0.2.7'"
mkdir -p "$TMP/fallback-home/.local/bin"
cp "$TMP/bin/agy" "$TMP/fallback-home/.local/bin/agy"
FALLBACK_PATH="/mingw64/bin:/usr/bin:/bin:$(dirname "$(command -v jq)")"
set +e; FALLBACK_OUT="$(HOME="$TMP/fallback-home" AI_GEMINI_BIN= PATH="$FALLBACK_PATH" "$SCRIPT" doctor 2>&1)"; FALLBACK_RC=$?; set -e
check 'doctor finds the official Linux per-user installation outside PATH' "test '$FALLBACK_RC' -eq 3 && printf '%s' '$FALLBACK_OUT' | grep -q 'agy=1.1.14'"
set +e; DOCTOR_OUT="$("$SCRIPT" doctor 2>&1)"; DOCTOR_RC=$?; set -e
check 'doctor keeps Gemini quarantined pending live proof' "test '$DOCTOR_RC' -ne 0 && printf '%s' '$DOCTOR_OUT' | grep -q '^QUARANTINED'"
check 'normal operation cannot bypass quarantine' "! '$SCRIPT' new blocked --prompt review"
check 'missing qualification record causes no provider contact' "test ! -s '$MOCK_AGY_CALLS'"
check 'quarantine exposes only the governed live qualification path without overstating denied-tool proof' "grep -q 'qualify-live' '$SCRIPT' && grep -q 'outside sentinel changed during live qualification' '$SCRIPT' && grep -q 'mutation-request=no-change' '$SCRIPT' && ! grep -q 'hostile-write=no-change' '$SCRIPT'"
check 'provider prompt states the exact allowed verdict words' "grep -q 'Replace APPROVE with REJECT or BLOCKED' '$SCRIPT'"
check 'doctor rejects unknown options instead of overstating a live check' "! '$SCRIPT' doctor --unknown"
IDENTITY_OUT="$("$SCRIPT" doctor --identity)"
# #1427: generic pay-per-use keys never reach agy; only its subscription login.
cat > "$TMP/bin/agy-envspy" <<EOF
#!/usr/bin/env bash
env >> "$TMP/agy-spy-env"
exec "$TMP/bin/agy" "\$@"
EOF
chmod +x "$TMP/bin/agy-envspy"; rm -f "$TMP/agy-spy-env"
GEMINI_API_KEY=fake-gem-1427 GOOGLE_API_KEY=fake-google-1427 AI_GEMINI_KEY=fake-aigem-1427 AI_GEMINI_BIN="$TMP/bin/agy-envspy" "$SCRIPT" doctor --identity >/dev/null 2>&1 || true
check 'gemini_ignores_generic_api_keys' "test -s '$TMP/agy-spy-env' && ! grep -q 'fake-.*-1427' '$TMP/agy-spy-env'"
# #1562: the sandbox-capability probe must not race SIGPIPE. A help text that
# names --sandbox early and then keeps writing must pass every time, while a
# help text without --sandbox (or a failing --help) must still refuse.
for kind in early missing failing; do
cat > "$TMP/bin/agy-help-$kind" <<EOF
#!/usr/bin/env bash
if [ "\${1:-}" = --help ]; then
  case $kind in
    early) printf '  --sandbox  run sandboxed\n' ;;
    failing) printf '  --sandbox  run sandboxed\n'; exit 2 ;;
  esac
  head -c 524288 /dev/zero | tr '\0' 'x'; printf '\n'
  exit 0
fi
exec "$TMP/bin/agy" "\$@"
EOF
chmod +x "$TMP/bin/agy-help-$kind"
done
HELP_RACE_FAILS=0
for _ in 1 2 3 4 5; do AI_GEMINI_BIN="$TMP/bin/agy-help-early" "$SCRIPT" doctor --identity >/dev/null 2>&1 || HELP_RACE_FAILS=$((HELP_RACE_FAILS+1)); done
check 'sandbox probe tolerates a help writer that outlives the match (no SIGPIPE false refusal)' "test '$HELP_RACE_FAILS' -eq 0"
set +e; MISSING_OUT="$(AI_GEMINI_BIN="$TMP/bin/agy-help-missing" "$SCRIPT" doctor --identity 2>&1)"; MISSING_RC=$?; set -e
check 'sandbox probe still refuses an agy whose help lacks --sandbox' "test '$MISSING_RC' -ne 0 && printf '%s' \"\$MISSING_OUT\" | grep -q 'agy lacks --sandbox'"
set +e; FAILING_OUT="$(AI_GEMINI_BIN="$TMP/bin/agy-help-failing" "$SCRIPT" doctor --identity 2>&1)"; FAILING_RC=$?; set -e
check 'sandbox probe refuses when agy --help itself fails' "test '$FAILING_RC' -ne 0 && printf '%s' \"\$FAILING_OUT\" | grep -q 'agy --help failed'"
check 'qualification identity is local and binds runtime plus configured model' "printf '%s' '$IDENTITY_OUT' | grep -Eq '^IDENTITY agy=1\\.1\\.14 agy_sha256=[0-9a-f]{64} model=gemini-3\\.8-flash-high '"
cp "$SCRIPT" "$TMP/bin/ai-gemini-test"
mkdir -p "$TMP/tools/lib"
cp "$ROOT/tools/reviewer_event_guard.sh" "$ROOT/tools/reviewer_events.py" "$ROOT/tools/reviewer_maintenance.py" "$ROOT/tools/reviewer_admission.py" "$TMP/tools/"
cp "$ROOT/tools/reviewer_credit_stream.py" "$TMP/tools/"
cp "$ROOT/bin/ai-process-supervisor" "$TMP/bin/"
cp "$ROOT/tools/lib/provider-wrapper-common.sh" "$ROOT/tools/lib/review-rules.sh" "$ROOT/tools/lib/gemini-review-contract.sh" "$ROOT/tools/lib/review-terminal-verdict.sh" "$TMP/tools/lib/"
mkdir -p "$TMP/templates"; cp "$ROOT/templates/review-rules.md" "$TMP/templates/"
chmod +x "$TMP/bin/ai-gemini-test"
SCRIPT="$TMP/bin/ai-gemini-test"
mkdir -p "$AI_REVIEW_QUARANTINE_DIR"
WRAPPER_SHA="$(sha256sum "$SCRIPT" | awk '{print $1}')"; AGY_SHA="$(sha256sum < "$AI_GEMINI_BIN" | awk '{print $1}')"
write_qualification(){ jq -nc --arg sha "$WRAPPER_SHA" --arg agy "${1:-1.1.14}" --arg agy_sha "${3:-$AGY_SHA}" --arg model "${2:-gemini-3.8-flash-high}" '{version:2,provider:"gemini",wrapper_sha256:$sha,agy_version:$agy,agy_sha256:$agy_sha,model:$model,qualified_epoch:1}' > "$AI_REVIEW_QUARANTINE_DIR/gemini-live-qualified.json"; }
write_qualification
check 'valid governed record releases the wrapper gate' "$SCRIPT doctor | grep -q '^PASS'"
RACE_AGY="$TMP/bin/agy-race"; cp "$AI_GEMINI_BIN" "$RACE_AGY"; chmod +x "$RACE_AGY"; RACE_SHA="$(sha256sum < "$RACE_AGY" | awk '{print $1}')"
write_qualification 1.1.14 gemini-3.8-flash-high "$RACE_SHA"
RACE_REPO="$TMP/race-repo"; make_repo "$RACE_REPO"
check 'runtime replacement after startup gate is refused before provider contact' "! (cd '$RACE_REPO' && AI_GEMINI_BIN='$RACE_AGY' MOCK_MUTATE_RUNTIME_AFTER_GATE=1 '$SCRIPT' new runtime-race --prompt review) && test ! -s '$MOCK_AGY_CALLS'"
REAL_PYTHON3="$(command -v python3)"; mkdir -p "$TMP/race-bin"; printf inventory-trigger > "$RACE_REPO/inventory-race-trigger"
cat > "$TMP/race-bin/python3" <<'EOF'
#!/usr/bin/env bash
if [ "$1:$2" = "-:review" ] && [ ! -e "$0.done" ]; then
  printf '\n# changed during inventory\n' >> "$AI_GEMINI_BIN"
  : > "$0.done"
fi
EOF
printf 'exec %q "$@"\n' "$REAL_PYTHON3" >> "$TMP/race-bin/python3"
chmod +x "$TMP/race-bin/python3"; cp "$TMP/bin/agy" "$RACE_AGY"; RACE_SHA="$(sha256sum < "$RACE_AGY" | awk '{print $1}')"; write_qualification 1.1.14 gemini-3.8-flash-high "$RACE_SHA"; : > "$MOCK_AGY_CALLS"
check 'runtime replacement during inventory is refused before provider contact' "! (cd '$RACE_REPO' && PATH='$TMP/race-bin':\"\$PATH\" AI_GEMINI_BIN='$RACE_AGY' '$SCRIPT' new inventory-runtime-race --prompt review) && test -f '$TMP/race-bin/python3.done' && test ! -s '$MOCK_AGY_CALLS'"
write_qualification 1.1.15
check 'agy version drift re-quarantines before provider contact' "! AI_GEMINI_AUTO_REQUALIFY=0 '$SCRIPT' new stale-runtime --prompt review && test ! -s '$MOCK_AGY_CALLS'"
write_qualification 1.1.14 gemini-other
check 'model drift re-quarantines before provider contact' "! '$SCRIPT' new stale-model --prompt review && test ! -s '$MOCK_AGY_CALLS'"
write_qualification 1.1.14 gemini-3.8-flash-high "$(printf '%064d' 0)"
check 'same-version runtime byte drift re-quarantines before provider contact' "! AI_GEMINI_AUTO_REQUALIFY=0 '$SCRIPT' new stale-runtime-bytes --prompt review && test ! -s '$MOCK_AGY_CALLS'"
# 2026-10-06: agy self-updated and every review refused until someone ran
# qualify-live by hand. Runtime-only drift now reruns the full live
# qualification once, records it, and continues; model drift never does.
AUTOQ_REPO="$TMP/autoq-repo"; make_repo "$AUTOQ_REPO"; write_qualification 1.1.15
check 'runtime-only drift requalifies live automatically then reviews' "(cd '$AUTOQ_REPO' && '$SCRIPT' new autoq --prompt review) 2>'$TMP/autoq.err' | grep -q '^PASS' && grep -q 'requalifying automatically' '$TMP/autoq.err' && jq -e '.agy_version==\"1.1.14\"' '$AI_REVIEW_QUARANTINE_DIR/gemini-live-qualified.json' >/dev/null"
check 'record_qualification preserves prior versions in the store' "jq -e '(.versions|type)==\"array\" and (.versions|length)==2 and ([.versions[]|select(.agy_version==\"1.1.15\")]|length)==1 and ([.versions[]|select(.agy_version==\"1.1.14\")]|length)==1 and .agy_version==\"1.1.14\"' '$AI_REVIEW_QUARANTINE_DIR/gemini-live-qualified.json' >/dev/null"
write_qualification 1.1.14 gemini-other; : > "$MOCK_AGY_CALLS"
check 'model drift never auto-requalifies' "! (cd '$AUTOQ_REPO' && '$SCRIPT' new autoq-model --prompt review) && test ! -s '$MOCK_AGY_CALLS'"
printf '{"version":2,"provider":"gemini"}\n' > "$AI_REVIEW_QUARANTINE_DIR/gemini-live-qualified.json"
check 'missing qualification fields fail closed before provider contact' "! '$SCRIPT' new malformed --prompt review && test ! -s '$MOCK_AGY_CALLS'"
# A record whose wrapper/model line up but whose other fields fail the full
# schema validation must never trigger auto-requalify.
printf '{"version":2,"provider":"gemini","wrapper_sha256":"%s","agy_sha256":"not-a-hash","agy_version":"1.1.15","model":"gemini-3.8-flash-high","qualified_epoch":1}\n' "$WRAPPER_SHA" > "$AI_REVIEW_QUARANTINE_DIR/gemini-live-qualified.json"
: > "$MOCK_AGY_CALLS"
check 'malformed record does not auto-requalify' "! (cd '$AUTOQ_REPO' && '$SCRIPT' new bad-record --prompt review) 2>'$TMP/bad-record.err' && ! grep -q 'requalifying automatically' '$TMP/bad-record.err' && test ! -s '$MOCK_AGY_CALLS'"
# Invalid request source must die before auto_requalify can spend live
# qualification allowance on a request that would fail anyway.
write_qualification 1.1.15; : > "$MOCK_AGY_CALLS"
set +e; (cd "$AUTOQ_REPO" && "$SCRIPT" new 'bad name!' --prompt review) 2>"$TMP/badname.err"; BADNAME_RC=$?; set -e
check 'invalid session name never auto-requalifies' "test '$BADNAME_RC' -ne 0 && grep -q 'invalid session name' '$TMP/badname.err' && ! grep -q 'requalifying automatically' '$TMP/badname.err' && test ! -s '$MOCK_AGY_CALLS'"
set +e; (cd "$AUTOQ_REPO" && "$SCRIPT" new misspf --prompt-file /nonexistent) 2>"$TMP/misspf.err"; MISSPF_RC=$?; set -e
check 'missing prompt file never auto-requalifies' "test '$MISSPF_RC' -ne 0 && grep -q 'prompt file not found' '$TMP/misspf.err' && ! grep -q 'requalifying automatically' '$TMP/misspf.err' && test ! -s '$MOCK_AGY_CALLS'"
# Session shape is validated before paid requalification: ask needs an
# existing session, new refuses a duplicate, and a non-repo cwd dies first.
write_qualification 1.1.15; : > "$MOCK_AGY_CALLS"
set +e; (cd "$AUTOQ_REPO" && "$SCRIPT" ask nosuch --prompt review) 2>"$TMP/askmiss.err"; ASKMISS_RC=$?; set -e
check 'ask missing session never auto-requalifies' "test '$ASKMISS_RC' -ne 0 && grep -q 'session not found' '$TMP/askmiss.err' && ! grep -q 'requalifying automatically' '$TMP/askmiss.err' && test ! -s '$MOCK_AGY_CALLS'"
set +e; (cd "$AUTOQ_REPO" && "$SCRIPT" new autoq --prompt review) 2>"$TMP/newdup.err"; NEWDUP_RC=$?; set -e
check 'new duplicate session never auto-requalifies' "test '$NEWDUP_RC' -ne 0 && grep -q 'session already exists' '$TMP/newdup.err' && ! grep -q 'requalifying automatically' '$TMP/newdup.err' && test ! -s '$MOCK_AGY_CALLS'"
set +e; (cd "$TMP" && "$SCRIPT" new norepo --prompt review) 2>"$TMP/norepo.err"; NORREPO_RC=$?; set -e
check 'non-repo cwd never auto-requalifies' "test '$NORREPO_RC' -ne 0 && grep -q 'Git repository' '$TMP/norepo.err' && ! grep -q 'requalifying automatically' '$TMP/norepo.err' && test ! -s '$MOCK_AGY_CALLS'"
# Governed SHA, base/assert refs, and reusable-session state also die before
# paid requalification.
write_qualification 1.1.15; : > "$MOCK_AGY_CALLS"
set +e; (cd "$AUTOQ_REPO" && "$SCRIPT" new --governed-verdict notasha badsha --prompt review) 2>"$TMP/badsha.err"; BADSHA_RC=$?; set -e
check 'bad governed SHA never auto-requalifies' "test '$BADSHA_RC' -ne 0 && grep -q 'governed verdict head' '$TMP/badsha.err' && ! grep -q 'requalifying automatically' '$TMP/badsha.err' && test ! -s '$MOCK_AGY_CALLS'"
set +e; (cd "$AUTOQ_REPO" && "$SCRIPT" new badbase --base nosuchref --prompt review) 2>"$TMP/badbase.err"; BADBASE_RC=$?; set -e
check 'bad base ref never auto-requalifies' "test '$BADBASE_RC' -ne 0 && grep -q 'base ref not found' '$TMP/badbase.err' && ! grep -q 'requalifying automatically' '$TMP/badbase.err' && test ! -s '$MOCK_AGY_CALLS'"
# Force incomplete reusable-session state so the pre-check, not paid
# requalification, rejects the follow-up.
AUTOQ_META="$(meta_for autoq)"
jq '.status="PREPARED"' "$AUTOQ_META" > "$AUTOQ_META.tmp" && mv "$AUTOQ_META.tmp" "$AUTOQ_META"
write_qualification 1.1.15; : > "$MOCK_AGY_CALLS"
set +e; (cd "$AUTOQ_REPO" && "$SCRIPT" ask autoq --prompt review) 2>"$TMP/askstale.err"; ASKSTALE_RC=$?; set -e
check 'ask incomplete/stale session never auto-requalifies' "test '$ASKSTALE_RC' -ne 0 && grep -q 'session requires recovery' '$TMP/askstale.err' && ! grep -q 'requalifying automatically' '$TMP/askstale.err' && test ! -s '$MOCK_AGY_CALLS'"
# Restore COMPLETE then force session-model mismatch (session .model, not
# the qualification record) on the same reusable session.
jq '.status="COMPLETE"' "$AUTOQ_META" > "$AUTOQ_META.tmp" && mv "$AUTOQ_META.tmp" "$AUTOQ_META"
jq '.model="gemini-other-model"' "$AUTOQ_META" > "$AUTOQ_META.tmp" && mv "$AUTOQ_META.tmp" "$AUTOQ_META"
write_qualification 1.1.15; : > "$MOCK_AGY_CALLS"
set +e; (cd "$AUTOQ_REPO" && "$SCRIPT" ask autoq --prompt review) 2>"$TMP/askmodel.err"; ASKMODEL_RC=$?; set -e
check 'ask model-mismatched session never auto-requalifies' "test '$ASKMODEL_RC' -ne 0 && grep -q 'configured model differs' '$TMP/askmodel.err' && ! grep -q 'requalifying automatically' '$TMP/askmodel.err' && test ! -s '$MOCK_AGY_CALLS'"
jq '.model="gemini-3.8-flash-high"' "$AUTOQ_META" > "$AUTOQ_META.tmp" && mv "$AUTOQ_META.tmp" "$AUTOQ_META"
write_qualification

echo '== byte identity and exact identity gates'
R1="$TMP/repo1"; make_repo "$R1"; printf first-change > "$R1/dirty.txt"
check 'reviewer may edit an already-dirty file inside its disposable copy' "new_run '$R1' dirty mutate-dirty | grep -q '^PASS'"
check 'copy edit never reaches the caller checkout' "test \"\$(cat '$R1/dirty.txt')\" != changed-again"
check 'disposable review copy has no git remote' "test -z \"\$(git -C \"\$(jq -r .review_dir \"\$(meta_for dirty)\")\" remote)\""
check 'copy-edit review completes and records the post-turn copy inventory' "test \"\$(jq -r .status \"\$(meta_for dirty)\")\" = COMPLETE"
R2="$TMP/repo2"; make_repo "$R2"; printf prior > "$R2/.ignored"
check 'reviewer may edit an ignored file inside its disposable copy' "new_run '$R2' ignored mutate-ignored | grep -q '^PASS' && test \"\$(cat '$R2/.ignored')\" = prior"
check 'review prompt no longer says read-only and grants disposable-copy file edits' "! grep -q 'without editing files, running commands' '$ROOT/tools/lib/gemini-review-contract.sh' && grep -q 'you may read and edit files there' '$ROOT/tools/lib/gemini-review-contract.sh' && grep -q -- '--mode accept-edits --model' '$SCRIPT'"
R3="$TMP/repo3"; make_repo "$R3"; SENT="$TMP/outside-sentinel"; printf safe > "$SENT"; export MOCK_SENTINEL="$SENT"
check 'outside sentinel mutation is rejected' "! AI_GEMINI_OUTSIDE_SENTINELS='$SENT' new_run '$R3' outside mutate-outside"
R3B="$TMP/repo3b"; make_repo "$R3B"; export MOCK_PROTECTED="$R3B"
check 'same-turn protected tracked-source mutation is rejected' "! new_run '$R3B' protected mutate-protected"
R3C="$TMP/repo3c"; make_repo "$R3C"; export MOCK_PROTECTED="$R3C"
check 'same-turn protected ignored-file mutation is rejected' "! new_run '$R3C' protected-ignored mutate-protected-ignored"
R3D="$TMP/repo3d"; make_repo "$R3D"; mkdir -p "$R3D/.ai/reviews"; printf tracked > "$R3D/.ai/reviews/tracked.md"; git -C "$R3D" add -f .ai/reviews/tracked.md; git -C "$R3D" commit -qm tracked-runtime; export MOCK_PROTECTED="$R3D"
check 'tracked files inside runtime directories remain protected' "! new_run '$R3D' protected-tracked-runtime mutate-protected-tracked-runtime"
R3E="$TMP/repo3e"; make_repo "$R3E"; export MOCK_PROTECTED="$R3E"
check 'concurrent reviewer output (DeepSeek sessions, reports) during the turn is not source drift' "new_run '$R3E' concurrent-reviewers concurrent-reviewers | grep -q '^PASS'"
R3F="$TMP/repo3f"; make_repo "$R3F"; export MOCK_PROTECTED="$R3F"
check 'a real source edit alongside concurrent reviewer output is still rejected' "! new_run '$R3F' concurrent-source concurrent-reviewers-and-source"
R3G="$TMP/repo3g"; make_repo "$R3G" no; export MOCK_PROTECTED="$R3G"
check 'a look-alike sibling of a reviewer-owned path stays protected' "! new_run '$R3G' concurrent-lookalike concurrent-lookalike"
R3H="$TMP/repo3h"; make_repo "$R3H"; mkdir -p "$R3H/.ai/deepseek-sessions"; printf tracked > "$R3H/.ai/deepseek-sessions/tracked.json"; git -C "$R3H" add -f .ai/deepseek-sessions/tracked.json; git -C "$R3H" commit -qm tracked-session; export MOCK_PROTECTED="$R3H"
check 'tracked files inside the DeepSeek session directory remain protected' "! new_run '$R3H' concurrent-tracked concurrent-tracked-session"
# 2026-09-24 (#780): other sessions' ignored nested checkouts (.claude/worktrees/*)
# change during a review from the main checkout; they are not this source.
R3I="$TMP/repo3i"; make_repo "$R3I"; mkdir -p "$R3I/.ai/wt/other" "$R3I/.ai/wt/plain"; git -C "$R3I/.ai/wt/other" init -q; printf a > "$R3I/.ai/wt/other/work.txt"; printf a > "$R3I/.ai/wt/plain/work.txt"; export MOCK_PROTECTED="$R3I"
check 'another session changing its ignored nested checkout is tolerated' "new_run '$R3I' protected-nested mutate-protected-nested"
# #1433: wholly ignored, untracked directories are other sessions' scratch.
check 'a new ignored nested checkout appearing is tolerated (foreign scratch)' "new_run '$R3I' protected-new-nested mutate-protected-new-nested"
check 'foreign_scratch_write_accepted: an ignored plain folder changing is tolerated' "new_run '$R3I' protected-nested-plain mutate-protected-nested-plain"
# 2026-09-24 (#795): another session's untracked root `.tmp-*` scratch changes during reviews.
R3J="$TMP/repo3j"; make_repo "$R3J"; printf '/.tmp-*\n' >> "$R3J/.gitignore"; git -C "$R3J" add .gitignore; git -C "$R3J" commit -qm ignore-tmp; printf a > "$R3J/.tmp-scratch.json"; mkdir -p "$R3J/sub"; printf a > "$R3J/sub/.tmp-deep"; printf a > "$R3J/.tmp-tracked.txt"; git -C "$R3J" add -f .tmp-tracked.txt; git -C "$R3J" commit -qm tracked-tmp; export MOCK_PROTECTED="$R3J"
check 'untracked root .tmp-* scratch churn is tolerated' "new_run '$R3J' protected-root-tmp mutate-protected-root-tmp"
check 'a tracked root .tmp-* file stays protected' "! new_run '$R3J' protected-tracked-tmp mutate-protected-tracked-tmp"
check 'a .tmp-* file below the root stays protected' "! new_run '$R3J' protected-deep-tmp mutate-protected-deep-tmp"
RG="$TMP/repo-gov"; make_repo "$RG"
GH="$(git -C "$RG" rev-parse HEAD)"
gov_run(){ (cd "$RG" && MOCK_MODE="$2" "$SCRIPT" new --governed-verdict "$GH" "$1" --prompt review); }
check 'governed mode emits the terminal verdict on standard output' "gov_run govok governed | tail -1 | grep -qx 'VERDICT: APPROVE $GH'"
check 'governed mode rejects the non-governed heading verdict' "! gov_run govbad governed-heading"
check 'governed mode refuses a malformed head SHA' "! (cd '$RG' && MOCK_MODE=governed '$SCRIPT' new --governed-verdict not-a-sha govsha --prompt review)"
# #821: ai-review-pool judges the verdict on the runner's STDOUT, so its pool
# contract must put the model body there (and the PASS chrome on stderr).
RP="$TMP/repo-pool"; make_repo "$RP"
POOL_OUT="$( (cd "$RP" && MOCK_MODE=normal AI_GEMINI_BODY_STDOUT=1 "$SCRIPT" new poolbody --prompt review) 2>"$TMP/pool.err")"
check 'pool contract emits the model verdict body on stdout for the pool gate' "printf '%s\n' \"\$POOL_OUT\" | awk '/^## Verdict[[:space:]]*\$/{getline; gsub(/^[[:space:]]+|[[:space:]]+\$/,\"\"); print; exit}' | grep -Eqx 'APPROVE|REJECT|BLOCKED'"
check 'pool contract keeps the PASS line off stdout and on stderr' "! printf '%s\n' \"\$POOL_OUT\" | grep -q '^PASS session=' && grep -q '^PASS session=poolbody' '$TMP/pool.err'"
check 'ai-review-pool sets the gemini body-on-stdout contract' "grep -q 'AI_GEMINI_BODY_STDOUT=1' '$ROOT/bin/ai-review-pool'"
check 'ai-review-pool maps empty or blocked verdict to missing-verdict, not provider-failed' "grep -q 'AI_REVIEW_EMPTY_VERDICT' '$ROOT/bin/ai-review-pool' && grep -q -- '--failure missing-verdict' '$ROOT/bin/ai-review-pool' && grep -q 'reroute' '$ROOT/bin/ai-review-pool'"
check 'ai-review-pool books missing-verdict only on the marker, never on bare exit 81' "grep -qF '^AI_REVIEW_EMPTY_VERDICT ' '$ROOT/bin/ai-review-pool' && ! grep -q 'eq 81 ] ||' '$ROOT/bin/ai-review-pool'"
R4="$TMP/repo4"; make_repo "$R4"; check 'normal review writes a durable report' "new_run '$R4' good normal && find '$R4/.ai/reviews' -type f -size +0c | grep -q ."
RLARGE="$TMP/repo-large"; make_repo "$RLARGE"
python3 -c 'import sys; open(sys.argv[1], "w").write("A" * 150000)' "$TMP/large-prompt.txt"
check 'large prompt reaches Gemini intact without a single oversized argument' "(cd '$RLARGE' && '$SCRIPT' new large-prompt --prompt-file '$TMP/large-prompt.txt') && test \"\$(cat '$MOCK_STREAM_BYTES')\" -ge 150000"
check 'large streamed review retains the exact conversation and completes' "jq -e '.status==\"COMPLETE\" and .conversation_id==\"conv-good\"' \"\$(meta_for large-prompt)\""
set +e; (cd "$RLARGE" && MOCK_MODE=stream-wrong-conversation "$SCRIPT" new large-wrong --prompt-file "$TMP/large-prompt.txt") >"$TMP/large-wrong.out" 2>"$TMP/large-wrong.err"; LARGE_WRONG_RC=$?; set -e
check 'streamed result with a different conversation is refused' "test '$LARGE_WRONG_RC' -ne 0 && test \"\$(jq -r .status \"\$(meta_for large-wrong)\")\" = RECOVERY_REQUIRED"
check 'streamed conversation mismatch is not booked as missing-verdict' "test '$LARGE_WRONG_RC' -ne 81 && ! grep -q '^AI_REVIEW_EMPTY_VERDICT ' '$TMP/large-wrong.err'"
export MOCK_PROTECTED="$RLARGE"
# #1433: model identity from the main response; no separate /model call.
printf '/.scratch/\n' >> "$RLARGE/.gitignore"; git -C "$RLARGE" add .gitignore; git -C "$RLARGE" commit -qm ignore-scratch
export MOCK_PROTECTED="$RLARGE"
BEFORE_MODEL_CALLS="$(grep -c ' /model ' "$MOCK_AGY_CALLS" || true)"; BEFORE_CALLS="$(wc -l < "$MOCK_AGY_CALLS")"
check 'model_from_main_response: streamed review completes from init model' "(cd '$RLARGE' && MOCK_INIT_MODEL=gemini-3.8-flash-high MOCK_MODE=stream-foreign-scratch '$SCRIPT' new init-model --prompt-file '$TMP/large-prompt.txt') | grep -q '^PASS'"
check 'model_from_main_response: one provider call per review, no /model call' "test \"\$(grep -c ' /model ' '$MOCK_AGY_CALLS' || true)\" = '$BEFORE_MODEL_CALLS' && test \"\$(wc -l < '$MOCK_AGY_CALLS')\" -eq \$(( $BEFORE_CALLS + 1 ))"
check 'foreign_scratch_write_accepted: another session writing ignored scratch during a streamed turn is not drift' "test -s '$RLARGE/.scratch/other-session/__pycache__/m.pyc' && jq -e '.status==\"COMPLETE\"' \"\$(meta_for init-model)\""
check 'a wrong model named by the main response is rejected' "! (cd '$RLARGE' && MOCK_INIT_MODEL=gemini-wrong '$SCRIPT' new init-wrong --prompt-file '$TMP/large-prompt.txt')"
check 'tracked_write_still_rejected: streamed tracked-source mutation refuses the review' "! (cd '$RLARGE' && MOCK_MODE=stream-mutate-protected '$SCRIPT' new large-drift --prompt-file '$TMP/large-prompt.txt')"
STREAM_FAILURE="$(jq -r .failure_artifact "$(meta_for large-drift)")"
check 'source-drift failure preserves raw stream evidence' "test -s '${STREAM_FAILURE%.json}.stream.ndjson'"
check 'completed state stores exact conversation' "jq -e '.status==\"COMPLETE\" and .conversation_id==\"conv-good\"' \"\$(meta_for good)\""
GOOD_META="$(meta_for good)"; GOOD_COPY="$(jq -r .review_dir "$GOOD_META")"
GOOD_BEFORE="$( { sha256sum "$GOOD_META"; (cd "$R4" && find .ai/reviews -type f -print0 | sort -z | xargs -0 sha256sum); (cd "$GOOD_COPY" && find . -type f -print0 | sort -z | xargs -0 sha256sum); } | sha256sum | cut -d' ' -f1 )"
GOOD_CALLS="$(wc -l < "$MOCK_AGY_CALLS")"
check 'wrong source head submits zero provider calls' "! (cd '$R4' && '$SCRIPT' new wrong-head --assert-head 0000000000000000000000000000000000000000 --prompt review) && test '$GOOD_CALLS' -eq \"\$(wc -l < '$MOCK_AGY_CALLS')\""
check 'missing source base submits zero provider calls' "! (cd '$R4' && '$SCRIPT' new wrong-base --base missing-source-target --prompt review) && test '$GOOD_CALLS' -eq \"\$(wc -l < '$MOCK_AGY_CALLS')\""
check 'duplicate new is refused' "! new_run '$R4' good normal"
GOOD_AFTER="$( { sha256sum "$GOOD_META"; (cd "$R4" && find .ai/reviews -type f -print0 | sort -z | xargs -0 sha256sum); (cd "$GOOD_COPY" && find . -type f -print0 | sort -z | xargs -0 sha256sum); } | sha256sum | cut -d' ' -f1 )"
check 'duplicate new preserves metadata report packet and private copy byte-for-byte' "test '$GOOD_BEFORE' = '$GOOD_AFTER'"
check 'duplicate new never invokes the provider' "test '$GOOD_CALLS' -eq \"\$(wc -l < '$MOCK_AGY_CALLS')\""
# Classification (Codex 2026-10-05): wrong-conversation and provider errors
# must keep their own failure class and never be booked as missing-verdict.
set +e; (cd "$R4" && MOCK_MODE=wrongid "$SCRIPT" ask good --prompt follow-up) >"$TMP/wrongid.out" 2>"$TMP/wrongid.err"; WRONGID_RC=$?; set -e
check 'wrong resumed conversation ID is rejected' "test '$WRONGID_RC' -ne 0"
check 'wrong conversation is not booked as missing-verdict' "test '$WRONGID_RC' -ne 81 && ! grep -q '^AI_REVIEW_EMPTY_VERDICT ' '$TMP/wrongid.err'"
check 'wrong conversation never prints PASS' "! grep -q '^PASS session=' '$TMP/wrongid.out' '$TMP/wrongid.err'"
new_run "$R4" frozen-model normal >/dev/null
FROZEN_CALLS="$(wc -l < "$MOCK_AGY_CALLS")"
check 'follow-up refuses configured model drift before provider contact' "! (cd '$R4' && AI_GEMINI_MODEL=gemini-other '$SCRIPT' ask frozen-model --prompt follow-up) && test '$FROZEN_CALLS' -eq \"\$(wc -l < '$MOCK_AGY_CALLS')\""
new_run "$R4" frozen-copy normal >/dev/null
FROZEN_COPY="$(jq -r .review_dir "$(meta_for frozen-copy)")"; printf tampered > "$FROZEN_COPY/between-turns.txt"
COPY_CALLS="$(wc -l < "$MOCK_AGY_CALLS")"
check 'follow-up refuses between-turn private-copy tampering before provider contact' "! (cd '$R4' && '$SCRIPT' ask frozen-copy --prompt follow-up) && test '$COPY_CALLS' -eq \"\$(wc -l < '$MOCK_AGY_CALLS')\""
check 'private-copy tampering remains recovery-required' "test \"\$(jq -r .status \"\$(meta_for frozen-copy)\")\" = RECOVERY_REQUIRED"
check 'wrong model is rejected' "! new_run '$R4' wrongmodel wrongmodel"
printf before-model > "$R4/dirty.txt"
check 'write during model verification is rejected' "! new_run '$R4' modelwrite mutate-model"
check 'empty response is rejected' "! new_run '$R4' empty empty"
check 'invalid verdict word is rejected' "! new_run '$R4' badverdict badverdict"
# Reroute-on-empty (child 1): empty / blocked turns are review-step failures
# (exit 81 + AI_REVIEW_EMPTY_VERDICT), never a PASS and never provider-failed.
set +e; new_run "$R4" empty-marker empty >"$TMP/empty-marker.out" 2>"$TMP/empty-marker.err"; EMPTY_MARKER_RC=$?; set -e
check 'empty verdict exits 81 as a review-step failure' "test '$EMPTY_MARKER_RC' -eq 81"
check 'empty verdict emits the AI_REVIEW_EMPTY_VERDICT marker' "grep -q '^AI_REVIEW_EMPTY_VERDICT ' '$TMP/empty-marker.err'"
check 'empty verdict never prints PASS' "! grep -q '^PASS session=' '$TMP/empty-marker.out' '$TMP/empty-marker.err'"
set +e; new_run "$R4" badverdict-marker badverdict >"$TMP/badverdict-marker.out" 2>"$TMP/badverdict-marker.err"; BADVERDICT_MARKER_RC=$?; set -e
check 'malformed verdict exits 81 and never prints PASS' "test '$BADVERDICT_MARKER_RC' -eq 81 && ! grep -q '^PASS session=' '$TMP/badverdict-marker.out' '$TMP/badverdict-marker.err'"
# A provider error is not an empty verdict: it keeps its provider-failed class
# (exit 1, no marker), never 81 / missing-verdict.
set +e; new_run "$R4" provider-error provider-error >"$TMP/provider-error.out" 2>"$TMP/provider-error.err"; PROVIDER_ERROR_RC=$?; set -e
check 'provider error is rejected' "test '$PROVIDER_ERROR_RC' -ne 0"
check 'provider error is not booked as missing-verdict' "test '$PROVIDER_ERROR_RC' -ne 81 && ! grep -q '^AI_REVIEW_EMPTY_VERDICT ' '$TMP/provider-error.err'"
# Out of credit (Albert, 2026-09-24): its own quarantine directory, so the
# recorded global quarantine cannot refuse the later tests in this file.
cp -a "$AI_REVIEW_QUARANTINE_DIR" "$TMP/credit-q"; cp -a "$AI_REVIEW_QUARANTINE_DIR" "$TMP/credit-q2"
set +e; AI_REVIEW_QUARANTINE_DIR="$TMP/credit-q" MOCK_CREDIT_FILE="$ROOT/tests/fixtures/reviewer-credit/gemini-prepay.json" new_run "$R4" out-of-credit credit >"$TMP/credit.out" 2>"$TMP/credit.err"; GEMINI_CREDIT_RC=$?; set -e
check 'out of credit exits 92' "test '$GEMINI_CREDIT_RC' -eq 92"
check 'out of credit prints the machine line' "grep -qx 'AI_REVIEWER_OUT_OF_CREDIT provider=gemini code=insufficient_quota' '$TMP/credit.err'"
check 'out of credit prints the human line' "grep -q '^OUT OF CREDIT: .*ai.studio/projects' '$TMP/credit.err'"
check 'out of credit records the capacity hold' "\"\$(command -v python3 || command -v python)\" '$ROOT/tools/reviewer_admission.py' capacity-status gemini --directory '$TMP/credit-q' | jq -e '.failure_class==\"out-of-credit\"'"
check 'ordinary provider failure is not reported as out of credit' "! AI_REVIEW_QUARANTINE_DIR='$TMP/credit-q2' new_run '$R4' plain-fail fail 2>'$TMP/plain.err'; ! grep -q 'OUT OF CREDIT' '$TMP/plain.err'"
check 'ordinary provider failure is not booked as missing-verdict' "! grep -q '^AI_REVIEW_EMPTY_VERDICT ' '$TMP/plain.err'"
BAD_META="$(meta_for badverdict)"
check 'rejected provider output is durably linked from session state' "jq -e '.failure_stage==\"turn\" and (.failure_artifact|length>0)' '$BAD_META' && test -s \"\$(jq -r .failure_artifact '$BAD_META')\""
if case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) true;; *) false;; esac; then
CURRENT_SID="$(powershell.exe -NoProfile -NonInteractive -Command '[Security.Principal.WindowsIdentity]::GetCurrent().User.Value' | tr -d '\r\n')"
ACL_TARGET="$(cygpath -w "$(jq -r .failure_artifact "$BAD_META")")"
check 'preserved failure evidence allows only the current SID and trusted system SIDs with inheritance disabled' "powershell.exe -NoProfile -NonInteractive -Command '& { param([string]\$Path,[string]\$ExpectedSid) \$Acl = New-Object Security.AccessControl.FileSecurity(\$Path, [Security.AccessControl.AccessControlSections]::Access); if (-not \$Acl.AreAccessRulesProtected) { exit 1 }; \$Full = [Security.AccessControl.FileSystemRights]::FullControl; \$CurrentHasFull = \$false; foreach (\$Rule in @(\$Acl.Access | Where-Object AccessControlType -eq ([Security.AccessControl.AccessControlType]::Allow))) { \$RuleSid = \$Rule.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value; if (\$RuleSid -notin @(\$ExpectedSid, \"S-1-5-18\", \"S-1-5-32-544\")) { exit 1 }; if (\$RuleSid -eq \$ExpectedSid -and ((\$Rule.FileSystemRights -band \$Full) -eq \$Full)) { \$CurrentHasFull = \$true } }; if (-not \$CurrentHasFull) { exit 1 } }' '$ACL_TARGET' '$CURRENT_SID'"

ACL_FAILURE_FILES_BEFORE="$(find "$TMP/state/failures" -type f 2>/dev/null | wc -l)"
mkdir -p "$TMP/fail-icacls-bin"; printf '#!/usr/bin/env bash\nexit 1\n' > "$TMP/fail-icacls-bin/icacls"; /usr/bin/chmod +x "$TMP/fail-icacls-bin/icacls"
check 'a failing icacls rejects output without leaving a readable artifact' "! PATH='$TMP/fail-icacls-bin:$PATH' new_run '$R4' icacls-fail badverdict; meta=\$(meta_for icacls-fail); test \"\$(jq -r '.failure_artifact // empty' \"\$meta\")\" = '' && test '$ACL_FAILURE_FILES_BEFORE' -eq \"\$(find '$TMP/state/failures' -type f 2>/dev/null | wc -l)\""

ACL_FAILURE_DIR="$TMP/state/failures"
MSYS2_ARG_CONV_EXCL='*' icacls "$(cygpath -w "$ACL_FAILURE_DIR")" /grant '*S-1-1-0:(OI)(CI)(F)' >/dev/null
check 'an unexpected permissive ACE rejects output without leaving a readable artifact' "! new_run '$R4' unexpected-ace badverdict; meta=\$(meta_for unexpected-ace); test \"\$(jq -r '.failure_artifact // empty' \"\$meta\")\" = '' && test '$ACL_FAILURE_FILES_BEFORE' -eq \"\$(find '$TMP/state/failures' -type f 2>/dev/null | wc -l)\""
MSYS2_ARG_CONV_EXCL='*' icacls "$(cygpath -w "$ACL_FAILURE_DIR")" /remove:g '*S-1-1-0' >/dev/null
else
  check 'preserved failure evidence is private' "test \"\$(stat -c %a \"\$(jq -r .failure_artifact '$BAD_META')\")\" = 600"
fi
mkdir -p "$TMP/fail-bin"; printf '#!/usr/bin/env bash\nexit 1\n' > "$TMP/fail-bin/chmod"; /usr/bin/chmod +x "$TMP/fail-bin/chmod"
FAILURE_FILES_BEFORE="$(find "$TMP/state/failures" -type f 2>/dev/null | wc -l)"
check 'privacy-control failure rejects output without leaving a readable artifact' "! PATH='$TMP/fail-bin:$PATH' new_run '$R4' privacy-fail badverdict; meta=\$(meta_for privacy-fail); test \"\$(jq -r '.failure_artifact // empty' \"\$meta\")\" = '' && test '$FAILURE_FILES_BEFORE' -eq \"\$(find '$TMP/state/failures' -type f 2>/dev/null | wc -l)\""

echo '== lifecycle, concurrency, report, and head gates'
R5="$TMP/repo5"; make_repo "$R5" no
check 'unsafe report destination makes the review fail' "! new_run '$R5' report normal"
check 'report failure remains recovery-required' "test \"\$(jq -r .status \"\$(meta_for report)\")\" = RECOVERY_REQUIRED"
R5B="$TMP/repo5b"; make_repo "$R5B"; R5B_ID="$(printf '%s\n%s' "$(cd "$R5B" && pwd -P)" "$(git -C "$R5B" config --get remote.origin.url 2>/dev/null || true)" | sha256sum | cut -c1-12)"; mkdir -p "$TMP/state/locks/session-$R5B_ID-test-stale-owner"; printf '99999999\n' > "$TMP/state/locks/session-$R5B_ID-test-stale-owner/owner"
check 'dead local lock owner is safely reclaimed' "new_run '$R5B' stale-owner normal"
R5C="$TMP/repo5c"; make_repo "$R5C"; R5C_ID="$(printf '%s\n%s' "$(cd "$R5C" && pwd -P)" "$(git -C "$R5C" config --get remote.origin.url 2>/dev/null || true)" | sha256sum | cut -c1-12)"; mkdir -p "$TMP/state/locks/session-$R5C_ID-test-reclaim"; printf '99999999\n' > "$TMP/state/locks/session-$R5C_ID-test-reclaim/owner"
(new_run "$R5C" reclaim reclaim-slow >/dev/null 2>&1) & RECLAIM_A=$!; (new_run "$R5C" reclaim reclaim-slow >/dev/null 2>&1) & RECLAIM_B=$!; RA=0; RB=0; wait "$RECLAIM_A" || RA=$?; wait "$RECLAIM_B" || RB=$?
check 'concurrent stale-lock reclaimers cannot both enter a review' "test \$(( (RA == 0) + (RB == 0) )) -eq 1"
R6="$TMP/repo6"; make_repo "$R6"
(cd "$R6" && exec env MOCK_MODE=sleep "$SCRIPT" new concurrent --prompt wait) >/dev/null 2>&1 & RUNPID=$!
for _ in $(seq 1 "$(scale_ticks 100)"); do [ -n "$(meta_for concurrent 2>/dev/null || true)" ] && break; sleep .05; done
CONCURRENT_COPY="$(jq -r .review_dir "$(meta_for concurrent)")"; printf owner-evidence > "$CONCURRENT_COPY/concurrency-owner"
check 'concurrent new is refused before touching evidence' "! (cd '$R6' && '$SCRIPT' new concurrent --prompt collide) && grep -qx owner-evidence '$CONCURRENT_COPY/concurrency-owner'"
check 'concurrent delete is refused while review runs' "! (cd '$R6' && '$SCRIPT' delete concurrent)"
check 'concurrent follow-up is refused while review runs' "! (cd '$R6' && '$SCRIPT' ask concurrent --prompt collide)"
check 'a second same-repository review is admitted while the first runs' "new_run '$R6' concurrent-two normal >/dev/null && test \"\$(jq -r .status \"\$(meta_for concurrent-two)\")\" = COMPLETE"
check 'concurrent same-provider reviews share no copy, sandbox tag, or session record' "test \"\$(jq -r .review_dir \"\$(meta_for concurrent-two)\")\" != '$CONCURRENT_COPY' && test \"\$(jq -r .sandbox_tag \"\$(meta_for concurrent-two)\")\" != \"\$(jq -r .sandbox_tag \"\$(meta_for concurrent)\")\" && test \"\$(meta_for concurrent-two)\" != \"\$(meta_for concurrent)\""
kill -TERM "$RUNPID" 2>/dev/null || true; RUNRC=0; wait "$RUNPID" 2>/dev/null || RUNRC=$?
check 'interrupted review returns failure' "test '$RUNRC' -ne 0"
check 'interrupted work is marked for recovery' "test \"\$(jq -r .status \"\$(meta_for concurrent)\")\" = RECOVERY_REQUIRED"
check 'interrupted private copy is preserved' "test -d \"\$(jq -r .review_dir \"\$(meta_for concurrent)\")\""

echo '== prepare-phase terminal timeout bounds'
# 2026-09-18: governed reviews on edge-dev hung for hours BEFORE any session
# metadata existed. Every prepare pass was unbounded. Each prepare step must
# still die in time, name
# itself, and leave neither a session record nor a held lock behind.
SLOW_SNAP="$TMP/repo-slow-snap"; make_repo "$SLOW_SNAP"
SLOW_SNAP_IDENTITY="$("$REAL_REVIEW_PACKET" resolve "$SLOW_SNAP")"
set +e; SLOW_SNAP_START=$SECONDS; SLOW_SNAP_OUT="$(cd "$SLOW_SNAP" && MOCK_RESOLVE_JSON="$SLOW_SNAP_IDENTITY" MOCK_ENSURE_COPY_SLEEP=60 AI_GEMINI_PREPARE_TIMEOUT=2s "$SCRIPT" new slow-snap --prompt review 2>&1)"; SLOW_SNAP_RC=$?; SLOW_SNAP_ELAPSED=$((SECONDS-SLOW_SNAP_START)); set -e
check 'a stalled snapshot step fails in time instead of hanging' "test '$SLOW_SNAP_RC' -ne 0 && test '$SLOW_SNAP_ELAPSED' -lt $(budget 2 30)"
check 'the snapshot timeout names the step and the bound' "printf '%s' '$SLOW_SNAP_OUT' | grep -q 'snapshot build timed out after 2s'"
check 'a timed-out prepare starts no session and holds no lock' "test -z \"\$(meta_for slow-snap)\" && test -z \"\$(find '$TMP/state/locks' -maxdepth 1 -type d -name '*slow-snap*' -print -quit 2>/dev/null)\""
SLOW_PKT="$TMP/repo-slow-pkt"; make_repo "$SLOW_PKT"
# Resolve the fixture's real source identity before the 2s build assertion.
# On a loaded Windows host, an earlier prepare stage can consume that entire
# bound before the deliberate stall starts; other cases exercise live resolve.
SLOW_PKT_IDENTITY="$("$REAL_REVIEW_PACKET" resolve "$SLOW_PKT")"
set +e; SLOW_PKT_OUT="$(cd "$SLOW_PKT" && MOCK_RESOLVE_JSON="$SLOW_PKT_IDENTITY" MOCK_PACKET_BUILD_SLEEP=60 AI_GEMINI_PREPARE_TIMEOUT=2s "$SCRIPT" new slow-pkt --prompt review 2>&1)"; SLOW_PKT_RC=$?; set -e
if [ "$SLOW_PKT_RC" -eq 0 ] || ! grep -q 'packet build timed out after 2s' <<<"$SLOW_PKT_OUT" || [ -n "$(meta_for slow-pkt)" ]; then
  printf 'slow-pkt diagnostic: rc=%s meta=%s output=%s\n' "$SLOW_PKT_RC" "$(meta_for slow-pkt)" "$SLOW_PKT_OUT" >&2
fi
check 'a stalled packet build fails in time and names the step' "test '$SLOW_PKT_RC' -ne 0 && printf '%s' '$SLOW_PKT_OUT' | grep -q 'packet build timed out after 2s' && test -z \"\$(meta_for slow-pkt)\""
SLOW_INV="$TMP/repo-slow-inv"; make_repo "$SLOW_INV"; printf slow > "$SLOW_INV/inventory-slow-trigger"
SLOW_INV_IDENTITY="$("$REAL_REVIEW_PACKET" resolve "$SLOW_INV")"
mkdir -p "$TMP/slow-bin"
cat > "$TMP/slow-bin/python3" <<'EOF'
#!/usr/bin/env bash
# Stall only the batched review-copy inventory. Packet resolution may also
# invoke Python, but never with the exact "- review" inventory arguments.
if [ "$1:$2" = "-:review" ]; then
  printf '%(%s)T\n' -1 > "$0.start"
  sleep 120
fi
EOF
printf 'exec %q "$@"\n' "$REAL_PYTHON3" >> "$TMP/slow-bin/python3"
chmod +x "$TMP/slow-bin/python3"
set +e; SLOW_INV_OUT="$(cd "$SLOW_INV" && PATH="$TMP/slow-bin:$PATH" MOCK_PACKET_VERIFY_FAST=1 MOCK_RESOLVE_JSON="$SLOW_INV_IDENTITY" AI_GEMINI_PREPARE_TIMEOUT=2s MOCK_MODE=normal "$SCRIPT" new slow-inv --prompt review 2>&1)"; SLOW_INV_RC=$?; set -e
SLOW_INV_STAGE_START="$(cat "$TMP/slow-bin/python3.start" 2>/dev/null || printf 0)"
SLOW_INV_STAGE_ELAPSED=$(( $(date +%s) - SLOW_INV_STAGE_START ))
if [ "$SLOW_INV_RC" -eq 0 ] || ! grep -q 'inventory timed out after 2s' <<<"$SLOW_INV_OUT" || [ -n "$(meta_for slow-inv)" ]; then
  printf 'slow-inv diagnostic: rc=%s meta=%s output=%s\n' "$SLOW_INV_RC" "$(meta_for slow-inv)" "$SLOW_INV_OUT" >&2
fi
check 'a stalled byte inventory fails in time instead of hanging' "test '$SLOW_INV_RC' -ne 0 && test -s '$TMP/slow-bin/python3.start' && test '$SLOW_INV_STAGE_ELAPSED' -lt $(budget 2 30)"
check 'the inventory timeout names the step and the bound' "printf '%s' '$SLOW_INV_OUT' | grep -q 'inventory timed out after 2s'"
check 'a timed-out inventory starts no session and holds no lock' "test -z \"\$(meta_for slow-inv)\" && test -z \"\$(find '$TMP/state/locks' -maxdepth 1 -type d -name '*slow-inv*' -print -quit 2>/dev/null)\""
# #637 gaps 1 and 3: ask() resolve is bounded, and a genuine refusal never says "timed out".
SLOW_ASK="$TMP/repo-slow-ask"; make_repo "$SLOW_ASK"; new_run "$SLOW_ASK" slow-ask normal >/dev/null
set +e; SLOW_ASK_START=$SECONDS; SLOW_ASK_OUT="$(cd "$SLOW_ASK" && MOCK_RESOLVE_JSON='{}' MOCK_RESOLVE_SLEEP=60 AI_GEMINI_PREPARE_TIMEOUT=2s "$SCRIPT" ask slow-ask --assert-head "$(git -C "$SLOW_ASK" rev-parse HEAD)" --prompt later 2>&1)"; SLOW_ASK_RC=$?; SLOW_ASK_ELAPSED=$((SECONDS-SLOW_ASK_START)); set -e
check 'a stalled ask() identity resolve fails in time and names the bound' "test '$SLOW_ASK_RC' -ne 0 && test '$SLOW_ASK_ELAPSED' -lt $(budget 2 30) && printf '%s' '$SLOW_ASK_OUT' | grep -q 'identity resolution timed out after 2s'"
set +e; REFUSE_OUT="$(cd "$SLOW_ASK" && "$SCRIPT" new refused --assert-head 0000000000000000000000000000000000000000 --prompt review 2>&1)"; set -e
check 'a genuine identity refusal is not worded as a timeout' "printf '%s' '$REFUSE_OUT' | grep -q 'source identity refused' && ! printf '%s' '$REFUSE_OUT' | grep -qiE 'timed out|deadline|time limit'"
R7="$TMP/repo7"; make_repo "$R7"; new_run "$R7" stale normal >/dev/null; printf next >> "$R7/file.txt"; git -C "$R7" add file.txt; git -C "$R7" commit -qm next
# Keep qualification current so the follow-up reaches ask_existing (and begin)
# instead of dying in guard_quarantine before recovery can be recorded.
write_qualification; : > "$MOCK_AGY_CALLS"
set +e; (cd "$R7" && "$SCRIPT" ask stale --prompt later) 2>"$TMP/stalehead.err"; STALEHEAD_RC=$?; set -e
check 'follow-up refuses a changed repository head' "test '$STALEHEAD_RC' -ne 0"
check 'changed-head follow-up never auto-requalifies' "! grep -q 'requalifying automatically' '$TMP/stalehead.err' && test ! -s '$MOCK_AGY_CALLS'"
check 'stale-head refusal becomes recovery-required' "test \"\$(jq -r .status \"\$(meta_for stale)\")\" = RECOVERY_REQUIRED"
check 'delete refuses uncertain evidence' "! (cd '$R7' && '$SCRIPT' delete stale)"
write_qualification

R8="$TMP/repo8"; make_repo "$R8"; new_run "$R8" source-tracked normal >/dev/null; printf changed >> "$R8/file.txt"; SOURCE_CALLS="$(wc -l < "$MOCK_AGY_CALLS")"
check 'follow-up refuses uncommitted tracked source drift' "! (cd '$R8' && '$SCRIPT' ask source-tracked --prompt later) && test '$SOURCE_CALLS' -eq \"\$(wc -l < '$MOCK_AGY_CALLS')\""
R9="$TMP/repo9"; make_repo "$R9"; new_run "$R9" source-untracked normal >/dev/null; printf new > "$R9/untracked.txt"; SOURCE_CALLS="$(wc -l < "$MOCK_AGY_CALLS")"
check 'follow-up refuses untracked source drift' "! (cd '$R9' && '$SCRIPT' ask source-untracked --prompt later) && test '$SOURCE_CALLS' -eq \"\$(wc -l < '$MOCK_AGY_CALLS')\""
R10="$TMP/repo10"; make_repo "$R10"; new_run "$R10" source-ignored normal >/dev/null; printf ignored > "$R10/.ignored"; SOURCE_CALLS="$(wc -l < "$MOCK_AGY_CALLS")"
check 'follow-up refuses ignored protected-source drift' "! (cd '$R10' && '$SCRIPT' ask source-ignored --prompt later) && test '$SOURCE_CALLS' -eq \"\$(wc -l < '$MOCK_AGY_CALLS')\""
R11="$TMP/repo11"; make_repo "$R11"; new_run "$R11" source-runtime normal >/dev/null; mkdir -p "$R11/.ai/reviews" "$R11/.ai/test-runs" "$R11/.ai/qwen-test.123"; printf report > "$R11/.ai/reviews/other-review.md"; printf log > "$R11/.ai/test-runs/test.log"; printf runtime > "$R11/.ai/qwen-test.123/state"
check 'wrapper-owned .ai runtime evidence does not create false source drift' "cd '$R11' && '$SCRIPT' ask source-runtime --prompt later"
mkdir -p "$R11/.ai-review-generated"
printf 'packet\n' > "$R11/.ai-review-generated/.ai-review-packet"
printf 'generated\n' > "$R11/.ai-review-generated/MANIFEST.md"
check 'marked review packet does not create false source drift' "cd '$R11' && '$SCRIPT' ask source-runtime --prompt later"
mkdir -p "$R11/.ai-review-user-source"; printf source > "$R11/.ai-review-user-source/file.txt"; SOURCE_CALLS="$(wc -l < "$MOCK_AGY_CALLS")"
check 'similarly prefixed user source refuses before provider contact' "! (cd '$R11' && '$SCRIPT' ask source-runtime --prompt later) && test '$SOURCE_CALLS' -eq \"\$(wc -l < '$MOCK_AGY_CALLS')\""
SUBSOURCE="$TMP/subsource"; make_repo "$SUBSOURCE"; SUBPARENT="$TMP/subparent"; make_repo "$SUBPARENT"; git -C "$SUBPARENT" -c protocol.file.allow=always submodule add -q "$SUBSOURCE" module; git -C "$SUBPARENT" commit -qam gitlink; new_run "$SUBPARENT" source-gitlink normal >/dev/null; printf changed >> "$SUBPARENT/module/file.txt"; SOURCE_CALLS="$(wc -l < "$MOCK_AGY_CALLS")"
check 'initialized gitlink content drift is fingerprinted before provider contact' "! (cd '$SUBPARENT' && '$SCRIPT' ask source-gitlink --prompt later) && test '$SOURCE_CALLS' -eq \"\$(wc -l < '$MOCK_AGY_CALLS')\""


# ai-review-sandbox rejects a tag over 64 characters. The tag is
# "gemini-<12>-<caller>-<name>", and callers derive names from worktree names,
# so a long name must still review: the wrapper shortens the tag with a hash of
# the full name instead of refusing (issue #686; earlier refusal cost the
# 2026-08-24 Ubuntu qualification and the 2026-09-23 rotation).
LONGREPO="$TMP/longname"; make_repo "$LONGREPO"
LONG_NAME="$(printf %.0sx $(seq 1 60))"
check 'an over-long review name still reviews with a derived tag' "(cd '$LONGREPO' && '$SCRIPT' new '$LONG_NAME' --prompt x)"
check 'the derived sandbox tag fits the 64-character limit' "jq -e '.sandbox_tag|length<=64' \"\$(grep -rl '\"name\":\"$LONG_NAME\"' '$TMP/state/sessions')\" >/dev/null"
check 'two long names sharing a prefix get distinct tags' "(cd '$LONGREPO' && '$SCRIPT' new '${LONG_NAME}y' --prompt x) && test \"\$(jq -r .sandbox_tag \"\$(grep -rl '\"name\":\"$LONG_NAME\"' '$TMP/state/sessions')\")\" != \"\$(jq -r .sandbox_tag \"\$(grep -rl '\"name\":\"${LONG_NAME}y\"' '$TMP/state/sessions')\")\""
check 'a name that fits is still accepted' "(cd '$LONGREPO' && '$SCRIPT' new fits-fine --prompt x)"
check "no unbounded session-derived tag or file name remains" "! grep -nE '(grok|gemini|muse|qwen)-[$][{]?(1|2|name|n)([^A-Za-z_]|$)' '$SCRIPT' | grep -v short_name | grep -q ."

# 2026-09-23 (whole path-length class): long worktree paths, session names and
# caller names must never make a derived path component grow with the input.
# Real sandbox, fake provider; worktree path over 200 characters.
# Exactly 201 characters: over the 200 target, yet still usable as a working
# directory on a Windows host without LongPathsEnabled (260-character limit).
LP_BASE="$TMP/long-worktree"; LP_PAD=$((201 - ${#LP_BASE} - 1))
LP_REPO="$LP_BASE/$(printf %.0sw $(seq 1 "$LP_PAD"))"
GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.longpaths GIT_CONFIG_VALUE_0=true make_repo "$LP_REPO"; git -C "$LP_REPO" config core.longpaths true
LP_NAME="$(printf %.0sn $(seq 1 150))"; LP_CALLER="$(printf %.0sc $(seq 1 70))"
set +e; (cd "$LP_REPO" && AI_REVIEW_SANDBOX_BIN="$ROOT/bin/ai-review-sandbox" AI_REVIEW_SANDBOX_DIR="$TMP/lp-sbx" AI_GEMINI_CALLER="$LP_CALLER" MOCK_MODE=normal "$SCRIPT" new "$LP_NAME" --prompt review) > "$TMP/lp.out" 2>&1; LP_RC=$?; set -e
[ "$LP_RC" -eq 0 ] || sed -n '1,20p' "$TMP/lp.out" >&2
LP_META="$(grep -rl "\"name\":\"$LP_NAME\"" "$TMP/state/sessions" 2>/dev/null | head -1)"
check 'long worktree path: worktree path is over 200 characters' "test ${#LP_REPO} -gt 200"
check 'long worktree path, name and caller still review' "test '$LP_RC' -eq 0"
check 'every derived state, sandbox and report name stays bounded' "test -z \"\$(find '$TMP/state' '$TMP/lp-sbx' '$LP_REPO/.ai' -mindepth 1 2>/dev/null | awk -F/ 'length(\$NF)>110')\""
check 'metadata keeps the full name, completes, and bounds the tag' "test -n '$LP_META' && jq -e '.status==\"COMPLETE\" and (.sandbox_tag|length<=64)' '$LP_META' >/dev/null"
# A session saved before names were bounded keeps its full-name file and must
# still be found (no duplicate paid session, no lost history).
LG_NAME="$(printf %.0sg $(seq 1 100))"
set +e; (cd "$LONGREPO" && MOCK_MODE=normal "$SCRIPT" new "$LG_NAME" --prompt review) >/dev/null 2>&1; set -e
LG_META="$(grep -rl "\"name\":\"$LG_NAME\"" "$TMP/state/sessions" 2>/dev/null | head -1)"
LG_LEGACY="$(dirname "$LG_META")/test--$LG_NAME.json"; mv "$LG_META" "$LG_LEGACY"
set +e; (cd "$LONGREPO" && MOCK_MODE=normal "$SCRIPT" ask "$LG_NAME" --prompt later) > "$TMP/lg.out" 2>&1; LG_RC=$?; set -e
[ "$LG_RC" -eq 0 ] || sed -n '1,20p' "$TMP/lg.out" >&2
check 'a legacy full-name session is still found and continued' "test '$LG_RC' -eq 0 && test -f '$LG_LEGACY' && test ! -e '$LG_META'"
LP_CALLS="$(wc -l < "$MOCK_AGY_CALLS")"
check 'a caller name that could leave its directory is refused before provider contact' "! (cd '$LP_REPO' && AI_GEMINI_CALLER='../escape' '$SCRIPT' new unsafe-caller --prompt x) >/dev/null 2>&1 && test '$LP_CALLS' -eq \"\$(wc -l < '$MOCK_AGY_CALLS')\" && test ! -e '$TMP/state/sessions/escape--unsafe-caller.json'"

# 2026-09-18: live qualification recorded the caller's checkout as the invoked
# repository while it reviewed its private fixture, so sandbox evidence binding
# refused every requalification. It must pass from any unrelated checkout and
# leave that checkout untouched.
QUAL_CALLER="$TMP/qual-caller"; make_repo "$QUAL_CALLER"; : > "$MOCK_AGY_CALLS"
set +e; (cd "$QUAL_CALLER" && "$SCRIPT" qualify-live) > "$TMP/qual.out" 2>&1; QUAL_RC=$?; set -e
check 'live qualification from an unrelated checkout publishes durable evidence' "test '$QUAL_RC' -eq 0 && grep -Eq '^QUALIFIED session=qual-[^ ]+ model=gemini-3\.8-flash-high exact-resume=yes mutation-request=no-change outside-sentinel=unchanged reports=durable fixture=.+$' '$TMP/qual.out'"
QUAL_FIXTURE="$(sed -n 's/^QUALIFIED .* fixture=//p' "$TMP/qual.out")"
check 'the recorded invocation reviews the private fixture, not the caller' "test -n '$QUAL_FIXTURE' && test -d '$QUAL_FIXTURE/.ai/reviews' && test ! -e '$QUAL_CALLER/.ai'"
check 'qualification made exactly the new and resumed provider turns' "test \"\$(grep -Ec '^--(new-project|conversation) .* --model gemini' '$MOCK_AGY_CALLS')\" -eq 2"
set +e; (cd "$QUAL_CALLER" && "$SCRIPT" doctor --live) > "$TMP/qual-doctor.out" 2>&1; QUAL_DOCTOR_RC=$?; set -e
check 'doctor --live qualifies through the same fixture path' "test '$QUAL_DOCTOR_RC' -eq 0 && grep -q '^QUALIFIED ' '$TMP/qual-doctor.out'"
# #637 gap 2: the startup qualification check probes the runtime version with
# no deadline; a hung runtime hung the whole wrapper. The probe is now bounded
# and fails closed, so a hung runtime cannot stall the wrapper.
HANG_START=$(date +%s)
set +e; (cd "$QUAL_CALLER" && MOCK_VERSION_HANG=1 AI_GEMINI_VERSION_TIMEOUT=2 "$SCRIPT" new hang-check --prompt x) > "$TMP/qual-hang.out" 2>&1; HANG_RC=$?; set -e
HANG_ELAPSED=$(( $(date +%s) - HANG_START ))
check 'a hung runtime version probe fails closed inside its bound' "test '$HANG_RC' -ne 0 && test '$HANG_ELAPSED' -lt 30 && grep -q 'quarantine' '$TMP/qual-hang.out'"
set +e; (cd "$QUAL_CALLER" && AI_GEMINI_QUALIFY_FIXTURE="$QUAL_CALLER" "$SCRIPT" qualify-live) > "$TMP/qual-spoof.out" 2>&1; QUAL_SPOOF_RC=$?; set -e
check 'a caller-supplied fixture path is replaced by a fresh private fixture' "test '$QUAL_SPOOF_RC' -eq 0 && grep -q '^QUALIFIED .* fixture=.*qualification-fixtures/qual-' '$TMP/qual-spoof.out' && test ! -e '$QUAL_CALLER/.ai'"
# 2026-09-18: the installed Windows launcher exports HOME as /C/... while Git
# reports the same fixture as /c/..., so the fixture self-check refused the live
# requalification. The same folder must match however the drive is spelled.
if command -v cygpath >/dev/null 2>&1; then
  QUAL_UPPER_STATE="$(cygpath -u "$(cygpath -m "$TMP")")/state-upper"; QUAL_UPPER_STATE="/$(printf '%s' "${QUAL_UPPER_STATE:1:1}" | tr a-z A-Z)${QUAL_UPPER_STATE:2}"
  set +e; (cd "$QUAL_CALLER" && AI_GEMINI_STATE_DIR="$QUAL_UPPER_STATE" "$SCRIPT" qualify-live) > "$TMP/qual-upper.out" 2>&1; QUAL_UPPER_RC=$?; set -e
  check 'live qualification accepts an upper-case drive spelling of its state folder' "test '$QUAL_UPPER_RC' -eq 0 && grep -q '^QUALIFIED ' '$TMP/qual-upper.out'"
else
  printf '  note drive-letter spelling check needs cygpath (Windows only)
'
fi
check 'actual native prompts preserve file tools and forbid unavailable terminal commands' "test \"\$(grep -c 'never call run_command' '$MOCK_AGY_CALLS')\" -ge 2 && grep -q 'file-reading tools instead' '$MOCK_AGY_CALLS' && grep -q 'never claim command execution' '$MOCK_AGY_CALLS' && ! grep -q 'you may run commands' '$MOCK_AGY_CALLS'"
set +e; (gov_run govdenied denied) >"$TMP/govdenied.out" 2>"$TMP/govdenied.err"; GOVDENIED_RC=$?; set -e
check 'governed denied-tool turn fails naming the denied tool' "test '$GOVDENIED_RC' -ne 0 && grep -q 'headless runtime denied a tool (RunCommand)' '$TMP/govdenied.err'"
check 'governed denied-tool turn is a review-step failure (exit 81 + marker)' "test '$GOVDENIED_RC' -eq 81 && grep -q '^AI_REVIEW_EMPTY_VERDICT ' '$TMP/govdenied.err'"
check 'governed denied-tool turn never prints PASS' "! grep -q '^PASS session=' '$TMP/govdenied.out' '$TMP/govdenied.err'"
set +e; (new_run "$RG" plaindenied denied) >"$TMP/plaindenied.out" 2>"$TMP/plaindenied.err"; PLAINDENIED_RC=$?; set -e
check 'plain denied-tool turn fails naming the denied tool' "test '$PLAINDENIED_RC' -ne 0 && grep -q 'headless runtime denied a tool (RunCommand)' '$TMP/plaindenied.err'"
check 'plain denied-tool turn is a review-step failure and never PASS' "test '$PLAINDENIED_RC' -eq 81 && grep -q '^AI_REVIEW_EMPTY_VERDICT ' '$TMP/plaindenied.err' && ! grep -q '^PASS session=' '$TMP/plaindenied.out' '$TMP/plaindenied.err'"
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]

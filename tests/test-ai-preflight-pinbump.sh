#!/usr/bin/env bash
# Focused tests for the O(1) preflight guard rails and the pin-only
# qualification fast path (#1183 child 5, owner #650 P6/P8).
#
# WHY THIS FILE EXISTS
# The pin-only qualification lane is a FAST PATH for version-pin-bump-only
# changes (Muse 2b shape): hash the binary, run doctor, one live smoke;
# auto-quarantine on pin mismatch; auto-restore when the pin is updated in the
# same change. It is NOT the rejected hard exact-pin-everything lane (owner
# ruling 2026-09-23 on #686). These tests prove both halves: the lane is cheap
# and it can never hard-pin an auto-updating provider.
#
# They also guard the O(1) check path: no prune/reconcile/per-record sweep may
# run inline (Muse 2b CUT-4), with a spawn-count upper bound rather than a
# wall-clock assertion (plan_workflow-efficiency.md).
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/bin/ai-review-preflight"
PASS=0; FAIL=0
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-test-harness.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export AI_REVIEW_QUARANTINE_DIR="$TMP/state"
export AI_REVIEW_REGISTRY_FILE="$TMP/registry.json"
cat > "$AI_REVIEW_REGISTRY_FILE" <<'REGEOF'
{"version":1,"providers":{
 "antigravity":{"registry_state":"registered","reason":"test"},
 "claude":{"registry_state":"registered","reason":"test"},
 "codex":{"registry_state":"registered","reason":"test"},
 "deepseek":{"registry_state":"registered","reason":"test"},
 "glm":{"registry_state":"registered","reason":"test"},
 "muse":{"registry_state":"registered","reason":"test"}}}
REGEOF
REPO="$TMP/repo"; mkdir -p "$REPO"; git -C "$REPO" init -q; git -C "$REPO" config user.name Test; git -C "$REPO" config user.email t@example.com
echo x > "$REPO/a"; git -C "$REPO" add a; git -C "$REPO" commit -qm init
mkdir -p "$TMP/bin" "$TMP/state"
cat > "$TMP/bin/good" <<'EOF'
#!/usr/bin/env bash
echo health ok
EOF
chmod +x "$TMP/bin/good"

echo '== O(1) preflight: the check path is fixed checks only (#1183 child 5)'
# Maintenance out of the hot path: prune/reconcile/per-record sweeps must never
# run inline in the check path (Muse 2b CUT-4). The check path is allowed
# exactly the cheap fixed checks: binary present, health probe, version pin.
CHECK_FN="$(sed -n '/^check_provider()/,/^}/p' "$SCRIPT")"
check "check path runs no prune/reconcile/per-record sweep" \
  "! printf '%s' \"\$CHECK_FN\" | grep -qE 'cmd_prune|reconcile_|glm_record_index|glm_orphan|glm_due_review'"
check "check path keeps its fixed checks (wrapper, doctor probe, quarantine gate)" \
  "printf '%s' \"\$CHECK_FN\" | grep -q 'provider_wrapper' && printf '%s' \"\$CHECK_FN\" | grep -q 'doctor' && printf '%s' \"\$CHECK_FN\" | grep -q 'active_quarantine'"
PF_STATUS_FN="$(sed -n '/^reconciled_status()/,/^}/p' "$SCRIPT")"
check "status path runs no prune/reconcile/per-record sweep" \
  "! printf '%s' \"\$PF_STATUS_FN\" | grep -qE 'cmd_prune|reconcile_|glm_record_index|glm_orphan|glm_due_review'"
# doctor/preflight must not act: the maintenance sweep lives in ai-glm prune.
AI_GLM="$ROOT/bin/ai-glm"
GLM_DOCTOR_FN="$(sed -n '/^cmd_doctor()/,/^}/p' "$AI_GLM")"
check "ai-glm doctor never runs a reconcile sweep (it lives in prune)" \
  "! printf '%s' \"\$GLM_DOCTOR_FN\" | grep -q 'reconcile_implementation_records'"

# Spawn-count UPPER-BOUND guard (preferred over wall-clock per
# plan_workflow-efficiency.md). PATH shims count external spawns during a real
# check; the count must stay bounded AND independent of how many records sit in
# the quarantine state directory. A per-record sweep would grow it with N.
PB_SHIM="$TMP/spawn-shim"; mkdir -p "$PB_SHIM"
for _sc in jq git timeout sha256sum date awk sed tr stat cat grep mktemp; do
  _real="$(command -v "$_sc" 2>/dev/null || true)"
  [ -n "$_real" ] || continue
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s" >> "$SPAWN_LOG"\nexec "%s" "$@"\n' "$_sc" "$_real" > "$PB_SHIM/$_sc"
  chmod +x "$PB_SHIM/$_sc"
done
# Pure stubs for the evidence tools: this guard measures the check path's fixed
# checks, not the packet/sandbox evidence machinery (covered by its own suites).
cat > "$TMP/bin/packet-stub" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  build) printf '%s/stub-packet\n' "$2" ;;
  *) exit 0 ;;
esac
EOF
cat > "$TMP/bin/sandbox-stub" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  ensure-copy) printf '%s/stub-sandbox\n' ;;
  *) exit 0 ;;
esac
EOF
chmod +x "$TMP/bin/packet-stub" "$TMP/bin/sandbox-stub"
spawn_check_count() { # N -> external spawns for one check against a state dir holding N junk records
  local n="$1"
  local log="$TMP/spawn-$n.log"
  local st="$TMP/pb-spawn-state-$n"
  local i
  rm -rf "$st"; mkdir -p "$st"
  for i in $(seq 1 "$n"); do printf '{}\n' > "$st/junk$i.json"; done
  : > "$log"
  SPAWN_LOG="$log" \
  AI_REVIEW_QUARANTINE_DIR="$st" \
  AI_REVIEW_CODEX_WRAPPER="$TMP/bin/good" \
  AI_REVIEW_PACKET_BIN="$TMP/bin/packet-stub" \
  AI_REVIEW_SANDBOX_BIN="$TMP/bin/sandbox-stub" \
  PATH="$PB_SHIM:$PATH" \
    "$SCRIPT" check codex "$REPO" >/dev/null 2>&1 || true
  wc -l < "$log" | tr -d ' '
}
SPAWN_5="$(spawn_check_count 5)"
SPAWN_50="$(spawn_check_count 50)"
check "preflight check spawns a bounded number of processes" \
  "test '$SPAWN_5' -gt 0 && test '$SPAWN_5' -le 60"
check "preflight check spawn count is independent of state-record count (no per-record sweep)" \
  "test '$SPAWN_50' -eq '$SPAWN_5'"

echo '== pin-only qualification lane (fast path for pin-bump-only changes)'
# Muse 2b shape: hash the binary, run doctor, one live smoke; auto-quarantine on
# pin mismatch; auto-restore when the pin is updated in the same change.
PB_POLICY="$TMP/pin-policy.json"
cat > "$PB_POLICY" <<'PEOF'
{
  "schema_version": 1,
  "providers": {
    "antigravity": {
      "command": "fakeagy",
      "supported_version": "1.0.13",
      "version_match": "minimum",
      "qualified_on": "2026-09-03",
      "exact_install_command": null,
      "notes": "fixture: minimum floor, mirrors the real Antigravity owner ruling 2026-09-23"
    },
    "codex": {
      "command": "fakecodex",
      "supported_version": "2.0.0",
      "version_match": "exact",
      "qualified_on": "2026-09-03",
      "exact_install_command": null,
      "notes": "fixture: exact pin"
    }
  }
}
PEOF
cat > "$TMP/bin/fakeagy" <<'FEOF'
#!/usr/bin/env bash
if [ "${1:-}" = --version ]; then printf 'fakeagy %s (abc) [stable]\n' "${FAKE_AGY_VERSION:-1.0.15}"; exit 0; fi
echo health ok
FEOF
cat > "$TMP/bin/fakecodex" <<'FEOF'
#!/usr/bin/env bash
if [ "${1:-}" = --version ]; then printf 'fakecodex %s\n' "${FAKE_CODEX_VERSION:-2.0.0}"; exit 0; fi
echo health ok
FEOF
cat > "$TMP/bin/pb-doctor" <<'FEOF'
#!/usr/bin/env bash
# Resolve the provider CLI the way a real wrapper does: an explicit override
# wins over PATH. The doctor stub LAUNCHES it so drift tests exercise the same
# bytes preflight hashes (a stub that never runs the CLI cannot catch a
# hash/live mismatch).
pb_cli() {
  command -v fakeagy 2>/dev/null || command -v fakecodex
}
if [ "${1:-}" = doctor ] && [ "${2:-}" = --live ]; then
  [ "${PB_LIVE_FAIL:-0}" = 0 ] || { echo live failed >&2; exit 1; }
  "$(pb_cli)" --version >/dev/null 2>&1 || true
  # Simulate an auto-update mid-qualification: rewrite the provider CLI or
  # the wrapper after the live smoke has exercised the previous bytes.
  if [ "${PB_DRIFT_CLI:-0}" != 0 ]; then
    printf '\n# cli-drift\n' >> "$(pb_cli)"
  fi
  if [ "${PB_DRIFT_WRAPPER:-0}" != 0 ]; then
    printf '\n# wrapper-drift\n' >> "$0"
  fi
  echo live smoke ok; exit 0
fi
if [ "${1:-}" = doctor ]; then
  [ "${PB_DOCTOR_FAIL:-0}" = 0 ] || { echo 'NOT AUTHENTICATED: login required' >&2; exit 1; }
  "$(pb_cli)" --version >/dev/null 2>&1 || true
  echo health ok; exit 0
fi
echo unexpected; exit 1
FEOF
chmod +x "$TMP/bin/fakeagy" "$TMP/bin/fakecodex" "$TMP/bin/pb-doctor"
# The cheap lane only bumps the pin of a provider that is ALREADY qualified:
# it validates the asserted old pin against the real prior pin in the
# qualification record. run_pb therefore seeds that history the first
# time they see a provider, exactly as a previous full qualification would
# have left it (same wrapper bytes, qualified under the OLD pin).
PB_PIN_FROM="${PB_PIN_FROM:-1.0.0}"
seed_qual() { # PROVIDER WRAPPER_PATH OLD_PIN POLICY_FILE
  local prov="$1" wrapper="$2" old="$3" pfile="$4" w c smode scmd smodel
  w="$(sha256sum "$wrapper" | awk '{print $1}')"
  c="1111111111111111111111111111111111111111111111111111111111111111"
  smode="$(jq -r --arg p "$prov" '.providers[$p].version_match // "exact"' "$pfile")"
  scmd="$(jq -r --arg p "$prov" '.providers[$p].command // ""' "$pfile")"
  smodel="$(jq -r --arg p "$prov" '.providers[$p].model_pin // ""' "$pfile")"
  mkdir -p "$AI_REVIEW_QUARANTINE_DIR"
  jq -nc --arg p "$prov" --arg w "$w" --arg c "$c" --arg v "$old" --arg m "$smode" --arg cmd "$scmd" --arg model "$smodel" \
    '{version:1,provider:$p,wrapper_sha256:$w,cli_sha256:$c,cli_version:"0.0.0",policy_mode:$m,policy_version:$v,policy_command:$cmd,policy_model:$model,qualified_epoch:1,
      versions:[{wrapper_sha256:$w,cli_sha256:$c,cli_version:"0.0.0",policy_mode:$m,policy_version:$v,policy_command:$cmd,policy_model:$model,qualified_epoch:1}]}' \
    > "$AI_REVIEW_QUARANTINE_DIR/$prov-live-qualified.json"
}
# Test scaffolding: the helpers below stand in for "this provider was
# previously qualified". They re-seed whenever the record is missing or was
# written against a different stub wrapper, so a helper always presents a
# legitimate prior qualification for the bytes it is about to run. The
# wrapper-identity REFUSAL is exercised by an explicit test below, which plants
# a record against different bytes on purpose.
ensure_qual() { # PROVIDER WRAPPER_PATH OLD_PIN POLICY_FILE
  local prov="$1" wrapper="$2" old="$3" pfile="$4" rec w
  rec="$AI_REVIEW_QUARANTINE_DIR/$prov-live-qualified.json"
  [ -f "$rec" ] || { seed_qual "$prov" "$wrapper" "$old" "$pfile"; return 0; }
  w="$(sha256sum "$wrapper" | awk '{print $1}')"
  [ "$(jq -r '.wrapper_sha256 // ""' "$rec")" = "$w" ] || seed_qual "$prov" "$wrapper" "$old" "$pfile"
}
run_pb() {
  # Ordinary readiness resolves the real door runtime, independently of the
  # policy command. Bind that runtime to our fixture, never the host's Antigravity.
  # pin-bump-qualify is a PIN-ONLY lane and refuses without proof. Inject the
  # assertion from the fixture policy so call sites stay readable: TO is always
  # the pin the fixture currently declares, FROM is the seeded prior pin.
  if [ "${1:-}" = pin-bump-qualify ]; then
    local pb_prov="${2:-}" pb_from pb_to
    [ "$#" -ge 2 ] || { echo 'run_pb: pin-bump-qualify needs a provider' >&2; return 2; }
    shift 2
    pb_to="$(jq -r --arg p "$pb_prov" '.providers[$p].supported_version // ""' "$PB_POLICY")"
    pb_from="$PB_PIN_FROM"
    ensure_qual "$pb_prov" "$TMP/bin/pb-doctor" "$pb_from" "$PB_POLICY"
    env AI_PROVIDER_VERSIONS_FILE="$PB_POLICY" \
        AI_PROVIDER_VERSION_BIN="$ROOT/bin/ai-provider-version" \
        AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/pb-doctor" \
        AI_REVIEW_CODEX_WRAPPER="$TMP/bin/pb-doctor" \
        AI_REVIEW_QUARANTINE_DIR="$TMP/state" \
        PATH="$TMP/bin:$PATH" \
        "$SCRIPT" pin-bump-qualify "$pb_prov" --assert-pin-only "$pb_from" "$pb_to" "$@"
  else
    env AI_PROVIDER_VERSIONS_FILE="$PB_POLICY" \
        AI_PROVIDER_VERSION_BIN="$ROOT/bin/ai-provider-version" \
        AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/pb-doctor" \
        AI_REVIEW_CODEX_WRAPPER="$TMP/bin/pb-doctor" \
        AI_REVIEW_QUARANTINE_DIR="$TMP/state" \
        PATH="$TMP/bin:$PATH" \
        "$SCRIPT" "$@"
  fi
}
rm -rf "$TMP/state"; mkdir -p "$TMP/state"

# THE critical non-hard-pin property: a version_match "minimum" provider whose
# installed build is NEWER than the pin must qualify, not quarantine. The
# rejected hard-pin lane would fail this (owner ruling 2026-09-23 on #686).
PB_OUT="$(FAKE_AGY_VERSION=1.0.15 run_pb pin-bump-qualify antigravity 2>&1)"; PB_RC=$?
[ "$PB_RC" -eq 0 ] && printf '%s' "$PB_OUT" | grep -q 'PASS pin-bump-qualify provider=antigravity' \
  && ok "minimum provider newer than its pin qualifies (not a hard exact pin)" \
  || { bad "minimum provider newer than its pin qualifies (not a hard exact pin)"; printf '%s\n' "$PB_OUT"; }
check "the qualify record binds the CLI binary hash" \
  "jq -e '.cli_sha256|test(\"^[0-9a-f]{64}\$\")' '$TMP/state/antigravity-live-qualified.json' && jq -e '.cli_version==\"1.0.15\"' '$TMP/state/antigravity-live-qualified.json'"
check "the qualify record reuses the existing hash-pin store, not a second store" \
  "test -f '$TMP/state/antigravity-live-qualified.json' && jq -e '.wrapper_sha256|test(\"^[0-9a-f]{64}\$\")' '$TMP/state/antigravity-live-qualified.json'"
check "pin-bump qualification does NOT add the provider to the live-qualified gate" \
  "jq -e '[.capabilities|del(._comment)|to_entries[]|select(.value.live_qualification_required==true)|.key]==[]' \"\$(dirname '$SCRIPT')/../config/review-runner-doors.json\" >/dev/null && ! printf '%s' \"\$(sed -n '/^static_status()/,/^}/p' '$SCRIPT')\" | grep -q 'antigravity'"

# Auto-quarantine on pin mismatch: a build below the floor fails policy.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
PB_OUT="$(FAKE_AGY_VERSION=1.0.5 run_pb pin-bump-qualify antigravity 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'pin mismatch' \
  && ok "a build below the floor is auto-quarantined on pin mismatch" \
  || { bad "a build below the floor is auto-quarantined on pin mismatch"; printf '%s\n' "$PB_OUT"; }
check "the quarantine class is pin-mismatch" \
  "run_pb status antigravity | jq -e '.status==\"quarantined\" and .failure_class==\"pin-mismatch\"'"
check "pin-mismatch guidance names the same-change restore" \
  "run_pb explain pin-mismatch | grep -q 'same change'"

# Real wrappers reject a version policy miss INSIDE their doctor. Preflight
# must classify that as pin-mismatch (by checking the pin first), not as
# provider-unhealthy — otherwise the pin-mismatch restore path is unreachable.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
cat > "$TMP/bin/pb-doctor-pinaware" <<'FEOF'
#!/usr/bin/env bash
if [ "${1:-}" = doctor ]; then
  # Mirror Antigravity's doctor: it enforces the version policy itself and fails.
  want="$("${AI_PROVIDER_VERSION_BIN:-ai-provider-version}" required antigravity 2>/dev/null || true)"
  have="${FAKE_AGY_VERSION:-}"
  if [ -n "$want" ] && [ -n "$have" ]; then
    case "$want" in
      "$have") ;;
      *)
        want_major="${want%%.*}"; have_major="${have%%.*}"
        if [ "$want_major" = "$have_major" ] && [ "$(printf '%s\n%s\n' "$want" "$have" | sort -V | tail -1)" = "$have" ]; then :; else
          echo "version policy: UNQUALIFIED — installed $have, requires $want."; exit 1
        fi ;;
    esac
  fi
  echo health ok; exit 0
fi
echo unexpected; exit 1
FEOF
chmod +x "$TMP/bin/pb-doctor-pinaware"
seed_qual antigravity "$TMP/bin/pb-doctor-pinaware" "$PB_PIN_FROM" "$PB_POLICY"
PB_OUT="$(env AI_PROVIDER_VERSIONS_FILE="$PB_POLICY" \
    AI_PROVIDER_VERSION_BIN="$ROOT/bin/ai-provider-version" \
    AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/pb-doctor-pinaware" \
    AI_REVIEW_QUARANTINE_DIR="$TMP/state" \
    PATH="$TMP/bin:$PATH" \
    FAKE_AGY_VERSION=1.0.5 \
    "$SCRIPT" pin-bump-qualify antigravity --assert-pin-only "$PB_PIN_FROM" "$(jq -r '.providers.antigravity.supported_version // ""' "$PB_POLICY")" 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'pin mismatch' \
  && ok "a version-rejecting doctor still yields pin-mismatch (not provider-unhealthy)" \
  || { bad "a version-rejecting doctor still yields pin-mismatch (not provider-unhealthy)"; printf '%s\n' "$PB_OUT"; }
check "the quarantine class stays pin-mismatch even when the doctor also rejects the version" \
  "env AI_PROVIDER_VERSIONS_FILE=\"$PB_POLICY\" AI_REVIEW_QUARANTINE_DIR=\"$TMP/state\" \"$SCRIPT\" status antigravity | jq -e '.failure_class==\"pin-mismatch\"'"

# Auto-restore when the pin is updated in the same change: bump the floor to the
# installed build and re-run; the stale pin-mismatch quarantine clears itself.
jq '.providers.antigravity.supported_version = "1.0.5"' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"
PB_OUT="$(FAKE_AGY_VERSION=1.0.5 run_pb pin-bump-qualify antigravity 2>&1)"; PB_RC=$?
[ "$PB_RC" -eq 0 ] && printf '%s' "$PB_OUT" | grep -q 'cleared stale pin-mismatch quarantine' \
  && printf '%s' "$PB_OUT" | grep -q 'PASS pin-bump-qualify provider=antigravity' \
  && ok "updating the pin in the same change auto-restores the pin-mismatch quarantine" \
  || { bad "updating the pin in the same change auto-restores the pin-mismatch quarantine"; printf '%s\n' "$PB_OUT"; }
check "the restored provider is no longer quarantined" \
  "run_pb status antigravity | jq -e '.usable==true'"

# Exact-pin providers still fail closed on a mismatch (the lane is not a bypass).
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
PB_OUT="$(FAKE_CODEX_VERSION=1.9.9 run_pb pin-bump-qualify codex 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'pin mismatch' \
  && ok "an exact-pin provider still fails closed on a mismatch" \
  || { bad "an exact-pin provider still fails closed on a mismatch"; printf '%s\n' "$PB_OUT"; }

# A failed doctor or a failed live smoke quarantines and never publishes.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
PB_OUT="$(PB_DOCTOR_FAIL=1 FAKE_AGY_VERSION=1.0.15 run_pb pin-bump-qualify antigravity 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && jq -e '.versions|length==1' "$TMP/state/antigravity-live-qualified.json" >/dev/null 2>&1 \
  && ok "a failed doctor never publishes a qualification" \
  || { bad "a failed doctor never publishes a qualification"; printf '%s\n' "$PB_OUT"; }
run_pb clear antigravity >/dev/null 2>&1 || true
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
PB_OUT="$(PB_LIVE_FAIL=1 FAKE_AGY_VERSION=1.0.15 run_pb pin-bump-qualify antigravity 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && jq -e '.versions|length==1' "$TMP/state/antigravity-live-qualified.json" >/dev/null 2>&1 \
  && ok "a failed live smoke never publishes a qualification" \
  || { bad "a failed live smoke never publishes a qualification"; printf '%s\n' "$PB_OUT"; }

# An active non-pin-mismatch quarantine is never silently cleared by the lane.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
run_pb quarantine antigravity authentication-failed --seconds 60 >/dev/null 2>&1
PB_OUT="$(FAKE_AGY_VERSION=1.0.15 run_pb pin-bump-qualify antigravity 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'quarantine' \
  && ok "an active non-pin-mismatch quarantine is not cleared by the lane" \
  || { bad "an active non-pin-mismatch quarantine is not cleared by the lane"; printf '%s\n' "$PB_OUT"; }

# A CLI that updates underneath the live smoke is refused: the published
# evidence must bind the bytes that were actually tested.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
PB_OUT="$(PB_DRIFT_CLI=1 FAKE_AGY_VERSION=1.0.15 run_pb pin-bump-qualify antigravity 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'provider CLI changed' \
  && ok "CLI drift after live checks is refused" \
  || { bad "CLI drift after live checks is refused"; printf '%s\n' "$PB_OUT"; }
check "CLI drift never publishes a qualification for untested bytes" \
  "jq -e '.versions|length==1' '$TMP/state/antigravity-live-qualified.json'"

# A failed qualification after a stale pin-mismatch was recognized must leave
# the provider quarantined. Clearing early (or failing to restore) would leave
# an unqualified provider usable — the exact High finding this guards.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
# Raise the floor so the installed build is below it, producing a real
# pin-mismatch quarantine to restore later.
jq '.providers.antigravity.supported_version = "1.0.15"' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"
FAKE_AGY_VERSION=1.0.5 run_pb pin-bump-qualify antigravity >/dev/null 2>&1 || true
check "the stale pin-mismatch quarantine is set up first" \
  "run_pb status antigravity | jq -e '.status==\"quarantined\" and .failure_class==\"pin-mismatch\"'"
# Now update the pin in the same change (the auto-restore scenario).
jq '.providers.antigravity.supported_version = "1.0.5"' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"
# Wrapper drift is a failure that does NOT re-quarantine: with a premature
# clear it would leave the provider usable. It must stay down.
PB_OUT="$(PB_DRIFT_WRAPPER=1 FAKE_AGY_VERSION=1.0.5 run_pb pin-bump-qualify antigravity 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'wrapper changed' \
  && ok "wrapper drift after live checks is refused" \
  || { bad "wrapper drift after live checks is refused"; printf '%s\n' "$PB_OUT"; }
check "a failed qualification leaves the stale pin-mismatch quarantine in place (provider never left usable)" \
  "run_pb status antigravity | jq -e '.usable==false and .failure_class==\"pin-mismatch\"' && jq -e '.versions|length==1' '$TMP/state/antigravity-live-qualified.json'"

# Same invariant when the CLI is what drifted under a stale pin-mismatch.
PB_OUT="$(PB_DRIFT_CLI=1 FAKE_AGY_VERSION=1.0.5 run_pb pin-bump-qualify antigravity 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'provider CLI changed' \
  && ok "CLI drift under a stale pin-mismatch is refused" \
  || { bad "CLI drift under a stale pin-mismatch is refused"; printf '%s\n' "$PB_OUT"; }
check "CLI drift also leaves the provider quarantined (never left usable)" \
  "run_pb status antigravity | jq -e '.usable==false and .failure_class==\"pin-mismatch\"'"

# And the deferred clear still fires on the full success path.
PB_OUT="$(FAKE_AGY_VERSION=1.0.5 run_pb pin-bump-qualify antigravity 2>&1)"; PB_RC=$?
[ "$PB_RC" -eq 0 ] && printf '%s' "$PB_OUT" | grep -q 'cleared stale pin-mismatch quarantine' \
  && printf '%s' "$PB_OUT" | grep -q 'PASS pin-bump-qualify provider=antigravity' \
  && ok "the deferred clear still runs once qualification fully succeeds" \
  || { bad "the deferred clear still runs once qualification fully succeeds"; printf '%s\n' "$PB_OUT"; }
check "the provider is usable again only after full success" \
  "run_pb status antigravity | jq -e '.usable==true'"

# The post-qualification clear must never erase a NEWER quarantine recorded
# during the live check (auth/credit), and must never wipe scoped backoffs.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
jq '.providers.antigravity.supported_version = "1.0.15"' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"
FAKE_AGY_VERSION=1.0.5 run_pb pin-bump-qualify antigravity >/dev/null 2>&1 || true
jq '.providers.antigravity.supported_version = "1.0.5"' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"
cat > "$TMP/bin/pb-doctor-newq" <<FEOF
#!/usr/bin/env bash
if [ "\${1:-}" = doctor ] && [ "\${2:-}" = --live ]; then
  # Simulate a credit/auth quarantine recorded while the live turn runs.
  python "\$ROOT/tools/reviewer_admission.py" quarantine antigravity --reason out-of-credit --seconds 60 --directory "\$AI_REVIEW_QUARANTINE_DIR" >/dev/null 2>&1 || true
  echo live smoke ok; exit 0
fi
if [ "\${1:-}" = doctor ]; then echo health ok; exit 0; fi
echo unexpected; exit 1
FEOF
chmod +x "$TMP/bin/pb-doctor-newq"
# Bake ROOT into the stub environment via a wrapper export.
seed_qual antigravity "$TMP/bin/pb-doctor-newq" "$PB_PIN_FROM" "$PB_POLICY"
PB_OUT="$(env AI_PROVIDER_VERSIONS_FILE="$PB_POLICY" \
    AI_PROVIDER_VERSION_BIN="$ROOT/bin/ai-provider-version" \
    AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/pb-doctor-newq" \
    AI_REVIEW_QUARANTINE_DIR="$TMP/state" \
    PATH="$TMP/bin:$PATH" \
    ROOT="$ROOT" \
    FAKE_AGY_VERSION=1.0.5 \
    "$SCRIPT" pin-bump-qualify antigravity --assert-pin-only "$PB_PIN_FROM" "$(jq -r '.providers.antigravity.supported_version // ""' "$PB_POLICY")" 2>&1)"; PB_RC=$?
[ "$PB_RC" -eq 0 ] && printf '%s' "$PB_OUT" | grep -q 'left antigravity quarantine in place' \
  && ok "a newer quarantine recorded during the live check is not cleared" \
  || { bad "a newer quarantine recorded during the live check is not cleared"; printf '%s\n' "$PB_OUT"; }
check "the newer quarantine still stands after qualification" \
  "env AI_REVIEW_QUARANTINE_DIR=\"$TMP/state\" \"$SCRIPT\" status antigravity | jq -e '.failure_class==\"out-of-credit\"'"

# A NEWER pin-mismatch (same class, same second, same duration) written during
# the live check must also survive: identity is the record_id, not the field
# values an ABA replacement can copy. Use the SAME duration so only record_id
# distinguishes the records.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
jq '.providers.antigravity.supported_version = "1.0.15"' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"
FAKE_AGY_VERSION=1.0.5 run_pb pin-bump-qualify antigravity >/dev/null 2>&1 || true
jq '.providers.antigravity.supported_version = "1.0.5"' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"
cat > "$TMP/bin/pb-doctor-newpinq" <<FEOF
#!/usr/bin/env bash
if [ "\${1:-}" = doctor ] && [ "\${2:-}" = --live ]; then
  # Replace the stale pin-mismatch with a NEW one (same class, same second,
  # same duration) mid-live: only record_id differs.
  python "\$ROOT/tools/reviewer_admission.py" quarantine antigravity --reason pin-mismatch --seconds 1800 --directory "\$AI_REVIEW_QUARANTINE_DIR" >/dev/null 2>&1 || true
  echo live smoke ok; exit 0
fi
if [ "\${1:-}" = doctor ]; then echo health ok; exit 0; fi
echo unexpected; exit 1
FEOF
chmod +x "$TMP/bin/pb-doctor-newpinq"
seed_qual antigravity "$TMP/bin/pb-doctor-newpinq" "$PB_PIN_FROM" "$PB_POLICY"
PB_OUT="$(env AI_PROVIDER_VERSIONS_FILE="$PB_POLICY" \
    AI_PROVIDER_VERSION_BIN="$ROOT/bin/ai-provider-version" \
    AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/pb-doctor-newpinq" \
    AI_REVIEW_QUARANTINE_DIR="$TMP/state" \
    PATH="$TMP/bin:$PATH" \
    ROOT="$ROOT" \
    FAKE_AGY_VERSION=1.0.5 \
    "$SCRIPT" pin-bump-qualify antigravity --assert-pin-only "$PB_PIN_FROM" "$(jq -r '.providers.antigravity.supported_version // ""' "$PB_POLICY")" 2>&1)"; PB_RC=$?
[ "$PB_RC" -eq 0 ] && printf '%s' "$PB_OUT" | grep -q 'left antigravity quarantine in place' \
  && ok "an identical same-second pin-mismatch replacement is not cleared (record_id identity)" \
  || { bad "an identical same-second pin-mismatch replacement is not cleared (record_id identity)"; printf '%s\n' "$PB_OUT"; }
check "the replacement pin-mismatch still stands after qualification" \
  "env AI_REVIEW_QUARANTINE_DIR=\"$TMP/state\" \"$SCRIPT\" status antigravity | jq -e '.failure_class==\"pin-mismatch\"'"
# record_id is what makes the identity check ABA-safe: two records written in
# the same second with the same fields still differ.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
run_pb quarantine antigravity pin-mismatch --seconds 60 >/dev/null 2>&1
rec1="$(run_pb status antigravity | jq -r '.record_id // ""')"
run_pb clear antigravity >/dev/null 2>&1 || true
run_pb quarantine antigravity pin-mismatch --seconds 60 >/dev/null 2>&1
rec2="$(run_pb status antigravity | jq -r '.record_id // ""')"
[ -n "$rec1" ] && [ -n "$rec2" ] && [ "$rec1" != "$rec2" ] \
  && ok "every quarantine record carries a unique record_id" \
  || { bad "every quarantine record carries a unique record_id"; echo "rec1=$rec1 rec2=$rec2"; }

# The clear must also preserve scoped usage-limit backoffs.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
jq '.providers.antigravity.supported_version = "1.0.15"' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"
FAKE_AGY_VERSION=1.0.5 run_pb pin-bump-qualify antigravity >/dev/null 2>&1 || true
jq '.providers.antigravity.supported_version = "1.0.5"' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"
printf 'evidence\n' > "$TMP/evidence.txt"
now_ts="$(date +%s)"
run_pb observe-refusal antigravity --profile testhash --model agy-model --run-id testrun --observed "$now_ts" --seconds 600 --reason usage-limit --evidence "$TMP/evidence.txt" >/dev/null 2>&1 || true
PB_OUT="$(FAKE_AGY_VERSION=1.0.5 run_pb pin-bump-qualify antigravity 2>&1)"; PB_RC=$?
[ "$PB_RC" -eq 0 ] && printf '%s' "$PB_OUT" | grep -q 'cleared stale pin-mismatch quarantine' \
  && ok "the pin-mismatch quarantine clears on success even with backoffs present" \
  || { bad "the pin-mismatch quarantine clears on success even with backoffs present"; printf '%s\n' "$PB_OUT"; }
check "scoped usage-limit backoffs survive the qualification clear" \
  "run_pb admission antigravity --profile testhash --model agy-model --json | jq -e '.state==\"backoff\"'"

# A pin-bump lane with no pin would publish evidence that binds no version at
# all (ai-provider-version treats an empty pin as satisfied). Refuse it.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
jq '.providers.codex.supported_version = null' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"
PB_OUT="$(FAKE_CODEX_VERSION=2.0.0 run_pb pin-bump-qualify codex 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'no version pin' \
  && ok "an unpinned provider is refused (nothing to bump)" \
  || { bad "an unpinned provider is refused (nothing to bump)"; printf '%s\n' "$PB_OUT"; }
jq '.providers.codex.supported_version = "2.0.0"' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"

# policy_mode and policy_version must survive into the version history, not be
# dropped on the next publication.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
FAKE_AGY_VERSION=1.0.15 run_pb pin-bump-qualify antigravity >/dev/null 2>&1 || true
FAKE_AGY_VERSION=1.0.16 run_pb pin-bump-qualify antigravity >/dev/null 2>&1 || true
check "the current qualification keeps policy_mode and policy_version" \
  "jq -e '.policy_mode==\"minimum\" and .policy_version==\"1.0.5\"' '$TMP/state/antigravity-live-qualified.json'"
check "the qualification history keeps policy_mode and policy_version" \
  "jq -e '(.versions|length)>=2 and all(.versions[]; (.policy_mode|type)==\"string\" and (.policy_version|type)==\"string\" and .policy_mode==\"minimum\") and (.versions[-1].policy_version==\"1.0.5\")' '$TMP/state/antigravity-live-qualified.json'"

# == the cheap lane is for a PIN BUMP only (Codex High 2026-10-05) ==
# pin-bump-qualify used to publish current wrapper evidence after any change:
# a behaviour-changing wrapper edit could ride the cheap lane and clear
# quarantine without full qualification. It now REFUSES without an explicit
# old->new pin proof, refuses a policy fingerprint that disagrees with that
# proof or moves under the run, and refuses a wrapper whose hash is not one the
# provider was already qualified on.
echo '== pin-bump-qualify is pin-only: proof, policy fingerprint, wrapper identity'

# 1. Without the pin-only proof the lane refuses outright.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
PB_OUT="$(env AI_PROVIDER_VERSIONS_FILE="$PB_POLICY" \
    AI_PROVIDER_VERSION_BIN="$ROOT/bin/ai-provider-version" \
    AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/pb-doctor" \
    AI_REVIEW_QUARANTINE_DIR="$TMP/state" \
    PATH="$TMP/bin:$PATH" \
    FAKE_AGY_VERSION=1.0.15 \
    "$SCRIPT" pin-bump-qualify antigravity 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'assert-pin-only' \
  && ! test -f "$TMP/state/antigravity-live-qualified.json" \
  && ok "the cheap lane refuses without an explicit pin-only proof" \
  || { bad "the cheap lane refuses without an explicit pin-only proof"; printf '%s\n' "$PB_OUT"; }

# 2. A pin-only change (old -> new pin asserted, policy agrees) is accepted.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
PB_OUT="$(FAKE_AGY_VERSION=1.0.15 run_pb pin-bump-qualify antigravity 2>&1)"; PB_RC=$?
[ "$PB_RC" -eq 0 ] && printf '%s' "$PB_OUT" | grep -q 'PASS pin-bump-qualify provider=antigravity' \
  && test "$(jq -r .policy_version "$TMP/state/antigravity-live-qualified.json")" = "$(jq -r '.providers.antigravity.supported_version' "$PB_POLICY")" \
  && ok "a pin-only change is accepted by the cheap lane" \
  || { bad "a pin-only change is accepted by the cheap lane"; printf '%s\n' "$PB_OUT"; }

# 3. A policy fingerprint that disagrees with the asserted new pin is refused:
#    the assertion is only proof if the policy file backs it up.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
PB_OUT="$(env AI_PROVIDER_VERSIONS_FILE="$PB_POLICY" \
    AI_PROVIDER_VERSION_BIN="$ROOT/bin/ai-provider-version" \
    AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/pb-doctor" \
    AI_REVIEW_QUARANTINE_DIR="$TMP/state" \
    PATH="$TMP/bin:$PATH" \
    FAKE_AGY_VERSION=1.0.15 \
    "$SCRIPT" pin-bump-qualify antigravity --assert-pin-only 1.0.5 9.9.9 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'fingerprint' \
  && ! test -f "$TMP/state/antigravity-live-qualified.json" \
  && ok "a policy fingerprint mismatch is refused (asserted pin vs policy file)" \
  || { bad "a policy fingerprint mismatch is refused (asserted pin vs policy file)"; printf '%s\n' "$PB_OUT"; }

# 4. A behaviour-changing wrapper edit must take the FULL qualification path.
#    Seed qualification history against a different wrapper hash but the REAL
#    prior pin, so the old-pin proof passes and the wrapper identity is what
#    refuses: the cheap lane must not publish evidence for unqualified bytes.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
jq -nc --arg v "$PB_PIN_FROM" \
  '{version:1,provider:"antigravity",wrapper_sha256:"0000000000000000000000000000000000000000000000000000000000000000",cli_sha256:"1111111111111111111111111111111111111111111111111111111111111111",cli_version:"0.0.0",policy_mode:"minimum",policy_version:$v,qualified_epoch:1,versions:[{wrapper_sha256:"0000000000000000000000000000000000000000000000000000000000000000",cli_sha256:"1111111111111111111111111111111111111111111111111111111111111111",cli_version:"0.0.0",policy_mode:"minimum",policy_version:$v,qualified_epoch:1}]}' \
  > "$TMP/state/antigravity-live-qualified.json"
PB_OUT="$(env AI_PROVIDER_VERSIONS_FILE="$PB_POLICY" \
    AI_PROVIDER_VERSION_BIN="$ROOT/bin/ai-provider-version" \
    AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/pb-doctor" \
    AI_REVIEW_QUARANTINE_DIR="$TMP/state" \
    PATH="$TMP/bin:$PATH" \
    FAKE_AGY_VERSION=1.0.15 \
    "$SCRIPT" pin-bump-qualify antigravity --assert-pin-only "$PB_PIN_FROM" "$(jq -r '.providers.antigravity.supported_version // ""' "$PB_POLICY")" 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'wrapper changed' \
  && ok "a behaviour-changing wrapper edit is refused by the cheap lane" \
  || { bad "a behaviour-changing wrapper edit is refused by the cheap lane"; printf '%s\n' "$PB_OUT"; }
check "the refused wrapper change publishes no new qualification" \
  "jq -e '.versions|length==1' '$TMP/state/antigravity-live-qualified.json'"

# 5. The SAME wrapper the provider was qualified on is accepted — the refusal
#    above is about wrapper identity, not about having history at all.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
seed_qual antigravity "$TMP/bin/pb-doctor" "$PB_PIN_FROM" "$PB_POLICY"
PB_OUT="$(FAKE_AGY_VERSION=1.0.15 run_pb pin-bump-qualify antigravity 2>&1)"; PB_RC=$?
[ "$PB_RC" -eq 0 ] && printf '%s' "$PB_OUT" | grep -q 'PASS pin-bump-qualify provider=antigravity' \
  && ok "the already-qualified wrapper still qualifies on a pin bump" \
  || { bad "the already-qualified wrapper still qualifies on a pin bump"; printf '%s\n' "$PB_OUT"; }

# 6. An INVENTED old pin is not proof: it must name the pin the provider was
#    really last qualified under. The invented pin is still LOWER than the new
#    pin so the upgrade-direction check does not fire first.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
seed_qual antigravity "$TMP/bin/pb-doctor" "$PB_PIN_FROM" "$PB_POLICY"
PB_OUT="$(env AI_PROVIDER_VERSIONS_FILE="$PB_POLICY" \
    AI_PROVIDER_VERSION_BIN="$ROOT/bin/ai-provider-version" \
    AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/pb-doctor" \
    AI_REVIEW_QUARANTINE_DIR="$TMP/state" \
    PATH="$TMP/bin:$PATH" \
    FAKE_AGY_VERSION=1.0.15 \
    "$SCRIPT" pin-bump-qualify antigravity --assert-pin-only 0.0.0 "$(jq -r '.providers.antigravity.supported_version // ""' "$PB_POLICY")" 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'real prior pin' \
  && jq -e '.versions|length==1' "$TMP/state/antigravity-live-qualified.json" >/dev/null 2>&1 \
  && ok "an invented old pin is refused (must name the real prior pin)" \
  || { bad "an invented old pin is refused (must name the real prior pin)"; printf '%s\n' "$PB_OUT"; }

# 6b. A pin LOWERING is not a bump: the cheap lane only moves the policy floor
#     upward. Otherwise a lowered minimum re-admits refused builds and can
#     clear a pin-mismatch quarantine without full qualification.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
seed_qual antigravity "$TMP/bin/pb-doctor" "$PB_PIN_FROM" "$PB_POLICY"
PB_OUT="$(env AI_PROVIDER_VERSIONS_FILE="$PB_POLICY" \
    AI_PROVIDER_VERSION_BIN="$ROOT/bin/ai-provider-version" \
    AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/pb-doctor" \
    AI_REVIEW_QUARANTINE_DIR="$TMP/state" \
    PATH="$TMP/bin:$PATH" \
    FAKE_AGY_VERSION=1.0.15 \
    "$SCRIPT" pin-bump-qualify antigravity --assert-pin-only 1.0.13 1.0.0 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'not an upgrade' \
  && jq -e '.versions|length==1' "$TMP/state/antigravity-live-qualified.json" >/dev/null 2>&1 \
  && ok "a lowered policy pin is refused (the cheap lane only upgrades)" \
  || { bad "a lowered policy pin is refused (the cheap lane only upgrades)"; printf '%s\n' "$PB_OUT"; }

# 6c. Same refusal on the honest assertion shape: the committed pin lowered to
#     a smaller value with both sides named correctly is still a downgrade.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
seed_qual antigravity "$TMP/bin/pb-doctor" 1.0.13 "$PB_POLICY"
jq '.providers.antigravity.supported_version = "1.0.5"' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"
PB_OUT="$(env AI_PROVIDER_VERSIONS_FILE="$PB_POLICY" \
    AI_PROVIDER_VERSION_BIN="$ROOT/bin/ai-provider-version" \
    AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/pb-doctor" \
    AI_REVIEW_QUARANTINE_DIR="$TMP/state" \
    PATH="$TMP/bin:$PATH" \
    FAKE_AGY_VERSION=1.0.5 \
    "$SCRIPT" pin-bump-qualify antigravity --assert-pin-only 1.0.13 1.0.5 2>&1)"; PB_RC=$?
jq '.providers.antigravity.supported_version = "1.0.13"' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'not an upgrade' \
  && ok "a committed pin lowered 1.0.13->1.0.5 is refused even when both pins are named" \
  || { bad "a committed pin lowered 1.0.13->1.0.5 is refused even when both pins are named"; printf '%s\n' "$PB_OUT"; }

# 7. With no qualification history there is no pin to bump: a FIRST
#    qualification is not a pin bump and must take the full path.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
PB_OUT="$(env AI_PROVIDER_VERSIONS_FILE="$PB_POLICY" \
    AI_PROVIDER_VERSION_BIN="$ROOT/bin/ai-provider-version" \
    AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/pb-doctor" \
    AI_REVIEW_QUARANTINE_DIR="$TMP/state" \
    PATH="$TMP/bin:$PATH" \
    FAKE_AGY_VERSION=1.0.15 \
    "$SCRIPT" pin-bump-qualify antigravity --assert-pin-only "$PB_PIN_FROM" "$(jq -r '.providers.antigravity.supported_version // ""' "$PB_POLICY")" 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'no qualification record' \
  && ok "the cheap lane refuses when there is no qualification history" \
  || { bad "the cheap lane refuses when there is no qualification history"; printf '%s\n' "$PB_OUT"; }

# 8. The policy fingerprint covers the command and model lock too, so a change
#    there is a policy change and not a pin bump.
fp_out="$("$ROOT/bin/ai-provider-version" fingerprint antigravity 2>/dev/null)"
case "$fp_out" in
  *:*:*:*) ok "the policy fingerprint covers mode, pin, command, and model lock" ;;
  *) bad "the policy fingerprint covers mode, pin, command, and model lock (got: $fp_out)" ;;
esac

# 9. BOOTSTRAP: with no history at all, --allow-first-qualification still runs
#    the doctor and the live smoke and records history, so a fresh machine can
#    put a provider on the map without a separate full-qualification command.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
PB_OUT="$(env AI_PROVIDER_VERSIONS_FILE="$PB_POLICY" \
    AI_PROVIDER_VERSION_BIN="$ROOT/bin/ai-provider-version" \
    AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/pb-doctor" \
    AI_REVIEW_QUARANTINE_DIR="$TMP/state" \
    PATH="$TMP/bin:$PATH" \
    FAKE_AGY_VERSION=1.0.15 \
    "$SCRIPT" pin-bump-qualify antigravity --assert-pin-only "$PB_PIN_FROM" "$(jq -r '.providers.antigravity.supported_version // ""' "$PB_POLICY")" --allow-first-qualification 2>&1)"; PB_RC=$?
[ "$PB_RC" -eq 0 ] && printf '%s' "$PB_OUT" | grep -q 'PASS pin-bump-qualify provider=antigravity' \
  && ok "a first qualification bootstraps with --allow-first-qualification" \
  || { bad "a first qualification bootstraps with --allow-first-qualification"; printf '%s\n' "$PB_OUT"; }
check "the bootstrap records history for later pin bumps" \
  "jq -e '(.versions|length)>=1 and (.wrapper_sha256|test(\"^[0-9a-f]{64}\$\"))' '$TMP/state/antigravity-live-qualified.json'"

# 10. The record carries command and model history, so a later policy edit to
#     either is detectable and is not a pin bump.
check "the qualification record carries command and model history" \
  "jq -e '(.policy_command|type)==\"string\" and (.policy_command|length)>0 and (.policy_model|type)==\"string\"' '$TMP/state/antigravity-live-qualified.json'"

# 11. A simultaneous change to version_match is refused: it is a policy change,
#     not a pin bump. Rewrite the fixture's match mode under a record that
#     qualified the OLD mode, then bump the pin.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
seed_qual antigravity "$TMP/bin/pb-doctor" "$PB_PIN_FROM" "$PB_POLICY"
jq '.providers.antigravity.version_match = "exact"' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"
PB_OUT="$(FAKE_AGY_VERSION=1.0.15 run_pb pin-bump-qualify antigravity 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'policy change' \
  && ok "a simultaneous version_match change is refused (not a pin bump)" \
  || { bad "a simultaneous version_match change is refused (not a pin bump)"; printf '%s\n' "$PB_OUT"; }
jq '.providers.antigravity.version_match = "minimum"' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"

# 12. A simultaneous change to the command name is refused for the same reason.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
seed_qual antigravity "$TMP/bin/pb-doctor" "$PB_PIN_FROM" "$PB_POLICY"
jq '.providers.antigravity.command = "antigravity2"' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"
PB_OUT="$(FAKE_AGY_VERSION=1.0.15 run_pb pin-bump-qualify antigravity 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'policy change' \
  && ok "a simultaneous command rename is refused (not a pin bump)" \
  || { bad "a simultaneous command rename is refused (not a pin bump)"; printf '%s\n' "$PB_OUT"; }
jq '.providers.antigravity.command = "fakeagy"' "$PB_POLICY" > "$PB_POLICY.new" && mv "$PB_POLICY.new" "$PB_POLICY"

# 13/14. A behaviour-changing WRAPPER edit — committed or not — must never ride
#        the cheap lane. Fixture: a tiny repo whose committed policy pin is
#        1.0.0 and whose wrapper is committed alongside it; the pin is then
#        bumped in the working tree while the wrapper is edited too.
rm -rf "$TMP/state"; mkdir -p "$TMP/state"
GR="$TMP/git-proof"
rm -rf "$GR"; mkdir -p "$GR"
git -C "$GR" init -q; git -C "$GR" config user.name Test; git -C "$GR" config user.email t@example.com
cat > "$GR/wrapper.sh" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = --version ]; then printf 'fakeagy 1.0.0 (abc) [stable]\n'; exit 0; fi
echo health ok
EOF
chmod +x "$GR/wrapper.sh"
cat > "$GR/policy.json" <<'EOF'
{"schema_version":1,"providers":{"antigravity":{"command":"fakeagy","supported_version":"1.0.0","version_match":"minimum","qualified_on":"2026-09-03","exact_install_command":null,"notes":"fixture"}}}
EOF
git -C "$GR" add wrapper.sh policy.json && git -C "$GR" commit -qm init
jq '.providers.antigravity.supported_version = "1.0.1"' "$GR/policy.json" > "$GR/policy.json.new" && mv "$GR/policy.json.new" "$GR/policy.json"
printf '\n# behaviour change\n' >> "$GR/wrapper.sh"
PB_OUT="$(env AI_PROVIDER_VERSIONS_FILE="$GR/policy.json" \
    AI_PROVIDER_VERSION_BIN="$ROOT/bin/ai-provider-version" \
    AI_REVIEW_ANTIGRAVITY_WRAPPER="$GR/wrapper.sh" \
    AI_REVIEW_QUARANTINE_DIR="$TMP/state" \
    PATH="$TMP/bin:$PATH" \
    FAKE_AGY_VERSION=1.0.1 \
    "$SCRIPT" pin-bump-qualify antigravity --assert-pin-only 1.0.0 1.0.1 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'uncommitted edits' \
  && ok "an uncommitted wrapper edit is refused by the cheap lane" \
  || { bad "an uncommitted wrapper edit is refused by the cheap lane"; printf '%s\n' "$PB_OUT"; }
git -C "$GR" add wrapper.sh && git -C "$GR" commit -qm wrapper-change
PB_OUT="$(env AI_PROVIDER_VERSIONS_FILE="$GR/policy.json" \
    AI_PROVIDER_VERSION_BIN="$ROOT/bin/ai-provider-version" \
    AI_REVIEW_ANTIGRAVITY_WRAPPER="$GR/wrapper.sh" \
    AI_REVIEW_QUARANTINE_DIR="$TMP/state" \
    PATH="$TMP/bin:$PATH" \
    FAKE_AGY_VERSION=1.0.1 \
    "$SCRIPT" pin-bump-qualify antigravity --assert-pin-only 1.0.0 1.0.1 2>&1)"; PB_RC=$?
[ "$PB_RC" -ne 0 ] && printf '%s' "$PB_OUT" | grep -q 'since the commit that set the previous policy pin' \
  && ok "a committed wrapper edit is refused by the cheap lane" \
  || { bad "a committed wrapper edit is refused by the cheap lane"; printf '%s\n' "$PB_OUT"; }

# 15. The same shape with an UNCHANGED wrapper is a genuine pin bump and is
#     accepted — the refusals above are about wrapper identity, not about git.
GR2="$TMP/git-proof-ok"
rm -rf "$GR2"; mkdir -p "$GR2"
git -C "$GR2" init -q; git -C "$GR2" config user.name Test; git -C "$GR2" config user.email t@example.com
cat > "$GR2/wrapper.sh" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = --version ]; then printf 'fakeagy 1.0.0 (abc) [stable]\n'; exit 0; fi
echo health ok
EOF
chmod +x "$GR2/wrapper.sh"
cat > "$GR2/policy.json" <<'EOF'
{"schema_version":1,"providers":{"antigravity":{"command":"fakeagy","supported_version":"1.0.0","version_match":"minimum","qualified_on":"2026-09-03","exact_install_command":null,"notes":"fixture"}}}
EOF
git -C "$GR2" add wrapper.sh policy.json && git -C "$GR2" commit -qm init
jq '.providers.antigravity.supported_version = "1.0.1"' "$GR2/policy.json" > "$GR2/policy.json.new" && mv "$GR2/policy.json.new" "$GR2/policy.json"
PB_OUT="$(env AI_PROVIDER_VERSIONS_FILE="$GR2/policy.json" \
    AI_PROVIDER_VERSION_BIN="$ROOT/bin/ai-provider-version" \
    AI_REVIEW_ANTIGRAVITY_WRAPPER="$GR2/wrapper.sh" \
    AI_REVIEW_QUARANTINE_DIR="$TMP/state" \
    PATH="$TMP/bin:$PATH" \
    FAKE_AGY_VERSION=1.0.1 \
    "$SCRIPT" pin-bump-qualify antigravity --assert-pin-only 1.0.0 1.0.1 2>&1)"; PB_RC=$?
[ "$PB_RC" -eq 0 ] && printf '%s' "$PB_OUT" | grep -q 'PASS pin-bump-qualify provider=antigravity' \
  && ok "an unmodified wrapper with a pin-only policy edit is accepted" \
  || { bad "an unmodified wrapper with a pin-only policy edit is accepted"; printf '%s\n' "$PB_OUT"; }

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]

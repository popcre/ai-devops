#!/usr/bin/env bash
# Offline test for tools/ci/codex-auth-keepfresh.py (#3873): a fake codex stands
# in for the sign-in server. Two jobs at once must spend the refresh token once.
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
script="$root/tools/ci/codex-auth-keepfresh.py"
if ! python3 -c 'import fcntl' 2>/dev/null; then echo "PASS: codex keep-fresh is Linux-only; skipped here"; exit 0; fi
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/home"
export CODEX_HOME="$tmp/home" CALLS="$tmp/calls" PATH="$tmp/bin:$PATH"

sign_in() { # hours-from-now
  python3 - "$CODEX_HOME/auth.json" "$1" <<'PY'
import base64, json, sys, time
claims = base64.urlsafe_b64encode(json.dumps({"exp": time.time() + float(sys.argv[2]) * 3600}).encode()).decode().rstrip("=")
json.dump({"tokens": {"access_token": "x." + claims + ".y"}}, open(sys.argv[1], "w"))
PY
}
export -f sign_in

cat > "$tmp/bin/codex" <<'CODEX'
#!/usr/bin/env bash
[ "$1" = app-server ] || exit 2
# Stuck case: like the real launcher, a child keeps the output open.
[ "${FAKE_HANG:-0}" = 1 ] && { sleep 60 & wait; exit 0; }
while IFS= read -r line; do
  case "$line" in
    *account/read*)
      echo call >> "$CALLS"
      sleep 1
      [ "${FAKE_REJECT:-0}" = 1 ] || sign_in 240
      echo '{"id":2,"result":{}}' ;;
  esac
done
CODEX
chmod +x "$tmp/bin/codex"

fail=0
check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; fail=1; fi; }
calls() { [ -f "$CALLS" ] && wc -l < "$CALLS" || echo 0; }

sign_in 100; python3 "$script" > "$tmp/out"; rc=$?
check "a sign-in with days left is not refreshed" '[ $rc = 0 ] && [ "$(calls)" -eq 0 ]'

sign_in 2
python3 "$script" > "$tmp/one" & a=$!
python3 "$script" > "$tmp/two" & b=$!
wait $a; ra=$?; wait $b; rb=$?
check "two jobs at once refresh exactly once" '[ $ra = 0 ] && [ $rb = 0 ] && [ "$(calls)" -eq 1 ]'
check "both see a fresh sign-in" 'grep -q "more hours" "$tmp/one" && grep -q "more hours" "$tmp/two"'

rm -f "$CALLS"; sign_in -1; FAKE_REJECT=1 python3 "$script" > "$tmp/out"; rc=$?
check "a rejected refresh fails and says not to copy sign-ins" '[ $rc = 1 ] && grep -q "rename that file first" "$tmp/out"'
check "output never carries the token" '! grep -q "x\.ey" "$tmp/out" "$tmp/one" "$tmp/two"'

sign_in -1; started=$SECONDS
FAKE_HANG=1 python3 - "$script" > "$tmp/out" <<'PY'
import runpy, sys
m = runpy.run_path(sys.argv[1], run_name="keepfresh")
m["ask_codex_to_refresh"].__defaults__ = (2,)
sys.exit(m["main"]())
PY
rc=$?
check "a stuck refresh is ended with its child and frees the lock" '[ $rc = 1 ] && [ $((SECONDS - started)) -lt 30 ]'

rm -f "$CODEX_HOME/auth.json" "$CALLS"; python3 "$script" > "$tmp/out"; rc=$?
check "no sign-in file is left alone" '[ $rc = 0 ] && [ "$(calls)" -eq 0 ]'

[ "$fail" = 0 ] && echo "PASS: codex keep-fresh" || exit 1

#!/usr/bin/env bash
# Exercise the host-side scripts with a temporary runner and no GitHub access.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 -B "$ROOT/tests/test_edge_wake.py"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" CALLS="$tmp/calls" NOW=1800000000 EXTRA_BUSY=
export CI_LISTENER=1 CI_WORKER=0
export EDGE_DEV4_RUNNERS="$tmp/runners" EDGE_DEV4_STATE_DIR="$tmp/state"
mkdir -p "$tmp/tools/ci" "$tmp/tools/lib" "$tmp/bin" "$HOME"
cp "$ROOT"/tools/ci/{edge-dev4-heartbeat,install-edge-dev4-runner}.sh "$tmp/tools/ci/"
cp "$ROOT/tools/lib/path-identity.sh" "$tmp/tools/lib/"
export PATH="$tmp/bin:$PATH"
# Use fixture accounts before any installer call, including on a ci-test runner.
export TEST_RUNNER_USER=ai
cat > "$tmp/bin/id" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  -un) echo "$TEST_RUNNER_USER" ;;
  -u) echo 1800 ;;
  -Gn) echo "${TEST_RUNNER_GROUPS:-ci-test}" ;;
  *) exit 1 ;;
esac
EOF
cat > "$tmp/bin/ai-gh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$CALLS"
case "$1" in
  variable) [[ "$5" != "${FAIL_REPO:-}" ]] ;;
  api) echo fixture-token ;;
  *) exit 2 ;;
esac
EOF
cat > "$tmp/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$CALLS.systemctl"
[[ "${*: -1}" != offline.service ]]
EOF
cat > "$tmp/bin/pgrep" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == -u && "$3" == -f ]] || exit 2
pattern='/bin([.][^/ ]+)?/Runner'
if [[ "$2" == ci-test ]]; then
  [[ "$4" == "^/home/ci-test/moved$pattern[.]Listener run( |$)" && "$CI_LISTENER" == 1 ]] ||
    [[ "$4" == "^/home/ci-test/moved$pattern[.]Worker( |$)" && "$CI_WORKER" == 1 ]]
  exit
fi
[[ "$2" == ai ]] || exit 2
for d in busy $EXTRA_BUSY; do
  [[ "$4" == "^${HOME//./[.]}/$d$pattern[.]Worker( |$)" ]] && exit 0
done
exit 1
EOF
printf '%s\n' '#!/bin/sh' 'echo "$NOW"' > "$tmp/bin/date"
printf '%s\n' '#!/bin/sh' 'exit 99' > "$tmp/bin/gh"
chmod +x "$tmp/bin/"*
printf '%s\n' '# repo folder unit' > "$EDGE_DEV4_RUNNERS"
printf '%s\t%s\t%s\n' o/a '~/idle' idle.service o/b '~/busy' busy.service o/c '~/off' offline.service o/d '~/spare' idle.service >> "$EDGE_DEV4_RUNNERS"
printf '%s\t%s\t%s\n' o/e /home/ci-test/moved moved.service >> "$EDGE_DEV4_RUNNERS"
heartbeat() { bash "$tmp/tools/ci/edge-dev4-heartbeat.sh"; }
remote="$tmp/remote.git"; git init -q --bare "$remote"
export EDGE_DEV4_STATUS_REMOTE="$remote"
REF=refs/runner-status/edge-dev4
tip() { git -C "$remote" rev-parse -q --verify "$REF" || true; }
shown() { git -C "$remote" show "$REF:edge-dev4.tsv"; }
heartbeat
diff -u - <(shown) <<EOF
o/a	online,idle,$NOW
o/b	online,busy,$NOW
o/c	offline,busy,$NOW
o/d	online,idle,$NOW
o/e	online,idle,$NOW
EOF
[[ ! -s "$CALLS" ]]   # no ai-gh call at all
if grep -Fq moved.service "$CALLS.systemctl"; then exit 1; fi
first="$(tip)"
NOW=$((NOW + 119)); heartbeat
[[ "$(tip)" == "$first" ]]   # unchanged state inside REFRESH: no push
EXTRA_BUSY="idle off"; heartbeat          # 3 routed jobs: cap turns idle o/d busy, pushed at once
shown | grep -Fxq "o/d	online,busy,$NOW"
EXTRA_BUSY=
NOW=$((NOW + 1)); heartbeat   # back to idle: pushed
shown | grep -Fxq "o/a	online,idle,$NOW"
EXTRA_BUSY="idle off"   # a change to publish, while pushes fail
EDGE_DEV4_STATUS_REMOTE="$tmp/missing.git" heartbeat 2>/dev/null && exit 1
[[ "$(cat "$EDGE_DEV4_STATE_DIR/backoff")" == "1 $((NOW + 60))" ]]
before="$(tip)"; NOW=$((NOW + 59)); heartbeat
[[ "$(tip)" == "$before" ]]   # inside back-off: nothing tried
NOW=$((NOW + 1)); EDGE_DEV4_STATUS_REMOTE="$tmp/missing.git" heartbeat 2>/dev/null && exit 1
[[ "$(cat "$EDGE_DEV4_STATE_DIR/backoff")" == "2 $((NOW + 120))" ]]
NOW=$((NOW + 120)); heartbeat
[[ ! -e "$EDGE_DEV4_STATE_DIR/backoff" ]]
shown | grep -Fxq "o/d	online,busy,$NOW"
[[ "$(git -C "$remote" rev-list --count "$REF")" -eq 1 ]]   # parentless note
EXTRA_BUSY=
CI_WORKER=1 heartbeat
shown | grep -Fxq "o/e	online,busy,$NOW"
CI_LISTENER=0 heartbeat
shown | grep -Fxq "o/e	offline,busy,$NOW"

export EDGE_DEV4_RUNNER_TEMPLATE="$tmp/template"
mkdir -p "$EDGE_DEV4_RUNNER_TEMPLATE"
touch "$EDGE_DEV4_RUNNER_TEMPLATE"/{.credentials,.credentials_rsaparams,.credentials_migrated,run.sh}
cat > "$EDGE_DEV4_RUNNER_TEMPLATE/config.sh" <<'EOF'
#!/usr/bin/env bash
set -eu
[[ "$ACTIONS_RUNNER_INPUT_TOKEN" == fixture-token ]]
expected="--unattended --url https://github.com/o/a --name ${TEST_RUNNER_NAME:-edge-dev4-linux} --labels custom --work _work"
[[ "${TEST_RUNNER_USER:-ai}" == ci-test ]] || expected+=' --replace'
[[ "$*" == "$expected" ]]
touch .runner
EOF
chmod +x "$EDGE_DEV4_RUNNER_TEMPLATE/config.sh"
: > "$CALLS"
installer="$tmp/tools/ci/install-edge-dev4-runner.sh"
bash "$installer" o/a custom
bash "$installer" o/a custom
[[ "$(cat "$CALLS")" == 'api -X POST repos/o/a/actions/runners/registration-token --jq .token' ]]
dir="$HOME/actions-runners/actions-runner-o-a"
[[ -f "$dir/run.sh" && -f "$dir/.runner" ]]
if compgen -G "$dir/.credentials*" >/dev/null; then exit 1; fi
unit="$HOME/.config/systemd/user/actions-runner-o-a.service"
grep -Fxq "WorkingDirectory=$dir" "$unit"
grep -Fxq "ExecStart=$dir/run.sh" "$unit"
grep -Fxq -- '--user enable --now actions-runner-o-a.service' "$CALLS.systemctl"
if grep -Fq DOCKER_HOST "$unit"; then exit 1; fi

if bash "$installer" --user missing o/a custom > "$tmp/wrong-user" 2>&1; then exit 1; fi
grep -Fq 'selected non-root account (missing)' "$tmp/wrong-user"
if bash "$installer" --rootless-docker o/a custom > "$tmp/wrong-docker-user" 2>&1; then exit 1; fi
grep -Fq 'requires the ci-test account' "$tmp/wrong-docker-user"

cat > "$tmp/bin/getent" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == 'passwd ci-test' ]] || exit 1
printf 'ci-test:x:1800:1800::%s:/bin/bash\n' "$TEST_RUNNER_HOME"
EOF
chmod +x "$tmp/bin/getent"
export TEST_RUNNER_USER=ci-test TEST_RUNNER_HOME="$tmp/ci-home"
mkdir "$TEST_RUNNER_HOME"
: > "$CALLS"
if bash "$installer" --user ci-test o/a custom > "$tmp/wrong-home" 2>&1; then exit 1; fi
grep -Fq 'must use its own home' "$tmp/wrong-home"
export HOME="$TEST_RUNNER_HOME"
if TEST_RUNNER_GROUPS='ci-test docker' bash "$installer" --user ci-test o/a custom > "$tmp/wrong-group" 2>&1; then exit 1; fi
grep -Fq 'no privileged groups' "$tmp/wrong-group"
# The fixture's identity is mocked, so its access checks must not depend on
# the real CI user's permissions or the presence of WSL mounts on the host.
test() {
  case "${2:-}" in
    /home/ai|/var/run/docker.sock|/mnt/c|/mnt/d) [[ "$2" == "${TEST_ACCESSIBLE_PATH:-}" ]] ;;
    *) builtin test "$@" ;;
  esac
}
grep() {
  if [[ "${*: -1}" == /proc/sys/fs/binfmt_misc/WSLInterop ]]; then
    [[ "${TEST_WINDOWS_INTEROP:-}" == enabled ]]
  else
    command grep "$@"
  fi
}
export -f test grep
if TEST_ACCESSIBLE_PATH=/home/ai bash "$installer" --user ci-test o/a custom > "$tmp/sign-in-home" 2>&1; then exit 1; fi
grep -Fq 'can access the sign-in home' "$tmp/sign-in-home"
if TEST_ACCESSIBLE_PATH=/mnt/c bash "$installer" --user ci-test o/a custom > "$tmp/windows-drive" 2>&1; then exit 1; fi
grep -Fq 'requires isolation from Windows drives and Windows process launch' "$tmp/windows-drive"
if TEST_WINDOWS_INTEROP=enabled bash "$installer" --user ci-test o/a custom > "$tmp/interop" 2>&1; then exit 1; fi
grep -Fq 'requires isolation from Windows drives and Windows process launch' "$tmp/interop"
if bash "$installer" --user ci-test o/a custom </dev/null > "$tmp/no-token" 2>&1; then exit 1; fi
grep -Fq 'registration token to ci-test on standard input' "$tmp/no-token"
bash "$installer" --user ci-test --rootless-docker o/a custom <<< fixture-token
unit="$HOME/.config/systemd/user/actions-runner-o-a.service"
grep -Fxq 'Environment=DOCKER_HOST=unix://%t/docker.sock' "$unit"
grep -Fxq 'Requires=docker.service' "$unit"
grep -Fxq "WorkingDirectory=$HOME/actions-runners/actions-runner-o-a" "$unit"
EDGE_DEV4_RUNNER_USER=ci-test bash "$installer" o/a custom </dev/null
if grep -Fq DOCKER_HOST "$unit"; then exit 1; fi
[[ ! -s "$CALLS" ]]
for instance in 1 2; do
  TEST_RUNNER_NAME="edge-dev4-citest-o-a-$instance" \
    bash "$installer" --user ci-test --instance "$instance" --rootless-docker o/a custom <<< fixture-token
  unit="$HOME/.config/systemd/user/actions-runner-o-a-$instance.service"
  dir="$HOME/actions-runners/actions-runner-o-a-$instance"
  [[ -f "$dir/.runner" ]]
  grep -Fxq "WorkingDirectory=$dir" "$unit"
  grep -Fxq 'Requires=docker.service' "$unit"
  bash "$installer" --user ci-test --instance "$instance" --rootless-docker o/a custom </dev/null
done
if bash "$installer" --user ci-test --instance '../2' o/a custom >/dev/null 2>&1; then exit 1; fi
echo 'PASS test-ci-edge-dev4-host'

#!/usr/bin/env bash
# Regression test for tools/ci/edge-dev4-route.sh, the reusable router that
# sends a job to edge-dev4 only when its heartbeat proves the runner online and
# idle, and to GitHub-hosted in every other case (owner request 2026-11-03).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
R="$ROOT/tools/ci/edge-dev4-route.sh"
fail=0
SH='["self-hosted","Linux","X64","ai-devops-linux"]'
check() { # label expected env...
  local label="$1" want="$2"; shift 2
  local got; got="$(env -i PATH="$PATH" NOW=1800000000 REPOSITORY=o/r "$@" bash "$R" 2>/dev/null)"
  if [ "$got" = "$want" ]; then printf '  ok   %s\n' "$label"; else printf '  FAIL %s: got %s want %s\n' "$label" "$got" "$want" >&2; fail=1; fi
}
check 'fresh idle heartbeat routes to edge-dev4' "$SH" EVENT_NAME=push HEARTBEAT=online,idle,1799999900
for event in merge_group workflow_dispatch; do
  check "$event routes to edge-dev4" "$SH" EVENT_NAME="$event" HEARTBEAT=online,idle,1799999900
done
for event in workflow_run issue_comment repository_dispatch unknown ''; do
  check "unsupported event '$event' stays hosted" '"ubuntu-24.04"' EVENT_NAME="$event" HEAD_REPO=o/r HEARTBEAT=online,idle,1799999900
done
check 'same-repo pull request routes to edge-dev4' "$SH" EVENT_NAME=pull_request HEAD_REPO=o/r HEARTBEAT=online,idle,1799999900
check 'fork pull request stays hosted' '"ubuntu-24.04"' EVENT_NAME=pull_request HEAD_REPO=f/r HEARTBEAT=online,idle,1799999900
check 'pull request with no head repo stays hosted' '"ubuntu-24.04"' EVENT_NAME=pull_request HEARTBEAT=online,idle,1799999900
check 'pull_request_target stays hosted' '"ubuntu-24.04"' EVENT_NAME=pull_request_target HEAD_REPO=o/r HEARTBEAT=online,idle,1799999900
check 'busy runner stays hosted' '"ubuntu-24.04"' EVENT_NAME=push HEARTBEAT=online,busy,1799999900
check 'offline runner stays hosted' '"ubuntu-24.04"' EVENT_NAME=push HEARTBEAT=offline,idle,1799999900
check 'stale heartbeat stays hosted' '"ubuntu-24.04"' EVENT_NAME=push HEARTBEAT=online,idle,1799999000
check 'missing heartbeat stays hosted' '"ubuntu-24.04"' EVENT_NAME=push
check 'malformed heartbeat stays hosted' '"ubuntu-24.04"' EVENT_NAME=push 'HEARTBEAT=online,idle,abc'
check 'custom fallback is honored' '"ubuntu-22.04"' EVENT_NAME=push FALLBACK=ubuntu-22.04
check 'custom labels are honored' '["self-hosted","edge-dev4"]' EVENT_NAME=push HEARTBEAT=online,idle,1799999900 'SELF_HOSTED=["self-hosted","edge-dev4"]'
check 'labels without self-hosted stay hosted' '"ubuntu-24.04"' EVENT_NAME=push HEARTBEAT=online,idle,1799999900 'SELF_HOSTED=["ubuntu-24.04"]'
check 'non-array labels stay hosted' '"ubuntu-24.04"' EVENT_NAME=push HEARTBEAT=online,idle,1799999900 'SELF_HOSTED=nope'
# Shared note (#2346): one well-formed line for the repository wins; a damaged
# note falls back to the HEARTBEAT input; fork and pull_request_target ignore it.
N="$(mktemp -d)"; trap 'rm -rf "$N"' EXIT
note() { local f="$N/$1"; shift; printf "$@" > "$f"; printf '%s' "HEARTBEAT_FILE=$f"; }
T=$'\t'
good="$(note good 'x/y\tonline,busy,1799999900\no/r\tonline,idle,1799999900\n')"
check 'shared note routes to edge-dev4' "$SH" EVENT_NAME=push "$good"
check 'no shared note uses repository variable' "$SH" EVENT_NAME=push HEARTBEAT_FILE="$N/missing" HEARTBEAT=online,idle,1799999900
head -c 70000 /dev/zero | tr '\0' 'x' > "$N/big"; printf 'o/r\tonline,idle,1799999900\n' >> "$N/big"
check 'oversized shared note is ignored' '"ubuntu-24.04"' EVENT_NAME=push HEARTBEAT_FILE="$N/big"
check 'shared note without this repository falls back' "$SH" EVENT_NAME=push "$(note none 'x/y\tonline,idle,1799999900\n')" HEARTBEAT=online,idle,1799999900
check 'duplicate repository lines are ignored' '"ubuntu-24.04"' EVENT_NAME=push "$(note dup 'o/r\tonline,idle,1799999900\no/r\tonline,idle,1799999900\n')"
check 'empty lines in shared note are skipped' "$SH" EVENT_NAME=push "$(note empty '\n\no/r\tonline,idle,1799999900\n\n')"
check 'repository match is case-sensitive' '"ubuntu-24.04"' EVENT_NAME=push "$(note case 'O/R\tonline,idle,1799999900\n')"
check 'repository prefix does not match' '"ubuntu-24.04"' EVENT_NAME=push "$(note prefix 'o/r2\tonline,idle,1799999900\n')"
check 'malformed shared note line falls back' '"ubuntu-24.04"' EVENT_NAME=push "$(note bad1 'o/r\tonline,idle,abc\n')"
check 'extra fields in shared note line fall back' '"ubuntu-24.04"' EVENT_NAME=push "$(note bad2 'o/r\tonline,idle,1799999900\tx\n')"
check 'corrupt shared note with fresh variable uses variable' "$SH" EVENT_NAME=push "$(note bad3 'o/r\tonline, idle,1799999900\n')" HEARTBEAT=online,idle,1799999900
check 'corrupt shared note with stale variable stays hosted' '"ubuntu-24.04"' EVENT_NAME=push "$(note bad4 'o/r\tnope\n')" HEARTBEAT=online,idle,1799999000
check 'stale shared note stays hosted' '"ubuntu-24.04"' EVENT_NAME=push "$(note stale 'o/r\tonline,idle,1799999000\n')" HEARTBEAT=online,idle,1799999900
check 'future shared note stays hosted' '"ubuntu-24.04"' EVENT_NAME=push "$(note future 'o/r\tonline,idle,1800000100\n')"
check 'CRLF shared note is accepted' "$SH" EVENT_NAME=push "$(note crlf 'o/r\tonline,idle,1799999900\r\n')"
check 'busy shared note stays hosted' '"ubuntu-24.04"' EVENT_NAME=push "$(note busy 'o/r\tonline,busy,1799999900\n')" HEARTBEAT=online,idle,1799999900
check 'fork pull request ignores shared note' '"ubuntu-24.04"' EVENT_NAME=pull_request HEAD_REPO=f/r "$good"
check 'pull_request_target ignores shared note' '"ubuntu-24.04"' EVENT_NAME=pull_request_target HEAD_REPO=o/r "$good"
check 'same-repository pull request routes the same by note' "$SH" EVENT_NAME=pull_request HEAD_REPO=o/r "$good"

[ "$fail" -eq 0 ] && echo 'PASS test-ci-edge-dev4-route' || exit 1

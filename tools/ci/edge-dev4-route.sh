#!/usr/bin/env bash
# Host: edge-dev4 (Windows; the former edge-dev3), this runs in its WSL Ubuntu.
# docs/deployment.md#host-history
# Picks a job's runner for .github/workflows/edge-dev4-route.yml (owner request
# 2026-11-03: every repository's CI runs on edge-dev4 first and free
# GitHub-hosted runners as fallback, so nothing waits on one machine).
#
# Prints a JSON runs-on value. It is the self-hosted label list only when the
# calling repository's edge-dev4 runner is proven online and idle by a fresh
# heartbeat ("<online|offline>,<idle|busy>,<unix-seconds>", written by
# tools/ci/edge-dev4-heartbeat.sh on the host). Every other outcome - fork pull
# request, pull_request_target, missing, malformed or stale heartbeat, busy or
# offline runner, bad labels - prints the hosted fallback. It never exits
# non-zero for a routing reason.
#
# The heartbeat value comes from the shared note HEARTBEAT_FILE (lines
# "owner/repo<TAB>value", fetched by the workflow from
# refs/runner-status/edge-dev4; #2346) when the note holds exactly one
# well-formed line for REPOSITORY. Such a line is authoritative even when it is
# stale, busy or offline. A damaged note (missing, oversized, no line,
# duplicate or malformed line) is ignored and the HEARTBEAT input (the old
# repository variable) is used instead.
#
# Inputs (environment): EVENT_NAME, HEAD_REPO, REPOSITORY, HEARTBEAT,
# HEARTBEAT_FILE (optional), FALLBACK (default ubuntu-24.04), SELF_HOSTED
# (JSON array), NOW (optional).
set -uo pipefail
MAX_AGE=330
PATTERN='^(online|offline),(idle|busy),([0-9]{9,11})$'
fallback="${FALLBACK:-ubuntu-24.04}"
labels="${SELF_HOSTED:-[\"self-hosted\",\"Linux\",\"X64\",\"ai-devops-linux\"]}"
now="${NOW:-$(date +%s)}"
source='repository variable'
hosted() { printf '%s\n' "$(jq -cn --arg l "$fallback" '$l')"; printf 'reason: %s (%s)\n' "$1" "$source" >&2; exit 0; }

case "${EVENT_NAME:-}" in
  push|merge_group|workflow_dispatch) ;;
  pull_request) [ -n "${REPOSITORY:-}" ] && [ "${HEAD_REPO:-}" = "$REPOSITORY" ] || hosted 'pull request origin is not the calling repository' ;;
  *) hosted 'event is not allowed on self-hosted' ;;
esac
note="${HEARTBEAT_FILE:-}"
if [ -n "$note" ] && [ -f "$note" ] && [ -r "$note" ] && [ "$(wc -c < "$note")" -le 65536 ]; then
  tab=$'\t'; found=0; value=''
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    [ -n "$line" ] || continue
    case "$line" in *"$tab"*) ;; *) continue ;; esac
    [ "${line%%"$tab"*}" = "${REPOSITORY:-}" ] || continue
    found=$((found + 1)); value="${line#*"$tab"}"
  done < "$note"
  if [ "$found" -eq 1 ] && [[ "$value" =~ $PATTERN ]]; then HEARTBEAT="$value"; source='shared note'; fi
fi
if ! [[ "${HEARTBEAT:-}" =~ $PATTERN ]]; then hosted 'no valid runner heartbeat'; fi
state="${BASH_REMATCH[1]}"; work="${BASH_REMATCH[2]}"; stamp="${BASH_REMATCH[3]}"
age=$(( now - stamp ))
{ [ "$age" -le "$MAX_AGE" ] && [ "$age" -ge -60 ]; } || hosted "heartbeat is stale (${age}s old)"
[ "$state" = online ] || hosted 'runner offline'
[ "$work" = idle ] || hosted 'runner busy'
out="$(jq -c 'if type == "array" and length > 0 and all(.[]; type == "string") and (index("self-hosted") != null) then . else error("bad") end' <<<"$labels" 2>/dev/null)" || hosted 'self-hosted labels are not a valid array'
printf '%s\n' "$out"
printf 'reason: runner online and idle (heartbeat %ss old, %s)\n' "$age" "$source" >&2

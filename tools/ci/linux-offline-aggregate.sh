#!/usr/bin/env bash
# Close the sectioned offline Bash lane into the stable linux-offline context.
# Fails closed unless every section succeeded and the declared balanced
# sections reconstitute the expected inventory exactly once.
#
# Without --changed-since the expected inventory is the complete suite.
# With --changed-since (issue #805) the expected inventory is only the suites
# the change can break; a justified empty selection is a pass, not a gap.
#
# When the sections did not all succeed, each section's own conclusion is read
# from this run's jobs, so a section that ran out of time is reported as
# `timed out` with the suite it was in, never as a failed test (#3985). The
# lane still fails either way; `outcome` (failure, timed_out or cancelled) goes
# to the job outputs for the reporters.
set -uo pipefail

SHARD_RESULT=''
SHARD_TOTAL=''
CHANGED_SINCE=''
while [ $# -gt 0 ]; do
  case "$1" in
    --changed-since)
      [ $# -ge 2 ] || { echo 'linux-offline-aggregate: --changed-since needs a git ref.' >&2; exit 2; }
      CHANGED_SINCE="$2"; shift 2 ;;
    *)
      if [ -z "$SHARD_RESULT" ]; then SHARD_RESULT="$1"
      elif [ -z "$SHARD_TOTAL" ]; then SHARD_TOTAL="$1"
      else
        echo 'linux-offline-aggregate: unexpected argument.' >&2
        exit 2
      fi
      shift ;;
  esac
done

[ -n "$SHARD_RESULT" ] && [ -n "$SHARD_TOTAL" ] || {
  echo 'linux-offline-aggregate: section-result and section-count are required.' >&2
  exit 2
}
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
RUNNER="${AI_LINUX_OFFLINE_TEST_ALL:-$ROOT/tests/test-all.sh}"

printf 'linux-offline: sections=%s count=%s changed-since=%s\n' \
  "$SHARD_RESULT" "$SHARD_TOTAL" "${CHANGED_SINCE:-none}"
case "$SHARD_TOTAL" in ''|*[!0-9]*|0) echo 'linux-offline-aggregate: section count must be a positive integer.' >&2; exit 2 ;; esac

# explain_sections: one line per section that did not succeed, then the outcome.
# GitHub ends a job at its time limit with the conclusion `cancelled`, so a
# cancelled section that used its whole limit is a timeout.
explain_sections() {
  local jobs id name conclusion spent suite outcome=''
  jobs="$(gh api --paginate "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/attempts/${GITHUB_RUN_ATTEMPT:-1}/jobs?per_page=100" 2>/dev/null |
    jq -r '.jobs[] | select(.name | startswith("linux-offline-shard")) | select(.conclusion != "success" and .conclusion != "skipped")
      | [.id, .name, (.conclusion // "unknown"),
         (try ((((.completed_at | fromdateiso8601) - (.started_at | fromdateiso8601)) / 60) | floor) catch 0)] | @tsv' 2>/dev/null |
    tr -d '\r')" || jobs=''
  [ -n "$jobs" ] || return 1
  while IFS=$'\t' read -r id name conclusion spent; do
    if [ "$conclusion" = cancelled ] && [ "$spent" -ge "${SECTION_LIMIT_MINUTES:-30}" ]; then conclusion=timed_out; fi
    case "$conclusion" in
      timed_out)
        # Newer gh refuses a log with colour codes unless told; older gh does not know the flag.
        suite="$({ gh api --allow-escape-sequences "repos/$GITHUB_REPOSITORY/actions/jobs/$id/logs" ||
            gh api "repos/$GITHUB_REPOSITORY/actions/jobs/$id/logs"; } 2>/dev/null |
          sed -n 's/.*===== BASH \(\[section [^]]*\] \)\{0,1\}\(test-[^ ]*\) .*=====.*/\2/p' | tail -1)" || suite=''
        printf 'linux-offline: %s timed out after %s minutes; last suite started: %s. This is not a failed test.\n' \
          "$name" "$spent" "${suite:-not recorded}" >&2
        [ "$outcome" = failure ] || outcome=timed_out ;;
      cancelled)
        printf 'linux-offline: %s was cancelled after %s minutes. This is not a failed test.\n' "$name" "$spent" >&2
        [ -n "$outcome" ] || outcome=cancelled ;;
      *)
        printf 'linux-offline: %s failed (%s).\n' "$name" "$conclusion" >&2
        outcome=failure ;;
    esac
  done <<< "$jobs"
  [ -z "${GITHUB_OUTPUT:-}" ] || printf 'outcome=%s\n' "$outcome" >> "$GITHUB_OUTPUT"
}

[ "$SHARD_RESULT" = success ] || {
  if [ -n "${GH_TOKEN:-}" ] && [ -n "${GITHUB_RUN_ID:-}" ]; then
    explain_sections || echo 'linux-offline: the sections own results could not be read.' >&2
  fi
  printf 'linux-offline: sections reported %s; failing closed.\n' "${SHARD_RESULT:-nothing}" >&2
  exit 1
}

selection_args=()
if [ -n "$CHANGED_SINCE" ]; then
  selection_args=(--changed-since "$CHANGED_SINCE")
fi

# Expected inventory: the complete suite, or the affected subset on a PR.
all="$(bash "$RUNNER" ${selection_args[@]+"${selection_args[@]}"} --list)" || {
  echo 'linux-offline: could not list the expected inventory; failing closed.' >&2
  exit 1
}
all="$(printf '%s\n' "$all" | grep '^test-' | LC_ALL=C sort)"

sections=''
for ((i = 1; i <= SHARD_TOTAL; i++)); do
  part="$(bash "$RUNNER" ${selection_args[@]+"${selection_args[@]}"} --balanced --shard "$i/$SHARD_TOTAL" --list)" || {
    printf 'linux-offline: section %s of %s could not be listed; failing closed.\n' "$i" "$SHARD_TOTAL" >&2
    exit 1
  }
  sections+="$(printf '%s\n' "$part" | grep '^test-')"$'\n'
done
sections="$(printf '%s' "$sections" | grep '^test-' | LC_ALL=C sort)"

if [ -z "$all" ]; then
  [ -z "$sections" ] || {
    echo 'linux-offline: sections ran suites outside the empty selection; failing closed.' >&2
    exit 1
  }
  printf 'linux-offline: all %s sections passed; empty selection justified.\n' "$SHARD_TOTAL"
  exit 0
fi

[ -n "$sections" ] && [ "$all" = "$sections" ] || {
  echo 'linux-offline: the sections do not run every expected suite exactly once; failing closed.' >&2
  exit 1
}
printf 'linux-offline: all %s sections passed; %s suites each ran exactly once.\n' \
  "$SHARD_TOTAL" "$(printf '%s\n' "$all" | wc -l | tr -d ' ')"

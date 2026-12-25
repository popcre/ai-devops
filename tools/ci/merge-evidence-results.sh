#!/usr/bin/env bash
# Turn the merge-group evidence job into results for report-scheduled-failure.sh.
# Three cases stay apart (#3985): results still pending change nothing, results
# missing after the merge and a genuine failure each get their own issue.
#
# Usage: merge-evidence-results.sh <job result> <state>
set -uo pipefail
result="${1:-}"; state="${2:-}"
case "$state" in
  verified) echo 'merge-evidence-missing=success merge-evidence-failed=success' ;;
  # Pending: the pull-request run reports itself. Superseded: the queue rebuilt
  # the group, and the new group carries its own check.
  pending|superseded) ;;
  failed) echo 'merge-evidence-failed=failure' ;;
  missing) echo 'merge-evidence-missing=failure' ;;
  # The job stopped before it could say: no evidence was produced.
  *) [ "$result" != failure ] || echo 'merge-evidence-missing=failure' ;;
esac

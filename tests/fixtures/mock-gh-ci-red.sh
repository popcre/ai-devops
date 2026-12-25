#!/usr/bin/env bash
# Mock gh for test-report-ci-red.sh. Logs every call; returns fixtures.
log="${GH_LOG:?}"
echo "gh $*" >> "$log"
case "$1 $2" in
  "api --paginate")
    if [[ "$3" == */jobs ]]; then
      printf '%s\n' "${GH_FIXTURE_JOBS:-}"
    elif [[ "$3" == */comments\?* ]]; then
      if [ -n "${GH_FIXTURE_COMMENTS:-}" ]; then
        printf '%s\n' "$GH_FIXTURE_COMMENTS"
      else
        jq -n --argjson n "${GH_FIXTURE_GREEN_COUNT:-0}" '[range($n) | {body: ("<!-- ci-red-green --> Green run: " + tostring)}]'
      fi
    elif [[ "$3" == *"labels=ci-red"* ]]; then
      if [ -n "${GH_LOOKUP_FAIL_ONCE:-}" ] && [ ! -e "$GH_LOOKUP_FAIL_ONCE" ]; then
        touch "$GH_LOOKUP_FAIL_ONCE"
        exit 1
      fi
      if [ -n "${GH_FIXTURE_ISSUES:-}" ]; then
        printf '%s\n' "$GH_FIXTURE_ISSUES"
      elif [ -n "${GH_FIXTURE_ISSUE:-}" ]; then
        jq -n --argjson number "$GH_FIXTURE_ISSUE" --arg job "${GH_FIXTURE_JOB:-linux-offline}" \
          --arg body "${GH_FIXTURE_BODY:-PR: https://github.com/o/r/pull/7}" \
          '[{number: $number, title: ("ci-red: " + $job), body: $body}]'
      else
        echo '[]'
      fi
    fi
    ;;
  "api repos/"*)
    if [ -n "${GH_FIXTURE_ISSUES:-}" ]; then
      jq -r --argjson number "${2##*/}" '.[] | select(.number == $number) | .body' <<< "$GH_FIXTURE_ISSUES"
    else
      printf '%s\n' "${GH_FIXTURE_BODY:-PR: https://github.com/o/r/pull/7
Head SHA: \`aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\`}"
    fi
    ;;
  "issue close")
    if [ "$3" = "${GH_FAIL_CLOSE:-}" ]; then
      exit 1
    fi
    ;;
  "issue edit")
    if [ -n "${GH_EDIT_BODY_FILE:-}" ]; then
      while [ "$#" -gt 1 ]; do
        if [ "$1" = --body ]; then
          printf '%s\n' "$2" > "$GH_EDIT_BODY_FILE"
          break
        fi
        shift
      done
    fi
    ;;
  "issue view")
    if [[ "$*" == *"--json state,number"* ]]; then
      if [ "${GH_FIXTURE_TRACKER_STATE:-OPEN}" = OPEN ]; then echo "$3"; fi
    elif [[ "$*" == *"--json state"* ]]; then
      echo "${GH_FIXTURE_TRACKER_STATE:-OPEN}"
    fi
    ;;
  "issue create")
    if [ -n "${GH_BODY_FILE:-}" ]; then
      while [ "$#" -gt 1 ]; do
        if [ "$1" = --body ]; then
          printf '%s\n' "$2" > "$GH_BODY_FILE"
          break
        fi
        shift
      done
    fi
    echo "#99"
    ;;
esac
exit 0

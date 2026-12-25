#!/usr/bin/env bash
# report-scheduled-failure.sh — open or update the scheduled verification
# incident, labeled with the action taxonomy (capacity/infra vs result).
#
# Capacity (timeout, kill, rate-limit) is not broken code. A `result` label
# means a real test outcome. Empty-verdict never lands here as `result`.
#
# A run in which every named job succeeded closes the open incident (#3985).
#
# Per-test mode (--per-test): one ci-red issue per failing test, shared by
# every PR that hits it (#3415). When the fixer source changes, a successor
# issue carries the "Seen on:" lines forward. Only a listed PR's
# green run counts, any new failure resets the streak, and three greens close
# it. Capacity failures produce none.
# The fixer also accepts ci-red (plan_ci-process-repair.md step 1.4).
#
# Usage:
#   report-scheduled-failure.sh --run-url URL --repo OWNER/NAME \
#     [--results "job=result job=result ..."] [--title TEXT] [--tracker NUMBER]
#   report-scheduled-failure.sh --run-url URL --repo OWNER/NAME \
#     --per-test [--results "job=conclusion ..."] \
#     [--pr-number N --head-sha SHA | --no-pr] [--event NAME]
#
# --no-pr is for scheduled sweeps that have no pull request (e.g. ghost-run-sweep,
# runner-label-scan): the issue is keyed on title plus the scheduled-source line.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=action-taxonomy.sh
. "$ROOT/tools/ci/action-taxonomy.sh"

die() { printf 'report-scheduled-failure: error: %s\n' "$*" >&2; exit 1; }

RUN_URL=""
REPO="${GITHUB_REPOSITORY:-}"
RESULTS=""
TITLE='Scheduled full verification is failing'
TRACKER=""
PER_TEST=0
PR_NUMBER=""
HEAD_SHA=""
NO_PR=0
EVENT_NAME="${GITHUB_EVENT_NAME:-}"
CI_RED_CAP="${CI_RED_CAP:-20}"
GREEN_MARK='<!-- ci-red-green -->'

while [ "$#" -gt 0 ]; do
  case "$1" in
    --run-url) [ "$#" -ge 2 ] || die '--run-url requires a value'; RUN_URL="$2"; shift 2 ;;
    --repo) [ "$#" -ge 2 ] || die '--repo requires a value'; REPO="$2"; shift 2 ;;
    --results) [ "$#" -ge 2 ] || die '--results requires a value'; RESULTS="$2"; shift 2 ;;
    --title) [ "$#" -ge 2 ] || die '--title requires a value'; TITLE="$2"; shift 2 ;;
    --tracker) [ "$#" -ge 2 ] || die '--tracker requires a value'; TRACKER="$2"; shift 2 ;;
    --per-test) PER_TEST=1; shift ;;
    --pr-number) [ "$#" -ge 2 ] || die '--pr-number requires a value'; PR_NUMBER="$2"; shift 2 ;;
    --head-sha) [ "$#" -ge 2 ] || die '--head-sha requires a value'; HEAD_SHA="$2"; shift 2 ;;
    --no-pr) NO_PR=1; shift ;;
    --event) [ "$#" -ge 2 ] || die '--event requires a value'; EVENT_NAME="$2"; shift 2 ;;
    *) die "unknown option: $1" ;;
  esac
done

[ -n "$RUN_URL" ] || die '--run-url is required'
[ -n "$REPO" ] || die '--repo is required'

# Collect job conclusions from the run when the caller did not pass --results.
# Each entry is "check-name=CONCLUSION".
if [ -z "$RESULTS" ]; then
  RESULTS="$(gh api --paginate "repos/$REPO/actions/runs/${RUN_URL##*/}/jobs" --jq '.jobs[] | select(.conclusion != null) | "\(.name)=\(.conclusion)"')"
else
  # Explicit summaries use whitespace-separated job IDs. API records use lines.
  RESULTS="$(printf '%s\n' "$RESULTS" | tr ' ' '\n')"
fi

# ── per-test mode (step 1.4) ──────────────────────────────────────────────
# One ci-red issue per failing test; capacity produces none; auto-close after
# three later green runs. Advisory: blocks nothing.
if [ "$PER_TEST" -eq 1 ]; then
  if [ "$NO_PR" -eq 1 ]; then
    [ -z "$PR_NUMBER$HEAD_SHA" ] || die '--no-pr cannot be combined with --pr-number or --head-sha'
    source_lines="Source: scheduled run (no pull request)"
    match_line="$source_lines"
  else
    [[ "$PR_NUMBER" =~ ^[1-9][0-9]*$ && "$HEAD_SHA" =~ ^[0-9a-f]{40}$ ]] ||
      die 'per-test reporting requires a valid PR number and full head SHA (or --no-pr)'
    pr_url="https://github.com/${REPO}/pull/${PR_NUMBER}"
    pr_line="PR: $pr_url"
    seen_line="Seen on: $pr_url"
    match_line="$pr_line"
    source_lines="$pr_line
Head SHA: \`$HEAD_SHA\`"
  fi

  # $2=any: a failure joins the open issue of any PR; otherwise only an issue
  # that lists this PR (or the scheduled source) matches.
  find_ci_red_issues() {
    gh api --paginate "repos/$REPO/issues?state=open&labels=ci-red&per_page=100" |
      jq -sr --arg title "ci-red: $1" --arg match "$match_line" --arg seen "${seen_line:-}" \
        --arg any "${2:-}" --arg prefix "PR: https://github.com/${REPO}/pull/" '
        [.[][] | select(.pull_request == null and .title == $title) |
          ((.body // "") | gsub("\r"; "") | split("\n")) as $lines |
          (if $lines | index($match) then 0
           elif $seen != "" and ($lines | index($seen)) then 1
           elif $any == "any" and $seen != "" and ($lines | any(startswith($prefix))) then 2
           else empty end) as $rank | {number, rank: $rank}] |
        sort_by(.rank, -.number) | .[].number'
  }

  # Merge the issue's PR list with this PR: every earlier source stays listed.
  seen_lines() {
    { printf '%s\n' "$1" | tr -d '\r' | sed -n "s#^PR: \(https://github.com/${REPO}/pull/[0-9][0-9]*\)\$#Seen on: \1#p; /^Seen on: /p"
      printf '%s\n' "$seen_line"; } | awk 'NF && !seen[$0]++'
  }

  green_count() {
    gh api --paginate "repos/$REPO/issues/$1/comments?per_page=100" |
      jq -s --arg green "$GREEN_MARK Green run: " '
        reduce (.[][] | .body) as $body
          ({}; if ($body | startswith("CI red: ")) then {}
               elif ($body | startswith($green)) then .[$body] = true
               else . end) | length'
  }

  ci_red_failed() {
    printf 'report-scheduled-failure: %s: %s\n' "$job" "$1" >&2
    report_failed=1
  }

  label_ready=0
  opened=0
  report_failed=0
  # Accept space- or newline-separated name=conclusion pairs. Split safely.
  while IFS= read -r entry; do
    case "$entry" in
      *=*) ;;
      *) continue ;;
    esac
    job="${entry%=*}"
    conclusion="${entry##*=}"
    if [[ -z "$job" || "$job" =~ [[:cntrl:]] ]]; then
      ci_red_failed 'invalid job name'
      continue
    fi

    # Green tracking: a success closes ci-red issues after three greens.
    case "$conclusion" in
      success)
        if ! green_issues="$(find_ci_red_issues "$job" listed)"; then
          ci_red_failed 'could not look up the existing issue'
          continue
        fi
        while IFS= read -r existing_green; do
          [ -n "$existing_green" ] || continue
          if ! gh issue comment "$existing_green" --repo "$REPO" \
            --body "${GREEN_MARK} Green run: ${RUN_URL}" ||
             ! greens="$(green_count "$existing_green")"; then
            ci_red_failed 'could not record or count the successful run'
            continue
          fi
          if [ "${greens:-0}" -ge 3 ]; then
            if ! gh issue close "$existing_green" --repo "$REPO" \
              --comment "Closed automatically: three later green runs of \`${job}\`. Last: ${RUN_URL}"; then
              ci_red_failed 'could not close the issue'
              continue
            fi
            printf 'report-scheduled-failure: closed #%s after %s green runs\n' "$existing_green" "$greens"
          fi
        done <<< "$green_issues"
        continue ;;
      skipped|neutral|''|null) continue ;;
    esac

    job_action="$(action_taxonomy_check "$conclusion" "$job" "")"
    job_detail="$(action_taxonomy_detail "$conclusion" "$job" "")"

    # Capacity/infra and review-step failures open no per-test issue.
    case "$job_action" in
      capacity/infra|review-step)
        printf 'report-scheduled-failure: %s is %s; no ci-red issue\n' "$job" "$job_action"
        continue ;;
    esac

    if ! matching="$(find_ci_red_issues "$job" any)"; then
      ci_red_failed 'could not look up the existing issue; skipping to avoid duplicates'
      continue
    fi
    existing="${matching%%$'\n'*}"
    seen_block=""
    superseded=""
    predecessor=""
    if [ "$NO_PR" -eq 0 ]; then
      old_body=""
      if [ -n "$existing" ] &&
         ! old_body="$(gh api "repos/$REPO/issues/$existing" --jq '.body // ""')"; then
        ci_red_failed 'could not read the existing issue'
        continue
      fi
      seen_block="
$(seen_lines "$old_body")"
      if [ -n "$existing" ]; then
        # Each fixer receipt and branch belongs to its issue's original source.
        # Keep that binding even if the fixer has yet to publish its outcome.
        old_body="${old_body//$'\r'/}"
        if ! grep -Fxq "$pr_line" <<< "$old_body" ||
           ! grep -Fxq -e "Head SHA: \`$HEAD_SHA\`" -e "Head SHA: $HEAD_SHA" <<< "$old_body"; then
          superseded="$existing"
          existing=""
          predecessor="$superseded"
        else
          predecessor="$(sed -n 's/^<!-- ci-red-supersedes: \([1-9][0-9]*\) -->$/\1/p' <<< "$old_body")"
        fi
      fi
    fi

    title="ci-red: ${job}"
    body="CI red: \`${job}\` failed in a ${EVENT_NAME:-CI} run.

Run: ${RUN_URL}
Action label: \`result\`
Report-only category: ${job_detail}

${source_lines}${seen_block}

Guidance: result is a real test outcome. Diagnose the failing suite.
Every PR that hits this failure shares this issue; PR above is the latest one.
This issue is advisory: it blocks nothing."
    if [ -n "$predecessor" ]; then
      body="$body
<!-- ci-red-supersedes: $predecessor -->"
    fi

    if [ -n "$existing" ]; then
      if { [ "$NO_PR" -eq 0 ] && ! gh issue edit "$existing" --repo "$REPO" --body "$body" >/dev/null; } ||
         ! gh issue comment "$existing" --repo "$REPO" --body "$body"; then
        ci_red_failed 'could not update the issue'
        continue
      fi
      printf 'report-scheduled-failure: updated issue #%s label=ci-red\n' "$existing"
      number="#$existing"
    else
      # Cap per run: one bad commit must not flood the tracker.
      if [ -z "$superseded" ] && [ "$opened" -ge "$CI_RED_CAP" ]; then
        printf 'report-scheduled-failure: cap %s reached; %s not reported\n' "$CI_RED_CAP" "$job"
        continue
      fi
      if [ "$label_ready" -eq 0 ]; then
        gh label create ci-red --repo "$REPO" --color D93F0B --force >/dev/null
        label_ready=1
      fi
      # The workflow token cannot trigger a second workflow. The fixer picks
      # up the labelled issue on its existing scheduled sweep.
      if ! number="$(gh issue create --repo "$REPO" --title "$title" --body "$body" --label ci-red)"; then
        ci_red_failed 'could not create the issue'
        continue
      fi
      printf 'report-scheduled-failure: opened %s label=ci-red\n' "$number"
      if [ -z "$superseded" ]; then
        opened=$(( opened + 1 ))
      fi
    fi
    # The sweep retires the old fix PR against the closed issue's intact
    # receipt. A recurrence can retry closing the predecessor after a failure.
    if [[ "$predecessor" =~ ^[1-9][0-9]*$ && "$predecessor" != "$existing" ]] &&
       grep -Fxq "$predecessor" <<< "$matching"; then
      if ! gh issue close "$predecessor" --repo "$REPO" \
        --comment "CI red tracking continues at $number for the new fixer source."; then
        ci_red_failed "could not close superseded issue #$predecessor"
      fi
    fi
  done <<< "$RESULTS"
  exit "$report_failed"
fi
# ── end per-test mode ─────────────────────────────────────────────────────

# Prints the open incident: the fixed tracker when it is open, else a title match.
open_incident() {
  if [ -n "$TRACKER" ]; then
    [[ "$TRACKER" =~ ^[1-9][0-9]*$ ]] || die 'invalid tracker number'
    gh issue view "$TRACKER" --repo "$REPO" --json state,number --jq 'select(.state == "OPEN") | .number'
  else
    gh issue list --repo "$REPO" --state open --search "in:title $TITLE" --json number,title --jq ".[] | select(.title == \"$TITLE\") | .number" | head -1
  fi
}

conclusions="$(printf '%s\n' "$RESULTS" | sed -n 's/.*=//p' | LC_ALL=C sort -u)"
if [ "$conclusions" = success ]; then
  incident="$(open_incident)"
  if [ -n "$incident" ]; then
    gh issue close "$incident" --repo "$REPO" \
      --comment "Closed automatically: the complete scheduled run passed. Run: ${RUN_URL}"
    printf 'report-scheduled-failure: closed #%s after a clean run\n' "$incident"
  fi
  exit 0
fi
# Nothing failed but something was skipped: no incident, and no proof of health.
if [ -n "$conclusions" ] && ! grep -Evq '^(success|skipped|neutral|null|)$' <<< "$conclusions"; then
  printf 'report-scheduled-failure: nothing failed, but the run was not complete; no change\n'
  exit 0
fi

action=result
detail=test-failure
capacity_seen=0
result_seen=0
review_seen=0
detail_notes=""
# Accept space- or newline-separated name=conclusion pairs. Split safely.
while IFS= read -r entry; do
  case "$entry" in
    *=*) ;;
    *) continue ;;
  esac
  job="${entry%=*}"
  conclusion="${entry##*=}"
  case "$conclusion" in
    success|skipped|neutral|''|null) continue ;;
  esac
  job_action="$(action_taxonomy_check "$conclusion" "$job" "")"
  job_detail="$(action_taxonomy_detail "$conclusion" "$job" "")"
  detail_notes="${detail_notes}- ${job}: ${job_detail} (action ${job_action})"$'\n'
  case "$job_action" in
    capacity/infra) capacity_seen=1 ;;
    review-step) review_seen=1 ;;
    *) result_seen=1 ;;
  esac
done <<< "$RESULTS"

# Two labels only for ordinary red work. A mixed run (one timeout plus one
# real test failure) is `result`: a genuine failure must not be parked as
# capacity. Review-step carve-outs never force `result`.
if [ "$result_seen" -eq 1 ]; then
  action=result
  detail=test-failure
elif [ "$capacity_seen" -eq 1 ]; then
  action=capacity/infra
  detail=capacity
elif [ "$review_seen" -eq 1 ]; then
  action=review-step
  detail=empty-verdict
else
  action=result
  detail=test-failure
fi

label="$action"
guidance="Diagnose the named failing job and close this issue only after a later complete scheduled run passes."
if [ "$action" = capacity/infra ]; then
  guidance="capacity/infra means timeout/kill/rate-limit — park and retry; do not re-diagnose as broken code."
elif [ "$action" = review-step ]; then
  guidance="empty reviewer verdict fails the review step and reroutes. It never reddens the PR test verdict."
else
  guidance="result is a real test outcome. Diagnose the failing suite."
fi
if [ "$capacity_seen" -eq 1 ] && [ "$result_seen" -eq 1 ]; then
  guidance="$guidance Note: this run mixed capacity and result; the result label wins so a real failure is not parked."
fi

body="The complete scheduled matrix failed at ${RUN_URL}.

Action label: \`${label}\`
Report-only category: ${detail}

${detail_notes}${guidance}"

if [ -n "$TRACKER" ]; then
  [[ "$TRACKER" =~ ^[1-9][0-9]*$ ]] || die 'invalid tracker number'
  state="$(gh issue view "$TRACKER" --repo "$REPO" --json state --jq .state)"
  case "$state" in
    CLOSED) gh issue reopen "$TRACKER" --repo "$REPO" ;;
    OPEN) ;;
    *) die 'unknown tracker state' ;;
  esac
  existing="$TRACKER"
else
  existing="$(gh issue list --repo "$REPO" --state open --search "in:title $TITLE" --json number,title --jq ".[] | select(.title == \"$TITLE\") | .number" | head -1)"
fi
# Labels may not exist yet; create before every attach.
gh label create "$label" --repo "$REPO" --force >/dev/null 2>&1 || true
if [ -n "$existing" ]; then
  gh issue comment "$existing" --repo "$REPO" --body "$body"
  gh issue edit "$existing" --repo "$REPO" --add-label "$label" >/dev/null 2>&1 || true
  printf 'report-scheduled-failure: updated issue #%s label=%s\n' "$existing" "$label"
else
  number="$(gh issue create --repo "$REPO" --title "$TITLE" --body "$body" --label "$label")"
  printf 'report-scheduled-failure: opened %s label=%s\n' "$number" "$label"
fi

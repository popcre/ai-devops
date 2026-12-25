#!/usr/bin/env bash
# report-scheduled-failure.sh — open or update the scheduled verification
# incident, labeled with the action taxonomy (capacity/infra vs result).
#
# Capacity (timeout, kill, rate-limit) is not broken code. A `result` label
# means a real test outcome. Empty-verdict never lands here as `result`.
#
# A run in which every named job succeeded closes the open incident (#3985).
#
# Per-test mode (--per-test): one open ci-red issue per failing test (#3383).
# --suite-results names a folder of result files written by tests/test-all.sh
# and tests/test-all.ps1; each failing suite then gets `ci-red: <suite>
# (<platform>)`. A lane is reported by its own name only when no suite is named,
# or as one issue when more than CI_RED_SUITE_LIMIT new suites fail together.
# Every caller's failure joins the open issue; three passes in a row of that
# same test close it, and a run without the test changes nothing. The issue
# body, which holds the fixer's source, is never changed after it is opened.
# Capacity failures produce none.
# The fixer also accepts ci-red (plan_ci-process-repair.md step 1.4).
#
# Usage:
#   report-scheduled-failure.sh --run-url URL --repo OWNER/NAME \
#     [--results "job=result job=result ..."] [--title TEXT] [--tracker NUMBER]
#   report-scheduled-failure.sh --run-url URL --repo OWNER/NAME \
#     --per-test [--results "job=conclusion ..."] \
#     [--suite-results DIR] [--pr-number N --head-sha SHA | --no-pr] [--event NAME]
#
# --no-pr is for runs that have no pull request (e.g. ghost-run-sweep,
# runner-label-scan, the weekly full verification).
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
CI_RED_SUITE_LIMIT="${CI_RED_SUITE_LIMIT:-10}"
SUITE_RESULTS=""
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
    --suite-results) [ "$#" -ge 2 ] || die '--suite-results requires a value'; SUITE_RESULTS="$2"; shift 2 ;;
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
    seen_line="$source_lines"
  else
    [[ "$PR_NUMBER" =~ ^[1-9][0-9]*$ && "$HEAD_SHA" =~ ^[0-9a-f]{40}$ ]] ||
      die 'per-test reporting requires a valid PR number and full head SHA (or --no-pr)'
    pr_url="https://github.com/${REPO}/pull/${PR_NUMBER}"
    seen_line="Seen on: $pr_url"
    source_lines="PR: $pr_url
Head SHA: \`$HEAD_SHA\`"
  fi

  # The open issues are read once per run: a full run names hundreds of suites.
  open_issues=""
  load_open_issues() {
    [ -z "$open_issues" ] || return 0
    open_issues="$(gh api --paginate "repos/$REPO/issues?state=open&labels=ci-red&per_page=100" |
      jq -sc '[.[][] | select(.pull_request == null) | {number, title}]')" || { open_issues=""; return 1; }
  }
  # Oldest first. Call load_open_issues before this.
  issues_for() {
    jq -r --arg title "ci-red: $1" \
      '[.[] | select(.title == $title) | .number] | sort | .[]' <<< "$open_issues" | tr -d '\r'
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

  # Suite results. The files come from the tested code, so names are reduced to
  # safe characters and anything malformed is dropped. A suite reported twice
  # counts as failed if either line failed.
  suites=""
  linux_failed=""
  windows_failed=""
  if [ -n "$SUITE_RESULTS" ] && [ -d "$SUITE_RESULTS" ]; then
    suites="$(find "$SUITE_RESULTS" -type f -name '*.tsv' -exec cat {} + | LC_ALL=C awk -F '\t' '
      { sub(/\r$/, ""); name = $1; gsub(/[^A-Za-z0-9._-]/, "_", name); name = substr(name, 1, 100) }
      NF != 3 || name == "" || $2 !~ /^(linux|windows)$/ || $3 !~ /^(success|cancelled|failure)$/ { next }
      { key = name " (" $2 ")"; rank = $3 == "failure" ? 3 : $3 == "cancelled" ? 2 : 1
        if (rank > best[key]) { best[key] = rank; result[key] = $3 } }
      END { for (key in result) print key "=" result[key] }' | LC_ALL=C sort)"
  fi
  for lane in linux windows; do
    failed="$(sed -n "s/^\(.* ($lane)\)=failure\$/\1/p" <<< "$suites")"
    # No suite named: the lane keeps its own result.
    [ -n "$failed" ] || continue
    load_open_issues || die 'could not look up the open issues; skipping to avoid duplicates'
    fresh=""
    while IFS= read -r name; do
      [ -n "$(issues_for "$name")" ] || fresh="$fresh$name"$'\n'
    done <<< "$failed"
    lane_result=named
    if [ "$(grep -c . <<< "$fresh")" -gt "$CI_RED_SUITE_LIMIT" ]; then
      # Probably one shared cause: one issue that lists them.
      lane_result=failure
      printf -v "${lane}_failed" '%s' "$fresh"
      suites="$(grep -vxFf <(sed '/^$/d; s/$/=failure/' <<< "$fresh") <<< "$suites" || true)"
    fi
    RESULTS="$(grep -v "^${lane}-offline=" <<< "$RESULTS" || true)
${lane}-offline=${lane_result}"
  done
  RESULTS="$RESULTS
$suites"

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

    case "$conclusion" in skipped|neutral|''|null) continue ;; esac
    if ! load_open_issues; then
      ci_red_failed 'could not look up the existing issue; skipping to avoid duplicates'
      continue
    fi
    matching="$(issues_for "$job")"

    # Green tracking: three greens in a row of this same test close its issue.
    case "$conclusion" in
      success)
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
        done <<< "$matching"
        continue ;;
      named)
        # The failing suites have their own issues. An open lane issue only
        # needs to know that the lane has not recovered.
        while IFS= read -r existing; do
          [ -n "$existing" ] || continue
          gh issue comment "$existing" --repo "$REPO" \
            --body "CI red: \`${job}\` failed again; the failing tests have their own issues. Run: ${RUN_URL}" ||
            ci_red_failed 'could not update the issue'
        done <<< "$matching"
        continue ;;
    esac

    job_action="$(action_taxonomy_check "$conclusion" "$job" "")"
    job_detail="$(action_taxonomy_detail "$conclusion" "$job" "")"

    # Capacity/infra and review-step failures open no per-test issue.
    case "$job_action" in
      capacity/infra|review-step)
        printf 'report-scheduled-failure: %s is %s; no ci-red issue\n' "$job" "$job_action"
        continue ;;
    esac

    title="ci-red: ${job}"
    named=""
    case "$job" in
      linux-offline) named="$linux_failed" ;;
      windows-offline) named="$windows_failed" ;;
    esac
    if [ -n "$named" ]; then
      named="
More than ${CI_RED_SUITE_LIMIT} tests failed together, so they share this issue:
$(sed '/^$/d; s/.*/- `&`/; 100q' <<< "$named")
"
    fi
    report="CI red: \`${job}\` failed in a ${EVENT_NAME:-CI} run.

Run: ${RUN_URL}
Action label: \`result\`
Report-only category: ${job_detail}
${named}"

    if [ -n "$matching" ]; then
      while IFS= read -r existing; do
        # A comment only: the body keeps the source each fixer receipt and
        # branch belongs to.
        if ! gh issue comment "$existing" --repo "$REPO" --body "$report
$seen_line"; then
          ci_red_failed 'could not update the issue'
          continue
        fi
        printf 'report-scheduled-failure: updated issue #%s label=ci-red\n' "$existing"
      done <<< "$matching"
      continue
    fi

    # Cap per run: one bad commit must not flood the tracker.
    if [ "$opened" -ge "$CI_RED_CAP" ]; then
      printf 'report-scheduled-failure: cap %s reached; %s not reported\n' "$CI_RED_CAP" "$job"
      continue
    fi
    if [ "$label_ready" -eq 0 ]; then
      gh label create ci-red --repo "$REPO" --color D93F0B --force >/dev/null
      label_ready=1
    fi
    # The workflow token cannot trigger a second workflow. The fixer picks
    # up the labelled issue on its existing scheduled sweep.
    if ! number="$(gh issue create --repo "$REPO" --title "$title" --body "$report
${source_lines}

Guidance: result is a real test outcome. Diagnose the failing suite.
The source above is the first run that hit this failure; later ones are comments.
Three passes in a row of this same test close the issue.
This issue is advisory: it blocks nothing." --label ci-red)"; then
      ci_red_failed 'could not create the issue'
      continue
    fi
    printf 'report-scheduled-failure: opened %s label=ci-red\n' "$number"
    opened=$(( opened + 1 ))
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

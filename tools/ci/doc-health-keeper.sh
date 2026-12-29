#!/usr/bin/env bash
# The weekly documentation health alarm and its index-only repair.
set -euo pipefail

title='Documentation health'
tool='.doc-health-toolkit/bin/ai-doc-health'
keeper_branch='doc-health/regenerate-index'
faults="$RUNNER_TEMP/faults.txt"
errors="$RUNNER_TEMP/err.txt"
app_token=${DOC_HEALTH_APP_TOKEN:-}
unset DOC_HEALTH_APP_TOKEN

scan() {
  local status=0
  python3 "$tool" --repo . > "$faults" 2> "$errors" || status=$?
  cat "$faults" "$errors"
  case "$status" in
    0) ;;
    1)
      if [ ! -s "$faults" ]; then
        printf 'scan-error .doc-health.json documentation health scan exited 1 without reporting faults\n' > "$faults"
      fi
      ;;
    *) printf 'config-error .doc-health.json %s\n' "$(tr '\n' ' ' < "$errors")" > "$faults" ;;
  esac
  if grep -q '^index-stale ' "$faults"; then
    echo 'index_stale=true' >> "$GITHUB_OUTPUT"
  fi
}

repair_index() {
  local fix_status=0 index open_pr pr_url pr_base pr_old
  python3 "$tool" --repo . --fix-index > "$RUNNER_TEMP/fix-faults.txt" || fix_status=$?
  # Exit 1 also means the repair succeeded and other faults remain.
  if [ "$fix_status" -gt 1 ] || grep -q '^index-stale ' "$RUNNER_TEMP/fix-faults.txt"; then
    return 1
  fi

  open_pr="$(gh api --method GET "repos/$GITHUB_REPOSITORY/pulls" \
    -f state=open -f head="${GITHUB_REPOSITORY%%/*}:$keeper_branch" -f direction=asc \
    --jq '.[0] | select(. != null) | [.html_url, .base.ref, (now - (.created_at | fromdateiso8601) > 86400)] | @tsv')" || return 1
  if [ -n "$open_pr" ]; then
    IFS=$'\t' read -r pr_url pr_base pr_old <<< "$open_pr"
    if [ "$pr_old" = true ]; then
      issue_note="The keeper pull request $pr_url has been open for more than one day."
      return 1
    fi
    if [ "$pr_base" != "$branch" ] || [ "$pr_old" != false ]; then
      issue_note="The open keeper pull request $pr_url could not be confirmed for this branch."
      return 1
    fi
    return 0
  fi

  if [ -z "$app_token" ]; then
    issue_note='The keeper could not obtain the GitHub App token needed to open its pull request.'
    return 1
  fi
  index="$(python3 -c "import json; print(json.load(open('.doc-health.json')).get('index', 'docs/INDEX.md'))")" || return 1
  git add -- "$index" &&
    git -c user.name='github-actions[bot]' -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
      commit -q -m 'docs: regenerate document index (ai-doc-health keeper)' &&
    GH_TOKEN="$app_token" git -c credential.helper= -c 'credential.helper=!gh auth git-credential' \
      push -q --force-with-lease origin "HEAD:refs/heads/$keeper_branch" &&
    GH_TOKEN="$app_token" gh pr create --repo "$GITHUB_REPOSITORY" --base "$branch" --head "$keeper_branch" \
      --title 'docs: regenerate document index' \
      --body 'Opened by the weekly documentation keeper. This pull request rebuilds the index from the document headers.'
}

backlog_limit() {
  local group=$1 count=$2 limit=$3
  if [[ "$count" == unavailable ]]; then
    printf 'backlog-unavailable %s count could not be read\n' "$group" >> "$faults"
  elif [[ ! "$limit" =~ ^[0-9]+$ ]]; then
    printf 'backlog-config %s expected a nonnegative integer limit\n' "$group" >> "$faults"
  elif awk -v count="$count" -v limit="$limit" 'BEGIN { exit !(count > limit) }'; then
    printf 'backlog-limit %s %s/%s\n' "$group" "$count" "$limit" >> "$faults"
  fi
}

check_backlog() {
  local issues pulls plans digests=unavailable old_prs=unavailable findings=unavailable root_plans=unavailable
  # The issues endpoint includes pull requests. Count each eligible issue
  # once per group, including findings that match both the label and title.
  if issues="$(gh api --paginate "repos/$GITHUB_REPOSITORY/issues?state=open&per_page=100" --jq '
    [.[] | select(has("pull_request") | not)] |
    [([.[] | select(.title | startswith("ai-blocker-watch digest"))] | length),
     ([.[] | select((.title | startswith("Review finding:")) or any(.labels[]; .name == "review-finding"))] | length)] |
    @tsv' 2>/dev/null)"; then
    read -r digests findings < <(awk '{ digests += $1; findings += $2 } END { print digests+0, findings+0 }' <<< "$issues")
  fi
  if pulls="$(gh api --paginate "repos/$GITHUB_REPOSITORY/pulls?state=open&per_page=100" --jq '
    [.[] | select(now - (.created_at | fromdateiso8601) > 14 * 86400)] | length' 2>/dev/null)"; then
    old_prs="$(awk '{ total += $1 } END { print total+0 }' <<< "$pulls")"
  fi
  if plans="$(git ls-files -- ':(top,glob)plan_*.md')"; then
    root_plans="$(awk 'NF { total++ } END { print total+0 }' <<< "$plans")"
  fi

  printf 'Backlog counts: digests=%s old-prs=%s review-findings=%s root-plans=%s\n' \
    "$digests" "$old_prs" "$findings" "$root_plans"
  backlog_limit digests "$digests" "${BACKLOG_LIMIT_DIGESTS:-1}"
  backlog_limit old-prs "$old_prs" "${BACKLOG_LIMIT_OLD_PRS:-15}"
  backlog_limit review-findings "$findings" "${BACKLOG_LIMIT_REVIEW_FINDINGS:-50}"
  backlog_limit root-plans "$root_plans" "${BACKLOG_LIMIT_ROOT_PLANS:-100}"
}

report() {
  local branch number when count issue_note=''
  branch="$(git branch --show-current)"
  if grep -q '^index-stale ' "$faults"; then
    if repair_index; then
      sed '/^index-stale /d' "$faults" > "$RUNNER_TEMP/remaining-faults.txt"
      mv "$RUNNER_TEMP/remaining-faults.txt" "$faults"
      echo 'Index pull request is open.'
    else
      echo 'Index repair is still open; keeping the fault in the rolling issue.'
    fi
  fi

  if [ "${BACKLOG_CHECK_ENABLED:-false}" = true ]; then
    check_backlog
  fi

  number="$(gh issue list --state open --search "\"$title\" in:title" --json number,title --jq "[.[] | select(.title == \"$title\")][0].number // empty")"
  if [ -s "$faults" ]; then
    when="$(TZ='EST5EDT,M3.2.0,M11.1.0' date '+%A %B %-d, %Y %-I:%M %p %Z')"
    count="$(wc -l < "$faults" | tr -d ' ')"
    {
      printf 'Kept by the weekly documentation keeper; this text is replaced on every run. Last run: %s on `%s` — %s fault(s).\n\n' "$when" "$branch" "$count"
      if [ -n "$issue_note" ]; then printf '%s\n\n' "$issue_note"; fi
      printf 'Each line is `<check> <path or group> <reason>`. Recheck local document faults with `ai-doc-health --repo .`. This issue closes itself when a run is clean.\n\n```\n'
      grep '^backlog-' "$faults" || true
      { grep -v '^backlog-' "$faults" || true; } | sed -n '1,300p'
      printf '```\n'
    } > "$RUNNER_TEMP/body.md"
    if [ -n "$number" ]; then
      gh issue edit "$number" --body-file "$RUNNER_TEMP/body.md" > /dev/null
      echo "Updated issue #$number"
    else
      gh issue create --title "$title" --body-file "$RUNNER_TEMP/body.md"
    fi
  elif [ -n "$number" ]; then
    gh issue close "$number" --comment "The weekly documentation keeper found no faults on \`$branch\`."
    echo "Closed issue #$number"
  else
    echo 'Clean; no issue open.'
  fi
}

if [ ! -f .doc-health.json ]; then
  echo 'No .doc-health.json; nothing to keep.'
  exit 0
fi

case "$1" in
  scan) scan ;;
  report) report ;;
  *) exit 2 ;;
esac

#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export REAL_GIT="$(command -v git)"
mkdir "$tmp/bin"

cat > "$tmp/bin/git" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
if [[ " $* " == *' push '* ]]; then
  [[ "$GH_TOKEN" == fixture-app && " $* " == *' --force-with-lease '* ]]
  [[ " $* " == *' HEAD:refs/heads/doc-health/regenerate-index '* ]]
  echo push >> "$RUNNER_TEMP/calls"
fi
exec "$REAL_GIT" "$@"
SH

cat > "$tmp/bin/gh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
[[ ! -v DOC_HEALTH_APP_TOKEN ]]
echo "$1 ${2:-}" >> "$RUNNER_TEMP/calls"
if [[ "$1 $2" == 'pr create' ]]; then
  [[ "$GH_TOKEN" == fixture-app && " $* " == *' --base main --head doc-health/regenerate-index '* ]]
  [[ "$CASE" != failed-create ]]
  echo 'https://example.test/org/repo/pull/42'
  exit
fi
[[ "$GH_TOKEN" == fixture-workflow ]]
case "$1 $2" in
  'api --paginate')
    case "$3" in
      'repos/org/repo/issues?state=open&per_page=100')
        printf '%s\n' \
          '[{"title":"ai-blocker-watch digest older","labels":[]},
            {"title":"Review finding: both","labels":[{"name":"review-finding"}]},
            {"title":"Review finding: pull request","labels":[{"name":"review-finding"}],"pull_request":{}},
            {"title":"Unrelated ai-blocker-watch digest","labels":[]}]' \
          '[{"title":"Review finding: title only","labels":[]},
            {"title":"Label only","labels":[{"name":"review-finding"}]}]' | jq -r "$5"
        # A failed later page must not turn a partial count into a result.
        [[ "$CASE" != backlog-unavailable ]]
        ;;
      'repos/org/repo/pulls?state=open&per_page=100')
        local_date() { date -u -d "@$(( $(date +%s) - $1 ))" +%FT%TZ; }
        printf '[{"created_at":"%s"},{"created_at":"%s"}]\n[]\n' \
          "$(local_date "$(( 14 * 86400 + 60 ))")" "$(local_date "$(( 14 * 86400 - 60 ))")" | jq -r "$5"
        ;;
      *) exit 1 ;;
    esac
    ;;
  'api --method')
    [[ " $* " == *' -f head=org:doc-health/regenerate-index '* ]]
    [[ "$CASE" != failed-lookup ]]
    case "$CASE" in
      old-pr) age=86460 ;;
      recent-pr) age=86340 ;;
      *) exit 0 ;;
    esac
    created="$(date -u -d "@$(( $(date +%s) - age ))" +%FT%TZ)"
    printf '[{"html_url":"https://example.test/org/repo/pull/41","base":{"ref":"main"},"created_at":"%s"}]\n' "$created" | jq -r "${@: -1}"
    ;;
  'issue list') echo 12 ;;
  'issue edit'|'issue close') [[ "$3" == 12 ]] ;;
  *) exit 1 ;;
esac
SH
chmod +x "$tmp/bin/git" "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH"

toolkit_ref="$(awk '$1 == "DOC_HEALTH_TOOLKIT_REF:" { print $2 }' "$ROOT/.github/workflows/doc-health.yml")"
git -C "$ROOT" show "$toolkit_ref:bin/ai-doc-health" > "$tmp/ai-doc-health"

lacks_line() {
  if grep -Eq "$1" "$2"; then
    printf 'Unexpected match for %s in %s\n' "$1" "$2" >&2
    return 1
  fi
}

run_case() (
  export CASE="$1" GH_TOKEN=fixture-workflow GITHUB_REPOSITORY=org/repo
  export BACKLOG_CHECK_ENABLED=false
  export RUNNER_TEMP="$tmp/$CASE/temp"
  export GITHUB_OUTPUT="$RUNNER_TEMP/output"
  mkdir -p "$RUNNER_TEMP"
  cd "$tmp/$CASE"
  git init -q --bare remote.git
  git init -q -b main repo
  cd repo
  git remote add origin ../remote.git
  git config core.hooksPath .git/no-hooks
  git config user.name 'Fixture'
  git config user.email fixture@example.test
  mkdir -p docs HANDOFF.d .doc-health-toolkit/bin
  cp "$tmp/ai-doc-health" .doc-health-toolkit/bin/
  printf '{"index":"docs/INDEX.md","exclude":["HANDOFF.d/**"]}\n' > .doc-health.json
  echo stale > docs/INDEX.md
  if [ "$CASE" = mixed ]; then
    # A tracked old handoff is still a fault despite the stale index repair.
    printf 'issue: none\nstatus: OPEN\nowner: Fixture\n' > HANDOFF.d/2000-01-01-open.md
    printf '{"index":"docs/INDEX.md","header_exempt":["HANDOFF.d/**"]}\n' > .doc-health.json
    cat > docs/decision.md <<'DECISION'
---
summary: A settled fixture decision.
kind: decision
status: current
read-when: Testing weekly repair
---
DECISION
    cat > docs/INDEX.md <<'INDEX'
## decision

| Document | Status | Summary | Read when |
| --- | --- | --- | --- |
| [docs/decision.md](decision.md) | current | A settled fixture decision. | Testing weekly repair |
INDEX
    git add -- HANDOFF.d/2000-01-01-open.md docs/decision.md
  elif [ "$CASE" = empty-scan ]; then
    printf 'raise RuntimeError("fixture scan crash")\n' > .doc-health-toolkit/bin/ai-doc-health
  fi
  git add -- .doc-health.json docs/INDEX.md
  git commit -qm fixture

  bash "$ROOT/tools/ci/doc-health-keeper.sh" scan
  if [ "$CASE" = empty-scan ]; then
    test ! -s "$GITHUB_OUTPUT"
  else
    grep -Fxq 'index_stale=true' "$GITHUB_OUTPUT"
  fi
  DOC_HEALTH_APP_TOKEN="${2-fixture-app}" bash "$ROOT/tools/ci/doc-health-keeper.sh" report
  case "$CASE" in
    only|mixed|failed-create)
      grep -Fxq push "$RUNNER_TEMP/calls"
      grep -Fxq 'pr create' "$RUNNER_TEMP/calls"
      test "$(git diff-tree --no-commit-id --name-only -r HEAD)" = docs/INDEX.md
      test "$(git --git-dir=../remote.git rev-parse refs/heads/doc-health/regenerate-index)" = "$(git rev-parse HEAD)"
      ;;
    *) lacks_line '^(push|pr create)$' "$RUNNER_TEMP/calls" ;;
  esac
  case "$CASE" in
    only|recent-pr)
      test ! -s "$RUNNER_TEMP/faults.txt"
      grep -Fxq 'issue close' "$RUNNER_TEMP/calls"
      ;;
    *)
      grep -Fxq 'issue edit' "$RUNNER_TEMP/calls"
      lacks_line '^issue close$' "$RUNNER_TEMP/calls"
      if [ "$CASE" = mixed ]; then
        grep -q '^handoff-old ' "$RUNNER_TEMP/body.md"
        lacks_line '^index-stale ' "$RUNNER_TEMP/body.md"
        lacks_line '^header-missing docs/decision\.md ' "$RUNNER_TEMP/body.md"
        grep -Fq '[docs/decision.md](decision.md)' docs/INDEX.md
      elif [ "$CASE" = empty-scan ]; then
        grep -Fxq 'scan-error .doc-health.json documentation health scan exited 1 without reporting faults' "$RUNNER_TEMP/body.md"
      else
        grep -q '^index-stale ' "$RUNNER_TEMP/body.md"
      fi
      ;;
  esac
  case "$CASE" in
    old-pr) grep -Fq 'pull/41 has been open for more than one day' "$RUNNER_TEMP/body.md" ;;
    missing-app) grep -Fq 'could not obtain the GitHub App token' "$RUNNER_TEMP/body.md" ;;
  esac
  echo "PASS $CASE"
)

run_case only
run_case mixed
run_case failed-create
run_case old-pr
run_case recent-pr
run_case failed-lookup
run_case missing-app ''
run_case empty-scan

run_backlog_case() (
  export CASE="$1" GH_TOKEN=fixture-workflow GITHUB_REPOSITORY=org/repo
  export RUNNER_TEMP="$tmp/$CASE" BACKLOG_CHECK_ENABLED=true
  export BACKLOG_LIMIT_DIGESTS=1 BACKLOG_LIMIT_OLD_PRS=1
  export BACKLOG_LIMIT_REVIEW_FINDINGS=3 BACKLOG_LIMIT_ROOT_PLANS=1
  mkdir -p "$RUNNER_TEMP"
  cd "$RUNNER_TEMP"
  git init -q -b main
  mkdir -p docs/archive
  touch .doc-health.json plan_open.md docs/archive/plan_done.md faults.txt
  git add -- plan_open.md docs/archive/plan_done.md
  if [ "$CASE" = backlog-over ]; then
    export BACKLOG_LIMIT_DIGESTS=0 BACKLOG_LIMIT_OLD_PRS=0
    export BACKLOG_LIMIT_REVIEW_FINDINGS=2 BACKLOG_LIMIT_ROOT_PLANS=0
  fi
  bash "$ROOT/tools/ci/doc-health-keeper.sh" report > output
  case "$CASE" in
    backlog-within)
      grep -Fxq 'Backlog counts: digests=1 old-prs=1 review-findings=3 root-plans=1' output
      test ! -s faults.txt
      grep -Fxq 'issue close' calls
      ;;
    backlog-over)
      grep -Fxq 'Backlog counts: digests=1 old-prs=1 review-findings=3 root-plans=1' output
      diff -u - faults.txt <<'FAULTS'
backlog-limit digests 1/0
backlog-limit old-prs 1/0
backlog-limit review-findings 3/2
backlog-limit root-plans 1/0
FAULTS
      grep -Fxq 'issue edit' calls
      diff -u faults.txt <(grep '^backlog-limit ' body.md)
      ;;
    backlog-unavailable)
      grep -Fxq 'Backlog counts: digests=unavailable old-prs=1 review-findings=unavailable root-plans=1' output
      grep -Fxq 'issue edit' calls
      grep -q '^backlog-unavailable digests ' body.md
      grep -q '^backlog-unavailable review-findings ' body.md
      lacks_line '^backlog-limit ' body.md
      ;;
  esac
  echo "PASS $CASE"
)

run_backlog_case backlog-within
run_backlog_case backlog-over
run_backlog_case backlog-unavailable

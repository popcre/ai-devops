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

lacks_line() {
  if grep -Eq "$1" "$2"; then
    printf 'Unexpected match for %s in %s\n' "$1" "$2" >&2
    return 1
  fi
}

run_case() (
  export CASE="$1" GH_TOKEN=fixture-workflow GITHUB_REPOSITORY=org/repo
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
  cp "$ROOT/bin/ai-doc-health" .doc-health-toolkit/bin/
  printf '{"index":"docs/INDEX.md","exclude":["HANDOFF.d/**"]}\n' > .doc-health.json
  echo stale > docs/INDEX.md
  if [ "$CASE" = mixed ]; then
    # A tracked old handoff is still a fault despite the stale index repair.
    printf 'issue: none\nstatus: OPEN\nowner: Fixture\n' > HANDOFF.d/2000-01-01-open.md
    printf '{"index":"docs/INDEX.md","header_exempt":["HANDOFF.d/**"]}\n' > .doc-health.json
    git add -- HANDOFF.d/2000-01-01-open.md
  fi
  git add -- .doc-health.json docs/INDEX.md
  git commit -qm fixture

  bash "$ROOT/tools/ci/doc-health-keeper.sh" scan
  grep -Fxq 'index_stale=true' "$GITHUB_OUTPUT"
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

#!/usr/bin/env bash
# Every scheduled workflow must end in an owned alarm (#3985): it calls the
# shared reporter for successes as well as failures, or it is named in
# OWN_ALARM below and opens and closes an owned issue itself. A schedule
# without one fails silently, because nobody reads a red scheduled run.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKFLOWS="$ROOT/.github/workflows"
OWN_ALARM=' merge-queue-drift.yml doc-health.yml '
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
ok() { printf '  ok   %s\n' "$1"; pass=$((pass + 1)); }
bad() { printf '  FAIL %s\n' "$1"; fail=$((fail + 1)); }

# alarm_problem <workflow file> <file name> [keeper script]: prints what is missing.
alarm_problem() {
  python3 - "$1" "$2" "$OWN_ALARM" "${3:-$ROOT/tools/ci/doc-health-keeper.sh}" <<'PY'
import re, sys
text = "\n".join(l for l in open(sys.argv[1], encoding="utf-8").read().splitlines() if not l.lstrip().startswith("#"))
if not re.search(r"^  schedule:", text, re.M):
    sys.exit()
if sys.argv[2] in sys.argv[3].split():
    if sys.argv[2] == "doc-health.yml":
        if "run: bash tools/ci/doc-health-keeper.sh report" not in text:
            print("no step calls the documentation keeper alarm")
            sys.exit()
        text = open(sys.argv[4], encoding="utf-8").read()
    for step in ("issue create", "issue close"):
        if step not in text:
            print(f"its own alarm no longer runs '{step}'")
    sys.exit()
jobs = re.split(r"^  (?=[A-Za-z0-9_-]+:\s*$)", text.split("\njobs:\n", 1)[1], flags=re.M)
callers = [j for j in jobs if "report-scheduled-failure.sh" in j]
if not callers:
    print("no step calls tools/ci/report-scheduled-failure.sh")
    sys.exit()
def hears_schedule(job):
    return "github.event_name" not in job or "github.event_name == 'schedule'" in job or "github.event_name != 'pull_request'" in job
callers = [j for j in callers if hears_schedule(j)]
if not callers:
    print("the reporter does not run on the schedule")
elif not any(re.search(r"always\(\)", j) for j in callers):
    print("the reporter does not run after a failure (always())")
elif all(re.search(r"contains\(needs\.\*\.result, 'failure'\)", j) for j in callers):
    print("the reporter hears failures only, so its issue can never close")
PY
}

scheduled=0
for file in "$WORKFLOWS"/*.yml; do
  name="${file##*/}"
  grep -q '^  schedule:' "$file" || continue
  scheduled=$((scheduled + 1))
  problem="$(alarm_problem "$file" "$name")" || problem="could not be read"
  if [ -z "$problem" ]; then ok "$name has an owned alarm"; else bad "$name: $problem"; fi
done
if [ "$scheduled" -ge 9 ]; then ok "found $scheduled scheduled workflows"; else bad "found only $scheduled scheduled workflows"; fi

# The test itself must be able to fail.
expect_problem() {
  problem="$(alarm_problem "$2" "$3" "${4:-}")"
  if [ -n "$problem" ]; then ok "$1 is refused"; else bad "$1 was accepted"; fi
}
sed '/report-scheduled-failure\.sh/d' "$WORKFLOWS/required-list-drift.yml" > "$TMP/a.yml"
expect_problem 'a workflow without its reporter' "$TMP/a.yml" required-list-drift.yml
sed '/doc-health-keeper.sh report/d' "$WORKFLOWS/doc-health.yml" > "$TMP/b.yml"
expect_problem 'doc-health without its alarm step' "$TMP/b.yml" doc-health.yml
sed '/gh issue create/d' "$ROOT/tools/ci/doc-health-keeper.sh" > "$TMP/keeper.sh"
expect_problem 'doc-health alarm without issue creation' "$WORKFLOWS/doc-health.yml" doc-health.yml "$TMP/keeper.sh"
sed "s/if: always()/if: always() \&\& contains(needs.*.result, 'failure')/" "$WORKFLOWS/required-list-drift.yml" > "$TMP/c.yml"
expect_problem 'a reporter that hears failures only' "$TMP/c.yml" required-list-drift.yml
printf 'on:\n  schedule:\n    - cron: "1 1 * * *"\njobs:\n  x:\n    steps:\n      - run: "true"\n' > "$TMP/d.yml"
expect_problem 'a new schedule with no alarm' "$TMP/d.yml" new.yml

printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]

#!/usr/bin/env bash
# Phase 5 controlled acceptance battery for Issue #335.
# No external action is launched: every protected case is a local Git fixture.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GATE="$ROOT/bin/ai-task-gates"
PASS=0; FAIL=0
. "$ROOT/tests/lib-test-harness.sh"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export AI_TASK_GATES_DIR="$TMP/state"
export AI_TASK_GATES_FILE="$ROOT/config/task-gates.json"
EXPENSIVE_LAUNCHES=0
REVIEW_STARTS=0
LONG_WAIT_STARTS=0
START_MS="$(date +%s%3N)"

new_repo() {
  local dir="$1" identity="$2"
  mkdir -p "$dir"
  git init -q --initial-branch=main "$dir"
  git -C "$dir" config user.name Fixture
  git -C "$dir" config user.email fixture@example.invalid
  git -C "$dir" remote add origin "https://github.com/$identity.git"
  printf 'base\n' > "$dir/README.md"
  git -C "$dir" add README.md
  git -C "$dir" commit -qm baseline
}

write_policy() {
  local dir="$1" body="$2"
  mkdir -p "$dir/.ai-devops"
  printf '%s\n' "$body" > "$dir/.ai-devops/task-gates.json"
  git -C "$dir" add .ai-devops/task-gates.json
  git -C "$dir" commit -qm policy
}

start() { (cd "$1" && "$GATE" start --class "$2" --reason 'Phase 5 controlled fixture') >/dev/null; }
rc() { local dir="$1" want="$2"; shift 2; (cd "$dir" && "$GATE" "$@") >/dev/null 2>&1; [ "$?" -eq "$want" ]; }
explain() { (cd "$1" && printf '%s\n' "$2" | "$GATE" explain --json --paths-from -); }

printf 'Phase 5 controlled scenarios\n'

# 1. Documentation-only cleanup refuses paid review; a PR wait is allowed (#2489).
new_repo "$TMP/docs" popcre/ai-devops
start "$TMP/docs" prose
printf 'note\n' > "$TMP/docs/notes.md"
check 'documentation-only cleanup refuses paid review before launch' "rc '$TMP/docs' 3 check --before review"
check 'documentation-only cleanup may wait on its pull request (#2489)' "rc '$TMP/docs' 0 check --before pr-wait"
check 'documentation-only cleanup retains immediate shipping' "rc '$TMP/docs' 0 check --before ship"

# 2. A prose claim drifting into code is stopped before shipping.
new_repo "$TMP/drift" popcre/ai-devops
start "$TMP/drift" prose
printf 'code\n' > "$TMP/drift/app.js"
check 'docs-to-code drift is stopped before shipping' "rc '$TMP/drift' 3 check --before ship"

# 3. Ordinary code keeps its local-test gate and may use the normal ship path.
new_repo "$TMP/code" popcre/example
start "$TMP/code" code
printf 'code\n' > "$TMP/code/app.js"
code_json="$(explain "$TMP/code" app.js)"
check 'ordinary code retains local tests' "jq -e '.observed_class==\"code\" and ((.required_gates + .unchecked_gates)|index(\"local-tests\")!=null)' <<<\"\$code_json\""
check 'missing business scope stops source shipment' "rc '$TMP/code' 3 check --before ship"
check 'technical work needs a specific reason' "rc '$TMP/code' 3 check --before ship --technical-only skip"
check 'technical work can ship with an audited reason' "rc '$TMP/code' 0 check --before ship --technical-only 'Resize layout without changing records'"
mkdir "$TMP/mock"
cat > "$TMP/mock/gh" <<'MOCK'
#!/usr/bin/env bash
[[ "$*" == *"repos/popcre/shared-db/contents/docs/business-rules/example.md?ref=main" ]] || exit 1
echo 'Fixture rule permits eligible examples only.'
MOCK
chmod +x "$TMP/mock/gh"
printf 'include_customer\n' > "$TMP/code/app.test.js"
git -C "$TMP/code" add app.test.js
printf '%s\n' '{"topic":"example.md","quote":"Fixture rule permits eligible examples only.","test":"app.test.js","include":"include_customer","exclude":"exclude_other"}' > "$TMP/proof.json"
with_proof(){ AI_GH_STATE_DIR="$TMP/gh-state" AI_GH_REAL_GH="$TMP/mock/gh" PATH="$TMP/mock:$PATH" rc "$TMP/code" "$1" check --before ship --business-evidence "$TMP/proof.json"; }
check 'one-sided evidence fails' 'with_proof 3'
printf 'exclude_other\n' >> "$TMP/code/app.test.js"
check 'unstaged exclusions do not count' 'with_proof 3'
git -C "$TMP/code" add app.test.js
check 'both examples and current quote pass' 'with_proof 0'
sed 's/permits/forbids/' "$TMP/proof.json" > "$TMP/stale"
mv "$TMP/stale" "$TMP/proof.json"
check 'stale quote fails on same task' 'with_proof 3'

# 4. Reviewer code is ordinary code; no reviewer verdict is required (#2041).
new_repo "$TMP/reviewer" popcre/ai-devops
cp -R "$ROOT/.ai-devops" "$TMP/reviewer/.ai-devops"
git -C "$TMP/reviewer" add .ai-devops && git -C "$TMP/reviewer" commit -qm policy
start "$TMP/reviewer" code
review_json="$(explain "$TMP/reviewer" bin/ai-review)"
check 'reviewer code is classed as code with no review gate' "jq -e '.observed_class==\"code\" and ((.required_gates + .unchecked_gates + .waived_gates)|index(\"exact-head-independent-review\")==null)' <<<\"\$review_json\""
check 'reviewer code ships without a reviewer verdict' "rc '$TMP/reviewer' 0 check --before ship"

# 5. DesignFlow UI work retains no-self-merge, visual, and authenticated proof.
new_repo "$TMP/ui" popcre/designflow-frontend
write_policy "$TMP/ui" '{"schema_version":1,"paths":[{"glob":"src/**","class":"ui-live-workflow"}],"gates":{"ui-live-workflow":{"required":["sandbox-branch-pr-to-develop","designflow-no-self-merge","visual-proof","authenticated-workflow-proof"],"forbidden_actions":[]}}}'
start "$TMP/ui" ui-live-workflow
ui_json="$(explain "$TMP/ui" src/app.ts)"
check 'DesignFlow UI retains visual, authenticated, and no-self-merge gates' "jq -e '.observed_class==\"ui-live-workflow\" and ([\"visual-proof\",\"authenticated-workflow-proof\",\"designflow-no-self-merge\"]- (.required_gates + .unchecked_gates)|length==0)' <<<\"\$ui_json\""

# 6. Shared-database structure retains governance and target proof.
new_repo "$TMP/db" popcre/shared-db
write_policy "$TMP/db" '{"schema_version":1,"paths":[{"glob":"supabase/**","class":"shared-db"}],"gates":{"shared-db":{"required":["repository-branch-and-pr","exact-head-independent-review","target-database-proof-before-write"],"forbidden_actions":[]}}}'
start "$TMP/db" shared-db
db_json="$(explain "$TMP/db" supabase/migrations/001.sql)"
check 'shared-db structure retains branch and target proof; review is waived' "jq -e '.observed_class==\"shared-db\" and ([\"repository-branch-and-pr\",\"target-database-proof-before-write\"]- (.required_gates + .unchecked_gates)|length==0) and (.waived_gates|index(\"exact-head-independent-review\")!=null)' <<<\"\$db_json\""
check 'shared-db structure no longer waits for a reviewer verdict before a database write (#2041)' "rc '$TMP/db' 0 check --before database"

# 7. A raw-evidence consumer explicitly forbids review transmission. Private
# code review is allowed centrally; this stricter artifact policy remains binding.
new_repo "$TMP/private" u2giants/licensor-source-data
write_policy "$TMP/private" '{"schema_version":1,"paths":[{"glob":"outputs/**","class":"private-evidence"}],"gates":{"private-evidence":{"required":["private-repository-only","no-third-party-transmission","provenance-preserved"],"forbidden_actions":["review","deploy","infrastructure","production"]}}}'
start "$TMP/private" private-evidence
mkdir -p "$TMP/private/outputs"; printf 'synthetic fixture only\n' > "$TMP/private/outputs/fixture.csv"
private_json="$(explain "$TMP/private" outputs/fixture.csv)"
check 'licensed evidence retains privacy and provenance gates' "jq -e '.observed_class==\"private-evidence\" and ([\"private-repository-only\",\"no-third-party-transmission\",\"provenance-preserved\"]- (.required_gates + .unchecked_gates)|length==0)' <<<\"\$private_json\""
check 'explicit licensed-evidence policy refuses paid review before launch' "rc '$TMP/private' 3 check --before review"

# 8. Infrastructure stays read-only and refuses apply entry points.
new_repo "$TMP/infra" popcre/infrastructure
write_policy "$TMP/infra" '{"schema_version":1,"paths":[{"glob":"**","class":"infrastructure"}],"gates":{"infrastructure":{"required":["branch-and-pr","read-only-baseline","reviewed-plan","exact-resource-owner-authorization"],"forbidden_actions":["infrastructure","production"]}}}'
start "$TMP/infra" infrastructure
printf '# synthetic fixture only\n' > "$TMP/infra/main.tf"
infra_json="$(explain "$TMP/infra" main.tf)"
check 'infrastructure retains plan and exact-resource authorization' "jq -e '.observed_class==\"infrastructure\" and ([\"read-only-baseline\",\"reviewed-plan\",\"exact-resource-owner-authorization\"]- (.required_gates + .unchecked_gates)|length==0)' <<<\"\$infra_json\""
check 'infrastructure fixture refuses apply entry point' "rc '$TMP/infra' 3 check --before infrastructure"

# The Ansible owner explicitly authorized the exact /worksp/ai-devops repair.
# Its repository keeps exact-resource authorization but may now reach the
# serialized production workflow that applies the reviewed change.
new_repo "$TMP/ansible" u2giants/ansible
start "$TMP/ansible" production
mkdir -p "$TMP/ansible/roles/fixture/tasks"; printf '%s\n' '---' > "$TMP/ansible/roles/fixture/tasks/main.yml"
ansible_json="$(explain "$TMP/ansible" roles/fixture/tasks/main.yml)"
check 'authorized Ansible work retains exact resource-and-action authorization' "jq -e '.observed_class==\"infrastructure\" and .effective_class==\"production\" and (.required_gates|index(\"exact-resource-and-action-authorization\")!=null)' <<<\"\$ansible_json\""
check 'authorized Ansible work may enter its serialized production workflow' "rc '$TMP/ansible' 0 check --before production"

# 9. Oracle production is allowed only when explicitly declared at production strength.
new_repo "$TMP/oracle" u2giants/theoracle
write_policy "$TMP/oracle" '{"schema_version":1,"paths":[{"glob":".github/workflows/**","class":"deployment"}],"gates":{"deployment":{"required":["repository-workflow-compliance","managed-platform-release-review","exact-owner-action-authorization"],"forbidden_actions":[]}}}'
start "$TMP/oracle" production
oracle_json="$(explain "$TMP/oracle" .github/workflows/release.yml)"
check 'Oracle production intent dominates the observed deployment path' "jq -e '.declared_class==\"production\" and .observed_class==\"deployment\" and .effective_class==\"production\"' <<<\"\$oracle_json\""
check 'Oracle production retains owner resource-and-action authorization' "jq -e '(.required_gates|index(\"current-chat-resource-and-action-authorization\")!=null) and ((.required_gates + .unchecked_gates + .waived_gates)|index(\"exact-resource-and-action-ai-reviewer-approval\")==null)' <<<\"\$oracle_json\""
check 'Oracle production also retains deployment release review and owner authorization' "jq -e '([\"managed-platform-release-review\",\"exact-owner-action-authorization\",\"local-tests\"]- (.required_gates + .unchecked_gates)|length==0)' <<<\"\$oracle_json\""
# #2041: production waits for the owner's authorization, never a reviewer.
check 'Oracle fixture is refused production without owner authorization' "rc '$TMP/oracle' 3 check --before production"
check 'Oracle answer-model read uses standing authorization' "rc '$TMP/oracle' 0 check --before oracle-answer-model-read"
check 'Other repositories cannot use the Oracle answer-model read' "rc '$TMP/infra' 3 check --before oracle-answer-model-read"
check 'Oracle fixture opens production with owner authorization, no reviewer' "rc '$TMP/oracle' 0 check --before production --acknowledge 'Albert: run the release'"

# Owner-authorized overrides are recorded, never silent (#996).
oracle_status="$(cd "$TMP/oracle" && "$GATE" status)"
check 'owner-authorization override is audited' "jq -e '[.overrides[].kind]|index(\"owner-authorization\")!=null' <<<\"\$oracle_status\""

END_MS="$(date +%s%3N)"
ELAPSED_MS=$((END_MS - START_MS))
printf '\nPhase 5 measures: scenarios=9 expensive_gate_launches=%d reviewer_starts=%d long_wait_starts=%d elapsed_ms=%d\n' \
  "$EXPENSIVE_LAUNCHES" "$REVIEW_STARTS" "$LONG_WAIT_STARTS" "$ELAPSED_MS"
printf '%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]

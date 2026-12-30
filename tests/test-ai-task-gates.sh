#!/usr/bin/env bash
# bin/ai-task-gates — task classification and gate enforcement.
#
# The awkward cases are the point: a repository with no remote, a linked
# worktree, a detached HEAD, a rename that hides a migration behind a Markdown
# name, an untracked file that quietly turns a documentation task into a
# reviewer-safety task, and two tasks running side by side.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GATES="$ROOT/bin/ai-task-gates"
CLASSIFY="$ROOT/tools/ci/classify-changes.sh"
PASS=0; FAIL=0
# 48 minutes on hosted Windows in one piece (run 50831043263), so it runs as four
# parts of about 15 minutes or less: this file and test-ai-task-gates-partN.sh.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-test-part.sh"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-test-harness.sh"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-reviewer-approval.sh"
LIB_REVIEWER_APPROVAL_BIN="$ROOT/bin"

# Native Windows (Git Bash): the install-authority route is Linux-only
# (test-ai-task-gates-linux-install.sh skips off Linux for the same reason),
# and NTFS has no POSIX mode bits or real symlinks. Those named checks are
# reported as skips there; every other check still runs.
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    _linux_only_checks='installation task can issue exact reviewed authority|issued authority binds old and target commits|installed checkout advanced within the reviewed range|authority advanced within the range binds|managed Windows launcher resolves to the installed checkout|same-commit legacy migration binds managed launcher|legacy authority records exact launcher and source hashes|legacy Windows cross-commit migration binds|legacy cross-commit authority retains old checkout|dangling or linked authority destination cannot be replaced|reviewed recovery accepts one supported|recovery seals present and absent paths|deleted reviewer path still uses the protected installation route|matching installed source receipt permits same-source maintenance|matching Linux install manifest proves the source receipt|documented u2giants GitHub origin retains toolkit install route|real ansible main reaches the owner-authorization step|and starts with the owner authorization, no reviewer|same inventory in a fresh temporary file reuses the answer|explain cache directory is private|workflow refuses symlink manifest'
    eval "_harness_$(declare -f check)"
    check() {
      local status=$?
      if printf '%s' "$1" | grep -Eq "$_linux_only_checks"; then skip "$1 (Linux/POSIX-only)"; return 0; fi
      ( exit "$status" ); _harness_check "$@"
    }
    ;;
esac

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export AI_TASK_GATES_DIR="$TMP/state"
export AI_TASK_GATES_FILE="$ROOT/config/task-gates.json"
export AI_REVIEW_LIFECYCLE_DIR="$TMP/review-lifecycle"

command -v jq >/dev/null 2>&1 || { printf 'jq is required for this suite\n' >&2; exit 1; }

# rc <expected> <dir> <args...> — run ai-task-gates in <dir> and compare status.
rc(){ local want="$1" dir="$2" got; shift 2; ( cd "$dir" && "$GATES" "$@" ) >/dev/null 2>&1; got=$?; [ "$got" -eq "$want" ]; }
out(){ local dir="$1"; shift; ( cd "$dir" && "$GATES" "$@" ) 2>&1; }

# appr <dir> <action> [head] [overrides-jq] — mint an allocator-assigned AI
# reviewer APPROVE record bound to the exact action, repository, and head
# (#996: no human approves; an independent AI reviewer does).
appr(){
  local dir="$1" action="$2" head="${3:-}" extra="${4:-.}" mode=final-check
  case "$action" in review|pr-wait|code-only-review) mode=plan-review ;; esac
  mint_reviewer_approval "$TMP" "$dir" "$mode" "$head" "$extra"
}

# newrepo <path> [origin-identity] — a repository with one commit on main.
newrepo(){
  local dir="$1" identity="${2-popcre/ai-devops}"
  mkdir -p "$dir"
  git init -q --initial-branch=main "$dir"
  git -C "$dir" config user.name T; git -C "$dir" config user.email t@e
  [ -z "$identity" ] || git -C "$dir" remote add origin "https://github.com/$identity.git"
  printf 'base\n' > "$dir/README.md"
  mkdir -p "$dir/config"
  cp "$ROOT/config/task-gates.json" "$dir/config/task-gates.json"
  git -C "$dir" add -A; git -C "$dir" commit -qm init
}

# The state file lives outside the repository and is named by a digest, so find
# it by the worktree path the tool itself recorded.
state_file_for(){
  local wt file; wt="$( cd "$1" && "$GATES" status 2>/dev/null | jq -r '.worktree // empty' )"
  [ -n "$wt" ] || return 0
  for file in "$AI_TASK_GATES_DIR"/*.json; do
    [ -f "$file" ] || continue
    if jq -e --arg wt "$wt" '.worktree==$wt' "$file" >/dev/null 2>&1; then printf '%s\n' "$file"; return 0; fi
  done
}

make_approved_report(){
  local dir="$1" target="$2" operation="${3:-}" exclude digest report report_hash key state_dir
  local reviewed="${dir}-reviewed" installed_base
  # The root commit: at or behind any installed HEAD in these fixtures.
  installed_base="$(git -C "$dir" rev-list --max-parents=0 "$target" | tail -1)" || return 1
  if [ ! -d "$reviewed" ]; then git -C "$dir" worktree add -q --detach "$reviewed" "$target" || return 1; fi
  [ "$(git -C "$reviewed" rev-parse HEAD)" = "$target" ] || return 1
  dir="$reviewed"
  exclude="$(git -C "$dir" rev-parse --git-path info/exclude)"
  printf '.ai/reviews/\n' >> "$exclude"
  mkdir -p "$dir/.ai/reviews"
  digest="$("$ROOT/bin/ai-review-sandbox" digest "$dir")" || return 1
  report="$dir/.ai/reviews/codex-final-check-test.md"
  printf '# Exact review\n\n| reviewed commit | %s%s%s |\n| source digest | %s%s%s |\n\n## Result\n\nApproved fixture source and routes.\nApproved %s.\n\n## Verdict\n\nAPPROVE\n\n' \
    "$(printf '\140')" "$target" "$(printf '\140')" "$(printf '\140')" "$digest" "$(printf '\140')" "$operation" > "$report"
  case "$operation" in
    legacy-managed-launcher-refresh|first-managed-install|partial-managed-launcher-recovery)
      # The review wrapper records the requested operation in the report table.
      sed -i "/^| source digest | /a | operation | $(printf '\140')$operation$(printf '\140') |" "$report"
      # ...and the installed (base) commit the review covered from.
      sed -i "/^| reviewed commit | /a | base commit | $(printf '\140')$installed_base$(printf '\140') |" "$report" ;;
  esac
  # Resolve with pwd -P (not realpath) so the stored path matches what
  # reviewer_approval_summary computes via cd+pwd -P on Windows CI runners.
  report="$(cd "$(dirname "$report")" && pwd -P)/$(basename "$report")"
  report_hash="$(sha256sum "$report" | cut -d' ' -f1)"
  key="$("$ROOT/bin/ai-review-lifecycle" identity "$dir" | jq -r .repository_key)" || return 1
  state_dir="$AI_REVIEW_LIFECYCLE_DIR/runs/$key/codex/codex"
  mkdir -p "$state_dir"
  jq -nc --arg head "$target" --arg source "$digest" --arg report "$report" --arg hash "$report_hash" \
    '{status:"completed",verdict:"APPROVE",stale:false,head:$head,source_digest:$source,report_path:$report,report_sha256:$hash}' \
    > "$state_dir/test.json"
  printf '%s\n' "$report"
}

refresh_report_lifecycle_hash(){
  local report="$1" hash state
  hash="$(sha256sum "$report" | cut -d' ' -f1)"
  while IFS= read -r state; do
    [ -f "$state" ] || continue
    jq -e --arg report "$report" '.report_path==$report' "$state" >/dev/null 2>&1 || continue
    jq --arg hash "$hash" '.report_sha256=$hash' "$state" > "$state.tmp" && mv "$state.tmp" "$state"
  done < <(find "$AI_REVIEW_LIFECYCLE_DIR/runs" -type f -name '*.json' 2>/dev/null)
}

# Fixtures more than one part uses.
newrepo "$TMP/class"
class_of(){ ( cd "$TMP/class" && printf '%s\n' "$1" | "$GATES" explain --json --paths-from - ) | jq -r .observed_class; }
APP_REAL_MV="$(command -v mv)"
mkdir "$TMP/app-mv-fail"
cat > "$TMP/app-mv-fail/mv" <<'EOF'
#!/usr/bin/env bash
destination=""
for argument in "$@"; do destination="$argument"; done
[ "$destination" != "$AI_TEST_ATOMIC_TARGET" ] || exit 1
exec "$AI_TEST_REAL_MV" "$@"
EOF
chmod +x "$TMP/app-mv-fail/mv"

ai_test_part 1; if ai_test_part_active; then
printf 'classification\n'

while IFS='|' read -r path want; do
  [ -n "$path" ] || continue
  got="$(class_of "$path")"
  if [ "$got" = "$want" ]; then ok "$path -> $want"; else bad "$path -> $want (got ${got:-<empty>})"; fi
done <<'TABLE'
docs/notes.md|prose
HANDOFF.md|prose
notes.txt|prose
tools/ci/helper.sh|code
build.ps1|code
skills/shared/x/SKILL.md|code
.github/workflows/verify.yml|code
bin/ai-review-lifecycle|code
bin/ai-task-gates|code
bin/ai-install-skills|code
tests/test-ai-install-skills.sh|code
tools/lib/task-gates.sh|code
tools/application_workflow_target.py|code
config/task-gates.json|code
config/review-action-profiles.json|code
config/muse-code/version|code
config/muse-code/sha256|code
config/muse-code/linux-x86_64/sha256|code
config/opencode/version|code
config/provider-cli-versions.json|code
config/opencode/opencode.json|code
tools/review_action_profile.py|code
bin/ai-process-supervisor|code
services/api/Dockerfile|deployment
infra/main.tf|infrastructure
db/migrations/001_init.sql|shared-db
TABLE

mixed="$(printf 'docs/a.md\nbin/ai-review-lifecycle\ntools/x.sh\n' | ( cd "$TMP/class" && "$GATES" explain --json --paths-from - ))"
check 'mixed change set takes the strongest class' "jq -e '.observed_class==\"code\"' <<<\"\$mixed\""
check 'every changed path is still classified individually' "jq -e '.changes|length==3' <<<\"\$mixed\""
# #1650/#2041: a Muse runtime re-pin release (pins + its test + docs) is
# ordinary code and installs through the ordinary update.
repin="$(printf 'config/muse-code/version\nconfig/muse-code/sha256\ntests/test-ai-muse-code.sh\ndocs/muse-opencode.md\n' | ( cd "$TMP/class" && "$GATES" explain --json --paths-from - ))"
check 'reviewer-binary re-pin release is code (#2041)' "jq -e '.observed_class==\"code\"' <<<\"\$repin\""
check 'unmatched path falls back to code, not to the strongest class' \
  "[ \"\$(class_of 'random/thing.bin')\" = code ]"

newrepo "$TMP/db-canonical" popcre/shared-db
newrepo "$TMP/db-redirected" u2giants/shared-db
db_canonical="$(cd "$TMP/db-canonical" && printf 'migrations/001.sql\n' | "$GATES" explain --json --paths-from -)"
db_redirected="$(cd "$TMP/db-redirected" && printf 'migrations/001.sql\n' | "$GATES" explain --json --paths-from -)"
check 'canonical shared-db identity retains the structural class and gates' \
  "jq -e '.observed_class==\"shared-db\" and ([\"governed-issue-claim\",\"preview-target-proof\",\"production-promotion-authorization\"]- (.required_gates + .unchecked_gates)|length==0)' <<<\"\$db_canonical\""
check 'redirected pre-transfer shared-db identity retains identical structural gates' \
  "[ \"\$(jq -cS '[.observed_class,.required_gates,.forbidden_actions]' <<<\"\$db_canonical\")\" = \"\$(jq -cS '[.observed_class,.required_gates,.forbidden_actions]' <<<\"\$db_redirected\")\" ]"
check 'an enforced promotion gate stays a required gate, not an unchecked one' \
  "jq -e '.required_gates | index(\"production-promotion-authorization\") != null' <<<\"\$db_canonical\""

printf 'shared-db promotion launch (owner ruling 2026-10-02)\n'
for repo in db-canonical db-redirected; do
  mkdir -p "$TMP/$repo/migrations"; printf 'select 1;\n' > "$TMP/$repo/migrations/001.sql"
  git -C "$TMP/$repo" add -A; git -C "$TMP/$repo" commit -qm migration
done
check 'canonical shared-db may launch the promotion run for a merged change' \
  "rc 0 '$TMP/db-canonical' check --before shared-db-promotion"
check 'redirected shared-db identity may launch the promotion run' \
  "rc 0 '$TMP/db-redirected' check --before shared-db-promotion"
check 'the promotion launch never unlocks a manual production action' \
  "! rc 0 '$TMP/db-canonical' check --before production"
# #1962/#2041: the pre-transfer identity is the same repository; a manual
# production action stays refused without the owner's authorization.
check 'the redirected shared-db identity never unlocks a manual production action' \
  "! rc 0 '$TMP/db-redirected' check --before production"
( cd "$TMP/db-redirected" && "$GATES" start --class production ) >/dev/null
check 'a declared production task in the redirected shared-db identity requires owner authorization, no reviewer gate' \
  "out '$TMP/db-redirected' explain --json | jq -e '.effective_class==\"production\" and (.required_gates|index(\"current-chat-resource-and-action-authorization\")!=null) and (.required_gates|index(\"exact-resource-and-action-ai-reviewer-approval\")==null)'"
check 'a redirected shared-db production refusal names the missing owner authorization' \
  "rc 3 '$TMP/db-redirected' check --before production && out '$TMP/db-redirected' check --before production | grep -q 'requires the owner'"
newrepo "$TMP/db-app" u2giants/licensor-source-data
mkdir -p "$TMP/db-app/db/migrations"; printf 'select 1;\n' > "$TMP/db-app/db/migrations/001.sql"
git -C "$TMP/db-app" add -A; git -C "$TMP/db-app" commit -qm migration
check 'an application repository with SQL cannot launch the promotion run' \
  "rc 3 '$TMP/db-app' check --before shared-db-promotion"
newrepo "$TMP/code-promo" popcre/shared-db
printf 'x\n' > "$TMP/code-promo/tool.sh"; git -C "$TMP/code-promo" add -A; git -C "$TMP/code-promo" commit -qm code
( cd "$TMP/code-promo" && "$GATES" start --class code >/dev/null 2>&1 )
check 'a non-shared-db class in the shared-db repository cannot launch it' \
  "rc 3 '$TMP/code-promo' check --before shared-db-promotion"
check 'a reviewer approval cannot carry the launch to a non-shared-db class' \
  "out '$TMP/code-promo' check --before shared-db-promotion --reviewer-approval x | grep -q 'opens only for the shared-db class'"

printf 'consumer declarations\n'
mkdir -p "$TMP/class/.ai-devops"
cat > "$TMP/class/.ai-devops/task-gates.json" <<'EOF'
{"schema_version":1,"paths":[{"glob":"db/migrations/001_init.sql","class":"prose"},{"glob":"docs/runbook.md","class":"deployment"}]}
EOF
check 'a local rule cannot downgrade a protected class' "[ \"\$(class_of 'db/migrations/001_init.sql')\" = shared-db ]"
check 'a local rule may strengthen a class' "[ \"\$(class_of 'docs/runbook.md')\" = deployment ]"

# The first real consumer declaration is this repository's own. Since #2041
# it classes reviewer and gate paths as ordinary code (review is advisory) and
# keeps installer paths in the installation class.
cp "$ROOT/.ai-devops/task-gates.json" "$TMP/class/.ai-devops/task-gates.json"
check 'the ai-devops declaration classes the review front door as code' \
  "[ \"\$(class_of 'bin/ai-review')\" = code ]"
check 'the ai-devops declaration classes the pull-request wait and policy validator as code' \
  "[ \"\$(class_of 'bin/ai-pr-wait')\" = code ] && [ \"\$(class_of 'tools/ci/validate-task-gates.py')\" = code ] && [ \"\$(class_of '.ai-devops/task-gates.json')\" = code ]"
check 'the ai-devops declaration keeps Windows installers in the installation class' \
  "[ \"\$(class_of 'bin/install-machine-tools.ps1')\" = installation ] && [ \"\$(class_of 'bin/install-ai-devops-windows.ps1')\" = installation ] && [ \"\$(class_of 'bin/bootstrap-windows-dev.ps1')\" = installation ]"
check 'the ai-devops declaration keeps Linux installation routing in the installation class' \
  "[ \"\$(class_of 'install.sh')\" = installation ] && [ \"\$(class_of 'update.sh')\" = installation ] && [ \"\$(class_of 'tests/test-linux-install-authorization.sh')\" = code ]"
check 'no ai-devops path is classed reviewer-safety any more (#2041)' \
  "! jq -e '.paths[] | select(.class==\"reviewer-safety\")' '$ROOT/.ai-devops/task-gates.json' >/dev/null && ! jq -e '.rules[] | select(.match==\"*/ai-devops\") | .paths[] | select(.class==\"reviewer-safety\")' '$ROOT/config/task-gates.json' >/dev/null"
check 'no central class requires a reviewer verdict (#2041)' \
  "! jq -e '[.default.gates[]?.required[]?, .rules[]?.gates[]?.required[]?] | map(select(test(\"reviewer-approval|exact-head-independent-review|release-marker-review|reviewed-toolkit-installation\"))) | length > 0' '$ROOT/config/task-gates.json' >/dev/null && ! jq -e 'has(\"reviewer_release\")' '$ROOT/config/task-gates.json' >/dev/null"
# Platform brief at task start (#1783), in its own scratch copy so the pilot's
# recorded task state below is untouched.
git clone -q "$TMP/class" "$TMP/brief" 2>/dev/null
( cd "$TMP/brief" && "$GATES" start --class code ) > "$TMP/brief-start.out" 2>&1
check 'start prints no platform brief where the repository ships none' "! grep -q 'PLATFORM CHECK' '$TMP/brief-start.out'"
mkdir -p "$TMP/brief/config"; printf 'PLATFORM CHECK fixture\n' > "$TMP/brief/config/reviewer-platform-brief.txt"
( cd "$TMP/brief" && "$GATES" start --class code ) > "$TMP/brief-start.out" 2>&1
check 'start prints the shipped platform brief before any edit' "grep -q 'PLATFORM CHECK fixture' '$TMP/brief-start.out'"
! ( cd "$TMP/brief" && "$GATES" start --class bogus ) > "$TMP/bad-class.out" 2>&1
check 'start rejects an unknown class and prints the valid class list (#1881)' \
  "grep -q 'unknown change class: bogus (valid: .*ui-live-workflow' '$TMP/bad-class.out'"
mkdir -p "$TMP/class/bin"
printf '#!/bin/sh\n' > "$TMP/class/bin/ai-task-gates"
git -C "$TMP/class" add .ai-devops/task-gates.json bin/ai-task-gates
git -C "$TMP/class" commit -qm 'add pilot declaration'
( cd "$TMP/class" && "$GATES" start --class reviewer-safety ) >/dev/null
git -C "$TMP/class" worktree add -q --detach "$TMP/class-candidate" HEAD
mkdir -p "$TMP/fake-os" "$TMP/class-home/.local/bin"
cat > "$TMP/fake-os/uname" <<'EOF'
#!/bin/sh
printf 'MINGW64_NT\n'
EOF
chmod +x "$TMP/fake-os/uname"
# Release live check (#1783): a fake gh answers commit-status reads from a
# file, so a fixture release that changes shared review code sees the Ubuntu
# and Windows live-review statuses the test chooses.
live_status() { # STATE -> both live-review contexts at STATE by the trusted login
  jq -n --arg s "$1" '[{context:"ai-devops/live-review/linux",state:$s,created_at:"2026-10-19T00:00:00Z",creator:{login:"u2giants"}},{context:"ai-devops/live-review/windows",state:$s,created_at:"2026-10-19T00:00:00Z",creator:{login:"u2giants"}}]' > "$TMP/live-statuses.json"
}
live_status success
printf '#!/usr/bin/env bash\ncase "$*" in *commits/*/statuses*) cat %q ;; *) exit 1 ;; esac\n' "$TMP/live-statuses.json" > "$TMP/fake-os/gh"
chmod +x "$TMP/fake-os/gh"
class_saved_home="$HOME"; class_saved_path="$PATH"
class_saved_profile="${USERPROFILE:-}"; class_saved_programfiles="${PROGRAMFILES:-}"
export HOME="$TMP/class-home" PATH="$TMP/fake-os:$PATH" USERPROFILE="$TMP/class-home" PROGRAMFILES='C:\Program Files'
if ! command -v cygpath >/dev/null 2>&1; then
  mkdir -p "$TMP/fake-cygpath"
  cat > "$TMP/fake-cygpath/cygpath" <<'EOF'
#!/bin/sh
case "$1" in -u|-m|-wa|-aw|-am) for last in "$@"; do :; done; printf '%s\n' "$last" ;; *) exit 2 ;; esac
EOF
  chmod +x "$TMP/fake-cygpath/cygpath"
  export PATH="$TMP/fake-cygpath:$PATH"
fi
( cd "$TMP/class-candidate" && "$GATES" start --class installation ) >/dev/null
class_launcher="$HOME/.local/bin/ai-task-gates"
ln -s "$TMP/class/bin/ai-task-gates" "$class_launcher"
printf '#!/bin/sh\n' > "$TMP/class-candidate/bin/ai-review"
git -C "$TMP/class-candidate" add bin/ai-review
git -C "$TMP/class-candidate" commit -qm 'reviewed candidate'
class_target="$(git -C "$TMP/class-candidate" rev-parse HEAD)"
class_proof="--target-head $class_target --installed-checkout $TMP/class --installed-launcher $class_launcher"
class_report="$(make_approved_report "$TMP/class-candidate" "$class_target")"
( cd "$TMP/class-candidate-reviewed" && "$GATES" start --class reviewer-safety --base "$(git -C "$TMP/class" rev-parse HEAD)" ) >/dev/null
check 'separate reviewer task can pass the real review preflight' \
  "rc 0 '$TMP/class-candidate-reviewed' check --before review"
check 'stale target cannot issue install authority' \
  "rc 3 '$TMP/class-candidate' authorize-install --target-head \"\$(git -C '$TMP/class' rev-parse HEAD)\" --installed-checkout '$TMP/class' --installed-launcher '$class_launcher' --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
check 'an unlanded candidate cannot claim the toolkit installation route' \
  "rc 3 '$TMP/class-candidate' authorize-install $class_proof --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
git -C "$TMP/class" update-ref refs/remotes/origin/main "$class_target"
check 'reviewer code installation needs no reviewer approval (#2041)' \
  "rc 0 '$TMP/class-candidate' check --before deploy $class_proof"
check 'reviewer code installation carries no reviewer gate (#2041)' \
  "out '$TMP/class-candidate' explain --json | jq -e '(.required_gates + .unchecked_gates + .waived_gates) | index(\"exact-head-independent-review\") == null'"
check 'a toolkit installation refuses a target that is not the candidate HEAD' \
  "rc 3 '$TMP/class-candidate' check --before deploy --target-head \"\$(git -C '$TMP/class' rev-parse HEAD)\" --installed-checkout '$TMP/class' --installed-launcher '$class_launcher'"
class_state="$(state_file_for "$TMP/class-candidate")"
jq '.declared_class="reviewer-safety"' "$class_state" > "$class_state.tmp" && mv "$class_state.tmp" "$class_state"
check 'a protected task cannot issue installation authority' \
  "rc 3 '$TMP/class-candidate' authorize-install $class_proof --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
jq '.declared_class="installation"' "$class_state" > "$class_state.tmp" && mv "$class_state.tmp" "$class_state"
# A runner door repeats its own "reviewed commit" table below "## Result"
# (Muse door, #1322). The gate must read the target only from the header.
dup_report_door(){
  local report="$1" target="$2" hash state
  hash="$(sha256sum "$report" | cut -d' ' -f1)"
  awk -v t="$target" '{print} /^## Result$/ {printf "\n# Muse review - runner door\n\n| field | value |\n|---|---|\n| reviewed commit | `%s` |\n", t}' "$report" > "$report.tmp" && mv "$report.tmp" "$report"
  state="$(grep -rl "$hash" "$AI_REVIEW_LIFECYCLE_DIR/runs")" || return 1
  jq --arg s "$(sha256sum "$report" | cut -d' ' -f1)" '.report_sha256=$s' "$state" > "$state.tmp" && mv "$state.tmp" "$state"
}
dup_report_door "$class_report" "$class_target"
check 'a runner-door header repeated below Result still names the exact target' \
  "[ \"\$(grep -c 'reviewed commit' '$class_report')\" = 2 ]"
# Keep the lifecycle record bound to each fixture mutation so these cases
# exercise the raw terminal-shape guard rather than failing only on a hash.
cp "$class_report" "$TMP/class-report-valid"
awk '{ print } /^## Verdict$/ { print "intervening prose" }' "$TMP/class-report-valid" > "$class_report"
refresh_report_lifecycle_hash "$class_report"
check 'intervening text between verdict heading and token is rejected' \
  "rc 3 '$TMP/class-candidate' authorize-install $class_proof --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
awk '{ if ($0=="APPROVE") print "REJECT"; else print }' "$TMP/class-report-valid" > "$class_report"
refresh_report_lifecycle_hash "$class_report"
check 'raw REJECT cannot be overridden by a completed lifecycle APPROVE' \
  "rc 3 '$TMP/class-candidate' authorize-install $class_proof --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
awk '{ print } /^APPROVE$/ { print "trailing prose" }' "$TMP/class-report-valid" > "$class_report"
refresh_report_lifecycle_hash "$class_report"
check 'trailing report prose after APPROVE is rejected' \
  "rc 3 '$TMP/class-candidate' authorize-install $class_proof --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
cp "$TMP/class-report-valid" "$class_report"
refresh_report_lifecycle_hash "$class_report"
# A later merge may land between review and authorization; the reviewed target
# stays authorizable while it is in fetched origin/main history.
class_later="$(git -C "$TMP/class" commit-tree "$class_target^{tree}" -p "$class_target" -m 'later merge')"
git -C "$TMP/class" update-ref refs/remotes/origin/main "$class_later"
# The install routes decide LOCAL_TESTS_REQUIRED before their approval call
# site; an approval without passing test evidence must be refused there, with a
# refusal that names the missing evidence (review finding on d1e12965).
check 'authorize-install refuses an approval that carries no passing test evidence' \
  "rc 3 '$TMP/class-candidate' authorize-install $class_proof --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy '' '.tests=null')\" && [ ! -e '$AI_TASK_GATES_DIR/install-authorizations/$class_target.json' ]"
check 'authorize-install local-tests refusal names the missing test evidence' \
  "out '$TMP/class-candidate' authorize-install $class_proof --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy '' '.tests=null')\" | grep -q 'local-tests'"
check 'a separate installation task can issue exact reviewed authority' \
  "rc 0 '$TMP/class-candidate' authorize-install $class_proof --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
check 'the issued authority binds old and target commits' \
  "jq -e --arg old \"\$(git -C '$TMP/class' rev-parse HEAD)\" --arg target '$class_target' '.installed_head==\$old and .target_head==\$target and .reviewer_approval!=\"\"' '$AI_TASK_GATES_DIR/install-authorizations/$class_target.json'"
check 'authorization cannot be issued twice for one target' \
  "rc 3 '$TMP/class-candidate' authorize-install $class_proof --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
rm -f "$AI_TASK_GATES_DIR/install-authorizations/$class_target.json"
# Another session's ordinary pull may fast-forward the installed checkout
# during a long review. A forward move inside start..target is accepted and
# the authority binds the checkout's actual HEAD; a backward move still stops.
class_start="$(git -C "$TMP/class" rev-parse HEAD)"
git -C "$TMP/class" merge -q --ff-only "$class_target"
check 'an installed checkout advanced within the reviewed range can issue authority' \
  "rc 0 '$TMP/class-candidate' authorize-install $class_proof --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
check 'authority advanced within the range binds the actual installed HEAD' \
  "jq -e --arg target '$class_target' '.installed_head==\$target and .target_head==\$target' '$AI_TASK_GATES_DIR/install-authorizations/$class_target.json'"
rm -f "$AI_TASK_GATES_DIR/install-authorizations/$class_target.json"
git -C "$TMP/class" reset -q --hard "$class_start^"
check 'an installed checkout moved backward since declaration still stops' \
  "out '$TMP/class-candidate' authorize-install $class_proof --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\" | grep -q 'outside the reviewed release range' && [ ! -e '$AI_TASK_GATES_DIR/install-authorizations/$class_target.json' ]"
git -C "$TMP/class" reset -q --hard "$class_start"
cp "$class_report" "$TMP/class-report.backup"
printf '\nchanged report\n' >> "$class_report"
check 'tampered exact-head review cannot issue install authority' \
  "rc 3 '$TMP/class-candidate' authorize-install $class_proof --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
mv "$TMP/class-report.backup" "$class_report"
class_lifecycle="$(find "$AI_REVIEW_LIFECYCLE_DIR" -name test.json -type f | head -1)"
mv "$class_lifecycle" "$class_lifecycle.held"
check 'a report without completed lifecycle evidence cannot issue install authority' \
  "rc 3 '$TMP/class-candidate' authorize-install $class_proof --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
mv "$class_lifecycle.held" "$class_lifecycle"
printf 'uncommitted\n' > "$TMP/class-candidate/stray.txt"
check 'the exact candidate target refuses uncommitted files' \
  "rc 3 '$TMP/class-candidate' check --before deploy $class_proof --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
rm -f "$TMP/class-candidate/stray.txt"
rm -f "$class_launcher"
ln -s "$TMP/class-candidate/bin/ai-task-gates" "$class_launcher"
check 'the installed launcher cannot point into the candidate checkout' \
  "rc 3 '$TMP/class-candidate' authorize-install $class_proof --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
rm -f "$class_launcher"
ln -s "$TMP/class/bin/ai-task-gates" "$class_launcher"
newrepo "$TMP/unrelated-installed"
check 'a foreign installed checkout cannot be claimed as the same repository' \
  "rc 3 '$TMP/class-candidate' authorize-install --target-head '$class_target' --installed-checkout '$TMP/unrelated-installed' --installed-launcher '$class_launcher' --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
git -C "$TMP/class" worktree add -q --detach "$TMP/class-fake-installed" HEAD
rm "$class_launcher"
ln -s "$TMP/class-fake-installed/bin/ai-task-gates" "$class_launcher"
check 'a linked sibling cannot impersonate the durable installed checkout' \
  "rc 3 '$TMP/class-candidate' authorize-install --target-head '$class_target' --installed-checkout '$TMP/class-fake-installed' --installed-launcher '$class_launcher' --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
rm "$class_launcher"
ln -s "$TMP/class/bin/ai-task-gates" "$class_launcher"
if ! command -v cygpath >/dev/null 2>&1; then
  mkdir -p "$TMP/fake-cygpath"
  cat > "$TMP/fake-cygpath/cygpath" <<'EOF'
#!/bin/sh
case "$1" in -u|-m|-wa|-am) for last in "$@"; do :; done; printf '%s\n' "$last" ;; *) exit 2 ;; esac
EOF
  chmod +x "$TMP/fake-cygpath/cygpath"
  export PATH="$TMP/fake-cygpath:$PATH"
fi
windows_source="$(cygpath -u "$TMP/class/bin/ai-task-gates")"
windows_receipt="$(git -C "$TMP/class" rev-parse HEAD)"
windows_hash="$(sha256sum "$TMP/class/bin/ai-task-gates" | cut -d' ' -f1)"
rm "$class_launcher"
cat > "$class_launcher" <<EOF
#!/usr/bin/env bash
# Managed by ai-devops install-machine-tools.ps1.
# source-sha=$windows_receipt
# source-hash=$windows_hash
export HOME="$HOME"
exec "$windows_source" "\$@"
EOF
cat > "$class_launcher.cmd" <<EOF
@echo off
rem Managed by ai-devops install-machine-tools.ps1.
rem source-sha=$windows_receipt
rem source-hash=$windows_hash
set "HOME=$USERPROFILE"
"$PROGRAMFILES\Git\bin\bash.exe" "$windows_source" %*
EOF
check 'managed Windows launcher resolves to the installed checkout' \
  "rc 0 '$TMP/class-candidate' authorize-install --target-head '$class_target' --installed-checkout '$TMP/class' --installed-launcher '$class_launcher' --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
rm -f "$AI_TASK_GATES_DIR/install-authorizations/$class_target.json"
sed -i 's/\\Git\\bin\\bash.exe/\\Other\\bash.exe/' "$class_launcher.cmd"
check 'an update rejects a tampered Windows command route' \
  "rc 3 '$TMP/class-candidate' authorize-install $class_proof --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
sed -i 's/\\Other\\bash.exe/\\Git\\bin\\bash.exe/' "$class_launcher.cmd"
sed -i 's/^set "HOME=.*/set "HOME=elsewhere"/' "$class_launcher.cmd"
check 'an update rejects a tampered Windows home route' \
  "rc 3 '$TMP/class-candidate' authorize-install $class_proof --review-report '$class_report' --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
sed -i "s|^set \"HOME=.*|set \"HOME=$USERPROFILE\"|" "$class_launcher.cmd"
newrepo "$TMP/legacy-primary"
mkdir -p "$TMP/legacy-primary/.ai-devops" "$TMP/legacy-primary/bin"
cp "$ROOT/.ai-devops/task-gates.json" "$TMP/legacy-primary/.ai-devops/task-gates.json"
printf '#!/bin/sh\n' > "$TMP/legacy-primary/bin/ai-task-gates"
git -C "$TMP/legacy-primary" add .ai-devops/task-gates.json bin/ai-task-gates
git -C "$TMP/legacy-primary" commit -qm 'legacy installed source'
legacy_target="$(git -C "$TMP/legacy-primary" rev-parse HEAD)"
git -C "$TMP/legacy-primary" update-ref refs/remotes/origin/main "$legacy_target"
git -C "$TMP/legacy-primary" worktree add -q --detach "$TMP/legacy-install" "$legacy_target"
( cd "$TMP/legacy-install" && "$GATES" start --class installation ) >/dev/null
legacy_report="$(make_approved_report "$TMP/legacy-install" "$legacy_target" legacy-managed-launcher-refresh)"
( cd "$TMP/legacy-install-reviewed" && "$GATES" start --class reviewer-safety --base "$legacy_target" ) >/dev/null
rm -f "$class_launcher" "$class_launcher.cmd"
legacy_source="$TMP/legacy-primary/bin/ai-task-gates"
cat > "$class_launcher" <<EOF
#!/usr/bin/env bash
# Managed by ai-devops install-machine-tools.ps1.
export HOME="$HOME"
exec "$legacy_source" "\$@"
EOF
cat > "$class_launcher.cmd" <<EOF
@echo off
rem Managed by ai-devops install-machine-tools.ps1.
set "HOME=$USERPROFILE"
"$PROGRAMFILES\Git\bin\bash.exe" "$legacy_source" %*
EOF
legacy_proof="--target-head $legacy_target --installed-checkout $TMP/legacy-primary --installed-launcher $class_launcher --review-report $legacy_report --reviewer-approval $(appr "$TMP/legacy-primary" deploy "$legacy_target")"
check 'same-commit legacy migration requires explicit reviewed mode' \
  "rc 3 '$TMP/legacy-install' authorize-install $legacy_proof"
check 'same-commit legacy migration binds managed launcher and source bytes' \
  "rc 0 '$TMP/legacy-install' authorize-install $legacy_proof --legacy-migration"
check 'legacy authority records exact launcher and source hashes' \
  "jq -e '.legacy_migration==true and (.installed_launcher_sha256|length)==64 and (.installed_cmd_sha256|length)==64 and (.installed_source_sha256|length)==64' '$AI_TASK_GATES_DIR/install-authorizations/$legacy_target.json'"
rm -f "$AI_TASK_GATES_DIR/install-authorizations/$legacy_target.json"
git -C "$TMP/legacy-primary" worktree add -q --detach "$TMP/legacy-advance" "$legacy_target"
( cd "$TMP/legacy-advance" && "$GATES" start --class installation ) >/dev/null
printf '# new reviewed gate\n' >> "$TMP/legacy-advance/bin/ai-task-gates"
git -C "$TMP/legacy-advance" add bin/ai-task-gates
git -C "$TMP/legacy-advance" commit -qm 'protected legacy cross-commit release'
legacy_advance_target="$(git -C "$TMP/legacy-advance" rev-parse HEAD)"
git -C "$TMP/legacy-advance" update-ref refs/remotes/origin/main "$legacy_advance_target"
legacy_advance_report="$(make_approved_report "$TMP/legacy-advance" "$legacy_advance_target" legacy-managed-launcher-refresh)"
( cd "$TMP/legacy-advance-reviewed" && "$GATES" start --class reviewer-safety --base "$legacy_target" ) >/dev/null
legacy_advance_proof="--target-head $legacy_advance_target --installed-checkout $TMP/legacy-primary --installed-launcher $class_launcher --review-report $legacy_advance_report --reviewer-approval $(appr "$TMP/legacy-advance" deploy "$legacy_advance_target")"
check 'legacy Windows cross-commit migration binds the original installed source' \
  "rc 0 '$TMP/legacy-advance' authorize-install $legacy_advance_proof --legacy-migration"
check 'legacy cross-commit authority retains old checkout and empty original receipt' \
  "jq -e '.legacy_migration==true and .installed_head==\"$legacy_target\" and .windows_receipt_sha==\"\"' '$AI_TASK_GATES_DIR/install-authorizations/$legacy_advance_target.json'"
rm -f "$AI_TASK_GATES_DIR/install-authorizations/$legacy_advance_target.json"
git -C "$TMP/legacy-primary" update-ref refs/remotes/origin/main "$legacy_target"
sed -i 's/\\Git\\bin\\bash.exe/\\Other\\bash.exe/' "$class_launcher.cmd"
check 'legacy migration refuses a changed command route' \
  "rc 3 '$TMP/legacy-install' authorize-install $legacy_proof --legacy-migration"
rm -f "$class_launcher" "$class_launcher.cmd"
newrepo "$TMP/first-primary"
mkdir -p "$TMP/first-primary/.ai-devops" "$TMP/first-primary/bin"
cp "$ROOT/.ai-devops/task-gates.json" "$TMP/first-primary/.ai-devops/task-gates.json"
cp "$ROOT/config/machine-tools.tsv" "$TMP/first-primary/config/machine-tools.tsv"
printf '#!/bin/sh\n' > "$TMP/first-primary/bin/ai-task-gates"
git -C "$TMP/first-primary" add .ai-devops/task-gates.json config/machine-tools.tsv bin/ai-task-gates
git -C "$TMP/first-primary" commit -qm 'first managed source'
first_target="$(git -C "$TMP/first-primary" rev-parse HEAD)"
git -C "$TMP/first-primary" update-ref refs/remotes/origin/main "$first_target"
git -C "$TMP/first-primary" worktree add -q --detach "$TMP/first-install" "$first_target"
( cd "$TMP/first-install" && "$GATES" start --class installation ) >/dev/null
first_report="$(make_approved_report "$TMP/first-install" "$first_target" first-managed-install)"
first_proof="--target-head $first_target --installed-checkout $TMP/first-primary --installed-launcher $class_launcher --review-report $first_report --reviewer-approval $(appr "$TMP/first-primary" deploy "$first_target")"
first_key="$("$ROOT/bin/ai-review-lifecycle" identity "$TMP/first-install" | jq -r .repository_key)"
first_lifecycle="$AI_REVIEW_LIFECYCLE_DIR/runs/$first_key/codex/codex/test.json"
cp "$first_report" "$TMP/first-report-backup"
sed -i 's/^Approved first-managed-install\.$/Not approved first-managed-install./' "$first_report"
first_hash="$(sha256sum "$first_report" | cut -d' ' -f1)"
jq --arg hash "$first_hash" '.report_sha256=$hash' "$first_lifecycle" > "$TMP/first-lifecycle-updated"
mv "$TMP/first-lifecycle-updated" "$first_lifecycle"
check 'mentioning a sensitive install mode is not approval' \
  "rc 3 '$TMP/first-install' authorize-install $first_proof --first-install"
# A report that also approves a sibling operation, or records no operation or a
# different one, must not authorize the requested operation (issue #658).
for op_case in sibling missing-row other-row body-row base-later no-base; do
  cp "$TMP/first-report-backup" "$first_report"
  case "$op_case" in
    sibling) sed -i 's/^Approved first-managed-install\.$/&\nApproved legacy-managed-launcher-refresh./' "$first_report" ;;
    missing-row) sed -i '/^| operation | /d' "$first_report" ;;
    other-row) sed -i 's/^| operation | .*$/| operation | `partial-managed-launcher-recovery` |/' "$first_report" ;;
    # Reviewer text below "## Result" cannot supply the wrapper's operation row.
    body-row) sed -i '/^| operation | /d; s/^## Result$/&\n\n| operation | `first-managed-install` |/' "$first_report" ;;
    # The review must start at or before the installed commit (no partial scope).
    base-later) later_base="$(git -C "$TMP/first-primary" commit-tree "$first_target^{tree}" -p "$first_target" -m later-base)"
      sed -i "s/^| base commit | .*\$/| base commit | \`$later_base\` |/" "$first_report" ;;
    no-base) sed -i '/^| base commit | /d' "$first_report" ;;
  esac
  op_hash="$(sha256sum "$first_report" | cut -d' ' -f1)"
  jq --arg hash "$op_hash" '.report_sha256=$hash' "$first_lifecycle" > "$TMP/first-lifecycle-updated"
  mv "$TMP/first-lifecycle-updated" "$first_lifecycle"
  check "install operation binding refuses $op_case report" \
    "rc 3 '$TMP/first-install' authorize-install $first_proof --first-install"
done
cp "$TMP/first-report-backup" "$first_report"
first_hash="$(sha256sum "$first_report" | cut -d' ' -f1)"
jq --arg hash "$first_hash" '.report_sha256=$hash' "$first_lifecycle" > "$TMP/first-lifecycle-updated"
mv "$TMP/first-lifecycle-updated" "$first_lifecycle"

check 'first managed installation needs explicit reviewed mode' \
  "rc 3 '$TMP/first-install' authorize-install $first_proof"
printf '# Managed by ai-devops install-machine-tools.ps1.\n' > "$(dirname "$class_launcher")/retired-tool"
check 'first managed installation rejects retired managed launchers' \
  "rc 3 '$TMP/first-install' authorize-install $first_proof --first-install"
rm -f "$(dirname "$class_launcher")/retired-tool"
auth_target="$AI_TASK_GATES_DIR/install-authorizations/$first_target.json"
printf 'sentinel\n' > "$TMP/authority-sentinel"
ln -s "$TMP/authority-sentinel" "$auth_target"
check 'dangling or linked authority destination cannot be replaced' \
  "rc 3 '$TMP/first-install' authorize-install $first_proof --first-install && [ \"\$(cat '$TMP/authority-sentinel')\" = sentinel ]"
rm "$auth_target"
check 'first managed installation binds clean source with absent launchers' \
  "rc 0 '$TMP/first-install' authorize-install $first_proof --first-install"
check 'first-install authority records target source hash' \
  "jq -e '.first_install==true and (.installed_source_sha256|length)==64' '$AI_TASK_GATES_DIR/install-authorizations/$first_target.json'"
rm -f "$AI_TASK_GATES_DIR/install-authorizations/$first_target.json"

# bin/ai-review-install is the supported producer of that report (#2131 removed
# `ai-review --operation`). A stub reviewer stands in for the provider; the
# wrapper's own header, lifecycle record and test evidence must satisfy the
# real gate, and only the reviewer's words may carry the approval line.
install_reviewed="$TMP/first-install-reviewed"
cat > "$TMP/stub-reviewer.py" <<'PY'
import json, os, sys
a = sys.argv[1:]; out = a[a.index("--out") + 1]
appendix = open(a[a.index("--prompt-appendix") + 1], encoding="utf-8").read()
verdict = os.environ.get("STUB_VERDICT", "APPROVE")
line = os.environ.get("STUB_LINE", "")
findings = ("The stub reviewer read the full target source, the installer routes and the "
            "operation request below, and found no blocking problem in this fixture release. "
            "It confirms the request named the operation: " + ("yes" if "first-managed-install" in appendix else "no") + ".\n" + line)
json.dump({"provider": "glm", "verdict": verdict, "findings": findings, "error": None}, open(out, "w"))
PY
review_install(){
  ( cd "$install_reviewed" && AI_DEVOPS_TEST_MODE=1 AI_TASK_GATES_MODE=none AI_REVIEW_INSTALL_PREFLIGHT=none \
    AI_REVIEW_SCOREBOARD_DIR="$TMP/scoreboard" AI_REVIEW_INSTALL_REVIEWER_BIN="$TMP/stub-reviewer.py" \
    "$ROOT/bin/ai-review-install" --provider glm --implementer claude --base "$first_target" --tests true "$@" )
}
check 'install review refuses an operation outside the installation list' \
  "! review_install --operation deploy-anything >/dev/null 2>&1"
check 'install review refuses a reviewer equal to the implementer' \
  "! review_install --operation first-managed-install --implementer GLM >/dev/null 2>&1"
check 'install review refuses failing tests before any lifecycle run' \
  "! review_install --operation first-managed-install --tests false >/dev/null 2>&1 && [ -z \"\$(find '$AI_REVIEW_LIFECYCLE_DIR/runs' -path '*/glm/*' -name '*.json' ! -name 'approval*' 2>/dev/null)\" ]"
check 'install review without the reviewer approval line is not an approval' \
  "! review_install --operation first-managed-install >/dev/null 2>&1"
wrapper_report="$(STUB_LINE='Approved first-managed-install.' review_install --operation first-managed-install 2>/dev/null | tail -1)"
check 'install review writes the wrapper header, operation row and terminal verdict' \
  "grep -Fqx '| reviewed commit | \`$first_target\` |' '$wrapper_report' && grep -Fqx '| operation | \`first-managed-install\` |' '$wrapper_report' && grep -Fqx 'Approved first-managed-install.' '$wrapper_report' && [ \"\$(grep -v '^\$' '$wrapper_report' | tail -2 | tr '\n' ' ')\" = '## Verdict APPROVE ' ]"
check 'install review records a final-check lifecycle run with test evidence' \
  "find '$AI_REVIEW_LIFECYCLE_DIR/runs' -path '*/glm/ai-review-install/*.json' -exec jq -e --arg r '$wrapper_report' 'select(.report_path==\$r) | .status==\"completed\" and .verdict==\"APPROVE\" and .review_mode==\"final-check\" and .implementer_engine==\"claude\" and .tests.exit==0' {} + | grep -qx true"
wrapper_proof="--target-head $first_target --installed-checkout $TMP/first-primary --installed-launcher $class_launcher --review-report $wrapper_report --reviewer-approval $wrapper_report"
check 'install review report authorizes the first managed installation' \
  "rc 0 '$TMP/first-install' authorize-install $wrapper_proof --first-install"
rm -f "$AI_TASK_GATES_DIR/install-authorizations/$first_target.json"
check 'install review report for one operation does not authorize another' \
  "rc 3 '$TMP/first-install' authorize-install $wrapper_proof --recover-launchers"
rm -f "$AI_TASK_GATES_DIR/install-authorizations/$first_target.json"
check 'install review refuses REVISE as approval' \
  "! STUB_VERDICT=REVISE STUB_LINE='Approved first-managed-install.' review_install --operation first-managed-install >/dev/null 2>&1"
retired_launcher="$(dirname "$class_launcher")/retired-tool"
printf '# Managed by ai-devops install-machine-tools.ps1.\n' > "$retired_launcher"
recovery_report="$(make_approved_report "$TMP/first-install" "$first_target" partial-managed-launcher-recovery)"
recovery_proof="--target-head $first_target --installed-checkout $TMP/first-primary --installed-launcher $class_launcher --review-report $recovery_report --reviewer-approval $(appr "$TMP/first-primary" deploy "$first_target")"
check 'missing gate pair with sibling launcher needs reviewed recovery mode' \
  "rc 3 '$TMP/first-install' authorize-install $recovery_proof --first-install"
check 'reviewed recovery binds the full managed launcher inventory' \
  "rc 0 '$TMP/first-install' authorize-install $recovery_proof --recover-launchers"
check 'recovery authority records absent gate pair and present sibling hash' \
  "jq -e '.recover_launchers==true and .installed_launcher_sha256==\"\" and .installed_cmd_sha256==\"\" and (.managed_inventory|length)==1 and .managed_inventory[0].name==\"retired-tool\" and (.managed_inventory[0].sha256|length)==64' '$AI_TASK_GATES_DIR/install-authorizations/$first_target.json'"
rm -f "$AI_TASK_GATES_DIR/install-authorizations/$first_target.json"
rm -f "$retired_launcher"
cat > "$class_launcher" <<EOF
#!/usr/bin/env bash
# Managed by ai-devops install-machine-tools.ps1.
export HOME="$USERPROFILE"
exec "$TMP/first-primary/bin/ai-task-gates" "\$@"
EOF
check 'reviewed recovery accepts one supported Bash launcher' \
  "rc 0 '$TMP/first-install' authorize-install $recovery_proof --recover-launchers"
check 'one-file recovery seals present and absent paths' \
  "jq -e '.recover_launchers==true and (.installed_launcher_sha256|length)==64 and .installed_cmd_sha256==\"\" and (.managed_inventory|length)==1' '$AI_TASK_GATES_DIR/install-authorizations/$first_target.json'"
rm -f "$AI_TASK_GATES_DIR/install-authorizations/$first_target.json" "$class_launcher"
cat > "$class_launcher.cmd" <<EOF
@echo off
rem Managed by ai-devops install-machine-tools.ps1.
set "HOME=$USERPROFILE"
"$PROGRAMFILES\\Git\\bin\\bash.exe" "$TMP/first-primary/bin/ai-task-gates" %*
EOF
check 'reviewed recovery accepts one supported command launcher' \
  "rc 0 '$TMP/first-install' authorize-install $recovery_proof --recover-launchers"
check 'command-only recovery seals present and absent paths' \
  "jq -e '.recover_launchers==true and .installed_launcher_sha256==\"\" and (.installed_cmd_sha256|length)==64 and (.managed_inventory|length)==1' '$AI_TASK_GATES_DIR/install-authorizations/$first_target.json'"
rm -f "$AI_TASK_GATES_DIR/install-authorizations/$first_target.json" "$class_launcher.cmd"
partial_route="$TMP/partial-route.sh"
sed -n '/^windows_program_files(){/,/^}/p' "$GATES" > "$partial_route"
sed -n '/^windows_partial_launcher_route(){/,/^}/p' "$GATES" >> "$partial_route"
cat >> "$partial_route" <<'EOF'
cygpath(){ printf '%s\n' "${@: -1}"; }
EOF
check 'ProgramFiles mixed-case environment is supported' \
  "[ \"\$(PROGRAMFILES= ProgramFiles='D:\\Program Files' bash -c 'source \"$partial_route\"; windows_program_files')\" = 'D:\\Program Files' ]"
windows_detection="$TMP/windows-detection.sh"
cp "$partial_route" "$windows_detection"
cat >> "$windows_detection" <<'EOF'
[(){
  if [[ "$#" -eq 3 && "$1" = -f && "$2" = '/c/Program Files/Git/bin/bash.exe' && "$3" = ']' ]]; then return 0; fi
  builtin [ "$@"
}
cygpath(){ printf '%s\n' 'C:\Program Files'; }
EOF
check 'Windows shell detects existing Git when both ProgramFiles variables are absent' \
  "[ \"\$(PROGRAMFILES= ProgramFiles= bash -c 'source \"$windows_detection\"; windows_program_files')\" = 'C:\\Program Files' ]"
partial_launcher="$TMP/partial-gate"
printf '#!/usr/bin/env bash\n# Managed by ai-devops install-machine-tools.ps1.\nexport HOME="C:\\Users\\fixture"\nexec "%s" "$@"\n' "$TMP/class/bin/ai-task-gates" > "$partial_launcher"
check 'partial managed Bash launcher requires its exact supported route' \
  "USERPROFILE='C:\\Users\\fixture' bash -c 'source \"$partial_route\"; windows_partial_launcher_route \"$TMP/class/bin/ai-task-gates\" \"$partial_launcher\"'"
sed -i 's@/bin/ai-task-gates@/bin/foreign-gate@' "$partial_launcher"
check 'partial launcher recovery refuses a foreign executable route' \
  "rc 1 bash -c 'source \"$partial_route\"; USERPROFILE=\"C:\\Users\\fixture\" windows_partial_launcher_route \"$TMP/class/bin/ai-task-gates\" \"$partial_launcher\"'"
rm -f "$partial_launcher"
printf '@echo off\nrem Managed by ai-devops install-machine-tools.ps1.\nset "HOME=C:\\Users\\fixture"\n"C:\\Program Files\\Git\\bin\\bash.exe" "%s" %%*\n' "$TMP/class/bin/ai-task-gates" > "$partial_launcher.cmd"
check 'partial managed command launcher requires its exact supported route' \
  "USERPROFILE='C:\\Users\\fixture' PROGRAMFILES='C:\\Program Files' bash -c 'source \"$partial_route\"; windows_partial_launcher_route \"$TMP/class/bin/ai-task-gates\" \"$partial_launcher\"'"
sed -i 's@Git\\bin@Other\\bin@' "$partial_launcher.cmd"
check 'partial command launcher recovery refuses a foreign shell route' \
  "rc 1 bash -c 'source \"$partial_route\"; USERPROFILE=\"C:\\Users\\fixture\" PROGRAMFILES=\"C:\\Program Files\" windows_partial_launcher_route \"$TMP/class/bin/ai-task-gates\" \"$partial_launcher\"'"
rm -f "$partial_launcher.cmd"
ln -s "$TMP/class/bin/ai-task-gates" "$class_launcher"
mkdir -p "$TMP/class-candidate/services/api" "$TMP/class-candidate/infra"
printf 'FROM scratch\n' > "$TMP/class-candidate/services/api/Dockerfile"
check 'mixed deployment and reviewer release cannot use the narrow route' \
  "rc 3 '$TMP/class-candidate' check --before deploy --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
rm -f "$TMP/class-candidate/services/api/Dockerfile"
rmdir "$TMP/class-candidate/services/api" "$TMP/class-candidate/services"
printf 'resource \"x\" \"y\" {}\n' > "$TMP/class-candidate/infra/main.tf"
check 'mixed infrastructure and reviewer release cannot use the narrow route' \
  "rc 3 '$TMP/class-candidate' check --before deploy --reviewer-approval \"\$(appr '$TMP/class-candidate' deploy)\""
rm -f "$TMP/class-candidate/infra/main.tf"
rmdir "$TMP/class-candidate/infra"
git -C "$TMP/class-candidate" rm -q bin/ai-review
git -C "$TMP/class-candidate" commit -qm 'finish mixed tests'
export HOME="$class_saved_home" PATH="$class_saved_path"
if [ -n "$class_saved_profile" ]; then export USERPROFILE="$class_saved_profile"; else unset USERPROFILE; fi
if [ -n "$class_saved_programfiles" ]; then export PROGRAMFILES="$class_saved_programfiles"; else unset PROGRAMFILES; fi

newrepo "$TMP/foreign-reviewer" u2giants/other-toolkit
mkdir -p "$TMP/foreign-reviewer/.ai-devops" "$TMP/foreign-reviewer/bin"
cp "$ROOT/.ai-devops/task-gates.json" "$TMP/foreign-reviewer/.ai-devops/task-gates.json"
printf '#!/bin/sh\n' > "$TMP/foreign-reviewer/bin/ai-review"
( cd "$TMP/foreign-reviewer" && "$GATES" start --class reviewer-safety ) >/dev/null
check 'another repository cannot use the toolkit installation route' \
  "rc 3 '$TMP/foreign-reviewer' check --before deploy --reviewer-approval \"\$(appr '$TMP/foreign-reviewer' deploy)\""

for foreign_url in https://gitlab.com/popcre/ai-devops.git git@gitlab.com:popcre/ai-devops.git; do
  git -C "$TMP/foreign-reviewer" remote set-url origin "$foreign_url"
  check 'foreign host with the same owner and name cannot use the toolkit route' \
    "rc 3 '$TMP/foreign-reviewer' check --before deploy --reviewer-approval \"\$(appr '$TMP/foreign-reviewer' deploy)\""
done

newrepo "$TMP/deleted-reviewer"
mkdir -p "$TMP/deleted-reviewer/.ai-devops" "$TMP/deleted-reviewer/bin"
cp "$ROOT/.ai-devops/task-gates.json" "$TMP/deleted-reviewer/.ai-devops/task-gates.json"
printf '#!/bin/sh\n' > "$TMP/deleted-reviewer/bin/ai-task-gates"
printf '#!/bin/sh\n' > "$TMP/deleted-reviewer/bin/ai-review"
git -C "$TMP/deleted-reviewer" add .ai-devops/task-gates.json bin/ai-review bin/ai-task-gates
git -C "$TMP/deleted-reviewer" commit -qm 'installed reviewer source'
( cd "$TMP/deleted-reviewer" && "$GATES" start --class reviewer-safety ) >/dev/null
installed_head="$(git -C "$TMP/deleted-reviewer" rev-parse HEAD)"
git -C "$TMP/deleted-reviewer" worktree add -q --detach "$TMP/deleted-candidate" "$installed_head"
export HOME="$TMP/class-home" PATH="$TMP/fake-os:$TMP/fake-cygpath:$class_saved_path"
rm -f "$class_launcher"
ln -s "$TMP/deleted-reviewer/bin/ai-task-gates" "$class_launcher"
( cd "$TMP/deleted-candidate" && "$GATES" start --class installation ) >/dev/null
git -C "$TMP/deleted-candidate" rm -q bin/ai-review
git -C "$TMP/deleted-candidate" commit -qm 'retire reviewer source'
deleted_target="$(git -C "$TMP/deleted-candidate" rev-parse HEAD)"
git -C "$TMP/deleted-reviewer" update-ref refs/remotes/origin/main "$deleted_target"
deleted_report="$(make_approved_report "$TMP/deleted-candidate" "$deleted_target")"
deleted_proof="--target-head $deleted_target --installed-checkout $TMP/deleted-reviewer --installed-launcher $class_launcher"
check 'deployment sees a reviewer path deleted after the recorded host HEAD' \
  "out '$TMP/deleted-candidate' explain --json --base '$installed_head' | jq -e '.changes[] | select(.path==\"bin/ai-review\" and .class==\"code\")'"
check 'a deleted reviewer path still uses the protected installation route' \
  "rc 0 '$TMP/deleted-candidate' authorize-install $deleted_proof --review-report '$deleted_report' --reviewer-approval \"\$(appr '$TMP/deleted-candidate' deploy)\""
rm -f "$AI_TASK_GATES_DIR/install-authorizations/$deleted_target.json"
printf 'local edit\n' >> "$TMP/deleted-reviewer/bin/ai-task-gates"
check 'preflight refuses local edits in the installed checkout' \
  "rc 3 '$TMP/deleted-candidate' check --before deploy $deleted_proof --reviewer-approval \"\$(appr '$TMP/deleted-candidate' deploy)\""
git -C "$TMP/deleted-reviewer" checkout -q -- bin/ai-task-gates
check 'a caller cannot replace the recorded host HEAD with a newer base' \
  "rc 3 '$TMP/deleted-candidate' check --before deploy $deleted_proof --base HEAD --reviewer-approval \"\$(appr '$TMP/deleted-candidate' deploy)\""
check 'preflight rejects a wrong target commit' \
  "rc 3 '$TMP/deleted-candidate' check --before deploy --target-head '$installed_head' --installed-checkout '$TMP/deleted-reviewer' --installed-launcher '$class_launcher' --reviewer-approval \"\$(appr '$TMP/deleted-candidate' deploy)\""
git -C "$TMP/deleted-reviewer" merge --ff-only -q "$deleted_target"
check 'preflight rejects an installed checkout that already moved' \
  "rc 3 '$TMP/deleted-candidate' check --before deploy $deleted_proof --reviewer-approval \"\$(appr '$TMP/deleted-candidate' deploy)\""
export HOME="$class_saved_home" PATH="$class_saved_path"

newrepo "$TMP/empty-release"
mkdir -p "$TMP/empty-release/.ai-devops" "$TMP/empty-release/bin"
cp "$ROOT/.ai-devops/task-gates.json" "$TMP/empty-release/.ai-devops/task-gates.json"
printf '#!/bin/sh\n' > "$TMP/empty-release/bin/ai-task-gates"
git -C "$TMP/empty-release" add .ai-devops/task-gates.json bin/ai-task-gates
git -C "$TMP/empty-release" commit -qm 'current source only'
git -C "$TMP/empty-release" update-ref refs/remotes/origin/main HEAD
( cd "$TMP/empty-release" && "$GATES" start --class reviewer-safety ) >/dev/null
check 'an empty reviewer release cannot be installed after a late start' \
  "rc 3 '$TMP/empty-release' check --before deploy --reviewer-approval \"\$(appr '$TMP/empty-release' deploy)\""
( cd "$TMP/empty-release" && "$GATES" start --class installation ) >/dev/null
check 'late declaration cannot hide an unreceipted installed source' \
  "rc 3 '$TMP/empty-release' check --before deploy --reviewer-approval \"\$(appr '$TMP/empty-release' deploy)\""
mkdir -p "$TMP/empty-home/.local/bin" "$TMP/fake-os"
cat > "$TMP/fake-os/uname" <<'EOF'
#!/bin/sh
printf 'MINGW64_NT\n'
EOF
chmod +x "$TMP/fake-os/uname"
saved_home="$HOME"; saved_path="$PATH"; saved_programfiles="${PROGRAMFILES:-}"; saved_profile="${USERPROFILE:-}"
export HOME="$TMP/empty-home" PATH="$TMP/fake-os:$TMP/fake-cygpath:$PATH" USERPROFILE="$TMP/empty-home"
export PROGRAMFILES='C:\Program Files'
empty_launcher="$HOME/.local/bin/ai-task-gates"
empty_proof="--installed-checkout $TMP/empty-release --installed-launcher $empty_launcher"
check 'first install requires an explicit first-install claim' \
  "rc 3 '$TMP/empty-release' check --before deploy $empty_proof"
check 'first-time toolkit installation needs no reviewer approval (#2041)' \
  "rc 0 '$TMP/empty-release' check --before deploy --first-install $empty_proof"
empty_sha="$(git -C "$TMP/empty-release" rev-parse HEAD)"
empty_hash="$(sha256sum "$TMP/empty-release/bin/ai-task-gates" | cut -d' ' -f1)"
cat > "$empty_launcher" <<EOF
#!/usr/bin/env bash
# Managed by ai-devops install-machine-tools.ps1.
# source-sha=$empty_sha
# source-hash=$empty_hash
export HOME="$HOME"
exec "$TMP/empty-release/bin/ai-task-gates" "\$@"
EOF
cat > "$empty_launcher.cmd" <<EOF
@echo off
rem Managed by ai-devops install-machine-tools.ps1.
rem source-sha=$empty_sha
rem source-hash=$empty_hash
set "HOME=$HOME"
"$PROGRAMFILES\Git\bin\bash.exe" "$TMP/empty-release/bin/ai-task-gates" %*
EOF
check 'first install refuses a pre-existing managed launcher' \
  "rc 3 '$TMP/empty-release' check --before deploy --first-install $empty_proof"
check 'matching installed source receipt permits same-source maintenance' \
  "rc 0 '$TMP/empty-release' check --before deploy $empty_proof"
sed -i 's|^export HOME=.*|export HOME="elsewhere"|' "$empty_launcher"
check 'tampered Windows Bash home refuses maintenance' \
  "rc 3 '$TMP/empty-release' check --before deploy $empty_proof"
sed -i "s|^export HOME=.*|export HOME=\"$HOME\"|" "$empty_launcher"
sed -i 's/\\Git\\bin\\bash.exe/\\Other\\bash.exe/' "$empty_launcher.cmd"
check 'tampered Windows command routing refuses maintenance' \
  "rc 3 '$TMP/empty-release' check --before deploy $empty_proof"
sed -i 's/\\Other\\bash.exe/\\Git\\bin\\bash.exe/' "$empty_launcher.cmd"
printf 'call bad.cmd\n' >> "$empty_launcher.cmd"
check 'extra Windows command refuses maintenance even with valid markers and route' \
  "rc 3 '$TMP/empty-release' check --before deploy $empty_proof"
sed -i '$d' "$empty_launcher.cmd"
sed -i 's/^rem source-hash=.*/rem source-hash=bad/' "$empty_launcher.cmd"
check 'tampered receipt refuses maintenance' \
  "rc 3 '$TMP/empty-release' check --before deploy $empty_proof"
sed -i "s/^rem source-hash=.*/rem source-hash=$empty_hash/" "$empty_launcher.cmd"
cp "$empty_launcher" "$TMP/windows-receipt"
rm "$empty_launcher.cmd"
check 'missing receipt refuses maintenance' \
  "rc 3 '$TMP/empty-release' check --before deploy $empty_proof"
cat > "$empty_launcher.cmd" <<EOF
@echo off
rem Managed by ai-devops install-machine-tools.ps1.
rem source-sha=$empty_sha
rem source-hash=$empty_hash
set "HOME=$HOME"
"$PROGRAMFILES\Git\bin\bash.exe" "$TMP/empty-release/bin/ai-task-gates" %*
EOF
cp "$empty_launcher.cmd" "$TMP/windows-receipt.cmd"
rm "$empty_launcher" "$empty_launcher.cmd"
ln -s "$TMP/empty-release/bin/ai-task-gates" "$empty_launcher"
mkdir -p "$TMP/empty-etc"
export AI_DEVOPS_ETC="$TMP/empty-etc"
printf 'meta\tsource_sha\t%s\t-\nsymlink\t%s\t%s\t%s\n' \
  "$empty_sha" "$empty_launcher" "$TMP/empty-release/bin/ai-task-gates" "$empty_hash" > "$AI_DEVOPS_ETC/install-manifest.tsv"
linux_receipt_fixture(){
  ( eval "$(sed -n '/^toolkit_source_receipt(){/,/^}/p' "$GATES")"; toolkit_source_receipt "$TMP/empty-release" "$empty_launcher" "$empty_sha" "$AI_DEVOPS_ETC/install-manifest.tsv" )
}
check 'matching Linux install manifest proves the source receipt' 'linux_receipt_fixture'
check 'a caller-provided manifest path cannot authorize deployment' \
  "rc 3 '$TMP/empty-release' check --before deploy $empty_proof"
sed -i 's/^symlink.*$/symlink\tbad\tbad\tbad/' "$AI_DEVOPS_ETC/install-manifest.tsv"
check 'tampered Linux install manifest refuses source receipt' '! linux_receipt_fixture'
rm "$AI_DEVOPS_ETC/install-manifest.tsv"
check 'missing Linux install manifest refuses source receipt' '! linux_receipt_fixture'
printf 'meta\tsource_sha\t%s\t-\nsymlink\t%s\t%s\t%s\n' \
  "$empty_sha" "$empty_launcher" "$TMP/empty-release/bin/ai-task-gates" "$empty_hash" > "$AI_DEVOPS_ETC/install-manifest.tsv"
printf 'new release\n' >> "$TMP/empty-release/README.md"
git -C "$TMP/empty-release" add README.md
git -C "$TMP/empty-release" commit -qm 'early pulled update'
git -C "$TMP/empty-release" update-ref refs/remotes/origin/main HEAD
( cd "$TMP/empty-release" && "$GATES" start --class installation ) >/dev/null
check 'late declaration after early pull cannot claim an older source receipt' \
  "rc 3 '$TMP/empty-release' check --before deploy $empty_proof"
rm "$empty_launcher"
cp "$TMP/windows-receipt" "$empty_launcher"
cp "$TMP/windows-receipt.cmd" "$empty_launcher.cmd"
check 'authentic older Windows receipt permits ordinary source-only recovery' \
  "rc 0 '$TMP/empty-release' check --before deploy $empty_proof"
mkdir -p "$TMP/fake-py-stub"
real_py=""
for candidate in python3 python; do
  if command -v "$candidate" >/dev/null 2>&1 && "$candidate" -c 'import sys; raise SystemExit(sys.version_info < (3, 0))' >/dev/null 2>&1; then
    real_py="$(command -v "$candidate")"
    break
  fi
done
[ -n "$real_py" ] || { printf 'Python 3 is required for this regression check\n' >&2; exit 2; }
printf '#!/bin/sh\nexit 9009\n' > "$TMP/fake-py-stub/python3"
printf '#!/bin/sh\nexec "%s" "$@"\n' "$real_py" > "$TMP/fake-py-stub/python"
chmod +x "$TMP/fake-py-stub/python3" "$TMP/fake-py-stub/python"
check 'Windows source-only recovery falls back from a non-running python3 alias to python' \
  "( PATH='$TMP/fake-py-stub:$PATH' rc 0 '$TMP/empty-release' check --before deploy $empty_proof )"
sed -i "s/source-hash=$empty_hash/source-hash=$(printf '%064d' 0)/" "$empty_launcher" "$empty_launcher.cmd"
check 'wrong committed gate hash refuses Windows source-only recovery' \
  "rc 3 '$TMP/empty-release' check --before deploy $empty_proof"
cp "$TMP/windows-receipt" "$empty_launcher"
cp "$TMP/windows-receipt.cmd" "$empty_launcher.cmd"
jq '.paths += [{glob:"README.md",class:"reviewer-safety"}]' "$ROOT/.ai-devops/task-gates.json" > "$TMP/empty-release/.ai-devops/task-gates.json"
git -C "$TMP/empty-release" add .ai-devops/task-gates.json
git -C "$TMP/empty-release" commit -qm 'protect an early-pulled path'
git -C "$TMP/empty-release" update-ref refs/remotes/origin/main HEAD
( cd "$TMP/empty-release" && "$GATES" start --class installation ) >/dev/null
check 'reviewer-safety delta refuses ordinary Windows source-only recovery' \
  "rc 3 '$TMP/empty-release' check --before deploy $empty_proof"
unset AI_DEVOPS_ETC
if [ -n "$saved_programfiles" ]; then export PROGRAMFILES="$saved_programfiles"; else unset PROGRAMFILES; fi
if [ -n "$saved_profile" ]; then export USERPROFILE="$saved_profile"; else unset USERPROFILE; fi
export HOME="$saved_home" PATH="$saved_path"

newrepo "$TMP/redirected-toolkit" u2giants/ai-devops
mkdir -p "$TMP/redirected-toolkit/.ai-devops" "$TMP/redirected-toolkit/bin"
cp "$ROOT/.ai-devops/task-gates.json" "$TMP/redirected-toolkit/.ai-devops/task-gates.json"
printf '#!/bin/sh\n' > "$TMP/redirected-toolkit/bin/ai-task-gates"
git -C "$TMP/redirected-toolkit" add .ai-devops/task-gates.json bin/ai-task-gates
git -C "$TMP/redirected-toolkit" commit -qm 'redirected origin base'
( cd "$TMP/redirected-toolkit" && "$GATES" start --class reviewer-safety ) >/dev/null
git -C "$TMP/redirected-toolkit" worktree add -q --detach "$TMP/redirected-candidate" HEAD
export HOME="$TMP/class-home" PATH="$TMP/fake-os:$TMP/fake-cygpath:$class_saved_path"
rm -f "$class_launcher"
ln -s "$TMP/redirected-toolkit/bin/ai-task-gates" "$class_launcher"
( cd "$TMP/redirected-candidate" && "$GATES" start --class installation ) >/dev/null
printf '#!/bin/sh\n' > "$TMP/redirected-candidate/bin/ai-review"
git -C "$TMP/redirected-candidate" add bin/ai-review
git -C "$TMP/redirected-candidate" commit -qm 'redirected candidate'
redirected_target="$(git -C "$TMP/redirected-candidate" rev-parse HEAD)"
git -C "$TMP/redirected-toolkit" update-ref refs/remotes/origin/main "$redirected_target"
redirected_report="$(make_approved_report "$TMP/redirected-candidate" "$redirected_target")"
check 'the documented u2giants GitHub origin retains toolkit install route' \
  "rc 0 '$TMP/redirected-candidate' authorize-install --target-head '$redirected_target' --installed-checkout '$TMP/redirected-toolkit' --installed-launcher '$class_launcher' --review-report '$redirected_report' --reviewer-approval \"\$(appr '$TMP/redirected-candidate' deploy)\""
export HOME="$class_saved_home" PATH="$class_saved_path"

newrepo "$TMP/mixed-explain"
mkdir -p "$TMP/mixed-explain/.ai-devops" "$TMP/mixed-explain/bin" "$TMP/mixed-explain/services/api"
cp "$ROOT/.ai-devops/task-gates.json" "$TMP/mixed-explain/.ai-devops/task-gates.json"
git -C "$TMP/mixed-explain" add .ai-devops/task-gates.json
git -C "$TMP/mixed-explain" commit -qm 'toolkit declaration'
( cd "$TMP/mixed-explain" && "$GATES" start --class deployment ) >/dev/null
printf '#!/bin/sh\n' > "$TMP/mixed-explain/bin/ai-review"
printf 'FROM scratch\n' > "$TMP/mixed-explain/services/api/Dockerfile"
check 'explain carries no reviewer proof inside a stronger mixed class (#2041)' \
  "out '$TMP/mixed-explain' explain --json | jq -e '.effective_class==\"deployment\" and ((.required_gates + .unchecked_gates + .waived_gates)|index(\"exact-head-independent-review\")==null)'"

printf '#!/usr/bin/env bash\n' > "$TMP/class/bin/install-fixture"
( cd "$TMP/class" && "$GATES" start --class installation ) >/dev/null
check 'installation deploy refuses an uncommitted candidate even without a reviewer gate' \
  "rc 3 '$TMP/class' check --before deploy"
check 'a reviewer approval cannot stand in for a committed installation candidate' \
  "rc 3 '$TMP/class' check --before deploy --reviewer-approval \"\$(appr '$TMP/class' deploy)\""
rm -f "$TMP/class/bin/install-fixture"
jq '.paths += [{"glob":"bin/ai-review","class":"prose"}]' \
  "$TMP/class/.ai-devops/task-gates.json" > "$TMP/class/.ai-devops/task-gates.tmp"
mv "$TMP/class/.ai-devops/task-gates.tmp" "$TMP/class/.ai-devops/task-gates.json"
check 'the ai-devops pilot cannot weaken the central class below code' \
  "[ \"\$(class_of 'bin/ai-review')\" = code ]"
# A corrupt local declaration must stop the run, not silently drop the stricter
# local rules and carry on with the central ones.
printf 'not json at all
' > "$TMP/class/.ai-devops/task-gates.json"
check 'a corrupt consumer declaration refuses to classify'   "rc 4 '$TMP/class' explain"
check 'the refusal names the declaration file'   "( cd '$TMP/class' && \"$GATES\" explain 2>&1 ) | grep -q 'not valid JSON'"
check 'a corrupt consumer declaration also fails closed before an action'   "rc 4 '$TMP/class' check --before ship"
rm -rf "$TMP/class/.ai-devops"

fi

ai_test_part 2; if ai_test_part_active; then
printf 'the complete change set\n'
newrepo "$TMP/set"
( cd "$TMP/set" && "$GATES" start --class prose --reason 'docs only' ) >/dev/null

printf 'x\n' > "$TMP/set/docs.md"
check 'untracked prose keeps a prose task' "rc 0 '$TMP/set' check --before ship"
mkdir -p "$TMP/set/services/api"; printf 'FROM scratch\n' > "$TMP/set/services/api/Dockerfile"
check 'an untracked deployment file blocks the declared prose task' "rc 3 '$TMP/set' check --before ship"
check 'the protected escalation cannot be acknowledged away' \
  "rc 3 '$TMP/set' check --before ship --acknowledge 'in scope'"
check 'the block names the file that escalated the class' \
  "out '$TMP/set' check --before ship | grep -Fq 'services/api/Dockerfile'"
rm -rf "$TMP/set/services"

git -C "$TMP/set" add -A >/dev/null 2>&1; git -C "$TMP/set" commit -qm docs
mkdir -p "$TMP/set/db/migrations"; printf 'select 1;\n' > "$TMP/set/db/migrations/001.sql"
git -C "$TMP/set" add -A >/dev/null; git -C "$TMP/set" commit -qm mig
git -C "$TMP/set" switch -qc work
git -C "$TMP/set" rm -q "db/migrations/001.sql"
check 'a deleted migration is still classified as shared-db' \
  "[ \"\$( out '$TMP/set' explain --json --base main | jq -r .observed_class )\" = shared-db ]"

git -C "$TMP/set" reset -q --hard HEAD
mkdir -p "$TMP/set/docs"
git -C "$TMP/set" mv "db/migrations/001.sql" "docs/moved.md"
git -C "$TMP/set" commit -qm rename
renamed="$(out "$TMP/set" explain --json --base main)"
check 'a rename classifies both sides, so the migration is not hidden' \
  "jq -e '.observed_class==\"shared-db\"' <<<\"\$renamed\""
check 'the renamed-away source path is present in the change set' \
  "jq -e '[.changes[].path]|index(\"db/migrations/001.sql\")!=null' <<<\"\$renamed\""

printf 'awkward repositories\n'

newrepo "$TMP/with spaces"
( cd "$TMP/with spaces" && "$GATES" start --class prose ) >/dev/null
printf 'x\n' > "$TMP/with spaces/note one.md"
check 'a worktree path with spaces still classifies' "rc 0 '$TMP/with spaces' check --before ship"
check 'a changed path with spaces is not split' \
  "out '$TMP/with spaces' explain --json | jq -e '[.changes[].path]|index(\"note one.md\")!=null'"

newrepo "$TMP/noremote" ""
printf 'x\n' > "$TMP/noremote/a.md"
check 'a repository with no remote still resolves a local identity' \
  "out '$TMP/noremote' explain --json | jq -e '.identity_resolved==false and (.repository|startswith(\"local/\"))'"
check 'an unresolved identity may still ship' "rc 0 '$TMP/noremote' check --before ship"
check 'an unresolved identity fails closed before production' "rc 4 '$TMP/noremote' check --before production"
check 'an unresolved identity fails closed before infrastructure' "rc 4 '$TMP/noremote' check --before infrastructure"
check 'an unresolved identity fails closed before database-read' "rc 4 '$TMP/noremote' check --before database-read"

mkdir -p "$TMP/fresh"; git init -q --initial-branch=main "$TMP/fresh"
git -C "$TMP/fresh" config user.name T; git -C "$TMP/fresh" config user.email t@e
git -C "$TMP/fresh" remote add origin https://github.com/popcre/ai-devops.git
printf 'x\n' > "$TMP/fresh/README.md"
check 'a repository with no commits classifies its working tree' \
  "[ \"\$( out '$TMP/fresh' explain --json | jq -r .observed_class )\" = prose ]"

newrepo "$TMP/detached"
git -C "$TMP/detached" checkout -q --detach HEAD
printf 'x\n' > "$TMP/detached/note.md"
check 'a detached HEAD still classifies the working tree' \
  "[ \"\$( out '$TMP/detached' explain --json | jq -r .observed_class )\" = prose ]"

# Owner ruling 2026-10-29 (#2041): review is advisory everywhere. Production
# waits for the owner's explicit authorization, never for a reviewer verdict.
newrepo "$TMP/noreview"
( cd "$TMP/noreview" && "$GATES" start --class production ) >/dev/null
check 'a production task is refused without owner authorization' \
  "rc 3 '$TMP/noreview' check --before production"
check 'the production owner-authorization gate is required and no reviewer gate remains' \
  "out '$TMP/noreview' explain --json | jq -e '(.required_gates|index(\"current-chat-resource-and-action-authorization\")!=null) and (.required_gates + .unchecked_gates + .waived_gates | index(\"exact-resource-and-action-ai-reviewer-approval\"))==null'"
check 'a reviewer APPROVE no longer opens production by itself' \
  "rc 3 '$TMP/noreview' check --before production --reviewer-approval \"\$(appr '$TMP/noreview' production)\""
check 'owner authorization opens the production path without a reviewer' \
  "rc 0 '$TMP/noreview' check --before production --acknowledge 'Albert: apply the change'"
check 'the owner authorization is recorded in task state' \
  "jq -e '.overrides | any(.kind==\"owner-authorization\" and .action==\"production\")' \"\$(state_file_for '$TMP/noreview')\""
check 'a bounded stdin manifest cannot ride the generic production owner authorization (#2738)' \
  "printf '{}' | rc 3 '$TMP/noreview' check --before production --acknowledge 'Albert: apply the change' --action-manifest-stdin"
# Regression case: u2giants/ansible, production class, no authorization.
newrepo "$TMP/ansible" u2giants/ansible
( cd "$TMP/ansible" && "$GATES" start --class production ) >/dev/null
check 'u2giants/ansible production without owner authorization fails closed (rc 3)' \
  "rc 3 '$TMP/ansible' check --before production"
check 'u2giants/ansible production refusal names the missing owner authorization' \
  "out '$TMP/ansible' check --before production | grep -q 'requires the owner'"
check 'u2giants/ansible reports the owner-authorization gate required, no reviewer gate' \
  "out '$TMP/ansible' explain --json | jq -e '.effective_class==\"production\" and (.required_gates|index(\"current-chat-resource-and-action-authorization\")!=null) and (.required_gates + .unchecked_gates + .waived_gates | index(\"exact-resource-and-action-ai-reviewer-approval\"))==null'"
( cd "$TMP/noreview" && "$GATES" start --class deployment ) >/dev/null
check 'outside shared-db a deployment-class check opens without a reviewer approval' \
  "rc 0 '$TMP/noreview' check --before ship"
newrepo "$TMP/clean" popcre/shared-db
check 'no changes at all allows the action' "rc 0 '$TMP/clean' check --before ship"
check 'no changes and no declaration fail closed before production' "rc 4 '$TMP/clean' check --before production"
( cd "$TMP/clean" && "$GATES" start --class production ) >/dev/null
check 'a declared production task retains its production gate with no file change' \
  "out '$TMP/clean' explain --json | jq -e '.observed_class==\"none\" and .effective_class==\"production\" and (.required_gates|index(\"current-chat-resource-and-action-authorization\")!=null)'"
check 'a declared production task is refused without owner authorization' \
  "rc 3 '$TMP/clean' check --before production"
check 'a production refusal names the missing owner authorization' \
  "out '$TMP/clean' check --before production | grep -q 'requires the owner'"
check 'a production task with owner authorization may enter its guarded path' \
  "rc 0 '$TMP/clean' check --before production --acknowledge 'Albert: run it'"
check 'a production task may still dispatch an advisory review' \
  "rc 0 '$TMP/clean' check --before review"
check 'a production task may still wait on its pull request' \
  "rc 0 '$TMP/clean' check --before pr-wait"
check 'a production task may still run code-only review' \
  "rc 0 '$TMP/clean' check --before code-only-review"
check 'a production task refuses ship without owner authorization' \
  "rc 3 '$TMP/clean' check --before ship"
# The pre-rename identity u2giants/shared-db (a redirected remote) is the same
# repository and keeps the owner-authorization requirement.
newrepo "$TMP/clean-alias" u2giants/shared-db
( cd "$TMP/clean-alias" && "$GATES" start --class production ) >/dev/null
check 'a redirected u2giants/shared-db production task is refused without owner authorization'   "rc 3 '$TMP/clean-alias' check --before production"
check 'a redirected u2giants/shared-db keeps the owner gate required and no reviewer gate'   "out '$TMP/clean-alias' explain --json | jq -e '(.required_gates|index(\"current-chat-resource-and-action-authorization\")!=null) and (.required_gates|index(\"exact-resource-and-action-ai-reviewer-approval\")==null)'"
newrepo "$TMP/rs" popcre/shared-db
( cd "$TMP/rs" && "$GATES" start --class reviewer-safety ) >/dev/null
newrepo "$TMP/unchecked"
( cd "$TMP/unchecked" && "$GATES" start --class code ) >/dev/null
check 'an unenforced gate is never printed as required' \
  "out '$TMP/unchecked' explain --json | jq -e '(.required_gates | index(\"local-tests\") == null) and (.unchecked_gates | index(\"local-tests\") != null)'"
check 'explain names the gates this tool does not check' \
  "out '$TMP/unchecked' explain | grep -q 'not checked by this tool'"
check 'local-tests stays an unchecked gate now that no reviewer approval is required (#2041)' \
  "out '$TMP/rs' explain --json | jq -e '(.required_gates | index(\"local-tests\") == null) and (.unchecked_gates | index(\"local-tests\") != null)'"
newrepo "$TMP/rawarchive"
( cd "$TMP/rawarchive" && "$GATES" start --class code ) >/dev/null
mkdir -p "$TMP/rawarchive/transcripts" && printf '{}\n' > "$TMP/rawarchive/transcripts/session.jsonl"
check 'a raw transcript archive in the change set is refused for every action' \
  "rc 3 '$TMP/rawarchive' check --before ship"
check 'the raw transcript refusal names the archive path' \
  "out '$TMP/rawarchive' check --before ship | grep -q 'transcripts/session.jsonl'"
newrepo "$TMP/rawclean"
( cd "$TMP/rawclean" && "$GATES" start --class code ) >/dev/null
printf 'ok\n' > "$TMP/rawclean/notes.md"
check 'a change set without raw archives is not refused by the archive rule' \
  "out '$TMP/rawclean' check --before ship | grep -q 'raw transcript' ; ! out '$TMP/rawclean' check --before ship | grep -q 'raw transcript'"
# The archive rule must hold for every action, match case-insensitive
# spellings, fire before weaker action-specific checks, and judge only the
# change set — not files that merely exist in the repository (Muse review
# 2026-10-14).
check 'a raw transcript archive is refused for the database action' \
  "rc 3 '$TMP/rawarchive' check --before database"
check 'the database refusal names the archive path' \
  "out '$TMP/rawarchive' check --before database | grep -q 'transcripts/session.jsonl'"
check 'a raw transcript archive is refused for code-only-review' \
  "rc 3 '$TMP/rawarchive' check --before code-only-review"
check 'a raw transcript archive is refused for deploy' \
  "rc 3 '$TMP/rawarchive' check --before deploy"
check 'the deploy refusal names the archive path before the installation pre-checks' \
  "out '$TMP/rawarchive' check --before deploy | grep -q 'transcripts/session.jsonl'"
check 'a raw transcript archive is refused before the application-workflow argument checks' \
  "rc 3 '$TMP/rawarchive' check --before application-workflow"
check 'the application-workflow refusal names the archive path' \
  "out '$TMP/rawarchive' check --before application-workflow | grep -q 'transcripts/session.jsonl'"
check 'explain surfaces the raw transcript refusal' \
  "out '$TMP/rawarchive' explain | grep -q 'raw transcript or chat archives'"
check 'explain --json lists the raw archive paths' \
  "out '$TMP/rawarchive' explain --json | jq -e '.raw_archive_paths | index(\"transcripts/session.jsonl\") != null'"
newrepo "$TMP/rawupper"
( cd "$TMP/rawupper" && "$GATES" start --class code >/dev/null )
printf '{}\n' > "$TMP/rawupper/session.JSONL"
check 'an uppercase .JSONL extension is refused' "rc 3 '$TMP/rawupper' check --before ship"
check 'the uppercase refusal names the archive path' \
  "out '$TMP/rawupper' check --before ship | grep -q 'session.JSONL'"
newrepo "$TMP/rawuppertree"
( cd "$TMP/rawuppertree" && "$GATES" start --class code >/dev/null )
mkdir -p "$TMP/rawuppertree/Transcripts" && printf 'x\n' > "$TMP/rawuppertree/Transcripts/note.md"
check 'an uppercase Transcripts/ directory is refused' "rc 3 '$TMP/rawuppertree' check --before ship"
newrepo "$TMP/rawupperchat"
( cd "$TMP/rawupperchat" && "$GATES" start --class code >/dev/null )
mkdir -p "$TMP/rawupperchat/Chat_Archives" && printf 'x\n' > "$TMP/rawupperchat/Chat_Archives/note.md"
check 'an uppercase Chat_Archives/ directory is refused' "rc 3 '$TMP/rawupperchat' check --before ship"
newrepo "$TMP/rawnear"
( cd "$TMP/rawnear" && "$GATES" start --class code >/dev/null )
mkdir -p "$TMP/rawnear/my-transcripts" && printf 'x\n' > "$TMP/rawnear/my-transcripts/note.md"
printf 'ok\n' > "$TMP/rawnear/transcripts_backup.md"
check 'transcript-like names outside the archive shapes are not refused' \
  "rc 0 '$TMP/rawnear' check --before ship"
newrepo "$TMP/rawhistory"
mkdir -p "$TMP/rawhistory/transcripts" && printf '{}\n' > "$TMP/rawhistory/transcripts/old.jsonl"
git -C "$TMP/rawhistory" add -A && git -C "$TMP/rawhistory" commit -qm 'historical archive'
check 'a historical archive outside the change set does not block code-only-review' \
  "rc 0 '$TMP/rawhistory' check --before code-only-review"
check 'a historical archive outside the change set does not block ship' \
  "rc 0 '$TMP/rawhistory' check --before ship"
check 'a reviewer-safety task ships without a reviewer verdict (#2041)' \
  "rc 0 '$TMP/rs' check --before ship"
check 'a production task refuses a reviewer report in place of owner authorization' \
  "printf '{}' > '$TMP/fake-report.json'; rc 3 '$TMP/clean' check --before production --reviewer-approval '$TMP/fake-report.json'"
# The evidence requirement must be decided BEFORE every approval call site: a
# LOCAL_TESTS_REQUIRED assigned after the call would never be seen by
# reviewer_approval_summary, and the refusal would silently disappear. This
# static ordering check pins every function that calls it — including the
# offline-native route, the forbidden-release route, install-verify, and
# authorize-install, which have no separate behavioral pin below.
lt_undecided="$(awk '
  /^[A-Za-z_][A-Za-z0-9_]*\(\)/ { fn=$0; sub(/\(.*/, "", fn); decided=0 }
  /^[[:space:]]*#/ { next }
  /decide_local_tests_required[[:space:]]/ { decided=1 }
  /\$\(reviewer_approval_summary/ { if (!decided) printf "%s line %d\n", fn, NR }
' "$GATES")"
check 'LOCAL_TESTS_REQUIRED is decided before every approval call site' \
  "[ -z \"\$lt_undecided\" ] || { printf 'approval call sites with no preceding decide_local_tests_required:\n%s\n' \"\$lt_undecided\" >&2; false; }"

printf 'stale and corrupt intent state\n'
newrepo "$TMP/stale"
( cd "$TMP/stale" && "$GATES" start --class prose ) >/dev/null
statepath="$(state_file_for "$TMP/stale")"
check 'start records the worktree it belongs to' "[ -n \"\$statepath\" ]"
jq '.base="0000000000000000000000000000000000000000"' "$statepath" > "$statepath.n" && mv "$statepath.n" "$statepath"
printf 'x\n' > "$TMP/stale/note.md"
check 'a stale recorded base falls back instead of failing' "rc 0 '$TMP/stale' check --before ship"
printf 'not json at all\n' > "$statepath"
check 'corrupt intent state does not crash the check' "rc 0 '$TMP/stale' check --before ship"
jq -n '{schema_version:1,declared_class:"made-up-class"}' > "$statepath"
check 'an unknown recorded class fails closed' "rc 4 '$TMP/stale' check --before ship"
rm -f "$statepath"

printf 'recorded base after the branch is rebuilt on newer main\n'
newrepo "$TMP/rebuilt"
( cd "$TMP/rebuilt" && "$GATES" start --class prose ) >/dev/null
git -C "$TMP/rebuilt" checkout -q -b feature
mkdir -p "$TMP/rebuilt/supabase/migrations"; printf 'select 1;\n' > "$TMP/rebuilt/supabase/migrations/1_main.sql"
git -C "$TMP/rebuilt" add -A; git -C "$TMP/rebuilt" commit -qm 'main moved on'
git -C "$TMP/rebuilt" update-ref refs/remotes/origin/main HEAD
printf 'x\n' > "$TMP/rebuilt/note.md"; git -C "$TMP/rebuilt" add -A; git -C "$TMP/rebuilt" commit -qm note
check 'a recorded base older than the main merge base is replaced by the merge base' \
  "[ \"\$(out '$TMP/rebuilt' explain --json | jq -r '[.changes[].path]|join(\",\")')\" = note.md ]"
rm -f "$(state_file_for "$TMP/rebuilt")"

printf 'worktrees and concurrent tasks\n'
newrepo "$TMP/main-checkout"
git -C "$TMP/main-checkout" worktree add -q -b side "$TMP/side-worktree" >/dev/null 2>&1
( cd "$TMP/main-checkout" && "$GATES" start --class prose ) >/dev/null
( cd "$TMP/side-worktree" && "$GATES" start --class code ) >/dev/null
check 'a linked worktree keeps its own declared class' \
  "[ \"\$( out '$TMP/side-worktree' status | jq -r .declared_class )\" = code ]"
check 'the parent checkout is unaffected by the worktree task' \
  "[ \"\$( out '$TMP/main-checkout' status | jq -r .declared_class )\" = prose ]"
check 'both worktrees resolve to the same repository identity' \
  "[ \"\$( out '$TMP/side-worktree' status | jq -r .identity )\" = \"\$( out '$TMP/main-checkout' status | jq -r .identity )\" ]"
check 'no intent state is written inside the repository' \
  "[ -z \"\$(git -C '$TMP/main-checkout' status --porcelain)\" ]"
( cd "$TMP/main-checkout" && "$GATES" end ) >/dev/null
check 'ending one task leaves the other task recorded' \
  "[ \"\$( out '$TMP/side-worktree' status | jq -r .declared_class )\" = code ]"

printf 'submodules\n'
newrepo "$TMP/sub-child"
newrepo "$TMP/sub-parent"
if git -C "$TMP/sub-parent" -c protocol.file.allow=always submodule add -q "$TMP/sub-child" vendor/child >/dev/null 2>&1; then
  git -C "$TMP/sub-parent" commit -qm 'add submodule'
  printf 'drift\n' >> "$TMP/sub-parent/vendor/child/README.md"
  printf 'x\n' > "$TMP/sub-parent/note.md"
  check 'a dirty submodule is not treated as a documentation change' \
    "[ \"\$( out '$TMP/sub-parent' explain --json | jq -r .observed_class )\" = code ]"
  check 'a dirty submodule is surfaced in the change set' \
    "out '$TMP/sub-parent' explain --json | jq -e '[.changes[].path]|index(\"vendor/child\")!=null'"
else
  ok 'submodule case skipped: local submodule transport is disabled'
fi

printf 'gates and overrides\n'
newrepo "$TMP/gate"
( cd "$TMP/gate" && "$GATES" start --class prose ) >/dev/null
printf 'x\n' > "$TMP/gate/note.md"
check 'a paid review is refused for a documentation change' "rc 3 '$TMP/gate' check --before review"
check 'a documentation change may wait on the PR (#2489)' "rc 0 '$TMP/gate' check --before pr-wait"
check 'an optional lifecycle-recorded AI review report still lifts a non-protected forbidden verification action (advice, never required)' \
  "rc 0 '$TMP/gate' check --before review --reviewer-approval \"\$(appr '$TMP/gate' review)\""
check 'an approval whose reviewer is the implementing engine is refused' \
  "rc 3 '$TMP/gate' check --before review --reviewer-approval \"\$(appr '$TMP/gate' review '' '.implementer_engine=\"glm\"')\""
check 'a review with no recorded implementing engine is refused' \
  "rc 3 '$TMP/gate' check --before review --reviewer-approval \"\$(appr '$TMP/gate' review '' '.implementer_engine=null')\""
check 'a review with no recorded mode is refused' \
  "rc 3 '$TMP/gate' check --before review --reviewer-approval \"\$(appr '$TMP/gate' review '' '.review_mode=null')\""
check 'an approval bound to another head is refused' \
  "rc 3 '$TMP/gate' check --before review --reviewer-approval \"\$(appr '$TMP/gate' review 0000000000000000000000000000000000000000)\""
check 'a REJECT verdict is refused' \
  "rc 3 '$TMP/gate' check --before review --reviewer-approval \"\$(appr '$TMP/gate' review '' '.verdict=\"REJECT\"')\""
check 'a stale review is refused' \
  "rc 3 '$TMP/gate' check --before review --reviewer-approval \"\$(appr '$TMP/gate' review '' '.stale=true')\""
check 'a review of another source digest is refused' \
  "rc 3 '$TMP/gate' check --before review --reviewer-approval \"\$(appr '$TMP/gate' review '' '.source_digest=\"0\"')\""
check 'a review recorded for another repository is refused' \
  "rc 3 '$TMP/gate' check --before review --reviewer-approval \"\$(appr '$TMP/gate' review '' '.repository_key=\"other\"')\""
check 'a report with no lifecycle row is refused' \
  "rc 3 '$TMP/gate' check --before review --reviewer-approval /etc/hostname"
check 'an edited report no longer matches its lifecycle row' \
  "f=\"\$(appr '$TMP/gate' review)\"; printf 'x\\n' >> \"\$f\"; rc 3 '$TMP/gate' check --before review --reviewer-approval \"\$f\""
check 'a plan-review cannot authorize a live action' \
  "rc 3 '$TMP/gate' check --before deploy --reviewer-approval \"\$(mint_reviewer_approval '$TMP' '$TMP/gate' plan-review)\""
check 'the reviewer approval is recorded in the intent state' \
  "out '$TMP/gate' status | jq -e '[.overrides[].kind]|index(\"reviewer-approval\")!=null'"
( cd "$TMP/gate" && "$GATES" start --class production ) >/dev/null
printf 'x\n' > "$TMP/gate/note.md"
check 'a stronger declared class supplies the effective gates' \
  "out '$TMP/gate' explain --json | jq -e '.observed_class==\"prose\" and .effective_class==\"production\" and (.required_gates|index(\"current-chat-resource-and-action-authorization\")!=null)'"
check 'a stronger declared class does not drop observed-class required proof' \
  "out '$TMP/gate' explain --json | jq -e '.required_gates|index(\"current-chat-resource-and-action-authorization\")!=null'"
rm -f "$TMP/gate/note.md"
( cd "$TMP/gate" && "$GATES" start --class prose ) >/dev/null
mkdir -p "$TMP/gate/bin"; printf '#!/bin/sh\n' > "$TMP/gate/bin/ai-review-lifecycle"
check 'a protected class cannot be reviewer-approved past a forbidden action' \
  "rc 3 '$TMP/gate' check --before production --reviewer-approval \"\$(appr '$TMP/gate' production)\""
rm -rf "$TMP/gate/bin"
printf 'select 1;\n' > "$TMP/gate/x.sql"
check 'shared-db work is refused a deployment' "rc 3 '$TMP/gate' check --before deploy"
rm -f "$TMP/gate/x.sql"

printf 'licensor-source-data tooling exception\n'
newrepo "$TMP/lsd" u2giants/licensor-source-data
lsd_class_of(){ ( cd "$TMP/lsd" && printf '%s\n' "$1" | "$GATES" explain --json --paths-from - ) | jq -r .observed_class; }
while IFS='|' read -r path want; do
  [ -n "$path" ] || continue
  got="$(lsd_class_of "$path")"
  if [ "$got" = "$want" ]; then ok "lsd $path -> $want"; else bad "lsd $path -> $want (got ${got:-<empty>})"; fi
done <<'TABLE'
warner-bros/scripts/check-weekly-capture.mjs|private-tooling
warner-bros/scripts/test-check-weekly-capture.mjs|private-tooling
warner-bros/README.md|private-evidence
warner-bros/assets.csv|private-evidence
warner-bros/capture-state.json|private-evidence
warner-bros/contracts/inventory-private.json|private-evidence
warner-bros/manifest/assets.csv|private-evidence
warner-bros/deltas/2026-08-20T0445Z/summary.json|private-evidence
TABLE
check 'tooling-only change set is private-tooling' \
  "[ \"\$( ( cd '$TMP/lsd' && printf '%s\n' warner-bros/scripts/check-weekly-capture.mjs warner-bros/scripts/test-check-weekly-capture.mjs | \"$GATES\" explain --json --paths-from - ) | jq -r .observed_class )\" = private-tooling ]"
check 'one licensed row pulls the whole change set back to private-evidence' \
  "[ \"\$( ( cd '$TMP/lsd' && printf '%s\n' warner-bros/scripts/check-weekly-capture.mjs warner-bros/assets.csv | \"$GATES\" explain --json --paths-from - ) | jq -r .observed_class )\" = private-evidence ]"
( cd "$TMP/lsd" && "$GATES" start --class private-tooling ) >/dev/null
mkdir -p "$TMP/lsd/warner-bros/scripts"
printf '#!/usr/bin/env node\n' > "$TMP/lsd/warner-bros/scripts/check-weekly-capture.mjs"
check 'tooling-only Warner work still refuses a formal review' \
  "rc 3 '$TMP/lsd' check --before review"
check 'tooling-only Warner work may ship without that review' \
  "rc 0 '$TMP/lsd' check --before ship --technical-only 'Capture tooling fixture only'"
printf 'id,name\n1,secret\n' > "$TMP/lsd/warner-bros/assets.csv"
check 'a higher-ranked declaration cannot outrank licensed rows' \
  "out '$TMP/lsd' explain --json | jq -e '.effective_class==\"private-evidence\"'"
check 'and the refusal still names the protected class' \
  "out '$TMP/lsd' check --before review | grep -Fq 'private-evidence'"
check 'the protected stop does not claim an owner resource unlock' \
  "! out '$TMP/lsd' check --before review --reviewer-approval \"\$(appr '$TMP/lsd' review)\" | grep -Fq 'exact resource and action'"
check 'the protected stop says there is no reviewer-approval path' \
  "out '$TMP/lsd' check --before review --reviewer-approval \"\$(appr '$TMP/lsd' review)\" | grep -Fq 'no reviewer-approval'"
rm -f "$TMP/lsd/warner-bros/assets.csv"
# Declared private-evidence, tooling plus licensed rows: the refusal must name the
# class that outranked the declaration (private-tooling), not the pinned one.
( cd "$TMP/lsd" && "$GATES" start --class private-evidence ) >/dev/null
printf 'id,name\n1,secret\n' > "$TMP/lsd/warner-bros/assets.csv"
check 'a tooling escalation over private-evidence names private-tooling to re-declare' \
  "out '$TMP/lsd' check --before ship | grep -Fq 'start --class private-tooling'"
check 'and lists only the tooling file as the escalation' \
  "! out '$TMP/lsd' check --before ship | grep -Fq 'assets.csv'"
rm -f "$TMP/lsd/warner-bros/assets.csv" "$TMP/lsd/warner-bros/scripts/check-weekly-capture.mjs"

printf 'reviewed private data writer release (#1239)\n'
newrepo "$TMP/writer" u2giants/licensor-source-data
mkdir -p "$TMP/writer/reconciliation/x" "$TMP/writer/.ai-devops"
( cd "$TMP/writer" && "$GATES" start --class private-tooling ) >/dev/null
printf 'export default 1;\n' > "$TMP/writer/reconciliation/x/writer.mjs"
check 'an undeclared repository keeps database sealed for a writer' \
  "out '$TMP/writer' check --before database --reviewer-approval \"\$(appr '$TMP/writer' database)\" | grep -Fq 'no reviewer-approval'"
# The declaration lands on the base first, through its own PR. That PR changes
# only the repository's gate file, which is private-tooling (it carries no
# licensed rows), so its own sealed code-only review can start.
rm -f "$TMP/writer/reconciliation/x/writer.mjs"
printf '%s\n' '{"schema_version":1,"gates":{"private-tooling":{"required":["synthetic-fixtures-only","reviewed-private-data-writer"]}}}' > "$TMP/writer/.ai-devops/task-gates.json"
check 'the declaration PR itself is private-tooling and reaches code-only review' \
  "rc 0 '$TMP/writer' check --before code-only-review"
git -C "$TMP/writer" add -A && git -C "$TMP/writer" commit -qm declare
( cd "$TMP/writer" && "$GATES" start --class private-tooling --base HEAD ) >/dev/null
printf 'export default 1;\n' > "$TMP/writer/reconciliation/x/writer.mjs"
check 'a declared writer reaches the owner-authorization step for database (#2041)' \
  "out '$TMP/writer' check --before database | grep -Fq 'the owner must authorize'"
check 'and is still refused without that authorization' \
  "rc 3 '$TMP/writer' check --before database"
check 'a reviewer report alone does not open it' \
  "out '$TMP/writer' check --before database --reviewer-approval '$TMP/writer/.ai-devops/task-gates.json' | grep -Fq 'the owner must authorize'"
check 'owner authorization opens the declared writer database action' \
  "rc 0 '$TMP/writer' check --before database --acknowledge 'Albert: load the reconciliation rows'"
check 'the release never opens production for the same writer' \
  "out '$TMP/writer' check --before production --reviewer-approval \"\$(appr '$TMP/writer' production)\" | grep -Fq 'no reviewer-approval'"
check 'the release never opens a formal review' \
  "rc 3 '$TMP/writer' check --before review"
printf 'id,name\n1,secret\n' > "$TMP/writer/reconciliation/x/rows.csv"
check 'one licensed row keeps database sealed despite the declaration' \
  "out '$TMP/writer' check --before database --reviewer-approval \"\$(appr '$TMP/writer' database)\" | grep -Fq 'no reviewer-approval'"
rm -rf "$TMP/writer"

printf 'infrastructure production owner release stays pinned, declared and owner-authorized\n'
infra_decl='{"schema_version":1,"paths":[{"glob":"**","class":"infrastructure"}],"gates":{"infrastructure":{"required":["reviewed-production-dispatch"],"forbidden_actions":["infrastructure","production"]}}}'
infra_repo(){ # <dir> <identity> — declared, committed, clean; local origin/main forged to HEAD
  newrepo "$1" "$2"
  mkdir -p "$1/.ai-devops"; printf '%s\n' "$infra_decl" > "$1/.ai-devops/task-gates.json"
  git -C "$1" add -A && git -C "$1" commit -qm declare
  git -C "$1" update-ref refs/remotes/origin/main HEAD
  ( cd "$1" && "$GATES" start --class infrastructure --base HEAD ) >/dev/null
}
newrepo "$TMP/infra-undeclared" 'u2giants/ansible'
( cd "$TMP/infra-undeclared" && "$GATES" start --class infrastructure --base HEAD ) >/dev/null
check 'an undeclared infrastructure repository keeps production sealed' \
  "out '$TMP/infra-undeclared' check --before production --reviewer-approval \"\$(appr '$TMP/infra-undeclared' production)\" | grep -Fq 'no reviewer-approval'"
infra_repo "$TMP/infra" 'u2giants/ansible'
check 'a forged local origin/main never stands in for the real GitHub main' \
  "out '$TMP/infra' check --before production --reviewer-approval \"\$(appr '$TMP/infra' production)\" | grep -Fq 'no reviewer-approval'"
check 'the release never opens the infrastructure action' \
  "out '$TMP/infra' check --before infrastructure --reviewer-approval \"\$(appr '$TMP/infra' infrastructure)\" | grep -Fq 'no reviewer-approval'"
git -C "$TMP/infra" config url."https://github.com/u2giants/ansible.git".insteadOf "file://$TMP/fake-origin.git"
git -C "$TMP/infra" remote set-url origin "file://$TMP/fake-origin.git"
check 'an insteadOf-rewritten origin cannot impersonate the ansible repository' \
  "out '$TMP/infra' check --before production --reviewer-approval \"\$(appr '$TMP/infra' production)\" | grep -Fq 'no reviewer-approval'"
infra_repo "$TMP/infra-foreign" 'u2giants/hiclaw'
check 'another repository with the same declaration keeps production sealed' \
  "out '$TMP/infra-foreign' check --before production --reviewer-approval \"\$(appr '$TMP/infra-foreign' production)\" | grep -Fq 'no reviewer-approval'"
jq '.owner_release.production.infrastructure="anything"' "$ROOT/config/task-gates.json" > "$TMP/broad-infra.json"
check 'central policy cannot broaden the infrastructure production release' \
  "AI_TASK_GATES_FILE='$TMP/broad-infra.json' out '$TMP/infra-foreign' check --before production | grep -Fq 'closed u2giants/ansible production boundary'"
rm -rf "$TMP/infra" "$TMP/infra-undeclared" "$TMP/infra-foreign" "$TMP/broad-infra.json"
# The positive path needs the real repository: a clean clone of the current
# u2giants/ansible main (which declares the gate) reaches the approval step,
# then starts only with the exact-head APPROVE; a dirty or unpushed head and an
# uncommitted declaration stay sealed. Skipped only when GitHub is unreachable.
if git clone -q --depth 1 https://github.com/u2giants/ansible.git "$TMP/ansible-real" 2>/dev/null \
  && grep -q reviewed-production-dispatch "$TMP/ansible-real/.ai-devops/task-gates.json"; then
  git -C "$TMP/ansible-real" config user.name T; git -C "$TMP/ansible-real" config user.email t@e
  ( cd "$TMP/ansible-real" && "$GATES" start --class infrastructure --base HEAD ) >/dev/null
  check 'the real ansible main reaches the owner-authorization step for production' \
    "out '$TMP/ansible-real' check --before production | grep -Fq 'the owner must authorize'"
  check 'and is still refused without that authorization' \
    "rc 3 '$TMP/ansible-real' check --before production"
  check 'and starts with the owner authorization, no reviewer (#2041)' \
    "rc 0 '$TMP/ansible-real' check --before production --acknowledge 'Albert: apply the playbook'"
  printf 'x\n' > "$TMP/ansible-real/untracked.txt"
  check 'a dirty checkout keeps production sealed' \
    "out '$TMP/ansible-real' check --before production --reviewer-approval \"\$(appr '$TMP/ansible-real' production)\" | grep -Fq 'no reviewer-approval'"
  rm -f "$TMP/ansible-real/untracked.txt"
  git -C "$TMP/ansible-real" commit -q --allow-empty -m unpushed
  check 'an unpushed head keeps production sealed' \
    "out '$TMP/ansible-real' check --before production --reviewer-approval \"\$(appr '$TMP/ansible-real' production)\" | grep -Fq 'no reviewer-approval'"
else
  printf '  skip real ansible main positive path (GitHub unreachable or gate not yet declared)\n'
fi
rm -rf "$TMP/ansible-real"

# popcre/shared-db capacity-restart main read (#3050):
# - On Linux, PATH is pinned to /usr/bin:/bin so caller PATH cannot spoof git or timeout.
# - On Windows (MINGW*/MSYS*/CYGWIN*), caller PATH and SYSTEMROOT/WINDIR/COMSPEC/TEMP/TMP
#   (when set) are preserved for Winsock DNS and Schannel TLS while other overrides are dropped.
infra_repo "$TMP/shared-db-env" 'popcre/shared-db'
shared_db_head="$(git -C "$TMP/shared-db-env" rev-parse HEAD)"
real_git_bin="$(command -v git)"
mkdir -p "$TMP/shared-db-env-bin" "$TMP/fake-temp" "$TMP/fake-tmp"
cat > "$TMP/shared-db-env-bin/uname" <<'EOF'
#!/bin/sh
printf '%s\n' "${FAKE_UNAME:-Linux}"
EOF
cat > "$TMP/shared-db-env-bin/timeout" <<EOF
#!/bin/sh
: > "$TMP/shared-db-spoof-timeout"
shift
exec "\$@"
EOF
cat > "$TMP/shared-db-env-bin/git" <<EOF
#!/bin/sh
case "\$*" in
  *"ls-remote --exit-code https://github.com/popcre/shared-db.git refs/heads/main"*)
    env | LC_ALL=C sort > "$TMP/shared-db-captured.env"
    printf '%s\trefs/heads/main\n' "$shared_db_head"
    exit 0
    ;;
esac
exec "$real_git_bin" "\$@"
EOF
chmod +x "$TMP/shared-db-env-bin/uname" "$TMP/shared-db-env-bin/timeout" "$TMP/shared-db-env-bin/git"
check 'popcre/shared-db main read pins PATH=/usr/bin:/bin on Linux so caller PATH cannot spoof git or timeout (#3050)' \
  "rm -f '$TMP/shared-db-spoof-timeout' '$TMP/shared-db-captured.env' && \
   printf '{}' | PATH='$TMP/shared-db-env-bin:$PATH' FAKE_UNAME=Linux rc 3 '$TMP/shared-db-env' check --before production --action-manifest-stdin --acknowledge 'Albert: run' && \
   [ ! -e '$TMP/shared-db-spoof-timeout' ] && [ ! -e '$TMP/shared-db-captured.env' ]"
check 'popcre/shared-db main read preserves Windows PATH and Winsock/Schannel env while scrubbing overrides (#3050)' \
  "rm -f '$TMP/shared-db-spoof-timeout' '$TMP/shared-db-captured.env' && \
   printf '{}' | PATH='$TMP/shared-db-env-bin:$PATH' FAKE_UNAME=MINGW64_NT-10.0 SYSTEMROOT='C:\\FakeWin' WINDIR='C:\\FakeWin' COMSPEC='C:\\FakeWin\\cmd.exe' TEMP='$TMP/fake-temp' TMP='$TMP/fake-tmp' GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.x GIT_CONFIG_VALUE_0=1 SSL_CERT_FILE='/bad/cert.pem' rc 3 '$TMP/shared-db-env' check --before production --action-manifest-stdin --acknowledge 'Albert: run' && \
   [ -s '$TMP/shared-db-captured.env' ] && \
   grep -Fq 'PATH=$TMP/shared-db-env-bin:' '$TMP/shared-db-captured.env' && \
   grep -Fq 'SYSTEMROOT=C:\\FakeWin' '$TMP/shared-db-captured.env' && \
   grep -Fq 'WINDIR=C:\\FakeWin' '$TMP/shared-db-captured.env' && \
   grep -Fq 'COMSPEC=C:\\FakeWin\\cmd.exe' '$TMP/shared-db-captured.env' && \
   grep -Fq 'TEMP=$TMP/fake-temp' '$TMP/shared-db-captured.env' && \
   grep -Fq 'TMP=$TMP/fake-tmp' '$TMP/shared-db-captured.env' && \
   grep -Fq 'HOME=/nonexistent' '$TMP/shared-db-captured.env' && \
   grep -Fq 'GIT_CONFIG_NOSYSTEM=1' '$TMP/shared-db-captured.env' && \
   grep -Fq 'GIT_CONFIG_GLOBAL=/dev/null' '$TMP/shared-db-captured.env' && \
   grep -Fq 'GIT_TERMINAL_PROMPT=0' '$TMP/shared-db-captured.env' && \
   ! grep -Eq '^(GIT_CONFIG_COUNT|GIT_CONFIG_KEY_0|GIT_CONFIG_VALUE_0|SSL_CERT_FILE)=' '$TMP/shared-db-captured.env'"
check 'popcre/shared-db main read on Windows omits unset optional env vars (#3050)' \
  "rm -f '$TMP/shared-db-captured.env' && \
   ( unset COMSPEC TEMP TMP; printf '{}' | PATH='$TMP/shared-db-env-bin:$PATH' FAKE_UNAME=MINGW64_NT-10.0 SYSTEMROOT='C:\\FakeWin' WINDIR='C:\\FakeWin' rc 3 '$TMP/shared-db-env' check --before production --action-manifest-stdin --acknowledge 'Albert: run' ) && \
   [ -s '$TMP/shared-db-captured.env' ] && \
   grep -Fq 'SYSTEMROOT=C:\\FakeWin' '$TMP/shared-db-captured.env' && \
   ! grep -Eq '^(COMSPEC|TEMP|TMP)=' '$TMP/shared-db-captured.env'"
rm -rf "$TMP/shared-db-env" "$TMP/shared-db-env-bin" "$TMP/fake-temp" "$TMP/fake-tmp" "$TMP/shared-db-spoof-timeout" "$TMP/shared-db-captured.env"

printf 'private code review keeps evidence and mutation boundaries\n'
newrepo "$TMP/database-read" 'popcre/designflow-backend'
( cd "$TMP/database-read" && "$GATES" start --class private-evidence ) >/dev/null
check 'read-only database verification is admitted for private evidence' \
  "rc 0 '$TMP/database-read' check --before database-read"
check 'the same private evidence task still refuses database mutation' \
  "rc 3 '$TMP/database-read' check --before database"
( cd "$TMP/database-read" && "$GATES" start --class deployment ) >/dev/null
check 'deployment verification may read without releasing database writes' \
  "rc 0 '$TMP/database-read' check --before database-read && rc 3 '$TMP/database-read' check --before database"
mkdir -p "$TMP/database-read/.ai-devops"
printf '%s\n' '{"schema_version":1,"gates":{"deployment":{"forbidden_actions":["database-read"]}}}' > "$TMP/database-read/.ai-devops/task-gates.json"
check 'consumer policy can still forbid database reads' \
  "rc 3 '$TMP/database-read' check --before database-read"
rm "$TMP/database-read/.ai-devops/task-gates.json"
( cd "$TMP/database-read" && "$GATES" start --class production ) >/dev/null
check 'production read-only verification needs no mutation authorization' \
  "rc 0 '$TMP/database-read' check --before database-read"
check 'read admission does not authorize a production change' \
  "rc 3 '$TMP/database-read' check --before production"
rm -rf "$TMP/database-read"
newrepo "$TMP/private" 'u2giants/licensor-source-data'
mkdir -p "$TMP/private/disney-dcpvault" "$TMP/private/.ai-devops"
printf '# synthetic loader code only\n' > "$TMP/private/disney-dcpvault/loader.py"
# A synthetic fixture under the licensed folder keeps this change set in
# private-evidence; the gate file alone is private-tooling (#1239).
printf 'id\n0\n' > "$TMP/private/disney-dcpvault/fixture.csv"
cat > "$TMP/private/.ai-devops/task-gates.json" <<'EOF'
{"schema_version":1,"paths":[{"glob":"disney-dcpvault/**","class":"private-evidence"}],"gates":{"private-evidence":{"required":["synthetic-fixtures-only"],"forbidden_actions":["deploy","infrastructure","production"]},"private-tooling":{"required":["synthetic-fixtures-only"],"forbidden_actions":["deploy","infrastructure","production"]}}}
EOF
( cd "$TMP/private" && "$GATES" start --class private-tooling ) >/dev/null
check 'the sealed route needs no reviewer approval or acknowledgement' \
  "rc 0 '$TMP/private' check --before code-only-review"
check 'the formal review stays forbidden on the same change set' \
  "rc 3 '$TMP/private' check --before review"
check 'and that refusal still has no reviewer-approval path' \
  "out '$TMP/private' check --before review --reviewer-approval \"\$(appr '$TMP/private' review)\" | grep -Fq 'no reviewer-approval'"
check 'the sealed route retains central and consumer evidence requirements' \
  "out '$TMP/private' explain --json | jq -e '.effective_class==\"private-evidence\" and ([\"privacy-classification\",\"no-raw-content-read\",\"licensed-row-containment\",\"synthetic-fixtures-only\"] - (.required_gates + .unchecked_gates) | length==0)'"
check 'private-evidence remains protected at its existing rank' \
  "jq -e '.change_classes[\"private-evidence\"] | .protected==true and .rank==90' '$AI_TASK_GATES_FILE'"
for action in deploy database infrastructure production; do
  check "private code review cannot authorize $action even with owner override" \
    "rc 3 '$TMP/private' check --before '$action' --reviewer-approval \"\$(appr '$TMP/private' '$action')\" --acknowledge 'in scope'"
done
# A declaration on the weaker tooling class must not open the route for a
# sticky private-evidence change set: the opt-in is proven by the effective
# class's own gates.
printf 'id,name\n1,secret\n' > "$TMP/private/disney-dcpvault/rows.csv"
cat > "$TMP/private/.ai-devops/task-gates.json" <<'EOF'
{"schema_version":1,"paths":[{"glob":"disney-dcpvault/**","class":"private-evidence"}],"gates":{"private-tooling":{"required":["synthetic-fixtures-only"]}}}
EOF
( cd "$TMP/private" && "$GATES" start --class private-tooling ) >/dev/null
check 'a tooling-only declaration cannot open the route for licensed rows' \
  "rc 3 '$TMP/private' check --before code-only-review"
check 'and that stop still names the missing fixtures boundary' \
  "out '$TMP/private' check --before code-only-review | grep -Fq 'synthetic-fixtures-only'"
rm -f "$TMP/private/disney-dcpvault/rows.csv"
cat > "$TMP/private/.ai-devops/task-gates.json" <<'EOF'
{"schema_version":1,"paths":[{"glob":"disney-dcpvault/**","class":"private-evidence"}],"gates":{"private-evidence":{"required":["synthetic-fixtures-only"],"forbidden_actions":["deploy","infrastructure","production"]},"private-tooling":{"required":["synthetic-fixtures-only"],"forbidden_actions":["deploy","infrastructure","production"]}}}
EOF
( cd "$TMP/private" && "$GATES" start --class code ) >/dev/null
check 'private code still requires honest protected-class declaration' \
  "rc 3 '$TMP/private' check --before review --acknowledge 'read only'"
( cd "$TMP/private" && "$GATES" start --class private-tooling ) >/dev/null
cat > "$TMP/private/.ai-devops/task-gates.json" <<'EOF'
{"schema_version":1,"gates":{"private-evidence":{"forbidden_actions":["review"]}}}
EOF
check 'an explicit consumer review prohibition remains binding' \
  "rc 3 '$TMP/private' check --before review --reviewer-approval \"\$(appr '$TMP/private' review)\""
check 'the sealed route closes once the fixtures declaration is gone' \
  "rc 3 '$TMP/private' check --before code-only-review"
check 'and the stop names the missing fixtures boundary' \
  "out '$TMP/private' check --before code-only-review | grep -Fq 'synthetic-fixtures-only'"

printf 'a private repository that never declared the boundary stays closed\n'
newrepo "$TMP/private-closed" 'u2giants/licensor-source-data'
mkdir -p "$TMP/private-closed/scripts"
printf '#!/bin/sh\n' > "$TMP/private-closed/scripts/check.sh"
( cd "$TMP/private-closed" && "$GATES" start --class private-tooling ) >/dev/null
check 'no local declaration means no sealed code-only review' \
  "rc 3 '$TMP/private-closed' check --before code-only-review"
check 'and the stop says which gate is missing' \
  "out '$TMP/private-closed' check --before code-only-review | grep -Fq 'synthetic-fixtures-only'"
check 'the formal review is still refused there' \
  "rc 3 '$TMP/private-closed' check --before review"

# A clean private checkout has an EMPTY change set, so the sealed route's
# proof binding must be judged against the complete repository inventory,
# never against an absent or leftover declaration (two exact-head review
# findings on the reconciliation head, 2026-09-25).
newrepo "$TMP/private-clean" 'u2giants/licensor-source-data'
check 'a clean undeclared private tree refuses the sealed route' \
  "rc 3 '$TMP/private-clean' check --before code-only-review"
check 'and the stop names the missing fixtures boundary' \
  "out '$TMP/private-clean' check --before code-only-review | grep -Fq 'synthetic-fixtures-only'"
check 'while an unbound action still starts on the same clean tree' \
  "rc 0 '$TMP/private-clean' check --before pr-wait"
( cd "$TMP/private-clean" && "$GATES" start --class code ) >/dev/null
check 'a leftover plain-code declaration does not open the sealed route' \
  "rc 3 '$TMP/private-clean' check --before code-only-review"
check 'that stop is the protected-class escalation, not a fixtures pass' \
  "out '$TMP/private-clean' check --before code-only-review | grep -Fq 'escalated'"

printf 'a quoted inventory name cannot hide a private path from the binding\n'
newrepo "$TMP/private-quoted"
mkdir -p "$TMP/private-quoted/outputs" "$TMP/private-quoted/.ai-devops"
printf 'x\n' > "$TMP/private-quoted/outputs/report.txt"
printf 'cafe row\n' > "$TMP/private-quoted/outputs/caf$(printf '\303\251').csv"
cat > "$TMP/private-quoted/.ai-devops/task-gates.json" <<'EOF'
{"schema_version":1,"paths":[{"glob":"outputs/**","class":"private-evidence"}]}
EOF
git -C "$TMP/private-quoted" add -A
git -C "$TMP/private-quoted" commit -qm private-outputs
check 'the non-ASCII inventory name still binds the sealed route to its class' \
  "rc 3 '$TMP/private-quoted' check --before code-only-review"
check 'and the stop still names the missing fixtures boundary' \
  "out '$TMP/private-quoted' check --before code-only-review | grep -Fq 'synthetic-fixtures-only'"

printf 'a public repository may use the sealed route freely\n'
newrepo "$TMP/public-code"
mkdir -p "$TMP/public-code/bin"
printf '#!/bin/sh\n' > "$TMP/public-code/bin/tool.sh"
( cd "$TMP/public-code" && "$GATES" start --class code ) >/dev/null
check 'a public code change may start a sealed code-only review' \
  "rc 0 '$TMP/public-code' check --before code-only-review"

printf 'an undeclared task still gets classified\n'

newrepo "$TMP/undeclared"
printf 'x\n' > "$TMP/undeclared/note.md"
check 'no declared class falls back to the observed class' "rc 3 '$TMP/undeclared' check --before review"
check 'and says so plainly' "out '$TMP/undeclared' check --before review | grep -Fq 'no task class was declared'"

printf 'existing contracts stay green\n'
legacy="$(printf 'docs/a.md\nREADME.md\n' | bash "$CLASSIFY" pull_request)"
check 'prose-only pull request still bypasses the long suite' \
  "grep -Fqx 'prose_only=true' <<<\"\$legacy\" && grep -Fqx 'run_long=false' <<<\"\$legacy\""
legacy2="$(printf 'bin/ai-task-gates\n' | bash "$CLASSIFY" pull_request)"
check 'a code change still runs the long suite' \
  "grep -Fqx 'prose_only=false' <<<\"\$legacy2\" && grep -Fqx 'code=true' <<<\"\$legacy2\""
legacy3="$(printf 'docs/a.md\n' | bash "$CLASSIFY" push)"
check 'only pull requests may use the prose bypass' "grep -Fqx 'run_long=true' <<<\"\$legacy3\""
subcmd="$(printf 'docs/a.md\n' | "$GATES" classify pull_request)"
standalone="$(printf 'docs/a.md\n' | bash "$CLASSIFY" pull_request)"
check 'the classifier subcommand matches the standalone script' "[ \"\$subcmd\" = \"\$standalone\" ]"

printf 'usage\n'
check 'an unknown action is a usage error, not a silent allow' "rc 1 '$TMP/gate' check --before teleport"
check 'an unknown class is a usage error' "rc 1 '$TMP/gate' start --class imaginary"
check 'version prints' "out '$TMP/gate' version | grep -q '^ai-task-gates '"

check 'scoped skill gate refuses missing plan and approval' \
  "rc 3 '$TMP/rs' check --before scoped-skills-install"
check 'scoped skill gate cannot bypass universal raw archive refusal' \
  "out '$TMP/rawarchive' check --before scoped-skills-install | grep -q 'transcripts/session.jsonl'"
check 'scoped skill plan cannot be supplied to a different action' \
  "rc 1 '$TMP/rs' check --before ship --scoped-skills-plan '$TMP/not-a-plan'"

fi

ai_test_part 3; if ai_test_part_active; then
printf 'installed on PATH through a symlink\n'
# install.sh symlinks every bin/* into /usr/local/bin, and bash reports the
# symlink path in BASH_SOURCE. A gate that resolved its library and policy from
# that path would find neither, and would then either die or allow everything.
LINKDIR="$TMP/usrlocalbin"; mkdir -p "$LINKDIR"
if ln -s "$ROOT/bin/ai-task-gates" "$LINKDIR/ai-task-gates" 2>/dev/null && [ -L "$LINKDIR/ai-task-gates" ]; then
  check 'the gate still runs when invoked through its installed symlink' \
    "env -u AI_TASK_GATES_FILE '$LINKDIR/ai-task-gates' version >/dev/null"
  check 'the gate still classifies when invoked through its installed symlink' \
    "( cd '$TMP/class' && printf 'bin/ai-review-lifecycle\n' | env -u AI_TASK_GATES_FILE '$LINKDIR/ai-task-gates' explain --json --paths-from - ) | jq -e '.observed_class==\"code\"' >/dev/null"
else
  printf '  skip symlink cases (this filesystem does not make real symlinks)\n'
fi

# A copy that is genuinely detached from the repository - no symlink to follow -
# must refuse loudly rather than run with no policy and allow everything.
ORPHAN="$TMP/orphan"; mkdir -p "$ORPHAN"; cp "$ROOT/bin/ai-task-gates" "$ORPHAN/ai-task-gates"
ORPHAN_OUT="$( cd "$TMP/class" && env -u AI_TASK_GATES_FILE "$ORPHAN/ai-task-gates" version 2>&1 )"; ORPHAN_RC=$?
check 'a gate detached from its library refuses instead of allowing' "[ '$ORPHAN_RC' -eq 4 ]"
check 'and says what it could not find' \
  "printf '%s' \"\$ORPHAN_OUT\" | grep -q 'tools/lib/task-gates.sh'"

printf 'the policy matches its published schema\n'
VALIDATE="$ROOT/tools/ci/validate-task-gates.py"
PY_BIN="$(command -v python3 || command -v python)"
check 'the shipped contract validates against the schema' \
  "'$PY_BIN' '$VALIDATE' '$ROOT/config/task-gates.json'"
check 'the ai-devops pilot declaration validates against the schema' \
  "'$PY_BIN' '$VALIDATE' '$ROOT/.ai-devops/task-gates.json'"
SCHEMA_TMP="$TMP/schema"; mkdir -p "$SCHEMA_TMP"
"$PY_BIN" - "$SCHEMA_TMP" "$ROOT/config/task-gates.json" <<'EOF'
import json, pathlib, sys
out, src = pathlib.Path(sys.argv[1]), sys.argv[2]
base = json.loads(pathlib.Path(src).read_text(encoding='utf-8'))
weak = json.loads(json.dumps(base)); weak['default']['fallback_class'] = 'prose'
(out / 'weak.json').write_text(json.dumps(weak), encoding='utf-8')
ghost = json.loads(json.dumps(base)); ghost['default']['paths'].append({'glob': 'x', 'class': 'invented'})
(out / 'ghost.json').write_text(json.dumps(ghost), encoding='utf-8')
stray = json.loads(json.dumps(base)); stray['surprise'] = 1
(out / 'stray.json').write_text(json.dumps(stray), encoding='utf-8')
EOF
check 'a fallback set to the weakest class is rejected' \
  "! '$PY_BIN' '$VALIDATE' '$SCHEMA_TMP/weak.json'"
check 'a path rule naming an undeclared class is rejected' \
  "! '$PY_BIN' '$VALIDATE' '$SCHEMA_TMP/ghost.json'"
check 'an unrecognised top-level key is rejected' \
  "! '$PY_BIN' '$VALIDATE' '$SCHEMA_TMP/stray.json'"
jq '.action_gates = {"teleport": {"require_gate": {"prose": "whatever"}}}' \
  "$ROOT/config/task-gates.json" > "$SCHEMA_TMP/bad-action.json"
jq '.action_gates["code-only-review"].require_gate["made-up-class"] = "whatever"' \
  "$ROOT/config/task-gates.json" > "$SCHEMA_TMP/bad-class.json"
jq '.native_profile_release.database["private-evidence"] = "whatever"' \
  "$ROOT/config/task-gates.json" > "$SCHEMA_TMP/bad-release.json"
jq '.application_source_releases["popcre/designflow-backend"].target.project = "wrong-project"' \
  "$ROOT/config/task-gates.json" > "$SCHEMA_TMP/bad-application-target.json"
newrepo "$TMP/schema-repo"
check 'a reviewer release broadening the private-evidence boundary fails closed' \
  "[ \"\$(AI_TASK_GATES_FILE='$SCHEMA_TMP/bad-release.json' out '$TMP/schema-repo' check --before review >/dev/null 2>&1; echo \$?)\" = 4 ]"
check 'a centrally altered application release target fails schema validation' \
  "! '$PY_BIN' '$VALIDATE' '$SCHEMA_TMP/bad-application-target.json'"
check 'an action-gate naming an unknown action fails closed' \
  "[ \"\$(AI_TASK_GATES_FILE='$SCHEMA_TMP/bad-action.json' out '$TMP/schema-repo' check --before review >/dev/null 2>&1; echo \$?)\" = 4 ]"
check 'an action-gate naming an undeclared class fails closed' \
  "[ \"\$(AI_TASK_GATES_FILE='$SCHEMA_TMP/bad-class.json' out '$TMP/schema-repo' check --before review >/dev/null 2>&1; echo \$?)\" = 4 ]"

# The application exception is an exact committed source target, not a generic
# release of deployment actions or the reviewer-safety refusal.
source_release_log="$TMP/source-release-tests.log"
if "$PY_BIN" "$ROOT/tests/test_application_source_release.py" >"$source_release_log" 2>&1; then
  ok 'new source-release proof module passes offline real-graph and mocked API tests'
else
  cat "$source_release_log"
  bad 'new source-release proof module passes offline real-graph and mocked API tests'
fi

model_only_log="$TMP/model-only-release-tests.log"
if "$PY_BIN" "$ROOT/tests/test-model-only-release.py" >"$model_only_log" 2>&1; then
  ok 'model-only develop lane proof module passes offline tests'
else
  cat "$model_only_log"
  bad 'model-only develop lane proof module passes offline tests'
fi

for new_repo in designflow-tracking designflow-frontend designflow-item-master; do
  # Owner ruling 2026-11-03 ("get rid of that rule"), leftover removed on
  # Albert's 2026-12-25 "yes, remove the leftover check": an application whose
  # upstream declaration lists cloud-build-release-review still deploys by the
  # ordinary route from any machine, exactly like designflow-backend. A structural
  # change is not refused here; the gate names the shared-db route as unchecked.
  ANY_HOST="$TMP/$new_repo-any-host"
  newrepo "$ANY_HOST" "popcre/$new_repo"
  mkdir -p "$ANY_HOST/.ai-devops" "$ANY_HOST/supabase"
  printf '%s\n' '{"schema_version":1,"gates":{"deployment":{"required":["cloud-build-release-review"]}}}' \
    > "$ANY_HOST/.ai-devops/task-gates.json"
  git -C "$ANY_HOST" add .ai-devops && git -C "$ANY_HOST" commit -qm 'upstream release declaration'
  ANY_HOST_BASE="$(git -C "$ANY_HOST" rev-parse HEAD)"
  printf '%s\n' '// ordinary app release fixture' > "$ANY_HOST/app.js"
  git -C "$ANY_HOST" add app.js && git -C "$ANY_HOST" commit -qm 'ordinary source release'
  ( cd "$ANY_HOST" && "$GATES" start --class deployment --base "$ANY_HOST_BASE" >/dev/null 2>&1 )
  check "$new_repo ordinary release deploys from any machine (owner ruling 2026-11-03)" \
    "rc 0 '$ANY_HOST' check --before deploy --technical-only 'Release fixture tests routing only' --acknowledge 'owner authorization fixture'"
  printf '%s\n' '-- owned structural delta' > "$ANY_HOST/supabase/owned.sql"
  git -C "$ANY_HOST" add supabase && git -C "$ANY_HOST" commit -qm 'structural change'
  check "$new_repo structural change names the unchecked shared-db route" \
    "out '$ANY_HOST' check --before deploy --technical-only 'Release fixture tests routing only' --acknowledge 'owner authorization fixture' | grep 'not checked by this tool' | grep -q 'route-to-shared-db-repository'"
  NEW_APP="$TMP/$new_repo-release"
  newrepo "$NEW_APP" "popcre/$new_repo"
  NEW_BASE="$(git -C "$NEW_APP" rev-parse HEAD)"
  mkdir -p "$NEW_APP/.ai-devops" "$NEW_APP/supabase"
  jq --arg repo "popcre/$new_repo" '.application_source_releases[$repo].target' \
    "$ROOT/config/task-gates.json" > "$NEW_APP/.ai-devops/application-release-target.json"
  printf '%s\n' '{"schema_version":1,"gates":{"deployment":{"required":["cloud-build-release-review"]}}}' \
    > "$NEW_APP/.ai-devops/task-gates.json"
  printf '%s\n' '-- actual owned structural delta, not an inherited mirror' > "$NEW_APP/supabase/owned.sql"
  git -C "$NEW_APP" add .ai-devops supabase && git -C "$NEW_APP" commit -qm 'new target structural refusal fixture'
  ( cd "$NEW_APP" && "$GATES" start --class deployment --base "$NEW_BASE" >/dev/null 2>&1 )
  if [ "$("$PY_BIN" -c 'import sys; print(sys.platform)')" != linux ]; then
    check "$new_repo new Linux-only target refuses unsupported platform without affecting backend" \
      "rc 3 '$NEW_APP' check --before deploy --application-release-target .ai-devops/application-release-target.json"
    continue
  fi
  # CI may put its own Git in /usr/local/bin. The admitted fixture must select
  # the lane's pinned /usr/bin/git; an alternate PATH remains a runtime refusal.
  mkdir -p "$TMP/new-app-shadow-git"
  printf '#!/bin/sh\nexec /usr/bin/git "$@"\n' > "$TMP/new-app-shadow-git/git"
  chmod +x "$TMP/new-app-shadow-git/git"
  check "$new_repo alternate PATH Git still fails pre-discovery confinement" \
    "got=\"\$(PATH='$TMP/new-app-shadow-git':\"\$PATH\" out '$NEW_APP' check --before deploy --application-release-target .ai-devops/application-release-target.json)\"; status=\$?; [ \"\$status\" -eq 3 ] && printf '%s\\n' \"\$got\" | grep -q 'pre-discovery confinement refused'"
  check "$new_repo cannot hide an actual shared-db contributor behind deployment rank" \
    "got=\"\$(PATH='/usr/bin:/bin':\"\$PATH\" out '$NEW_APP' check --before deploy --application-release-target .ai-devops/application-release-target.json)\"; status=\$?; [ \"\$status\" -eq 3 ] && printf '%s\\n' \"\$got\" | grep -q 'cannot contain structural'"
  check "$new_repo no receipt is published by structural refusal" \
    "! jq -e '.overrides | any(.kind==\"application-source-release\")' \"\$(state_file_for '$NEW_APP')\" >/dev/null"
  NEW_STATE="$(state_file_for "$NEW_APP")"
  jq '.overrides=[{kind:"application-source-release",action:"deploy",observed_class:"deployment",reason:"legacy backend receipt"}]' \
    "$NEW_STATE" > "$NEW_STATE.fixture"
  mv "$NEW_STATE.fixture" "$NEW_STATE"
  cp "$NEW_STATE" "$NEW_STATE.before"
  git -C "$NEW_APP" rm -q supabase/owned.sql && git -C "$NEW_APP" commit -qm 'no owned structural delta remains'
  check "$new_repo old backend receipt cannot authorize an off-branch new-target release" \
    "rc 3 '$NEW_APP' check --before deploy --application-release-target .ai-devops/application-release-target.json && cmp -s '$NEW_STATE' '$NEW_STATE.before'"
  check "$new_repo Git directory injection is refused before discovery" \
    "(cd '$NEW_APP' && GIT_DIR='/not/a/repository' '$GATES' check --before deploy --application-release-target .ai-devops/application-release-target.json 2>&1) | grep -q 'pre-discovery confinement refused'"
  # The opt-in declaration is already upstream in this future-release case.
  # Only ordinary app/pipeline files change.
  NEW_FUTURE_BASE="$(git -C "$NEW_APP" rev-parse HEAD)"
  printf '%s\n' '// next ordinary app release fixture' > "$NEW_APP/app.js"
  printf '%s\n' 'steps: []' > "$NEW_APP/cloudbuild.yaml"
  git -C "$NEW_APP" add app.js cloudbuild.yaml && git -C "$NEW_APP" commit -qm 'future ordinary source release'
  ( cd "$NEW_APP" && "$GATES" start --class deployment --base "$NEW_FUTURE_BASE" >/dev/null 2>&1 )
  check "$new_repo closed-gate opt-in leaves review action unchanged" \
    "rc 0 '$NEW_APP' check --before review"
  # A forged backend manifest cannot switch source identity to the old route.
  jq '.application_source_releases["popcre/designflow-backend"].target' \
    "$ROOT/config/task-gates.json" > "$NEW_APP/.ai-devops/application-release-target.json"
  git -C "$NEW_APP" add .ai-devops/application-release-target.json && git -C "$NEW_APP" commit -qm 'forged backend target'
  check "$new_repo forged backend manifest cannot acquire a new-target receipt" \
    "rc 3 '$NEW_APP' check --before deploy --application-release-target .ai-devops/application-release-target.json"
done

for policy_case in missing fifth cross-target; do
  case "$policy_case" in
    missing) policy_filter='del(.application_source_releases["popcre/designflow-tracking"])' ;;
    fifth) policy_filter='.application_source_releases["popcre/foreign"] = .application_source_releases["popcre/designflow-backend"]' ;;
    cross-target) policy_filter='.application_source_releases["popcre/designflow-tracking"].target.service = "popcre-albert-item-sandbox"' ;;
  esac
  jq "$policy_filter" "$ROOT/config/task-gates.json" > "$SCHEMA_TMP/release-$policy_case.json"
  check "closed four-target source release schema rejects $policy_case policy" \
    "! '$PY_BIN' '$VALIDATE' '$SCHEMA_TMP/release-$policy_case.json'"
done

APP="$TMP/application-release"
newrepo "$APP" popcre/designflow-backend
APP_BASE="$(git -C "$APP" rev-parse HEAD)"
( cd "$APP" && "$GATES" start --class deployment --base "$APP_BASE" >/dev/null 2>&1 )
mkdir -p "$APP/.ai-devops"
cat > "$APP/.ai-devops/task-gates.json" <<'EOF'
{"schema_version":1,"paths":[{"glob":"src/router.ts","class":"reviewer-safety"}],"gates":{"deployment":{"required":["cloud-build-release-review"]}}}
EOF
cat > "$APP/.ai-devops/application-release-target.json" <<'EOF'
{"schema_version":1,"repository":"popcre/designflow-backend","route":"cloud-build-branch-push","branch":"sandbox-albert","project":"lithe-breaker-323913","region":"us-east4","service":"popcre-albert-core-sandbox"}
EOF
printf 'steps: []\n' > "$APP/cloudbuild.yaml"
mkdir -p "$APP/bin"
printf '# application reviewer route fixture\n' > "$APP/bin/ai-review-lifecycle"
mkdir -p "$APP/src"
printf 'reviewed application router fixture\n' > "$APP/src/router.ts"
git -C "$APP" add .ai-devops/task-gates.json .ai-devops/application-release-target.json cloudbuild.yaml bin/ai-review-lifecycle src/router.ts
git -C "$APP" commit -qm 'declare reviewed sandbox source target'
APP_HEAD="$(git -C "$APP" rev-parse HEAD)"
APP_APPROVAL="$(appr "$APP" deploy "$APP_HEAD")"
check 'application release fixture actually contains a changed reviewer-safety router' \
  "out '$APP' explain --json | jq -e '.changes | any(.class==\"reviewer-safety\" and .path==\"src/router.ts\")' >/dev/null"
check 'mixed protected application source keeps the generic deployment refusal' \
  "rc 3 '$APP' check --before deploy --reviewer-approval '$APP_APPROVAL'"
# Owner ruling 2026-11-03 ("get rid of that rule"): DesignFlow sandbox
# releases are not confined to one designated computer. A reviewer-safety
# change in the three named apps generic-deploys like anywhere else.
APP3="$TMP/application-release-designflow"
newrepo "$APP3" popcre/designflow-tracking
APP3_BASE="$(git -C "$APP3" rev-parse HEAD)"
( cd "$APP3" && "$GATES" start --class deployment --base "$APP3_BASE" >/dev/null 2>&1 )
mkdir -p "$APP3/.ai-devops" "$APP3/src"
printf '%s\n' '{"schema_version":1,"paths":[{"glob":"src/router.ts","class":"reviewer-safety"}],"gates":{"deployment":{"required":["owner-authorization"]}}}' \
  > "$APP3/.ai-devops/task-gates.json"
printf 'steps: []\n' > "$APP3/cloudbuild.yaml"
printf 'reviewed application router fixture\n' > "$APP3/src/router.ts"
git -C "$APP3" add .ai-devops/task-gates.json cloudbuild.yaml src/router.ts
git -C "$APP3" commit -qm 'designflow reviewer-safety release fixture'
check 'designflow app reviewer-safety change generic-deploys per owner ruling 2026-11-03' \
  "rc 0 '$APP3' check --before deploy --technical-only 'Release fixture tests routing only'"

# Owner ruling 2026-12-30 (Q35): u2giants/popcrm-web deploys automatically on
# merge to main via Coolify/GHCR, so its reviewer-safety paths open the generic
# deploy lane both alone and combined with deployment paths while preserving
# every declared required gate and keeping other repositories strictly sealed.
POPCRM_POLICY='{"schema_version":1,"paths":[{"glob":"AGENTS.md","class":"reviewer-safety"},{"glob":"src/**","class":"ui-live-workflow"},{"glob":"src/auth/**","class":"reviewer-safety"},{"glob":"src/lib/supabase.ts","class":"reviewer-safety"},{"glob":"workers/**","class":"reviewer-safety"},{"glob":".github/workflows/**","class":"deployment"},{"glob":"Dockerfile","class":"deployment"},{"glob":".env.example","class":"deployment"},{"glob":"migrations/**","class":"shared-db"}],"gates":{"reviewer-safety":{"required":["direct-main-reconciliation","local-tests","repository-rulebook-full-treatment"],"forbidden_actions":[]},"deployment":{"required":["direct-main-reconciliation","local-tests","production-release-review","owner-authorization"],"forbidden_actions":[]},"shared-db":{"required":["stop-and-route-to-u2giants-shared-db"],"forbidden_actions":["database"]}}}'

POPCRM_MIXED="$TMP/popcrm-mixed-release"
newrepo "$POPCRM_MIXED" u2giants/popcrm-web
mkdir -p "$POPCRM_MIXED/.ai-devops"
printf '%s\n' "$POPCRM_POLICY" > "$POPCRM_MIXED/.ai-devops/task-gates.json"
git -C "$POPCRM_MIXED" add .ai-devops/task-gates.json && git -C "$POPCRM_MIXED" commit -qm 'popcrm policy'
POPCRM_MIXED_BASE="$(git -C "$POPCRM_MIXED" rev-parse HEAD)"
git -C "$POPCRM_MIXED" checkout -qb feat/popcrm-mixed
( cd "$POPCRM_MIXED" && "$GATES" start --class deployment --base "$POPCRM_MIXED_BASE" >/dev/null 2>&1 )
mkdir -p "$POPCRM_MIXED/workers" "$POPCRM_MIXED/.github/workflows" "$POPCRM_MIXED/src/lib"
printf 'export const worker = true;\n' > "$POPCRM_MIXED/workers/crm-worker.mjs"
printf 'export const supabase = true;\n' > "$POPCRM_MIXED/src/lib/supabase.ts"
printf 'VITE_API_URL=https://example.invalid\n' > "$POPCRM_MIXED/.env.example"
printf 'name: deploy\n' > "$POPCRM_MIXED/.github/workflows/deploy.yml"
printf '# rules\n' > "$POPCRM_MIXED/AGENTS.md"
git -C "$POPCRM_MIXED" add workers .github .env.example src AGENTS.md
git -C "$POPCRM_MIXED" commit -qm 'popcrm mixed reviewer-safety and deployment release'
POPCRM_MIXED_OUT="$(out "$POPCRM_MIXED" check --before deploy --technical-only 'Retired key cleanup release fixture')"
POPCRM_MIXED_RC=$?
check 'popcrm-web allows deploy for mixed reviewer-safety and deployment PRs while keeping all declared gates' \
  "[ '$POPCRM_MIXED_RC' -eq 0 ] && grep -q 'effective class \"deployment\" in u2giants/popcrm-web' <<<\"\$POPCRM_MIXED_OUT\" && grep -q 'local-tests' <<<\"\$POPCRM_MIXED_OUT\" && grep -q 'direct-main-reconciliation' <<<\"\$POPCRM_MIXED_OUT\" && grep -q 'repository-rulebook-full-treatment' <<<\"\$POPCRM_MIXED_OUT\" && grep -q 'production-release-review' <<<\"\$POPCRM_MIXED_OUT\" && grep -q 'owner-authorization' <<<\"\$POPCRM_MIXED_OUT\""

POPCRM_PURE="$TMP/popcrm-pure-reviewer-safety"
newrepo "$POPCRM_PURE" u2giants/popcrm-web
mkdir -p "$POPCRM_PURE/.ai-devops"
printf '%s\n' "$POPCRM_POLICY" > "$POPCRM_PURE/.ai-devops/task-gates.json"
git -C "$POPCRM_PURE" add .ai-devops/task-gates.json && git -C "$POPCRM_PURE" commit -qm 'popcrm policy'
POPCRM_PURE_BASE="$(git -C "$POPCRM_PURE" rev-parse HEAD)"
git -C "$POPCRM_PURE" checkout -qb feat/popcrm-pure
( cd "$POPCRM_PURE" && "$GATES" start --class reviewer-safety --base "$POPCRM_PURE_BASE" >/dev/null 2>&1 )
mkdir -p "$POPCRM_PURE/workers"
printf 'export const worker = 2;\n' > "$POPCRM_PURE/workers/crm-worker.mjs"
git -C "$POPCRM_PURE" add workers && git -C "$POPCRM_PURE" commit -qm 'popcrm worker-only change'
POPCRM_PURE_OUT="$(out "$POPCRM_PURE" check --before deploy --technical-only 'Worker-only release fixture')"
POPCRM_PURE_RC=$?
check 'popcrm-web allows deploy for pure reviewer-safety worker PRs while keeping required gates' \
  "[ '$POPCRM_PURE_RC' -eq 0 ] && grep -q 'effective class \"reviewer-safety\" in u2giants/popcrm-web' <<<\"\$POPCRM_PURE_OUT\" && grep -q 'local-tests' <<<\"\$POPCRM_PURE_OUT\" && grep -q 'direct-main-reconciliation' <<<\"\$POPCRM_PURE_OUT\" && grep -q 'repository-rulebook-full-treatment' <<<\"\$POPCRM_PURE_OUT\""
check 'popcrm-web explain omits deploy from forbidden_actions on pure reviewer-safety' \
  "out '$POPCRM_PURE' explain --json | jq -e '.changed_count==1 and .effective_class==\"reviewer-safety\" and (.forbidden_actions | index(\"deploy\") == null) and (.forbidden_actions | index(\"database\") != null)' >/dev/null"
check 'popcrm-web pure reviewer-safety still blocks database, infrastructure, production, and shared-db-promotion' \
  "rc 3 '$POPCRM_PURE' check --before database && rc 3 '$POPCRM_PURE' check --before infrastructure && rc 3 '$POPCRM_PURE' check --before production && rc 3 '$POPCRM_PURE' check --before shared-db-promotion"
mkdir -p "$POPCRM_PURE/migrations"
printf 'select 1;\n' > "$POPCRM_PURE/migrations/001.sql"
( cd "$POPCRM_PURE" && "$GATES" start --class shared-db --base "$POPCRM_PURE_BASE" >/dev/null 2>&1 )
check 'popcrm-web shared-db change remains blocked for generic deploy' \
  "rc 3 '$POPCRM_PURE' check --before deploy --technical-only 'Shared-db refusal fixture'"
rm -rf "$POPCRM_PURE/migrations"
( cd "$POPCRM_PURE" && "$GATES" start --class reviewer-safety --base "$POPCRM_PURE_BASE" >/dev/null 2>&1 )
jq '.gates["reviewer-safety"].forbidden_actions=["deploy"]' "$POPCRM_PURE/.ai-devops/task-gates.json" > "$POPCRM_PURE/.ai-devops/task-gates.json.tmp"
mv "$POPCRM_PURE/.ai-devops/task-gates.json.tmp" "$POPCRM_PURE/.ai-devops/task-gates.json"
check 'popcrm-web respects a consumer-declared deploy ban on reviewer-safety' \
  "rc 3 '$POPCRM_PURE' check --before deploy --technical-only 'Consumer deploy ban fixture'"

OTHER_APP="$TMP/other-app-reviewer-safety"
newrepo "$OTHER_APP" u2giants/popdam3
mkdir -p "$OTHER_APP/.ai-devops" "$OTHER_APP/workers"
printf '%s\n' "$POPCRM_POLICY" > "$OTHER_APP/.ai-devops/task-gates.json"
git -C "$OTHER_APP" add .ai-devops/task-gates.json && git -C "$OTHER_APP" commit -qm 'other app policy'
OTHER_APP_BASE="$(git -C "$OTHER_APP" rev-parse HEAD)"
git -C "$OTHER_APP" checkout -qb feat/other-app
( cd "$OTHER_APP" && "$GATES" start --class deployment --base "$OTHER_APP_BASE" >/dev/null 2>&1 )
printf 'export const worker = true;\n' > "$OTHER_APP/workers/job.mjs"
printf 'ENV=1\n' > "$OTHER_APP/.env.example"
git -C "$OTHER_APP" add workers .env.example && git -C "$OTHER_APP" commit -qm 'other app mixed change'
check 'other application repositories remain refused for generic deploy on reviewer-safety' \
  "got=\"\$(out '$OTHER_APP' check --before deploy --technical-only 'Other repo refusal fixture')\"; status=\$?; [ \"\$status\" -eq 3 ] && grep -q 'Reviewer-safety changes cannot use the generic deploy action' <<<\"\$got\""

AIDEVOPS_SEAL="$TMP/ai-devops-reviewer-safety-seal"
newrepo "$AIDEVOPS_SEAL" popcre/ai-devops
mkdir -p "$AIDEVOPS_SEAL/.ai-devops" "$AIDEVOPS_SEAL/bin"
printf '%s\n' '{"schema_version":1,"paths":[{"glob":"bin/sealed-reviewer","class":"reviewer-safety"}]}' > "$AIDEVOPS_SEAL/.ai-devops/task-gates.json"
git -C "$AIDEVOPS_SEAL" add .ai-devops/task-gates.json && git -C "$AIDEVOPS_SEAL" commit -qm 'seal fixture'
AIDEVOPS_SEAL_BASE="$(git -C "$AIDEVOPS_SEAL" rev-parse HEAD)"
git -C "$AIDEVOPS_SEAL" checkout -qb feat/sealed-reviewer
( cd "$AIDEVOPS_SEAL" && "$GATES" start --class reviewer-safety --base "$AIDEVOPS_SEAL_BASE" >/dev/null 2>&1 )
printf '#!/usr/bin/env bash\n' > "$AIDEVOPS_SEAL/bin/sealed-reviewer"
git -C "$AIDEVOPS_SEAL" add bin/sealed-reviewer && git -C "$AIDEVOPS_SEAL" commit -qm 'sealed reviewer change'
check 'popcre/ai-devops remains strictly refused for generic deploy on reviewer-safety' \
  "got=\"\$(out '$AIDEVOPS_SEAL' check --before deploy --technical-only 'Toolkit seal refusal fixture')\"; status=\$?; [ \"\$status\" -eq 3 ] && grep -q 'Reviewer-safety changes cannot use the generic deploy action' <<<\"\$got\""
check 'the exact committed application source target records its independent approval' \
  "out '$APP' check --before deploy --technical-only 'Release fixture tests routing only' --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL' | grep -q 'recorded exact application source-release override'"
check 'outside shared-db the application source route records its release without a reviewer approval' \
  "rc 0 '$APP' check --before deploy --technical-only 'Release fixture tests routing only' --application-release-target .ai-devops/application-release-target.json"
# #2041: the application source route waits for no reviewer verdict; a
# supplied report (even a REJECT) is ignored, never required.
check 'application source route ignores a reviewer REJECT (review is advisory)' \
  "rc 0 '$APP' check --before deploy --technical-only 'Release fixture tests routing only' --application-release-target .ai-devops/application-release-target.json --reviewer-approval \"\$(appr '$APP' deploy '$APP_HEAD' '.verdict=\"REJECT\"')\""
check 'application source target cannot be used for another action' \
  "rc 3 '$APP' check --before review --application-release-target .ai-devops/application-release-target.json"
check 'application source target cannot override an explicit comparison base' \
  "rc 3 '$APP' check --before deploy --base HEAD --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL'"
check 'application source target cannot combine with acknowledgement' \
  "rc 3 '$APP' check --before deploy --acknowledge reason --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL'"
check 'application source target cannot combine with toolkit installation arguments' \
  "rc 3 '$APP' check --before deploy --target-head HEAD --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL'"
check 'application source target cannot combine with small-owner entry' \
  "rc 3 '$APP' check --before deploy --small-owner-entry https://github.com/popcre/designflow-backend/issues/1 --row-count 1 --owner-quote request --application-release-target .ai-devops/application-release-target.json"
check 'application source target rejects a noncanonical manifest path' \
  "rc 3 '$APP' check --before deploy --application-release-target cloudbuild.yaml --reviewer-approval '$APP_APPROVAL'"
 jq '.owner_release.deploy={deployment:"generic-release"}' "$ROOT/config/task-gates.json" > "$SCHEMA_TMP/generic-deployment-release.json"
check 'application source route fails closed if central policy adds a generic protected deployment release' \
  "AI_TASK_GATES_FILE='$SCHEMA_TMP/generic-deployment-release.json' rc 4 '$APP' check --before deploy --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL'"
check 'application source override is persisted with its exact head and manifest blob' \
  "jq -e '.overrides | any(.kind==\"application-source-release\" and .action==\"deploy\" and (.reason|contains(\"head=$APP_HEAD manifest_blob=\")))' \"\$(state_file_for '$APP')\" >/dev/null"

PRIVATE_APP="$TMP/private-application"
newrepo "$PRIVATE_APP" popcre/designflow-backend
( cd "$PRIVATE_APP" && "$GATES" start --class code --base HEAD >/dev/null 2>&1 )
mkdir -p "$PRIVATE_APP/.ai-devops" "$PRIVATE_APP/disney-dcpvault"
printf '%s\n' '{"schema_version":1,"paths":[{"glob":"disney-dcpvault/**","class":"private-evidence"}],"gates":{"private-evidence":{"required":["synthetic-fixtures-only"],"forbidden_actions":["deploy"]}}}' > "$PRIVATE_APP/.ai-devops/task-gates.json"
cp "$APP/.ai-devops/application-release-target.json" "$PRIVATE_APP/.ai-devops/application-release-target.json"
printf 'id,name\n1,secret\n' > "$PRIVATE_APP/disney-dcpvault/rows.csv"
git -C "$PRIVATE_APP" add .ai-devops disney-dcpvault && git -C "$PRIVATE_APP" commit -qm 'add private evidence to app fixture'
check 'private application fixture is classified as private-evidence' \
  "( cd '$PRIVATE_APP' && '$GATES' explain --json | jq -e '.effective_class==\"private-evidence\"' >/dev/null )"
check 'application source target cannot release private-evidence changes' \
  "rc 3 '$PRIVATE_APP' check --before deploy --application-release-target .ai-devops/application-release-target.json"

TOOLKIT_APP="$TMP/toolkit-application"
newrepo "$TOOLKIT_APP" u2giants/ai-devops
( cd "$TOOLKIT_APP" && "$GATES" start --class deployment >/dev/null 2>&1 )
mkdir -p "$TOOLKIT_APP/.ai-devops"
printf '%s\n' '{"schema_version":1,"gates":{"deployment":{"required":["cloud-build-release-review"]}}}' > "$TOOLKIT_APP/.ai-devops/task-gates.json"
cp "$APP/.ai-devops/application-release-target.json" "$TOOLKIT_APP/.ai-devops/application-release-target.json"
printf 'steps: []\n' > "$TOOLKIT_APP/cloudbuild.yaml"
git -C "$TOOLKIT_APP" add .ai-devops cloudbuild.yaml && git -C "$TOOLKIT_APP" commit -qm 'add toolkit target fixture'
TOOLKIT_APPROVAL="$(appr "$TOOLKIT_APP" deploy "$(git -C "$TOOLKIT_APP" rev-parse HEAD)")"
check 'application source target cannot authorize a toolkit repository' \
  "out '$TOOLKIT_APP' check --before deploy --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$TOOLKIT_APPROVAL' 2>&1 | grep -q 'limited to canonical popcre/designflow-backend'"

APP_OLD_APPROVAL="$APP_APPROVAL"
printf 'source moved after review\n' >> "$APP/README.md"
git -C "$APP" add README.md && git -C "$APP" commit -qm 'move source after prior approval'
APP_HEAD="$(git -C "$APP" rev-parse HEAD)"
APP_APPROVAL="$(appr "$APP" deploy "$APP_HEAD")"
APP_STATE="$(state_file_for "$APP")"
APP_STATE_BEFORE="$TMP/app-state-before-publication-failure.json"
cp "$APP_STATE" "$APP_STATE_BEFORE"
APP_WRITE_OUT="$(cd "$APP" && PATH="$TMP/app-mv-fail:$PATH" AI_TEST_ATOMIC_TARGET="$APP_STATE" AI_TEST_REAL_MV="$APP_REAL_MV" "$GATES" check --before deploy --technical-only "Test atomic release recording" --application-release-target .ai-devops/application-release-target.json --reviewer-approval "$APP_APPROVAL" 2>&1)"; APP_WRITE_RC=$?
check 'application source route fails closed when exact override state cannot be recorded' \
  "[ '$APP_WRITE_RC' -eq 3 ] && printf '%s' \"\$APP_WRITE_OUT\" | grep -q 'exact application source-release proof could not be recorded' && cmp -s '$APP_STATE' '$APP_STATE_BEFORE' && ! jq -e --arg h '$APP_HEAD' '.overrides | any(.kind==\"application-source-release\" and (.reason|contains(\"head=\"+\$h)))' '$APP_STATE' >/dev/null"

cp "$APP/.ai-devops/application-release-target.json" "$TMP/valid-application-manifest.json"
for schema_value in true 1.0 '"1"'; do
  cp "$TMP/valid-application-manifest.json" "$APP/.ai-devops/application-release-target.json"
  python3 - "$APP/.ai-devops/application-release-target.json" "$APP/manifest.tmp" "$schema_value" <<'PY'
import json, pathlib, sys
value = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
value["schema_version"] = json.loads(sys.argv[3])
pathlib.Path(sys.argv[2]).write_text(json.dumps(value) + "\n", encoding="utf-8")
PY
  mv "$APP/manifest.tmp" "$APP/.ai-devops/application-release-target.json"
  git -C "$APP" add .ai-devops/application-release-target.json && git -C "$APP" commit -qm 'invalid application manifest version type'
  APP_APPROVAL="$(appr "$APP" deploy "$(git -C "$APP" rev-parse HEAD)")"
  check "application source route rejects schema_version type $schema_value in a committed manifest" \
    "rc 3 '$APP' check --before deploy --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL'"
done
for field in repository route branch project region service; do
  cp "$TMP/valid-application-manifest.json" "$APP/.ai-devops/application-release-target.json"
  case "$field" in
    *) jq --arg k "$field" '.[$k]="unapproved"' "$APP/.ai-devops/application-release-target.json" > "$APP/manifest.tmp" ;;
  esac
  mv "$APP/manifest.tmp" "$APP/.ai-devops/application-release-target.json"
  git -C "$APP" add .ai-devops/application-release-target.json && git -C "$APP" commit -qm 'invalid application manifest target binding'
  APP_APPROVAL="$(appr "$APP" deploy "$(git -C "$APP" rev-parse HEAD)")"
  check "application source route rejects a wrong $field binding" \
    "rc 3 '$APP' check --before deploy --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL'"
done
cp "$TMP/valid-application-manifest.json" "$APP/.ai-devops/application-release-target.json"
printf '{"schema_version":1,"schema_version":1,"repository":"popcre/designflow-backend","route":"cloud-build-branch-push","branch":"sandbox-albert","project":"lithe-breaker-323913","region":"us-east4","service":"popcre-albert-core-sandbox"}\n' > "$APP/.ai-devops/application-release-target.json"
git -C "$APP" add .ai-devops/application-release-target.json && git -C "$APP" commit -qm 'duplicate application manifest key'
APP_APPROVAL="$(appr "$APP" deploy "$(git -C "$APP" rev-parse HEAD)")"
check 'application source route rejects duplicate manifest keys' \
  "rc 3 '$APP' check --before deploy --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL'"
printf '{broken\n' > "$APP/.ai-devops/application-release-target.json"
git -C "$APP" add .ai-devops/application-release-target.json && git -C "$APP" commit -qm 'malformed application manifest JSON'
APP_APPROVAL="$(appr "$APP" deploy "$(git -C "$APP" rev-parse HEAD)")"
check 'application source route rejects malformed manifest JSON' \
  "rc 3 '$APP' check --before deploy --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL'"
cp "$TMP/valid-application-manifest.json" "$APP/.ai-devops/application-release-target.json"
git -C "$APP" add .ai-devops/application-release-target.json && git -C "$APP" commit -qm 'restore valid application manifest'
APP_APPROVAL="$(appr "$APP" deploy "$(git -C "$APP" rev-parse HEAD)")"
printf ' ' >> "$APP/.ai-devops/application-release-target.json"
check 'application source route rejects a dirty manifest even when its values remain valid' \
  "rc 3 '$APP' check --before deploy --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL'"
rm "$APP/.ai-devops/application-release-target.json"
ln -s README.md "$APP/.ai-devops/application-release-target.json"
check 'application source route rejects a symlink manifest' \
  "rc 3 '$APP' check --before deploy --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL'"
rm "$APP/.ai-devops/application-release-target.json"
check 'application source route rejects a missing manifest' \
  "rc 3 '$APP' check --before deploy --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL'"
cp "$TMP/valid-application-manifest.json" "$APP/.ai-devops/application-release-target.json"
jq '.extra="unapproved"' "$APP/.ai-devops/application-release-target.json" > "$APP/manifest.tmp"
mv "$APP/manifest.tmp" "$APP/.ai-devops/application-release-target.json"
check 'application source route rejects an extra manifest property' \
  "rc 3 '$APP' check --before deploy --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL'"
git -C "$APP" checkout -q -- .ai-devops/application-release-target.json
git -C "$APP" rm -q .ai-devops/application-release-target.json && git -C "$APP" commit -qm 'remove application target manifest'
cp "$TMP/valid-application-manifest.json" "$APP/.ai-devops/application-release-target.json"
APP_APPROVAL="$(appr "$APP" deploy "$(git -C "$APP" rev-parse HEAD)")"
check 'application source route rejects an untracked manifest' \
  "rc 3 '$APP' check --before deploy --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL'"
git -C "$APP" add .ai-devops/application-release-target.json && git -C "$APP" commit -qm 'restore application target manifest'
APP_APPROVAL="$(appr "$APP" deploy "$(git -C "$APP" rev-parse HEAD)")"
printf '{"schema_version":1,"gates":{"deployment":{"required":[]}}}\n' > "$APP/.ai-devops/task-gates.json"
check 'application source route requires the consumer declaration gate' \
  "rc 3 '$APP' check --before deploy --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL'"
git -C "$APP" checkout -q -- .ai-devops/task-gates.json
jq '.gates.deployment.forbidden_actions=["deploy"]' "$APP/.ai-devops/task-gates.json" > "$APP/policy.tmp"
mv "$APP/policy.tmp" "$APP/.ai-devops/task-gates.json"
git -C "$APP" add .ai-devops/task-gates.json && git -C "$APP" commit -qm 'consumer forbids application deploy'
APP_APPROVAL="$(appr "$APP" deploy "$(git -C "$APP" rev-parse HEAD)")"
check 'application source target cannot bypass consumer forbidden deploy action' \
  "rc 3 '$APP' check --before deploy --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL'"
git -C "$APP" remote set-url origin https://github.com/popcre/other.git
 ( cd "$APP" && "$GATES" start --class deployment >/dev/null 2>&1 )
check 'application source route rejects a foreign GitHub origin' \
  "out '$APP' check --before deploy --application-release-target .ai-devops/application-release-target.json --reviewer-approval '$APP_APPROVAL' 2>&1 | grep -q 'limited to canonical popcre/designflow-backend'"
git -C "$APP" remote set-url origin https://github.com/popcre/designflow-backend.git

# A flag given without its value must fail fast, never spin: on 2026-09-17 an
# orphaned `start --class` burned 11 CPU-hours and starved the local GLM server.
for args in 'start --class' 'start --class prose --reason' 'start --base' 'check --before' 'check --acknowledge' 'check --reviewer-approval' 'check --base' 'check --application-release-target'; do
  check "missing value for '$args' fails fast instead of looping" \
    "out=\$(timeout 10 bash '$GATES' $args 2>&1); rc=\$?; [ \$rc -eq 1 ] && printf '%s' \"\$out\" | grep -q 'requires a value'"
done

# Owner ruling 2026-10-14 ("Our own safety rules require a second AI to
# approve database writes. Remove that rule."): database writes open without
# an AI reviewer. --small-owner-entry remains optional history only.
newrepo "$TMP/small-entry" popcre/some-app
( cd "$TMP/small-entry" && "$GATES" start --class code >/dev/null 2>&1 )
SMALL_URL='https://github.com/popcre/some-app/issues/7'
SMALL_Q='add the three Hasbro contacts'
mkdir -p "$TMP/small-gh"
jq -n --arg u "$SMALL_URL" '{url:$u, author:{login:"u2giants"}, body:"Owner request (verbatim): \"add the three Hasbro contacts\"", comments:[]}' > "$TMP/small-gh/7.json"
jq -n '{url:"https://github.com/popcre/some-app/issues/8", author:{login:"someone"}, body:"x", comments:[{author:{login:"stranger"}, body:"add the three Hasbro contacts"}]}' > "$TMP/small-gh/8.json"
jq -n '{url:"https://github.com/popcre/some-app/issues/10", user:{login:"someone"}, body:"x", comments:[{user:{login:"popcre"}, body:"please add the two Mattel licensor rows"}]}' > "$TMP/small-gh/10.json"
jq -n '{url:"https://github.com/popcre/some-app/issues/1",author:{login:"u2giants"}, body:"add the three Hasbro contacts", comments:[]}' > "$TMP/small-gh/9.json"
cat > "$TMP/small-gh/gh" <<EOF
#!/usr/bin/env bash
# Fake real gh behind ai-gh: serves issue JSON fixtures by number.
[ "\$1 \$2" = "issue view" ] || { [ "\$1" = api ] && { echo '{"resources":{"core":{"limit":5000,"remaining":5000,"reset":0}}}'; exit 0; }; exit 0; }
f="$TMP/small-gh/\$3.json"; [ -f "\$f" ] && cat "\$f" || exit 1
EOF
chmod +x "$TMP/small-gh/gh"
export AI_GH_REAL_GH="$TMP/small-gh/gh" AI_GH_STATE_DIR="$TMP/small-gh/state" AI_GH_MIN_SPACING_SECONDS=0 AI_GH_NO_WAIT=1
SMALL="--before database --small-owner-entry"
check 'database without reviewer or small entry is allowed (owner ruling 2026-10-14)' \
  "out '$TMP/small-entry' check --before database | grep -q 'skip second-AI approval' && rc 0 '$TMP/small-entry' check --before database"
check 'a 3-row owner entry records optional history without a reviewer' \
  "out '$TMP/small-entry' check $SMALL '$SMALL_URL' --row-count 3 --owner-quote '$SMALL_Q' | grep -q 'optional small owner entry'"
check 'a 10-row owner entry is still valid optional history' \
  "rc 0 '$TMP/small-entry' check $SMALL '$SMALL_URL' --row-count 10 --owner-quote '$SMALL_Q'"
check 'an 11-row entry is refused on the optional path' \
  "rc 3 '$TMP/small-entry' check $SMALL '$SMALL_URL' --row-count 11 --owner-quote '$SMALL_Q'"
check 'a zero or non-numeric row count is refused' \
  "rc 3 '$TMP/small-entry' check $SMALL '$SMALL_URL' --row-count 0 --owner-quote '$SMALL_Q' && rc 3 '$TMP/small-entry' check $SMALL '$SMALL_URL' --row-count 3x --owner-quote '$SMALL_Q'"
check 'a missing row count is refused' \
  "rc 3 '$TMP/small-entry' check $SMALL '$SMALL_URL' --owner-quote '$SMALL_Q'"
check 'a quote absent from the issue is refused' \
  "rc 3 '$TMP/small-entry' check $SMALL '$SMALL_URL' --row-count 3 --owner-quote 'delete every contact row'"
check 'a trivially short quote is refused' \
  "rc 3 '$TMP/small-entry' check $SMALL '$SMALL_URL' --row-count 3 --owner-quote 'add'"
check 'a non-issue URL is refused' \
  "rc 3 '$TMP/small-entry' check $SMALL 'https://example.com/x' --row-count 3 --owner-quote '$SMALL_Q'"
check 'an issue from another repository is refused' \
  "rc 3 '$TMP/small-entry' check $SMALL 'https://github.com/popcre/other/issues/7' --row-count 3 --owner-quote '$SMALL_Q'"
check 'a quote written only by a non-owner is refused' \
  "rc 3 '$TMP/small-entry' check $SMALL 'https://github.com/popcre/some-app/issues/8' --row-count 3 --owner-quote '$SMALL_Q'"
check 'GitHub returning a different issue is refused' \
  "rc 3 '$TMP/small-entry' check $SMALL 'https://github.com/popcre/some-app/issues/9' --row-count 3 --owner-quote '$SMALL_Q'"
check 'an unreadable issue is refused' \
  "rc 3 '$TMP/small-entry' check $SMALL 'https://github.com/popcre/some-app/issues/404' --row-count 3 --owner-quote '$SMALL_Q'"
newrepo "$TMP/small-undeclared" popcre/some-app; echo change > "$TMP/small-undeclared/app.txt"
check 'a small entry without a declared task is refused (no unrecorded release)' \
  "! rc 0 '$TMP/small-undeclared' check $SMALL '$SMALL_URL' --row-count 3 --owner-quote '$SMALL_Q'"
newrepo "$TMP/small-corrupt" popcre/some-app
check 'an unrecordable release is refused' \
  "( cd '$TMP/small-corrupt' && '$GATES' start --class code >/dev/null 2>&1 ) && f=\"\$(state_file_for '$TMP/small-corrupt')\" && jq '.overrides = \"broken\"' \"\$f\" > \"\$f.x\" && mv \"\$f.x\" \"\$f\" && rc 3 '$TMP/small-corrupt' check $SMALL '$SMALL_URL' --row-count 3 --owner-quote '$SMALL_Q'"
check 'small-entry options without --small-owner-entry fail' \
  "rc 1 '$TMP/small-entry' check --before database --row-count 3"
check 'small entry and reviewer approval together fail' \
  "rc 1 '$TMP/small-entry' check $SMALL '$SMALL_URL' --reviewer-approval /nonexistent"
check 'small entry never releases other actions' \
  "rc 3 '$TMP/small-entry' check --before production --small-owner-entry '$SMALL_URL' --row-count 3 --owner-quote '$SMALL_Q'"
check 'the small-entry release is recorded in task state' \
  "jq -e '.overrides|map(select(.kind==\"small-owner-entry\"))|length>0' \"\$(state_file_for '$TMP/small-entry')\" >/dev/null"
check 'an owner request quoted only in an owner comment (REST user.login) qualifies' \
  "rc 0 '$TMP/small-entry' check $SMALL 'https://github.com/popcre/some-app/issues/10' --row-count 2 --owner-quote 'add the two Mattel licensor rows'"
check 'a whitespace-padded quote under 12 real characters is refused' \
  "rc 3 '$TMP/small-entry' check $SMALL '$SMALL_URL' --row-count 3 --owner-quote 'add the     '"
newrepo "$TMP/small-infra" popcre/some-app
( cd "$TMP/small-infra" && "$GATES" start --class code >/dev/null 2>&1 )
mkdir -p "$TMP/small-infra/infra"; printf 'x\n' > "$TMP/small-infra/infra/main.tf"
check 'an infrastructure change set never qualifies as a small owner entry' \
  "! rc 0 '$TMP/small-infra' check $SMALL '$SMALL_URL' --row-count 3 --owner-quote '$SMALL_Q'"
newrepo "$TMP/small-structural" popcre/some-app
( cd "$TMP/small-structural" && "$GATES" start --class code >/dev/null 2>&1 )
mkdir -p "$TMP/small-structural/db/migrations"; printf 'select 1;\n' > "$TMP/small-structural/db/migrations/001.sql"
check 'a structural change set escalates and never uses the small-entry path' \
  "! rc 0 '$TMP/small-structural' check $SMALL '$SMALL_URL' --row-count 3 --owner-quote '$SMALL_Q' && ! jq -e '(.overrides // [])|map(select(.kind==\"small-owner-entry\"))|length>0' \"\$(state_file_for '$TMP/small-structural')\" >/dev/null 2>&1"
unset AI_GH_REAL_GH AI_GH_STATE_DIR AI_GH_MIN_SPACING_SECONDS AI_GH_NO_WAIT
for args in 'check --small-owner-entry' 'check --row-count' 'check --owner-quote'; do
  check "missing value for '$args' fails fast instead of looping" \
    "out=\$(timeout 10 bash '$GATES' $args 2>&1); rc=\$?; [ \$rc -eq 1 ] && printf '%s' \"\$out\" | grep -q 'requires a value'"
done

fi

ai_test_part 4; if ai_test_part_active; then
# #1355: `explain --paths-from FILE` reuses an earlier answer only while every
# input is byte-identical; any change to them is a fresh classification.
newrepo "$TMP/xcache" popcre/ai-devops
XC="$TMP/xcache"; XP="$TMP/xcache-paths"; printf 'docs/a.md\n' > "$XP"
xc_class(){ ( cd "$XC" && "$GATES" explain --json --paths-from "$XP" ) | jq -r .effective_class; }
xc_count(){ find "$AI_TASK_GATES_DIR/explain-cache" -maxdepth 1 -type f ! -name '.tmp.*' 2>/dev/null | wc -l | tr -d ' '; }
first="$(cd "$XC" && "$GATES" explain --json --paths-from "$XP")"; before="$(xc_count)"
second="$(cd "$XC" && "$GATES" explain --json --paths-from "$XP")"
uncached="$(cd "$XC" && AI_TASK_GATES_EXPLAIN_CACHE=0 "$GATES" explain --json --paths-from "$XP")"
check 'explain cache returns the uncached answer byte for byte' "[ -n '$first' ] && [ '$first' = '$second' ] && [ '$second' = '$uncached' ] && [ '$before' -ge 1 ] && [ \"\$(xc_count)\" = '$before' ]"
cp "$XP" "$XP.copy"
check 'the same inventory in a fresh temporary file reuses the answer' "[ \"\$(cd '$XC' && '$GATES' explain --json --paths-from '$XP.copy')\" = '$first' ] && [ \"\$(xc_count)\" = '$before' ]"
check 'explain cache never applies to an explain without --paths-from FILE' "[ \"\$(cd '$XC' && '$GATES' explain --json | jq -r .effective_class)\" != '' ] && [ \"\$(xc_count)\" = '$before' ]"
printf 'services/api/Dockerfile\n' > "$XP"
check 'a changed path inventory is classified afresh' "[ \"\$(xc_class)\" = deployment ]"
printf 'docs/a.md\n' > "$XP"
( cd "$XC" && "$GATES" start --class private-evidence >/dev/null 2>&1 )
check 'a newly recorded task class is honoured over a cached answer' "[ \"\$(xc_class)\" = private-evidence ]"
( cd "$XC" && "$GATES" end >/dev/null 2>&1 )
check 'clearing the task class is honoured over a cached answer' "[ \"\$(xc_class)\" != private-evidence ]"
mkdir -p "$XC/.ai-devops"; xc_class >/dev/null
printf '{"schema_version":1,"paths":[{"glob":"docs/**","class":"private-evidence"}]}\n' > "$XC/.ai-devops/task-gates.json"
check 'a changed consumer declaration is classified afresh' "[ \"\$(xc_class)\" = private-evidence ]"
printf 'not json\n' > "$XC/.ai-devops/task-gates.json"
check 'a corrupt consumer declaration still fails closed with a cache present' "! ( cd '$XC' && '$GATES' explain --json --paths-from '$XP' ) >/dev/null 2>&1"
rm -rf "$XC/.ai-devops"
cp "$AI_TASK_GATES_FILE" "$TMP/xcache-policy.json"
( cd "$XC" && AI_TASK_GATES_FILE="$TMP/xcache-policy.json" "$GATES" explain --json --paths-from "$XP" ) >/dev/null
jq '.rules += [{"match":"*/ai-devops","paths":[{"glob":"docs/**","class":"reviewer-safety"}],"gates":{}}]' "$AI_TASK_GATES_FILE" > "$TMP/xcache-policy.json"
check 'a changed central policy at the same path is classified afresh' "[ \"\$(cd '$XC' && AI_TASK_GATES_FILE='$TMP/xcache-policy.json' '$GATES' explain --json --paths-from '$XP' | jq -c .)\" = \"\$(cd '$XC' && AI_TASK_GATES_FILE='$TMP/xcache-policy.json' AI_TASK_GATES_EXPLAIN_CACHE=0 '$GATES' explain --json --paths-from '$XP' | jq -c .)\" ] && [ \"\$(cd '$XC' && AI_TASK_GATES_FILE='$TMP/xcache-policy.json' '$GATES' explain --json --paths-from '$XP' | jq -r .effective_class)\" = reviewer-safety ]"
git -C "$XC" remote set-url origin https://github.com/popcre/some-other-repo.git
check 'a changed repository identity is classified afresh' "[ \"\$(cd '$XC' && '$GATES' explain --json --paths-from '$XP' | jq -r .repository)\" = popcre/some-other-repo ]"
check 'the explain cache directory is private' "[ \"\$(stat -c %a '$AI_TASK_GATES_DIR/explain-cache' 2>/dev/null || echo 700)\" = 700 ]"

# #1355: AI_TASK_GATES_INPUTS_TO names every file an explain answer read, so
# a review can reuse that answer only while each one is unchanged. The answer
# itself is byte-identical with or without the list.
git -C "$XC" remote set-url origin https://github.com/popcre/ai-devops.git
XI="$TMP/xcache-inputs"
plain="$(cd "$XC" && AI_TASK_GATES_EXPLAIN_CACHE=0 "$GATES" explain --json --paths-from "$XP")"
listed="$(cd "$XC" && AI_TASK_GATES_EXPLAIN_CACHE=0 AI_TASK_GATES_INPUTS_TO="$XI" "$GATES" explain --json --paths-from "$XP")"
check 'explain inputs list leaves the answer byte-identical' "[ -n '$plain' ] && [ '$plain' = '$listed' ]"
( cd "$XC" && "$GATES" start --class code >/dev/null 2>&1 )
( cd "$XC" && AI_TASK_GATES_INPUTS_TO="$XI" "$GATES" explain --json --paths-from "$XP" ) >/dev/null
state_file="$(ls "$AI_TASK_GATES_DIR"/*.json | while read -r f; do jq -e --arg t "$(cd "$XC" && pwd -P)" '.' "$f" >/dev/null 2>&1 && grep -qxF "$f" "$XI" && echo "$f"; done | head -1)"
check 'explain inputs list names the task state file start wrote' "[ -n '$state_file' ] && [ -f '$state_file' ]"
check 'explain inputs list names the policy, library, program and declaration' "grep -qxF '$AI_TASK_GATES_FILE' '$XI' && grep -q '/tools/lib/task-gates.sh\$' '$XI' && grep -q '/bin/ai-task-gates\$' '$XI' && grep -q '/.ai-devops/task-gates.json\$' '$XI' && ! grep -qv '^/' '$XI'"
( cd "$XC" && "$GATES" end >/dev/null 2>&1 )
rm -f "$XI"
check 'a failed explain writes no inputs list' "! ( cd '$XC' && AI_TASK_GATES_INPUTS_TO='$XI' '$GATES' explain --json --paths-from /nonexistent ) >/dev/null 2>&1; [ ! -s '$XI' ]"

# jqr keeps jq's exact bytes (trailing blank lines, CRLF) and its exit status.
# #1355: the one-pass rule table and the per-question readers must agree. A
# non-string rule match forces the readers without changing what applies.
TABLE="$(mktemp -d)"; git init -q "$TABLE/r"; mkdir -p "$TABLE/r/.ai-devops" "$TABLE/r/src"
printf '%s' '{"paths":[{"glob":"src/**","class":"shared-db"}],"gates":{"shared-db":{"required":["zz-proof","a-proof"],"forbidden_actions":["deploy"]},"prose":{"required":["r"]}}}' > "$TABLE/r/.ai-devops/task-gates.json"
echo x > "$TABLE/r/src/a.sql"; echo y > "$TABLE/r/README.md"
jq '.rules += [{"match":5}]' "$ROOT/config/task-gates.json" > "$TABLE/fallback.json"
cp "$ROOT/config/task-gates.json" "$TABLE/fast.json"
table_run(){ (cd "$TABLE/r" && for a in review deploy ship; do AI_TASK_GATES_FILE="$TABLE/$1.json" "$GATES" check --before "$a" 2>&1; echo "rc=$?"; done); }
check 'one-pass rule table matches the per-question readers' \
  "[ \"\$(table_run fast)\" = \"\$(table_run fallback)\" ] && table_run fast | grep -q 'a-proof'"
rm -rf "$TABLE"

# Install checks swap POLICY_FILE between revisions in one process; the rule
# table must follow the swap or a revision is classified with another's globs.
SWAP="$(mktemp -d)"
cp "$ROOT/config/task-gates.json" "$SWAP/a.json"
jq '.default.paths = [{"glob":"secret/**","class":"private-evidence"}] + .default.paths' "$ROOT/config/task-gates.json" > "$SWAP/b.json"
mkdir -p "$SWAP/bin"; ln -s "$ROOT/tools" "$SWAP/tools"; sed '$d' "$GATES" > "$SWAP/bin/gates-functions"
swap_probe(){ ( set +eu; source "$SWAP/bin/gates-functions"; CONSUMER_FILE="$SWAP/none.json"
  for f in a b; do POLICY_FILE="$SWAP/$f.json"; load_policy; classify_paths local/x 'secret/k'; printf '%s ' "$OBSERVED_CLASS"; done ) 2>/dev/null; }
check 'rule table follows a POLICY_FILE swap' "swap_probe | grep -Eq '^[a-z-]+ private-evidence \$' && [ \"\$(swap_probe | cut -d' ' -f1)\" != private-evidence ]"
rm -rf "$SWAP"

JQR_FN="$(sed -n '/^jqr(){$/,/^}$/p' "$GATES")"
check 'jqr strips CR, keeps trailing blank lines, and returns jq status' "eval \"\$JQR_FN\"; a=\"\$(printf '[\"a\\\\r\",\"\",\"\"]' | jqr '.[]'; printf x)\"; [ \"\$a\" = \$'a\\n\\n\\nx' ] && ! printf 'nope' | jqr . >/dev/null 2>&1"

WF="$TMP/application-workflow"
check 'closed retry profile adversarial inputs' "python3 '$ROOT/tests/test_application_workflow_target.py'"
newrepo "$WF" popcre/designflow-backend
(cd "$WF" && "$GATES" start --class reviewer-safety >/dev/null)
mkdir -p "$WF/.ai-devops"
python3 - "$ROOT" "$WF" <<'PY'
import importlib.util, json, pathlib, sys
spec = importlib.util.spec_from_file_location('target', sys.argv[1] + '/tools/application_workflow_target.py')
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
pathlib.Path(sys.argv[2] + '/.ai-devops/application-workflow-target.json').write_text(json.dumps(mod.TARGET))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare ordinary sandbox workflow'
WF_HEAD="$(git -C "$WF" rev-parse HEAD)"
WF_APPROVAL="$(appr "$WF" application-workflow "$WF_HEAD")"
WF_ARGS="--before application-workflow --application-workflow-target .ai-devops/application-workflow-target.json"
check 'exact independent workflow admission succeeds' "rc 0 '$WF' check $WF_ARGS --reviewer-approval '$WF_APPROVAL'"
WF_STATE="$(state_file_for "$WF")"
cp "$WF_STATE" "$TMP/wf-state-before"
WF_WRITE_OUT="$(cd "$WF" && PATH="$TMP/app-mv-fail:$PATH" AI_TEST_ATOMIC_TARGET="$WF_STATE" AI_TEST_REAL_MV="$APP_REAL_MV" "$GATES" check $WF_ARGS --reviewer-approval "$WF_APPROVAL" 2>&1)"; WF_WRITE_RC=$?
check 'workflow fails closed without a durable receipt' "[ '$WF_WRITE_RC' -eq 3 ] && printf '%s' \"\$WF_WRITE_OUT\" | grep -q 'receipt could not be persisted' && cmp -s '$WF_STATE' '$TMP/wf-state-before'"
check 'ordinary database action remains sealed' "rc 3 '$WF' check --before database --reviewer-approval '$WF_APPROVAL'"
check 'workflow cannot omit explicit target' "rc 3 '$WF' check --before application-workflow --reviewer-approval '$WF_APPROVAL'"
check 'workflow cannot override base' "rc 3 '$WF' check $WF_ARGS --base HEAD --reviewer-approval '$WF_APPROVAL'"
check 'workflow needs no reviewer approval (#2041)' "rc 0 '$WF' check $WF_ARGS"
check 'workflow ignores a non-independent or untested report (review is advisory)' "rc 0 '$WF' check $WF_ARGS --reviewer-approval \"\$(appr '$WF' application-workflow '$WF_HEAD' '.tests=null')\""
for QA_PROFILE in tracking-photo-removal tracking-reminder-retry item-master-teams-delivery item-master-teams-check rfq-delete-copies rfq-sourcing-offer-upload; do
  case "$QA_PROFILE" in
    tracking-photo-removal|tracking-reminder-retry) QA_REPO=popcre/designflow-tracking ;;
    item-master-teams-delivery|item-master-teams-check) QA_REPO=popcre/designflow-item-master ;;
    rfq-delete-copies|rfq-sourcing-offer-upload) QA_REPO=popcre/designflow-backend ;;
  esac
  QA_DIR="$TMP/qa-$QA_PROFILE"
  QA_EVIDENCE="$TMP/qa-private-$QA_PROFILE.json"
  newrepo "$QA_DIR" "$QA_REPO"
  (cd "$QA_DIR" && "$GATES" start --class reviewer-safety >/dev/null)
  mkdir -p "$QA_DIR/.ai-devops"
python3 - "$ROOT" "$QA_DIR" "$QA_PROFILE" "$QA_EVIDENCE" <<'PY'
import datetime, hashlib, hmac, importlib.util, json, os, pathlib, subprocess, sys
spec = importlib.util.spec_from_file_location('target', sys.argv[1] + '/tools/application_workflow_target.py')
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
name = sys.argv[3]
target = dict(mod.DESIGNFLOW_QA_TARGETS[name])
key = bytes.fromhex('b' * 64)
raw = {}
for digest_name in target['private_binding_keys']:
  raw_name = digest_name.removesuffix('_sha256')
  if raw_name == 'recipient': raw[raw_name] = target['authorized_recipient']
  elif raw_name == 'teams_group': raw[raw_name] = target['authorized_teams_group']
  elif raw_name == 'recipient_set': raw[raw_name] = ['authorized-member-id']
  elif raw_name == 'cleanup_ids': raw[raw_name] = ['fixture-record-id']
  else: raw[raw_name] = 'private-' + name + '-' + raw_name
def digest(value):
  encoded = json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode('utf-8')
  return hmac.new(key, encoded, hashlib.sha256).hexdigest()
target.update({
  'fixture_prefix': 'AI-QA-' + datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%d') + '-' + name + '-abcdef123456-',
  'source_head': subprocess.check_output(['git', '-C', sys.argv[2], 'rev-parse', 'HEAD'], text=True).strip(),
  'expires_at': (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(minutes=30)).strftime('%Y-%m-%dT%H:%M:%SZ'),
  'bindings': {binding: digest(raw[binding.removesuffix('_sha256')]) for binding in target['private_binding_keys']},
})
pathlib.Path(sys.argv[2] + '/.ai-devops/application-workflow-target.json').write_text(json.dumps(target))
evidence = {'schema_version': 1, 'scope': name, 'hmac_key': key.hex(), 'bindings': raw}
evidence_path = pathlib.Path(sys.argv[4])
evidence_path.write_text(json.dumps(evidence))
os.chmod(evidence_path, 0o600)
PY
  git -C "$QA_DIR" add .ai-devops/application-workflow-target.json
  git -C "$QA_DIR" commit -qm 'declare bounded DesignFlow sandbox QA'
  check "bounded QA admission succeeds for $QA_PROFILE" "DESIGNFLOW_QA_PRIVATE_EVIDENCE='$QA_EVIDENCE' rc 0 '$QA_DIR' check --before application-workflow --application-workflow-target .ai-devops/application-workflow-target.json"
  check "bounded QA admission refuses missing private evidence for $QA_PROFILE" "rc 3 '$QA_DIR' check --before application-workflow --application-workflow-target .ai-devops/application-workflow-target.json"
  case "$QA_REPO" in
    popcre/designflow-tracking) WRONG_ORIGIN=popcre/designflow-item-master ;;
    popcre/designflow-item-master) WRONG_ORIGIN=popcre/designflow-tracking ;;
    popcre/designflow-backend) WRONG_ORIGIN=popcre/designflow-tracking ;;
  esac
  git -C "$QA_DIR" remote set-url origin "https://github.com/$WRONG_ORIGIN.git"
  (cd "$QA_DIR" && "$GATES" start --class reviewer-safety >/dev/null)
  check "bounded QA admission refuses a different app identity for $QA_PROFILE" "DESIGNFLOW_QA_PRIVATE_EVIDENCE='$QA_EVIDENCE' rc 3 '$QA_DIR' check $WF_ARGS && DESIGNFLOW_QA_PRIVATE_EVIDENCE='$QA_EVIDENCE' out '$QA_DIR' check $WF_ARGS | grep -Fq 'manifest belongs to a different DesignFlow application'"
  git -C "$QA_DIR" remote set-url origin "https://example.invalid/$QA_REPO.git"
  check "bounded QA admission requires a canonical origin for $QA_PROFILE" "DESIGNFLOW_QA_PRIVATE_EVIDENCE='$QA_EVIDENCE' rc 3 '$QA_DIR' check $WF_ARGS && DESIGNFLOW_QA_PRIVATE_EVIDENCE='$QA_EVIDENCE' out '$QA_DIR' check $WF_ARGS | grep -Fq 'origin is not canonical'"
  git -C "$QA_DIR" remote set-url origin "https://github.com/$QA_REPO.git"
done
for QA_APP in tracking item-master; do
  QA_DIR="$TMP/qa-backend-target-in-$QA_APP"
  newrepo "$QA_DIR" "popcre/designflow-$QA_APP"
  (cd "$QA_DIR" && "$GATES" start --class reviewer-safety >/dev/null)
  mkdir -p "$QA_DIR/.ai-devops"
  cp "$WF/.ai-devops/application-workflow-target.json" "$QA_DIR/.ai-devops/"
  git -C "$QA_DIR" add .ai-devops/application-workflow-target.json
  git -C "$QA_DIR" commit -qm 'declare backend workflow in another application'
  check "backend workflow target is refused in $QA_APP" "rc 3 '$QA_DIR' check $WF_ARGS && out '$QA_DIR' check $WF_ARGS | grep -Fq 'manifest belongs to a different DesignFlow application'"
done
( cd "$TMP/class" && "$GATES" start --class installation ) >/dev/null
check 'unrelated repository cannot use DesignFlow QA admission' "rc 3 '$TMP/class' check --before application-workflow --application-workflow-target .ai-devops/application-workflow-target.json"
cp "$WF/.ai-devops/application-workflow-target.json" "$TMP/wf-original"
python3 - "$ROOT" "$WF" <<'PY'
import datetime, importlib.util, json, pathlib, subprocess, sys
spec = importlib.util.spec_from_file_location('target', sys.argv[1] + '/tools/application_workflow_target.py')
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
target = dict(mod.TARGET, schema_version=2, scope='hts-bounded-synthetic-acceptance',
    issue='https://github.com/popcre/designflow-backend/issues/123',
    routes=mod.ACCEPTANCE_ROUTES, limits=mod.ACCEPTANCE_LIMITS,
    fixture_prefix='AI-QA-20261105-acceptance-',
    source_head=subprocess.check_output(['git', '-C', sys.argv[2], 'rev-parse', 'HEAD'], text=True).strip(),
    expires_at=(datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(hours=1)).strftime('%Y-%m-%dT%H:%M:%SZ'))
pathlib.Path(sys.argv[2] + '/.ai-devops/application-workflow-target.json').write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare bounded synthetic acceptance'
check 'source-pinned synthetic acceptance profile succeeds without new real-record authority' "rc 0 '$WF' check $WF_ARGS"
check 'synthetic acceptance still refuses SQL' "rc 3 '$WF' check --before database"
python3 - "$ROOT" "$WF" <<'PY'
import importlib.util, json, pathlib, sys
spec = importlib.util.spec_from_file_location('target', sys.argv[1] + '/tools/application_workflow_target.py')
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
path = pathlib.Path(sys.argv[2] + '/.ai-devops/application-workflow-target.json')
target = json.loads(path.read_text())
target.update(schema_version=3, scope='hts-bounded-synthetic-legacy-proof',
    routes=mod.LEGACY_PROOF_ROUTES, limits=mod.LEGACY_PROOF_LIMITS,
    legacy_proof=dict(mod.LEGACY_PROOF_BOUNDS, description_prefix=target['fixture_prefix']))
path.write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare single bounded synthetic legacy proof'
check 'single synthetic legacy proof profile succeeds' "rc 0 '$WF' check $WF_ARGS"
check 'single synthetic legacy proof still refuses SQL' "rc 3 '$WF' check --before database"
python3 - "$ROOT" "$WF" <<'PY'
import importlib.util, json, pathlib, sys
spec = importlib.util.spec_from_file_location('target', sys.argv[1] + '/tools/application_workflow_target.py')
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
path = pathlib.Path(sys.argv[2] + '/.ai-devops/application-workflow-target.json')
target = json.loads(path.read_text())
target.update(schema_version=4, scope='hts-bounded-synthetic-legacy-envelope-proof',
    limits=dict(mod.LEGACY_PROOF_LIMITS, maximum_total_provider_turns=11,
                maximum_provider_turns_per_fixture=11, maximum_total_cost_usd=10),
    legacy_proof=dict(mod.LEGACY_ENVELOPE_BOUNDS, description_prefix=target['fixture_prefix']),
    prior_usage=dict(provider_calls=2, actual_cost_usd=0.02, snapshot_sha256='a'*64,
                     source='session-provider-usage-verified'))
path.write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare bounded internal legacy inference envelope'
check 'synthetic legacy envelope counts prior calls plus nine internal calls' "rc 0 '$WF' check $WF_ARGS"
check 'synthetic legacy envelope still refuses SQL' "rc 3 '$WF' check --before database"
python3 - "$WF" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1] + '/.ai-devops/application-workflow-target.json')
target = json.loads(path.read_text())
target['legacy_proof']['maximum_internal_provider_calls'] = 10
path.write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare refused expansion of internal calls'
check 'synthetic legacy envelope refuses a tenth internal call' "rc 3 '$WF' check $WF_ARGS"
python3 - "$ROOT" "$WF" <<'PY'
import datetime, importlib.util, json, pathlib, subprocess, sys
spec = importlib.util.spec_from_file_location('target', sys.argv[1] + '/tools/application_workflow_target.py')
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
target = dict(mod.TARGET, schema_version=5, issue='https://github.com/popcre/designflow-backend/issues/278',
    scope='hts-frozen-r9-diagnostic-evaluation', routes=mod.FROZEN_ROUTES,
    frozen=dict(membership_sha256=mod.FROZEN_HASH, maximum_items=83,
                common_ledger='git-common-dir:hts-r9-frozen-live-eval.json', single_run=True, resume_existing_only=True),
    limits=dict(mod.FROZEN_LIMITS, maximum_session_provider_calls=8237, minimum_start_credit_usd=8.75),
    provider=mod.FROZEN_PROVIDER, executor='scripts/hts-live-holdout-eval.js',
    prior_usage=dict(reported_provider_calls=5, provider_calls_upper_bound=20, accounted_cost_usd=0.25, unobserved_cost_reserve_usd=1, budget_baseline_usd=1.25, snapshot_sha256='a'*64, source='session-provider-exposure-verified'),
    bindings={key: 'b'*64 for key in mod.FROZEN_BINDINGS},
    source_head=subprocess.check_output(['git','-C',sys.argv[2],'rev-parse','HEAD'],text=True).strip(),
    served_source='c'*40, served_revision='popcre-albert-core-sandbox-00001-test',
    expires_at=(datetime.datetime.now(datetime.timezone.utc)+datetime.timedelta(hours=1)).strftime('%Y-%m-%dT%H:%M:%SZ'))
pathlib.Path(sys.argv[2] + '/.ai-devops/application-workflow-target.json').write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare frozen real-cohort diagnostic envelope with synthetic hashes'
check 'frozen evaluation admits distinct declared risk without synthetic relabeling' "rc 0 '$WF' check $WF_ARGS"
check 'frozen evaluation still refuses SQL' "rc 3 '$WF' check --before database"
python3 - "$WF" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1] + '/.ai-devops/application-workflow-target.json')
target = json.loads(path.read_text()); target['limits']['hard_cost_ceiling'] = True
path.write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare refused false hard-cost claim'
check 'frozen evaluation refuses false hard ten-dollar ceiling' "rc 3 '$WF' check $WF_ARGS"
python3 - "$WF" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1] + '/.ai-devops/application-workflow-target.json')
target = json.loads(path.read_text())
target['limits']['hard_cost_ceiling'] = False
target.update(schema_version=6, scope='hts-frozen-r9-operational-continuation')
target['operational_continuation'] = dict(
    purpose='pre-provider-immutable-input-repair', receipt_sha256='1'*64,
    original_ledger_sha256='2'*64, original_admission_sha256='3'*64,
    original_manifest_sha256='4'*64, original_readiness_sha256='5'*64,
    original_runner_sha256='6'*64, original_served_source='d'*40,
    original_served_revision='popcre-albert-core-sandbox-00000-original',
    original_served_digest='sha256:'+'7'*64,
    original_expires_at=target['expires_at'], original_schema_version=5)
path.write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare one synthetic original-v5 repair epoch'
check 'continuation admits only its distinct bounded metadata profile' "rc 0 '$WF' check $WF_ARGS"
check 'continuation still refuses SQL' "rc 3 '$WF' check --before database"
python3 - "$WF" <<'PY'
import datetime, json, pathlib, sys
path = pathlib.Path(sys.argv[1] + '/.ai-devops/application-workflow-target.json')
target = json.loads(path.read_text())
target['expires_at'] = (datetime.datetime.now(datetime.timezone.utc)+datetime.timedelta(hours=2)).strftime('%Y-%m-%dT%H:%M:%SZ')
path.write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare refused continuation expiry renewal'
check 'continuation refuses renewal of original expiry' "rc 3 '$WF' check $WF_ARGS"
python3 - "$WF" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1] + '/.ai-devops/application-workflow-target.json')
target = json.loads(path.read_text())
target['expires_at'] = target['operational_continuation']['original_expires_at']
target['operational_continuation']['original_schema_version'] = 6
path.write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare refused continuation chaining'
check 'continuation refuses a second operational transition' "rc 3 '$WF' check $WF_ARGS"
python3 - "$WF" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1] + '/.ai-devops/application-workflow-target.json')
target = json.loads(path.read_text())
target['operational_continuation'].update(original_schema_version=5, purpose='any-failure')
path.write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare refused arbitrary continuation purpose'
check 'continuation refuses a general failure exception' "rc 3 '$WF' check $WF_ARGS"
python3 - "$WF" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1] + '/.ai-devops/application-workflow-target.json')
target = json.loads(path.read_text())
target.update(schema_version=7, scope='hts-frozen-r9-json-literal-operational-continuation')
target['operational_continuation'].update(
    original_schema_version=6, purpose='pre-snapshot-json-literal-bind-repair')
path.write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare synthetic current-v6 JSON literal repair epoch'
check 'JSON literal continuation admits distinct v6-parent metadata' "rc 0 '$WF' check $WF_ARGS"
check 'JSON literal continuation still refuses SQL' "rc 3 '$WF' check --before database"
python3 - "$WF" <<'PY'
import datetime, json, pathlib, sys
path = pathlib.Path(sys.argv[1] + '/.ai-devops/application-workflow-target.json')
target = json.loads(path.read_text())
target['expires_at'] = (datetime.datetime.now(datetime.timezone.utc)+datetime.timedelta(hours=2)).strftime('%Y-%m-%dT%H:%M:%SZ')
path.write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare refused JSON repair expiry extension'
check 'JSON literal continuation refuses renewed expiry' "rc 3 '$WF' check $WF_ARGS"
python3 - "$WF" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1] + '/.ai-devops/application-workflow-target.json')
target = json.loads(path.read_text())
target['expires_at'] = target['operational_continuation']['original_expires_at']
target['operational_continuation']['original_schema_version'] = 7
path.write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare refused third operational transition'
check 'JSON literal continuation refuses third transition' "rc 3 '$WF' check $WF_ARGS"
python3 - "$WF" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1] + '/.ai-devops/application-workflow-target.json')
target = json.loads(path.read_text())
target['operational_continuation'].update(original_schema_version=6, purpose='pre-provider-immutable-input-repair')
path.write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare refused cross-purpose operational transition'
check 'JSON literal continuation refuses old repair purpose' "rc 3 '$WF' check $WF_ARGS"
python3 - "$WF" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1] + '/.ai-devops/application-workflow-target.json')
target = json.loads(path.read_text())
target.update(schema_version=8, scope='hts-frozen-r9-prepack-identity-operational-continuation')
target['operational_continuation'].update(
    original_schema_version=7, purpose='prepack-item-identity-join-repair')
path.write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare synthetic current-v7 identity join repair epoch'
check 'identity join continuation admits distinct v7-parent metadata' "rc 0 '$WF' check $WF_ARGS"
check 'identity join continuation still refuses SQL' "rc 3 '$WF' check --before database"
python3 - "$WF" <<'PY'
import datetime, json, pathlib, sys
path = pathlib.Path(sys.argv[1] + '/.ai-devops/application-workflow-target.json')
target = json.loads(path.read_text())
target['expires_at'] = (datetime.datetime.now(datetime.timezone.utc)+datetime.timedelta(hours=2)).strftime('%Y-%m-%dT%H:%M:%SZ')
path.write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare refused identity repair expiry extension'
check 'identity join continuation refuses renewed expiry' "rc 3 '$WF' check $WF_ARGS"
python3 - "$WF" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1] + '/.ai-devops/application-workflow-target.json')
target = json.loads(path.read_text())
target['expires_at'] = target['operational_continuation']['original_expires_at']
target['operational_continuation']['original_schema_version'] = 8
path.write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare refused fourth operational transition'
check 'identity join continuation refuses fourth transition' "rc 3 '$WF' check $WF_ARGS"
python3 - "$WF" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1] + '/.ai-devops/application-workflow-target.json')
target = json.loads(path.read_text())
target['operational_continuation'].update(original_schema_version=7, purpose='pre-snapshot-json-literal-bind-repair')
path.write_text(json.dumps(target))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare refused earlier repair purpose for identity epoch'
check 'identity join continuation refuses earlier repair purpose' "rc 3 '$WF' check $WF_ARGS"
# Private routing has no admission before its one actual origin is bound.
python3 - "$ROOT" "$WF" "$TMP/wf-private-expected" <<'PY_PRIVATE'
import importlib.util, json, pathlib, sys
spec = importlib.util.spec_from_file_location('target', sys.argv[1] + '/tools/application_workflow_target.py')
mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
path = pathlib.Path(sys.argv[2] + '/.ai-devops/application-workflow-target.json')
value = json.loads(path.read_text()); origin = mod.PRIVATE_RUNTIME_ORIGIN or 'https://unbound-synthetic.run.app'
value.update(schema_version=10, scope='hts-frozen-r9-private-immutable-runtime-continuation',
    tool_source=value['source_head'], api_origin=origin, service=mod.PRIVATE_RUNTIME_SERVICE,
    served_revision=mod.PRIVATE_RUNTIME_SERVICE+'-00001-synthetic', served_digest='sha256:'+'a'*64,
    auth_routes=[{'method':'POST','path':'/findUserLoginInfo'}], auth_limits={'max_application_refreshes':8})
value['operational_continuation'].update(original_schema_version=8,purpose='private-immutable-runtime-isolation')
value['private_runtime']={'proof_sha256':'a'*64,'semantic_proof_sha256':'b'*64,
    'server_source':value['served_source'],'server_digest':value['served_digest'],
    'project_id':'lithe-breaker-323913','region':'us-east4','service_name':mod.PRIVATE_RUNTIME_SERVICE,
    'origin':origin,'queue_name':'hts-r9-01a1ab99','lane':'r9-01a1ab99',
    'actor_sha256':'c'*64,'process_role':'isolated-hts'}
path.write_text(json.dumps(value));pathlib.Path(sys.argv[3]).write_text('0' if mod.PRIVATE_RUNTIME_ORIGIN else '3')
PY_PRIVATE
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare synthetic closed private runtime shape'
check 'private immutable routing honors exact origin binding availability' "rc $(cat "$TMP/wf-private-expected") '$WF' check $WF_ARGS"
check 'private immutable routing never admits SQL' "rc 3 '$WF' check --before database"
python3 - "$WF" <<'PY_PRIVATE'
import json,pathlib,sys
path=pathlib.Path(sys.argv[1]+'/.ai-devops/application-workflow-target.json'); value=json.loads(path.read_text())
value['operational_continuation']['original_schema_version']=10;path.write_text(json.dumps(value))
PY_PRIVATE
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare refused fifth routing epoch'
check 'private immutable routing refuses fifth epoch' "rc 3 '$WF' check $WF_ARGS"
# Independent development proof is not a frozen continuation or a broad provider route.
python3 - "$ROOT" "$WF" <<'PY_DEV'
import importlib.util,json,pathlib,subprocess,sys
spec=importlib.util.spec_from_file_location('fixture',sys.argv[1]+'/tests/test_application_workflow_target.py')
mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod)
fixture=mod.CommonSenseDevelopmentProof();fixture.setUp()
value=fixture.declaration
head=subprocess.check_output(['git','-C',sys.argv[2],'rev-parse','HEAD'],text=True).strip()
value.update(source_head=head,served_source=head)
pathlib.Path(sys.argv[2]+'/.ai-devops/application-workflow-target.json').write_text(json.dumps(value))
fixture.doCleanups()
PY_DEV
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare synthetic independent common-sense development proof'
check 'common-sense development exact profile admitted' "rc 0 '$WF' check $WF_ARGS"
check 'common-sense development cannot admit SQL' "rc 3 '$WF' check --before database"
cp "$WF/.ai-devops/application-workflow-target.json" "$TMP/wf-dev-original"
for mutation in actor route limit expiry; do
python3 - "$WF" "$TMP/wf-dev-original" "$mutation" <<'PY_DEV'
import datetime,json,pathlib,sys
value=json.loads(pathlib.Path(sys.argv[2]).read_text()); mutation=sys.argv[3]
if mutation=='actor': value['actor_id']=74
elif mutation=='route': value['routes'].append('POST /api/hts-rag/jobs/:id/answer')
elif mutation=='limit': value['limits']['maximum_total_provider_calls']=125
else: value['expires_at']=(datetime.datetime.now(datetime.timezone.utc)+datetime.timedelta(hours=2)).strftime('%Y-%m-%dT%H:%M:%SZ')
pathlib.Path(sys.argv[1]+'/.ai-devops/application-workflow-target.json').write_text(json.dumps(value))
PY_DEV
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm "declare refused development $mutation"
check "common-sense development refuses $mutation expansion" "rc 3 '$WF' check $WF_ARGS"
done
# Separate zero-provider metadata closeout. This never renews an evaluation epoch.
for scenario in inspect evaluation-mark synthetic-roundtrip; do
python3 - "$ROOT" "$WF" "$scenario" <<'PY_METADATA'
import datetime, importlib.util, json, pathlib, subprocess, sys
spec = importlib.util.spec_from_file_location('target', sys.argv[1] + '/tools/application_workflow_target.py')
mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
root, scenario = sys.argv[2:]
head = subprocess.check_output(['git', '-C', root, 'rev-parse', 'HEAD'], text=True).strip()
value = {**mod.TARGET, 'schema_version': 9,
    'issue': 'https://github.com/popcre/designflow-backend/issues/278',
    'scope': 'hts-frozen-r9-diagnostic-metadata-closeout',
    'routes': ['POST /api/hts-rag/jobs/diagnostic-tags'],
    'executor': 'scripts/hts-diagnostic-inquiry-tags.js',
    'authority': 'verified-admin-single-stored-owner-sandbox-only',
    'scenario': scenario, 'snapshot_state': 'not-yet-captured' if scenario == 'inspect' else 'captured',
    'limits': {**mod.DIAGNOSTIC_TAG_COMMON_LIMITS, **mod.DIAGNOSTIC_TAG_SCENARIOS[scenario]},
    'forbidden': mod.TARGET['forbidden'] + ['provider-call', 'new-inquiry', 'answer', 'retry'],
    'source_head': head, 'served_source': head,
    'served_revision': 'popcre-albert-core-sandbox-synthetic', 'served_digest': 'sha256:' + 'a'*64,
    'target_count': 1,
    'expires_at': (datetime.datetime.now(datetime.timezone.utc)+datetime.timedelta(hours=1)).strftime('%Y-%m-%dT%H:%M:%SZ'),
    'bindings': {key: None if key == 'snapshot_sha256' and scenario == 'inspect' else 'b'*64 for key in mod.DIAGNOSTIC_TAG_BINDINGS}}
pathlib.Path(root + '/.ai-devops/application-workflow-target.json').write_text(json.dumps(value))
PY_METADATA
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm "declare synthetic diagnostic metadata $scenario"
check "diagnostic metadata admits closed $scenario" "rc 0 '$WF' check $WF_ARGS"
check "diagnostic metadata $scenario refuses SQL" "rc 3 '$WF' check --before database"
python3 - "$WF" <<'PY_METADATA'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1] + '/.ai-devops/application-workflow-target.json')
value = json.loads(path.read_text()); value['routes'] = ['POST /api/hts-rag/jobs']
path.write_text(json.dumps(value))
PY_METADATA
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare refused paid inquiry route'
check "diagnostic metadata $scenario refuses provider route" "rc 3 '$WF' check $WF_ARGS"
done
cp "$TMP/wf-original" "$WF/.ai-devops/application-workflow-target.json"
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'restore legacy declaration after bounded acceptance'
python3 - "$ROOT" "$WF" <<'PY'
import importlib.util, json, pathlib, sys
spec = importlib.util.spec_from_file_location('target', sys.argv[1] + '/tools/application_workflow_target.py')
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
pathlib.Path(sys.argv[2] + '/.ai-devops/application-workflow-target.json').write_text(json.dumps(mod.RECOVERY_TARGET))
PY
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'declare exact audited sandbox retry'
WF_APPROVAL="$(appr "$WF" application-workflow)"
check 'exact independently reviewed retry admission succeeds' "rc 0 '$WF' check $WF_ARGS --reviewer-approval '$WF_APPROVAL'"
check 'retry profile still refuses SQL' "rc 3 '$WF' check --before database --reviewer-approval '$WF_APPROVAL'"
cp "$TMP/wf-original" "$WF/.ai-devops/application-workflow-target.json"
git -C "$WF" add .ai-devops/application-workflow-target.json
git -C "$WF" commit -qm 'restore original ordinary workflow'
WF_APPROVAL="$(appr "$WF" application-workflow)"
printf ' ' >> "$WF/.ai-devops/application-workflow-target.json"
check 'workflow refuses dirty manifest' "rc 3 '$WF' check $WF_ARGS --reviewer-approval '$WF_APPROVAL'"
cp "$TMP/wf-original" "$WF/.ai-devops/application-workflow-target.json"
jq '.service="production"' "$TMP/wf-original" > "$WF/.ai-devops/application-workflow-target.json"
check 'workflow refuses wrong service' "rc 3 '$WF' check $WF_ARGS --reviewer-approval '$WF_APPROVAL'"
printf '{"schema_version":1,"schema_version":1}\n' > "$WF/.ai-devops/application-workflow-target.json"
check 'workflow refuses duplicate keys' "rc 3 '$WF' check $WF_ARGS --reviewer-approval '$WF_APPROVAL'"
rm "$WF/.ai-devops/application-workflow-target.json"
ln -s "$TMP/wf-original" "$WF/.ai-devops/application-workflow-target.json"
check 'workflow refuses symlink manifest' "rc 3 '$WF' check $WF_ARGS --reviewer-approval '$WF_APPROVAL'"
rm "$WF/.ai-devops/application-workflow-target.json"
cp "$TMP/wf-original" "$WF/.ai-devops/application-workflow-target.json"
git -C "$WF" remote set-url origin https://github.com/popcre/other.git
check 'workflow refuses foreign origin before reaching admission' "rc 4 '$WF' check $WF_ARGS --reviewer-approval '$WF_APPROVAL'"
(cd "$WF" && "$GATES" start --class reviewer-safety >/dev/null)
check 'workflow refuses declared foreign repository at canonical identity check' "out '$WF' check $WF_ARGS --reviewer-approval '$WF_APPROVAL' | grep -q 'requires a canonical DesignFlow application repository'"
git -C "$WF" remote set-url origin https://github.com/popcre/designflow-backend.git
(cd "$WF" && "$GATES" start --class production >/dev/null)
check 'workflow refuses stronger production class' "rc 3 '$WF' check $WF_ARGS --reviewer-approval '$WF_APPROVAL'"
(cd "$WF" && "$GATES" start --class private-evidence >/dev/null)
check 'workflow refuses private evidence class' "rc 3 '$WF' check $WF_ARGS --reviewer-approval '$WF_APPROVAL'"
(cd "$WF" && "$GATES" start --class reviewer-safety >/dev/null)
printf '{"schema_version":1,"gates":{"reviewer-safety":{"forbidden_actions":["application-workflow"]}}}' > "$WF/.ai-devops/task-gates.json"
git -C "$WF" add .ai-devops/task-gates.json
git -C "$WF" commit -qm 'local workflow prohibition'
WF_APPROVAL="$(appr "$WF" application-workflow)"
check 'workflow preserves consumer prohibition' "rc 3 '$WF' check $WF_ARGS --reviewer-approval '$WF_APPROVAL'"

# Public generated route keeps the class/forbidden union; no generic opening.
GEN="$TMP/generated-public"
newrepo "$GEN" popcre/designflow-backend
mkdir -p "$GEN/.ai-devops"
printf '%s\n' '{"schema_version":1,"paths":[{"glob":"plan_*.md","class":"reviewer-safety"}],"gates":{"reviewer-safety":{"required":["reviewed-generated-definition-fixture-only"],"forbidden_actions":[]}}}' > "$GEN/.ai-devops/task-gates.json"
git -C "$GEN" add .ai-devops/task-gates.json
git -C "$GEN" commit -qm 'fixture closed consumer gate'
(cd "$GEN" && "$GATES" start --class reviewer-safety --base HEAD >/dev/null)
printf '%s\n' 'fixed generated-only fixture' > "$GEN/plan_fixture.md"
check 'generated opt-in never opens ordinary reviewer-safety database' "rc 3 '$GEN' check --before database"
check 'generated opt-in never opens deploy, infrastructure, or production' \
  "rc 3 '$GEN' check --before deploy && rc 3 '$GEN' check --before infrastructure && rc 3 '$GEN' check --before production"
check 'generated opt-in cannot acknowledge protected database prohibition' \
  "rc 3 '$GEN' check --before database --acknowledge fixture"
GEN_APPROVAL="$(appr "$GEN" database)"
check 'generated route refuses missing bounded stdin even with source approval' \
  "rc 3 '$GEN' check --before database --reviewer-approval '$GEN_APPROVAL'"
check 'generated selector cannot authorize missing runtime, malformed envelope or uninstalled helper' \
  "printf '%s' '{\"fixture_id\":\"generated-definition-boundary-v1\"}' | rc 3 '$GEN' check --before database --action-manifest-stdin --reviewer-approval '$GEN_APPROVAL'"
check 'generated route cannot borrow original restoration stage' \
  "printf '%s' '{\"fixture_id\":\"generated-definition-boundary-v1\"}' | rc 3 '$GEN' check --before database --action-manifest-stdin --action-stage original-restoration --reviewer-approval '$GEN_APPROVAL'"
jq '.native_profile_release.database["reviewer-safety"]="generic-database"' "$ROOT/config/task-gates.json" > "$TMP/bad-generated-policy.json"
check 'central generated release refuses a broadened reviewer-safety gate name' \
  "AI_TASK_GATES_FILE='$TMP/bad-generated-policy.json' rc 4 '$GEN' check --before database"


printf 'observation week window retired (#2073): a leftover window file changes nothing\n'
OWT="$TMP/ow"; mkdir -p "$OWT/detached"
printf '{"start":"%s","end":"%s","allowed_classes":["code","prose"]}\n' "$(date -u -d '-1 hour' +%FT%TZ)" "$(date -u -d '+6 days' +%FT%TZ)" > "$OWT/window.json"
ow_out(){ ( cd "$1" && shift && AI_OBSERVATION_WEEK_FILE="$OWT/window.json" AI_REVIEW_DETACH_DIR="$OWT/detached" "$GATES" "$@" ) 2>&1; }
ow_rc(){ local want="$1" got; shift; ow_out "$@" >/dev/null; got=$?; [ "$got" -eq "$want" ]; }
newrepo "$TMP/ow-code" popcre/ow-fixture
printf 'x\n' > "$TMP/ow-code/tool.sh"; git -C "$TMP/ow-code" add -A; git -C "$TMP/ow-code" commit -qm code
( cd "$TMP/ow-code" && "$GATES" start --class code >/dev/null 2>&1 )
printf '{"id":"d1","status":"pending","head":"%s"}\n' "$(git -C "$TMP/ow-code" rev-parse HEAD)" > "$OWT/detached/d1.json"
check 'retired_window_code_ship_has_no_observation_output' \
  "ow_rc 0 '$TMP/ow-code' check --before ship && ! ow_out '$TMP/ow-code' check --before ship | grep -qiE 'MERGE-UNREVIEWED|observation week'"
newrepo "$TMP/ow-rs" popcre/ai-devops
mkdir -p "$TMP/ow-rs/bin"; printf '#!/bin/sh\n' > "$TMP/ow-rs/bin/ai-review-lifecycle"; git -C "$TMP/ow-rs" add -A; git -C "$TMP/ow-rs" commit -qm reviewer
( cd "$TMP/ow-rs" && "$GATES" start --class reviewer-safety >/dev/null 2>&1 )
check 'retired_window_never_freezes_reviewer_code' "! ow_out '$TMP/ow-rs' check --before ship | grep -q 'are frozen'"

# A state folder the sandbox cannot write (#3625): ordinary work carries on and is
# told it was not recorded; a class that needs its record still stops. The refusal is
# simulated, because Windows ignores mode bits and root ignores them on Linux.
newrepo "$TMP/sandboxed" popcre/ai-devops
mkdir -p "$TMP/refused-bin" "$TMP/broken-bin"
printf '#!/bin/sh\necho "mktemp: failed to create file: Permission denied" >&2\nexit 1\n' > "$TMP/refused-bin/mktemp"
printf '#!/bin/sh\necho "mktemp: No space left on device" >&2\nexit 1\n' > "$TMP/broken-bin/mktemp"
chmod +x "$TMP/refused-bin/mktemp" "$TMP/broken-bin/mktemp"
start_without_write(){ ( cd "$TMP/sandboxed" && PATH="$TMP/$1:$PATH" "$GATES" start --class "$2" 2>&1 ); }
for class in code prose; do
  got="$(start_without_write refused-bin "$class")"; start_rc=$?
  check "refused state folder lets $class work carry on without claiming a record" \
    '[ "$start_rc" -eq 0 ] && grep -q "NOT RECORDED" <<<"$got" && grep -q "Carry on" <<<"$got" && ! grep -q "recorded for" <<<"$got"'
done
for class in reviewer-safety production installation; do
  got="$(start_without_write refused-bin "$class")"; start_rc=$?
  check "refused state folder still stops $class" \
    '[ "$start_rc" -eq 3 ] && grep -q "NOT RECORDED" <<<"$got" && ! grep -q "Carry on" <<<"$got"'
done
got="$(start_without_write broken-bin code)"; start_rc=$?
check 'a failed write for any other reason is an error, never "recorded"' \
  '[ "$start_rc" -eq 1 ] && grep -q "No space left" <<<"$got" && ! grep -q "recorded for" <<<"$got"'
printf 'x\n' > "$TMP/not-a-folder"
got="$( cd "$TMP/sandboxed" && AI_TASK_GATES_DIR="$TMP/not-a-folder/state" "$GATES" start --class code 2>&1 )"; start_rc=$?
check 'an uncreatable state folder is an error, never "recorded"' \
  '[ "$start_rc" -eq 1 ] && ! grep -q "recorded for" <<<"$got"'
( cd "$TMP/sandboxed" && "$GATES" start --class prose >/dev/null 2>&1 )
got="$(start_without_write refused-bin code)"; start_rc=$?
check 'an earlier record of another class stops a start that cannot replace it' \
  '[ "$start_rc" -eq 3 ] && grep -q "earlier \"prose\" record" <<<"$got"'

# Step 4 (#4192): quieter repeat declarations, usage help, override reset, and recovery notice.
newrepo "$TMP/repeat" popcre/ai-devops
mkdir -p "$TMP/repeat/config" "$TMP/repeat/docs"
printf 'PLATFORM CHECK repeat-fixture\n' > "$TMP/repeat/config/reviewer-platform-brief.txt"
printf '# knowledge map\n' > "$TMP/repeat/docs/knowledge-map.md"
git -C "$TMP/repeat" add -A; git -C "$TMP/repeat" commit -qm 'add brief'
r_base1="$(git -C "$TMP/repeat" rev-parse HEAD~1)"
r_base2="$(git -C "$TMP/repeat" rev-parse HEAD)"

first_out="$( cd "$TMP/repeat" && "$GATES" start --class code --reason "fix bug" --base "$r_base1" 2>&1 )"
check 'first start prints full notice and platform brief' \
  'grep -q "recorded for popcre/ai-devops" <<<"$first_out" && grep -q "PLATFORM CHECK repeat-fixture" <<<"$first_out"'

rep_out="$( cd "$TMP/repeat" && "$GATES" start --class code --reason "fix bug" --base "$r_base1" 2>&1 )"
check 'unchanged start prints one line' \
  '[ "$(printf "%s\n" "$rep_out" | grep -c .)" -eq 1 ] && grep -q "task class \"code\" declared again, unchanged" <<<"$rep_out" && ! grep -q "PLATFORM CHECK" <<<"$rep_out"'

chg_cls="$( cd "$TMP/repeat" && "$GATES" start --class prose --reason "fix bug" --base "$r_base1" 2>&1 )"
check 'changed class prints in full' \
  'grep -q "recorded for popcre/ai-devops" <<<"$chg_cls" && grep -q "PLATFORM CHECK repeat-fixture" <<<"$chg_cls"'

chg_base="$( cd "$TMP/repeat" && "$GATES" start --class prose --reason "fix bug" --base "$r_base2" 2>&1 )"
check 'changed base is not a repeat' \
  'grep -q "recorded for popcre/ai-devops" <<<"$chg_base" && grep -q "PLATFORM CHECK repeat-fixture" <<<"$chg_base"'

rep_state="$(state_file_for "$TMP/repeat")"
jq '.overrides=[{"action":"ship","at":"2026-12-29T00:00:00Z"}]' "$rep_state" > "$rep_state.tmp" && mv "$rep_state.tmp" "$rep_state"
( cd "$TMP/repeat" && "$GATES" start --class prose --reason "fix bug" --base "$r_base2" >/dev/null 2>&1 )
check 'repeat start clears overrides' \
  'jq -e "(.overrides | length) == 0" "$rep_state" >/dev/null'

# Recovery notice stays visible on repeat start (simulated pending notes via fake ai-kb).
mkdir -p "$TMP/kb-root/bin" "$TMP/kb-root/tools/lib" "$TMP/kb-root/config"
cp "$ROOT/bin/ai-task-gates" "$TMP/kb-root/bin/ai-task-gates"
cp "$ROOT/tools/lib/task-gates.sh" "$TMP/kb-root/tools/lib/task-gates.sh"
cp "$ROOT/config/task-gates.json" "$TMP/kb-root/config/task-gates.json"
cat > "$TMP/kb-root/bin/ai-kb" <<'EOF'
#!/usr/bin/env python3
import sys
cmd = sys.argv[1] if len(sys.argv) > 1 else ""
if cmd == "supported":
    sys.exit(0)
if cmd == "brief":
    print("FAKE-KB-BRIEF")
    sys.exit(0)
if cmd == "pending":
    print('{"pending": 2}')
    sys.exit(0)
if cmd == "resume":
    print('{"status":"pending","problems":[],"pending":["n1","n2"]}')
    sys.exit(0)
EOF
chmod +x "$TMP/kb-root/bin/ai-kb" "$TMP/kb-root/bin/ai-task-gates"
( cd "$TMP/repeat" && "$TMP/kb-root/bin/ai-task-gates" start --class code --reason "kb-test" --base "$r_base2" >/dev/null 2>&1 )
rec_out="$( cd "$TMP/repeat" && "$TMP/kb-root/bin/ai-task-gates" start --class code --reason "kb-test" --base "$r_base2" 2>&1 )"
check 'repeat start keeps recovery notice' \
  'grep -q "task class \"code\" declared again, unchanged" <<<"$rec_out" && grep -q "Pending private recovery notes" <<<"$rec_out" && ! grep -q "FAKE-KB-BRIEF" <<<"$rec_out" && ! grep -q "PLATFORM CHECK" <<<"$rec_out"'

sh_out="$( "$GATES" start --help 2>&1 )"; sh_rc=$?
check 'start --help works' '[ "$sh_rc" -eq 0 ] && grep -q "usage: ai-task-gates start --class" <<<"$sh_out"'
ch_out="$( "$GATES" check --help 2>&1 )"; ch_rc=$?
check 'check --help works' '[ "$ch_rc" -eq 0 ] && grep -q "usage: ai-task-gates check --before" <<<"$ch_out"'
su_out="$( "$GATES" start --bogus 2>&1 )"; su_rc=$?
check 'start unknown option prints command form' '[ "$su_rc" -eq 1 ] && grep -q "Usage: ai-task-gates start --class" <<<"$su_out"'
cu_out="$( "$GATES" check 2>&1 )"; cu_rc=$?
check 'check missing --before prints command form' '[ "$cu_rc" -eq 1 ] && grep -q "Usage: ai-task-gates check --before" <<<"$cu_out"'

fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"; [ "$FAIL" -eq 0 ]

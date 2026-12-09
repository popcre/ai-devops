#!/usr/bin/env bash
# Give offline reviewer fixtures an explicit public identity. This is sourced
# only by test suites; the mock refuses any Git checkout outside their temp root.

ai_test_public_sources() {
  local fixture_root="$1" mock_dir
  [ -d "$fixture_root" ] || return 2
  fixture_root="$(cd "$fixture_root" && pwd -P)" || return 2
  mock_dir="$fixture_root/public-identity-bin"
  mkdir -p "$mock_dir" || return 2
  cat > "$mock_dir/ai-task-gates" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
[ "${1:-}" = explain ] || exit 2
# Git Bash spells one directory two ways: pwd -P after cd to C:/Users/.../Temp
# gives /tmp/..., after cd to /c/Users/.../Temp it gives /c/Users/.... Compare
# Windows spellings there so containment is decided on the real directory.
canon() { local p; p="$(cd "$1" && pwd -P)" || return 1
  if command -v cygpath >/dev/null 2>&1; then p="$(cygpath -m "$p")" || return 1; fi
  printf '%s
' "$p"; }
mock_dir="$(canon "$(dirname "$0")")" || exit 2
[ "${mock_dir##*/}" = public-identity-bin ] || exit 2
fixture_root="$(canon "$mock_dir/..")" || exit 2
repo="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 2
repo="$(canon "$repo")" || exit 2
case "$repo/" in
  "$fixture_root/"*)
    # Name this mock's inputs (itself and the declaration; it reads no
    # policy, library or task state), so review-scoped reuse is exercised.
    if [ -n "${AI_TASK_GATES_INPUTS_TO:-}" ]; then
      printf '%s\n' "$mock_dir/ai-task-gates" "$repo/.ai-devops/task-gates.json" > "$AI_TASK_GATES_INPUTS_TO"
    fi
    printf '{"identity_resolved":true,"effective_class":"code","observed_class":"code"}\n'
    ;;
  *) exit 2 ;;
esac
MOCK
  chmod +x "$mock_dir/ai-task-gates" || return 2
  PATH="$mock_dir:$PATH"
  export PATH
}

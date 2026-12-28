#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

check_workflows() {
  python3 - "${1:-$ROOT/.github/workflows}" <<'PY'
import re
import sys
from pathlib import Path

directory = Path(sys.argv[1])
files = sorted([*directory.glob("*.yml"), *directory.glob("*.yaml")])
if not files:
    sys.exit(f"No workflow files in {directory}")

pin = re.compile(
    r"""(?P<quote>['"]?)[\w.-]+/[\w.-]+(?:/[\w./-]+)?@[0-9a-f]{40}(?P=quote)[ \t]+#[ \t]+v?\d+(?:[.][\w.-]+)?(?:[ \t]+.*)?"""
)
failed = False
for file in files:
    for number, line in enumerate(file.read_text(encoding="utf-8").splitlines(), 1):
        use = re.match(r"^\s*(?:-\s+)?uses:\s*(.*)$", line)
        if not use:
            continue
        value = use[1].strip()
        if value.lstrip("\x27\x22").startswith("./") or pin.fullmatch(value):
            continue
        print(f"{file}:{number}: unpinned or missing version comment: {value}", file=sys.stderr)
        failed = True
sys.exit(failed)
PY
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
reject() {
  local name="$1" value="$2" output
  printf '# uses: ignored@main\nsteps:\n  - uses: %s\n' "$value" > "$TMP/fixture.yaml"
  if output="$(check_workflows "$TMP" 2>&1)" ||
     [[ "$output" != *"fixture.yaml:3:"*"$value"* ]]; then
    printf 'FAIL %s: %s\n' "$name" "$output" >&2
    exit 1
  fi
  echo "PASS $name"
}
reject rejects_tag_reference actions/checkout@v4
reject rejects_branch_reference actions/checkout@main
reject rejects_short_sha actions/checkout@11d5960
reject rejects_missing_at actions/checkout
reject rejects_missing_version_comment actions/checkout@11d5960a326750d5838078e36cf38b85af677262
cat > "$TMP/fixture.yaml" <<'YAML'
# uses: ignored@main
steps:
  - uses: actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4
jobs:
  call:
    uses: ./.github/workflows/fast-classifier.yml
YAML
check_workflows "$TMP"
echo 'PASS accepts_pinned_sha_and_local_workflow'
check_workflows

dependabot="$ROOT/.github/dependabot.yml"
grep -Eq '^[[:space:]-]*package-ecosystem: "github-actions"$' "$dependabot"
grep -Eq '^[[:space:]]*interval: "weekly"$' "$dependabot"
grep -Eq '^[[:space:]]*open-pull-requests-limit: 1$' "$dependabot"
awk '
  /^    groups:$/ { groups = 1; next }
  /^    [^ ]/ { groups = 0 }
  groups && /^        patterns:$/ { patterns = 1; next }
  /^        [^ ]/ { patterns = 0 }
  groups && patterns && /^          - "\*"$/ { found = 1 }
  END { exit !found }
' "$dependabot"
echo 'PASS test-workflow-pins'

#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
origin="$TMP/origin.git"
repo="$TMP/work"
resolve="$ROOT/tools/ci/resolve-toolkit-ref.sh"
TAG=refs/tags/ci-stable

git init -q --bare --initial-branch=main "$origin"
git init -q --initial-branch=main "$repo"
git -C "$repo" config user.name "Fixture"
git -C "$repo" config user.email "fixture@example.invalid"
git -C "$repo" remote add origin "$origin"

new_commit() {
  printf '%s\n' "$1" > "$repo/sequence"
  git -C "$repo" add sequence
  git -C "$repo" commit -qm "$1"
  git -C "$repo" rev-parse HEAD
}
A="$(new_commit A)"
B="$(new_commit B)"
C="$(new_commit C)"
git -C "$repo" push -qu origin main
export A B C AKIND=none BKIND=none CKIND=none

cat > "$TMP/fake-gh" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1 $2 $3" == 'api graphql -f' && "${4:-}" == query=* ]]
[[ "${UNREADABLE:-0}" == 0 ]] || exit 1
python3 - "$4" <<'PY'
import json
import os
import re
import sys

def run(event, jobs):
    return {
        "status": "COMPLETED",
        "workflowRun": {"event": event, "workflow": {"name": "verify"}},
        "checkRuns": {"nodes": [{"name": name, "conclusion": result} for name, result in jobs]},
    }

linux = [("linux-offline", "SUCCESS"), ("linux-offline-shard", "SUCCESS")]
windows = [("windows-offline", "SUCCESS"), ("windows-offline-complete", "SUCCESS")]
partial = [("windows-offline", "SUCCESS"), ("windows-offline-section", "SUCCESS")]
failed = [("linux-offline", "FAILURE"), ("linux-offline-shard", "FAILURE")]
kinds = {os.environ[key]: os.environ[key + "KIND"] for key in "ABC"}
repo = {}
for key, sha in re.findall(r'(c\d+):object\(oid:"([a-f0-9]+)"\)', sys.argv[1]):
    kind = kinds.get(sha, "none")
    suites, prs = [], []
    if kind == "full":
        suites = [run("schedule", linux + windows)]
    if kind == "full-failed":
        suites = [run("schedule", failed + windows)]
    if kind == "queue-failed":
        suites = [run("merge_group", failed)]
    if kind in ("queue", "linux-only"):
        suites = [run("merge_group", linux)]
    if kind == "queue":
        pr = {"tree": {"oid": sha}, "checkSuites": {"nodes": [run("pull_request", partial)]}}
        prs = [{"commits": {"nodes": [{"commit": pr}]}}]
    repo[key] = {"oid": sha, "tree": {"oid": sha},
                 "checkSuites": {"nodes": suites}, "associatedPullRequests": {"nodes": prs}}
print(json.dumps({"data": {"repository": repo}}))
PY
MOCK
chmod +x "$TMP/fake-gh"
export CI_STABLE_GH="$TMP/fake-gh"

fail() { printf 'FAIL %s\n%s\n' "$*" "${out:-}" >&2; exit 1; }
update() {
  local want="$1" rc=0
  shift
  out="$(bash "$ROOT/tools/ci/ci-stable-tag.sh" --repo "$repo" "$@" 2>&1)" || rc=$?
  [[ "$rc" == "$want" ]] || fail "expected exit $want, got $rc ($*)"
}
tag_sha() { git -C "$origin" rev-parse --verify -q "$TAG^{commit}"; }
annotation() { git -C "$origin" for-each-ref --format='%(contents)' "$TAG"; }
expect_tag() {
  local actual
  actual="$(tag_sha)" || actual=
  [[ "$actual" == "$1" ]] || fail "expected tag '${1:-missing}', got '${actual:-missing}'"
}
expect_message() { [[ "$out" == *"$1"* ]] || fail "missing output: $1"; }
expect_annotation() { grep -Fxq "$1" <<< "$(annotation)" || fail "missing annotation: $1"; }

AKIND=full-failed BKIND=queue-failed
update 0; expect_tag ''
update 1 --commit "$A"; expect_message 'full test run failed'; expect_tag ''
update 1 --commit "$B"; expect_message 'Linux tests failed'; expect_tag ''
echo 'PASS failed_run_does_not_move (no existing tag)'

AKIND=linux-only BKIND=none
update 0; expect_tag ''
update 1 --commit "$A"; expect_message 'Windows tests on this content not found'; expect_tag ''
echo 'PASS linux_only_does_not_move'

AKIND=full
update 0 --dry-run; expect_message 'Dry run'; expect_tag ''
if git -C "$repo" show-ref --verify --quiet "$TAG"; then fail 'dry run wrote local tag'; fi
update 0 --no-push --commit "$A"; expect_tag ''
[[ "$(git -C "$repo" rev-parse "$TAG^{commit}")" == "$A" ]] || fail 'no-push missed local tag'
update 0 --run-url https://example.invalid/run
expect_tag "$A"
[[ "$(git -C "$origin" cat-file -t "$TAG")" == tag ]] || fail 'expected an annotated tag'
expect_annotation 'from: none'
expect_annotation 'proof: full Linux and Windows run passed'
expect_annotation 'run: https://example.invalid/run'

BKIND=full-failed CKIND=queue-failed
update 0; expect_tag "$A"
update 1 --commit "$B"; expect_tag "$A"
update 1 --commit "$C"; expect_tag "$A"
echo 'PASS failed_run_does_not_move (existing tag)'

UNREADABLE=1 update 2; expect_message 'could not read test results'; expect_tag "$A"
UNREADABLE=1 update 2 --commit "$B"; expect_tag "$A"
echo 'PASS unreadable_results_fail_closed'

saved="$(bash "$resolve" --repo-url "$origin" ci-stable)"
[[ "$saved" == "$A" ]] || fail 'annotated tag did not resolve to its commit'
BKIND=queue CKIND=none
update 0; expect_tag "$B"
expect_annotation "from: $A"
expect_annotation "to: $B"
expect_annotation 'proof: Linux passed in the merge queue, Windows passed on the same content in its pull request'
git clone -q --no-checkout "$origin" "$TMP/second"
git -C "$TMP/second" checkout -q --detach "$saved"
[[ "$(git -C "$TMP/second" rev-parse HEAD)" == "$A" ]] || fail 'second checkout drifted'
[[ "$(bash "$resolve" --repo-url "$origin" ci-stable)" == "$B" ]] || fail 'new tag resolution missed B'
[[ "$(bash "$resolve" --repo-url "$TMP/no-repo" "$A")" == "$A" ]] || fail 'exact SHA used remote lookup'
[[ "$(bash "$resolve" --repo-url "$origin" main)" == "$C" ]] || fail 'branch did not resolve'
git -C "$repo" tag lightweight "$A"
git -C "$repo" push -q origin refs/tags/lightweight
[[ "$(bash "$resolve" --repo-url "$origin" lightweight)" == "$A" ]] || fail 'lightweight tag did not resolve'
if bash "$resolve" --repo-url "$origin" '' || bash "$resolve" || bash "$resolve" --repo-url "$origin" missing; then
  fail 'empty, omitted or missing ref resolved'
fi
echo 'PASS one_commit_per_run'

update 0 --commit "$A"; expect_message 'will not move backwards'; expect_tag "$B"
update 0 --commit "$B"; expect_message 'already at'; expect_tag "$B"
echo 'PASS never_moves_backwards'

update 2 --mode rollback --commit "$A"; expect_tag "$B"
update 2 --mode rollback --commit "$A" --reason '  '; expect_tag "$B"
update 2 --mode rollback --commit "$A" --reason ' -bad'; expect_tag "$B"
update 2 --mode rollback --commit "$B" --reason 'same'; expect_tag "$B"
update 2 --mode rollback --commit "$C" --reason 'forward'; expect_tag "$B"
AKIND=none
update 1 --mode rollback --commit "$A" --reason 'untested'; expect_tag "$B"
AKIND=full
update 0 --mode rollback --commit "$A" --reason '  Fixture rollback  '
expect_tag "$A"
expect_annotation 'action: rollback'
expect_annotation "rollback-from: $B"
expect_annotation 'reason: Fixture rollback'
update 0; expect_message "held by rollback from $B"; expect_tag "$A"
CKIND=full
update 0; expect_tag "$C"
expect_annotation 'action: advance'
echo 'PASS rollback_records_reason_and_holds_until_newer_proof'

python3 - "$ROOT/.github/workflows" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
workflow = (root / "ci-stable-tag.yml").read_text(encoding="utf-8")
actions = re.findall(r"^\s*(?:-\s+)?uses:\s*(.+)$", workflow, re.M)
assert actions and all(re.fullmatch(r"[^@]+@[0-9a-f]{40}\s+#\s+v\S+", action) for action in actions)
timeouts = [int(n) for n in re.findall(r"timeout-minutes:\s*(\d+)", workflow)]
assert timeouts and max(timeouts) <= 30
assert "github.event_name != 'workflow_run' || github.event.workflow_run.head_repository.full_name == github.repository" in workflow
assert not re.search(r"^\s*schedule:", workflow, re.M)
for path in [*root.glob("*.yml"), *root.glob("*.yaml")]:
    if path.name == "ci-stable-tag.yml":
        continue
    text = "\n".join(line for line in path.read_text(encoding="utf-8").splitlines()
                     if not line.lstrip().startswith("#"))
    assert "ci-stable-tag.sh" not in text, path
    assert not re.search(r"(?:git\s+(?:tag|push|update-ref)|gh\s+api)[^\n]*ci-stable", text), path

resolved_ref = '${{ steps.toolkit.outputs.sha }}'
prepared_ref = '${{ needs.prepare.outputs.toolkit_sha }}'
toolkit_input = "${{ inputs.toolkit_ref || 'ci-stable' }}"
shared_workflows = {
    "ai-review.yml": "review",
    "review-fixer.yml": "prepare",
    "docs-reachability.yml": "docs-reachability",
    "edge-dev4-route.yml": "pick",
}
for filename, first_job in shared_workflows.items():
    text = (root / filename).read_text(encoding="utf-8")
    assert re.search(
        r"^  workflow_call:\n    inputs:\n(?:(?:      |        ).*\n)*?"
        r"      toolkit_ref:\n(?:        .*\n)*?        default: ['\"]?ci-stable['\"]?$",
        text, re.M,
    ), filename
    assert len(re.findall(r"^        id: toolkit$", text, re.M)) == 1, filename
    assert text.count("git ls-remote") == 1, filename
    jobs = re.split(r"^  ([\w-]+):[ \t]*\n", text.split("\njobs:\n", 1)[1], flags=re.M)
    jobs = dict(zip(jobs[1::2], jobs[2::2]))
    steps = re.split(r"^      - ", jobs[first_job], flags=re.M)[1:]
    resolver = steps[0]
    assert "id: toolkit" in resolver and f"TOOLKIT_REF: {toolkit_input}" in resolver, filename
    assert 'git ls-remote -- https://github.com/popcre/ai-devops.git "$tag^{}" "$tag" "$branch"' in resolver, filename
    assert "Toolkit commit:" in resolver and '"$GITHUB_OUTPUT"' in resolver, filename

    toolkit_checkouts = {}
    for job, body in jobs.items():
        for step in re.split(r"^      - ", body, flags=re.M)[1:]:
            if not re.search(r"^          repository: popcre/ai-devops$", step, re.M):
                continue
            assert re.search(r"^(?:        uses: |uses: )actions/checkout@", step, re.M), filename
            toolkit_checkouts.setdefault(job, []).extend(
                re.findall(r"^          ref: (.+)$", step, re.M) or [None]
            )
    expected = {first_job: [resolved_ref]}
    if filename == "review-fixer.yml":
        expected["fix"] = [prepared_ref]
        assert "    outputs:\n" in jobs["prepare"] and re.search(
            r"^      toolkit_sha: " + re.escape(resolved_ref) + r"$",
            jobs["prepare"].split("    outputs:\n", 1)[1].split("\n    env:\n", 1)[0], re.M,
        ), filename
        assert re.search(r"^    needs: prepare$", jobs["fix"], re.M), filename
        assert f'echo "Toolkit commit: {prepared_ref} (from prepare)"' in jobs["fix"], filename
    assert toolkit_checkouts == expected, (filename, toolkit_checkouts)

for path, workflow_name in [
    (root.parents[1] / "docs/doc-reachability.md", "docs-reachability.yml"),
    (root / "edge-dev4-route.yml", "edge-dev4-route.yml"),
]:
    text = path.read_text(encoding="utf-8")
    example = f"uses: popcre/ai-devops/.github/workflows/{workflow_name}@"
    assert example + "ci-stable" in text and example + "main" not in text, path
PY
echo 'PASS shared_workflows_resolve_once'
echo 'PASS test-ci-stable-tag'

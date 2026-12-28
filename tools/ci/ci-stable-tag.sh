#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
REPO="$ROOT"
GH_BIN="${CI_STABLE_GH:-${AI_FLEET_GH:-gh}}"
MODE=advance COMMIT= REASON= TAG=ci-stable REMOTE=origin RUN_URL=local
DRY_RUN=0 NO_PUSH=0

fail() { printf 'ci-stable: %s\n' "$*" >&2; exit 2; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode|--commit|--reason|--repo|--tag|--remote|--run-url)
      [[ $# -ge 2 && -n "$2" ]] || fail "missing value for $1"
      case "$1" in
        --mode) MODE="$2" ;;
        --commit) COMMIT="$2" ;;
        --reason) REASON="$2" ;;
        --repo) REPO="$2" ;;
        --tag) TAG="$2" ;;
        --remote) REMOTE="$2" ;;
        --run-url) RUN_URL="$2" ;;
      esac
      shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --no-push) NO_PUSH=1; shift ;;
    *) fail "unknown option: $1" ;;
  esac
done

case "$MODE" in
  advance) ;;
  rollback)
    REASON="${REASON#"${REASON%%[![:space:]]*}"}"
    REASON="${REASON%"${REASON##*[![:space:]]}"}"
    [[ -n "$COMMIT" && -n "$REASON" && "$REASON" != -* &&
       "$REASON" != *$'\n'* && "$REASON" != *$'\r'* ]] ||
      fail 'rollback requires --commit and a non-empty, single-line --reason that does not start with -'
    ;;
  *) fail "unknown mode: $MODE" ;;
esac
[[ "$RUN_URL" != *$'\n'* && "$RUN_URL" != *$'\r'* ]] || fail 'run URL must be one line'
[[ "$TAG" != -* && "$REMOTE" != -* ]] || fail 'tag and remote cannot start with -'
tag_ref="refs/tags/$TAG"
main_ref="refs/remotes/$REMOTE/main"
git check-ref-format "$tag_ref" && git check-ref-format "$main_ref" || fail 'invalid tag or remote name'
git -C "$REPO" rev-parse --verify -q "$main_ref^{commit}" >/dev/null || fail "cannot read $REMOTE/main"

# shellcheck source=tools/lib/tested-commit.sh
. "$ROOT/tools/lib/tested-commit.sh"

current= rollback_from= tag_object=
if [[ "$NO_PUSH" == 1 ]]; then
  tag_object="$(git -C "$REPO" rev-parse --verify -q "$tag_ref")" || tag_object=
else
  remote_tag="$(git -C "$REPO" ls-remote --refs -- "$REMOTE" "$tag_ref")" ||
    fail "cannot read $tag_ref from $REMOTE"
  if [[ -n "$remote_tag" ]]; then
    tag_object="${remote_tag%%$'\t'*}"
    [[ "$tag_object" =~ ^[0-9a-f]{40}$ ]] || fail "invalid object for $tag_ref"
    if ! git -C "$REPO" cat-file -e "$tag_object" 2>/dev/null; then
      git -C "$REPO" fetch --no-tags --no-write-fetch-head "$REMOTE" "$tag_ref" ||
        fail "cannot fetch $tag_ref from $REMOTE"
    fi
  fi
fi
if [[ -n "$tag_object" ]]; then
  current="$(git -C "$REPO" rev-parse --verify -q "$tag_object^{commit}")" ||
    fail "cannot read current commit for $TAG"
  if [[ "$(git -C "$REPO" cat-file -t "$tag_object")" == tag ]]; then
    annotation="$(git -C "$REPO" cat-file tag "$tag_object")" || fail "cannot read annotation for $TAG"
    rollback_from="$(sed -n 's/^rollback-from: \([0-9a-f]\{40\}\)$/\1/p' <<< "$annotation")"
    [[ -z "$rollback_from" || "$rollback_from" =~ ^[0-9a-f]{40}$ ]] ||
      fail "ambiguous rollback record for $TAG"
  fi
fi

is_ancestor() {
  local rc=0
  git -C "$REPO" merge-base --is-ancestor "$1" "$2" || rc=$?
  [[ "$rc" -le 1 ]] || fail "cannot compare commit ancestry: $1 and $2"
  return "$rc"
}

if [[ -n "$COMMIT" ]]; then
  [[ "$COMMIT" =~ ^[0-9a-f]{7,40}$ ]] || fail "invalid commit SHA: $COMMIT"
  TARGET="$(git -C "$REPO" rev-parse --verify -q "$COMMIT^{commit}")" || fail "unknown commit: $COMMIT"
  is_ancestor "$TARGET" "$main_ref" || fail "target $TARGET is outside $REMOTE/main"
  if [[ "$MODE" == rollback ]]; then
    [[ -n "$current" ]] || fail "cannot roll back a missing $TAG tag"
    [[ "$TARGET" != "$current" ]] && is_ancestor "$TARGET" "$current" ||
      fail "rollback target $TARGET must be a strict ancestor of $current"
  fi
  verdict_line="$(test_verdicts <<< "$TARGET")" || fail 'could not read test results from GitHub'
  IFS=$'\t' read -r _ verdict TARGET_WHY <<< "$verdict_line"
  if [[ "$verdict" != pass ]]; then
    printf 'ci-stable: refusing %s to %s: %s\n' "$MODE" "$TARGET" "$TARGET_WHY" >&2
    exit 1
  fi
else
  rc=0
  pick_tested "$main_ref" || rc=$?
  case "$rc" in
    0) ;;
    1) echo "ci-stable: no passing commit among the newest $((PAGE * PAGES)) on $REMOTE/main"; exit 0 ;;
    *) fail 'could not read test results from GitHub' ;;
  esac
fi

if [[ "$MODE" == advance && -n "$current" ]]; then
  if [[ "$TARGET" == "$current" ]]; then
    echo "ci-stable: $TAG is already at $current"
    exit 0
  fi
  if is_ancestor "$TARGET" "$current"; then
    echo "ci-stable: $TAG is already at newer commit $current; will not move backwards to $TARGET"
    exit 0
  fi
  is_ancestor "$current" "$TARGET" || fail "target $TARGET does not descend from $current"
  if [[ -z "$COMMIT" && -n "$rollback_from" ]] &&
     { [[ "$TARGET" == "$rollback_from" ]] || ! is_ancestor "$rollback_from" "$TARGET"; }; then
    echo "ci-stable: $TAG is held by rollback from $rollback_from until a newer passing commit lands"
    exit 0
  fi
fi

message="$(printf '%s: %s to %s\naction: %s\n' "$TAG" "$MODE" "$TARGET" "$MODE")"
if [[ "$MODE" == rollback ]]; then
  message+=$'\n'"rollback-from: $current"
fi
message+=$'\n'"from: ${current:-none}"$'\n'"to: $TARGET"
if [[ "$MODE" == rollback ]]; then
  message+=$'\n'"reason: $REASON"
fi
message+=$'\n'"proof: $TARGET_WHY"$'\n'"run: $RUN_URL"
if [[ "$DRY_RUN" == 1 ]]; then
  printf 'Dry run\n%s\n' "$message"
  exit 0
fi

# Respect a configured tagger, with a GitHub Actions identity for fresh checkouts.
if ! git -C "$REPO" var GIT_COMMITTER_IDENT >/dev/null 2>&1; then
  export GIT_COMMITTER_NAME="${GIT_COMMITTER_NAME:-$(git -C "$REPO" config user.name || echo 'github-actions[bot]')}"
  export GIT_COMMITTER_EMAIL="${GIT_COMMITTER_EMAIL:-$(git -C "$REPO" config user.email || echo '41898282+github-actions[bot]@users.noreply.github.com')}"
fi
local_before="$(git -C "$REPO" rev-parse --verify -q "$tag_ref")" || local_before=
git -C "$REPO" tag -fa "$TAG" "$TARGET" -m "$message"
if [[ "$NO_PUSH" != 1 ]] &&
   ! git -C "$REPO" push --force-with-lease="$tag_ref:$tag_object" "$REMOTE" "$tag_ref:$tag_ref"; then
  written="$(git -C "$REPO" rev-parse --verify "$tag_ref")"
  if [[ -n "$local_before" ]]; then
    git -C "$REPO" update-ref "$tag_ref" "$local_before" "$written"
  else
    git -C "$REPO" update-ref -d "$tag_ref" "$written"
  fi
  fail "could not push $TAG to $REMOTE"
fi
printf '%s\n' "$message"

#!/usr/bin/env bash
set -euo pipefail

fail() { printf 'resolve-toolkit-ref: %s\n' "$*" >&2; exit 2; }

repo_url=https://github.com/popcre/ai-devops.git
if [[ "${1:-}" == --repo-url ]]; then
  [[ $# -ge 2 && -n "$2" ]] || fail 'missing repository URL'
  repo_url="$2"
  shift 2
fi
[[ $# -eq 1 && -n "$1" ]] || fail 'usage: resolve-toolkit-ref.sh [--repo-url URL] <ref>'
ref="$1"
if [[ "$ref" =~ ^[0-9a-f]{40}$ ]]; then
  printf '%s\n' "$ref"
  exit 0
fi

tag="refs/tags/$ref"
branch="refs/heads/$ref"
git check-ref-format "$tag" || fail "invalid ref: $ref"
refs="$(git ls-remote -- "$repo_url" "$tag^{}" "$tag" "$branch")" ||
  fail "could not read remote refs for $ref"
for name in "$tag^{}" "$tag" "$branch"; do
  sha="$(awk -v name="$name" '$2 == name { print $1 }' <<< "$refs")"
  [[ -n "$sha" ]] || continue
  [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || fail "invalid SHA for $name"
  printf '%s\n' "$sha"
  exit 0
done
fail "could not resolve ref: $ref"

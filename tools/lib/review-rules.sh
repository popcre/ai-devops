#!/usr/bin/env bash
# Shared review rules for every reviewer wrapper (templates/review-rules.md):
# one complete pass, Blocking vs Note, verdict follows the Blocking list,
# prior findings checked first. Python callers read the same file.
review_rules_text() {
  local f
  f="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.." && pwd)/templates/review-rules.md"
  # A missing file prints nothing and never fails a `set -e` wrapper.
  if [ -f "$f" ]; then cat "$f"; fi
  return 0
}

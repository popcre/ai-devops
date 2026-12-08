#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PYTHONDONTWRITEBYTECODE=1
py="$(command -v python3 2>/dev/null || command -v python 2>/dev/null || true)"
[ -n "$py" ] && "$py" -c 'import sys; raise SystemExit(sys.version_info.major != 3)' || {
  printf '%s\n' 'Python 3 is required to run the ai-codex-exec tests.' >&2; exit 2; }
"$py" -W error::ResourceWarning "$ROOT/tests/test_ai_codex_exec.py"

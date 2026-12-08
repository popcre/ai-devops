#!/usr/bin/env bash
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCE="$ROOT/bin/setup-secrets.sh"

failures=0
ok() { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1"; failures=$((failures + 1)); }
skip() { printf 'skip - %s\n' "$1"; }

PYTHON=""
for candidate in python3 python; do
  if "$candidate" -c 'import pathlib' >/dev/null 2>&1; then
    PYTHON="$candidate"
    break
  fi
done

if bash -n "$SOURCE"; then
  ok "setup-secrets shell syntax is valid"
else
  bad "setup-secrets shell syntax is valid"
fi

# Test the snippet the installer actually renders, with only synthetic values.
# A login shell is noninteractive and must not fetch credentials for Codex.
if [ -n "$PYTHON" ]; then
  shellrc_tmp="$(mktemp -d)"
  mkdir -p "$shellrc_tmp/bin"
  TOKEN_FILE="$shellrc_tmp/token"
  MCP_ENV="$shellrc_tmp/mcp.env"
  printf 'synthetic-token\n' > "$TOKEN_FILE"
  printf 'SYNTHETIC_KEY=op://test/fake/key\n' > "$MCP_ENV"
  "$PYTHON" - "$SOURCE" <<'PY' > "$shellrc_tmp/render-source.sh"
from pathlib import Path
import sys

source = Path(sys.argv[1]).read_text()
start = source.index("read -r -d '' SHELLRC_BODY <<EOF\n")
end = source.index("\nEOF\n", start) + len("\nEOF")
print(source[start:end])
PY
  # The snippet embeds the install repo root at render time (ai-gh-signature);
  # provide it like the other synthetic values so `set -u` stays honest.
  REPO_ROOT="$ROOT"
  . "$shellrc_tmp/render-source.sh" || true
  printf '%s\n' "$SHELLRC_BODY" > "$shellrc_tmp/shellrc"
  cat > "$shellrc_tmp/bin/op" <<'SH'
#!/usr/bin/env bash
[ -z "${OP_MARKER:-}" ] || printf called > "$OP_MARKER"
while [ "$#" -gt 0 ]; do
  [ "$1" != -- ] || { shift; break; }
  shift
done
SYNTHETIC_KEY=synthetic-value "$@"
SH
  chmod 700 "$shellrc_tmp/bin/op"
  # The snippet runs python3 under the stripped PATH below; hosted Windows keeps
  # Python outside /usr/bin, so expose the interpreter found above as python3.
  printf '#!/usr/bin/env bash\nexec "%s" "$@"\n' "$(command -v "$PYTHON")" > "$shellrc_tmp/bin/python3"
  chmod 700 "$shellrc_tmp/bin/python3"
  if /usr/bin/env -i PATH="$shellrc_tmp/bin:/usr/bin:/bin" HOME="$shellrc_tmp" \
      bash --noprofile --norc -c '. "$1"; [ -z "${OP_SERVICE_ACCOUNT_TOKEN+x}" ] && [ -z "${SYNTHETIC_KEY+x}" ]' _ "$shellrc_tmp/shellrc"; then
    ok "noninteractive shell does not resolve credentials"
  else
    bad "noninteractive shell does not resolve credentials"
  fi
  if /usr/bin/env -i PATH="$shellrc_tmp/bin:/usr/bin:/bin" HOME="$shellrc_tmp" \
      AI_DEVOPS_RESOLVE_SHELL_SECRETS=1 bash --noprofile --norc -c '. "$1"; [ "$OP_SERVICE_ACCOUNT_TOKEN" = synthetic-token ] && [ "$SYNTHETIC_KEY" = synthetic-value ] && [ -z "${AI_DEVOPS_RESOLVE_SHELL_SECRETS+x}" ]' _ "$shellrc_tmp/shellrc"; then
    ok "explicit noninteractive opt-in still resolves credentials"
  else
    bad "explicit noninteractive opt-in still resolves credentials"
  fi
  if /usr/bin/env -i PATH="$shellrc_tmp/bin:/usr/bin:/bin" HOME="$shellrc_tmp" \
      bash --noprofile --norc -ic '. "$1"; [ "$OP_SERVICE_ACCOUNT_TOKEN" = synthetic-token ] && [ "$SYNTHETIC_KEY" = synthetic-value ]' _ "$shellrc_tmp/shellrc" 2>/dev/null; then
    ok "interactive shell still resolves credentials"
  else
    bad "interactive shell still resolves credentials"
  fi
  if /usr/bin/env -i PATH="$shellrc_tmp/bin:/usr/bin:/bin" HOME="$shellrc_tmp" \
      OP_MARKER="$shellrc_tmp/direct-op" bash "$shellrc_tmp/shellrc" >/dev/null 2>&1 &&
      [ ! -e "$shellrc_tmp/direct-op" ]; then
    ok "direct noninteractive execution exits without resolving credentials"
  else
    bad "direct noninteractive execution exits without resolving credentials"
  fi
  rm -rf -- "$shellrc_tmp"
fi

# Bash does not parse Python heredoc bodies. Compile every embedded Python
# block independently so a split string or similar defect cannot pass bash -n.
if [ -n "$PYTHON" ] && "$PYTHON" - "$SOURCE" <<'PY'
import pathlib
import re
import sys

lines = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
blocks = []
i = 0
while i < len(lines):
    match = re.search(r"<<'(?P<marker>PY\d*)'", lines[i])
    if not match:
        i += 1
        continue
    marker = match.group("marker")
    start = i + 1
    i = start
    while i < len(lines) and lines[i] != marker:
        i += 1
    if i == len(lines):
        raise SystemExit(f"unterminated Python heredoc starting at line {start}")
    source = "\n".join(lines[start:i]) + "\n"
    compile(source, f"setup-secrets.sh:{start}", "exec")
    blocks.append(start)
    i += 1

if len(blocks) < 3:
    raise SystemExit(f"expected at least 3 Python heredocs, found {len(blocks)}")
print(f"compiled {len(blocks)} embedded Python blocks")
PY
then
  ok "all embedded Python blocks compile"
else
  bad "all embedded Python blocks compile"
fi

if ! grep -q 'GLM_AGENT_OK' "$SOURCE" &&
   grep -q 'bin/ai-glm" doctor --live' "$SOURCE" &&
   grep -q 'GLM capability check failed' "$SOURCE"; then
  ok "GLM capability probe makes one live call through the shared second-opinion path"
else
  bad "GLM capability probe makes one live call through the shared second-opinion path"
fi


# A symlinked invocation (e.g. /usr/local/bin/setup-secrets.sh) must resolve
# REPO_ROOT to the real checkout, not the symlink's directory.
link_tmp="$(mktemp -d)"
mkdir -p "$link_tmp/repo/bin" "$link_tmp/usr/bin" "$link_tmp/rel"
{
  sed -n '/^_self="\${BASH_SOURCE\[0\]}"$/,/^unset _self _dir$/p' "$SOURCE"
  printf 'printf %%s "$REPO_ROOT"\n'
} > "$link_tmp/repo/bin/probe.sh"
ln -s "$link_tmp/repo/bin/probe.sh" "$link_tmp/usr/bin/probe.sh" 2>/dev/null
ln -s "../usr/bin/probe.sh" "$link_tmp/rel/chained.sh" 2>/dev/null
if [ -L "$link_tmp/usr/bin/probe.sh" ] && [ -L "$link_tmp/rel/chained.sh" ]; then
  want="$(cd "$link_tmp/repo" && pwd -P)"
  direct="$(bash "$link_tmp/usr/bin/probe.sh")"
  chained="$(bash "$link_tmp/rel/chained.sh")"
  if grep -q '^REPO_ROOT=' "$link_tmp/repo/bin/probe.sh" &&
     [ "$direct" = "$want" ] && [ "$chained" = "$want" ]; then
    ok "setup-secrets resolves REPO_ROOT through symlinks"
  else
    bad "setup-secrets resolves REPO_ROOT through symlinks (got '$direct' / '$chained', want '$want')"
  fi
else
  skip "setup-secrets resolves REPO_ROOT through symlinks (this filesystem cannot create real symlinks)"
fi
rm -rf "$link_tmp"

# Railway MCP uses the local CLI only when it is executable and signed in;
# every other case must fall back without crashing the catalog step.
if [ -n "$PYTHON" ]; then
  rw_tmp="$(mktemp -d)"
  if "$PYTHON" - "$SOURCE" "$rw_tmp" <<'PY'
import json, os, shutil, sys
src = open(sys.argv[1]).read()
start = src.index("def _railway_cli_ready():")
end = src.index("\n_railway_exe =", start)
ns = {"os": os, "json": json}
exec(src[start:end], ns)
home = sys.argv[2]
os.environ["HOME"] = home
os.environ["USERPROFILE"] = home  # Windows expanduser reads USERPROFILE, not HOME
for _var in ("HOMEDRIVE", "HOMEPATH"):
    os.environ.pop(_var, None)
shutil.which = lambda name: None
exe = os.path.normpath(os.path.join(home, ".npm-global", "bin", "railway"))
cfg = os.path.join(home, ".railway", "config.json")
os.makedirs(os.path.dirname(exe))
os.makedirs(os.path.dirname(cfg))
def case(mode, config_text):
    for path in (exe, cfg):
        if os.path.exists(path):
            os.remove(path)
    if mode is not None:
        open(exe, "w").close()
        os.chmod(exe, mode)
    if config_text is not None:
        with open(cfg, "w") as fh:
            fh.write(config_text)
    return ns["_railway_cli_ready"]()
def user(value):
    return json.dumps({"user": value})
checks = [
    (case(0o700, user({"token": "t"})) == exe, "signed-in executable CLI is selected"),
    (case(None, user({"token": "t"})) is None, "missing CLI falls back"),
    (os.name == "nt" or case(0o600, user({"token": "t"})) is None, "non-executable CLI falls back"),
    (case(0o700, None) is None, "missing config falls back"),
    (case(0o700, user({})) is None, "unsigned config falls back"),
    (case(0o700, user("a-string")) is None, "string user falls back"),
    (case(0o700, user(["list"])) is None, "list user falls back"),
    (case(0o700, "{not json") is None, "malformed config falls back"),
]
failed = [name for passed, name in checks if not passed]
print("\n".join(failed))
sys.exit(1 if failed else 0)
PY
  then
    ok "railway MCP selects the CLI only when executable and signed in"
  else
    bad "railway MCP selects the CLI only when executable and signed in"
  fi
  rm -rf "$rw_tmp"
else
  skip "railway MCP CLI selection (no python)"
fi

[ "$failures" -eq 0 ]

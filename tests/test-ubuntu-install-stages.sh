#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }

required=(dependencies directories config config-migration tools skills identity permissions memory manifest doctor node-toolchain)
for stage in "${required[@]}"; do
  output="$(AI_INSTALL_TEST_FAIL_STAGE="$stage" bash "$ROOT/install.sh" --test-stage-runner 2>&1)" &&
    fail "required stage $stage returned success"
  grep -Fq "REQUIRED stage failed: $stage" <<<"$output" ||
    fail "required stage $stage was not named"
  grep -Fq 'Install stage summary' <<<"$output" ||
    fail "required stage $stage did not reach the summary"
done

output="$(AI_INSTALL_TEST_FAIL_STAGE=optional-provider bash "$ROOT/install.sh" --test-stage-runner 2>&1)" ||
  fail 'optional stage made install nonzero'
grep -Fq 'Optional stage failed: optional-provider' <<<"$output" ||
  fail 'optional failure was not named'

# Blocker-watch scheduling is optional: a machine with neither schtasks nor
# crontab must still install cleanly, and the stage must exist on the real path.
output="$(AI_INSTALL_TEST_FAIL_STAGE=blocker-watch bash "$ROOT/install.sh" --test-stage-runner 2>&1)" ||
  fail 'blocker-watch scheduling failure made install nonzero'
grep -Fq 'Optional stage failed: blocker-watch' <<<"$output" ||
  fail 'blocker-watch scheduling was not an optional stage'
grep -Fq 'run_user_stage optional "Blocker watch scheduling" "$REPO_ROOT/bin/ai-blocker-watch" schedule' "$ROOT/install.sh" ||
  fail 'Ubuntu install does not schedule the blocker watch'

AI_INSTALL_TEST_NODE_MODE=present bash "$ROOT/install.sh" --test-stage-runner >/dev/null ||
  fail 'present node/npm/npx fixture failed'
if AI_INSTALL_TEST_NODE_MODE=missing bash "$ROOT/install.sh" --test-stage-runner >/dev/null 2>&1; then
  fail 'missing node/npm/npx fixture returned success'
fi

grep -Fq 'source SHA $source_sha' "$ROOT/update.sh" ||
  fail 'update.sh does not report the exact installed source SHA'

grep -Fq '$SUDO "$REPO_ROOT/bin/ai-config-migrate"' "$ROOT/install.sh" ||
  fail 'configuration migration does not use the installer privilege boundary'
grep -Fq -- '--source-sha "$source_sha"' "$ROOT/install.sh" ||
  fail 'privileged configuration tools do not retain the unprivileged source identity'
grep -Fq '$SUDO install -o "$owner" -g "$group" -m 600' "$ROOT/install.sh" ||
  fail 'managed manifest is not published owner-readably through the privilege boundary'
grep -Fq -- '--home "$INVOKING_HOME" --source-sha "$source_sha" --output "$staged"' "$ROOT/install.sh" ||
  fail 'staged manifest does not retain the installing user home and source identity'
grep -Fq 'run_user_stage required "Protected Muse review profile"' "$ROOT/install.sh" ||
  fail 'Ubuntu install does not provision the protected Muse profile as a required stage'
grep -Fq '"$REPO_ROOT/bin/setup-opencode-muse.sh"' "$ROOT/install.sh" ||
  fail 'Ubuntu install does not invoke the repository-owned Muse setup'
grep -Fq 'apt_packages=(git git-lfs curl jq ripgrep unzip python3 python3-pip gh tar rsync)' "$ROOT/install.sh" ||
  fail 'Ubuntu dependency installation does not include GNU tar'
grep -Fq 'require_commands git git-lfs curl jq rg unzip python3 pip3 gh tar rsync' "$ROOT/install.sh" ||
  fail 'Ubuntu dependency verification does not require GNU tar'

grep -Fq 'SKIP\toptional\tMuse Code (Linux): mothballed' "$ROOT/install.sh" ||
  fail 'Ubuntu install does not report that Muse Code is skipped'
if grep -Eq '^[[:space:]]*run_stage[[:space:]].*[[:space:]]install_muse_code_linux([[:space:]]|$)' "$ROOT/install.sh"; then
  fail 'Ubuntu install still runs the Muse Code installation stage'
fi

# Audit #10: reviewer setup and the backup timer on its host are required.
for stage in 'run_stage required "Reviewer provider CLIs" as_dev_user install_provider_clis' \
  'run_stage required "ZCode CLI for GLM" as_dev_user install_zcode_glm' \
  'run_stage required "Codex CLI" as_dev_user install_codex_cli' \
  'run_user_stage required "OpenRouter provider picker (cheapest reliable)"' \
  'run_stage required "OpenRouter reviewer key store" as_dev_user openrouter_reviewer_key_store' \
  'run_stage required "DeepSeek reviewer via OpenRouter (key store)" as_dev_user deepseek_openrouter_ready' \
  'run_user_stage required "DeepSeek Harness (reviewer engine'; do
  grep -Fq "$stage" "$ROOT/install.sh" || fail "reviewer stage is not required: $stage"
done
backup_class() {  # the two classification lines exactly as install.sh has them
  FAKE_HOST="$1"; hostname() { echo "$FAKE_HOST"; }
  eval "$(grep -A1 '^backup_stage_class=optional$' "$ROOT/install.sh")"
  echo "$backup_stage_class"
}
[ "$(GITHUB_BACKUP_HOST=edge-dev4 backup_class edge-dev4)" = required ] ||
  fail 'GitHub backup failure is not required on the backup host'
[ "$(GITHUB_BACKUP_HOST=edge-dev4 backup_class other)" = optional ] ||
  fail 'GitHub backup is required off the backup host'
grep -Fq 'run_user_stage "$backup_stage_class" "GitHub backup"' "$ROOT/install.sh" ||
  fail 'GitHub backup stage does not use the host classification'

# Audit #7/#8: ZCode (GLM) and Codex stage functions, run with stubs.
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
extract() { awk -v f="  $1() {" '$0==f{on=1} on{print} on&&/^  \}$/{exit}' "$ROOT/install.sh"; }
eval "$(extract install_zcode_glm)"; eval "$(extract install_codex_cli)"
declare -F install_zcode_glm >/dev/null && declare -F install_codex_cli >/dev/null ||
  fail 'install.sh no longer defines the ZCode/Codex stage functions'
mkdir -p "$T/repo/bin" "$T/stub"
printf '#!/bin/sh\nexit "${SETUP_RC:-0}"\n' > "$T/repo/bin/setup-zcode-cli.sh"
printf '#!/bin/sh\n[ "$1 $2" = "glm doctor" ] || exit 9\nexit "${DOCTOR_RC:-0}"\n' > "$T/repo/bin/ai-second-opinion"
chmod +x "$T/repo/bin/"*
zc() { ( export REPO_ROOT="$T/repo" HOME="$T/zhome" ZCODE_DATA_BASE_DIR="$T/zstate" "$@"; install_zcode_glm ) >"$T/out" 2>&1; }
zc SETUP_RC=1 && fail 'ZCode stage passed when the ZCode installer failed'
zc DOCTOR_RC=0 || fail 'ZCode stage failed with GLM selected'
zc DOCTOR_RC=3 || fail 'ZCode stage failed only because ZCode is not signed in'
grep -Fq 'zcode-cli login zai' "$T/out" || fail 'ZCode stage did not warn about the missing sign-in'
mkdir -p "$T/zstate/.zcode/v2"; : > "$T/zstate/.zcode/v2/credentials.json"
zc DOCTOR_RC=3 && fail 'ZCode stage passed with a signed-in non-GLM model'
grep -Fq 'setup-zcode-cli.sh" </dev/null || return 1' "$ROOT/install.sh" ||
  fail 'install.sh does not reuse the shared ZCode installer'

if [ -e /usr/bin/codex ] || [ -e /bin/codex ]; then
  echo 'SKIP codex stage cases: a system codex is on the base PATH'
else
  cat > "$T/stub/npm" <<'EOF'
#!/bin/sh
echo "$@" > "$NPM_LOG"; [ "${NPM_RC:-0}" = 0 ] || exit 1
mkdir -p "$HOME/.local/bin"
printf '#!/bin/sh\n[ "$1" = login ] && exit "${LOGIN_RC:-0}"; exit 0\n' > "$HOME/.local/bin/codex"
chmod +x "$HOME/.local/bin/codex"
EOF
  chmod +x "$T/stub/npm"
  cx() { rm -f "$T/npm.log"; ( export PATH="$T/stub:/usr/bin:/bin" NPM_LOG="$T/npm.log" "$@"; install_codex_cli ) >"$T/out" 2>&1; }
  cx HOME="$T/c1" NPM_RC=1 && fail 'Codex stage passed when npm failed'
  cx HOME="$T/c2" || fail 'Codex stage failed to provision an absent Codex'
  grep -Fq -- "--prefix $T/c2/.local" "$T/npm.log" && grep -Fq '@openai/codex@latest' "$T/npm.log" ||
    fail 'Codex was not installed per user from npm'
  cx HOME="$T/c2" LOGIN_RC=1 || fail 'Codex stage failed only because Codex is not signed in'
  [ ! -e "$T/npm.log" ] || fail 'Codex stage reinstalled a present Codex'
  grep -Fq 'codex login' "$T/out" || fail 'Codex stage did not warn about the missing sign-in'
fi

echo 'PASS: required stages fail truthfully, privileged config artifacts publish safely, optional failures warn, and Node tools verify independently'

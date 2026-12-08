#!/usr/bin/env bash
# Contract tests for bin/install-ai-provider-clis.sh.
# Nothing here downloads or installs anything: every test either uses --dry-run,
# a fake already-installed provider on PATH, or an argument-validation path that
# exits before the first network call.
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="$repo/bin/install-ai-provider-clis.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

[[ -x "$script" ]] || { echo "FAIL: installer is not executable"; exit 1; }

# --- help and argument validation -----------------------------------------
bash "$script" --help | grep -q 'Providers: antigravity'

if bash "$script" --dry-run bogus >"$tmp/bogus" 2>&1; then
  echo "FAIL: unknown provider was accepted"; exit 1
fi
grep -q "unknown provider 'bogus'" "$tmp/bogus"

if bash "$script" --nonsense >"$tmp/opt" 2>&1; then
  echo "FAIL: unknown option was accepted"; exit 1
fi
grep -q 'Unknown option' "$tmp/opt"

# Owner ruling 2026-12-08: Qwen, Grok, Kimi and StepFun are retired reviewers.
for retired in grok kimi qwen stepfun gemini; do
  if bash "$script" --dry-run "$retired" >"$tmp/retired" 2>&1; then
    echo "FAIL: retired provider $retired is still installable"; exit 1
  fi
done
! grep -Eqi 'x\.ai/cli|kimi\.com|qwen-code-assets|stepcode' "$script" || { echo "FAIL: a retired provider installer URL remains"; exit 1; }

# --- dry run installs nothing ----------------------------------------------
# Empty HOME and a minimal PATH, so an agy already installed on this machine
# cannot turn a "would install" into a "SKIP".
clean="$tmp/clean-home"; mkdir -p "$clean"
minimal_path="$(dirname "$(command -v curl)"):$(dirname "$(command -v bash)"):$(dirname "$(command -v jq)"):/usr/bin:/bin"
if env PATH="$minimal_path" command -v agy >/dev/null 2>&1; then
  echo "FAIL: test PATH is not clean, it still resolves agy"; exit 1
fi
env HOME="$clean" PATH="$minimal_path" bash "$script" --dry-run >"$tmp/all" 2>&1
grep -q 'would install antigravity' "$tmp/all" || { echo "FAIL: dry run skipped antigravity"; exit 1; }

# --- fake agy binaries -----------------------------------------------------
make_fake_agy() { # make_fake_agy PATH
  mkdir -p "$(dirname "$1")"
  printf '#!/bin/sh\n[ "$1" = --version ] && echo "agy 1.2.3"\nexit 0\n' >"$1"
  chmod +x "$1"
}

# An already-installed provider is skipped; --force overrides that skip.
fake="$tmp/fakebin"; make_fake_agy "$fake/agy"
PATH="$fake:$PATH" bash "$script" --dry-run antigravity >"$tmp/skip" 2>&1
grep -q 'SKIP antigravity already installed' "$tmp/skip"
PATH="$fake:$PATH" bash "$script" --dry-run --force antigravity >"$tmp/force" 2>&1
grep -q 'would install antigravity' "$tmp/force"

# Installed-but-not-on-PATH is repaired, not just reported. A real
# non-symlink file in ~/.local/bin is never clobbered.
linkhome="$tmp/link-home"; make_fake_agy "$linkhome/.agy-vendor/agy"
mkdir -p "$linkhome/.local/bin"
env HOME="$linkhome" PATH="$linkhome/.agy-vendor:$minimal_path" bash "$script" antigravity >"$tmp/link" 2>&1
grep -q 'SKIP antigravity already installed' "$tmp/link"
[[ -x "$linkhome/.local/bin/agy" ]] || { echo "FAIL: did not link agy into ~/.local/bin"; exit 1; }
guard="$tmp/guard-home"; make_fake_agy "$guard/.agy-vendor/agy"; mkdir -p "$guard/.local/bin"
echo 'not-a-symlink' >"$guard/.local/bin/agy"
env HOME="$guard" PATH="$guard/.agy-vendor:$minimal_path" bash "$script" antigravity >"$tmp/guarded" 2>&1
grep -q 'is not a symlink; leaving it untouched' "$tmp/guarded"
grep -q 'not-a-symlink' "$guard/.local/bin/agy"

# A dry run must not create links.
dry="$tmp/dry-home"; make_fake_agy "$dry/.agy-vendor/agy"
env HOME="$dry" PATH="$dry/.agy-vendor:$minimal_path" bash "$script" --dry-run antigravity >/dev/null 2>&1
[[ -e "$dry/.local/bin/agy" ]] && { echo "FAIL: dry run created a link"; exit 1; }

# --- version policy (issues #251 / #686) -----------------------------------
policy="$repo/config/provider-cli-versions.json"
jq -e '.schema_version == 1' "$policy" >/dev/null
jq -e '.providers.antigravity.command == "agy"' "$policy" >/dev/null
for p in grok kimi qwen stepfun gemini; do
  jq -e --arg p "$p" '.providers | has($p) | not' "$policy" >/dev/null || {
    echo "FAIL: retired provider $p is still in the version policy"; exit 1; }
done
! grep -Eqi '"(token|api[_-]?key|password|secret)"' "$policy"

# A pinned policy is enforced: a present build that does not satisfy it fails
# loudly instead of passing as installed.
pv="$repo/bin/ai-provider-version"
fixture="$tmp/policy.json"
printf '%s' '{"schema_version":1,"providers":{"antigravity":{"command":"agy","supported_version":"1.5.0","version_match":"minimum"},"exact":{"command":"x","supported_version":"2.1.0"}}}' >"$fixture"
export AI_PROVIDER_VERSIONS_FILE="$fixture"
[ "$(bash "$pv" match antigravity)" = minimum ] && [ "$(bash "$pv" match exact)" = exact ]
for v in 1.5.0 1.5.41 1.10.0; do bash "$pv" satisfies antigravity "$v" || { echo "FAIL: $v must satisfy the floor"; exit 1; }; done
for v in 1.4.9 0.9.99 2.0.0 1.0 garbage ''; do ! bash "$pv" satisfies antigravity "$v" || { echo "FAIL: '$v' must not satisfy the floor"; exit 1; }; done
bash "$pv" satisfies exact 2.1.0 && ! bash "$pv" satisfies exact 2.1.1
if PATH="$fake:$PATH" bash "$script" --dry-run antigravity >"$tmp/stale" 2>&1; then
  echo "FAIL: a build below the pinned floor was accepted"; exit 1
fi
grep -q "reports 1.2.3; this repository's policy requires 1.5.0" "$tmp/stale"
unset AI_PROVIDER_VERSIONS_FILE

# --- root guard and no silent failure --------------------------------------
grep -q 'refusing to run as root' "$script"
grep -q 'allow-root' "$script"
grep -q 'installer finished but neither' "$script"
grep -q 'downloaded installer was empty' "$script"

# --- the doctor's complaint has a documented cure --------------------------
grep -q 'install-ai-provider-clis' "$repo/bin/ai-machine-tools-doctor"

# --- both platforms' version readers agree on the same banners -------------
while IFS="$(printf '\t')" read -r banner expected; do
  case "$banner" in ''|'#'*) continue ;; esac
  got="$(bash "$pv" parse "$banner")"
  if [ "$got" != "$expected" ]; then
    echo "FAIL: version reader parsed '$banner' as '${got:-<none>}', expected '${expected:-<none>}'" >&2
    exit 1
  fi
done < "$repo/tests/fixtures/version-banners.tsv"
# An unreadable banner must not abort the caller.
bash "$pv" parse 'tool (no version here)' >/dev/null

# --- every shipped bin/ script keeps its executable bit -------------------
# Git Bash reports every file as executable, so a mode-644 script passes on
# Windows and fails on Linux CI only. Assert the mode recorded in git.
nonexec=""
while read -r mode _ _ path; do
  [ "$mode" = 100755 ] && continue
  [ -f "$repo/$path" ] || continue
  head -1 "$repo/$path" | grep -q '^#!' && nonexec="$nonexec $path"
done < <(git -C "$repo" ls-files -s bin/)
if [ -n "$nonexec" ]; then
  echo "FAIL: these bin/ entries are not executable in git:" >&2
  printf '  %s\n' $nonexec >&2
  exit 1
fi

echo 'PASS: provider CLI installer contract'

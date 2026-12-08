#!/usr/bin/env bash
# install-ai-provider-clis.sh — install the third-party AI provider CLI that
# this repo's reviewer wrappers call and that no other installer covers on
# Linux/macOS: the Google Antigravity CLI (`agy`) behind ai-antigravity.
#
# WHY THIS EXISTS
#   `install.sh` installs this repo's OWN wrappers, never the vendor CLIs they
#   call. On Windows bin/install-windows-ai-provider-clis.ps1 covers that gap;
#   this script is the Unix half. Codex, ZCode/GLM, OpenCode (Muse) and the
#   DeepSeek harness have their own setup scripts. Qwen, Grok, Kimi and StepFun
#   were retired as reviewers (owner ruling 2026-12-08) and are no longer
#   installed here.
#
# DESIGN NOTES
#   - Per-user by design. The vendor installer writes into $HOME. Running this
#     under sudo would install for root and leave the real session user (`ai` on
#     hetz) still broken, so the script refuses to run as root unless the caller
#     genuinely means it (--allow-root).
#   - Authentication stays interactive and manual. This script installs
#     binaries; it never touches a login.
#   - Idempotent: an already-installed provider is skipped unless --force.
#   - Version-checked where config/provider-cli-versions.json sets a policy: a
#     present build that does not satisfy a pinned policy is an error, never a
#     silent pass (issue #251).
#   - Fails loudly. A provider that installs but does not produce a working
#     command is an error, never a warning.
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: install-ai-provider-clis.sh [options] [provider ...]

Installs the third-party AI provider CLIs used by this repo's wrappers.
With no provider named, installs all of them.

Providers: antigravity

Options:
  --force        Reinstall even if the command already works.
  --dry-run      Show what would happen; download and install nothing.
  --allow-root   Permit running as root (installs into /root; rarely correct).
  -h, --help     Show this help.

After install, each provider needs ONE authentication setup, which this script
deliberately does not automate:
  agy             # Antigravity: choose Google OAuth and sign in
USAGE
}

# name|command|installer URL|post-install binary to look for under $HOME
PROVIDERS=(
  "antigravity|agy|https://antigravity.google/cli/install.sh|.local/bin/agy"
)

FORCE=0
DRY_RUN=0
ALLOW_ROOT=0
WANTED=()

while (($#)); do
  case "$1" in
    --force) FORCE=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --allow-root) ALLOW_ROOT=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    *) WANTED+=("$1"); shift ;;
  esac
done

die() { echo "ERROR $*" >&2; exit 1; }

command -v curl >/dev/null 2>&1 || die "curl is required but not installed."
command -v bash >/dev/null 2>&1 || die "bash is required but not installed."
# jq reads config/provider-cli-versions.json, the exact-version policy this
# installer enforces. Without it there is no policy to enforce, so we stop
# rather than fall back to "any build that runs" (issue #251).
command -v jq >/dev/null 2>&1 || die "jq is required to read the provider version policy."

if [ "$(id -u)" -eq 0 ] && ((ALLOW_ROOT == 0)); then
  die "refusing to run as root: vendor installers write into \$HOME, so this would install for root and leave your normal user still broken. Re-run as the user that runs AI sessions (on hetz that is 'ai'), or pass --allow-root if you really mean root."
fi

# Validate requested provider names before doing any work.
known_names() { for entry in "${PROVIDERS[@]}"; do echo "${entry%%|*}"; done; }
if ((${#WANTED[@]})); then
  for want in "${WANTED[@]}"; do
    known_names | grep -qx "$want" || die "unknown provider '$want'. Known: $(known_names | tr '\n' ' ')"
  done
fi

wants() {
  ((${#WANTED[@]} == 0)) && return 0
  printf '%s\n' "${WANTED[@]}" | grep -qx "$1"
}

resolve() {
  # A provider counts as installed if it is on PATH or at its known home path.
  local cmd="$1" home_rel="$2" c
  if command -v "$cmd" >/dev/null 2>&1; then echo "$(command -v "$cmd")"; return 0; fi
  if [ -x "$HOME/$home_rel" ]; then echo "$HOME/$home_rel"; return 0; fi
  return 1
}

# A vendor installer drops its binary in its own directory and edits a shell rc
# file to add that directory to PATH. That is unreliable (on hetz an installed,
# working CLI stayed off PATH, 2026-08-20), so link every provider into
# ~/.local/bin, which the default Ubuntu profile already puts on PATH.
LOCAL_BIN="$HOME/.local/bin"
link_into_local_bin() {
  local cmd="$1" real="$2" dst="$LOCAL_BIN/$1"
  [ "$real" = "$dst" ] && return 0
  mkdir -p "$LOCAL_BIN"
  if [ -e "$dst" ] && [ ! -L "$dst" ]; then
    echo "WARN $cmd: $dst exists and is not a symlink; leaving it untouched" >&2
    return 0
  fi
  ln -sfn "$real" "$dst"
  echo "     linked $dst -> $real"
}

# ---------------------------------------------------------------------------
# Version policy. One source of truth: config/provider-cli-versions.json.
# ---------------------------------------------------------------------------
SELF_REAL="$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || echo "${BASH_SOURCE[0]}")"
VERSION_TOOL="$(dirname "$SELF_REAL")/ai-provider-version"
# -f, not -x: a checkout that lost the executable bit is a packaging problem,
# not a reason to refuse the install. It is run through bash below.
[ -f "$VERSION_TOOL" ] || VERSION_TOOL="$(command -v ai-provider-version 2>/dev/null || true)"

required_version() { # required_version PROVIDER  -> required version, or empty when unpinned
  [ -n "$VERSION_TOOL" ] && [ -f "$VERSION_TOOL" ] || die "ai-provider-version is missing; refusing to install a provider without its version policy."
  bash "$VERSION_TOOL" required "$1"
}

reported_version() { # reported_version BINARY -> bare x.y.z, empty when unreadable
  local out; out="$("$1" --version 2>/dev/null | head -1 || true)"
  [ -n "$out" ] || return 0
  bash "$VERSION_TOOL" parse "$out"
}

policy_ok() { # policy_ok NAME BINARY -> 0 when unpinned or satisfied; reports otherwise
  local name="$1" bin_path="$2" want have
  want="$(required_version "$name")"
  [ -n "$want" ] || return 0
  have="$(reported_version "$bin_path")"
  bash "$VERSION_TOOL" satisfies "$name" "${have:-none}" && return 0
  echo "ERROR $name: $bin_path reports ${have:-unknown}; this repository's policy requires $want ($(bash "$VERSION_TOOL" match "$name"))" >&2
  return 1
}

failed=0
installed_any=0
needs_path=()

for entry in "${PROVIDERS[@]}"; do
  IFS='|' read -r name cmd url home_rel <<<"$entry"
  wants "$name" || continue
  required_version "$name" >/dev/null

  if existing="$(resolve "$cmd" "$home_rel")" && ((FORCE == 0)); then
    policy_ok "$name" "$existing" || { failed=1; continue; }
    echo "SKIP $name already installed ($existing)"
    # Still repair reachability: "installed but not on PATH" is the exact state
    # that makes the doctor report the provider unavailable.
    ((DRY_RUN)) || link_into_local_bin "$cmd" "$existing"
    continue
  fi

  if ((DRY_RUN)); then
    echo "DRY-RUN would install $name from $url"
    continue
  fi

  echo "==> installing $name from its official installer ($url)"
  tmp="$(mktemp)"
  # shellcheck disable=SC2064
  trap "rm -f '$tmp'" EXIT
  if ! curl -fsSL "$url" -o "$tmp"; then
    echo "ERROR $name: could not download its installer from $url" >&2
    failed=1; rm -f "$tmp"; trap - EXIT; continue
  fi
  if [ ! -s "$tmp" ]; then
    echo "ERROR $name: downloaded installer was empty; refusing to run it" >&2
    failed=1; rm -f "$tmp"; trap - EXIT; continue
  fi
  if ! bash "$tmp"; then
    echo "ERROR $name: its installer exited non-zero" >&2
    failed=1; rm -f "$tmp"; trap - EXIT; continue
  fi
  rm -f "$tmp"; trap - EXIT

  # Prove it. A vendor installer that "succeeds" without producing a runnable
  # command is exactly the silent failure this repo forbids.
  if resolved="$(resolve "$cmd" "$home_rel")"; then
    policy_ok "$name" "$resolved" || { failed=1; continue; }
    echo "OK   $name installed ($resolved)"
    installed_any=1
    link_into_local_bin "$cmd" "$resolved"
    command -v "$cmd" >/dev/null 2>&1 || needs_path+=("$LOCAL_BIN")
  else
    echo "ERROR $name: installer finished but neither '$cmd' on PATH nor \$HOME/$home_rel exists" >&2
    failed=1
  fi
done

if ((${#needs_path[@]})); then
  echo
  echo "NOTE these installed but are not on your PATH in this shell:"
  printf '  %s\n' "${needs_path[@]}"
  echo "Open a new login shell, or add them to PATH in ~/.bashrc."
fi

if ((installed_any)) && ((DRY_RUN == 0)); then
  echo
  echo "NEXT sign in once per provider (interactive, deliberately not automated):"
  echo "  agy             # Antigravity: choose Google OAuth, then run: ai-antigravity doctor"
fi

((failed == 0)) || die "one or more providers failed to install."
echo "OK provider CLIs are current."

#!/usr/bin/env bash
# One Ubuntu host's half of bin/ai-fleet-sync. Copied to the host and started
# detached, so a dropped SSH connection never kills an install half-way.
#
# usage: linux-host.sh --target SHA --repo INSTALLED_CHECKOUT --state DIR [--keep-days N] [--transcript-writer]
#
# Writes DIR/<sha8>.log (everything) and, last, DIR/<sha8>.result (key=value
# lines; status=ok|fail). The orchestrator waits for the result file.
set -uo pipefail
T="" R="" S="" KEEP=7 WRITER_HOST=0
while [ $# -gt 0 ]; do
  case "$1" in
    --target) T="$2"; shift 2 ;;
    --repo) R="$2"; shift 2 ;;
    --state) S="$2"; shift 2 ;;
    --transcript-writer) WRITER_HOST=1; shift ;;
    --keep-days) KEEP="$2"; shift 2 ;;
    *) echo "linux-host.sh: unknown argument $1" >&2; exit 2 ;;
  esac
done
[[ "$T" =~ ^[0-9a-f]{40}$ ]] && [ -n "$R" ] && [ -n "$S" ] || { echo "usage: linux-host.sh --target SHA --repo PATH --state DIR" >&2; exit 2; }
T8="${T:0:8}"
mkdir -p "$S"
echo "$PPID" > "$S/timeout.pid"
[ ! -e "$S/cancel" ] || exit 1
LOG="$S/$T8.log" RES="$S/$T8.result"
TMP="$RES.tmp"
rm -f "$RES"; : > "$TMP"
exec >>"$LOG" 2>&1
echo "== $(date -u +%FT%TZ) fleet sync to $T in $R"

note() { printf '%s=%s\n' "$1" "$2" >> "$TMP"; }
finish() { note status "$1"; [ -n "${2:-}" ] && note reason "$2"; mv -f "$TMP" "$RES"; exit 0; }

export PATH="$HOME/.local/bin:$PATH"
uid="$(id -u)"
if [ -d "/run/user/$uid" ]; then
  # systemd user-unit stages need the user bus (docs/deployment.md, retry notes).
  export XDG_RUNTIME_DIR="/run/user/$uid" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus"
fi

# Remove stale candidate folders next to the installed checkout: older than
# KEEP days and not a registered worktree. A standalone clone with local-only
# commits or uncommitted files is kept, never deleted.
cleanup_stale() {
  local parent d p real reg removed=0 kept=0 changes commits linked
  parent="$(dirname "$R")"
  git -C "$R" worktree prune 2>/dev/null || return
  reg="$(git -C "$R" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p' |
    while IFS= read -r p; do (cd "$p" 2>/dev/null && pwd -P) || exit 1; done)" || return
  for d in "$parent"/ai-devops-cand* "$parent"/ai-devops-rcand* "$parent"/ai-devops-rev-* "$parent"/ai-devops-fleet-*; do
    [ -d "$d" ] || continue
    [ ! -L "$d" ] || continue
    real="$(cd "$d" && pwd -P)" || continue
    [ "$real" = "$(cd "$R" && pwd -P)" ] && continue
    # -ef, not text: one folder can have two names (Git Bash: /tmp and /c/.../Temp).
    while IFS= read -r p; do [ "$real" -ef "$p" ] && continue 2; done <<< "$reg"
    [ -n "$(find "$d" -maxdepth 0 -mtime +"$((KEEP - 1))" 2>/dev/null)" ] || continue
    if [ -d "$d/.git" ] && [ ! -L "$d/.git" ]; then
      if ! changes="$(git -C "$d" --git-dir=.git status --porcelain --ignored --untracked-files=all --ignore-submodules=none)" ||
         [ -n "$changes" ] ||
         ! commits="$(git -C "$d" --git-dir=.git rev-list -1 HEAD --all --not --remotes)" ||
         [ -n "$commits" ]; then
        kept=$((kept + 1)); continue
      fi
      # Linked worktrees need this clone's Git data. Only trust a successful listing.
      if [ -e "$d/.git/worktrees" ] &&
         { ! linked="$(ls -A "$d/.git/worktrees")" || [ -n "$linked" ]; }; then
        kept=$((kept + 1)); continue
      fi
    elif ! rmdir -- "$d" 2>/dev/null; then
      # Only empty folders are safe when there is no inspectable clone.
      kept=$((kept + 1)); continue
    else
      removed=$((removed + 1)); continue
    fi
    if rm -rf -- "$d"; then removed=$((removed + 1)); echo "removed stale candidate $d"; else kept=$((kept + 1)); fi
  done
  note cleanup_removed "$removed"; note cleanup_kept "$kept"
}

git -C "$R" fetch -q origin || finish fail "git fetch failed in $R"
git -C "$R" merge-base --is-ancestor "$T" origin/main 2>/dev/null || finish fail "target $T8 is not in origin/main"
cleanup_stale

cur="$(git -C "$R" rev-parse HEAD)"
manifest_sha() { awk -F '\t' '$1=="meta" && $2=="source_sha" {print $3}' "${AI_FLEET_MANIFEST:-/etc/ai-devops/install-manifest.tsv}" 2>/dev/null; }
rc=0
if [ "$cur" = "$T" ]; then
  m="$(manifest_sha)" || m=""
  [ -n "$m" ] || finish fail "install manifest missing or unreadable at $T8"
  if [ "$m" != "$T" ]; then
    finish fail "checkout is at $T8 but the install manifest names ${m:0:8}; retry install.sh (docs/deployment.md, Retry a half-done install)"
  fi
  note install already-at-target
else
  C="$(dirname "$R")/ai-devops-fleet-$T8-$$"
  git -C "$R" worktree add -q --detach "$C" "$T" || finish fail "could not add candidate worktree $C"
  ( cd "$C" && ./update.sh --installed-checkout "$R" --expected-head "$T" ); rc=$?
  note install_rc "$rc"
  git -C "$R" worktree remove --force "$C" 2>/dev/null || { rm -rf -- "$C"; git -C "$R" worktree prune; }
  note install ran
fi

installed="$(git -C "$R" rev-parse HEAD)"
note installed "$installed"
m="$(manifest_sha)" || m=""
note manifest "$m"

# Can this machine still work? Prints the first installed command that cannot.
# ai-gh gets a private state folder: the check must not wait in the shared
# GitHub line, and a version query makes no GitHub call.
health() {
  local root
  root="$(timeout 60 ai-devops root)" && [ "$root" -ef "$R" ] || { echo "ai-devops root"; return 1; }
  AI_GH_STATE_DIR="$S/gh-check" AI_GH_QUOTA_PROBE_SECONDS=off timeout 60 ai-gh --version >&2 || { echo "ai-gh"; return 1; }
  timeout 60 ai-codex --help >&2 || { echo "ai-codex --help"; return 1; }
}
if unhealthy="$(health)"; then note health ok; else note health fail; fi

# The transcript-store writer runs from its own copy of the toolkit (#4048).
# The fleet selects the single writer even when its copy needs rebuilding.
writer=""
if [ "$installed" = "$T" ] && (( WRITER_HOST )); then
  if timeout 300 "$R/bin/ai-install-transcript-store" && timeout 60 "$R/bin/ai-install-transcript-store" --check; then writer=ok; else writer=fail; fi
  note writer "$writer"
fi

if timeout --foreground 600 "$R/bin/ai-second-opinion" deepseek doctor --route deepseek-openrouter --live; then
  note doctor ok
else
  note doctor fail
fi
if timeout --foreground 900 "$R/bin/ai-memory-sync" sync-if-stale; then note memsync ok; else note memsync fail; fi

if [ "$rc" -ne 0 ]; then
  finish fail "update.sh exited $rc: $(grep -E 'STOP|FAIL|ERROR|error' "$LOG" | tail -n1 | cut -c1-200)"
fi
[ "$installed" = "$T" ] || finish fail "installed checkout is at ${installed:0:8}, not $T8"
[ "$m" = "$T" ] || finish fail "install manifest missing or does not match $T8"
[ -z "$unhealthy" ] || finish fail "health check failed: $unhealthy"
[ "$writer" != fail ] || finish fail "transcript-store writer was not refreshed: $(grep -E '^ERROR' "$LOG" | tail -n1 | cut -c1-200)"
finish ok

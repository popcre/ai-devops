#!/usr/bin/env bash
# Host: edge-dev4 (Windows; the former edge-dev3), this runs in its WSL Ubuntu.
# docs/deployment.md#host-history
# Runs every minute in WSL on edge-dev4 (systemd user timer edge-dev4-heartbeat.timer).
# Publishes ONE shared note for every repository in config/edge-dev4-runners.tsv
# (#2346): a parentless commit holding edge-dev4.tsv, force-pushed to
# refs/runner-status/edge-dev4 of popcre/ai-devops. Each line is
# "owner/repo<TAB><online|offline>,<idle|busy>,<unix-seconds>", read by
# tools/ci/edge-dev4-route.sh. One git push replaces the old 28 repository
# variable writes, so the heartbeat makes no GitHub API call and never waits
# on the ai-gh throttle that the host's CI jobs share.
#
# State is read locally. For ci-test, inspect runner processes without
# opening its home or connecting to its user manager.
# It publishes on any state change, else every REFRESH
# seconds. The whole host reports busy once MAX_WORKERS routed jobs run at once, so
# routed work spills to GitHub-hosted. A failed push backs off
# min(60*2^(failures-1), 900) seconds. If the host dies the note goes stale and
# all jobs route to GitHub-hosted. systemd never starts a oneshot service while
# its previous run is active, so runs cannot overlap. The push authenticates
# with the host's own gh login through git's credential helper (a local read,
# not an API call); no secret leaves the host.
set -uo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.." && pwd)"
LIST="${EDGE_DEV4_RUNNERS:-$ROOT/config/edge-dev4-runners.tsv}"
STATE_DIR="${EDGE_DEV4_STATE_DIR:-$HOME/.cache/edge-dev4-heartbeat}"
REFRESH="${EDGE_DEV4_REFRESH:-120}"
MAX_WORKERS="${EDGE_DEV4_MAX_WORKERS:-3}"
REMOTE="${EDGE_DEV4_STATUS_REMOTE:-https://github.com/popcre/ai-devops.git}"
REF="${EDGE_DEV4_STATUS_REF:-refs/runner-status/edge-dev4}"
GIT="${EDGE_DEV4_GIT:-git}"
export GIT_TERMINAL_PROMPT=0
export GIT_AUTHOR_NAME="edge-dev4 heartbeat" GIT_AUTHOR_EMAIL="heartbeat@edge-dev4.invalid"
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
mkdir -p "$STATE_DIR"
now=$(date +%s)

# write_state <file> <content>: atomic, so a killed run never leaves half a file.
write_state() { printf '%s\n' "$2" > "$STATE_DIR/.$1.tmp" && mv -f "$STATE_DIR/.$1.tmp" "$STATE_DIR/$1"; }

read -r failures not_before 2>/dev/null < "$STATE_DIR/backoff" || true
[[ "${failures:-}" =~ ^[0-9]+$ && "${not_before:-}" =~ ^[0-9]+$ ]] || { failures=0; not_before=0; }
[ "$now" -ge "$not_before" ] || exit 0

# The host-wide cap counts only jobs of the listed (routed) runners: runners
# that are targeted directly (ai-devops shards, shared-db, theoracle-docker)
# never wait on this note, so their jobs must not hide idle routed runners.
repos=(); states=(); busy=(); workers=0
local_user="$(id -un)"
while IFS=$'	' read -r repo dir unit; do
  case "$repo" in ''|'#'*) continue ;; esac
  state=offline
  user="$local_user"
  dir="${dir/#\~/$HOME}"
  pattern="${dir//./[.]}/bin([.][^/ ]+)?/Runner"
  if [[ "$dir" == /home/ci-test/* ]]; then
    user=ci-test
    if pgrep -u "$user" -f "^$pattern[.]Listener run( |$)" >/dev/null; then state=online; fi
  elif systemctl --user is-active --quiet "$unit"; then
    state=online
  fi
  if pgrep -u "$user" -f "^$pattern[.]Worker( |$)" >/dev/null; then
    own=1
    workers=$((workers + 1))
  else
    own=0
  fi
  repos+=("$repo"); states+=("$state"); busy+=("$own")
done < "$LIST"
note=''; sig=''
for i in "${!repos[@]}"; do
  state="${states[$i]}"
  if [ "$state" = offline ] || [ "${busy[$i]}" = 1 ] || [ "$workers" -ge "$MAX_WORKERS" ]; then work=busy; else work=idle; fi
  note+="${repos[$i]}"$'	'"$state,$work,$now"$'
'
  sig+="${repos[$i]} $state,$work"$'
'
done
hash="$(printf '%s' "$sig" | sha256sum | cut -d' ' -f1)"

read -r last_time last_hash 2>/dev/null < "$STATE_DIR/published" || true
if [[ "${last_time:-}" =~ ^[0-9]+$ ]] && [ "${last_hash:-}" = "$hash" ] && [ $(( now - last_time )) -lt "$REFRESH" ]; then exit 0; fi

repo_git="$STATE_DIR/repo.git"
[ -d "$repo_git" ] || "$GIT" init -q --bare "$repo_git" || exit 1
publish() {
  local blob tree commit
  blob="$(printf '%s' "$note" | "$GIT" -C "$repo_git" hash-object -w --stdin)" &&
  tree="$(printf '100644 blob %s\tedge-dev4.tsv\n' "$blob" | "$GIT" -C "$repo_git" mktree)" &&
  commit="$("$GIT" -C "$repo_git" commit-tree -m 'edge-dev4 runner status' "$tree")" &&
  timeout 40 "$GIT" -C "$repo_git" -c credential.helper= -c 'credential.helper=!gh auth git-credential' \
    push --force --quiet "$REMOTE" "$commit:$REF"
}
if publish; then
  write_state published "$now $hash"
  rm -f "$STATE_DIR/backoff"
  if [ "$(find "$repo_git/objects" -type f 2>/dev/null | wc -l)" -gt 500 ]; then "$GIT" -C "$repo_git" gc --prune=now --quiet || true; fi
  exit 0
fi
failures=$((failures + 1))
delay=$(( 60 * (1 << (failures > 5 ? 5 : failures - 1)) )); [ "$delay" -le 900 ] || delay=900
write_state backoff "$failures $((now + delay))"
printf 'heartbeat push failed (%s in a row); next try in %ss\n' "$failures" "$delay" >&2
exit 1

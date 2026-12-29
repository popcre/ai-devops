#!/usr/bin/env bash
# Host: edge-dev4 (Windows; the former edge-dev3), this runs in its WSL Ubuntu.
# docs/deployment.md#host-history
# Registers one edge-dev4 GitHub Actions runner for a repository and runs it as
# a systemd user service (owner request 2026-11-03: every repository's CI runs
# on edge-dev4 first). Idempotent: an already-configured folder is left alone.
# Usage: install-edge-dev4-runner.sh [--user account] [--instance number] [--rootless-docker] <owner/repo> [labels]
# Run as the selected account. For a new ci-test registration, supply a clean
# runner template and pipe in a short-lived GitHub runner registration token.
# Then add the repository to config/edge-dev4-runners.tsv.
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.." && pwd)"
usage() {
  echo 'Usage: install-edge-dev4-runner.sh [--user account] [--instance number] [--rootless-docker] <owner/repo> [labels]' >&2
  exit 2
}

current_user="$(id -un)"
runner_user="${EDGE_DEV4_RUNNER_USER:-$current_user}"
instance=
rootless_docker=false
while [[ "${1:-}" == --* ]]; do
  case "$1" in
    --user) [[ -n "${2:-}" && "$2" != --* ]] || usage; runner_user="$2"; shift ;;
    --instance) [[ "${2:-}" =~ ^[1-9][0-9]*$ ]] || usage; instance="$2"; shift ;;
    --rootless-docker) rootless_docker=true ;;
    *) usage ;;
  esac
  shift
done
[[ $# -ge 1 && $# -le 2 && "$1" =~ ^[[:alnum:]_.-]+/[[:alnum:]_.-]+$ ]] || usage
if [[ "$runner_user" != "$current_user" || "$(id -u)" == 0 ]]; then
  printf 'Run the installer as the selected non-root account (%s).\n' "$runner_user" >&2
  exit 1
fi
if $rootless_docker && [[ "$runner_user" != ci-test ]]; then
  echo 'The rootless Docker option requires the ci-test account.' >&2
  exit 1
fi
if [[ -n "$instance" && "$runner_user" != ci-test ]]; then
  echo 'The instance option requires the ci-test account.' >&2
  exit 1
fi
if [[ "$runner_user" == ci-test ]]; then
  # shellcheck source=../lib/path-identity.sh
  source "$ROOT/tools/lib/path-identity.sh"
  IFS=: read -r _ _ _ _ _ account_home _ < <(getent passwd ci-test)
  if ! ai_same_path "$HOME" "$account_home" || [[ " $(id -Gn) " =~ \ (ai|docker|sudo|adm|wheel)\  ]]; then
    echo 'ci-test must use its own home and have no privileged groups.' >&2
    exit 1
  fi
  if test -r /home/ai || test -x /home/ai || test -r /var/run/docker.sock || test -w /var/run/docker.sock; then
    echo 'ci-test can access the sign-in home or the system Docker socket.' >&2
    exit 1
  fi
  if test -x /mnt/c || test -x /mnt/d || grep -qx enabled /proc/sys/fs/binfmt_misc/WSLInterop 2>/dev/null; then
    echo 'ci-test requires isolation from Windows drives and Windows process launch.' >&2
    exit 1
  fi
  export XDG_RUNTIME_DIR="/run/user/$(id -u)"
  export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
fi
repo="$1"
labels="${2:-ai-devops-linux}"
name="$(printf '%s' "$repo" | tr / -)"
runner_name=edge-dev4-linux
if [[ -n "$instance" ]]; then
  name="$name-$instance"
  runner_name="edge-dev4-citest-$name"
fi
root="$HOME/actions-runners"
dir="$root/actions-runner-$name"
legacy="$HOME/actions-runner-$name"
unit="actions-runner-$name.service"
template="${EDGE_DEV4_RUNNER_TEMPLATE:-$root/actions-runner-ai-devops}"
if [ -e "$legacy" ] || [ -L "$legacy" ]; then
  printf 'Move the existing runner at %s before installing %s\n' "$legacy" "$repo" >&2
  exit 1
fi
if [ ! -d "$template" ] && [ -z "${EDGE_DEV4_RUNNER_TEMPLATE:-}" ]; then
  template="$HOME/actions-runner-ai-devops"
fi
if [ ! -f "$dir/.runner" ]; then
  register_options=(--replace)
  if [[ "$runner_user" == ci-test ]]; then
    if [[ -z "${EDGE_DEV4_RUNNER_TEMPLATE:-}" ]] || [[ ! -d "$template" ]]; then
      echo 'Set EDGE_DEV4_RUNNER_TEMPLATE to a clean, unpacked runner bundle.' >&2
      exit 1
    fi
    if [[ -t 0 ]] || ! IFS= read -r token || [[ -z "$token" ]]; then
      echo 'Pipe a GitHub runner registration token to ci-test on standard input.' >&2
      exit 1
    fi
    register_options=()
  else
    token="$("$ROOT/bin/ai-gh" api -X POST "repos/$repo/actions/runners/registration-token" --jq .token)"
  fi
  mkdir -p "$dir"
  # The runner bundle is copied from an existing healthy runner (same version).
  # -h turns the template's bin/externals links into real folders; older
  # versioned copies are left behind.
  tar -C "$template" -h --exclude=./_work --exclude=./_diag --exclude=./.runner --exclude=./.runner_migrated \
    --exclude='./.credentials*' --exclude=./.env --exclude=./.path \
    --exclude='./bin.*' --exclude='./externals.*' -cf - . | tar -C "$dir" -xf -
  (cd "$dir" && ACTIONS_RUNNER_INPUT_TOKEN="$token" ./config.sh --unattended --url "https://github.com/$repo" \
    --name "$runner_name" --labels "$labels" --work _work "${register_options[@]}" >/dev/null)
  unset token
fi
mkdir -p "$HOME/.config/systemd/user"
docker_unit=
docker_env=
if $rootless_docker; then
  docker_unit=$'\nRequires=docker.service\nAfter=docker.service'
  docker_env=$'\nEnvironment=DOCKER_HOST=unix://%t/docker.sock\nUnsetEnvironment=DOCKER_CONTEXT'
fi
cat > "$HOME/.config/systemd/user/$unit" <<EOF
[Unit]
Description=GitHub Actions Runner ($repo $runner_name)
After=network-online.target$docker_unit
[Service]
WorkingDirectory=$dir
ExecStart=$dir/run.sh
Restart=always
RestartSec=10
KillMode=mixed$docker_env
[Install]
WantedBy=default.target
EOF
systemctl --user daemon-reload
systemctl --user enable --now "$unit" >/dev/null
printf '%s\t%s\t%s\n' "$repo" "$dir" "$unit"

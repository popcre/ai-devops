#!/usr/bin/env bash
# Host: edge-dev4 (the former edge-dev3, reinstalled as Windows 2026-12-06);
# this runs in its WSL Ubuntu. The edge-dev3 names in files, variables and
# labels are a stable interface for calling repositories. docs/deployment.md#host-history
# Registers one edge-dev3 GitHub Actions runner for a repository and runs it as
# a systemd user service (owner request 2026-11-03: every repository's CI runs
# on edge-dev3 first). Idempotent: an already-configured folder is left alone.
# Usage: install-edge-dev3-runner.sh <owner/repo> [labels]
# Then add the repository to config/edge-dev3-runners.tsv.
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.." && pwd)"
repo="$1"
labels="${2:-ai-devops-linux}"
name="$(printf '%s' "$repo" | tr / -)"
root="$HOME/actions-runners"
dir="$root/actions-runner-$name"
legacy="$HOME/actions-runner-$name"
unit="actions-runner-$name.service"
template="${EDGE_DEV3_RUNNER_TEMPLATE:-$root/actions-runner-ai-devops}"
if [ -e "$legacy" ] || [ -L "$legacy" ]; then
  printf 'Move the existing runner at %s before installing %s\n' "$legacy" "$repo" >&2
  exit 1
fi
if [ ! -d "$template" ] && [ -z "${EDGE_DEV3_RUNNER_TEMPLATE:-}" ]; then
  template="$HOME/actions-runner-ai-devops"
fi
if [ ! -f "$dir/.runner" ]; then
  mkdir -p "$dir"
  # The runner bundle is copied from an existing healthy runner (same version).
  # -h turns the template's bin/externals links into real folders; older
  # versioned copies are left behind.
  tar -C "$template" -h --exclude=./_work --exclude=./_diag --exclude=./.runner --exclude=./.runner_migrated \
    --exclude='./.credentials*' --exclude=./.env --exclude=./.path \
    --exclude='./bin.*' --exclude='./externals.*' -cf - . | tar -C "$dir" -xf -
  token="$("$ROOT/bin/ai-gh" api -X POST "repos/$repo/actions/runners/registration-token" --jq .token)"
  (cd "$dir" && ./config.sh --unattended --url "https://github.com/$repo" --token "$token" \
    --name edge-dev4-linux --labels "$labels" --work _work --replace >/dev/null)
fi
mkdir -p "$HOME/.config/systemd/user"
cat > "$HOME/.config/systemd/user/$unit" <<EOF
[Unit]
Description=GitHub Actions Runner ($repo edge-dev4-linux)
After=network-online.target
[Service]
WorkingDirectory=$dir
ExecStart=$dir/run.sh
Restart=always
RestartSec=10
KillMode=mixed
[Install]
WantedBy=default.target
EOF
systemctl --user daemon-reload
systemctl --user enable --now "$unit" >/dev/null
printf '%s\t%s\t%s\n' "$repo" "$dir" "$unit"

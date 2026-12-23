#!/usr/bin/env bash
# Installs the prepared Teams delivery grants on one computer.
# Review delivery-authority.json first. Run as root.
# Written by tools/repo_knowledge/delivery_grants.py. An AI must not run this.
set -euo pipefail
computer='@@COMPUTER@@'
login='@@LOGIN@@'
principal='@@PRINCIPAL@@'
sha256='@@SHA256@@'

stop() { echo "$1 Nothing was changed." >&2; exit 1; }
[[ "$(id -u)" == 0 ]] || stop "Run this as root."
[[ "$(hostname -s)" == "$computer" ]] || stop "This file is for $computer."
[[ "$(id -u "$login")" == "$principal" ]] || stop "$login is not user $principal here."
umask 077
staged="$(mktemp)"
trap 'rm -f "$staged"' EXIT
cat "$(dirname "${BASH_SOURCE[0]}")/delivery-authority.json" >"$staged"
echo "$sha256  $staged" | sha256sum --check --status ||
  stop "delivery-authority.json was changed after it was prepared."
echo "Approves fixed-wording messages from $login on $computer to these Teams group chats:"
grep -o '"grant_id": "[^"]*"' "$staged"
read -r -p 'Type YES to install: ' answer
[[ "$answer" == YES ]] || stop "Not confirmed."

folder=/etc/ai-devops
authority="$folder/delivery-authority.json"
key="$folder/delivery-signing.key"
[[ ! -L "$folder" && ! -L "$authority" && ! -L "$key" ]] || stop "$folder holds a link."
[[ -d "$folder" ]] || install -d -o root -g root -m 0755 "$folder"
[[ -e "$key" ]] || head -c 48 /dev/urandom >"$key"
group="$(id -g "$login")"
chown "root:$group" "$key"
chmod 0640 "$key"
if [[ -e "$authority" ]]; then install -T -o root -g "$group" -m 0640 "$authority" "$authority.previous"; fi
install -T -o root -g "$group" -m 0640 "$staged" "$authority"
echo "Installed. Tell Claude on $computer so it can test the check."

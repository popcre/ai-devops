#!/usr/bin/env bash
# Build the pinned Agent CLI from Z.ai's source and install it for this user.
set -euo pipefail

repo_root="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
read -r revision cli_version node_version pnpm_version < <(sed -n '2{ s/\r$//; p; }' "$repo_root/config/zcode-cli.tsv")

profile_root="$HOME"
case "${OSTYPE:-}" in
  linux*) suffix="" ;;
  msys*|cygwin*) profile_root="$(cygpath -u "$USERPROFILE")"; suffix=".exe" ;;
  *) printf 'ZCode CLI setup supports Windows and Linux.\n' >&2; exit 1 ;;
esac

host="${COMPUTERNAME:-$(hostname -s)}"
case "${host,,}" in
  edge-alien|edge-runn-envy|edge-runn-xps)
    printf '%s is networking-only. ZCode CLI setup skipped.\n' "$host" >&2
    exit 1 ;;
esac
if [[ -z "$suffix" && "$EUID" -eq 0 ]]; then
  printf 'Run ZCode CLI setup as the development user.\n' >&2
  exit 1
fi

if [[ "$("$repo_root/bin/zcode-cli" --version 2>/dev/null)" == "$cli_version" ]]; then
  printf 'ZCode CLI %s already current.\n' "$cli_version"
  exit 0
fi

for command in git npm; do
  if ! command -v "$command" >/dev/null; then
    printf 'ZCode CLI setup requires %s on PATH.\n' "$command" >&2
    exit 1
  fi
done

root="$profile_root/.local/share/ai-devops/zcode-cli"
target="$root/$revision"
mkdir -p "$root"
stage="$(mktemp -d "$root/.build.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT

# Windows Git and npm expect a native path when it is passed inside an option.
toolchain="$stage/tools"
if [[ -n "$suffix" ]]; then toolchain="$(cygpath -m "$toolchain")"; fi

printf 'Building ZCode CLI %s from Z.ai commit %.12s.\n' "$cli_version" "$revision"
npm install --prefix "$toolchain" --no-audit --no-fund --no-save "node@$node_version" "pnpm@$pnpm_version"
node_path="$stage/tools/node_modules/node/bin"
node="$node_path/node$suffix"
pnpm="$stage/tools/node_modules/pnpm/bin/pnpm.cjs"
source="$stage/source"
git init -q "$source"
git -C "$source" -c core.longpaths=true fetch -q --depth 1 https://github.com/zai-org/ZCode.git "$revision"
git -C "$source" -c core.longpaths=true checkout -q --detach FETCH_HEAD
(
  cd "$source"
  export PATH="$node_path:$PATH"
  "$node" "$pnpm" --filter '@zcode/cli...' install --frozen-lockfile --ignore-scripts --reporter=append-only
  "$node" "$pnpm" --filter '@zcode/cli...' build
)

payload="$stage/payload"
mkdir "$payload"
cp "$node" "$payload/node$suffix"
cp -R "$source/apps/zcode-cli/packages/cli/dist" "$payload/dist"
[[ "$("$payload/node$suffix" "$payload/dist/zcode.cjs" --version)" == "$cli_version" ]]
"$payload/node$suffix" "$payload/dist/zcode.cjs" doctor

# Publish only a tested bundle. Serialize replacement of a damaged bundle.
publish_lock="$root/.publish-$revision"
if ! mkdir "$publish_lock" 2>/dev/null; then
  printf 'Another ZCode CLI installation is publishing this version. Retry setup.\n' >&2
  exit 1
fi
trap 'rmdir -- "$publish_lock"; rm -rf -- "$stage"' EXIT
if [[ "$("$repo_root/bin/zcode-cli" --version 2>/dev/null)" != "$cli_version" ]]; then
  if [[ -e "$target" ]]; then mv -T -- "$target" "$stage/previous"; fi
  if ! mv -T -- "$payload" "$target"; then
    if [[ -e "$stage/previous" ]]; then mv -T -- "$stage/previous" "$target"; fi
    exit 1
  fi
fi
[[ "$("$repo_root/bin/zcode-cli" --version)" == "$cli_version" ]]
printf 'ZCode CLI %s installed. Use zcode-cli login zai --no-browser to sign in if needed.\n' "$cli_version"

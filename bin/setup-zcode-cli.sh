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

root="$profile_root/.local/share/ai-devops/zcode-cli"
target="$root/$revision"

native_path() {
  if [[ -n "$suffix" ]]; then
    cygpath -m "$1"
  else
    printf '%s' "$1"
  fi
}

runtime_ready() {
  local dir="$1"
  local quiet="${2:-1}"
  local node_bin="$dir/node$suffix"
  local cli_bundle="$dir/dist/zcode.cjs"
  local probe_out=""
  [[ -x "$node_bin" && -f "$cli_bundle" ]] || return 1
  [[ "$("$node_bin" "$cli_bundle" --version 2>/dev/null)" == "$cli_version" ]] || return 1
  if ! probe_out="$(
    cd "$dir/dist"
    "$node_bin" -e 'import("@zcode/tui").then((m) => process.exit(typeof m.runTui === "function" ? 0 : 1))' 2>&1
  )"; then
    if [[ "$quiet" == "0" && -n "$probe_out" ]]; then
      printf '%s\n' "$probe_out" >&2
    fi
    return 1
  fi
}

# Sign in with the stored coding-plan key; the browser sign-in expires (#4286).
# Runs every time, so a replaced key is picked up. A failure only warns: the
# GLM doctor that follows setup reports whether GLM can answer.
key_login() {
  if [[ -f "${AI_REVIEW_SIMPLE_SECRETS_DIR:-$profile_root/.config/ai-devops/secrets}/zai-coding-plan-key.json" ]]; then
    "$repo_root/bin/zcode-cli" key-login ||
      printf '[WARN] ZCode CLI could not sign in with the stored GLM key.\n' >&2
  else
    printf 'No stored GLM key yet. Run bin/setup-opencode-glm to store it, then zcode-cli key-login.\n'
  fi
}

if runtime_ready "$target"; then
  printf 'ZCode CLI %s already current.\n' "$cli_version"
  key_login
  exit 0
fi

for command in git npm; do
  if ! command -v "$command" >/dev/null; then
    printf 'ZCode CLI setup requires %s on PATH.\n' "$command" >&2
    exit 1
  fi
done

mkdir -p "$root"
stage="$(mktemp -d "$root/.build.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT

# Windows Git and npm expect a native path when it is passed inside an option.
toolchain="$(native_path "$stage/tools")"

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
"$node" --input-type=module - "$(native_path "$source")" "$(native_path "$stage/tui-assets")" "$(native_path "$payload")" <<'EOF'
import { chmodSync, copyFileSync, mkdirSync, readdirSync, readFileSync } from "node:fs";
import { dirname, join, posix, relative, resolve, sep } from "node:path";
import { pathToFileURL } from "node:url";

const [sourceRoot, stagingDirectory, payloadDir] = process.argv.slice(2);
const appCliRoot = resolve(sourceRoot, "apps/zcode-cli");
const scriptsDir = resolve(appCliRoot, "packages/cli/scripts");
const { opentuiNativePackageForTarget } = await import(
  pathToFileURL(resolve(scriptsDir, "sea-tui-assets.mjs")).href
);
const { placeRuntimePackage, resolveRuntimePackageDirectory } = await import(
  pathToFileURL(resolve(scriptsDir, "sea-runtime-package-resolution.mjs")).href
);
const { stageSeaPackageAssets } = await import(
  pathToFileURL(resolve(scriptsDir, "sea-workspace-package-assets.mjs")).href
);
const { hostTarget, targetParts } = await import(
  pathToFileURL(resolve(scriptsDir, "sea-targets.mjs")).href
);

const target = hostTarget();
const { arch, releasePlatform } = targetParts(target);
const pkgPlatform = releasePlatform === "win" ? "win32" : releasePlatform;
const tuiDirectory = resolve(appCliRoot, "packages/tui");
const workspacePackageDirectories = new Map([["@zcode/tui", tuiDirectory]]);

function walkFiles(directory) {
  const results = [];
  for (const entry of readdirSync(directory, { withFileTypes: true })) {
    if (entry.name === "node_modules") continue;
    const fullPath = resolve(directory, entry.name);
    if (entry.isDirectory()) {
      results.push(...walkFiles(fullPath));
    } else if (entry.isFile()) {
      results.push(fullPath);
    }
  }
  return results;
}

function shouldIncludeFile(packageName, relPath) {
  if (relPath.endsWith(".map")) return false;
  if (packageName === "@zcode/tui") {
    return relPath === "package.json" || relPath.startsWith(`dist${sep}`);
  }
  if (packageName === "koffi") {
    return (
      ["index.d.ts", "index.js", "indirect.js", "LICENSE.txt", "package.json"].includes(relPath) ||
      relPath === join("build", "koffi", `${pkgPlatform}_${arch}`, "koffi.node")
    );
  }
  if (packageName === "unsafe-pointer") {
    const nativeFile = pkgPlatform === "linux" ? "unsafe-pointer.glibc.node" : "unsafe-pointer.node";
    return (
      ["index.d.ts", "index.js", "index.mjs", "package.json"].includes(relPath) ||
      relPath === join("prebuilds", `${pkgPlatform}-${arch}`, nativeFile)
    );
  }
  return true;
}

// packages/tui/scripts/build.mjs bundles every @zcode/* workspace dependency into
// @zcode/tui/dist/index.js, leaving only non-workspace npm packages external.
const queue = [{ fromDirectory: tuiDirectory, packageName: "@zcode/tui" }];
const placements = new Map();

while (queue.length > 0) {
  const entry = queue.shift();
  const packageDirectory = await resolveRuntimePackageDirectory({
    fromDirectory: entry.fromDirectory,
    packageName: entry.packageName,
    root: appCliRoot,
    workspacePackageDirectories,
  });
  const assetPackagePath = placeRuntimePackage({
    packageName: entry.packageName,
    packageDirectory,
    placements,
    fromAssetPath: entry.fromAssetPath ?? "node_modules/@zcode/tui",
  });
  if (!assetPackagePath) continue;

  const packageFiles = [];
  for (const srcPath of walkFiles(packageDirectory)) {
    const relPath = relative(packageDirectory, srcPath);
    if (!shouldIncludeFile(entry.packageName, relPath)) continue;
    packageFiles.push({
      assetPath: posix.join(assetPackagePath, relPath.split(sep).join("/")),
      sourcePath: srcPath,
    });
  }
  const { assets } = await stageSeaPackageAssets({
    packageFiles,
    workspacePackage: entry.packageName === "@zcode/tui",
    stagingDirectory,
    assetPrefix: "",
  });
  for (const [relPath, srcPath] of Object.entries(assets)) {
    const destPath = resolve(payloadDir, relPath);
    mkdirSync(dirname(destPath), { recursive: true });
    copyFileSync(srcPath, destPath);
    if (/\.(?:dll|dylib|node|so)$/i.test(relPath)) {
      chmodSync(destPath, 0o755);
    }
  }

  const manifest = JSON.parse(readFileSync(resolve(packageDirectory, "package.json"), "utf8"));
  for (const depName of Object.keys(manifest.dependencies ?? {})) {
    if (depName.startsWith("@types/") || depName.startsWith("@zcode/")) continue;
    queue.push({
      fromAssetPath: assetPackagePath,
      fromDirectory: packageDirectory,
      packageName: depName,
    });
  }
  if (entry.packageName === "@mbears/opentui-core") {
    queue.push({
      fromAssetPath: assetPackagePath,
      fromDirectory: packageDirectory,
      packageName: opentuiNativePackageForTarget(target),
    });
    for (const optionalName of ["koffi", "unsafe-pointer"]) {
      if (manifest.optionalDependencies?.[optionalName]) {
        queue.push({
          fromAssetPath: assetPackagePath,
          fromDirectory: packageDirectory,
          packageName: optionalName,
        });
      }
    }
  }
}
EOF
runtime_ready "$payload" 0
"$payload/node$suffix" "$payload/dist/zcode.cjs" doctor

# Publish only a tested bundle. Serialize replacement of a damaged bundle.
publish_lock="$root/.publish-$revision"
if ! mkdir "$publish_lock" 2>/dev/null; then
  printf 'Another ZCode CLI installation is publishing this version. Retry setup.\n' >&2
  exit 1
fi
trap 'rmdir -- "$publish_lock"; rm -rf -- "$stage"' EXIT
if ! runtime_ready "$target"; then
  if [[ -e "$target" ]]; then mv -T -- "$target" "$stage/previous"; fi
  if ! mv -T -- "$payload" "$target"; then
    if [[ -e "$stage/previous" ]]; then mv -T -- "$stage/previous" "$target"; fi
    exit 1
  fi
fi
runtime_ready "$target"
printf 'ZCode CLI %s installed.\n' "$cli_version"
key_login

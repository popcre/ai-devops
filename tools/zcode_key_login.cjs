// Sign the pinned ZCode CLI in with the Z.ai coding-plan API key.
//
// `zcode login` offers only the browser sign-in, which expires after a few
// weeks and stores nothing to renew it. ZCode's own `/login
// zai-coding-plan-api-key` stores the key encrypted on the same built-in
// provider, but only the interactive screen reaches it. This calls that same
// function. With a key saved, ZCode ignores any browser sign-in it still holds.
// Run it through `zcode-cli key-login`.
// Usage: node zcode_key_login.cjs BUNDLE KEY_FILE  (ZCode state from
// ZCODE_DATA_BASE_DIR and ZCODE_CREDENTIAL_SECRET_FILE).
"use strict";
const fs = require("node:fs");
const Module = require("node:module");
const path = require("node:path");

const ENTRY = /^void main\(\);$/gm;
const EXPORT = `module.exports = async (apiKey) => {
  applyCliRuntimeEnvSanitization(process.env);
  const { prepareCliProviderRuntimeEnv } = (init_provider_runtime_env(), provider_runtime_env_exports);
  Object.assign(process.env, await prepareCliProviderRuntimeEnv({ argv: [], env: process.env }));
  init_bootstrap_loader();
  const { configureCodingPlanApiKey } = await loadBootstrapModule();
  return configureCodingPlanApiKey({ apiKey, env: process.env, providerId: "zai" });
};`;

async function run() {
  const bundle = path.resolve(process.argv[2] || "");
  if (!process.env.ZCODE_DATA_BASE_DIR) throw new Error("ZCODE_DATA_BASE_DIR is not set");
  let key = "";
  try {
    key = String(JSON.parse(fs.readFileSync(process.argv[3], "utf8")).key || "").trim();
  } catch {
    // The parse error can quote the file, so report only that it is unusable.
  }
  if (!/^[\x21-\x7e]{16,}$/.test(key)) throw new Error("the GLM key file is missing or unusable");
  const source = fs.readFileSync(bundle, "utf8").replace(/^#![^\n]*\n/, "\n");
  if ((source.match(ENTRY) || []).length !== 1) {
    throw new Error("this ZCode build has a different entry point; update tools/zcode_key_login.cjs");
  }
  process.argv = [process.argv[0], bundle]; // ZCode finds its built-in config beside argv[1]
  const mod = new Module(bundle, null);
  mod.filename = bundle;
  mod.paths = Module._nodeModulePaths(path.dirname(bundle));
  mod._compile(source.replace(ENTRY, () => EXPORT), bundle);
  const result = await mod.exports(key);
  process.stdout.write(`ZCode key sign-in saved: ${result.model}\n`);
}

run().then(
  () => process.exit(0),
  (error) => {
    process.stderr.write(`ZCode key sign-in failed: ${error && error.message ? error.message : "unknown error"}\n`);
    process.exit(1);
  },
);

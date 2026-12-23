'use strict';
// Runs Item Master's own request checker on stdin. Only its two lookups are simulated:
// every parent code a request names exists and is active. No rule lives here.
// usage: node receiver_item_master.cjs <item-master checkout> rows|xlsx
const Module = require('node:module');
const { spawnSync } = require('node:child_process');
const { join } = require('node:path');

const [root, mode] = process.argv.slice(2);
// The checkout may have no installed packages. The database and network ones are never
// used here, because both lookups are supplied below.
const load = Module._load;
const absent = new Proxy(function () {}, {
  get: (_, key) => (key === Symbol.toPrimitive ? () => '' : absent),
  apply: () => absent,
  construct: () => absent,
});
Module._load = function (request, ...rest) {
  try {
    return load.call(this, request, ...rest);
  } catch (error) {
    if (error.code === 'MODULE_NOT_FOUND' && /^[@a-z]/.test(request) && error.message.includes(`'${request}'`)) return absent;
    throw error;
  }
};
console.log = console.error;
const { checkWorkbook } = require(join(root, 'scripts/validate-merch-group-workbook'));
const { validateWorkbookRows } = require(join(root, 'services/merch_group_workbook.service'));
const policy = require(join(root, 'config/merch-group-policy.json'));

function lookups(rows) {
  const nodes = new Map();
  for (const row of rows) {
    const tree = policy.trees.find((types) => types.includes(row?.level)) || [];
    const path = tree.slice(0, tree.indexOf(row?.level) + (row?.operation === 'create' ? 0 : 1));
    let parent = null;
    for (const type of path) {
      const code = row[`mg${type}`];
      if (typeof code !== 'string' || !code.trim()) break;
      const category = tree[0] === '01' ? row.category : '';
      const key = JSON.stringify([row.division, type, code.trim(), category, parent]);
      if (!nodes.has(key)) {
        nodes.set(key, {
          mg_id: nodes.size + 1, type, code: code.trim(), category, name: `Existing ${type}`,
          division: row.division, active: true, parent_id: parent,
        });
      }
      parent = nodes.get(key).mg_id;
    }
  }
  const all = [...nodes.values()];
  return {
    select: async (division, types) => all.filter((node) => node.division === division && types.includes(node.type)),
    fetch: async (division, type) => {
      const live = new Map();
      for (const node of all) {
        if (node.division !== division || node.type !== type) continue;
        live.set(JSON.stringify([node.code, node.category]), {
          divisionCode: division, mgTypeCode: type, mgCode: node.code, mgCategory: node.category, mgDesc: node.name, active: true,
        });
      }
      return [...live.values()];
    },
  };
}

(async () => {
  const payload = require('node:fs').readFileSync(0);
  let verdict;
  if (mode === 'xlsx') {
    const read = spawnSync(process.env.PYTHON || 'python', [join(root, 'scripts/merch-group-workbook.py'), 'decode'],
      { input: payload, encoding: 'utf8', timeout: 15000 });
    verdict = await checkWorkbook(payload, lookups(read.status === 0 ? JSON.parse(read.stdout).rows : []));
  } else {
    const rows = JSON.parse(payload);
    verdict = await validateWorkbookRows(
      { schemaVersion: policy.schemaVersion, ruleRevision: policy.ruleRevision, rows }, lookups(rows));
  }
  process.stdout.write(JSON.stringify({ policy: [policy.checkerId, policy.ruleRevision, policy.schemaVersion], ...verdict }));
})().catch(() => { process.exitCode = 2; });

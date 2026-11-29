#!/usr/bin/env python3
"""Unit tests for tools/model_only_release.py (no network, no database)."""
import importlib.util
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("mor", ROOT / "tools" / "model_only_release.py")
mor = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mor)

REPO = "popcre/designflow-item-master"
MAP_BASE = "const TABLE_SCHEMA = {\n  users: 'dflow',\n};\nmodule.exports = { TABLE_SCHEMA };\n"
MAP_HEAD = "const TABLE_SCHEMA = {\n  users: 'dflow',\n  // new\n  product_type: 'dflow',\n};\nmodule.exports = { TABLE_SCHEMA };\n"
MODEL = """// mirrors shared-db
module.exports = function (sequelize, DataTypes) {
  return sequelize.define('productType', {
    id: { type: DataTypes.BIGINT, primaryKey: true },
    name: { type: DataTypes.TEXT, allowNull: false },
    shown: { type: DataTypes.VIRTUAL },
    label: { type: DataTypes.TEXT, field: 'display_label' },
  }, { tableName: 'product_type', timestamps: false });
};
"""
DB = {"dflow.product_type": {"id", "name", "display_label"}}
TARGET = {"trigger_id": "t", "service": "popcre-item-dev", "secrets": {}}


def sh(cwd, *args):
    subprocess.run(["git", "-C", cwd, *args], check=True, capture_output=True,
                   env={**os.environ, "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t",
                        "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@t"})


class Lane(unittest.TestCase):
    def repo(self, files, map_head=MAP_HEAD):
        d = tempfile.mkdtemp()
        sh(d, "init", "-q", "-b", "develop")
        w = lambda p, c: (pathlib.Path(d, p).parent.mkdir(parents=True, exist_ok=True), pathlib.Path(d, p).write_text(c))
        w("config/table-schema-map.js", MAP_BASE); w("app.js", "1\n")
        sh(d, "add", "-A"); sh(d, "commit", "-qm", "base")
        sh(d, "update-ref", "refs/remotes/origin/develop", "HEAD")
        sh(d, "checkout", "-qb", "sandbox-albert")
        w("config/table-schema-map.js", map_head)
        for p, c in files.items():
            w(p, c)
        sh(d, "add", "-A"); sh(d, "commit", "-qm", "head")
        return d

    def verify(self, d, branch="develop", db=DB):
        return mor.verify(d, REPO, branch, fetch=lambda t, pairs: (db, "on", "h"), target_fn=lambda r: TARGET)

    def test_model_only_passes(self):
        ev = self.verify(self.repo({"models/db/productType.js": MODEL, "controllers/x.js": "1\n"}))
        self.assertEqual(ev["lane"], "model-only-develop")
        self.assertEqual(ev["tables"][0]["table"], "product_type")
        self.assertEqual(ev["db"]["read_only"], "on")

    def test_migration_present_fails(self):
        for extra in ({"migrations/001.js": "x"}, {"scripts/a.sql": "select 1"},
                      {"scripts/seed-things.js": "x"}, {"supabase/x.json": "{}"}):
            d = self.repo({"models/db/productType.js": MODEL, **extra})
            with self.assertRaisesRegex(mor.Refused, "structure/DDL/seed/SQL"):
                self.verify(d)

    def test_ddl_in_model_fails(self):
        d = self.repo({"models/db/productType.js": MODEL + "sequelize.sync({ alter: true });\n"})
        with self.assertRaisesRegex(mor.Refused, "structure-changing"):
            self.verify(d)

    def test_unknown_table_fails(self):
        d = self.repo({"models/db/productType.js": MODEL})
        with self.assertRaisesRegex(mor.Refused, "table does not exist"):
            self.verify(d, db={})

    def test_unknown_column_fails(self):
        d = self.repo({"models/db/productType.js": MODEL})
        with self.assertRaisesRegex(mor.Refused, "columns missing.*display_label"):
            self.verify(d, db={"dflow.product_type": {"id", "name"}})

    def test_not_read_only_fails(self):
        d = self.repo({"models/db/productType.js": MODEL})
        with self.assertRaisesRegex(mor.Refused, "read-only"):
            mor.verify(d, REPO, "develop", fetch=lambda t, p: (DB, "off", "h"), target_fn=lambda r: TARGET)

    def test_schema_map_removal_fails(self):
        d = self.repo({"models/db/productType.js": MODEL}, map_head=MAP_HEAD.replace("  users: 'dflow',\n", ""))
        with self.assertRaisesRegex(mor.Refused, "may not be removed"):
            self.verify(d)

    def test_codex_findings_refused(self):
        cases = {
            "implicit timestamps": MODEL.replace(", timestamps: false", ""),
            "version option": MODEL.replace("timestamps: false", "timestamps: false, version: true"),
            "conditional virtual": MODEL.replace("type: DataTypes.VIRTUAL", "type: x ? DataTypes.VIRTUAL : DataTypes.TEXT"),
            "unresolved attribute": MODEL.replace("name: { type: DataTypes.TEXT, allowNull: false },", "name: someDef,"),
        }
        for label, src in cases.items():
            with self.subTest(label), self.assertRaises(mor.Refused):
                self.verify(self.repo({"models/db/productType.js": src}))
        with self.assertRaisesRegex(mor.Refused, "structure/DDL"):
            self.verify(self.repo({"models/db/productType.js": MODEL, "docs/migrations/001.js": "x", "docs/x.sql": "y"}))
        with self.assertRaisesRegex(mor.Refused, "disagrees"):
            self.verify(self.repo({"models/db/productType.js": MODEL.replace("timestamps: false", "timestamps: false, schema: 'plm'")}))
        nopk = MODEL.replace("id: { type: DataTypes.BIGINT, primaryKey: true },", "")
        with self.assertRaisesRegex(mor.Refused, "columns missing.*id"):
            self.verify(self.repo({"models/db/productType.js": nopk}), db={"dflow.product_type": {"name", "display_label"}})

    def test_main_target_unaffected(self):
        d = self.repo({"models/db/productType.js": MODEL})
        for branch in ("main", "production"):
            with self.assertRaisesRegex(mor.Refused, "only for develop"):
                self.verify(d, branch=branch)
        self.assertNotIn("main", mor.DEVELOP_SERVICES.values())

    def test_gate_refuses_flag_without_release_target(self):
        out = subprocess.run([str(ROOT / "bin/ai-task-gates"), "check", "--before", "deploy", "--model-only-develop"],
                             cwd=self.repo({}), capture_output=True, text=True)
        self.assertEqual(out.returncode, 3)
        self.assertIn("--model-only-develop applies only", out.stdout + out.stderr)


if __name__ == "__main__":
    unittest.main()

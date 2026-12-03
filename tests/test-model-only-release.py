#!/usr/bin/env python3
"""Unit tests for tools/model_only_release.py (no network, no database)."""
import importlib.util
import json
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
        ev = self.verify(self.repo({"models/db/productType.js": MODEL}))
        self.assertEqual(ev["lane"], "model-only-develop")
        self.assertEqual(ev["tables"][0]["table"], "product_type")
        self.assertEqual(ev["tables_verified"], ["dflow.product_type"])

    # (1) scope: any changed file other than models/db/<Name>.js or the schema map refuses.
    def test_non_model_file_falls_back_to_refusal(self):
        for extra in ("controllers/x.js", "helpers/assembledDescriptionLib.js", "docs/notes.md",
                      "HANDOFF.d/2026-11-29-x.md", "package.json"):
            with self.subTest(extra=extra):
                with self.assertRaisesRegex(mor.Refused, "outside the model-only scope"):
                    self.verify(self.repo({"models/db/productType.js": MODEL, extra: "1\n"}))

    def test_pr320_shape_refused(self):
        files = {"models/db/productType.js": MODEL, "routes/item_master.js": "1\n",
                 "helpers/assembledDescriptionLib.js": "1\n", "data/product-type-examples.json": "{}\n"}
        with self.assertRaises(mor.Refused):
            self.verify(self.repo(files))

    # (2) deployed columns must all be mapped unless explicitly allow-listed.
    def test_unmapped_deployed_column_refused(self):
        db = {"dflow.product_type": {"id", "name", "display_label", "embedding"}}
        with self.assertRaisesRegex(mor.Refused, "not mapped by the model and not allow-listed.*embedding"):
            self.verify(self.repo({"models/db/productType.js": MODEL}), db=db)

    def test_allow_listed_unmapped_column_passes(self):
        db = {"dflow.product_type": {"id", "name", "display_label", "embedding"}}
        d = self.repo({"models/db/productType.js": MODEL})
        ev = mor.verify(d, REPO, "develop", fetch=lambda t, p: (db, "on", "h"), target_fn=lambda r: TARGET,
                        allow={"dflow.product_type": {"embedding"}})
        self.assertEqual(ev["tables_verified"], ["dflow.product_type"])

    def test_allow_list_is_exact_per_table(self):
        db = {"dflow.product_type": {"id", "name", "display_label", "embedding"}}
        d = self.repo({"models/db/productType.js": MODEL})
        with self.assertRaises(mor.Refused):
            mor.verify(d, REPO, "develop", fetch=lambda t, p: (db, "on", "h"), target_fn=lambda r: TARGET,
                       allow={"dflow.other_table": {"embedding"}})

    def test_allow_list_file_validated(self):
        f = pathlib.Path(tempfile.mkdtemp(), "a.json")
        f.write_text('{"schema_version": 1, "columns": ["dflow.product_type.embedding"]}')
        self.assertEqual(mor.load_unmapped_allow(str(f)), {"dflow.product_type": {"embedding"}})
        f.write_text('{"schema_version": 1, "columns": ["embedding"]}')
        with self.assertRaises(mor.Refused):
            mor.load_unmapped_allow(str(f))
        shipped = mor.load_unmapped_allow()
        self.assertIsInstance(shipped, dict)

    # (3) behaviour decides, never comment wording.
    def test_comment_wording_never_decides(self):
        for comment in ("// call sequelize.sync() later", "/* ALTER TABLE x ADD y */", "// force: true is bad",
                        "// DELETE FROM is not used here"):
            with self.subTest(comment=comment):
                ev = self.verify(self.repo({"models/db/productType.js": comment + "\n" + MODEL}))
                self.assertEqual(ev["lane"], "model-only-develop")

    def test_sync_alter_force_behaviour_refused(self):
        for bad in ("sequelize.sync({ alter: true });", "module.exports.x = { force: true };",
                    "sequelize.models.productType.drop();", "const s = 'ALTER TABLE dflow.x ADD c int';",
                    "const s = `INSERT INTO dflow.x VALUES (1)`;", "const q = 'DELETE FROM dflow.x';",
                    "const q = 'UPDATE x SET a = 1';"):
            with self.subTest(bad=bad):
                with self.assertRaises(mor.Refused):
                    self.verify(self.repo({"models/db/productType.js": MODEL + bad + "\n"}))

    def test_issue_2928_code_outside_define_refused(self):
        for bad in ("const p = require('node:fs');\n" + MODEL, MODEL + "process.exit(1);\n",
                    MODEL.replace("  return sequelize", "  require('net');\n  return sequelize")):
            with self.subTest(bad=bad[:40]):
                with self.assertRaisesRegex(mor.Refused, "outside its sequelize.define"):
                    mor.parse_model(bad)
        self.assertEqual(mor.parse_model("'use strict';\n" + MODEL)["table"], "product_type")
        arrow = MODEL.replace("function (sequelize, DataTypes) {\n  return", "(sequelize, DataTypes) =>").replace("});\n};", "});\n")
        self.assertEqual(mor.parse_model(arrow)["table"], "product_type")

    def test_issue_2928_id_without_primary_key_refused(self):
        with self.assertRaisesRegex(mor.Refused, "id without primaryKey"):
            mor.parse_model(MODEL.replace(", primaryKey: true", ""))

    # (4) every use logs the tables it verified.
    def test_use_is_logged_with_tables(self):
        ev = self.verify(self.repo({"models/db/productType.js": MODEL}))
        log = pathlib.Path(tempfile.mkdtemp(), "lane.log")
        mor.log_use(ev, str(log))
        mor.log_use(ev, str(log))
        lines = [json.loads(x) for x in log.read_text().splitlines()]
        self.assertEqual(len(lines), 2)
        self.assertEqual(lines[0]["tables_verified"], ["dflow.product_type"])
        self.assertEqual(lines[0]["head"], ev["head"])
        self.assertEqual(ev["db"]["read_only"], "on")

    def test_log_honors_task_gates_dir(self):
        ev = self.verify(self.repo({"models/db/productType.js": MODEL}))
        state = tempfile.mkdtemp()
        old = os.environ.get("AI_TASK_GATES_DIR")
        os.environ["AI_TASK_GATES_DIR"] = state
        try:
            self.assertEqual(mor.lane_log_path(), os.path.join(state, "model-only-lane.log"))
            mor.log_use(ev)
        finally:
            if old is None:
                os.environ.pop("AI_TASK_GATES_DIR")
            else:
                os.environ["AI_TASK_GATES_DIR"] = old
        self.assertTrue(pathlib.Path(state, "model-only-lane.log").is_file())

    def test_log_relative_filename(self):
        ev = self.verify(self.repo({"models/db/productType.js": MODEL}))
        cwd = os.getcwd()
        os.chdir(tempfile.mkdtemp())
        try:
            mor.log_use(ev, "lane.log")
            self.assertTrue(pathlib.Path("lane.log").is_file())
        finally:
            os.chdir(cwd)

    def test_unwritable_log_refuses_cleanly(self):
        ev = self.verify(self.repo({"models/db/productType.js": MODEL}))
        blocker = pathlib.Path(tempfile.mkdtemp(), "not-a-dir")
        blocker.write_text("x")
        old_verify, old_env = mor.verify, os.environ.get("AI_TASK_GATES_DIR")
        mor.verify = lambda *a, **k: ev
        os.environ["AI_TASK_GATES_DIR"] = str(blocker)
        try:
            rc = mor.main(["verify", "/nonexistent", REPO, "--target-branch", "develop"])
        finally:
            mor.verify = old_verify
            if old_env is None:
                os.environ.pop("AI_TASK_GATES_DIR")
            else:
                os.environ["AI_TASK_GATES_DIR"] = old_env
        self.assertEqual(rc, 3)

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

    def test_duplicate_schema_map_key_refused(self):
        with self.assertRaisesRegex(mor.Refused, "duplicated: users"):
            mor.parse_schema_map("const TABLE_SCHEMA = {\n  users: 'dflow',\n  users: 'auth',\n};\n")

    @unittest.skipUnless(sys.platform.startswith("linux"), "runs the extension-less bash gate directly")
    def test_gate_refuses_flag_without_release_target(self):
        out = subprocess.run([str(ROOT / "bin/ai-task-gates"), "check", "--before", "deploy", "--model-only-develop"],
                             cwd=self.repo({}), capture_output=True, text=True)
        self.assertEqual(out.returncode, 3)
        self.assertIn("--model-only-develop applies only", out.stdout + out.stderr)


class Promote(unittest.TestCase):
    """promote/* branch: one commit on develop, sandbox tree minus forbidden deletions."""
    def setup(self, deletions, extra=None, branch="promote/im-x", two_commits=False, sandbox_extra=None):
        d = tempfile.mkdtemp()
        sh(d, "init", "-q", "-b", "develop")
        w = lambda p, c: (pathlib.Path(d, p).parent.mkdir(parents=True, exist_ok=True), pathlib.Path(d, p).write_text(c))
        w("app.js", "1\n"); sh(d, "add", "-A"); sh(d, "commit", "-qm", "base")
        sh(d, "update-ref", "refs/remotes/origin/develop", "HEAD")
        sh(d, "checkout", "-qb", "sandbox-albert")
        files = {"scripts/seed-writer.js": "x\n", "scripts/spike/a.sql": "select 1\n",
                 "tests/unit/writer.test.js": "require('../../scripts/seed-writer');\n",
                 "tests/unit/other.test.js": "require('../../app');\n", "lib.js": "2\n",
                 "tests/unit/commented.test.js": "// require('../../scripts/seed-writer');\nit(\"require('../../scripts/seed-writer')\", () => require('../../app'));\n"}
        files.update(sandbox_extra or {})
        for p, c in files.items():
            w(p, c)
        sh(d, "add", "-A"); sh(d, "commit", "-qm", "sandbox")
        sh(d, "update-ref", "refs/remotes/origin/sandbox-albert", "HEAD")
        sandbox = subprocess.run(["git", "-C", d, "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
        sh(d, "checkout", "-q", "-b", branch, "origin/develop")
        sh(d, "checkout", "origin/sandbox-albert", "--", ".")
        for p in deletions:
            sh(d, "rm", "-q", "-f", p)
        for p, c in (extra or {}).items():
            w(p, c)
        sh(d, "add", "-A"); sh(d, "commit", "-qm", "release")
        if two_commits:
            w("app2.js", "x"); sh(d, "add", "-A"); sh(d, "commit", "-qm", "more")
        return d, sandbox

    def run_promote(self, d, sandbox, build=True):
        def build_fn(repo, sha):
            self.assertEqual(sha, sandbox)
            if not build:
                raise mor.Refused("no SUCCESS sandbox Cloud Build for the exact sandbox-albert head")
            return "b1"
        remote = getattr(self, "remote", None)
        def remote_fn(repo, branch):
            if remote and branch in remote:
                return remote[branch]
            return subprocess.run(["git", "-C", d, "rev-parse", f"refs/remotes/origin/{branch}"],
                                  capture_output=True, text=True).stdout.strip()
        return mor.verify_promote(d, REPO, "develop", build_fn=build_fn, remote_fn=remote_fn)

    def test_passes(self):
        d, sb = self.setup(["scripts/seed-writer.js", "scripts/spike/a.sql", "tests/unit/writer.test.js"])
        ev = self.run_promote(d, sb)
        self.assertEqual(ev["excluded_dependents"], ["tests/unit/writer.test.js"])
        self.assertEqual(ev["sandbox_head"], sb)

    def test_added_or_changed_file_refused(self):
        d, sb = self.setup(["scripts/seed-writer.js"], extra={"lib.js": "changed\n"})
        with self.assertRaisesRegex(mor.Refused, "adds or changes"):
            self.run_promote(d, sb)

    def test_non_forbidden_exclusion_refused(self):
        d, sb = self.setup(["scripts/seed-writer.js", "lib.js"])
        with self.assertRaisesRegex(mor.Refused, "neither lane-forbidden"):
            self.run_promote(d, sb)

    def test_unrelated_test_exclusion_refused(self):
        d, sb = self.setup(["scripts/seed-writer.js", "tests/unit/other.test.js"])
        with self.assertRaisesRegex(mor.Refused, "imports no excluded file"):
            self.run_promote(d, sb)

    def test_two_commits_refused(self):
        d, sb = self.setup(["scripts/seed-writer.js"], two_commits=True)
        with self.assertRaisesRegex(mor.Refused, "exactly one commit"):
            self.run_promote(d, sb)

    def test_branch_name_refused(self):
        d, sb = self.setup(["scripts/seed-writer.js"], branch="release-x")
        with self.assertRaisesRegex(mor.Refused, "promote/"):
            self.run_promote(d, sb)

    def test_no_sandbox_build_refused(self):
        d, sb = self.setup(["scripts/seed-writer.js", "tests/unit/writer.test.js"])
        with self.assertRaisesRegex(mor.Refused, "Cloud Build"):
            self.run_promote(d, sb, build=False)

    def test_main_refused(self):
        d, sb = self.setup(["scripts/seed-writer.js"])
        with self.assertRaisesRegex(mor.Refused, "only for develop"):
            mor.verify_promote(d, REPO, "main", build_fn=lambda r, s: "b", remote_fn=lambda r, b: "")

    def test_computed_require_ignored(self):
        self.assertEqual(mor.code_requires("require('./seed' + x); require('./a')"), ["./a"])

    def test_stale_sandbox_ref_refused(self):
        d, sb = self.setup(["scripts/seed-writer.js"])
        self.remote = {"sandbox-albert": "0" * 40}
        with self.assertRaisesRegex(mor.Refused, "fresh GitHub head"):
            self.run_promote(d, sb)

    def test_commented_require_refused(self):
        d, sb = self.setup(["scripts/seed-writer.js", "tests/unit/commented.test.js"])
        with self.assertRaisesRegex(mor.Refused, "imports no excluded file"):
            self.run_promote(d, sb)

    def test_dependent_importing_surviving_code_refused(self):
        d, sb = self.setup(["scripts/seed-writer.js", "tests/unit/writer.test.js", "tests/unit/mixed.test.js"],
                           sandbox_extra={"tests/unit/mixed.test.js": "require('../../scripts/seed-writer');\nrequire('../../lib');\n"})
        with self.assertRaisesRegex(mor.Refused, "also imports surviving code: tests/unit/mixed.test.js -> lib"):
            self.run_promote(d, sb)

    def test_surviving_file_importing_excluded_refused(self):
        d, sb = self.setup(["scripts/seed-writer.js"])
        with self.assertRaisesRegex(mor.Refused, "surviving file imports an excluded file: tests/unit/writer.test.js"):
            self.run_promote(d, sb)

    def test_template_expression_require_seen(self):
        self.assertEqual(mor.code_requires("const a = `x ${require('./seed')} y`;"), ["./seed"])
        self.assertEqual(mor.code_requires("const a = `require('./no')`;"), [])

    def test_escaped_quote_in_require_refused(self):
        with self.assertRaisesRegex(mor.Refused, "escaped"):
            mor.code_requires("require('./a\\'b')")

    def test_unparseable_unrelated_file_ignored(self):
        regex = "const SQ = /'/g;\nmodule.exports = SQ;\n"
        d, sb = self.setup(["scripts/seed-writer.js", "scripts/spike/a.sql", "tests/unit/writer.test.js"],
                           sandbox_extra={"esc.js": regex})
        self.assertEqual(self.run_promote(d, sb)["excluded_dependents"], ["tests/unit/writer.test.js"])

    def test_parse_refusal_names_file(self):
        bad = "require('../../scripts/seed-writer'); const SQ = /'/g;\n"
        d, sb = self.setup(["scripts/seed-writer.js", "tests/unit/writer.test.js"],
                           sandbox_extra={"tests/unit/esc.test.js": bad})
        with self.assertRaisesRegex(mor.Refused, "tests/unit/esc.test.js: unterminated"):
            self.run_promote(d, sb)

    def test_dependent_loading_json_fixture_passes(self):
        dep = "require('../../scripts/seed-writer');\nrequire('./fixtures/x.json');\n"
        d, sb = self.setup(["scripts/seed-writer.js", "tests/unit/writer.test.js", "tests/unit/fx.test.js"],
                           sandbox_extra={"tests/unit/fx.test.js": dep, "tests/unit/fixtures/x.json": "{}\n"})
        self.assertIn("tests/unit/fx.test.js", self.run_promote(d, sb)["excluded_dependents"])

    def test_non_utf8_output_refused(self):
        with self.assertRaisesRegex(mor.Refused, "not UTF-8"):
            mor.run([sys.executable, "-c", "import sys; sys.stdout.buffer.write(b'\\xff')"])

    def test_relative_targets_reads_exact_blob_and_prefilters(self):
        d, sb = self.setup(["scripts/seed-writer.js", "tests/unit/writer.test.js"],
                           sandbox_extra={"esc.js": "const SQ = /'/g;\n"})
        self.assertEqual(mor.relative_targets(d, sb, "tests/unit/writer.test.js"), ["scripts/seed-writer"])
        self.assertEqual(mor.relative_targets(d, sb, "esc.js", only_if_mentions={"seed-writer"}), [])
        with self.assertRaisesRegex(mor.Refused, r"esc\.js: unterminated"):
            mor.relative_targets(d, sb, "esc.js")

    def test_non_utf8_git_show_names_file_and_operation(self):
        d, _ = self.setup(["scripts/seed-writer.js", "tests/unit/writer.test.js"])
        p = pathlib.Path(d, "tests/unit/bin.test.js")
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(b"require('../../scripts/seed-writer'); // \xff\n")
        sh(d, "add", "tests/unit/bin.test.js")
        sh(d, "commit", "--amend", "--no-edit", "-q")
        head = subprocess.run(["git", "-C", d, "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
        with self.assertRaisesRegex(mor.Refused, r"tests/unit/bin\.test\.js: command output is not UTF-8: git show .*:tests/unit/bin\.test\.js"):
            mor.no_dangling_imports(d, head, ["scripts/seed-writer.js"])

    def test_git_show_missing_path_names_file_and_operation(self):
        d, sb = self.setup(["scripts/seed-writer.js", "tests/unit/writer.test.js"])
        with self.assertRaisesRegex(mor.Refused, r"missing/file\.js: command failed: git show"):
            mor.git_show_text(d, sb, "missing/file.js")


if __name__ == "__main__":
    unittest.main()

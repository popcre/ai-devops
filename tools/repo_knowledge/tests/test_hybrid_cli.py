"""CLI wiring tests for the local hybrid repository index."""
import contextlib
import hashlib
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from unittest import mock

import numpy as np

from tools.repo_knowledge import context, hybrid_index
from tools.repo_knowledge.tests.test_hybrid_index import _decision


class FakeEmbedder:
    model_id = hybrid_index.MODEL_ID
    dim = hybrid_index.EMBED_DIM

    def __init__(self):
        self.calls = 0

    def embed(self, texts):
        self.calls += 1
        vectors = np.zeros((len(texts), self.dim), dtype=np.float32)
        for row, text in enumerate(texts):
            tokens = set(text.casefold().split())
            mapped = [{"fabric": "textile", "cloth": "textile"}.get(token, token) for token in tokens]
            for token in mapped:
                slot = int(hashlib.sha256(token.encode()).hexdigest()[:8], 16) % self.dim
                vectors[row, slot] += 4.0 if token == "textile" else 0.5
            norm = np.linalg.norm(vectors[row])
            if norm:
                vectors[row] /= norm
        return vectors


class HybridCliTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name)
        self.local = self.base / "localappdata"
        self.home = self.base / "home"
        self.local.mkdir()
        self.home.mkdir()
        self.env = mock.patch.dict(os.environ, {"LOCALAPPDATA": str(self.local)}, clear=False)
        self.env.start()
        self.addCleanup(self.env.stop)
        self.home_patch = mock.patch.object(Path, "home", return_value=self.home)
        self.home_patch.start()
        self.addCleanup(self.home_patch.stop)
        self.roots = {}
        self.embedder = FakeEmbedder()

    def make_repo(self, key, body="The shuttle routes yarn through the textile sequence."):
        root = self.base / key
        root.mkdir()
        origin = {
            "popcrm-web": "https://github.com/u2giants/popcrm-web",
            "popdam3": "https://github.com/u2giants/popdam3",
            "shared-db": "https://github.com/popcre/shared-db",
        }[key]
        subprocess.run(["git", "init", "-q", str(root)], check=True)
        subprocess.run(["git", "-C", str(root), "remote", "add", "origin", origin], check=True)
        subprocess.run(["git", "-C", str(root), "config", "user.name", "Test"], check=True)
        subprocess.run(["git", "-C", str(root), "config", "user.email", "test@example.com"], check=True)
        doc = root / "docs" / "textile-guide.md"
        doc.parent.mkdir()
        doc.write_text("# Textile dispatch\n\n" + body + "\n", encoding="utf-8")
        if key == "shared-db":
            rules = doc.parent / "decisions" / "rules.md"
            rules.parent.mkdir()
            rules.write_text(
                "---\nsummary: Company policy\nkind: decision\nstatus: current\nread-when: Testing\n---\n"
                "# Approval\n" + _decision("shared-db.policy", "Approval") + "\n", encoding="utf-8")
        subprocess.run(["git", "-C", str(root), "add", "docs"], check=True)
        subprocess.run(["git", "-C", str(root), "commit", "-qm", "fixture"], check=True)
        self.roots[key] = root
        return root

    @staticmethod
    def head(root, key):
        sha = subprocess.check_output(["git", "-C", str(root), "rev-parse", "HEAD"], text=True).strip()
        return key, sha, hybrid_index.catalog.identity(root)[1]

    def official_head(self, root, key=None):
        actual = hybrid_index.catalog.identity(root)[0]
        if key is not None:
            self.assertEqual(key, actual)
        return self.head(root, actual)

    def call_cli(self, args, stdin=""):
        import importlib.util
        from importlib.machinery import SourceFileLoader
        script = Path(__file__).resolve().parents[3] / "bin" / "ai-kb"
        loader = SourceFileLoader("ai_kb_cli_test", str(script))
        spec = importlib.util.spec_from_loader("ai_kb_cli_test", loader)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        output = io.StringIO()
        fake_stdin = type("Input", (), {"buffer": io.BytesIO(stdin.encode("utf-8"))})()
        with mock.patch.object(sys, "argv", [str(script), *args]), \
                mock.patch.object(sys, "stdin", fake_stdin), redirect_stdout(output):
            module.main()
        return json.loads(output.getvalue())

    def test_hybrid_default_brief_finds_semantic_only_card(self):
        app = self.make_repo("popcrm-web")
        shared = self.make_repo("shared-db", "The company textile sequence governs the shuttle.")
        with mock.patch.object(hybrid_index, "official_repo_head", side_effect=self.official_head), \
                mock.patch.object(hybrid_index, "load_offline_embedder", return_value=self.embedder):
            hybrid_index.build_index(app)
            hybrid_index.build_index(shared)
        previous = Path.cwd()
        os.chdir(app)
        try:
            with mock.patch.object(context, "official_head", side_effect=lambda root, key: (self.head(root, key)[1], self.head(root, key)[2])), \
                    mock.patch.object(hybrid_index, "load_offline_embedder", return_value=self.embedder):
                result = self.call_cli(["brief", "--repo", str(app), "--shared", str(shared)], stdin="fabric")
        finally:
            os.chdir(previous)
        self.assertEqual("hybrid", result["mode"])
        self.assertNotIn("query", result)
        self.assertEqual("matched", result["status"], result)
        self.assertIn("docs/textile-guide.md", [hit["rel_path"] for hit in result["hits"]])

    def test_explicit_direct_brief_does_not_call_hybrid(self):
        app = self.make_repo("popcrm-web")
        previous = Path.cwd()
        os.chdir(app)
        try:
            with mock.patch.object(context, "_resolve_phase_one", return_value={"status": "matched"}) as direct, \
                    mock.patch.object(hybrid_index, "hybrid_resolve", side_effect=AssertionError("hybrid called")):
                result = self.call_cli(["brief", "--repo", str(app), "--engine", "direct"], stdin="fabric")
        finally:
            os.chdir(previous)
        self.assertEqual("matched", result["status"])
        direct.assert_called_once_with(app, "fabric", [], "direct", False, None)

    def test_reviewer_context_and_brief_are_direct_only(self):
        app = self.make_repo("popcrm-web")
        with mock.patch.object(context, "_resolve_phase_one", return_value={"status": "matched"}) as direct, \
                mock.patch.object(hybrid_index, "hybrid_resolve", side_effect=AssertionError("hybrid called")):
            self.assertEqual("matched", context.resolve(app, "buyer", reviewer=True)["status"])
            direct.assert_called_with(app, "buyer", (), "direct", True, None)
            previous = Path.cwd()
            os.chdir(app)
            try:
                result = self.call_cli(["brief", "--repo", str(app), "--reviewer"], stdin="buyer")
            finally:
                os.chdir(previous)
        self.assertEqual("matched", result["status"])
        self.assertEqual((app, "buyer", [], "direct", True, None), direct.call_args.args)

    def test_index_build_and_incremental_skip_never_downloads(self):
        repo = self.make_repo("popcrm-web")
        with mock.patch.object(hybrid_index, "official_repo_head", side_effect=self.official_head), \
                mock.patch.object(hybrid_index, "load_offline_embedder", return_value=self.embedder), \
                mock.patch.object(hybrid_index, "download_model", side_effect=AssertionError("download called")):
            first = self.call_cli(["index", "--repo", str(repo)])
            self.assertEqual("built", first["results"][0]["status"])
            count = self.embedder.calls
            second = self.call_cli(["index", "--repo", str(repo), "--incremental"])
        self.assertEqual("up-to-date", second["results"][0]["status"])
        self.assertEqual(count, self.embedder.calls)

    def test_simultaneous_builds_share_one_result(self):
        repo = self.make_repo("popcrm-web")
        real = hybrid_index.build_index

        def finished_by_the_build_ahead(wait=0, pause=0):
            @contextlib.contextmanager
            def lock():
                real(repo)
                yield True
            return lock()

        with mock.patch.object(hybrid_index, "official_repo_head", side_effect=self.official_head), \
                mock.patch.object(hybrid_index, "load_offline_embedder", return_value=self.embedder), \
                mock.patch.object(hybrid_index, "one_builder", side_effect=finished_by_the_build_ahead), \
                mock.patch.object(hybrid_index, "build_index", side_effect=AssertionError("built twice")):
            waited = self.call_cli(["index", "--repo", str(repo), "--incremental"])
        self.assertEqual("up-to-date", waited["results"][0]["status"])

    def test_only_one_build_holds_the_computer(self):
        with hybrid_index.one_builder() as first:
            self.assertTrue(first)
            with hybrid_index.one_builder(wait=0, pause=0) as second:
                self.assertFalse(second)
        with hybrid_index.one_builder(wait=0) as after:
            self.assertTrue(after)

    def test_index_all_discovers_nested_and_prefers_canonical(self):
        base = self.make_repo("popcrm-web")
        nested_dir = self.base / "dflow_plm" / "designflow-backend"
        nested_dir.mkdir(parents=True)
        subprocess.run(["git", "init", "-q", str(nested_dir)], check=True)
        subprocess.run(["git", "-C", str(nested_dir), "remote", "add", "origin", "https://github.com/popcre/designflow-backend"], check=True)
        subprocess.run(["git", "-C", str(nested_dir), "config", "user.name", "Test"], check=True)
        subprocess.run(["git", "-C", str(nested_dir), "config", "user.email", "test@example.com"], check=True)
        doc = nested_dir / "docs" / "backend-guide.md"
        doc.parent.mkdir()
        doc.write_text("# Backend\n\nService route notes.\n", encoding="utf-8")
        subprocess.run(["git", "-C", str(nested_dir), "add", "docs"], check=True)
        subprocess.run(["git", "-C", str(nested_dir), "commit", "-qm", "fixture"], check=True)
        (self.base / "not-a-repo").mkdir()
        wt_dir = self.base / "popcrm-web-wt"
        wt_dir.mkdir()
        (wt_dir / ".git").write_text("gitdir: nowhere\n", encoding="utf-8")
        with mock.patch.object(hybrid_index, "official_repo_head", side_effect=self.official_head), \
                mock.patch.object(hybrid_index, "load_offline_embedder", return_value=self.embedder):
            result = self.call_cli(["index", "--repo", str(base), "--all"])
        found = {entry["repo"]: entry["status"] for entry in result["results"]}
        self.assertEqual({"designflow-backend": "built", "popcrm-web": "built"}, found)

    def test_search_single_repo_and_multi_repo_revocation(self):
        app = self.make_repo("popcrm-web")
        denied = self.make_repo("popdam3", "The textile sequence is used for artwork.")
        missing = self.base / "does-not-exist"
        with mock.patch.object(hybrid_index, "official_repo_head", side_effect=self.official_head), \
                mock.patch.object(hybrid_index, "load_offline_embedder", return_value=self.embedder):
            hybrid_index.build_index(app)
            hybrid_index.build_index(denied)
            single = self.call_cli(["search", "--repo", str(app), "--query", "fabric"])
            self.assertTrue(any(hit["rel_path"] == "docs/textile-guide.md" for hit in single["hits"]))

            def revoked(root, key=None):
                actual = hybrid_index.catalog.identity(root)[0]
                if actual == "popdam3":
                    raise PermissionError("revoked")
                return self.official_head(root, key)

            with mock.patch.object(hybrid_index, "official_repo_head", side_effect=revoked):
                multi = self.call_cli(["search", "--repos", str(app), str(denied), str(missing), "--query", "fabric"])
        self.assertIn("popdam3", multi["denied_repos"])
        self.assertIn(str(missing.resolve(strict=False)), multi["denied_repos"])
        self.assertTrue(any(hit.get("repo") == "popcrm-web" for hit in multi.get("hits", [])))
        self.assertFalse(any(hit.get("repo") == "popdam3" for hit in multi.get("hits", [])))

    def test_embedder_failure_falls_back_to_bounded_direct_result(self):
        app = self.make_repo("popcrm-web")
        shared = self.make_repo("shared-db")
        with mock.patch.object(context, "official_head", side_effect=lambda root, key: (self.head(root, key)[1], self.head(root, key)[2])), \
                mock.patch.object(hybrid_index, "load_offline_embedder", side_effect=hybrid_index.EmbedderUnavailableError("missing")), \
                mock.patch.object(context, "_resolve_phase_one", side_effect=AssertionError("unfiltered retry")):
            result = context.resolve(app, "Approval", shared=shared)
            self.assertEqual("incomplete", context.resolve(app, "fabric", shared=shared)["status"])
        self.assertEqual("matched", result["status"], result)
        self.assertEqual("direct-fallback", result["mode"])
        self.assertTrue(result["warning"])
        self.assertLessEqual(len(json.dumps(result, ensure_ascii=False).encode("utf-8")), 6144)
        self.assertEqual(["shared-db.policy"], [row["id"] for row in result["decisions"]])

    def test_missing_company_decisions_withholds_matches(self):
        app = self.make_repo("popcrm-web")
        shared = self.make_repo("shared-db")
        with mock.patch.object(context, "official_head", side_effect=lambda root, key: self.head(root, key)[1:]), \
                mock.patch.object(hybrid_index, "load_offline_embedder", return_value=self.embedder), \
                mock.patch.object(hybrid_index, "_load_official_decisions", return_value=[]), \
                mock.patch.object(context, "_resolve_phase_one", side_effect=AssertionError("unfiltered retry")):
            for indexed in (False, True):
                if indexed:
                    for root in (app, shared):
                        hybrid_index.build_index(root, official_head_fn=self.official_head)
                result = context.resolve(app, "textile", shared=shared)
                self.assertEqual("incomplete", result["status"])
                self.assertEqual([], result["hits"])
                self.assertIn("Company topics unavailable", result["questions"][0])


if __name__ == "__main__":
    unittest.main()

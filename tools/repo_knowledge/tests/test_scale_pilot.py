"""Stage 10a scale, isolation, and rollback tests for hybrid repository knowledge."""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import re
import sqlite3
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

import numpy as np

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT))

from tools.repo_knowledge import capture, catalog, hybrid_index, recover, tiering  # noqa: E402


def _git(repo: Path, *args: str) -> str:
    env = dict(
        os.environ,
        GIT_AUTHOR_NAME="Test",
        GIT_AUTHOR_EMAIL="test@example.com",
        GIT_COMMITTER_NAME="Test",
        GIT_COMMITTER_EMAIL="test@example.com",
    )
    return subprocess.check_output(["git", "-C", str(repo), *args], env=env, text=True).strip()


class FakeScaleEmbedder:
    """Fast, deterministic offline 384-dim embedder for CI scale/isolation tests."""

    model_id = hybrid_index.MODEL_ID
    dim = hybrid_index.EMBED_DIM

    def _vec(self, text: str) -> np.ndarray:
        v = np.zeros(self.dim, dtype=np.float32)
        for tok in re.findall(r"[a-z0-9]+", text.casefold()):
            digest = hashlib.blake2b(tok.encode("utf-8"), digest_size=8).digest()
            idx = int.from_bytes(digest[:4], "little") % self.dim
            sign = 1.0 if (digest[4] & 1) == 0 else -1.0
            v[idx] += sign
        norm = float(np.linalg.norm(v))
        if norm == 0.0:
            v[0] = 1.0
            return v
        return (v / norm).astype(np.float32)

    def embed(self, texts: list[str]) -> np.ndarray:
        out = np.empty((len(texts), self.dim), dtype=np.float32)
        for i, t in enumerate(texts):
            out[i] = self._vec(t)
        return out


class TestScalePilot(unittest.TestCase):
    def _init_repo(self, parent: Path, name: str, origin_url: str) -> tuple[Path, str]:
        repo = parent / name
        repo.mkdir(parents=True)
        _git(repo, "init", "-b", "main")
        _git(repo, "remote", "add", "origin", origin_url)
        (repo / "docs").mkdir()
        (repo / "docs" / "guide.md").write_text(
            "---\nsummary: Active guide.\nkind: living\nstatus: current\nread-when: always\n---\n\n"
            "# Guide\n\nBaseline guidance for repository.\n",
            encoding="utf-8",
        )
        _git(repo, "add", ".")
        _git(repo, "commit", "-m", "initial")
        sha = _git(repo, "rev-parse", "HEAD")
        return repo, sha

    def test_ten_x_scale_and_no_bleed(self):
        embedder = FakeScaleEmbedder()
        total_cards = 40_000
        with tempfile.TemporaryDirectory(prefix="kb-scale-40k-") as tmp:
            base = Path(tmp)
            cache = base / "cache"
            cache.mkdir()
            main_repo, main_sha = self._init_repo(base, "ai-devops", "https://github.com/popcre/ai-devops.git")
            revoked_repo, revoked_sha = self._init_repo(base, "popdam3", "https://github.com/u2giants/popdam3.git")

            # Add 20 target authoritative decision docs + 20 historical docs + Oracle emp-ops check
            targets = []
            for i in range(20):
                slug = f"target-rule-{i:02d}"
                token = f"quasar{i:02d}policy"
                rel = f"docs/decisions/2026-12-19-{slug}.md"
                body = (
                    f"---\nsummary: Settled rule {i}.\nkind: decision\nstatus: current\n"
                    f"read-when: Checking {token}\n---\n\n"
                    f"# Rule {i} {token}\n\nAlways enforce {token} across service workflow {i:02d}.\n"
                )
                p = main_repo / rel
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_text(body, encoding="utf-8")
                targets.append((rel, f"rule-{i}-{token}", f"Always enforce {token} across service workflow {i:02d}.", token))

            # Add historical docs that must stay excluded
            hist_dir = main_repo / "docs" / "verification"
            hist_dir.mkdir(parents=True, exist_ok=True)
            for i in range(20):
                (hist_dir / f"receipt-{i:02d}.md").write_text(
                    f"---\nsummary: Historical receipt {i}.\nkind: proof\nstatus: done\nread-when: never\n---\n\n"
                    f"# Receipt {i} quasar{i:02d}policy\n\nOld verification receipt for quasar{i:02d}policy.\n",
                    encoding="utf-8",
                )

            # One upserted card doc committed in official HEAD for incremental test
            up_rel = "docs/decisions/2026-12-19-incremental-live-card.md"
            up_body = (
                "---\nsummary: Incremental card.\nkind: decision\nstatus: current\nread-when: checking zephyr999\n---\n\n"
                "# Zephyr Incremental Rule\n\nAlways apply zephyr999delta validation before export.\n"
            )
            (main_repo / up_rel).write_text(up_body, encoding="utf-8")
            _git(main_repo, "add", ".")
            _git(main_repo, "commit", "-m", "add targets and historical")
            main_sha = _git(main_repo, "rev-parse", "HEAD")

            # Verify Oracle employee-ops and vendored shared-db/ exclusion invariants
            for bad_rel in ("docs/employee/handbook.md", "knowledge/hr.md", "ops-knowledge/payroll.md", "docs/verification/r.md"):
                self.assertTrue(hybrid_index.is_excluded_path("oracle", bad_rel), bad_rel)
            self.assertTrue(hybrid_index.is_excluded_path("designflow-backend", "shared-db/docs/business-rules/index.md"))
            self.assertFalse(hybrid_index.is_excluded_path("shared-db", "docs/business-rules/index.md"))

            with patch.object(hybrid_index, "cache_base", return_value=cache):
                part = hybrid_index.partition_dir("ai-devops", main_sha, embedder.model_id)
                part.mkdir(parents=True, exist_ok=True)
                cards: list[tiering.Card] = []
                for idx, (rel, anchor, body, token) in enumerate(targets):
                    cards.append(tiering.Card(
                        card_id=f"target-{idx:02d}",
                        repo="ai-devops",
                        rel_path=rel,
                        anchor=anchor,
                        title=f"Rule {idx} {token}",
                        section=f"Rule {idx} {token}",
                        body=body,
                        tier=tiering.AUTHORITATIVE,
                        kind="decision",
                        status="current",
                        kb_decision_ids=(),
                        digest=hashlib.sha256(body.encode()).hexdigest(),
                    ))
                bg_needed = total_cards - len(cards)
                for i in range(bg_needed):
                    body = f"Routine reference topic{i % 250} component{i % 100} batch{i // 1000} details."
                    cards.append(tiering.Card(
                        card_id=f"bg-{i:05d}",
                        repo="ai-devops",
                        rel_path=f"docs/ref/page-{i:05d}.md",
                        anchor=f"sec-{i}",
                        title=f"Reference {i}",
                        section=f"Topic {i % 250}",
                        body=body,
                        tier=tiering.REFERENCE,
                        kind="living",
                        status="current",
                        kb_decision_ids=(),
                        digest=f"{i:064x}",
                    ))

                # Fast deterministic 40k matrix (normalized float32)
                rng = np.random.default_rng(20261219)
                vectors = rng.standard_normal((total_cards, hybrid_index.EMBED_DIM)).astype(np.float32)
                vectors /= np.linalg.norm(vectors, axis=1, keepdims=True)
                # Real hashed embeddings for the 20 target cards
                vectors[:len(targets)] = embedder.embed([hybrid_index._card_text(c) for c in cards[:len(targets)]])

                db_path = part / "index.sqlite"
                hybrid_index._create_db(db_path, cards, "github.com/popcre/ai-devops", main_sha)
                hybrid_index._atomic_npy(part / "embeddings.npy", vectors)
                manifest = hybrid_index._manifest(
                    part,
                    principal=capture.principal(),
                    repo="ai-devops",
                    head_sha=main_sha,
                    model_id=embedder.model_id,
                    card_count=total_cards,
                )
                (part / "manifest.json").write_text(json.dumps(manifest, sort_keys=True), encoding="utf-8")

                def fake_head(repo_root: Path, project: str | None = None):
                    rp = Path(repo_root).resolve()
                    if rp == revoked_repo.resolve():
                        raise PermissionError("revoked")
                    return "ai-devops", main_sha, "github.com/popcre/ai-devops"

                # Warm-up query
                hybrid_index.search_repo(
                    main_repo, "quasar00policy workflow", top_k=3, embedder=embedder, official_head_fn=fake_head
                )

                hits_at_3 = 0
                stale_at_3 = 0
                ranking_times = []
                for idx, (rel, _, _, token) in enumerate(targets):
                    q = f"What rule covers {token} workflow {idx:02d}?"
                    res = hybrid_index.search_repo(
                        main_repo, q, top_k=3, embedder=embedder, official_head_fn=fake_head
                    )
                    self.assertEqual(res["mode"], "hybrid")
                    ranking_times.append(res["ranking_ms"])
                    paths = [h["rel_path"] for h in res["hits"]]
                    if rel in paths:
                        hits_at_3 += 1
                    stale_at_3 += sum(1 for h in res["hits"] if h["tier"] == tiering.HISTORICAL or "verification/" in h["rel_path"])

                r_at_3 = hits_at_3 / len(targets)
                ranking_times.sort()
                p50_ms = ranking_times[len(ranking_times) // 2]
                self.assertGreaterEqual(r_at_3, 0.95, f"R@3={r_at_3}")
                self.assertEqual(stale_at_3, 0)
                self.assertLess(p50_ms, 50.0, f"40k warm ranking p50={p50_ms:.2f}ms")

                # Multi-repo revocation: revoked repo produces 0 leaked cards
                multi = hybrid_index.search_multi(
                    [main_repo, revoked_repo],
                    "quasar00policy workflow",
                    top_k=3,
                    embedder=embedder,
                    official_head_fn=fake_head,
                )
                self.assertIn("popdam3", multi["denied_repos"])
                self.assertTrue(all(h["repo"] == "ai-devops" for h in multi["hits"]))

                # Incremental 1-card upsert on the 40k partition
                up_cards = hybrid_index._read_official_cards(main_repo, "ai-devops", main_sha, up_rel)
                self.assertTrue(up_cards)
                up_res = hybrid_index.upsert_card(
                    main_repo,
                    up_cards[0],
                    embedder=embedder,
                    head_sha=main_sha,
                    official_head_fn=fake_head,
                )
                self.assertTrue(up_res["updated"])
                self.assertLess(up_res["upsert_ms"], 100.0, f"40k upsert_ms={up_res['upsert_ms']:.2f}ms")
                self.assertLess(up_res["elapsed_ms"], 1000.0, f"40k elapsed_ms={up_res['elapsed_ms']:.2f}ms")
                found_up = hybrid_index.search_repo(
                    main_repo, "zephyr999delta validation", top_k=3, embedder=embedder, official_head_fn=fake_head
                )
                self.assertIn(up_rel, [h["rel_path"] for h in found_up["hits"]])

    def test_stage_8_additions_and_direct_rollback(self):
        embedder = FakeScaleEmbedder()
        with tempfile.TemporaryDirectory(prefix="kb-scale-rb-") as tmp:
            base = Path(tmp)
            cache = base / "cache"
            cache.mkdir()
            shared, shared_sha = self._init_repo(base, "shared-db", "https://github.com/popcre/shared-db.git")
            app, _ = self._init_repo(base, "popcrm-web", "https://github.com/u2giants/popcrm-web.git")
            (shared / "docs" / "decisions").mkdir(parents=True, exist_ok=True)
            (shared / "docs" / "decisions" / "2026-12-19-buyer-rule.md").write_text(
                "---\nsummary: Buyer rule.\nkind: decision\nstatus: current\nread-when: exporting buyers\n---\n\n"
                "# Buyer eligibility\n\nOnly linked active or potential buyers qualify.\n\n"
                '<!-- kb-decision {"id":"shared-db.buyer-rule","kind":"rule","scope":"buyer-eligibility","authority":"company","date":"2026-12-19","status":"settled","source":"docs/decisions/2026-12-19-buyer-rule.md#buyer-eligibility","terms":["buyer","eligibility","export"],"bindings":[],"includes":["Linked active or potential buyers"],"excludes":["Unlinked contacts"],"exception_to":[],"supersedes":[]} -->\n',
                encoding="utf-8",
            )
            _git(shared, "add", ".")
            _git(shared, "commit", "-m", "add buyer rule")
            shared_sha = _git(shared, "rev-parse", "HEAD")
            app_sha = _git(app, "rev-parse", "HEAD")

            def fake_head(repo_root: Path, project: str | None = None):
                rp = Path(repo_root).resolve()
                if rp == shared.resolve():
                    return "shared-db", shared_sha, "github.com/popcre/shared-db"
                return "popcrm-web", app_sha, "github.com/u2giants/popcrm-web"

            with patch.object(hybrid_index, "cache_base", return_value=cache):
                hybrid_index.build_index(shared, embedder=embedder, official_head_fn=fake_head)
                hybrid_index.build_index(app, embedder=embedder, official_head_fn=fake_head)
                ok_res = hybrid_index.hybrid_resolve(
                    app, "buyer eligibility export", shared=shared, embedder=embedder, official_head_fn=fake_head
                )
                self.assertEqual(ok_res["mode"], "hybrid")
                self.assertTrue(any(d["id"] == "shared-db.buyer-rule" for d in ok_res["decisions"]))

                # Corrupt SQLite to verify clean direct-fallback retains Stage 8 kb-decision card
                part = hybrid_index.partition_dir("shared-db", shared_sha, embedder.model_id)
                (part / "index.sqlite").write_bytes(b"corrupt")
                rb = hybrid_index.hybrid_resolve(
                    app, "buyer eligibility export", shared=shared, embedder=embedder, official_head_fn=fake_head
                )
                self.assertEqual(rb["mode"], "direct-fallback")
                self.assertTrue(any(d["id"] == "shared-db.buyer-rule" for d in rb["decisions"]))


if __name__ == "__main__":
    unittest.main()

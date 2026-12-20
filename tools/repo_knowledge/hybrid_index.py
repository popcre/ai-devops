"""Permission-partitioned, offline hybrid retrieval for repository knowledge."""
from __future__ import annotations

from datetime import datetime, timezone
from contextlib import closing
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sqlite3
import stat
import subprocess
import tempfile
import time
from typing import Protocol

try:
    import numpy as np
except ImportError:
    np = None

from tools.repo_knowledge import capture, catalog, context, retrieve, tiering

MODEL_ID = "BAAI/bge-small-en-v1.5"
EMBED_DIM = 384
POLICY_VERSION = 2  # Older partitions may contain unverified upserts.
EMBED_BATCH_SIZE = 16
MAX_TOKENS = 512
MIN_SEMANTIC_SIMILARITY = 0.6
RRF_K = 40
BM25_WEIGHT = 1.0
SEMANTIC_WEIGHT = 1.35
AUTHORITATIVE_BOOST = 1.85
DEMOTED_REFERENCE_MULTIPLIER = 0.65
DEFAULT_BUDGET_BYTES = 6144
INDEXABLE_REPOS = frozenset({
    "shared-db", "poppim-web", "popcrm-web", "popdam3", "oracle", "ai-devops",
    "designflow-item-master", "designflow-backend", "designflow-frontend",
    "designflow-tracking", "designflow-bff", "designflow-data-syncing",
})
_SHA = re.compile(r"[0-9a-f]{40}\Z")
_DEMOTED = re.compile(r"bake-off|bakeoff|migration[-_ ]note", re.I)


class EmbedderUnavailableError(RuntimeError):
    """No provisioned local embedding runtime/model is available."""


class IndexCorruptError(ValueError):
    """An index failed its identity, schema, or checksum verification."""


class Embedder(Protocol):
    model_id: str
    dim: int

    def embed(self, texts: list[str]) -> np.ndarray: ...


def is_excluded_path(repo_key: str, rel_path: str) -> bool:
    norm = tiering.normalize_rel_path(rel_path)
    low = norm.casefold()
    if tiering.classify_document(norm) == tiering.HISTORICAL:
        return True
    if repo_key == "oracle":
        return low.startswith(("knowledge/", "employee/", "ops-knowledge/", "oracle-employee/",
                               "staff-kb/", "data/employee/", "docs/employee/",
                               "docs/operations-kb/"))
    return False


def _private_tree(path: Path) -> None:
    """Reject links, reparse points, VCS directories and synced ancestors."""
    sync = re.compile(r"dropbox|onedrive|icloud|seafile", re.I)
    for item in (path, *path.parents):
        try:
            info = item.lstat()
        except FileNotFoundError:
            info = None
        if item.is_symlink() or (info and getattr(info, "st_file_attributes", 0)
                                 & getattr(stat, "FILE_ATTRIBUTE_REPARSE_POINT", 0x400)):
            raise ValueError("unsafe linked cache path")
        if item.name.casefold() == ".git" or sync.search(item.name):
            raise ValueError("cache path is inside a prohibited location")


def _secure_directory(path: Path) -> None:
    _private_tree(path)
    path.mkdir(mode=0o700, parents=True, exist_ok=True)
    _private_tree(path)
    if os.name == "nt":
        subprocess.run(["icacls", str(path), "/inheritance:r", "/grant:r",
                        "*" + capture.principal() + ":(OI)(CI)F"], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, timeout=15)
    else:
        path.chmod(0o700)
        info = path.stat()
        if info.st_uid != os.getuid() or info.st_mode & 0o077:
            raise ValueError("cache directory is not private")


def cache_base() -> Path:
    if os.name == "nt":
        local = os.environ.get("LOCALAPPDATA")
        if not local:
            raise ValueError("LOCALAPPDATA is required for the private index")
        base = Path(local) / "pop-repo-knowledge" / "hybrid"
    else:
        base = Path.home() / ".cache" / "pop-repo-knowledge" / "hybrid"
    _secure_directory(base.parent)
    _secure_directory(base)
    return base


def _model_slug(model_id: str) -> str:
    if not isinstance(model_id, str) or not re.fullmatch(r"[A-Za-z0-9._/-]{1,160}", model_id):
        raise ValueError("invalid model id")
    return model_id.replace("/", "--")


def _principal_hash(principal: str) -> str:
    return hashlib.sha256(principal.encode("utf-8")).hexdigest()


def partition_dir(repo_key: str, head_sha: str, model_id: str = MODEL_ID) -> Path:
    if repo_key not in INDEXABLE_REPOS or not isinstance(head_sha, str) or not _SHA.fullmatch(head_sha):
        raise ValueError("invalid repository or verified revision")
    principal = capture.principal()
    return (cache_base() / _principal_hash(principal) / f"v{POLICY_VERSION}" / repo_key /
            head_sha / _model_slug(model_id))


def _atomic_write(path: Path, data: bytes) -> None:
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    _private_tree(path.parent)
    with tempfile.NamedTemporaryFile(dir=path.parent, prefix="." + path.name + ".", delete=False) as f:
        temp = Path(f.name)
        try:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        except BaseException:
            temp.unlink(missing_ok=True)
            raise
    try:
        if os.name != "nt":
            temp.chmod(0o600)
        os.replace(temp, path)
    finally:
        temp.unlink(missing_ok=True)


def _sha_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def _atomic_npy(path: Path, vectors: np.ndarray) -> None:
    with tempfile.NamedTemporaryFile(dir=path.parent, prefix=".embeddings.", suffix=".npy", delete=False) as f:
        temp = Path(f.name)
        try:
            np.save(f, np.asarray(vectors, dtype=np.float32), allow_pickle=False)
            f.flush()
            os.fsync(f.fileno())
        except BaseException:
            temp.unlink(missing_ok=True)
            raise
    try:
        if os.name != "nt":
            temp.chmod(0o600)
        os.replace(temp, path)
    finally:
        temp.unlink(missing_ok=True)


def _manifest(part: Path, *, principal: str, repo: str, head_sha: str,
              model_id: str, card_count: int) -> dict:
    return {
        "schema_version": 1, "principal": principal, "policy_version": POLICY_VERSION,
        "repo": repo, "head_sha": head_sha, "model_id": model_id,
        "embed_dim": EMBED_DIM, "card_count": card_count,
        "sqlite_sha256": _sha_file(part / "index.sqlite"),
        "embeddings_sha256": _sha_file(part / "embeddings.npy"),
        "built_at": datetime.now(timezone.utc).isoformat(),
    }


def _verify(part: Path, repo: str, head_sha: str, model_id: str) -> tuple[dict, np.ndarray]:
    try:
        _private_tree(part)
        for name in ("index.sqlite", "embeddings.npy", "manifest.json"):
            path = part / name
            info = path.lstat()
            if path.is_symlink() or not path.is_file() or getattr(info, "st_nlink", 1) != 1:
                raise IndexCorruptError("invalid index file")
        manifest = json.loads((part / "manifest.json").read_text(encoding="utf-8"))
        expected = {"principal": capture.principal(), "policy_version": POLICY_VERSION,
                    "repo": repo, "head_sha": head_sha, "model_id": model_id,
                    "schema_version": 1, "embed_dim": EMBED_DIM}
        if not isinstance(manifest, dict) or any(manifest.get(k) != v for k, v in expected.items()):
            raise IndexCorruptError("index identity mismatch")
        if (manifest.get("sqlite_sha256") != _sha_file(part / "index.sqlite")
                or manifest.get("embeddings_sha256") != _sha_file(part / "embeddings.npy")):
            raise IndexCorruptError("index checksum mismatch")
        vectors = np.load(part / "embeddings.npy", allow_pickle=False)
        if (vectors.dtype != np.float32 or vectors.ndim != 2 or vectors.shape[1] != EMBED_DIM
                or vectors.shape[0] != manifest.get("card_count")
                or not np.isfinite(vectors).all()):
            raise IndexCorruptError("invalid embedding matrix")
        if vectors.size and not np.allclose(np.linalg.norm(vectors, axis=1), 1.0, atol=1e-4):
            raise IndexCorruptError("unnormalized embedding matrix")
        # Force SQLite to parse its schema and FTS index on every verified read.
        with closing(sqlite3.connect(f"file:{(part / 'index.sqlite').as_posix()}?mode=ro", uri=True)) as db:
            count = db.execute("SELECT count(*) FROM cards_meta").fetchone()[0]
            db.execute("SELECT count(*) FROM cards_fts").fetchone()
        if count != manifest["card_count"]:
            raise IndexCorruptError("SQLite/card count mismatch")
        return manifest, vectors
    except IndexCorruptError:
        raise
    except Exception as exc:
        raise IndexCorruptError("malformed or unreadable index") from exc


def _validated_vectors(embedder: Embedder, texts: list[str]) -> np.ndarray:
    if np is None:
        raise EmbedderUnavailableError("NumPy is unavailable")
    if getattr(embedder, "model_id", None) != MODEL_ID or getattr(embedder, "dim", None) != EMBED_DIM:
        raise EmbedderUnavailableError("embedder model or dimension mismatch")
    try:
        values = np.asarray(embedder.embed(texts))
    except Exception as exc:
        raise EmbedderUnavailableError("local embedding runtime failed") from exc
    if (values.dtype != np.float32 or values.shape != (len(texts), EMBED_DIM)
            or not np.isfinite(values).all()):
        raise EmbedderUnavailableError("embedder returned invalid vectors")
    norms = np.linalg.norm(values, axis=1)
    if len(norms) and (np.any(norms == 0) or not np.allclose(norms, 1.0, atol=1e-4)):
        raise EmbedderUnavailableError("embedder vectors must be L2 normalized")
    return values


def load_offline_embedder(model_id: str = MODEL_ID, model_dir: Path | None = None) -> Embedder:
    if np is None:
        raise EmbedderUnavailableError("NumPy is unavailable")
    if model_id != MODEL_ID:
        raise EmbedderUnavailableError("unsupported embedding model")
    folder = Path(model_dir) if model_dir else cache_base().parent / "models" / _model_slug(model_id)
    onnx = folder / "model.onnx"
    tokenizer_file = folder / "tokenizer.json"
    if onnx.is_file() and tokenizer_file.is_file():
        _secure_directory(folder)
        try:
            import onnxruntime as ort
            from tokenizers import Tokenizer
            tokenizer = Tokenizer.from_file(str(tokenizer_file))
            tokenizer.enable_truncation(max_length=MAX_TOKENS)
            session = ort.InferenceSession(str(onnx), providers=["CPUExecutionProvider"])
            if "CPUExecutionProvider" not in session.get_providers():
                raise RuntimeError("CPU provider unavailable")

            class OnnxEmbedder:
                dim = EMBED_DIM
                model_id = MODEL_ID

                def embed(self, texts):
                    enc = tokenizer.encode_batch(texts)
                    width = max((len(e.ids) for e in enc), default=0)
                    ids = np.zeros((len(enc), width), dtype=np.int64)
                    mask = np.zeros_like(ids)
                    for i, item in enumerate(enc):
                        ids[i, :len(item.ids)] = item.ids
                        mask[i, :len(item.ids)] = item.attention_mask
                    inputs = {x.name for x in session.get_inputs()}
                    feed = {"input_ids": ids}
                    if "attention_mask" in inputs:
                        feed["attention_mask"] = mask
                    if "token_type_ids" in inputs:
                        feed["token_type_ids"] = np.zeros_like(ids)
                    hidden = np.asarray(session.run(None, feed)[0], dtype=np.float32)
                    pooled = (hidden * mask[..., None]).sum(axis=1) / np.maximum(mask.sum(axis=1, keepdims=True), 1)
                    return _normalize(pooled)
            return OnnxEmbedder()
        except Exception as exc:
            raise EmbedderUnavailableError("local ONNX runtime or tokenizer could not be loaded") from exc
    # Optional backends are accepted only when explicitly placed in a local cache.
    try:
        from fastembed import TextEmbedding
        if folder.exists() and any(folder.iterdir()):
            _secure_directory(folder)
            model = TextEmbedding(model_name=model_id, cache_dir=str(folder), local_files_only=True)

            class FastEmbedder:
                dim = EMBED_DIM
                model_id = MODEL_ID
                def embed(self, texts):
                    return _normalize(np.asarray(list(model.embed(texts)), dtype=np.float32))
            return FastEmbedder()
    except ImportError:
        pass
    except Exception:
        pass
    try:
        from sentence_transformers import SentenceTransformer
        if folder.exists() and any(folder.iterdir()):
            _secure_directory(folder)
            model = SentenceTransformer(str(folder), local_files_only=True, device="cpu")
        else:
            model = SentenceTransformer(model_id, local_files_only=True, device="cpu")

        model.max_seq_length = min(model.max_seq_length, MAX_TOKENS)

        class SentenceEmbedder:
            dim = EMBED_DIM
            model_id = MODEL_ID
            def embed(self, texts):
                return _normalize(np.asarray(model.encode(texts, convert_to_numpy=True), dtype=np.float32))
        return SentenceEmbedder()
    except ImportError:
        pass
    except Exception:
        pass
    raise EmbedderUnavailableError(
        "No local ONNX model/runtime found. Provision numpy, onnxruntime and tokenizers; see docs/development.md."
    )


def _normalize(values: np.ndarray) -> np.ndarray:
    values = np.asarray(values, dtype=np.float32)
    if values.ndim != 2 or values.shape[1] != EMBED_DIM or not np.isfinite(values).all():
        raise EmbedderUnavailableError("embedding model returned invalid vectors")
    norms = np.linalg.norm(values, axis=1, keepdims=True)
    return np.divide(values, norms, out=np.zeros_like(values), where=norms != 0)


def download_model(model_id: str = MODEL_ID, model_dir: Path | None = None) -> Path:
    """Explicit opt-in provisioning helper. Queries never call this function."""
    if model_id != MODEL_ID:
        raise ValueError("unsupported embedding model")
    try:
        from huggingface_hub import snapshot_download
        import onnxruntime  # noqa: F401
        import tokenizers  # noqa: F401
        target = Path(model_dir) if model_dir else cache_base().parent / "models" / _model_slug(model_id)
        _secure_directory(target)
        snapshot_download(repo_id=model_id, local_dir=str(target), allow_patterns=[
            "onnx/model.onnx", "model.onnx", "tokenizer.json", "tokenizer_config.json",
            "config.json", "special_tokens_map.json", "vocab.txt",
        ])
        if not (target / "model.onnx").exists() and (target / "onnx/model.onnx").exists():
            shutil.copyfile(target / "onnx/model.onnx", target / "model.onnx")
        if not (target / "model.onnx").is_file() or not (target / "tokenizer.json").is_file():
            raise EmbedderUnavailableError("download did not provide ONNX model and tokenizer")
        return target
    except ImportError as exc:
        raise EmbedderUnavailableError(
            "Install numpy, onnxruntime, tokenizers and the optional provisioning client; see docs/development.md."
        ) from exc


def official_repo_head(root: Path, repo_key: str | None = None) -> tuple[str, str, str]:
    project, remote_name = catalog.identity(Path(root))
    if project not in INDEXABLE_REPOS or (repo_key is not None and project != repo_key):
        raise PermissionError("repository is not indexable")
    raw = catalog.git(Path(root), "ls-remote", "origin", "HEAD").split()
    if len(raw) != 2 or raw[1] != "HEAD" or not _SHA.fullmatch(raw[0]):
        raise PermissionError("origin HEAD is missing or inaccessible")
    return project, raw[0], remote_name


def _head(root: Path, verify_live: bool, official_head_fn) -> tuple[str, str, str]:
    project, remote = catalog.identity(root)
    if project not in INDEXABLE_REPOS:
        raise PermissionError("repository is not indexable")
    if verify_live:
        project2, sha, remote2 = (official_head_fn or official_repo_head)(root, project)
        if project2 != project or remote2 != remote or not _SHA.fullmatch(sha):
            raise PermissionError("official repository identity mismatch")
    else:
        sha = catalog.git(root, "rev-parse", "HEAD").strip()
        if not _SHA.fullmatch(sha):
            raise ValueError("invalid local revision")
    return project, sha, remote


def _card_text(card: tiering.Card) -> str:
    return card.title + "\n" + card.section + "\n" + card.body


def _metadata(card: tiering.Card, remote: str, head: str) -> tuple:
    return (card.card_id, card.repo, card.rel_path, card.anchor, card.title, card.section,
            card.tier, card.kind, card.status, json.dumps(list(card.kb_decision_ids)), card.digest,
            card.chunk_index, f"https://{remote}/blob/{head}/{card.rel_path}#{card.anchor}")


def _create_db(path: Path, cards: list[tiering.Card], remote: str, head: str) -> None:
    db = sqlite3.connect(path)
    try:
        db.execute("PRAGMA journal_mode=DELETE")
        db.execute("CREATE VIRTUAL TABLE cards_fts USING fts5(card_id UNINDEXED, title, section, body, tokenize='porter unicode61')")
        db.execute("CREATE TABLE cards_meta (card_id TEXT PRIMARY KEY, repo TEXT, rel_path TEXT, anchor TEXT, title TEXT, section TEXT, tier TEXT, kind TEXT, status TEXT, kb_decision_ids TEXT, digest TEXT, row_index INTEGER, source_link TEXT)")
        for ix, card in enumerate(cards):
            db.execute("INSERT INTO cards_fts VALUES (?,?,?,?)", (card.card_id, card.title, card.section, card.body))
            db.execute("INSERT INTO cards_meta VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)", _metadata(card, remote, head)[:11] + (ix,) + _metadata(card, remote, head)[12:])
        db.commit()
    finally:
        db.close()


def _tree_markdown(root: Path, head: str, path: str | None = None):
    args = ["git", "-C", str(root), "--literal-pathspecs", "ls-tree", "-r", "-z", head]
    if path is not None:
        args.extend(["--", path])
    raw = subprocess.check_output(args, timeout=60)
    for entry in raw.split(b"\0"):
        if not entry:
            continue
        try:
            details, raw_path = entry.split(b"\t", 1)
            mode, kind, _ = details.split(b" ", 2)
            rel = raw_path.decode("utf-8", "strict")
        except (ValueError, UnicodeError):
            continue
        if kind == b"blob" and mode != b"120000" and rel.lower().endswith(".md"):
            yield rel


def _read_official_cards(root: Path, project: str, head: str, path: str | None = None) -> list[tiering.Card]:
    cards = []
    with tempfile.TemporaryDirectory(prefix="repo-knowledge-index-") as temp:
        staging = Path(temp)
        for rel in _tree_markdown(root, head, path):
            try:
                norm = tiering.normalize_rel_path(rel)
                if norm != rel or is_excluded_path(project, norm):
                    continue
                data = subprocess.check_output(["git", "-C", str(root), "show", f"{head}:{norm}"],
                                               timeout=30, stderr=subprocess.PIPE)
                if len(data) > tiering.MAX_FILE_BYTES:
                    continue
                dest = staging / norm
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(data)
                cards.extend(tiering.split_section_cards(project, dest, norm))
            except (ValueError, UnicodeError):
                continue
    return [c for c in cards if c.tier != tiering.HISTORICAL and not is_excluded_path(project, c.rel_path)]


def build_index(root: Path, *, embedder=None, verify_live: bool = True, official_head_fn=None) -> dict:
    started = time.perf_counter()
    project, head, remote = _head(root, verify_live, official_head_fn)
    cards = _read_official_cards(Path(root), project, head)
    embedder = embedder or load_offline_embedder()
    if np is None:
        raise EmbedderUnavailableError("NumPy is unavailable")
    vectors = np.empty((len(cards), EMBED_DIM), dtype=np.float32)
    for start in range(0, len(cards), EMBED_BATCH_SIZE):
        batch = cards[start:start + EMBED_BATCH_SIZE]
        vectors[start:start + len(batch)] = _validated_vectors(embedder, [_card_text(c) for c in batch])
    part = partition_dir(project, head, embedder.model_id)
    part.mkdir(mode=0o700, parents=True, exist_ok=True)
    _private_tree(part)
    fd, db_temp_name = tempfile.mkstemp(prefix=".index.sqlite.", dir=part)
    os.close(fd)
    db_temp = Path(db_temp_name)
    try:
        _create_db(db_temp, cards, remote, head)
        with db_temp.open("r+b") as stream:
            os.fsync(stream.fileno())
        if os.name != "nt":
            db_temp.chmod(0o600)
        os.replace(db_temp, part / "index.sqlite")
    finally:
        db_temp.unlink(missing_ok=True)
    _atomic_npy(part / "embeddings.npy", vectors)
    manifest = _manifest(part, principal=capture.principal(), repo=project, head_sha=head,
                         model_id=embedder.model_id, card_count=len(cards))
    _atomic_write(part / "manifest.json", json.dumps(manifest, sort_keys=True).encode())
    return {"repo": project, "head_sha": head, "card_count": len(cards),
            "build_ms": (time.perf_counter() - started) * 1000, "partition_dir": str(part)}


def upsert_card(root: Path, card: tiering.Card, *, embedder=None, head_sha: str | None = None,
                verify_live: bool = True, official_head_fn=None) -> dict:
    started = time.perf_counter()
    project, official_sha, remote = _head(root, verify_live, official_head_fn)
    head = official_sha if head_sha is None else head_sha
    if head != official_sha or not _SHA.fullmatch(head):
        raise ValueError("card revision does not match live official HEAD")
    if card.repo != project or card.tier == tiering.HISTORICAL or is_excluded_path(project, card.rel_path):
        raise ValueError("historical or excluded card")
    if card not in _read_official_cards(root, project, head, card.rel_path):
        raise ValueError("card does not match the official revision")
    embedder = embedder or load_offline_embedder()
    vector = _validated_vectors(embedder, [_card_text(card)])[0]
    part = partition_dir(project, head, embedder.model_id)
    manifest, vectors = _verify(part, project, head, embedder.model_id)
    fd, db_temp_name = tempfile.mkstemp(prefix=".upsert.sqlite.", dir=part)
    os.close(fd)
    db_temp = Path(db_temp_name)
    shutil.copyfile(part / "index.sqlite", db_temp)
    try:
        with closing(sqlite3.connect(db_temp)) as db:
            rows = db.execute("SELECT card_id,repo,rel_path,anchor,title,section,tier,kind,status,kb_decision_ids,digest,row_index,source_link FROM cards_meta ORDER BY row_index").fetchall()
            if len(vectors) != len(rows):
                raise IndexCorruptError("vector row count mismatch")
            old = next((r for r in rows if r[0] == card.card_id), None)
            if old:
                index = int(old[11])
                if not 0 <= index < len(vectors):
                    raise IndexCorruptError("invalid vector row index")
                db.execute("DELETE FROM cards_fts WHERE card_id=?", (card.card_id,))
                db.execute("DELETE FROM cards_meta WHERE card_id=?", (card.card_id,))
                vectors = vectors.astype(np.float32, copy=True)
                vectors[index] = vector
            else:
                index = len(vectors)
                vectors = (np.vstack([vectors, vector.reshape(1, -1)]) if len(vectors) else vector.reshape(1, -1)).astype(np.float32)
            db.execute("INSERT INTO cards_fts VALUES (?,?,?,?)", (card.card_id, card.title, card.section, card.body))
            meta = _metadata(card, remote, head)
            db.execute("INSERT INTO cards_meta VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)", meta[:11] + (index,) + meta[12:])
            db.commit()
        with db_temp.open("r+b") as stream:
            os.fsync(stream.fileno())
        if os.name != "nt":
            db_temp.chmod(0o600)
        _atomic_npy(part / "embeddings.npy", vectors)
        # Publish SQLite, then the manifest; any interrupted update fails checksum verification.
        os.replace(db_temp, part / "index.sqlite")
    finally:
        db_temp.unlink(missing_ok=True)
    new_count = int(manifest["card_count"] + (0 if old else 1))
    updated = _manifest(part, principal=capture.principal(), repo=project, head_sha=head,
                        model_id=embedder.model_id, card_count=new_count)
    _atomic_write(part / "manifest.json", json.dumps(updated, sort_keys=True).encode())
    return {"card_id": card.card_id, "updated": True,
            "elapsed_ms": (time.perf_counter() - started) * 1000}


def _load_official_decisions(root: Path, project: str, head_sha: str, remote_name: str) -> list[dict]:
    paths = subprocess.run(
        ["git", "-C", str(root), "grep", "-lz", "-F", "<!-- kb-decision ", head_sha, "--", "docs/*.md"],
        capture_output=True, timeout=30,
    )
    if paths.returncode == 1:
        return []
    if paths.returncode != 0:
        raise ValueError("unavailable revision")
    rows = []
    with tempfile.TemporaryDirectory(prefix="repo-knowledge-decisions-") as temp:
        stage = Path(temp)
        for entry in paths.stdout.decode("utf-8").split("\0"):
            if not entry:
                continue
            rel = entry.removeprefix(head_sha + ":")
            if ".." in rel or "\\" in rel or ":" in rel:
                raise ValueError("invalid source")
            if not rel.startswith("docs/") or is_excluded_path(project, rel):
                continue
            data = subprocess.check_output(
                ["git", "-C", str(root), "show", entry],
                timeout=15, stderr=subprocess.PIPE,
            )
            file = stage / rel
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_bytes(data)
            for row in catalog.source_records(stage, file, project):
                row.update(revision=head_sha, link=f"https://{remote_name}/blob/{head_sha}/{row['source']}")
                rows.append(row)
    return catalog.validate(rows)


def _apply_decision_closure(hits: list[dict], decision_rows: list[dict], query: str = "",
                            hints=(), project=None) -> tuple[list[dict], bool]:
    linked = {ident for hit in hits for ident in hit.get("kb_decision_ids", [])}
    try:
        if query:
            selected, _ = retrieve.matching_rows(decision_rows, query, hints, project=project,
                                                 linked_ids=linked)
        else:
            selected = retrieve.linked_rows(decision_rows, linked)
    except ValueError:
        return [], True
    if any(row["status"] == "disputed" for row in selected):
        return [], True
    return [row for row in selected if row["status"] == "settled"], False


def _direct_fallback(root: Path, project: str, head: str, remote: str, query: str,
                     budget: int, reason: str) -> dict:
    try:
        rows = _load_official_decisions(root, project, head, remote)
        result = retrieve.source_lookup(rows, query, budget=budget, project=project)
        result.update(mode="direct-fallback", warning=f"Hybrid index unavailable; verified direct lookup used ({reason}).")
        if len(json.dumps(result, ensure_ascii=False).encode("utf-8")) > budget:
            return {"version": 1, "status": "incomplete", "mode": "direct-fallback",
                    "warning": "Verified controlling pointers exceed the context budget."}
        return result
    except Exception:
        return {**retrieve.incomplete("Verified direct lookup is unavailable."), "mode": "direct-fallback",
                "warning": f"Hybrid index unavailable ({reason}); no cached results returned."}


def _serialize_hits(hits: list[dict], decisions: list[dict], budget: int, query: str,
                    started: float, ranking_ms: float, *, mode="hybrid", warning=None) -> dict:
    pointers = [{k: h[k] for k in ("repo", "rel_path", "anchor", "title", "section", "tier", "status", "source_link")}
                for h in hits]
    result = {"version": 1, "status": "matched" if pointers or decisions else "incomplete",
              "mode": mode, "freshness": "verified" if pointers or decisions else "unverified", "query": query,
              "hits": pointers, "decisions": [
                  {"id": r["id"], "kind": r["kind"], "scope": r["scope"], "status": r["status"],
                   "section": r["source"], "revision": r["revision"], "link": r["link"]}
                  for r in decisions], "ranking_ms": ranking_ms,
              "total_ms": (time.perf_counter() - started) * 1000}
    if warning:
        result["warning"] = warning
    if len(json.dumps(result, ensure_ascii=False, separators=(",", ":")).encode("utf-8")) > budget:
        small = {"version": 1, "status": "incomplete", "mode": mode,
                 "warning": "Controlling pointers exceed the context budget."}
        if warning:
            small["warning"] += " " + warning
        return small if len(json.dumps(small, ensure_ascii=False).encode("utf-8")) <= budget else {
            "version": 1, "status": "incomplete"}
    return result


def _rank(root: Path, project: str, head: str, remote: str, query: str, top_k: int,
          budget: int, embedder) -> tuple[list[dict], list[dict], float]:
    ranking_start = time.perf_counter()
    part = partition_dir(project, head, embedder.model_id)
    _, vectors = _verify(part, project, head, embedder.model_id)
    qvec = _validated_vectors(embedder, [query])[0]
    with closing(sqlite3.connect(f"file:{(part / 'index.sqlite').as_posix()}?mode=ro", uri=True)) as db:
        fts = []
        try:
            for rank, row in enumerate(db.execute(
                    "SELECT card_id,bm25(cards_fts,0.0,3.0,2.0,1.0) score FROM cards_fts WHERE cards_fts MATCH ? ORDER BY score LIMIT ?",
                    (query, max(top_k * 20, 100))), 1):
                fts.append((row[0], rank))
        except sqlite3.OperationalError:
            terms = [w for w in re.findall(r"[\w]+", query) if w]
            if terms:
                safe_query = " OR ".join('"' + w.replace('"', '""') + '"' for w in terms)
                for rank, row in enumerate(db.execute(
                        "SELECT card_id,bm25(cards_fts,0.0,3.0,2.0,1.0) score FROM cards_fts WHERE cards_fts MATCH ? ORDER BY score LIMIT ?",
                        (safe_query, max(top_k * 20, 100))), 1):
                    fts.append((row[0], rank))
        rows = db.execute("SELECT card_id,repo,rel_path,anchor,title,section,tier,kind,status,kb_decision_ids,digest,row_index,source_link FROM cards_meta ORDER BY row_index").fetchall()
    sims = vectors @ qvec if len(vectors) else np.array([], dtype=np.float32)
    dense_order = np.argsort(-sims)[:max(top_k * 20, 100)]
    by_row_index = {int(r[11]): r[0] for r in rows}
    dense = {by_row_index[int(ix)]: rank for rank, ix in enumerate(dense_order, 1)
             if int(ix) in by_row_index and sims[ix] >= MIN_SEMANTIC_SIMILARITY}
    bm = dict(fts)
    candidates = []
    for row in rows:
        cid, repo, path, anchor, title, section, tier, kind, status, ids, digest, ix, link = row
        score = BM25_WEIGHT / (RRF_K + bm[cid]) if cid in bm else 0
        if cid in dense:
            score += SEMANTIC_WEIGHT / (RRF_K + dense[cid])
        if not score:
            continue
        if tier == tiering.AUTHORITATIVE:
            score *= AUTHORITATIVE_BOOST
        if tier == tiering.REFERENCE and _DEMOTED.search(f"{path} {title} {section}"):
            score *= DEMOTED_REFERENCE_MULTIPLIER
        candidates.append({"card_id": cid, "repo": repo, "rel_path": path, "anchor": anchor,
                           "title": title, "section": section, "tier": tier, "kind": kind,
                           "status": status, "kb_decision_ids": json.loads(ids), "digest": digest,
                           "source_link": link, "_score": score})
    candidates.sort(key=lambda h: (-h["_score"], h["rel_path"], h["anchor"]))
    dedup, sources = [], set()
    for hit in candidates:
        source = (hit["rel_path"].casefold(), hit["anchor"].casefold())
        if source in sources:
            continue
        sources.add(source)
        dedup.append(hit)
        if len(dedup) >= top_k:
            break
    ranking_ms = (time.perf_counter() - ranking_start) * 1000
    decisions = _load_official_decisions(root, project, head, remote)
    return dedup, decisions, ranking_ms


def search_repo(root: Path, query: str, *, top_k: int = 5, budget: int = DEFAULT_BUDGET_BYTES,
                embedder=None, official_head_fn=None, direct_fallback: bool = True) -> dict:
    started = time.perf_counter()
    try:
        project, head, remote = _head(root, True, official_head_fn)
    except Exception:
        return {**retrieve.incomplete("Repository access is unavailable or revoked."), "hits": [],
                "mode": "incomplete", "total_ms": (time.perf_counter() - started) * 1000}
    try:
        if not isinstance(query, str) or not query.strip() or len(query.encode("utf-8")) > 16384:
            raise ValueError("invalid query")
        if not 1 <= top_k <= 100 or not 128 <= budget <= 1_000_000:
            raise ValueError("invalid search bounds")
        embedder = embedder or load_offline_embedder()
        hits, decisions, ranking_ms = _rank(root, project, head, remote, query, top_k, budget, embedder)
        closed, disputed = _apply_decision_closure(hits, decisions, query, project=project)
        if disputed:
            return {**retrieve.incomplete("A linked decision is disputed; scope withheld."), "hits": [],
                    "mode": "hybrid", "ranking_ms": ranking_ms,
                    "total_ms": (time.perf_counter() - started) * 1000}
        return _serialize_hits(hits, closed, budget, query, started, ranking_ms)
    except (EmbedderUnavailableError, IndexCorruptError, sqlite3.Error, OSError, ValueError) as exc:
        if direct_fallback:
            return _direct_fallback(root, project, head, remote, query, budget, type(exc).__name__)
        return {**retrieve.incomplete("Hybrid index is unavailable."), "hits": [], "mode": "incomplete"}


def search_multi(roots: list[Path], query: str, *, top_k: int = 5, budget: int = DEFAULT_BUDGET_BYTES,
                 embedder=None, official_head_fn=None) -> dict:
    started = time.perf_counter()
    authorized = []
    denied = []
    for root in roots:
        try:
            authorized.append((Path(root), *_head(Path(root), True, official_head_fn)))
        except Exception:
            try:
                denied.append(catalog.identity(Path(root))[0])
            except Exception:
                denied.append(str(root))
    if not isinstance(query, str) or not query.strip() or len(query.encode("utf-8")) > 16384 or not 1 <= top_k <= 100 or not 128 <= budget <= 1_000_000:
        return {**retrieve.incomplete("Invalid query or search bounds."), "hits": [],
                "denied_repos": denied, "mode": "incomplete"}
    if not authorized:
        return {**retrieve.incomplete("No requested repository is accessible."), "hits": [],
                "denied_repos": denied, "mode": "incomplete"}
    all_hits, all_decisions = [], []
    rank_ms = 0.0
    fallback = False
    for root, project, head, remote in authorized:
        try:
            local_embedder = embedder or load_offline_embedder()
            hits, rows, elapsed = _rank(root, project, head, remote, query, top_k, budget, local_embedder)
            rank_ms += elapsed
            all_hits.extend(hits)
            all_decisions.extend(rows)
        except (EmbedderUnavailableError, IndexCorruptError, sqlite3.Error, OSError, ValueError):
            fallback = True
            try:
                rows = _load_official_decisions(root, project, head, remote)
                # Keep only verified official rows; the shared closure below selects and pairs them.
                all_decisions.extend(rows)
            except Exception:
                continue
    projects = {repo for _, repo, _, _ in authorized}
    closed, disputed = _apply_decision_closure(
        all_hits, all_decisions, query,
        project="designflow-item-master" if "designflow-item-master" in projects else None)
    if disputed:
        return {**retrieve.incomplete("Decision authority is unresolved; scope withheld."), "hits": [],
                "denied_repos": denied, "mode": "incomplete", "ranking_ms": rank_ms,
                "total_ms": (time.perf_counter() - started) * 1000}
    all_hits.sort(key=lambda h: (-h["_score"], h["repo"], h["rel_path"], h["anchor"]))
    warnings = []
    if fallback:
        warnings.append("Hybrid index unavailable for one or more repositories; verified direct decisions used.")
    if denied:
        warnings.append("Some repositories were denied; their cached results were withheld.")
    result = _serialize_hits(all_hits[:top_k], closed, budget, query, started, rank_ms,
                             mode="direct-fallback" if fallback else "hybrid",
                             warning=" ".join(warnings) or None)
    result["denied_repos"] = denied
    if len(json.dumps(result, ensure_ascii=False).encode("utf-8")) > budget:
        return {"version": 1, "status": "incomplete", "mode": result["mode"],
                "denied_repos": denied[:12]}
    return result


def hybrid_resolve(root: Path, task: str, hints=(), *, shared: Path | None = None,
                   budget: int = DEFAULT_BUDGET_BYTES, embedder=None, official_head_fn=None) -> dict:
    started = time.perf_counter()
    try:
        app_root = Path(root)
        project, _ = catalog.identity(app_root)
        if project not in context.APPS:
            raise PermissionError("repository is not an application caller")
        _, app_head, app_remote = _head(app_root, True, official_head_fn)
        shared_root = Path(shared) if shared is not None else context.company_root(app_root)
        shared_project, _ = catalog.identity(shared_root)
        if shared_project != "shared-db":
            raise PermissionError("shared source is not shared-db")
        _, shared_head, shared_remote = _head(shared_root, True, official_head_fn)
    except context.StaleLocalRevisionError:
        return {**retrieve.incomplete("Local checkout is behind origin HEAD. Fetch the repository and retry."),
                "hits": [], "mode": "incomplete"}
    except Exception:
        return {**retrieve.incomplete("Application or company repository access is unavailable or revoked."),
                "hits": [], "mode": "incomplete", "total_ms": (time.perf_counter() - started) * 1000}
    if (not isinstance(task, str) or not task.strip() or len(task.encode("utf-8")) > 16384
            or not isinstance(hints, (list, tuple)) or len(hints) > 32
            or any(not isinstance(hint, str) for hint in hints)):
        return {**retrieve.incomplete("Invalid task or hints."), "hits": [], "mode": "incomplete"}
    query = " ".join([task, *hints])
    if len(query.encode("utf-8")) > 16384:
        return {**retrieve.incomplete("Invalid task or hints."), "hits": [], "mode": "incomplete"}
    repos = ((Path(root), project, app_head, app_remote),
             (shared_root, shared_project, shared_head, shared_remote))
    hits, rows, ranking_ms = [], [], 0.0
    fallback = False
    try:
        local_embedder = embedder or load_offline_embedder()
        for repo_root, repo, head, remote in repos:
            found, decisions, elapsed = _rank(repo_root, repo, head, remote, query, 5, budget, local_embedder)
            hits.extend(found)
            rows.extend(decisions)
            ranking_ms += elapsed
    except (EmbedderUnavailableError, IndexCorruptError, sqlite3.Error, OSError, ValueError):
        fallback = True
        try:
            rows = []
            for repo_root, repo, head, remote in repos:
                rows.extend(_load_official_decisions(repo_root, repo, head, remote))
        except Exception:
            return {**retrieve.incomplete("Verified direct lookup is unavailable."),
                    "hits": [], "mode": "direct-fallback",
                    "warning": "Hybrid index unavailable; no cached results returned."}
    if not any(row["id"].startswith("shared-db.") for row in rows):
        return {**retrieve.incomplete("Company topics unavailable. Check the original authority."),
                "hits": [], "mode": "incomplete"}
    if fallback:
        try:
            direct = retrieve.source_lookup(rows, task, hints, budget=budget, project=project)
            direct.update(mode="direct-fallback",
                          warning="Hybrid index unavailable; verified direct lookup used.",
                          total_ms=(time.perf_counter() - started) * 1000)
            if len(json.dumps(direct, ensure_ascii=False).encode("utf-8")) > budget:
                return {"version": 1, "status": "incomplete", "mode": "direct-fallback",
                        "warning": "Verified controlling pointers exceed the context budget."}
            return direct
        except Exception:
            return {**retrieve.incomplete("Verified direct lookup is unavailable."),
                    "hits": [], "mode": "direct-fallback",
                    "warning": "Hybrid index unavailable; no cached results returned."}
    closed, disputed = _apply_decision_closure(hits, rows, task, hints, project)
    if disputed:
        return {**retrieve.incomplete("Decision authority is unresolved; scope withheld."), "hits": [],
                "mode": "hybrid", "ranking_ms": ranking_ms,
                "total_ms": (time.perf_counter() - started) * 1000}
    hits.sort(key=lambda h: (-h["_score"], h["repo"], h["rel_path"], h["anchor"]))
    return _serialize_hits(hits[:5], closed, budget, query, started, ranking_ms)

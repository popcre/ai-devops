"""Permission-partitioned, offline hybrid retrieval for repository knowledge."""
from __future__ import annotations

from collections import OrderedDict
from datetime import datetime, timezone
from contextlib import closing, contextmanager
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

# NumPy otherwise reserves about 0.7 GB per process for threads this small search never uses.
os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
try:
    import numpy as np
except ImportError:
    np = None

from tools.repo_knowledge import capture, catalog, context, retrieve, tiering

MODEL_ID = "BAAI/bge-small-en-v1.5"
EMBED_DIM = 384
POLICY_VERSION = 3  # Exclude vendored shared-db/ copies in non-shared-db repos.
EMBED_BATCH_SIZE = 16
KEEP_PARTITIONS = 3
INLINE_REFRESH_CARDS = 48  # about five seconds of local embedding inside a startup hook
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
_DEMOTED = re.compile(r"(?:^|/)plan[_-]|(?:^|/)docs/plans/|bake-off|bakeoff|migration[-_ ]note", re.I)
_DEMOTED_PATH = re.compile(
    r"(?:^|/)plan[_-]|(?:^|/)docs/plans/|(?:^|/)docs/bake-offs/|(?:^|/)evals/bakeoffs/|(?:^|/)docs/app-migration-notes/|(?:^|/)skills/|(?:^|/)templates/",
    re.I,
)
_VERIFIED_CACHE_MAX = 16
_VERIFIED_CACHE: OrderedDict[str, tuple] = OrderedDict()
_SECURED_DIRS: set[tuple[str, int, int]] = set()
_EXCLUDED_DIR_PARTS = frozenset({
    "node_modules", ".git", ".claude", ".github", ".agents", ".lovable",
    "tests", "transcripts", "dist", "coverage",
})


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
    if any(part in _EXCLUDED_DIR_PARTS for part in low.split("/")[:-1]):
        return True
    if repo_key != "shared-db" and low.startswith("shared-db/"):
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
    info = path.stat()
    dir_key = (str(path), getattr(info, "st_dev", 0), getattr(info, "st_ino", 0))
    if os.name == "nt":
        if dir_key in _SECURED_DIRS:
            return
        subprocess.run(["icacls", str(path), "/inheritance:r", "/grant:r",
                        "*" + capture.principal() + ":(OI)(CI)F"], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, timeout=15)
        _SECURED_DIRS.add(dir_key)
    else:
        if dir_key in _SECURED_DIRS and info.st_uid == os.getuid() and not (info.st_mode & 0o077):
            return
        path.chmod(0o700)
        info = path.stat()
        if info.st_uid != os.getuid() or info.st_mode & 0o077:
            raise ValueError("cache directory is not private")
        _SECURED_DIRS.add((str(path), getattr(info, "st_dev", 0), getattr(info, "st_ino", 0)))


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


@contextmanager
def one_builder(wait: float = 600, pause: float = 1):
    """Yield True to the only index build on this computer, or False after waiting.

    Each build holds about 1.5 GB. When an index goes out of date, every open session
    asks for a rebuild at once. The system releases the lock when its holder exits.
    """
    with open(cache_base() / "build.lock", "a+b") as handle:
        if os.name == "nt":
            import msvcrt
            take = lambda: (handle.seek(0), msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1))
            free = lambda: (handle.seek(0), msvcrt.locking(handle.fileno(), msvcrt.LK_UNLCK, 1))
        else:
            import fcntl
            take = lambda: fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
            free = lambda: fcntl.flock(handle, fcntl.LOCK_UN)
        deadline = time.monotonic() + wait
        while True:
            try:
                take()
                break
            except OSError:
                if time.monotonic() >= deadline:
                    yield False
                    return
                time.sleep(pause)
        try:
            yield True
        finally:
            free()


def _model_slug(model_id: str) -> str:
    if not isinstance(model_id, str) or not re.fullmatch(r"[A-Za-z0-9._/-]{1,160}", model_id):
        raise ValueError("invalid model id")
    return model_id.replace("/", "--")


def _principal_hash(principal: str) -> str:
    return hashlib.sha256(principal.encode("utf-8")).hexdigest()


def partition_dir(repo_key: str, head_sha: str, model_id: str = MODEL_ID,
                  *, principal: str | None = None) -> Path:
    if repo_key not in INDEXABLE_REPOS or not isinstance(head_sha, str) or not _SHA.fullmatch(head_sha):
        raise ValueError("invalid repository or verified revision")
    ident = capture.principal() if principal is None else principal
    return (cache_base() / _principal_hash(ident) / f"v{POLICY_VERSION}" / repo_key /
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
        for chunk in iter(lambda: stream.read(4 * 1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def _npy_v1_header(rows: int, cols: int, header_total: int = 128) -> bytes | None:
    hdr = f"{{'descr': '<f4', 'fortran_order': False, 'shape': ({rows}, {cols}), }}".encode("latin1")
    pad = header_total - 10 - len(hdr) - 1
    if pad < 0 or header_total < 16 or (header_total - 10) > 65535 or header_total % 64 != 0:
        return None
    return b"\x93NUMPY\x01\x00" + (header_total - 10).to_bytes(2, "little") + hdr + (b" " * pad) + b"\n"


def _atomic_npy(path: Path, vectors: np.ndarray) -> None:
    arr = np.ascontiguousarray(vectors, dtype="<f4")
    with tempfile.NamedTemporaryFile(dir=path.parent, prefix=".embeddings.", suffix=".npy", delete=False) as f:
        temp = Path(f.name)
        try:
            header = _npy_v1_header(arr.shape[0], arr.shape[1]) if arr.ndim == 2 else None
            if header is not None:
                f.write(header)
                f.write(memoryview(arr))
            else:
                np.save(f, arr, allow_pickle=False)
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


def _file_stat_sig(path: Path) -> tuple:
    info = path.lstat()
    if path.is_symlink() or not path.is_file() or getattr(info, "st_nlink", 1) != 1:
        raise IndexCorruptError("invalid index file")
    return (
        getattr(info, "st_dev", 0),
        getattr(info, "st_ino", 0),
        info.st_size,
        getattr(info, "st_mtime_ns", int(info.st_mtime * 1e9)),
        getattr(info, "st_ctime_ns", int(info.st_ctime * 1e9)),
    )


def _sqlite_change_header(path: Path) -> bytes:
    with path.open("rb") as stream:
        return stream.read(100)


def _npy_sample_digest(path: Path, size: int) -> bytes:
    h = hashlib.blake2b(digest_size=16)
    with path.open("rb") as stream:
        h.update(stream.read(4096))
        if size > 4096:
            stream.seek(size // 2)
            h.update(stream.read(4096))
            tail = max(0, size - 4096)
            stream.seek(tail)
            h.update(stream.read(4096))
    return h.digest()


def _cache_key(part: Path, repo: str, head_sha: str, model_id: str,
               *, principal: str | None = None) -> tuple[bytes, tuple]:
    manifest_path = part / "manifest.json"
    sqlite_path = part / "index.sqlite"
    npy_path = part / "embeddings.npy"
    stat_manifest = _file_stat_sig(manifest_path)
    stat_sqlite = _file_stat_sig(sqlite_path)
    stat_npy = _file_stat_sig(npy_path)
    manifest_bytes = manifest_path.read_bytes()
    ident = capture.principal() if principal is None else principal
    key = (
        str(part),
        ident,
        POLICY_VERSION,
        repo,
        head_sha,
        model_id,
        manifest_bytes,
        stat_manifest,
        stat_sqlite,
        stat_npy,
        _sqlite_change_header(sqlite_path),
        _npy_sample_digest(npy_path, stat_npy[2]),
    )
    return manifest_bytes, key


def _cache_put(part_str: str, key: tuple, manifest: dict, vectors: np.ndarray, row_ids: tuple[str, ...]) -> None:
    _VERIFIED_CACHE[part_str] = (key, manifest, vectors, row_ids)
    _VERIFIED_CACHE.move_to_end(part_str)
    while len(_VERIFIED_CACHE) > _VERIFIED_CACHE_MAX:
        _VERIFIED_CACHE.popitem(last=False)


def _fast_upsert_npy(npy_path: Path, vectors: np.ndarray, vector: np.ndarray,
                     index: int, is_append: bool) -> tuple[np.ndarray | None, str]:
    vec_row = np.ascontiguousarray(vector.reshape(1, EMBED_DIM), dtype="<f4")
    if len(vectors) > 0 and vectors.ndim == 2 and vectors.shape[1] == EMBED_DIM:
        with npy_path.open("rb") as rf:
            prefix = rf.read(10)
            if len(prefix) == 10 and prefix[:8] == b"\x93NUMPY\x01\x00":
                hdr_len = int.from_bytes(prefix[8:10], "little")
                hdr_total = 10 + hdr_len
                new_rows = len(vectors) + (1 if is_append else 0)
                expected_size = hdr_total + len(vectors) * EMBED_DIM * 4
                new_header = _npy_v1_header(new_rows, EMBED_DIM, hdr_total) if is_append else (prefix + rf.read(hdr_len))
                if (new_header is not None and len(new_header) == hdr_total
                        and npy_path.stat().st_size == expected_size):
                    with npy_path.open("r+b") as wf:
                        if is_append:
                            wf.seek(0, os.SEEK_END)
                            wf.write(memoryview(vec_row))
                            wf.seek(0)
                            wf.write(new_header)
                        else:
                            wf.seek(hdr_total + index * EMBED_DIM * 4)
                            wf.write(memoryview(vec_row))
                        wf.flush()
                        os.fsync(wf.fileno())
                    h = hashlib.sha256()
                    h.update(new_header)
                    if is_append:
                        base_c = np.ascontiguousarray(vectors, dtype="<f4")
                        h.update(memoryview(base_c))
                        h.update(memoryview(vec_row))
                        new_vectors = None if len(base_c) >= 4096 else np.vstack([base_c, vec_row])
                    else:
                        if vectors.dtype == np.dtype("<f4") and vectors.flags["C_CONTIGUOUS"]:
                            new_vectors = vectors
                            old_row = new_vectors[index].copy()
                            new_vectors[index] = vec_row[0]
                            try:
                                h.update(memoryview(new_vectors))
                            except BaseException:
                                new_vectors[index] = old_row
                                raise
                        else:
                            new_vectors = np.ascontiguousarray(vectors, dtype="<f4").copy()
                            new_vectors[index] = vec_row[0]
                            h.update(memoryview(new_vectors))
                    return new_vectors, h.hexdigest()
    # Fallback path for empty matrix or non-standard header.
    if is_append:
        new_vectors = (np.vstack([vectors, vec_row]) if len(vectors) else vec_row).astype("<f4", copy=False)
    else:
        new_vectors = np.ascontiguousarray(vectors, dtype="<f4").copy()
        new_vectors[index] = vec_row[0]
    _atomic_npy(npy_path, new_vectors)
    return new_vectors, _sha_file(npy_path)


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


def _verify_with_rows(part: Path, repo: str, head_sha: str, model_id: str,
                      *, principal: str | None = None) -> tuple[dict, np.ndarray, tuple[str, ...]]:
    part_str = str(part)
    try:
        _private_tree(part)
        ident = capture.principal() if principal is None else principal
        manifest_bytes, key = _cache_key(part, repo, head_sha, model_id, principal=ident)
        cached = _VERIFIED_CACHE.get(part_str)
        if cached is not None and cached[0] == key:
            _VERIFIED_CACHE.move_to_end(part_str)
            return cached[1], cached[2], cached[3]
        manifest = json.loads(manifest_bytes.decode("utf-8"))
        expected = {"principal": ident, "policy_version": POLICY_VERSION,
                    "repo": repo, "head_sha": head_sha, "model_id": model_id,
                    "schema_version": 1, "embed_dim": EMBED_DIM}
        if not isinstance(manifest, dict) or any(manifest.get(k) != v for k, v in expected.items()):
            _VERIFIED_CACHE.pop(part_str, None)
            raise IndexCorruptError("index identity mismatch")
        if (manifest.get("sqlite_sha256") != _sha_file(part / "index.sqlite")
                or manifest.get("embeddings_sha256") != _sha_file(part / "embeddings.npy")):
            _VERIFIED_CACHE.pop(part_str, None)
            raise IndexCorruptError("index checksum mismatch")
        vectors = np.load(part / "embeddings.npy", allow_pickle=False)
        if (vectors.dtype != np.float32 or vectors.ndim != 2 or vectors.shape[1] != EMBED_DIM
                or vectors.shape[0] != manifest.get("card_count")
                or not np.isfinite(vectors).all()):
            _VERIFIED_CACHE.pop(part_str, None)
            raise IndexCorruptError("invalid embedding matrix")
        if vectors.size and not np.allclose(np.linalg.norm(vectors, axis=1), 1.0, atol=1e-4):
            _VERIFIED_CACHE.pop(part_str, None)
            raise IndexCorruptError("unnormalized embedding matrix")
        # Force SQLite to parse its schema and FTS index on every cold/changed verification.
        with closing(sqlite3.connect(f"file:{(part / 'index.sqlite').as_posix()}?mode=ro", uri=True)) as db:
            count = db.execute("SELECT count(*) FROM cards_meta").fetchone()[0]
            db.execute("SELECT count(*) FROM cards_fts").fetchone()
            if count != manifest["card_count"]:
                _VERIFIED_CACHE.pop(part_str, None)
                raise IndexCorruptError("SQLite/card count mismatch")
            if count > 0:
                min_ix, max_ix, distinct_ix = db.execute(
                    "SELECT min(row_index), max(row_index), count(DISTINCT row_index) FROM cards_meta"
                ).fetchone()
                if min_ix != 0 or max_ix != count - 1 or distinct_ix != count:
                    _VERIFIED_CACHE.pop(part_str, None)
                    raise IndexCorruptError("non-contiguous vector row index")
            row_ids = tuple(r[0] for r in db.execute("SELECT card_id FROM cards_meta ORDER BY row_index").fetchall())
        if len(row_ids) != count:
            _VERIFIED_CACHE.pop(part_str, None)
            raise IndexCorruptError("SQLite/row_id count mismatch")
        _cache_put(part_str, key, manifest, vectors, row_ids)
        return manifest, vectors, row_ids
    except IndexCorruptError:
        _VERIFIED_CACHE.pop(part_str, None)
        raise
    except Exception as exc:
        _VERIFIED_CACHE.pop(part_str, None)
        raise IndexCorruptError("malformed or unreadable index") from exc


def _verify(part: Path, repo: str, head_sha: str, model_id: str) -> tuple[dict, np.ndarray]:
    manifest, vectors, _ = _verify_with_rows(part, repo, head_sha, model_id)
    return manifest, vectors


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
            os.environ.setdefault("TOKENIZERS_PARALLELISM", "false")
            from tokenizers import Tokenizer
            tokenizer = Tokenizer.from_file(str(tokenizer_file))
            if hasattr(tokenizer, "enable_truncation"):
                tokenizer.enable_truncation(max_length=MAX_TOKENS)
            opts = ort.SessionOptions()
            opts.intra_op_num_threads = min(4, os.cpu_count() or 1)
            opts.inter_op_num_threads = 1
            session = ort.InferenceSession(str(onnx), sess_options=opts, providers=["CPUExecutionProvider"])
            if "CPUExecutionProvider" not in session.get_providers():
                raise RuntimeError("CPU provider unavailable")

            class OnnxEmbedder:
                dim = EMBED_DIM
                model_id = MODEL_ID

                def embed(self, texts):
                    enc = tokenizer.encode_batch(texts)
                    def _trunc(seq):
                        return seq if len(seq) <= MAX_TOKENS else list(seq[:MAX_TOKENS - 1]) + [seq[-1]]
                    rows = [(_trunc(item.ids), _trunc(item.attention_mask)) for item in enc]
                    width = max((len(r_ids) for r_ids, _ in rows), default=0)
                    ids = np.zeros((len(rows), width), dtype=np.int64)
                    mask = np.zeros_like(ids)
                    for i, (r_ids, r_mask) in enumerate(rows):
                        ids[i, :len(r_ids)] = r_ids
                        mask[i, :len(r_ids)] = r_mask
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
            mode, kind, oid = details.split(b" ", 2)
            rel = raw_path.decode("utf-8", "strict")
            oid_str = oid.decode("ascii", "strict")
        except (ValueError, UnicodeError):
            continue
        if kind == b"blob" and mode != b"120000" and rel.lower().endswith(".md"):
            yield rel, oid_str


def _read_official_cards(root: Path, project: str, head: str, path: str | None = None) -> list[tiering.Card]:
    items: list[tuple[str, str]] = []
    for rel, oid in _tree_markdown(root, head, path):
        try:
            norm = tiering.normalize_rel_path(rel)
            if norm != rel or is_excluded_path(project, norm):
                continue
            items.append((norm, oid))
        except (ValueError, UnicodeError):
            continue
    if not items:
        return []
    cards: list[tiering.Card] = []
    with tempfile.TemporaryDirectory(prefix="repo-knowledge-index-") as temp:
        staging = Path(temp)
        proc = subprocess.Popen(
            ["git", "-C", str(root), "cat-file", "--batch"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        )
        try:
            assert proc.stdin is not None and proc.stdout is not None
            for norm, oid in items:
                proc.stdin.write((oid + "\n").encode("ascii"))
                proc.stdin.flush()
                header = proc.stdout.readline()
                if not header:
                    break
                parts = header.decode("ascii", "replace").strip().split()
                if len(parts) != 3 or parts[1] != "blob":
                    continue
                size = int(parts[2])
                data = proc.stdout.read(size)
                proc.stdout.read(1)  # trailing LF
                if len(data) != size or size > tiering.MAX_FILE_BYTES:
                    continue
                try:
                    dest = staging / norm
                    dest.parent.mkdir(parents=True, exist_ok=True)
                    dest.write_bytes(data)
                    cards.extend(tiering.split_section_cards(project, dest, norm))
                except (ValueError, UnicodeError):
                    continue
            proc.stdin.close()
            proc.wait(timeout=60)
        finally:
            if proc.stdin is not None and not proc.stdin.closed:
                proc.stdin.close()
            if proc.stdout is not None:
                proc.stdout.close()
            if proc.stderr is not None:
                proc.stderr.close()
            if proc.poll() is None:
                proc.kill()
                proc.wait(timeout=5)
    return [c for c in cards if c.tier != tiering.HISTORICAL and not is_excluded_path(project, c.rel_path)]


def _reusable_vectors(project: str, head: str, model_id: str) -> dict[str, np.ndarray]:
    """Vectors of unchanged text from this principal's newest verified index of the same repository."""
    wanted = partition_dir(project, head, model_id)
    base = wanted.parent.parent
    if not base.is_dir():
        return {}
    older = []
    for entry in base.iterdir():
        if _SHA.fullmatch(entry.name):
            try:  # an index left by an elevated process can be unreadable here
                older.append(((entry / wanted.name / "manifest.json").stat().st_mtime, entry))
            except OSError:
                continue
    for _, entry in sorted(older, key=lambda item: item[0], reverse=True):
        part = entry / wanted.name
        try:
            _, vectors, row_ids = _verify_with_rows(part, project, entry.name, model_id)
            with closing(sqlite3.connect(f"file:{(part / 'index.sqlite').as_posix()}?mode=ro", uri=True)) as db:
                texts = {row[0]: "\n".join(row[1:])
                         for row in db.execute("SELECT card_id, title, section, body FROM cards_fts")}
            return {hashlib.sha256(texts[cid].encode("utf-8")).hexdigest(): vectors[ix]
                    for ix, cid in enumerate(row_ids) if cid in texts}
        except (IndexCorruptError, sqlite3.Error, OSError):
            continue
    return {}


def _prune_partitions(project: str, head: str, model_id: str) -> None:
    """Keep the newest indexes only. A day of grace protects sessions still reading one."""
    base = partition_dir(project, head, model_id).parent.parent
    entries = sorted((e for e in base.iterdir() if _SHA.fullmatch(e.name) and not e.is_symlink()),
                     key=lambda e: e.stat().st_mtime, reverse=True)
    for entry in entries[KEEP_PARTITIONS:]:
        if entry.name != head and time.time() - entry.stat().st_mtime > 86400:
            shutil.rmtree(entry, ignore_errors=True)


def refresh_if_small(root: Path, project: str, head: str, embedder, official_head_fn=None) -> bool:
    """Bring a slightly stale index to the live revision inline; leave a first or large build alone."""
    if (partition_dir(project, head, embedder.model_id) / "manifest.json").is_file():
        return False
    known = _reusable_vectors(project, head, embedder.model_id)
    if not known:
        return False
    build_index(root, embedder=embedder, official_head_fn=official_head_fn, known=known,
                max_new=INLINE_REFRESH_CARDS)
    return True


def build_index(root: Path, *, embedder=None, known=None, max_new: int | None = None,
                verify_live: bool = True, official_head_fn=None) -> dict:
    started = time.perf_counter()
    project, head, remote = _head(root, verify_live, official_head_fn)
    context.ensure_commit(Path(root), head)
    cards = _read_official_cards(Path(root), project, head)
    embedder = embedder or load_offline_embedder()
    if np is None:
        raise EmbedderUnavailableError("NumPy is unavailable")
    vectors = np.empty((len(cards), EMBED_DIM), dtype=np.float32)
    texts = [_card_text(c) for c in cards]
    if known is None:
        known = _reusable_vectors(project, head, embedder.model_id)
    fresh = []
    for ix, text in enumerate(texts):
        vector = known.get(hashlib.sha256(text.encode("utf-8")).hexdigest())
        if vector is None:
            fresh.append(ix)
        else:
            vectors[ix] = vector
    if max_new is not None and len(fresh) > max_new:
        raise EmbedderUnavailableError("index refresh is too large for startup")
    order = sorted(fresh, key=lambda i: len(texts[i]))
    for start in range(0, len(order), EMBED_BATCH_SIZE):
        batch_ix = order[start:start + EMBED_BATCH_SIZE]
        batch_vecs = _validated_vectors(embedder, [texts[i] for i in batch_ix])
        for pos, idx in enumerate(batch_ix):
            vectors[idx] = batch_vecs[pos]
    part = partition_dir(project, head, embedder.model_id)
    _VERIFIED_CACHE.pop(str(part), None)
    if os.name == "nt":
        # Inherit the private base ACL. Mode 0o700 grants only the creating token's
        # owner, which locks this user out after an elevated or SSH build.
        part.mkdir(parents=True, exist_ok=True)
    else:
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
    _prune_partitions(project, head, embedder.model_id)
    return {"repo": project, "head_sha": head, "card_count": len(cards), "embedded": len(fresh),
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
    principal = capture.principal()
    mutation_started = time.perf_counter()
    embedder = embedder or load_offline_embedder()
    vector = _validated_vectors(embedder, [_card_text(card)])[0]
    storage_started = time.perf_counter()
    part = partition_dir(project, head, embedder.model_id, principal=principal)
    part_str = str(part)
    manifest, vectors, row_ids = _verify_with_rows(part, project, head, embedder.model_id, principal=principal)
    sqlite_path = part / "index.sqlite"
    npy_path = part / "embeddings.npy"
    try:
        with closing(sqlite3.connect(sqlite_path, isolation_level=None)) as db:
            db.execute("PRAGMA journal_mode=DELETE")
            db.execute("BEGIN IMMEDIATE")
            try:
                count = db.execute("SELECT count(*) FROM cards_meta").fetchone()[0]
                if len(vectors) != count:
                    raise IndexCorruptError("vector row count mismatch")
                old = db.execute("SELECT row_index FROM cards_meta WHERE card_id=?", (card.card_id,)).fetchone()
                is_append = old is None
                if not is_append:
                    index = int(old[0])
                    if not 0 <= index < len(vectors):
                        raise IndexCorruptError("invalid vector row index")
                    db.execute("DELETE FROM cards_fts WHERE card_id=?", (card.card_id,))
                    db.execute("DELETE FROM cards_meta WHERE card_id=?", (card.card_id,))
                else:
                    index = len(vectors)
                db.execute("INSERT INTO cards_fts VALUES (?,?,?,?)", (card.card_id, card.title, card.section, card.body))
                meta = _metadata(card, remote, head)
                db.execute("INSERT INTO cards_meta VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)", meta[:11] + (index,) + meta[12:])
                db.execute("COMMIT")
            except BaseException:
                if db.in_transaction:
                    db.execute("ROLLBACK")
                raise
        sqlite_sha = _sha_file(sqlite_path)
        new_vectors, emb_sha = _fast_upsert_npy(npy_path, vectors, vector, index, is_append)
        new_count = int(manifest["card_count"] + (1 if is_append else 0))
        updated = {
            "schema_version": 1, "principal": principal, "policy_version": POLICY_VERSION,
            "repo": project, "head_sha": head, "model_id": embedder.model_id,
            "embed_dim": EMBED_DIM, "card_count": new_count,
            "sqlite_sha256": sqlite_sha,
            "embeddings_sha256": emb_sha,
            "built_at": datetime.now(timezone.utc).isoformat(),
        }
        _atomic_write(part / "manifest.json", json.dumps(updated, sort_keys=True).encode())
        if new_vectors is None:
            _VERIFIED_CACHE.pop(part_str, None)
        else:
            new_row_ids = row_ids + (card.card_id,) if is_append else row_ids
            _, new_key = _cache_key(part, project, head, embedder.model_id, principal=principal)
            _cache_put(part_str, new_key, updated, new_vectors, new_row_ids)
    except BaseException:
        _VERIFIED_CACHE.pop(part_str, None)
        raise
    return {
        "card_id": card.card_id,
        "updated": True,
        "storage_ms": (time.perf_counter() - storage_started) * 1000,
        "upsert_ms": (time.perf_counter() - mutation_started) * 1000,
        "elapsed_ms": (time.perf_counter() - started) * 1000,
    }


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
        names = [entry for entry in paths.stdout.decode("utf-8").split("\0") if entry]
        for entry, data in zip(names, catalog.blobs(root, names)):
            rel = entry.removeprefix(head_sha + ":")
            if ".." in rel or "\\" in rel or ":" in rel:
                raise ValueError("invalid source")
            if not rel.startswith("docs/") or is_excluded_path(project, rel):
                continue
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
            return {"version": 1, "status": "incomplete", "reason": "too_large", "mode": "direct-fallback",
                    "warning": "Verified controlling pointers exceed the context budget."}
        return result
    except Exception:
        return {**retrieve.incomplete("Verified direct lookup is unavailable."), "mode": "direct-fallback",
                "warning": f"Hybrid index unavailable ({reason}); no cached results returned."}


_FTS_STOPWORDS = frozenset({
    "a", "an", "the", "is", "are", "was", "were", "be", "been", "being",
    "do", "does", "did", "have", "has", "had", "can", "could", "should",
    "would", "will", "shall", "may", "might", "of", "to", "in", "on", "for",
    "with", "at", "by", "from", "as", "into", "about", "if", "or", "and",
    "not", "no", "nor", "what", "which", "who", "whom", "whose", "where",
    "when", "why", "how", "we", "our", "us", "my", "i", "you", "your", "it",
    "its", "they", "them", "their", "this", "that", "these", "those", "there",
    "here", "only", "just", "all", "any", "ever", "still", "instead", "than",
    "then", "also", "such", "same", "both", "each", "some", "more", "most",
    "other", "very", "so", "but", "up", "out", "over", "under",
})
_REPO_NOISE_TOKENS = frozenset({
    "oracle", "theoracle", "ai", "devops", "popdam", "popdam3", "popcrm",
    "poppim", "designflow", "shared", "db", "pop", "web", "repo", "repos",
    "repository", "repositories", "rule", "rules", "decision", "decisions",
    "policy", "policies",
})


def _decision_components(decisions: list[dict]) -> list[list[dict]]:
    """Group decisions into atomic connected components over exception_to and supersedes."""
    by_id = {r["id"]: r for r in decisions}
    adj: dict[str, set[str]] = {ident: set() for ident in by_id}
    for ident, row in by_id.items():
        for target in (*row.get("exception_to", ()), *row.get("supersedes", ())):
            if target in by_id:
                adj[ident].add(target)
                adj[target].add(ident)
    seen: set[str] = set()
    groups: list[list[dict]] = []
    for ident in sorted(by_id):
        if ident in seen:
            continue
        stack = [ident]
        comp: list[str] = []
        seen.add(ident)
        while stack:
            cur = stack.pop()
            comp.append(cur)
            for nxt in adj[cur]:
                if nxt not in seen:
                    seen.add(nxt)
                    stack.append(nxt)
        groups.append([by_id[k] for k in sorted(comp)])
    return groups


def _format_decision(row: dict) -> dict:
    return {
        "id": row["id"], "kind": row["kind"], "scope": row["scope"], "status": row["status"],
        "section": row["source"], "revision": row["revision"], "link": row["link"],
    }


def _json_len(obj: dict) -> int:
    return len(json.dumps(obj, ensure_ascii=False).encode("utf-8"))


NEAR_FIRST = 1000  # larger than any possible count of shared words


def _serialize_hits(hits: list[dict], decisions: list[dict], budget: int, query: str,
                    started: float, ranking_ms: float, *, mode="hybrid", warning=None, hints=(), near=()) -> dict:
    pointers = [{k: h[k] for k in ("repo", "rel_path", "anchor", "title", "section", "tier", "status", "source_link")}
                for h in hits]
    all_decs = [_format_decision(r) for r in decisions]
    base_result = {
        "version": 1, "status": "matched" if pointers or all_decs else "incomplete",
        "mode": mode, "freshness": "verified" if pointers or all_decs else "unverified", "query": query,
        "hits": pointers, "decisions": all_decs, "ranking_ms": ranking_ms,
        "total_ms": (time.perf_counter() - started) * 1000,
    }
    if not pointers and not all_decs:
        base_result["reason"] = "no_match"
    if warning:
        base_result["warning"] = warning
    if _json_len(base_result) <= budget:
        return base_result

    # Atomic group-level budget packing: never drop linked/hint-bound decisions or split exception pairs.
    required_ids = {ident for hit in hits for ident in hit.get("kb_decision_ids", ())}
    norm_hints = [h.replace("\\", "/").lstrip("./") for h in hints if isinstance(h, str)]
    if norm_hints:
        for r in decisions:
            for binding in r.get("bindings", ()):
                if any(h == binding or h.endswith("/" + binding) for h in norm_hints):
                    required_ids.add(r["id"])
                    break
    q_tokens = retrieve.words(query) - retrieve.GENERIC - _REPO_NOISE_TOKENS
    components = _decision_components(decisions)
    required_groups: list[list[dict]] = []
    optional_scored: list[tuple[tuple[int, int, int, str], list[dict]]] = []
    for comp in components:
        if any(r["id"] in required_ids for r in comp):
            required_groups.append(comp)
            continue
        overlaps = [
            len(q_tokens & (retrieve.words(" ".join(r.get("terms", ()) + [r.get("scope", "")]))
                            - retrieve.GENERIC - _REPO_NOISE_TOKENS))
            for r in comp
        ]
        max_ov = max(overlaps, default=0)
        if any(r["id"] in near for r in comp):
            max_ov += NEAR_FIRST  # Ranked by meaning in its own repository, even if its pointer was trimmed.
        tot_ov = sum(overlaps)
        min_id = min(r["id"] for r in comp)
        optional_scored.append(((max_ov, tot_ov, -len(comp), min_id), comp))
    optional_scored.sort(key=lambda item: (-item[0][0], -item[0][1], -item[0][2], item[0][3]))

    req_rows = sorted((r for g in required_groups for r in g), key=lambda r: r["id"])
    omit_note = "Lower-relevance decisions omitted to stay within the context budget."
    pack_warning = f"{warning} {omit_note}" if warning else omit_note

    def _assemble(sel_pointers: list[dict], sel_rows: list[dict], warn_text: str | None) -> dict:
        obj = {
            "version": 1, "status": "matched" if sel_pointers or sel_rows else "incomplete",
            "mode": mode, "freshness": "verified" if sel_pointers or sel_rows else "unverified", "query": query,
            "hits": sel_pointers, "decisions": [_format_decision(r) for r in sel_rows],
            "ranking_ms": ranking_ms, "total_ms": (time.perf_counter() - started) * 1000,
        }
        if warn_text:
            obj["warning"] = warn_text
        return obj

    if _json_len(_assemble(pointers, req_rows, pack_warning if optional_scored else warning)) <= budget:
        chosen_rows = list(req_rows)
        omitted_any = False
        # First pass: topic-overlapping optional components; second pass: remaining if budget allows.
        for only_overlap in (True, False):
            for (max_ov, _, _, _), comp in optional_scored:
                if (max_ov > 0) != only_overlap:
                    continue
                candidate_rows = sorted(chosen_rows + comp, key=lambda r: r["id"])
                cand_warn = pack_warning if (len(candidate_rows) < len(decisions)) else warning
                if _json_len(_assemble(pointers, candidate_rows, cand_warn)) <= budget:
                    chosen_rows = candidate_rows
                else:
                    omitted_any = True
        final_warn = pack_warning if (omitted_any or len(chosen_rows) < len(decisions)) else warning
        return _assemble(pointers, chosen_rows, final_warn)

    # Trim pointers from bottom while keeping 100% of required_groups intact.
    trim_warn = pack_warning if optional_scored else warning
    for keep in range(len(pointers) - 1, -1, -1):
        if keep == 0 and not req_rows:
            break
        cand = _assemble(pointers[:keep], req_rows, trim_warn)
        if _json_len(cand) <= budget:
            return cand

    small = {"version": 1, "status": "incomplete", "reason": "too_large", "mode": mode,
             "warning": "Controlling pointers exceed the context budget."}
    if warning:
        small["warning"] += " " + warning
    return small if len(json.dumps(small, ensure_ascii=False).encode("utf-8")) <= budget else {
        "version": 1, "status": "incomplete", "reason": "too_large"}


def _rank(root: Path, project: str, head: str, remote: str, query: str, top_k: int,
          budget: int, embedder) -> tuple[list[dict], list[dict], float]:
    ranking_start = time.perf_counter()
    principal = capture.principal()
    part = partition_dir(project, head, embedder.model_id, principal=principal)
    _, vectors, row_ids = _verify_with_rows(part, project, head, embedder.model_id, principal=principal)
    qvec = _validated_vectors(embedder, [query])[0]
    limit = max(top_k * 20, 100)
    sims = vectors @ qvec if len(vectors) else np.array([], dtype=np.float32)
    if len(sims) > limit:
        top_ix = np.argpartition(-sims, limit - 1)[:limit]
        dense_order = top_ix[np.argsort(-sims[top_ix], kind="stable")]
    else:
        dense_order = np.argsort(-sims, kind="stable")
    dense = {row_ids[int(ix)]: rank for rank, ix in enumerate(dense_order, 1)
             if 0 <= int(ix) < len(row_ids) and sims[ix] >= MIN_SEMANTIC_SIMILARITY}
    with closing(sqlite3.connect(f"file:{(part / 'index.sqlite').as_posix()}?mode=ro", uri=True)) as db:
        fts = []
        raw_terms = [w for w in re.findall(r"[\w]+", query) if w]
        terms = [w for w in raw_terms if w.casefold() not in _FTS_STOPWORDS] or raw_terms
        quoted = ['"' + w.replace('"', '""') + '"' for w in terms]
        seen_fts: set[str] = set()
        if quoted:
            try:
                if 1 <= len(quoted) <= 4:
                    and_query = " AND ".join(quoted)
                    for row in db.execute(
                            "SELECT card_id,bm25(cards_fts,0.0,3.0,2.0,1.0) score FROM cards_fts WHERE cards_fts MATCH ? ORDER BY score LIMIT ?",
                            (and_query, limit)):
                        if row[0] not in seen_fts:
                            seen_fts.add(row[0])
                            fts.append((row[0], len(fts) + 1))
                if len(quoted) > 4 or (len(quoted) > 1 and len(fts) < max(top_k * 3, 15)):
                    or_query = " OR ".join(quoted)
                    for row in db.execute(
                            "SELECT card_id,bm25(cards_fts,0.0,3.0,2.0,1.0) score FROM cards_fts WHERE cards_fts MATCH ? ORDER BY score LIMIT ?",
                            (or_query, limit)):
                        if row[0] not in seen_fts:
                            seen_fts.add(row[0])
                            fts.append((row[0], len(fts) + 1))
                            if len(fts) >= limit:
                                break
            except sqlite3.OperationalError:
                fts = []
        bm = dict(fts)
        candidate_ids = set(bm.keys()) | set(dense.keys())
        if candidate_ids:
            placeholders = ",".join("?" for _ in candidate_ids)
            rows = db.execute(
                f"SELECT card_id,repo,rel_path,anchor,title,section,tier,kind,status,kb_decision_ids,digest,row_index,source_link "
                f"FROM cards_meta WHERE card_id IN ({placeholders})",
                tuple(candidate_ids),
            ).fetchall()
        else:
            rows = []
    candidates = []
    for row in rows:
        cid, repo, path, anchor, title, section, tier, kind, status, ids, digest, ix, link = row
        score = BM25_WEIGHT / (RRF_K + bm[cid]) if cid in bm else 0
        if cid in dense:
            score += SEMANTIC_WEIGHT / (RRF_K + dense[cid])
        if not score:
            continue
        decision_ids = json.loads(ids)
        is_demoted_path = bool(_DEMOTED_PATH.search(path)) and not decision_ids
        if is_demoted_path:
            if path.lower().startswith(tiering.REFERENCE_ONLY_PREFIXES):
                tier = tiering.REFERENCE
            score *= DEMOTED_REFERENCE_MULTIPLIER
        elif tier == tiering.AUTHORITATIVE or decision_ids:
            score *= AUTHORITATIVE_BOOST
        elif tier == tiering.REFERENCE and _DEMOTED.search(f"{path} {title} {section}"):
            score *= DEMOTED_REFERENCE_MULTIPLIER
        candidates.append({"card_id": cid, "repo": repo, "rel_path": path, "anchor": anchor,
                           "title": title, "section": section, "tier": tier, "kind": kind,
                           "status": status, "kb_decision_ids": decision_ids, "digest": digest,
                           "source_link": link, "_score": score, "_demoted_path": is_demoted_path})
    candidates.sort(key=lambda h: (-h["_score"], h["rel_path"], h["anchor"]))
    dedup, sources, seen_ref_paths = [], set(), set()
    for hit in candidates:
        source = (hit["rel_path"].casefold(), hit["anchor"].casefold())
        if source in sources:
            continue
        is_plain_ref = hit["_demoted_path"] or (hit["tier"] != tiering.AUTHORITATIVE and not hit["kb_decision_ids"])
        path_key = hit["rel_path"].casefold()
        if is_plain_ref and path_key in seen_ref_paths:
            continue
        sources.add(source)
        if is_plain_ref:
            seen_ref_paths.add(path_key)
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
        return {**retrieve.incomplete("Repository access is unavailable or revoked.", "access"), "hits": [],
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
            return {**retrieve.incomplete("A linked decision is disputed; scope withheld.", "disputed"), "hits": [],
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
        return {**retrieve.incomplete("Invalid query or search bounds.", "invalid"), "hits": [],
                "denied_repos": denied, "mode": "incomplete"}
    if not authorized:
        return {**retrieve.incomplete("No requested repository is accessible.", "access"), "hits": [],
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
        return {**retrieve.incomplete("Decision authority is unresolved; scope withheld.", "disputed"), "hits": [],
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
        return {"version": 1, "status": "incomplete", "reason": "too_large", "mode": result["mode"],
                "denied_repos": denied[:12]}
    return result


def hybrid_resolve(root: Path, task: str, hints=(), *, shared: Path | None = None,
                   budget: int = DEFAULT_BUDGET_BYTES, embedder=None, official_head_fn=None,
                   collect: list | None = None) -> dict:
    started = time.perf_counter()
    try:
        app_root = Path(root)
        project, _ = catalog.identity(app_root)
        if project not in context.APPS and project not in context.STARTUP_EXTRA:
            raise PermissionError("repository is not a registered startup caller")
        _, app_head, app_remote = _head(app_root, True, official_head_fn)
        repos = [(app_root, project, app_head, app_remote)]
        if context.needs_company(project):
            shared_root = Path(shared) if shared is not None else context.company_root(app_root)
            if not shared_root.is_dir():
                return {**retrieve.incomplete(context.NO_COMPANY, "company_missing"), "hits": [], "mode": "incomplete"}
            shared_project, _ = catalog.identity(shared_root)
            if shared_project != "shared-db":
                raise PermissionError("shared source is not shared-db")
            _, shared_head, shared_remote = _head(shared_root, True, official_head_fn)
            repos.append((shared_root, shared_project, shared_head, shared_remote))
    except context.StaleLocalRevisionError:
        return {**retrieve.incomplete("Local checkout is behind origin HEAD. Fetch the repository and retry.", "stale"),
                "hits": [], "mode": "incomplete"}
    except Exception:
        return {**retrieve.incomplete("Application or company repository access is unavailable or revoked.", "access"),
                "hits": [], "mode": "incomplete", "total_ms": (time.perf_counter() - started) * 1000}
    if (not isinstance(task, str) or not task.strip() or len(task.encode("utf-8")) > 16384
            or not isinstance(hints, (list, tuple)) or len(hints) > 32
            or any(not isinstance(hint, str) for hint in hints)):
        return {**retrieve.incomplete("Invalid task or hints.", "invalid"), "hits": [], "mode": "incomplete"}
    query = " ".join([task, *hints])
    if len(query.encode("utf-8")) > 16384:
        return {**retrieve.incomplete("Invalid task or hints.", "invalid"), "hits": [], "mode": "incomplete"}
    hits, rows, ranking_ms = [], [], 0.0
    fallback = False
    try:
        local_embedder = embedder or load_offline_embedder()
        for repo_root, repo, head, remote in repos:
            refresh_if_small(repo_root, repo, head, local_embedder, official_head_fn)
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
    if project != "ai-devops" and not any(row["id"].startswith("shared-db.") for row in rows):
        return {**retrieve.incomplete("Company topics unavailable. Check the original authority.", "company_missing"),
                "hits": [], "mode": "incomplete"}
    if collect is not None:  # Only after every required repository proved current read access.
        collect.extend(rows)
        for repo_root, repo, head, _ in repos:
            collect.extend(context.decision_documents(repo_root, repo, head, rows))
    if fallback:
        try:
            direct = retrieve.source_lookup(rows, task, hints, budget=budget, project=project)
            direct.update(mode="direct-fallback",
                          warning="Hybrid index unavailable; verified direct lookup used.",
                          total_ms=(time.perf_counter() - started) * 1000)
            if len(json.dumps(direct, ensure_ascii=False).encode("utf-8")) > budget:
                return {"version": 1, "status": "incomplete", "reason": "too_large", "mode": "direct-fallback",
                        "warning": "Verified controlling pointers exceed the context budget."}
            return direct
        except Exception:
            return {**retrieve.incomplete("Verified direct lookup is unavailable."),
                    "hits": [], "mode": "direct-fallback",
                    "warning": "Hybrid index unavailable; no cached results returned."}
    closed, disputed = _apply_decision_closure(hits, rows, task, hints, project)
    if disputed:
        return {**retrieve.incomplete("Decision authority is unresolved; scope withheld.", "disputed"), "hits": [],
                "mode": "hybrid", "ranking_ms": ranking_ms,
                "total_ms": (time.perf_counter() - started) * 1000}
    hits.sort(key=lambda h: (-h["_score"], h["repo"], h["rel_path"], h["anchor"]))
    near = {ident for hit in hits[5:] for ident in hit.get("kb_decision_ids", ())}
    result = _serialize_hits(hits[:5], closed, budget, query, started, ranking_ms, hints=hints, near=near)
    if collect is not None:  # Startup compares section bodies to tell a changed section from a repeated one.
        for shown, hit in zip(result.get("hits", ()), hits):
            shown["digest"] = hit.get("digest")
    return result

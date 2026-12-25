#!/usr/bin/env python3
"""Re-redact the current snapshot on the writer host, under its daily lock.
SQLite works only on a verified local copy. Retired snapshots are preserved
outside the reader's fallback directory.
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import shutil
import sqlite3
import sys
import tempfile
import time
from contextlib import closing
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import build  # noqa: E402

WRITER_QUIET_SECONDS = 30 * 60


def parse_built(value: str) -> float:
    """Parse the explicit EST/EDT offset or the ISO fallback."""
    v = value.strip()
    try:
        t = dt.datetime.fromisoformat(v)
        return t.timestamp() if t.tzinfo else t.replace(tzinfo=dt.timezone.utc).timestamp()
    except ValueError:
        pass
    clock = dt.datetime.strptime(v.rsplit(" ", 1)[0], "%Y-%m-%d %I:%M %p")
    offset = {"EST": -5, "EDT": -4}[v.rsplit(" ", 1)[1]]
    return clock.replace(tzinfo=dt.timezone(dt.timedelta(hours=offset))).timestamp()


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description="Re-redact stored segment text in the published transcript store.")
    ap.add_argument("--store-root", type=Path, default=build.DEFAULT_STORE_ROOT)
    ap.add_argument("--dry-run", action="store_true", help="report counts and affected ids; write nothing")
    a = ap.parse_args(argv)

    import fcntl  # the daily writer uses Linux flock
    lock = Path(os.environ.get("AI_TRANSCRIPT_STORE_LOCK") or build.DEFAULT_DB.with_name("writer.lock"))
    lock.parent.mkdir(parents=True, exist_ok=True)
    with lock.open("a") as handle:
        try:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise SystemExit("another transcript-store writer is running") from None
        with tempfile.TemporaryDirectory() as temp:
            if Path(temp).resolve().is_relative_to(a.store_root.resolve()):
                raise SystemExit("local staging directory must be outside the published store")
            return run(a, Path(temp))


def run(a, temp):
    ptr_path = a.store_root / "CURRENT.json"
    try:
        ptr = json.loads(ptr_path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        raise SystemExit(f"no CURRENT.json under {a.store_root}") from None
    src = a.store_root / ptr["file"]
    if not src.is_file():
        raise SystemExit(f"published db missing: {ptr['file']}")
    staged = temp / "snapshot.db"
    shutil.copyfile(src, staged)
    if build.sha256_file(staged) != ptr.get("sha256"):
        raise SystemExit(f"published db does not match CURRENT.json sha256: {ptr['file']}")
    with closing(sqlite3.connect(staged)) as conn:
        plan = build.scrub(conn)
    result = {"source": ptr["file"], "built": ptr["built"], "segments": plan["segments"],
              "changed": len(plan["affected"]), "by_kind": plan["by_kind"],
              "affected": [{"id": x["id"], "by_kind": x["by_kind"]} for x in plan["affected"]]}
    if a.dry_run:
        result["dry_run"] = True
        print(json.dumps(result, indent=1))
        return 0
    older = [p for p in src.parent.glob("store-*.db") if p != src]
    if plan["affected"]:
        built_age = time.time() - parse_built(ptr["built"])
        if built_age < WRITER_QUIET_SECONDS:
            raise SystemExit(f"published store built less than 30 minutes ago ({ptr['built']}); retry after the writer-race window")
        with closing(sqlite3.connect(staged)) as conn:
            build.apply_plan(conn, plan)
            check = conn.execute("PRAGMA integrity_check").fetchone()[0]
            if check != "ok":
                raise RuntimeError(f"integrity_check failed: {check}")
            conn.execute("PRAGMA journal_mode=DELETE")
        ptr = build.publish_staged(staged, a.store_root, build.utc_stamp(), ptr.get("schema", build.SCHEMA_VERSION))
        older.append(src)
    for previous in older:
        if previous != src:
            shutil.copyfile(previous, staged)
            with closing(sqlite3.connect(staged)) as conn:
                if not build.scrub(conn)["affected"]:
                    continue
        backup = a.store_root / "retired" / build.sha256_file(previous)
        backup.mkdir(parents=True, exist_ok=True)
        os.replace(previous, backup / previous.name)
    result.update(ptr)
    print(json.dumps(result, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())

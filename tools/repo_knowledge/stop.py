"""Local completion evidence only. Never authorizes a send or execution."""
import json
import os
from pathlib import Path
import time

from tools.repo_knowledge import capture, catalog, delivery


def location(root, task, session):
    if not capture.TOKEN.fullmatch(session):
        raise ValueError("invalid session")
    project = catalog.identity(root)[0]
    return capture.private_dir(project, task) / (capture.sha(session.encode()) + ".receipt")


def record(root, task, session, guard, payload, target, binding, receipt, paths):
    decision = guard.verify(payload, target, binding, receipt)
    if not decision.allowed or len(paths) != len(payload.attachments):
        raise ValueError("no final check")
    files = {}
    for path, attachment in zip(paths, payload.attachments):
        if (not path.is_absolute() or path.is_symlink() or path.name != attachment.filename
                or path.read_bytes() != attachment.data):
            raise ValueError("changed attachment")
        files[str(path)] = capture.sha(attachment.data)
    evidence = dict(message=capture.sha(payload.message), expires=receipt.expires_at,
                    signature=receipt.signature, files=files, principal=capture.principal(),
                    revision=capture.current_revision(root))
    if not evidence["revision"]:
        raise ValueError("unverified revision")
    dest = location(root, task, session)
    tmp = dest.with_suffix("." + os.urandom(16).hex())
    with tmp.open("xb") as stream:
        stream.write(capture.packed(evidence))
        stream.flush()
        os.fsync(stream.fileno())
    os.replace(tmp, dest)


def matches(root, task, session, message):
    try:
        dest = location(root, task, session)
        if dest.is_symlink() or not dest.is_file():
            return False
        saved = json.loads(dest.read_bytes(), object_pairs_hook=catalog.unique)
        if (saved["principal"] != capture.principal() or saved["expires"] <= time.time()
                or saved["message"] != capture.sha(message) or not saved["signature"]
                or not saved["revision"] or saved["revision"] != capture.current_revision(root)):
            return False
        for name, expected in saved["files"].items():
            path = Path(name)
            if path.is_symlink() or capture.sha(path.read_bytes()) != expected:
                return False
        return True
    except (OSError, TypeError, KeyError, ValueError):
        return False

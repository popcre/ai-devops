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
    evidence = dict(task=task, session=session, message=capture.sha(payload.message), expires=receipt.expires_at,
                    signature=receipt.signature, files=files, principal=capture.principal(),
                    revision=capture.current_revision(root))
    if not evidence["revision"]:
        raise ValueError("unverified revision")
    dest = location(root, task, session)
    tmp = dest.with_suffix("." + os.urandom(16).hex())
    with tmp.open("xb") as stream:
        # Detect local corruption. Only the independent receiver can authorize
        # an actual use, via DeliveryGuard.verify against the current grant.
        stream.write(capture.packed(dict(evidence=evidence, checksum=capture.sha(capture.packed(evidence)))))
        stream.flush()
        os.fsync(stream.fileno())
    os.replace(tmp, dest)


def matches(root, task, session, message):
    try:
        dest = location(root, task, session)
        if dest.is_symlink() or not dest.is_file() or dest.stat().st_nlink != 1:
            return False
        envelope = json.loads(dest.read_bytes(), object_pairs_hook=catalog.unique)
        saved = envelope["evidence"]
        if (envelope["checksum"] != capture.sha(capture.packed(saved))
                or saved["task"] != task or saved["session"] != session
                or not isinstance(saved["files"], dict) or type(saved["expires"]) is not int
                or not delivery.HEX_DIGEST.fullmatch(saved["signature"])):
            return False
        if (saved["principal"] != capture.principal() or saved["expires"] <= time.time()
                or saved["message"] != capture.sha(message) or not saved["signature"]
                or not saved["revision"] or saved["revision"] != capture.current_revision(root)):
            return False
        for name, expected in saved["files"].items():
            path = Path(name)
            if (not path.is_absolute() or path.is_symlink() or not path.is_file()
                    or path.stat().st_size > delivery.MAX_BYTES or capture.sha(path.read_bytes()) != expected):
                return False
        return True
    except (OSError, TypeError, KeyError, ValueError):
        return False

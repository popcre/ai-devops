"""Local completion evidence only. Never authorizes a send or execution."""
import json
import os
import subprocess
from pathlib import Path
import time
from dataclasses import asdict

from tools.repo_knowledge import capture, catalog, delivery


class Unverified(ValueError):
    """The working copy cannot prove a receipt. The text is the reason to report."""


def revision_problem(root):
    if capture.current_revision(root):
        return ""
    return "worktree-out-of-date" if capture.official_revision(root) else "official-revision-unavailable"


def why_unusable(root, session):
    """Why a receipt that was saved for this session does not count, when the working copy is the reason."""
    try:
        problem = location(root, task_id(session), session).is_file() and revision_problem(root)
    except (OSError, ValueError, subprocess.SubprocessError):
        return ""
    return f"; the saved receipt does not count here ({problem})" if problem else ""


def task_id(session):
    return os.getenv("AI_KB_TASK") or "delivery-" + capture.sha(session.encode())[:32]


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
                    receipt=asdict(receipt), target=asdict(target), binding=asdict(binding),
                    operation=payload.requested_operation, label=payload.label, order=list(files),
                    signature=receipt.signature, files=files, principal=capture.principal(),
                    revision=capture.current_revision(root))
    if not evidence["revision"]:
        raise Unverified(revision_problem(root) or "official-revision-unavailable")
    dest = location(root, task, session)
    tmp = dest.with_suffix("." + os.urandom(16).hex())
    with tmp.open("xb") as stream:
        # Bind the task and file paths too. This still grants no send authority.
        stream.write(capture.packed(dict(evidence=evidence, checksum=guard.sign({"stop": evidence}))))
        stream.flush()
        os.fsync(stream.fileno())
    os.replace(tmp, dest)


def matches(root, task, session, message, *, guard):
    try:
        dest = location(root, task, session)
        if dest.is_symlink() or not dest.is_file() or dest.stat().st_nlink != 1:
            return False
        envelope = json.loads(dest.read_bytes(), object_pairs_hook=catalog.unique)
        saved = envelope["evidence"]
        if (guard is None or envelope["checksum"] != guard.sign({"stop": saved})
                or saved["task"] != task or saved["session"] != session
                or not isinstance(saved["files"], dict) or type(saved["expires"]) is not int
                or not delivery.HEX_DIGEST.fullmatch(saved["signature"])):
            return False
        if (saved["principal"] != capture.principal() or saved["expires"] <= time.time()
                or saved["message"] != capture.sha(message) or not saved["signature"]
                or not saved["revision"] or saved["revision"] != capture.current_revision(root)):
            return False
        if (len(saved["order"]) != len(saved["files"])
                or (os.getenv("AI_KB_REQUIRE_FILE") == "1" and not saved["files"])):
            return False
        attachments = []
        for name in saved["order"]:
            expected = saved["files"][name]
            path = Path(name)
            if (not path.is_absolute() or path.is_symlink() or not path.is_file()
                    or path.stat().st_size > delivery.MAX_BYTES):
                return False
            data, _ = delivery.read_file(path)
            if capture.sha(data) != expected:
                return False
            attachments.append(delivery.Attachment(path.name, data))
        payload = delivery.Payload(message, tuple(attachments), saved["label"], saved["operation"])
        receipt = delivery.Receipt(**saved["receipt"])
        return (saved["signature"] == receipt.signature and saved["expires"] == receipt.expires_at
                and guard.verify(payload, delivery.Target(**saved["target"]),
                                 delivery.Binding(**saved["binding"]), receipt).allowed)
    except (OSError, TypeError, KeyError, ValueError):
        return False

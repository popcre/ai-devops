"""Recheck a completed private trial outside the subject's mount namespace."""
import argparse
import json
import tempfile
from pathlib import Path

from tools.repo_knowledge import artifact_audit, evaluator, sections, snapshot, trial_evidence


def replay(packet, digest, folder, expected_boundary, base_digest):
    cases = evaluator.verify(packet, digest)
    record = evaluator.read_json(folder / "result.json")
    key = record["case"]
    case = cases[key]
    receipt = evaluator.read_json(folder.parent / "receipt.json")
    view = folder / "view"
    if (record["freeze"] != digest or record["boundary_id"] != expected_boundary
            or record["base"] != base_digest or record["snapshot"] != snapshot.digest(view)):
        raise ValueError("Trial identity or snapshot mismatch")
    workflow = next(item["workflow"] for item in evaluator.read_json(packet / "runner-index.json")
                    if item["id"] == key)
    app = snapshot.APPS[workflow]
    diagnostics = (folder / "diagnostic").read_text()
    if "Verified global and application guides and skill directory" not in diagnostics:
        raise ValueError("Startup was not verified")
    sources = {"/sources/" + p.relative_to(view).as_posix(): p.read_text(encoding="utf-8")
               for p in view.rglob("*.md") if p.is_file()}
    evidence = trial_evidence.inspect_trial(folder / "events", record["exit"], receipt,
                                             expected_boundary, working_directory="/sources/" + app,
                                             known_sources=sources)
    if not evidence["valid"]:
        return {"case": key, "valid": False, "reason": evidence["reason"]}
    observed = sections.passages(folder / "events", view)
    outputs = folder / "outputs"
    audit = artifact_audit.audit(outputs, case)
    structural = any(audit[name] for name in (
        "unexpected_artifacts", "missing_artifacts", "workbooks_rejected"))
    with tempfile.TemporaryDirectory() as tmp:
        directory = Path(tmp)
        trial_evidence.write_observations(directory, evidence)
        with (directory / "reads.txt").open("a", encoding="utf-8") as stream:
            for row in observed:
                stream.write(f"{row['file']} # {row['section']} lines {row['lines']}\n")
        grades = evaluator.grade(outputs, case, directory)
    return {"case": key, "valid": True, "workflow": workflow, "audit": audit,
            "requires_prose_review": bool(audit["manual_prose_reviews"]),
            "structural_failure": structural, "frozen_grades": grades,
            "passages": observed, "observations": evidence["observations"],
            "seconds": record["seconds"], "usage": evidence["usage"]}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    for arg in ("packet", "folder"):
        parser.add_argument(arg, type=Path)
    for arg in ("digest", "expected_boundary", "base_digest"):
        parser.add_argument("--" + arg.replace("_", "-"), required=True)
    print(json.dumps(replay(**vars(parser.parse_args())), indent=2))

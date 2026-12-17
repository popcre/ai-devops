"""Synthetic outcome controls. Application regressions run separately in each owner."""
import unittest
import sqlite3
from unittest.mock import patch

from tools.repo_knowledge import retrieve, sqlite_index
from tools.repo_knowledge.tests.test_retrieve import decision


class PilotWorkflows(unittest.TestCase):
    def test_buyer_roundtrip(self):
        import csv
        import tempfile
        from pathlib import Path
        from tools.repo_knowledge import evaluator
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "import.csv"
            # The first relationship lost eligibility after export.
            remaining = [["Pat", "B", "B-3"]]
            check = {"path": path.name, "kind": "csv", "exact_rows": remaining}
            for extra, status in (([], "pass"), ([["Pat", "A", "A-1"]], "fail"),
                                  ([["Pat", "B", "A-1"]], "fail")):
                with path.open("w", newline="") as stream:
                    csv.writer(stream).writerows(remaining + extra)
                self.assertEqual(evaluator.grade_check(path.parent, check)["status"], status)

    def test_division_scope(self):
        ancestry = decision("tree", ["MG01", "MG06"], scope="mg-ancestry",
                            excludes=["Shared child identity across different parent chains"])
        division = decision("division", ["MG", "division"], scope="mg-division",
                            excludes=["Existing branches outside division scope"])
        other = decision("contact", ["buyer", "import", "export"])
        for engine in ("direct", "sqlite"):
            result = retrieve.select([ancestry, division, other], "import MG06 changes", engine=engine)
            self.assertEqual({r["id"] for r in result["decisions"]}, {"demo.tree", "demo.division"})
            self.assertTrue(all(r["excludes"] for r in result["decisions"]))

    def test_portal_exception(self):
        baseline = decision("identity", ["licensor"], includes=["Distinct licensors"])
        exception = decision("portal", ["submission branch"], kind="exception",
                             exception_to=[baseline["id"]], excludes=["Extending portal identity to royalties"])
        result = retrieve.select([baseline, exception], "submission branch")
        self.assertEqual(len(result["decisions"]), 2)
        self.assertEqual(result["decisions"][1]["exception_to"], [baseline["id"]])

    def test_partial_delivery(self):
        record = decision("invoice", ["invoice", "billed"], includes=["Billed units"],
                          excludes=["Complete shipment", "Customer receipt"])
        hit = retrieve.select([record], "Does this invoice establish customer receipt?")
        self.assertEqual(hit["decisions"][0]["excludes"], record["excludes"])

    def test_rollback(self):
        row = decision("buyer", ["buyer"])
        direct = retrieve.select([row], "buyer")
        with patch.object(sqlite_index, "lookup", side_effect=sqlite3.DatabaseError("bad index")):
            self.assertEqual(retrieve.select([row], "buyer", engine="sqlite"), direct)
        self.assertEqual(retrieve.select([row], "buyer"), direct)

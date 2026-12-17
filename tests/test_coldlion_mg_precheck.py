"""Offline tests for skills/shared/coldlion-mg-changes/mg_precheck.py (no network)."""
import importlib.util
import pathlib
import unittest

SPEC = importlib.util.spec_from_file_location(
    "mg_precheck", pathlib.Path(__file__).resolve().parents[1] / "skills/shared/coldlion-mg-changes/mg_precheck.py")
mg = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(mg)


def code(div, t, c, name, cat, active="Y"):
    return {"div": div, "type": t, "code": c, "name": name, "cat": cat, "active": active}


CODES = [
    code("EH001", "02", "C1", "Chest", "Storage"),
    code("SP001", "03", "G", "Greyboard Book", "Storage"),
    code("SP001", "03", "U", "Greyboard Suitcase", ""),
    code("SP001", "03", "U2", "Suede/PU Leather", "Storage"),
    code("SP001", "03", "P12", "Rubber Plain Print", "Floor"),
    code("SP001", "03", "R6", "Rubber w/ plain print", "Floor", "N"),
    code("CW001", "05", "NA", "NASA", "", "N"),
]


def levels(row):
    return [lvl for lvl, _ in mg.check(row, CODES)]


def row(action, div, t, cat, c, name=""):
    return {"action": action, "division": div, "mg_type": t, "category": cat, "code": c, "name": name, "item": ""}


class PrecheckTests(unittest.TestCase):
    def test_norm_ignores_filler_and_order(self):
        self.assertEqual(mg.norm("Rubber w/ plain print"), mg.norm("Rubber Plain Print"))

    def test_add_same_name_other_code_blocks(self):
        self.assertIn("BLOCK", levels(row("add", "EH001", "02", "Storage", "C", "Chest")))

    def test_add_same_name_blank_category_blocks(self):
        self.assertIn("BLOCK", levels(row("add", "SP001", "03", "Storage", "U2", "Greyboard Suitcase")))

    def test_add_taken_code_blocks(self):
        res = mg.check(row("add", "SP001", "03", "Storage", "U2", "Greyboard Suitcase"), CODES)
        self.assertTrue(any("Suede/PU Leather" in m for _, m in res))

    def test_switch_on_duplicate_blocks(self):
        self.assertIn("BLOCK", levels(row("on", "SP001", "03", "Floor", "R6")))

    def test_switch_off_already_off_is_done(self):
        self.assertIn("DONE", levels(row("off", "CW001", "05", "", "NA", "NASA")))

    def test_new_unique_code_passes(self):
        self.assertNotIn("BLOCK", levels(row("add", "SP001", "03", "Storage", "Z9", "Bamboo Lid")))


if __name__ == "__main__":
    unittest.main()

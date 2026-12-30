"""Offline tests for skills/shared/coldlion-mg-changes/mg_precheck.py (no network)."""
import importlib.util
import pathlib
import unittest
from unittest import mock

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


def row(action, div, t, cat, c, name="", parent="P Hard storage > F1 Lift-off"):
    return {"action": action, "division": div, "mg_type": t, "category": cat, "code": c, "name": name, "item": "",
            "parent": parent}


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

    def test_mg03_add_without_full_parent_blocks(self):
        for parent in (None, "", " ", "P Hard storage", "P Hard storage >", "> F1 Lift-off", "P > F1 > G2"):
            for t in ("03", "3"):
                with self.subTest(parent=parent, t=t):
                    res = mg.check(row("add", "SP001", t, "Storage", "Z9", "Bamboo Lid", parent), CODES)
                    self.assertEqual([lvl for lvl, _ in res], ["BLOCK"])
                    self.assertIn("no parent", res[0][1])
        old_csv = row("add", "SP001", "03", "Storage", "Z9", "Bamboo Lid")
        del old_csv["parent"]
        self.assertIn("BLOCK", levels(old_csv))

    def test_same_name_mg03_needs_a_different_parent(self):
        def node(t, c, name, parent):
            return {"division": "SP001", "mg_type": t, "category": "Storage", "code": c, "name": name, "parent": parent}

        codes = [code("SP001", "03", "N1", "Nonwoven", "Storage"), code("SP001", "03", "X1", "Oxford", "Storage")]
        tree = [node("02", "C1", "Chest", "N Soft storage"), node("02", "C1", "Chest", "P Hard storage"),
                node("02", "U1", "Collapsible Cube", "N Soft storage"), node("03", "N1", "Nonwoven", "N Soft storage > U1 Collapsible Cube")]

        def blocks(c, parent, tree=tree, name="Nonwoven"):
            return [m for lvl, m in mg.check(row("add", "SP001", "03", "Storage", c, name, parent), codes, tree) if lvl == "BLOCK"]

        self.assertEqual(blocks("N9", "N Soft storage > C1 Chest"), [])
        # The same MG02 name under another MG01 is a different parent.
        hard = tree + [node("03", "N1", "Nonwoven", "P Hard storage > C1 Chest")]
        self.assertEqual(blocks("N9", "N Soft storage > C1 Chest", hard), [])
        self.assertIn("already has a value", blocks("N9", "P Hard storage > C1 Chest", hard)[0])
        self.assertIn("already has a value", blocks("N9", "N Soft storage > U1 Collapsible Cube")[0])
        self.assertIn("already exists in", blocks("X1", "N Soft storage > C1 Chest")[0])
        self.assertIn("tree CSV", blocks("N9", "N Soft storage > C1 Chest", None)[0])
        self.assertIn("matches 0", blocks("N9", "N Soft storage > Z1 Nothing")[0])
        self.assertIn("no parent in DesignFlow", blocks("X9", "N Soft storage > C1 Chest", name="Oxford")[0])

    def test_same_parent_blocks_blank_category_and_recent_rename(self):
        parent = "P Hard storage > F1 Lift-off"
        home = dict(division="SP001", mg_type="02", category="Storage", code="F1",
                    name="Lift-off", parent="P Hard storage")
        proposal = row("add", "SP001", "03", "Storage", "Z9", "Greyboard Suitcase")
        for category, mirrored_name in (("", "Greyboard Suitcase"), ("Storage", "Old name")):
            with self.subTest(category=category, mirrored_name=mirrored_name):
                codes = [code("SP001", "03", "U", proposal["name"], category)]
                child = dict(home, mg_type="03", category=category, code="U", name=mirrored_name, parent=parent)
                result = mg.check(proposal, codes, [home, child])
                self.assertIn("BLOCK", [level for level, _ in result])
                child["parent"] = "N Soft storage > U1 Collapsible Cube"
                self.assertNotIn("BLOCK", [level for level, _ in mg.check(proposal, codes, [home, child])])

    def test_parent_is_required_only_on_mg03_adds(self):
        self.assertNotIn("BLOCK", levels(row("add", "EH001", "02", "Storage", "Z9", "Bamboo Lid", "")))
        self.assertNotIn("BLOCK", levels(row("off", "SP001", "03", "Floor", "P12", "", "")))

    def test_blank_active_mark_is_read_and_counts_as_active(self):
        feed = [{"mgCode": "S1", "mgDesc": "8x10", "mgCategory": "", "active": mark} for mark in (None, "", " ")]
        feed.append({"mgCode": "S2", "mgDesc": "9x9", "mgCategory": "", "active": "N"})

        def fake_get(path, params):
            # Like ColdLion: a filtered read never returns blank-mark rows.
            if params["divisionCode"] != "CW001":
                return []
            return [x for x in feed if "active" not in params or x["active"] == params["active"]]

        with mock.patch.object(mg, "get", side_effect=fake_get) as get:
            codes = mg.load_codes({"04"})
        self.assertEqual(get.call_count, len(mg.DIVISIONS))
        self.assertEqual([c["active"] for c in codes], ["Y", "Y", "Y", "N"])

        def found(*args):
            return [lvl for lvl, _ in mg.check(row(*args), codes)]

        self.assertIn("BLOCK", found("add", "CW001", "04", "", "S9", "8x10"))
        self.assertIn("DONE", found("add", "CW001", "04", "", "S1", "8x10"))
        self.assertIn("DONE", found("on", "CW001", "04", "", "S1"))
        self.assertNotIn("DONE", found("off", "CW001", "04", "", "S1"))
        item = [{"itemNo": "X1", "divisionCode": "CW001", "active": "Y", "merchGroup04": "S2"}]
        with mock.patch.object(mg, "get", return_value=item):
            self.assertNotIn("BLOCK", [lvl for lvl, _ in mg.check({**row("item", "CW001", "04", "", "S1"), "item": "X1"}, codes)])


if __name__ == "__main__":
    unittest.main()

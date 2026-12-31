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
        self.assertIn("already has its own value", blocks("N9", "P Hard storage > C1 Chest", hard)[0])
        self.assertIn("already has its own value", blocks("N9", "N Soft storage > U1 Collapsible Cube")[0])
        self.assertIn("already exists in", blocks("X1", "N Soft storage > C1 Chest")[0])
        self.assertIn("tree CSV", blocks("N9", "N Soft storage > C1 Chest", None)[0])
        self.assertIn("matches 0", blocks("N9", "N Soft storage > Z1 Nothing")[0])
        self.assertIn("no parent in DesignFlow", blocks("X9", "N Soft storage > C1 Chest", name="Oxford")[0])

    def test_same_parent_checks_live_name_even_before_nightly_copy(self):
        proposal = row("add", "SP001", "03", "Storage", "N9", "Nonwoven")
        home = row("", "SP001", "02", "Storage", "F1", "Lift-off", "P Hard storage")
        for category, old_name in (("", "Nonwoven"), ("Storage", "Old name"), ("", "Old name")):
            with self.subTest(category=category, old_name=old_name):
                codes = [code("SP001", "03", "N1", "Nonwoven", category)]
                child = row("", "SP001", "03", category, "N1", old_name)
                result = mg.check(proposal, codes, [home, child])
                self.assertTrue(any(level == "BLOCK" and "own value" in msg for level, msg in result))
                if category == "":
                    same_code = mg.check({**proposal, "code": "N1"}, codes, [home, child])
                    self.assertIn("BLOCK", [level for level, _ in same_code])
                child["parent"] = "N Soft storage > U1 Collapsible Cube"
                self.assertNotIn("BLOCK", [level for level, _ in mg.check(proposal, codes, [home, child])])

    def test_new_code_may_replace_a_borrowed_code(self):
        def node(t, c, name, parent, items="", cat="Wall"):
            return {"division": "CW001", "mg_type": t, "category": cat, "code": c, "name": name, "parent": parent, "items": items}

        canvas, prints, leaner = "A Stretched/Box > A2 Canvas", "B Framed > R1 Print", "C Plaque > P1 Leaner"
        codes = [code("CW001", "03", c, n, "Wall") for c, n in
                 (("01", "None"), ("T4", "Handpaint"), ("D6", "LED"), ("E1", "LED"), ("Z1", "Even"), ("M2", "MDF"))]
        codes.append(code("CW001", "03", "M1", "MDF", "Storage"))
        tree = [node("02", "A2", "Canvas", "A Stretched/Box"), node("02", "R1", "Print", "B Framed"),
                node("02", "P1", "Leaner", "C Plaque"),
                node("03", "01", "None", canvas, "300"), node("03", "01", "None", prints, "9"),
                node("03", "T4", "Handpaint", prints, "0"),
                node("03", "T4", "Handpaint", "J Object > F4 Figural", "50", cat="Tabletop"),
                node("03", "D6", "LED", canvas, "40"), node("03", "D6", "LED", leaner, "5"),
                node("03", "E1", "LED", prints, "7"), node("03", "E1", "LED", leaner, "0"),
                node("03", "Z1", "Even", canvas, "4"), node("03", "Z1", "Even", prints, "4"),
                node("03", "M2", "MDF", prints, "1")]

        def run(name, parent, tree=tree, codes=codes):
            res = mg.check(row("add", "CW001", "03", "Wall", "W9", name, parent), codes, tree)
            return [m for lvl, m in res if lvl == "BLOCK"], " ".join(m for lvl, m in res if lvl == "INFO")

        blocked, info = run("None", prints)
        self.assertEqual(blocked, [])
        self.assertIn("replaces the shared code 01", info)
        # Both borrowed links under one MG02 are replaced.
        blocked, info = run("LED", leaner)
        self.assertEqual(blocked, [])
        self.assertIn("shared code D6", info)
        self.assertIn("shared code E1", info)
        # The main parent, a code with one parent in its category, and an equal count keep their value.
        self.assertIn("own value with this name (01)", run("None", canvas)[0][0])
        self.assertIn("own value with this name (T4)", run("Handpaint", prints)[0][0])
        self.assertIn("own value", run("Even", prints)[0][0])
        # One own value blocks even beside a borrowed one.
        self.assertIn("(L2)", run("LED", leaner, tree + [node("03", "L2", "LED", leaner, "1")])[0][0])
        # A tree without item counts proves nothing.
        old = [{k: v for k, v in t.items() if k != "items"} for t in tree]
        self.assertIn("own value", run("None", prints, old)[0][0])
        # Only an unplaced value of the requested category blocks.
        self.assertEqual(run("MDF", leaner)[0], [])
        unplaced = codes + [code("CW001", "03", "M7", "MDF", "Wall")]
        self.assertIn("code M7 has no parent", run("MDF", leaner, codes=unplaced)[0][0])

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

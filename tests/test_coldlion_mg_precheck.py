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

    def test_parent_is_required_on_mg02_and_mg03_adds_only(self):
        for parent in (None, "", " ", "P Hard storage > F1 Lift-off"):
            res = mg.check(row("add", "EH001", "02", "Storage", "Z9", "Bamboo Lid", parent), CODES)
            self.assertEqual([lvl for lvl, _ in res], ["BLOCK"])
            self.assertIn("'MG01' this MG02", res[0][1])
        self.assertNotIn("BLOCK", levels(row("add", "EH001", "02", "Storage", "Z9", "Bamboo Lid", "P Hard storage")))
        self.assertNotIn("BLOCK", levels(row("add", "CW001", "05", "", "Z9", "Bamboo Lid", "")))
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


SOFT, HARD = "N Soft storage", "P Hard storage"


def node(t, c, name, parent, items="0", cat="Storage"):
    return {"division": "SP001", "mg_type": t, "category": cat, "code": c, "name": name, "parent": parent, "items": items}


class ParentAndSplitTests(unittest.TestCase):
    """The same name under another parent, a missing parent, and a declared split, at MG02 and MG03."""

    codes = [code("SP001", "01", "N", "Soft storage", "Storage"), code("SP001", "01", "P", "Hard storage", "Storage"),
             code("SP001", "01", "R", "Other storage", "Storage"), code("SP001", "01", "F", "Block", "Tabletop"),
             code("SP001", "02", "C1", "Chest", "Storage"), code("SP001", "02", "H1", "Hamper", "Storage"),
             code("SP001", "02", "L1", "Lift-off", "Storage"),
             code("SP001", "03", "X1", "Oxford", "Storage"), code("SP001", "03", "G2", "Greyboard", "Storage"),
             code("SP001", "03", "U", "Suitcase", ""),
             code("SP001", "03", "T7", "Slate", "Tabletop"), code("SP001", "03", "M4", "Marble", "Tabletop"),
             code("SP001", "03", "M4", "Mesh", "Storage")]
    # By item count alone, Hard storage owns C1 and its Chest owns G2.
    tree = [node("02", "C1", "Chest", SOFT, "100"), node("02", "C1", "Chest", HARD, "150"),
            node("02", "H1", "Hamper", SOFT, "20"), node("02", "L1", "Lift-off", HARD, "30"),
            node("03", "X1", "Oxford", f"{SOFT} > H1 Hamper", "20"),
            node("03", "G2", "Greyboard", f"{HARD} > C1 Chest", "150"), node("03", "G2", "Greyboard", f"{HARD} > L1 Lift-off", "36"),
            node("03", "U", "Suitcase", f"{HARD} > L1 Lift-off", "1", cat="")]

    def add(self, t, c, name, parent, split=None):
        r = row("add", "SP001", t, "Storage", c, name, parent)
        return r if split is None else {**r, "split": split}

    def run_rows(self, *rows, tree=None):
        return [mg.check(r, self.codes, self.tree if tree is None else tree, rows) for r in rows]

    def blocks(self, *rows, tree=None):
        return [m for lvl, m in self.run_rows(*rows, tree=tree)[0] if lvl == "BLOCK"]

    def test_same_name_under_another_parent_passes_at_both_levels(self):
        self.assertEqual(self.blocks(self.add("02", "H9", "Hamper", HARD)), [])
        self.assertEqual(self.blocks(self.add("2", "C9", "Chest", "R Other storage")), [])  # an MG01 without any MG02
        self.assertEqual(self.blocks(self.add("03", "X9", "Oxford", f"{HARD} > L1 Lift-off")), [])
        # The two parents have the same MG02 name; only the MG01 differs.
        self.assertEqual(self.blocks(self.add("03", "G9", "Greyboard", f"{SOFT} > C1 Chest")), [])

    def test_same_name_under_the_same_parent_blocks_at_both_levels(self):
        self.assertIn("own value with this name (H1)", self.blocks(self.add("02", "H9", "Hamper", SOFT))[0])
        self.assertIn("own value with this name (X1)", self.blocks(self.add("03", "X9", "Oxford", f"{SOFT} > H1 Hamper"))[0])
        # A value whose category is blank in ColdLion is still that parent's own value.
        self.assertIn("own value with this name (U)", self.blocks(self.add("03", "U9", "Suitcase", f"{HARD} > L1 Lift-off"))[0])
        self.assertIn("tree CSV", mg.check(self.add("02", "H9", "Hamper", HARD), self.codes)[0][1])

    def test_add_uses_coldlion_name_before_tree_refresh(self):
        same, other = f"{SOFT} > H1 Hamper", f"{HARD} > L1 Lift-off"
        for c, name, parent, elsewhere in (("X1", "Oxford", same, other), ("U", "Suitcase", other, same)):
            with self.subTest(code=c):
                stale = [{**n, "name": "Nonwoven"} if n["code"] == c else n for n in self.tree]
                self.assertIn(f"own value with this name ({c})", self.blocks(self.add("03", "Z9", name, parent), tree=stale)[0])
                self.assertEqual(self.blocks(self.add("03", "Z9", name, elsewhere), tree=stale), [])

    def test_a_link_stored_twice_counts_its_items_together(self):
        twice = self.tree + [node("02", "H1", "Hamper", HARD, "15"), node("02", "H1", "Hamper", HARD, "15")]
        self.assertIn("own value", self.blocks(self.add("02", "H9", "Hamper", HARD), tree=twice)[0])  # 30 against 20
        self.assertEqual(self.blocks(self.add("02", "H9", "Hamper", SOFT), tree=twice), [])

    def test_a_parent_that_does_not_exist_blocks_even_a_new_name(self):
        self.assertIn("not an MG01 of SP001", self.blocks(self.add("02", "Z9", "Bamboo", "F Block"))[0])
        self.assertIn("not an MG01 of SP001", self.blocks(self.add("02", "Z9", "Bamboo", "P"))[0])
        self.assertIn("matches 0 MG02", self.blocks(self.add("03", "Z9", "Bamboo", f"{HARD} > H1 Hamper"))[0])

    def test_taken_code_blocks_at_both_levels(self):
        self.assertIn("already exists in", self.blocks(self.add("02", "L1", "Bamboo", SOFT))[0])
        self.assertIn("already exists in", self.blocks(self.add("03", "X1", "Bamboo", f"{HARD} > L1 Lift-off"))[0])
        # The same code and name under another parent is a taken code, not work already done.
        self.assertIn(f"under {SOFT}", self.blocks(self.add("02", "H1", "Hamper", HARD))[0])
        self.assertIn(f"under {SOFT} > H1", self.blocks(self.add("03", "X1", "Oxford", f"{HARD} > L1 Lift-off"))[0])

    def test_already_there_is_done_at_both_levels(self):
        for r in (self.add("02", "H1", "Hamper", SOFT), self.add("03", "X1", "Oxford", f"{SOFT} > H1 Hamper")):
            self.assertEqual({lvl for lvl, _ in self.run_rows(r)[0]} & {"BLOCK", "DONE"}, {"DONE"})

    def test_declared_split_passes_and_is_shown(self):
        for t, c, name, parent, split in (
                ("02", "C5", "Chest", HARD, f"C1 stays with {SOFT}"),
                ("03", "G6", "Greyboard", f"{HARD} > C1 Chest", f"G2 stays with {HARD} > L1 Lift-off")):
            with self.subTest(t=t):
                self.assertIn("already has its own value", self.blocks(self.add(t, c, name, parent))[0])
                res = self.run_rows(self.add(t, c, name, parent, split))[0]
                self.assertNotIn("BLOCK", [lvl for lvl, _ in res])
                shown = [m for lvl, m in res if lvl == "SPLIT"]
                self.assertEqual(len(shown), 1)
                self.assertIn(split.split(" stays with ")[1], shown[0])
                self.assertIn(f"{c} replaces it under '{parent}'", shown[0])

    def test_split_needs_both_links_in_one_category(self):
        keeper = f"{SOFT} > H1 Hamper"
        split = self.add("03", "U9", "Suitcase", f"{HARD} > L1 Lift-off", f"U stays with {keeper}")
        link = node("03", "U", "Suitcase", keeper)
        self.assertIn("not linked", self.blocks(split, tree=self.tree + [link])[0])
        self.assertEqual(self.blocks(split, tree=self.tree + [{**link, "category": ""}]), [])

    def test_wrong_split_blocks(self):
        for t, name, parent, split, why in (
                ("02", "Chest", HARD, "C1", "cannot read"),
                ("02", "Chest", HARD, f"L1 stays with {SOFT}", "not a value named"),
                ("02", "Chest", HARD, f"C1 stays with {HARD}", "not linked to another parent"),
                ("02", "Chest", HARD, "C1 stays with R Other storage", "not linked to another parent"),
                ("03", "Greyboard", f"{HARD} > C1 Chest", f"X1 stays with {SOFT} > H1 Hamper", "not a value named"),
                ("03", "Greyboard", f"{HARD} > C1 Chest", f"G2 stays with {SOFT} > H1 Hamper", "not linked to another parent")):
            with self.subTest(split=split):
                self.assertIn(why, self.blocks(self.add(t, "Z9", name, parent, split))[0])
        # A split does not excuse a second value the parent really owns.
        both = self.tree + [node("02", "C2", "Chest", HARD, "1")]
        self.assertIn("(C2)", self.blocks(self.add("02", "C5", "Chest", HARD, f"C1 stays with {SOFT}"), tree=both)[0])
        self.assertIn("split column", self.blocks({**row("off", "SP001", "02", "Storage", "C1"), "split": "C1 stays with x"})[0])

    def test_rows_of_one_list_may_not_contradict_each_other(self):
        split = self.add("02", "C5", "Chest", HARD, f"C1 stays with {SOFT}")
        # Soft storage may not also give C1 up, neither by item count nor by a split.
        for other in (self.add("02", "C6", "Chest", SOFT), self.add("02", "C6", "Chest", SOFT, f"C1 stays with {HARD}")):
            self.assertIn("stays with this parent", self.blocks(other, split)[0])
        self.assertIn("same parent twice", self.blocks(split, {**split, "code": "C6"})[0])
        self.assertIn("twice", self.blocks(self.add("03", "Z9", "Bamboo", f"{HARD} > L1 Lift-off"),
                                           self.add("03", "Z9", "Straw", f"{HARD} > L1 Lift-off"))[0])

    def test_duplicate_mg03_uses_resolved_parent(self):
        short = self.add("03", "Z8", "Bamboo", f"{HARD} > C1")
        full = self.add("03", "Z9", "Bamboo", f"{HARD} > C1 Chest")
        for result in self.run_rows(short, full):
            self.assertTrue(any(level == "BLOCK" and "same parent twice" in msg for level, msg in result))
        self.assertEqual(self.blocks(short, {**full, "parent": f"{SOFT} > C1 Chest"}), [])

    def test_mg03_waits_for_an_mg02_requested_in_the_same_list(self):
        child = self.add("03", "G6", "Greyboard", f"{HARD} > C5 Chest")
        self.assertIn("matches 0 MG02", self.blocks(child)[0])
        blocked = self.blocks(child, self.add("02", "C5", "Chest", HARD, f"C1 stays with {SOFT}"))
        self.assertEqual(len(blocked), 1)
        self.assertIn("waits for its parent: MG02 'C5 Chest'", blocked[0])
        arrived = self.tree + [node("02", "C5", "Chest", HARD)]
        self.assertEqual(self.blocks(child, tree=arrived), [])

    def test_item_row_needs_a_code_of_the_items_category(self):
        def run(t, c, mg01="N", *others, cat=""):
            live = [{"itemNo": "TEST0001", "divisionCode": "SP001", "active": "Y", "merchGroup01": mg01}]
            r = {**row("item", "SP001", t, cat, c, parent=""), "item": "TEST0001"}
            with mock.patch.object(mg, "get", return_value=live):
                return mg.check(r, self.codes, self.tree, (r, *others))

        def blocked(*args):
            return " ".join(m for lvl, m in run(*args) if lvl == "BLOCK")

        self.assertEqual(blocked("03", "X1"), "")
        self.assertEqual(blocked("03", "M4"), "")  # in both categories
        self.assertEqual(blocked("03", "U"), "")  # blank category
        self.assertIn("'Slate' in Tabletop, and this item is Storage", blocked("03", "T7"))
        self.assertIn("'Chest' in Storage, and this item is Tabletop", blocked("02", "C1", "F"))
        self.assertIn("has no category", blocked("03", "X1", "n"))
        self.assertEqual(blocked("01", "F"), "")
        # An MG01 change for the same item in the same list decides the category.
        move = {**row("item", "SP001", "01", "", "F", parent=""), "item": "TEST0001"}
        self.assertEqual(blocked("03", "T7", "N", move), "")
        self.assertIn("this item is Tabletop", blocked("03", "X1", "N", move))
        self.assertIn("WARN", [lvl for lvl, _ in run("03", "X1", cat="Wall")])
        # An inactive move is omitted from the workbook. The live MG01 still applies.
        self.codes = [{**c, "active": "N"} if c["code"] == "F" else c for c in self.codes]
        self.assertIn("not an active", blocked("01", "F"))
        self.assertIn("this item is Storage", blocked("03", "T7", "N", move))
        self.assertEqual(blocked("03", "X1", "N", move), "")

    def change(self, action, t, c, name="", parent="", codes=(), tree=()):
        """Findings on an on/rename row, with extra codes and links."""
        r = row(action, "SP001", t, "Storage", c, name, parent)
        return mg.check(r, self.codes + list(codes), None if tree is None else self.tree + list(tree), (r,))

    def test_on_and_rename_compare_names_under_the_same_parent_only(self):
        slot = {"02": (HARD, SOFT, "H1", "Hamper"), "03": (f"{HARD} > L1 Lift-off", f"{SOFT} > H1 Hamper", "X1", "Oxford")}
        for t, (other, same, twin, name) in slot.items():
            for action, was in (("on", name), ("rename", "Bamboo")):
                off = [code("SP001", t, "Z9", was, "Storage", "N" if action == "on" else "Y")]
                with self.subTest(t=t, action=action):
                    res = self.change(action, t, "Z9", name, codes=off, tree=[node(t, "Z9", was, other)])
                    self.assertNotIn("BLOCK", [lvl for lvl, _ in res])
                    self.assertTrue(any(f"code {twin}" in m and "another parent" in m for lvl, m in res if lvl == "INFO"))
                    blocked = [m for lvl, m in self.change(action, t, "Z9", name, codes=off, tree=[node(t, "Z9", was, same)])
                               if lvl == "BLOCK"]
                    self.assertEqual(len(blocked), 1)
                    self.assertIn(f"duplicate under the same parent '{same}': code {twin}", blocked[0])
                    # A code with two parents is compared under both.
                    both = [node(t, "Z9", was, other), node(t, "Z9", was, same)]
                    self.assertIn("BLOCK", [lvl for lvl, _ in self.change(action, t, "Z9", name, codes=off, tree=both)])

    def test_on_and_rename_block_when_a_parent_is_unknown(self):
        slot = {"02": (HARD, SOFT, "Hamper"), "03": (f"{HARD} > L1 Lift-off", f"{SOFT} > H1 Hamper", "Oxford")}
        for t, (other, same, name) in slot.items():
            for action, was in (("on", name), ("rename", "Bamboo")):
                off = [code("SP001", t, "Z9", was, "Storage", "N")]

                def blocked(parent="", codes=off, tree=()):
                    return " ".join(m for lvl, m in self.change(action, t, "Z9", name, parent, codes, tree) if lvl == "BLOCK")

                with self.subTest(t=t, action=action):
                    self.assertIn("tree CSV", blocked(tree=None))
                    self.assertIn("Z9 has no full parent", blocked())
                    self.assertEqual(blocked(other), "")  # the row names it
                    self.assertIn("duplicate under the same parent", blocked(same))
                    self.assertIn("cannot be established", blocked("P"))
                    self.assertIn("but Z9 is under", blocked(same, tree=[node(t, "Z9", was, other)]))
                    # The value it is compared with has no parent.
                    self.assertIn("whose own parent cannot be established",
                                  blocked(other, codes=off + [code("SP001", t, "Z8", name, "Storage")]))

    def test_on_and_rename_other_cases(self):
        lift = f"{HARD} > L1 Lift-off"
        # G2 sits under Lift-off too, but its main parent is Chest.
        res = self.change("rename", "03", "Z9", "Greyboard", codes=[code("SP001", "03", "Z9", "Bamboo", "Storage")],
                          tree=[node("03", "Z9", "Bamboo", lift)])
        self.assertNotIn("BLOCK", [lvl for lvl, _ in res])
        self.assertTrue(any("only borrows it" in m for _, m in res))
        # A blank category does not hide a duplicate.
        res = self.change("rename", "03", "Z9", "Suitcase", codes=[code("SP001", "03", "Z9", "Bamboo", "Storage")],
                          tree=[node("03", "Z9", "Bamboo", lift)])
        self.assertIn("BLOCK", [lvl for lvl, _ in res])
        # Switching on ignores a same-name value that is off; a unique name needs no parent.
        off = [code("SP001", "02", c, "Bamboo", "Storage", "N") for c in ("Z8", "Z9")]
        self.assertNotIn("BLOCK", [lvl for lvl, _ in self.change("on", "02", "Z9", codes=off, tree=None)])

    def test_blank_category_checks_named_categories_in_both_actions(self):
        for action in ("on", "rename"):
            r = row(action, "SP001", "03", "", "U", "Oxford", "")
            codes = [c if c["code"] != "U" or action == "rename" else {**c, "active": "N", "name": "Oxford"}
                     for c in self.codes]
            for parent, expected in ((f"{SOFT} > H1 Hamper", True), (f"{HARD} > L1 Lift-off", False)):
                tree = [{**n, "parent": parent} if n["code"] == "U" else n for n in self.tree]
                self.assertEqual(any(l == "BLOCK" for l, _ in mg.check(r, codes, tree)), expected)

    def test_incomplete_parent_cannot_own_a_code_by_item_count(self):
        tree = [node("03", "X1", "Oxford", f"{SOFT} >", "100"),
                node("03", "Z9", "Bamboo", f"{SOFT} > H1 Hamper")]
        res = self.change("rename", "03", "Z9", "Oxford", codes=[code("SP001", "03", "Z9", "Bamboo", "Storage")],
                          tree=tree)
        self.assertTrue(any(l == "BLOCK" and "duplicate under the same parent" in m for l, m in res))

    def test_pending_names_are_compared_in_both_directions(self):
        for actions in (("on", "on"), ("rename", "rename"), ("rename", "on")):
            codes, rows = [], []
            for action, c in zip(actions, ("Z8", "Z9")):
                codes.append(code("SP001", "02", c, "Bamboo Lid" if action == "on" else c, "Storage",
                                  "N" if action == "on" else "Y"))
                rows.append(row(action, "SP001", "02", "Storage", c, "" if action == "on" else "Lid with Bamboo", ""))
            for parent, expected in ((SOFT, True), (HARD, False)):
                tree = self.tree + [node("02", "Z8", codes[0]["name"], SOFT)]
                rows[1]["parent"] = parent
                for r in rows:
                    res = mg.check(r, self.codes + codes, tree, rows)
                    self.assertEqual(any(l == "BLOCK" for l, _ in res), expected, (actions, r, res))

    def test_similar_names_still_warn_on_both_levels(self):
        for r in (self.add("02", "Z9", "Chest Large", HARD), self.add("03", "Z9", "Oxford Weave", f"{HARD} > L1 Lift-off")):
            self.assertIn("WARN", [lvl for lvl, _ in self.run_rows(r)[0]])


if __name__ == "__main__":
    unittest.main()

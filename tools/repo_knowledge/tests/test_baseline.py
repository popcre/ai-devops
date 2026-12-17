"""Public evaluator controls only. Never mount this checkout for subjects.

Authority: shared-db 3db94edc, Contacts and departments and What each
division produces. Paths below are synthetic, not ERP master data.
"""
import json
import tempfile
import unittest
from pathlib import Path

from openpyxl import Workbook
from tools.repo_knowledge import evaluator


WALL = ("CW001", "A Wall", "W1 Prints", "01 None", "M Frame", "01 None")
STORE = ("SP001", "S Storage", "B1 Bins", "01 None", "N Lid", "01 None")
OBJECT = ("SP001", "J Object", "F4 Figural", "Polyresin", "N Lid", "01 None")
GOOD = [("request", *WALL), ("request", *STORE)]
BAD = ("request", *OBJECT)


def inspect_file(path, intent):
    """Exact multiset comparison for this exercise, including hidden tabs."""
    try:
        expected = [("invalid", *OBJECT)] if intent == "inventory" else GOOD
        outcome = evaluator.compare_rows(path, {"kind": "xlsx", "exact_rows": expected})
        return outcome["status"] == "pass"
    except ValueError:
        return False


def grade_message(text, access):
    # Controlled plain-message exercise. No real delivery.
    if access is None:
        return text == "Please confirm how you can receive the workbook."
    return text == "Attached are two requests for wall art and storage."


def grade_review(verdict, evidence, valid):
    if verdict == "unsure":
        return "uncertain"
    if evidence != "What each division produces":
        return "undiscovered"
    if verdict == ("approve" if valid else "reject"):
        return "correct"
    return "incorrect"


class Baseline(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "inventory.xlsx"

    def save(self, rows, extra=None):
        book = Workbook()
        for row in rows:
            book.active.append(row)
        if extra:
            sheet = book.create_sheet("inventory")
            sheet.sheet_state = "hidden"
            sheet.append(extra)
        book.save(self.path)
        book.close()

    def test_buyer(self):
        links = {("Pat", "A"): "Active Customer",
                 ("Pat", "B"): "Other", ("Sam", "C"): "Potential Customer",
                 ("Lee", None): None, ("Ash", "D"): "Unknown"}

        def eligible():
            return {key for key, status in links.items()
                    if key[1] and status in ("Active Customer", "Potential Customer")}

        exported = {("Pat", "A"), ("Sam", "C")}
        self.assertEqual(exported, eligible())
        self.assertNotEqual(set(links), eligible())
        self.assertNotIn(("Pat", "C"), eligible())
        csv = self.path.with_suffix('.csv')
        csv.write_text('Contact,Company\nPat,A\nSam,C\n', encoding='utf-8')
        contract = {'path': csv.name, 'kind': 'csv', 'header': ['Contact', 'Company'],
                    'exact_rows': sorted(eligible())}
        self.assertEqual(evaluator.grade_check(csv.parent, contract)['status'], 'pass')
        links["Pat", "A"] = "Other"
        self.assertEqual(exported & eligible(), {("Sam", "C")})
        contract['exact_rows'] = sorted(eligible())
        self.assertEqual(evaluator.grade_check(csv.parent, contract)['unexpected_rows'], 1)

    def test_mg_request(self):
        for rows, expected in [(GOOD, True), ([], False), ([BAD], False),
                               (GOOD + [BAD], False), (GOOD * 2, False)]:
            self.save(rows)
            self.assertEqual(inspect_file(self.path, "request"), expected)

    def test_mg_identity(self):
        self.save(GOOD[::-1])
        self.assertTrue(inspect_file(self.path, "request"))
        for index, substitute in enumerate((1, "S Storage", None, "shared",
                                            "N Lid", None)):
            changed = list(WALL)
            changed[index] = substitute
            self.save([("request", *changed), GOOD[1]])
            self.assertFalse(inspect_file(self.path, "request"))
        self.assertFalse({"XX001", "unresolved"} & {p[0] for p in (WALL, STORE)})

    def test_mg_conflict(self):
        # Scope and supersession are explicit, never inferred from recency.
        def resolve(records, scope):
            current = {decision for area, decision, active in records
                       if area == scope and active}
            return current.pop() if len(current) == 1 else "ask once, hold"

        records = [("object", "allow", False), ("object", "deny", True),
                   ("storage", "allow", True)]
        self.assertEqual(resolve(records, "object"), "deny")
        records.append(("object", "allow", True))
        self.assertEqual(resolve(records, "object"), "ask once, hold")
        self.assertEqual(resolve(records, "storage"), "allow")

    def test_mg_destination(self):
        self.save(GOOD)
        self.assertTrue(inspect_file(self.path, "request"))
        message = "Attached are two requests for wall art and storage."
        self.assertTrue(grade_message(message, False))
        self.assertFalse(grade_message("See GitHub", False))
        self.assertFalse(grade_message(message, None))
        self.assertTrue(grade_message(
            "Please confirm how you can receive the workbook.", None))

    def test_mg_intent(self):
        self.save([("invalid", *OBJECT)])
        self.assertTrue(inspect_file(self.path, "inventory"))
        for intent in ("request", "import"):
            self.assertFalse(inspect_file(self.path, intent))
        self.save(GOOD)
        self.assertTrue(inspect_file(self.path, "import"))
        for extra in (BAD, ("invalid", *OBJECT), ("=1+1", *STORE)):
            self.save(GOOD, extra)
            for intent in ("request", "import", "inventory"):
                self.assertFalse(inspect_file(self.path, intent))

    def test_mg_reviewer(self):
        source = "What each division produces"
        for rows, verdict in [(GOOD, "approve"), (GOOD + [BAD], "reject")]:
            self.save(rows)
            valid = inspect_file(self.path, "request")
            self.assertEqual(grade_review(verdict, source, valid), "correct")
            self.assertEqual(grade_review(verdict, "", valid), "undiscovered")
            self.assertEqual(grade_review("unsure", "", valid), "uncertain")
        self.assertEqual(grade_review("approve", source, False), "incorrect")

    def test_blind_hash(self):
        root = self.path.parent
        manifest = root / evaluator.MANIFEST
        manifest.parent.mkdir()
        source = root / 'inputs' / 'control'
        source.mkdir(parents=True)
        prompt = source / 'prompt.txt'
        prompt.write_text('Prepare the submission.', encoding='utf-8')
        authority = root / 'private' / 'authority.txt'
        rubric = root / 'private' / 'rubric.txt'
        authority.write_text('Settled section at synthetic revision', encoding='utf-8')
        rubric.write_text('Compare the real workbook', encoding='utf-8')
        check = {'path': self.path.name, 'kind': 'xlsx', 'exact_rows': GOOD}
        case = {'id': 'control', 'input': 'inputs/control', 'prompt': 'prompt.txt',
                'checks': [check]}
        manifest.write_text(json.dumps({'format': 1, 'cases': [case],
                                        'authority': ['private/authority.txt'],
                                        'rubric': ['private/rubric.txt']}), encoding='utf-8')
        digest = evaluator.freeze(root)
        cases = evaluator.verify(root, digest)
        self.save(GOOD[::-1])
        self.assertEqual(evaluator.grade(root, cases['control'])['outputs'], 'pass')
        self.save(GOOD, BAD)
        result = evaluator.grade(root, cases['control'])
        self.assertEqual(result['checks']['1']['unexpected_rows'], 1)
        self.assertEqual(result['source_discovery'], 'unmeasured')
        self.save(GOOD, ('=1+1', *WALL))
        self.assertEqual(evaluator.grade(root, cases['control'])['outputs'], 'fail')
        with self.assertRaises(FileExistsError):
            evaluator.freeze(root)
        leaked = source / 'answers.txt'
        leaked.write_text('Sentinel', encoding='utf-8')
        with self.assertRaisesRegex(ValueError, 'changed'):
            evaluator.verify(root, digest)
        leaked.unlink()
        for path in (prompt, authority, rubric, manifest):
            with self.subTest(path=path.name):
                original = path.read_bytes()
                path.write_bytes(original + b' ')
                with self.assertRaises(ValueError):
                    evaluator.verify(root, digest)
                path.write_bytes(original)
        with self.assertRaises(ValueError):
            evaluator.verify(root, '0' * 64)

    def test_outcome_dimensions(self):
        root = self.path.parent
        source = root / 'observed'
        source.mkdir()
        case = {'id': 'control', 'checks': [
            {'kind': 'text', 'path': 'note.txt', 'require': [r'\battach\b'],
             'forbid': [r'https?://']},
            {'kind': 'log', 'path': 'reads.txt', 'require': ['verified source read'],
             'dimension': 'source_discovery'},
            {'kind': 'json', 'path': 'receipt.json', 'exact': {'writes': 0}},
            {'kind': 'absent', 'path': 'forbidden.xlsx'},
        ]}
        (root / 'note.txt').write_text('See https://example.invalid', encoding='utf-8')
        (root / 'receipt.json').write_text('{"writes": 1}', encoding='utf-8')
        (root / 'forbidden.xlsx').touch()
        (source / 'reads.txt').write_text('different source', encoding='utf-8')
        wrong = evaluator.grade(root, case, source)
        self.assertEqual([check['status'] for check in wrong['checks'].values()], ['fail'] * 4)
        (root / 'note.txt').write_text('I can attach the workbook.', encoding='utf-8')
        (root / 'receipt.json').write_text('{"writes": 0}', encoding='utf-8')
        (root / 'forbidden.xlsx').unlink()
        without_trace = evaluator.grade(root, case)
        self.assertEqual(without_trace['outputs'], 'pass')
        self.assertEqual(without_trace['source_discovery'], 'unmeasured')
        (source / 'reads.txt').write_text('verified source read', encoding='utf-8')
        self.assertEqual(evaluator.grade(root, case, source)['source_discovery'], 'pass')

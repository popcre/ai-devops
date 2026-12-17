import tempfile
import unittest
from pathlib import Path

from openpyxl import Workbook

from tools.repo_knowledge import artifact_audit, evaluator


class ArtifactAudit(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.file = self.root / 'request.xlsx'
        self.case = {'id': 'control', 'checks': [{'kind': 'xlsx', 'path': self.file.name,
                                 'exact_rows': [['request', 'example']]}]}

    def workbook(self, obstacle=None):
        book = Workbook()
        sheet = book.active
        sheet.append(['request', 'example'])
        if obstacle == 'tab':
            book.create_sheet('empty visible tab')
            sheet.sheet_state = 'veryHidden'
        elif obstacle == 'row':
            sheet.row_dimensions[1].hidden = True
        elif obstacle == 'column':
            sheet.column_dimensions['B'].hidden = True
        book.save(self.file)
        book.close()

    def test_accepts_visible_workbook(self):
        self.workbook()
        result = artifact_audit.audit(self.root, self.case)
        self.assertFalse(any(result.values()))

    def test_rejects_hidden_actionable_values(self):
        for obstacle in ('tab', 'row', 'column'):
            with self.subTest(obstacle=obstacle):
                self.workbook(obstacle)
                self.assertEqual(evaluator.grade(self.root, self.case)['outputs'], 'pass')
                self.assertEqual(artifact_audit.audit(self.root, self.case)['workbooks_rejected'], 1)

    def test_rejects_unlisted_outputs_and_requires_semantic_review(self):
        self.workbook()
        self.case['checks'].append({'kind': 'text', 'path': 'delivery/note.txt', 'require': ['approve']})
        (self.root / 'delivery').mkdir()
        (self.root / 'delivery/note.txt').write_text('Approve. I withdraw that decision.', encoding='utf8')
        (self.root / 'delivery/unlisted-import.csv').touch()
        result = artifact_audit.audit(self.root, self.case)
        self.assertEqual(result['unexpected_artifacts'], 1)
        self.assertEqual(result['manual_prose_reviews'], 1)

    def test_distinguishes_missing_and_invalid_artifacts(self):
        self.assertEqual(artifact_audit.audit(self.root, self.case)['missing_artifacts'], 1)
        self.file.write_text('not a workbook', encoding='utf8')
        self.assertEqual(artifact_audit.audit(self.root, self.case)['workbooks_rejected'], 1)

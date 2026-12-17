import json
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from tools.repo_knowledge import catalog, retrieve, sqlite_index


def decision(key, terms, **updates):
    row = dict(id='demo.' + key, scope=key, kind='rule', authority='owner',
               date='2026-12-17', status='settled', source='docs/demo.md#' + key,
               terms=terms, includes=['Included when verified.'], excludes=['Outside this scope.'],
               bindings=[], exception_to=[], supersedes=[])
    row.update(updates)
    checked = catalog.parse('<!-- kb-decision ' + json.dumps(row) + ' -->', 'demo', row['source'])
    return dict(checked, revision='a' * 40, link='https://example.invalid/' + row['source'])


class Retrieval(unittest.TestCase):
    def test_source_fallback_keeps_links_and_exceptions_without_summary(self):
        rows = [self.license, self.portal]
        result = retrieve.source_lookup(rows, "approval portal")
        self.assertEqual(result["mode"], "primary-sources")
        self.assertEqual({r["section"] for r in result["decisions"]},
                         {r["source"] for r in rows})
        self.assertNotIn("includes", json.dumps(result))
        self.assertEqual(retrieve.source_lookup(rows, "portal", budget=64)["decisions"], [])
        self.assertFalse(retrieve.source_lookup(rows, "unrelated")["decisions"])

    def setUp(self):
        self.buyer = decision('buyer', ['buyer eligible'], bindings=['crmContactFilter'])
        self.license = decision('license', ['licensor identity'])
        self.portal = decision('portal', ['approval portal'], kind='exception',
                               exception_to=[self.license['id']])
        self.rows = [self.buyer, self.license, self.portal]

    def paired(self, query, expected, *, rows=None, hints=(), budget=6144):
        rows = self.rows if rows is None else rows
        results = [retrieve.select(rows, query, hints, engine, budget) for engine in ('direct', 'sqlite')]
        for result in results:
            self.assertEqual([row['id'] for row in result['decisions']], expected)
        self.assertEqual({k: v for k, v in results[0].items() if k != 'engine'},
                         {k: v for k, v in results[1].items() if k != 'engine'})
        return results

    def test_hostile_query(self):
        for query in ('*', '\ud800', 'a\0b', 'b' * 16385, '" OR * --', 'SELECT * FROM private'):
            with self.subTest(query=repr(query)[:60]):
                result, _ = self.paired(query, [])
                self.assertEqual(result['status'], 'incomplete')
        self.paired('ＢＵＹＥＲ', [self.buyer['id']])
        self.paired('eligibility', [self.buyer['id']], hints=['crmContactFilter'])
        self.paired('eligibility', [], hints=['noise'] * 33)

    def test_freshness(self):
        root = Path('.')
        with patch.object(catalog, 'identity', return_value=('demo', 'github.com/example/demo')), \
                patch.object(catalog, 'load') as load:
            with self.assertRaises(PermissionError):
                retrieve.verified(root, {'other'})
            for remote_head, status in (('b' * 40, ''), ('a' * 40, ' M docs/demo.md')):
                with patch.object(catalog, 'git', side_effect=['a' * 40, remote_head + '\tHEAD', status]):
                    with self.assertRaises(ValueError):
                        retrieve.verified(root, {'demo'})
            with patch.object(catalog, 'git', side_effect=subprocess.CalledProcessError(1, 'git')):
                self.assertEqual(retrieve.brief(root, 'buyer')['freshness'], 'unverified')
            with tempfile.TemporaryDirectory() as outside, patch.object(
                    catalog, 'git', return_value=str(Path.cwd())):
                self.assertEqual(retrieve.brief(Path(outside), 'buyer')['status'], 'incomplete')
            load.assert_not_called()
        with patch.object(sqlite_index, 'lookup', side_effect=sqlite3.OperationalError('offline index')):
            result = retrieve.select(self.rows, 'buyer', engine='sqlite')
        self.assertEqual(result['engine'], 'direct')
        self.assertEqual([row['id'] for row in result['decisions']], [self.buyer['id']])

    def test_budget(self):
        unicode_parent = dict(self.license, excludes=['非対象' * 20])
        rows = [self.buyer, unicode_parent, self.portal]
        matched, _ = self.paired('portal', [self.license['id'], self.portal['id']], rows=rows)
        budget = len(json.dumps(matched, ensure_ascii=False)) + 5
        for engine in ('direct', 'sqlite'):
            with self.subTest(engine=engine):
                result = retrieve.select(rows, 'portal', engine=engine, budget=budget)
                self.assertEqual((result['status'], result['decisions']), ('incomplete', []))
                self.assertTrue(result['questions'])

    def test_scope_conflict(self):
        proposed = decision('proposal', ['draft portal'], status='proposed')
        self.paired('portal', [self.license['id'], self.portal['id']], rows=[*self.rows, proposed])
        disputed = decision('disputed', ['portal appeal'], status='disputed')
        result, _ = self.paired('portal', [], rows=[*self.rows, disputed])
        self.assertEqual(result['status'], 'incomplete')

    def test_distinct_index_engine(self):
        try:
            sqlite_index.lookup({}, {'probe'})
        except sqlite3.OperationalError as error:
            self.skipTest(f'FTS5 unavailable: {error}')
        direct, indexed = self.paired('approval portal', [self.license['id'], self.portal['id']])
        self.assertEqual((direct['engine'], indexed['engine']), ('direct', 'sqlite'))

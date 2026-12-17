import unittest

from tools.repo_knowledge import score


CASE = dict(scenario='synthetic-roster', client='example-client', version='2.1',
            os='linux', variant='baseline', run=1, case='control')


class Pilot(unittest.TestCase):
    def test_denominators(self):
        failed = dict(CASE, case='negative-control')
        invalid = dict(CASE, run=2)
        missing = dict(CASE, run=3)
        structured = dict(CASE, variant='structured')
        expected = [CASE, failed, invalid, missing, structured]
        scored = [dict(CASE, score='pass', run='1'), dict(failed, score='fail'),
                  dict(invalid, score='invalid'), dict(structured, score='pass')]

        report = score.aggregate(expected, scored)
        self.assertEqual(report['overall'], dict(numerator=2, denominator=5, **{
            'pass': 2, 'fail': 1, 'invalid': 1, 'missing': 1}))
        self.assertEqual([(g['variant'], g['numerator'], g['denominator']) for g in report['groups']],
                         [('baseline', 1, 4), ('structured', 1, 1)])
        self.assertEqual([(r['run'], r['case'], r['status']) for r in report['cases']],
                         [('1', 'control', 'pass'), ('1', 'negative-control', 'fail'),
                          ('2', 'control', 'invalid'), ('3', 'control', 'missing'),
                          ('1', 'control', 'pass')])
        self.assertEqual(score.aggregate(expected[::-1], scored[::-1]), report)
        self.assertEqual(score.aggregate(expected, [])['overall']['missing'], 5)

        for field, alternate in [('scenario', 'different-scenario'), ('client', 'other-client'),
                                 ('version', '2.2'), ('os', 'windows'), ('variant', 'indexed'),
                                 ('run', 4), ('case', 'another-case')]:
            with self.subTest(distinct=field):
                other = {**CASE, field: alternate}
                distinct = score.aggregate([CASE, other], [dict(other, score='pass')])
                self.assertEqual((distinct['overall']['numerator'], distinct['overall']['denominator']),
                                 (1, 2))

        problems = [
            ([CASE, dict(CASE, run='01')], [], 'Duplicate trial identifier'),
            ([CASE], [scored[0], scored[0]], 'Duplicate trial identifier'),
            ([CASE], [scored[0], dict(CASE, score='fail')], 'Duplicate trial identifier'),
            ([CASE], [CASE], 'missing its adjudicated score'),
            ([CASE], [dict(CASE, score=None)], 'Invalid adjudicated score'),
            ([CASE], [dict(CASE, score=True)], 'Invalid adjudicated score'),
            ([CASE], [dict(CASE, score='missing')], 'Invalid adjudicated score'),
            ([CASE], [dict(CASE, run=True, score='pass')], 'Invalid trial identifier'),
            ([CASE], [dict(CASE, case='unexpected', score='pass')], 'absent from expected'),
            ([], [], 'manifest is empty'),
        ]
        for manifest, results, message in problems:
            with self.subTest(rejection=message):
                with self.assertRaisesRegex(ValueError, message):
                    score.aggregate(manifest, results)

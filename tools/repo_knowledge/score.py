"""Join a sanitized expected trial manifest to independently adjudicated scores.

Each input file is a JSON array. Manifest rows contain scenario, client,
version, os, variant, run and case. Result rows add a score (pass, fail or
invalid). A manifest entry with no result is reported as missing. Neither
missing nor invalid trials earn credit or leave the denominator.
"""

import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path


GROUP = ('scenario', 'client', 'version', 'os', 'variant')
IDENTITY = (*GROUP, 'run', 'case')
SCORES = ('pass', 'fail', 'invalid')
STATUSES = (*SCORES, 'missing')


def trial_id(row):
    values = []
    for field in IDENTITY:
        value = row[field]
        if field == 'run' and type(value) is int and value > 0:
            value = str(value)
        if (not isinstance(value, str) or not value or not value.isprintable()
                or value != value.strip()):
            raise ValueError('Invalid trial identifier')
        if field == 'run' and value.isascii() and value.isdecimal():
            value = value.lstrip('0')
            if not value:
                raise ValueError('Invalid run number')
        values.append(value)
    return tuple(values)


def index_rows(rows, *, adjudicated=False):
    if not isinstance(rows, list):
        raise ValueError('Expected a JSON array of trials')
    fields = set(IDENTITY) | ({'score'} if adjudicated else set())
    index = {}
    for row in rows:
        if adjudicated and isinstance(row, dict) and 'score' not in row:
            raise ValueError('Result is missing its adjudicated score')
        if not isinstance(row, dict) or row.keys() != fields:
            raise ValueError('Unexpected trial fields')
        identity = trial_id(row)
        if identity in index:
            raise ValueError('Duplicate trial identifier')
        score = row['score'] if adjudicated else None
        if adjudicated and score not in SCORES:
            raise ValueError('Invalid adjudicated score')
        index[identity] = score
    return index


def totals(counts):
    return {'numerator': counts['pass'], 'denominator': sum(counts.values()),
            **{status: counts[status] for status in STATUSES}}


def aggregate(expected, results):
    manifest = index_rows(expected)
    scores = index_rows(results, adjudicated=True)
    if not manifest:
        raise ValueError('Expected trial manifest is empty')
    if scores.keys() - manifest.keys():
        raise ValueError('Result absent from expected trial manifest')

    overall = Counter()
    groups = defaultdict(Counter)
    cases = []
    for identity in sorted(manifest):
        status = scores.get(identity, 'missing')
        overall[status] += 1
        groups[identity[:len(GROUP)]][status] += 1
        cases.append({**dict(zip(IDENTITY, identity)), 'status': status})
    return {'version': 1, 'overall': totals(overall),
            'groups': [{**dict(zip(GROUP, group)), **totals(counts)}
                       for group, counts in sorted(groups.items())],
            'cases': cases}


def unique_keys(pairs):
    obj = dict(pairs)
    if len(obj) != len(pairs):
        raise ValueError('Duplicate JSON field')
    return obj


def read_rows(path):
    try:
        return json.loads(path.read_text(encoding='utf-8-sig'), object_pairs_hook=unique_keys)
    except (OSError, UnicodeError, json.JSONDecodeError):
        raise ValueError('Unable to read a trial input as JSON') from None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--expected', type=Path, required=True)
    parser.add_argument('--results', type=Path, required=True)
    args = parser.parse_args()
    try:
        summary = aggregate(read_rows(args.expected), read_rows(args.results))
    except ValueError as error:
        parser.exit(1, f'{error}\n')
    print(json.dumps(summary, indent=2))


if __name__ == '__main__':
    main()

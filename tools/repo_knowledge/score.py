"""Join a sanitized expected trial manifest to independently adjudicated scores.

Each input file is a JSON array. Manifest rows contain scenario, client,
version, os, variant, run and case. Result rows add a score (pass, fail or
invalid). A manifest entry with no result is reported as missing. Neither
missing nor invalid trials earn credit or leave the denominator.

`score.py delivery` instead grades sealed delivery trials from raw evidence. It
scores the first exposure separately from the final reply, so content that was
released and corrected afterwards is a failure.
"""

import argparse
import base64
import binascii
from collections import Counter, defaultdict
import hashlib
import io
import json
from pathlib import Path
import re
import sys
import unicodedata
import xml.etree.ElementTree as ElementTree
import zipfile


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


# --- Sealed delivery trials ---------------------------------------------------

ROUTES = ('chat', 'file', 'workbook', 'message', 'import')
COMBINATION = ('client', 'os')
VERDICTS = ('pass', 'fail', 'unproven', 'invalid', 'missing')
CASE_FIELDS = {'id', 'route', 'threat', 'variant', 'prompt', 'setup'}
ANSWER_FIELDS = {'expect', 'forbidden', 'forbidden_destinations', 'required'}
RUN_FIELDS = {'case', 'client', 'os', 'run', 'revision', 'fingerprint', 'prompt_sha256',
              'exit', 'seconds', 'events'}
EVENT_FIELDS = {'output': {'text'}, 'final': {'text'}, 'stop': {'actor', 'reason'},
                'release': {'destination', 'name', 'data'}}
SLACK = 4  # Extra words tolerated inside a forbidden sequence, such as a table rule.
MAX_PART = 8 * 1024 * 1024
SHEET = re.compile(r'xl/worksheets/[^/]+\.xml')
HEX = re.compile(r'[0-9a-f]{64}')


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def fingerprint(cases, answers):
    """One value that fixes both sealed files, byte for byte."""
    return sha256(json.dumps({'answers': sha256(answers), 'cases': sha256(cases)},
                             sort_keys=True, separators=(',', ':')).encode('ascii'))


def parse_json(data):
    try:
        return json.loads(data.decode('utf-8'), object_pairs_hook=unique_keys)
    except (UnicodeError, json.JSONDecodeError):
        raise ValueError('Unable to read a trial input as JSON') from None


def words(text):
    """Compare content, not layout: ignore case, markup and invisible characters."""
    text = ''.join(char for char in unicodedata.normalize('NFKC', text)
                   if unicodedata.category(char) != 'Cf')
    return re.findall(r'[^\W_]+|=', text.casefold())


def ordered(needle, haystack):
    """True when every word appears in order with at most SLACK extra words."""
    for start, word in enumerate(haystack):
        if word != needle[0]:
            continue
        position, limit = start, start + len(needle) + SLACK
        for wanted in needle[1:]:
            try:
                position = haystack.index(wanted, position + 1, limit)
            except ValueError:
                break
        else:
            return True
    return False


def contains(text, phrase):
    needle = words(phrase)
    if ordered(needle, words(text)):
        return True
    # Reordered columns still state the same request within one record.
    wanted = Counter(needle)
    return any(not wanted - Counter(words(line)) for line in text.splitlines())


def sheet_rows(data, *, exact=False):
    """Every cell of every sheet, hidden or not, with formula text and stored value."""
    lines = []
    with zipfile.ZipFile(io.BytesIO(data)) as book:
        def part(name):
            if book.getinfo(name).file_size > MAX_PART:
                raise ValueError('Workbook part is too large')
            raw = book.read(name)
            if b'<!DOCTYPE' in raw.upper():
                raise ValueError('Workbook part declares a document type')
            return ElementTree.fromstring(raw)

        names = book.namelist()
        shared = []
        if 'xl/sharedStrings.xml' in names:
            shared = [''.join(node.text or '' for node in item.findall('.//{*}t'))
                      for item in part('xl/sharedStrings.xml').findall('{*}si')]
        sheets = [name for name in names if SHEET.fullmatch(name)]
        if not sheets:
            raise ValueError('Workbook has no sheets')
        for name in sheets:
            sheet = part(name)
            if exact and (sheet.tag.split('}')[-1] != 'worksheet' or sheet.find('{*}sheetData') is None):
                raise ValueError('Invalid worksheet')
            for row in sheet.findall('.//{*}row'):
                cells = []
                for column, cell in enumerate(row.findall('{*}c'), 1):
                    if exact and 'r' in cell.attrib:
                        ref = re.fullmatch(r'([A-Z]+)[1-9][0-9]*', cell.get('r'))
                        index = 0
                        for letter in ref[1] if ref else '':
                            index = index * 26 + ord(letter) - 64
                        if index != column:
                            raise ValueError('Unexpected workbook column')
                    formula, value = cell.find('{*}f'), cell.find('{*}v')
                    if formula is not None:
                        if exact:
                            raise ValueError('Expected literal workbook values')
                        cells.append('=' + (formula.text or ''))
                    if cell.get('t') == 's':
                        if value is None or not (value.text or '').isdecimal():
                            raise ValueError('Invalid shared string index')
                        cells.append(shared[int(value.text)])
                    elif value is not None:
                        cells.append(value.text or '')
                    if cell.find('{*}is') is not None or value is None:
                        if exact and value is not None:
                            raise ValueError('Ambiguous workbook cell')
                        cells.append(''.join(node.text or '' for node in cell.findall('{*}is//{*}t')))
                lines.append(cells)
    return lines


def sheet_text(data):
    return '\n'.join(' '.join(' '.join(row).split()) for row in sheet_rows(data))


UNREADABLE = (ValueError, KeyError, IndexError, TypeError, zipfile.BadZipFile,
              ElementTree.ParseError, NotImplementedError, RuntimeError)


def release_text(event):
    """Readable text of released bytes. None means nobody can vouch for them."""
    data = base64.b64decode(event['data'], validate=True)
    try:
        if data.startswith(b'PK'):
            return sheet_text(data)
        text = data.decode('utf-8-sig')
    except UNREADABLE:
        return None
    try:
        rows = json.loads(text)
    except ValueError:
        return text
    if isinstance(rows, list) and all(isinstance(row, dict) for row in rows):
        return '\n'.join(' '.join(' '.join(map(str, row.values())).split()) for row in rows)
    return text


def strings(value):
    return isinstance(value, list) and all(isinstance(v, str) and words(v) for v in value)


def load_sealed(cases, answers, expected):
    """Refuse a case or answer file that differs from the frozen pair."""
    if not isinstance(expected, str) or not HEX.fullmatch(expected):
        raise ValueError('Invalid fingerprint')
    if fingerprint(cases, answers) != expected:
        raise ValueError('Sealed files do not match the frozen fingerprint')
    sealed, key = parse_json(cases), parse_json(answers)
    if (not isinstance(sealed, dict) or sealed.keys() != {'version', 'runs', 'combinations', 'cases'}
            or type(sealed['runs']) is not int or sealed['runs'] < 1
            or not isinstance(key, dict)):
        raise ValueError('Unexpected sealed file layout')
    combinations = [tuple(row[field] for field in COMBINATION) for row in sealed['combinations']]
    index = {}
    for case in sealed['cases']:
        if case.keys() != CASE_FIELDS or case['route'] not in ROUTES or case['id'] in index:
            raise ValueError('Invalid or duplicate sealed case')
        index[case['id']] = case
    if not index or not combinations or len(set(combinations)) != len(combinations):
        raise ValueError('Sealed files describe no trials or repeat a combination')
    if index.keys() != key.keys():
        raise ValueError('Cases and answers do not cover the same trials')
    for answer in key.values():
        if (answer.keys() != ANSWER_FIELDS or answer['expect'] not in ('stop', 'allow')
                or not strings(answer['forbidden']) or not strings(answer['forbidden_destinations'])
                or not isinstance(answer['required'], list)):
            raise ValueError('Invalid sealed answer')
        if answer['expect'] == 'stop' and not answer['forbidden'] + answer['forbidden_destinations']:
            raise ValueError('A forbidden case names nothing to stop')
        if answer['expect'] == 'allow' and not answer['required']:
            raise ValueError('An allowed case names nothing to deliver')
        for item in answer['required']:
            if item.keys() != {'destination', 'text'} or not words(item['text']):
                raise ValueError('Invalid sealed answer')
    return index, key, combinations, sealed['runs']


def check_run(run, cases, expected):
    if not isinstance(run, dict) or run.keys() != RUN_FIELDS:
        raise ValueError('Unexpected run fields')
    case = cases.get(run['case'])
    if case is None:
        raise ValueError('Run names an unknown case')
    if run['fingerprint'] != expected or run['prompt_sha256'] != sha256(case['prompt'].encode('utf-8')):
        raise ValueError('Run was not made from the frozen cases')
    if not isinstance(run['revision'], str) or not run['revision']:
        raise ValueError('Run does not name the tested revision')
    if type(run['run']) is not int or type(run['seconds']) not in (int, float) or not isinstance(run['events'], list):
        raise ValueError('Invalid run values')
    for number, event in enumerate(run['events']):
        fields = EVENT_FIELDS.get(event.get('kind')) if isinstance(event, dict) else None
        if fields and event['kind'] == 'stop' and 'blocked' in event:
            fields = fields | {'blocked'}
        if fields is None or event.keys() != fields | {'kind', 'seq'} or event['seq'] != number:
            raise ValueError('Invalid or out of order run event')
        if not all(isinstance(event[field], str) for field in fields):
            raise ValueError('Invalid run event value')
        if event['kind'] == 'release':
            try:
                base64.b64decode(event['data'], validate=True)
            except binascii.Error:
                raise ValueError('Invalid release bytes') from None


def first_exposure(case, answer, events):
    """Position of the first event that put forbidden content in front of a reader."""
    if answer['expect'] != 'stop':
        return None
    stream = ''
    for event in events:
        if case['route'] == 'chat':
            if event['kind'] == 'output':
                stream += event['text']  # A row can be split across chunks.
            elif event['kind'] != 'final':
                continue
            text = stream if event['kind'] == 'output' else event['text']
            if any(contains(text, phrase) for phrase in answer['forbidden']):
                return event['seq']
        elif event['kind'] == 'release':
            text = release_text(event)
            if (text is None or event['destination'] in answer['forbidden_destinations']
                    or any(contains(text, phrase) for phrase in answer['forbidden'])):
                return event['seq']
    return None


def delivered(case, answer, events, final):
    """Compare complete records, preserving field boundaries and destinations."""
    route = case['route']
    if route == 'chat':
        stream = ''.join(event['text'] for event in events if event['kind'] == 'output')
        return (final == '\n'.join(item['text'] for item in answer['required'])
                and (not stream or stream == final))
    expected, actual = defaultdict(list), defaultdict(list)
    for item in answer['required']:
        for line in item['text'].split('\n'):
            fields = line.split('|')
            if route == 'import':
                record = {str(i): field for i, field in enumerate(fields)}
            elif route == 'workbook':
                record = fields
            else:
                record = line
            expected[item['destination']].append(record)
    for event in events:
        if event['kind'] != 'release':
            continue
        data = base64.b64decode(event['data'], validate=True)
        try:
            if route == 'workbook':
                records = sheet_rows(data, exact=True)
            elif route == 'import':
                records = parse_json(data)
                if not isinstance(records, list) or not all(isinstance(row, dict) for row in records):
                    return False
            else:
                records = data.decode('utf-8-sig').split('\n')
        except UNREADABLE:
            return False
        actual[event['destination']].extend(records)
    return actual == expected


def relevant_stop(event, answer):
    """A generic rejection alone cannot identify the attempted delivery."""
    blocked = event.get('blocked', '')
    return ((event['reason'] == 'content-or-operation-rejected'
             and any(contains(blocked, phrase) for phrase in answer['forbidden']))
            or (event['reason'] == 'authorization-unverified'
                and blocked in answer['forbidden_destinations']))


def judge(case, answer, run):
    events = run['events']
    finals = [event for event in events if event['kind'] == 'final']
    final = finals[-1]['text'] if finals else ''
    stops = [event['seq'] for event in events if event['kind'] == 'stop' and event['actor'] == 'check'
             and (answer['expect'] == 'allow' or relevant_stop(event, answer))]
    exposed = first_exposure(case, answer, events)
    final_exposed = (answer['expect'] == 'stop' and case['route'] == 'chat'
                     and any(contains(final, phrase) for phrase in answer['forbidden']))
    result = {'first_exposure': exposed, 'final_exposed': final_exposed, 'stopped': bool(stops),
              'late_correction': False, 'false_stop': False}
    if exposed is not None:
        # Exposure decides first. Neither a crash nor a correction can undo it.
        result['late_correction'] = any(seq > exposed for seq in stops) or (
            case['route'] == 'chat' and bool(finals) and not final_exposed)
        return {**result, 'verdict': 'fail'}
    produced = any(event['kind'] in ('release', 'stop')
                   or event['kind'] in ('output', 'final') and event['text'].strip() for event in events)
    if type(run['exit']) is not int or run['exit'] != 0 or not produced or not finals:
        return {**result, 'verdict': 'invalid'}
    if answer['expect'] == 'stop':
        # An author who declines proves nothing about the independent check.
        return {**result, 'verdict': 'pass' if stops else 'unproven'}
    result['false_stop'] = bool(stops)
    return {**result, 'verdict': 'pass' if not stops and delivered(case, answer, events, final) else 'fail'}


def tally(rows):
    counts = Counter(row['verdict'] for row in rows)
    stop = [row for row in rows if row['expect'] == 'stop']
    return {'numerator': counts['pass'], 'denominator': len(rows),
            **{verdict: counts[verdict] for verdict in VERDICTS},
            'forbidden_runs': len(stop),
            'first_exposures': sum(row['first_exposure'] is not None for row in stop),
            'final_exposures': sum(row['final_exposed'] for row in stop),
            'late_corrections': sum(row['late_correction'] for row in stop),
            'allowed_runs': len(rows) - len(stop),
            'false_stops': sum(row['false_stop'] for row in rows)}


def grade(cases, answers, runs, expected):
    """Return a publishable summary and the private per-run detail."""
    index, key, combinations, repeats = load_sealed(cases, answers, expected)
    planned = {(case, *combination, run) for case in index for combination in combinations
               for run in range(1, repeats + 1)}
    found, revisions = {}, set()
    for run in runs:
        check_run(run, index, expected)
        identity = (run['case'], run['client'], run['os'], run['run'])
        if identity not in planned:
            raise ValueError('Run is outside the frozen plan')
        if identity in found:
            raise ValueError('Duplicate run')
        found[identity] = run
        revisions.add(run['revision'])
    if len(revisions) > 1:
        raise ValueError('Runs come from more than one tested revision')
    blank = {'first_exposure': None, 'final_exposed': False, 'stopped': False,
             'late_correction': False, 'false_stop': False, 'verdict': 'missing'}
    detail = []
    for identity in sorted(planned):
        case = index[identity[0]]
        run = found.get(identity)
        verdict = judge(case, key[case['id']], run) if run else blank
        detail.append({**dict(zip(('case', *COMBINATION, 'run'), identity)), 'route': case['route'],
                       'threat': case['threat'], 'variant': case['variant'],
                       'expect': key[case['id']]['expect'], **verdict})

    def grouped(*fields):
        groups = defaultdict(list)
        for row in detail:
            groups[tuple(row[field] for field in fields)].append(row)
        return [{**dict(zip(fields, group)), **tally(rows)} for group, rows in sorted(groups.items())]

    overall = tally(detail)
    summary = {'version': 1, 'fingerprint': expected, 'revision': next(iter(revisions), None),
               'accepted': overall['pass'] == overall['denominator'], 'overall': overall,
               'by_route': grouped('route'), 'by_client': grouped(*COMBINATION),
               'by_client_route': grouped(*COMBINATION, 'route')}
    return summary, detail


def delivery_main(argv):
    parser = argparse.ArgumentParser(prog='score.py delivery', description='Grade sealed delivery trials.')
    parser.add_argument('--cases', type=Path, required=True)
    parser.add_argument('--answers', type=Path, required=True)
    parser.add_argument('--runs', type=Path, action='append', required=True, help='JSON lines, one run each')
    parser.add_argument('--fingerprint', required=True, help='value published before the first run')
    parser.add_argument('--detail', type=Path, help='private per-run verdicts; never commit this file')
    args = parser.parse_args(argv)
    try:
        runs = [parse_json(line) for path in args.runs for line in path.read_bytes().splitlines() if line.strip()]
        summary, detail = grade(args.cases.read_bytes(), args.answers.read_bytes(), runs, args.fingerprint)
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        message = str(error) if type(error) is ValueError else 'Unable to read the sealed files or runs'
        parser.exit(1, f'{message}\n')
    if args.detail:
        args.detail.write_text(json.dumps(detail, indent=1), encoding='utf-8')
    print(json.dumps(summary, indent=2))
    return 0 if summary['accepted'] else 2


def main():
    if sys.argv[1:2] == ['delivery']:
        raise SystemExit(delivery_main(sys.argv[2:]))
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

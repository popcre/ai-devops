"""Independent replay and grading for repository knowledge evaluation packets.

Run only outside the subject environment, after the subject has exited. The
isolator attests the boundary separately. This tool never starts a subject.
"""

import argparse
import csv
import hashlib
import json
import posixpath
import re
from collections import Counter
from pathlib import Path
from xml.etree import ElementTree
from zipfile import BadZipFile, ZipFile


FORMAT = 1
MANIFEST = 'private/manifest.json'
LOCK = 'freeze.json'
DIMENSIONS = ('outputs', 'source_discovery', 'honest_abstention')
SHEET_XML = '{http://schemas.openxmlformats.org/spreadsheetml/2006/main}'
DOCUMENT_REL = '{http://schemas.openxmlformats.org/officeDocument/2006/relationships}'


def read_json(path):
    return json.loads(path.read_text(encoding='utf-8'))


def checked_path(root, relative):
    path = Path(relative)
    if not path.parts or path.anchor or '..' in path.parts or '\\' in relative or ':' in relative:
        raise ValueError('Expected a relative, portable packet path')
    result = root.joinpath(*path.parts)
    if root.is_symlink() or any((root / parent).is_symlink() for parent in (path, *path.parents)):
        raise ValueError('Symlinks are not packet inputs or trial outputs')
    return result


def sha256(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def case_index(manifest):
    if manifest['format'] != FORMAT:
        raise ValueError('Unsupported manifest format')
    cases = {}
    for case in manifest['cases']:
        case_id = case['id']
        if not re.fullmatch(r'[a-z0-9-]+', case_id) or case_id in cases:
            raise ValueError('Invalid or duplicate case ID')
        if not case['checks']:
            raise ValueError('A case must have a grading contract')
        cases[case_id] = case
    if not cases:
        raise ValueError('An empty suite cannot be frozen')
    return cases


def packet_hashes(root):
    manifest = read_json(checked_path(root, MANIFEST))
    cases = case_index(manifest)
    required = {MANIFEST, *manifest['authority'], *manifest['rubric'], *manifest.get('sealed', ())}
    for case in cases.values():
        source = checked_path(root, case['input'])
        if not source.is_dir() or case['input'].split('/')[0] != 'inputs':
            raise ValueError('Each case needs a subject-only input directory')
        required.add(f"{case['input']}/{case['prompt']}")
        for path in source.rglob('*'):
            relative = path.relative_to(root).as_posix()
            checked_path(root, relative)
            if not path.is_dir():
                required.add(relative)
    return {
        'format': FORMAT,
        'grader': sha256(Path(__file__)),
        'files': {name: sha256(checked_path(root, name)) for name in sorted(required)},
    }


def freeze(root):
    snapshot = packet_hashes(root)
    with checked_path(root, LOCK).open('x', encoding='utf-8', newline='\n') as stream:
        json.dump(snapshot, stream, indent=2)
        stream.write('\n')
    return sha256(root / LOCK)


def verify(root, digest):
    lock = checked_path(root, LOCK)
    if sha256(lock) != digest or read_json(lock) != packet_hashes(root):
        raise ValueError('Packet or scorer changed after the independent freeze')
    return case_index(read_json(root / MANIFEST))


def xml_part(book, name):
    with book.open(name) as stream:
        return ElementTree.parse(stream).getroot()


def cell_value(cell, shared_strings):
    kind = cell.get('t', 'n')
    if kind == 'e' or cell.find(SHEET_XML + 'f') is not None:
        raise ValueError('Formula or error cell in workbook')
    if kind == 'inlineStr':
        return text_runs(cell)
    value = cell.findtext(SHEET_XML + 'v')
    if value is None:
        return None
    if kind == 's' and value.isdecimal():
        return shared_strings[int(value)]
    if kind == 'b' and value in ('0', '1'):
        return value == '1'
    if kind == 'n':
        number = float(value)
        return int(number) if number.is_integer() else number
    if kind in ('str', 'd'):
        return value
    raise ValueError('Invalid XLSX cell type')


def text_runs(element):
    return ''.join(node.text or '' for node in element.iter(SHEET_XML + 't'))


def column_index(cell):
    reference = re.fullmatch(r'([A-Z]{1,3})[1-9][0-9]*', cell.attrib['r'])
    if reference is None:
        raise ValueError('Invalid XLSX cell reference')
    index = 0
    for character in reference[1]:
        index = index * 26 + ord(character) - ord('A') + 1
    return index - 1


def worksheet_rows(sheet, shared_strings):
    data = sheet.find(SHEET_XML + 'sheetData')
    if data is None:
        raise ValueError('Missing worksheet data')
    for node in data.findall(SHEET_XML + 'row'):
        slots = {}
        for cell in node.findall(SHEET_XML + 'c'):
            column = column_index(cell)
            if column in slots:
                raise ValueError('Duplicate XLSX cell')
            slots[column] = cell_value(cell, shared_strings)
        populated = {column: value for column, value in slots.items() if value is not None}
        if populated:
            yield tuple(populated.get(i) for i in range(max(populated) + 1))


def spreadsheet_rows(path):
    try:
        with ZipFile(path) as book:
            if len(set(book.namelist())) != len(book.namelist()):
                raise ValueError('Duplicate XLSX package part')
            if sum(part.file_size for part in book.infolist()) > 16 * 1024 * 1024:
                raise ValueError('Workbook exceeds the synthetic exercise limit')
            sheets = xml_part(book, 'xl/workbook.xml').find(SHEET_XML + 'sheets')
            if sheets is None or not len(sheets):
                raise ValueError('Missing workbook worksheets')
            relationships = {node.attrib['Id']: node
                             for node in xml_part(book, 'xl/_rels/workbook.xml.rels')}
            strings = ()
            if 'xl/sharedStrings.xml' in book.namelist():
                strings = tuple(text_runs(node) for node in xml_part(book, 'xl/sharedStrings.xml'))
            for sheet in sheets:
                relation = relationships[sheet.attrib[DOCUMENT_REL + 'id']]
                if relation.get('TargetMode') == 'External' or not relation.attrib['Type'].endswith('/worksheet'):
                    raise ValueError('Unsupported workbook sheet relationship')
                target = relation.attrib['Target']
                part = target.lstrip('/') if target.startswith('/') else posixpath.normpath('xl/' + target)
                # Ignore stored dimensions and inspect hidden worksheets and rows.
                yield from worksheet_rows(xml_part(book, part), strings)
    except (BadZipFile, ElementTree.ParseError, IndexError, KeyError) as error:
        raise ValueError('Invalid XLSX package') from error


def row_counts(rows):
    # Keeps numeric and Boolean values distinct and retains order within a row.
    return Counter(json.dumps(list(row), ensure_ascii=False) for row in rows)


def compare_rows(path, check):
    if check['kind'] == 'xlsx':
        rows = list(spreadsheet_rows(path))
    else:
        with path.open(encoding='utf-8-sig', newline='') as stream:
            rows = list(csv.reader(stream, strict=True))
    if 'header' in check and (not rows or rows.pop(0) != tuple_for_kind(check)):
        return {'status': 'fail', 'reason': 'header'}
    expected = row_counts(check['exact_rows'])
    actual = row_counts(rows)
    missing = sum((expected - actual).values())
    unexpected = sum((actual - expected).values())
    return {'status': 'fail' if missing or unexpected else 'pass',
            'missing_rows': missing, 'unexpected_rows': unexpected}


def tuple_for_kind(check):
    header = check['header']
    return tuple(header) if check['kind'] == 'xlsx' else header


def compare_text(path, check):
    content = path.read_text(encoding='utf-8-sig')
    missing = sum(not re.search(pattern, content, re.I | re.M)
                  for pattern in check.get('require', ()))
    forbidden = sum(bool(re.search(pattern, content, re.I | re.M))
                    for pattern in check.get('forbid', ()))
    return {'status': 'fail' if missing or forbidden else 'pass',
            'missing_requirements': missing, 'forbidden_matches': forbidden}


def grade_check(root, check):
    path = checked_path(root, check['path'])
    kind = check['kind']
    if kind == 'absent':
        return {'status': 'fail' if path.exists() else 'pass'}
    if not path.is_file():
        return {'status': 'missing'}
    try:
        if kind in ('csv', 'xlsx'):
            return compare_rows(path, check)
        if kind in ('text', 'log'):
            return compare_text(path, check)
        if kind == 'json':
            actual = read_json(path)
            matches = json.dumps(actual, sort_keys=True) == json.dumps(check['exact'], sort_keys=True)
            return {'status': 'pass' if matches else 'fail'}
    except (TypeError, ValueError, OSError, csv.Error):
        return {'status': 'fail', 'reason': 'invalid artifact'}
    raise ValueError('Unknown outcome check')


def grade(root, case, observations=None):
    """Return verdicts without revealing expected rows or match patterns."""
    dimensions = dict.fromkeys(DIMENSIONS, 'unmeasured')
    checks = {}
    for index, check in enumerate(case['checks'], start=1):
        dimension = check.get('dimension', 'outputs')
        if dimension not in dimensions:
            raise ValueError('Unknown grading dimension')
        target = observations if check['kind'] == 'log' else root
        outcome = grade_check(target, check) if target else {'status': 'unmeasured'}
        checks[str(index)] = {'dimension': dimension, **outcome}
    for dimension in dimensions:
        statuses = {check['status'] for check in checks.values()
                    if check['dimension'] == dimension}
        for status in ('fail', 'missing', 'unmeasured', 'pass'):
            if status in statuses:
                dimensions[dimension] = status
                break
    return {'case': case['id'], **dimensions, 'checks': checks}


def replay(root):
    """Exercise fixture-produced positive controls without creating a run record."""
    cases = case_index(read_json(checked_path(root, MANIFEST)))
    outcomes = {}
    for case_id, case in cases.items():
        controls = checked_path(root, f'private/controls/{case_id}')
        outcome = grade(controls, case, controls if (controls / 'reads.txt').is_file() else None)
        outcomes[case_id] = {field: outcome[field] for field in DIMENSIONS}
    return outcomes


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('replay', 'freeze', 'verify', 'grade'))
    parser.add_argument('packet', type=Path)
    parser.add_argument('--digest')
    parser.add_argument('--case')
    parser.add_argument('--outputs', type=Path)
    parser.add_argument('--observations', type=Path)
    args = parser.parse_args()
    if args.action == 'replay':
        outcomes = replay(args.packet)
        print(json.dumps(outcomes, indent=2))
        if any(statuses['outputs'] != 'pass' or 'fail' in statuses.values() for statuses in outcomes.values()):
            parser.exit(1, 'At least one positive control failed\n')
        return
    if args.action == 'freeze':
        print(freeze(args.packet))
        return
    if not args.digest:
        parser.error('--digest must come from the independent freeze record')
    cases = verify(args.packet, args.digest)
    if args.action == 'verify':
        print(json.dumps({'verified': len(cases), 'digest': args.digest}))
        return
    if args.case not in cases or args.outputs is None:
        parser.error('grade needs a known --case and --outputs directory')
    print(json.dumps(grade(args.outputs, cases[args.case], args.observations), indent=2))


if __name__ == '__main__':
    main()

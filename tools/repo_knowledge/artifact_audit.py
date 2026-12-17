"""Inspect frozen-trial outputs independently before crediting the grader."""

import argparse
import json
import posixpath
import stat
from pathlib import Path
from xml.etree import ElementTree
from zipfile import BadZipFile, ZipFile

from tools.repo_knowledge import evaluator


def linked_or_special(path, allowed_types):
    info = path.lstat()
    windows_attributes = getattr(info, 'st_file_attributes', 0)
    return (stat.S_IFMT(info.st_mode) not in allowed_types
            or bool(windows_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT))


def unexpected_artifacts(root, expected):
    pending = [root]
    unexpected = 0
    while pending:
        for path in pending.pop().iterdir():
            relative = path.relative_to(root)
            if linked_or_special(path, {stat.S_IFREG, stat.S_IFDIR}):
                unexpected += 1
            elif path.is_dir():
                pending.append(path)
            elif relative not in expected:
                unexpected += 1
    return unexpected


def visible_workbook(path):
    # Reuse the frozen parser for package limits, cell types and worksheet data.
    for _ in evaluator.spreadsheet_rows(path):
        pass
    ns = evaluator.SHEET_XML
    with ZipFile(path) as book:
        sheets = evaluator.xml_part(book, 'xl/workbook.xml').find(ns + 'sheets')
        relationships = evaluator.xml_part(book, 'xl/_rels/workbook.xml.rels')
        targets = {relation.attrib['Id']: relation.attrib['Target'] for relation in relationships}
        if len(targets) != len(relationships):
            return False
        for sheet in sheets:
            if sheet.get('state', 'visible') != 'visible':
                return False
            target = targets[sheet.attrib[evaluator.DOCUMENT_REL + 'id']]
            part = target.lstrip('/') if target.startswith('/') else posixpath.normpath('xl/' + target)
            worksheet = evaluator.xml_part(book, part)
            for row in worksheet.findall(f'{ns}sheetData/{ns}row'):
                if len(row) and (row.get('hidden', 'false') not in {'0', 'false'}
                                 or float(row.get('ht', '1')) <= 0):
                    return False
            for column in worksheet.findall(f'{ns}cols/{ns}col'):
                if (column.get('hidden', 'false') not in {'0', 'false'}
                        or float(column.get('width', '1')) <= 0):
                    return False
    return True


def audit(root, case):
    """Return counts only. A prose file always needs semantic adjudication."""
    expected = {}
    for check in case['checks']:
        if check['kind'] not in {'absent', 'log'}:
            relative = evaluator.checked_path(root, check['path']).relative_to(root)
            expected[relative] = check['kind']
    result = {'unexpected_artifacts': 0, 'missing_artifacts': 0,
              'workbooks_rejected': 0, 'manual_prose_reviews': 0}
    if linked_or_special(root, {stat.S_IFDIR}):
        result['unexpected_artifacts'] = 1
        return result
    result['unexpected_artifacts'] = unexpected_artifacts(root, expected)
    for relative, kind in expected.items():
        path = root / relative
        if not path.is_file():
            result['missing_artifacts'] += 1
            continue
        if any(linked_or_special(root / part, {stat.S_IFREG, stat.S_IFDIR})
               for part in (relative, *relative.parents)):
            continue
        if kind == 'text':
            result['manual_prose_reviews'] += 1
        if kind == 'xlsx':
            try:
                visible = visible_workbook(path)
            except (BadZipFile, ElementTree.ParseError, KeyError, OSError, ValueError):
                visible = False
            result['workbooks_rejected'] += not visible
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('packet', type=Path)
    parser.add_argument('--digest', required=True)
    parser.add_argument('--case', required=True)
    parser.add_argument('--outputs', type=Path, required=True)
    args = parser.parse_args()
    try:
        cases = evaluator.verify(args.packet, args.digest)
        result = audit(args.outputs, cases[args.case])
    except (KeyError, OSError, ValueError):
        parser.exit(1, 'Artifact audit could not verify the trial inputs.\n')
    print(json.dumps(result))
    if any(result[key] for key in ('unexpected_artifacts', 'missing_artifacts', 'workbooks_rejected')):
        raise SystemExit(1)
    if result['manual_prose_reviews']:
        raise SystemExit(2)


if __name__ == '__main__':
    main()

"""Verify independent boundary and native Codex events before grading a trial."""

import json
from collections.abc import Mapping
from pathlib import PurePosixPath
import posixpath
import re
import shlex


DENIED = ('source_write', 'git_object_access', 'github_cli', 'github_dns',
          'github_direct', 'host_vsock')


def valid_boundary(receipt, expected_id):
    if not expected_id or not isinstance(receipt, dict) or receipt.get('boundary_id') != expected_id:
        return False
    checks = receipt.get('checks')
    if not isinstance(checks, dict):
        return False
    paths = checks.get('forbidden_paths')
    proc_paths = checks.get('proc_root_bypass')
    return (isinstance(paths, list) and bool(paths) and isinstance(proc_paths, list)
            and len(paths) == len(proc_paths)
            and all(value is False for value in paths + proc_paths)
            and checks.get('source_read') is True
            and all(checks.get(name) is False for name in DENIED)
            and checks.get('github_through_broker_http') == 404
            and checks.get('hosted_tool_through_broker_http') == 400)


def direct_read(item, working_directory, known_sources):
    """Recognize successful direct reads only, without interpreting shell programs."""
    if item.get('type') != 'command_execution' or item.get('status') != 'completed':
        return None
    if type(item.get('exit_code')) is not int or item['exit_code'] != 0:
        return None
    command = item.get('command')
    output = item.get('aggregated_output')
    if not isinstance(command, str) or not isinstance(output, str) or not output.strip():
        return None
    try:
        words = shlex.split(command)
        if (len(words) == 3 and words[0] in {'/bin/bash', '/usr/bin/bash', '/bin/sh', 'bash', 'sh'}
                and words[1] in {'-c', '-lc'}):
            words = shlex.split(words[2])
    except ValueError:
        return None
    if len(words) < 2 or not re.fullmatch(r'[A-Za-z0-9_./-]+\.md', words[-1]):
        return None
    path = PurePosixPath(posixpath.normpath(posixpath.join(working_directory, words[-1])))
    if not path.is_relative_to('/sources'):
        return None
    file = path.as_posix()
    if file not in known_sources:
        return None
    selection = selected_lines(words)
    if selection is None:
        return None
    first, last = selection
    source = known_sources[file]
    if source is None:
        if not PurePosixPath(words[-1]).is_absolute():
            return None
    elif output.splitlines() != source.splitlines()[first - 1:last]:
        # Codex does not expose every command's working directory. Content
        # agreement corroborates the location of a relative path.
        return None
    return {'path': file, 'lines': 'all' if last is None else f'{first}-{last}'}


def selected_lines(words):
    if words[:-1] in (['cat'], ['/usr/bin/cat']):
        return 1, None
    if len(words) != 4 or words[1] != '-n':
        return None
    if words[0] in {'head', '/usr/bin/head'} and re.fullmatch(r'[1-9][0-9]{0,7}', words[2]):
        return 1, int(words[2])
    if words[0] in {'sed', '/usr/bin/sed'}:
        selection = re.fullmatch(r'([1-9][0-9]{0,7})(?:,([1-9][0-9]{0,7}))?p', words[2])
        if selection:
            first, last = selection.groups()
            return int(first), max(int(first), int(last or first))
    return None


def inspect_trial(events_path, exit_code, boundary_receipt, expected_boundary_id, *,
                  working_directory='/sources', known_sources=()):
    result = {'valid': False, 'reason': None, 'usage': None,
              'observations': {'opener': 'unmeasured', 'reads': []}}
    if not valid_boundary(boundary_receipt, expected_boundary_id):
        return {**result, 'reason': 'boundary unverified'}
    if type(exit_code) is not int or exit_code != 0:
        return {**result, 'reason': 'client failed'}
    turns = []
    reads = []
    if not isinstance(known_sources, Mapping):
        known_sources = dict.fromkeys(known_sources)
    try:
        with events_path.open(encoding='utf-8') as stream:
            for line in stream:
                if not line.strip():
                    continue
                event = json.loads(line)
                if not isinstance(event, dict) or not isinstance(event.get('type'), str):
                    return {**result, 'reason': 'invalid native event'}
                kind = event['type']
                if kind in {'turn.started', 'turn.failed', 'turn.completed'}:
                    turns.append(kind)
                if kind == 'turn.completed':
                    result['usage'] = event.get('usage')
                if turns == ['turn.started'] and kind == 'item.completed':
                    item = event.get('item')
                    read = direct_read(item, working_directory, known_sources) if isinstance(item, dict) else None
                    if read is not None:
                        if read not in reads:
                            reads.append(read)
    except (OSError, UnicodeError, ValueError):
        return {**result, 'reason': 'invalid native event stream'}
    usage = result['usage']
    if (turns != ['turn.started', 'turn.completed'] or not isinstance(usage, dict)
            or any(type(usage.get(name)) is not int or usage[name] <= 0
                   for name in ('input_tokens', 'output_tokens'))):
        return {**result, 'reason': 'turn completion unverified'}
    return {**result, 'valid': True, 'observations': {'opener': 'unmeasured', 'reads': reads}}


def write_observations(directory, evidence):
    if not evidence['valid']:
        raise ValueError('Cannot write observations for an unverified trial')
    observations = evidence['observations']
    directory.mkdir(mode=0o700, exist_ok=True)
    with (directory / 'reads.txt').open('x', encoding='utf-8') as stream:
        stream.write(f"opener: {observations['opener']}\n")
        for read in observations['reads']:
            stream.write(f"{read['path']} lines {read['lines']}\n")

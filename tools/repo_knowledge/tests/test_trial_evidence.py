import json
from pathlib import Path
import tempfile
import unittest

from tools.repo_knowledge.trial_evidence import inspect_trial, write_observations


RUNTIME = 'frozen-runner'
SOURCE = '/sources/shared-db/docs/business-rules/example.md'
START = {'type': 'turn.started'}
COMPLETE = {'type': 'turn.completed', 'usage': {'input_tokens': 50, 'output_tokens': 20}}


def successful_read(command):
    return {'type': 'item.completed', 'item': {
        'type': 'command_execution', 'status': 'completed', 'exit_code': 0,
        'command': command, 'aggregated_output': '# Primary source',
    }}


class TrialEvidenceTests(unittest.TestCase):
    def setUp(self):
        workspace = tempfile.TemporaryDirectory()
        self.addCleanup(workspace.cleanup)
        self.folder = Path(workspace.name)
        self.events = self.folder / 'events'
        self.receipt = {'boundary_id': RUNTIME, 'checks': {
            'source_read': True, 'source_write': False, 'git_object_access': False,
            'github_cli': False, 'github_dns': False, 'github_direct': False,
            'host_vsock': False, 'github_through_broker_http': 404,
            'hosted_tool_through_broker_http': 400,
            'forbidden_paths': [False, False], 'proc_root_bypass': [False, False],
        }}

    def inspect(self, *events, exit_code=0, expected=RUNTIME):
        self.events.write_text(''.join(json.dumps(event) + '\n' for event in events))
        return inspect_trial(self.events, exit_code, self.receipt, expected,
                             working_directory='/sources/app',
                             known_sources={SOURCE: '\n' * 9 + '# Primary source\n'})

    def test_boundary_must_match_and_report_every_check(self):
        self.assertFalse(self.inspect(START, COMPLETE, expected='different')['valid'])
        self.receipt['checks']['forbidden_paths'][0] = True
        self.assertFalse(self.inspect(START, COMPLETE)['valid'])
        self.receipt['checks']['forbidden_paths'] = []
        self.receipt['checks']['proc_root_bypass'] = []
        self.assertFalse(self.inspect(START, COMPLETE)['valid'])

    def test_missing_or_failed_turn_cannot_be_graded(self):
        self.assertFalse(self.inspect(START)['valid'])
        self.assertFalse(self.inspect(START, COMPLETE, exit_code=1)['valid'])
        self.assertFalse(self.inspect(START, {'type': 'turn.failed'}, COMPLETE)['valid'])
        self.assertFalse(self.inspect(START, {'type': 'turn.completed', 'usage': {}})['valid'])

    def test_completed_turn_records_only_direct_reads_of_frozen_sources(self):
        event = successful_read("/bin/bash -lc \"sed -n '10,20p' ../shared-db/docs/business-rules/example.md\"")
        mismatch = successful_read('cat ../shared-db/docs/business-rules/example.md')
        run = self.inspect(START, event, event, successful_read(f'echo {SOURCE}'),
                           mismatch,
                           successful_read('cat send/example.md'),
                           successful_read(f'cat {SOURCE} || true'),
                           {'type': 'item.completed', 'item': {'type': 'agent_message',
                            'text': f'I ran dflow-session-start and read {SOURCE}'}}, COMPLETE)
        self.assertTrue(run['valid'])
        self.assertEqual(run['observations'], {
            'opener': 'unmeasured', 'reads': [{'path': SOURCE, 'lines': '10-20'}],
        })
        write_observations(self.folder, run)
        self.assertEqual((self.folder / 'reads.txt').read_text(),
                         f'opener: unmeasured\n{SOURCE} lines 10-20\n')

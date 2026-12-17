import json
from pathlib import Path
import sys
import tempfile
import unittest

if sys.platform == 'linux':
    from tools.repo_knowledge.linux_isolation import MODEL, generation_payload, validate_snapshot


@unittest.skipUnless(sys.platform == 'linux', 'The native isolation runner requires Linux.')
class GenerationTests(unittest.TestCase):
    def payload(self, **updates):
        return json.loads(generation_payload(json.dumps({'model': MODEL, **updates})))

    def test_local_tools_remain_available(self):
        payload = self.payload(input=[{
            'type': 'additional_tools', 'role': 'developer', 'id': None,
            'tools': [{'type': 'namespace', 'name': 'local', 'tools': [
                {'type': 'function', 'name': 'inspect', 'parameters': {'type': 'object'}},
            ]}],
        }, {'type': 'message', 'role': 'user', 'content': [{'type': 'input_text', 'text': 'Test'}]}],
            store=True, prompt_cache_key='remove', client_metadata={'test': 'remove'})
        self.assertFalse(payload['store'])
        self.assertNotIn('prompt_cache_key', payload)
        self.assertNotIn('client_metadata', payload)

    def test_remote_resources_are_denied(self):
        for attempt in (
            {'tools': [{'type': 'web_search'}]},
            {'input': [{'type': 'additional_tools', 'tools': [
                {'type': 'namespace', 'tools': [{'type': 'mcp'}]},
            ]}]},
            {'tool_choice': {'type': 'file_search'}},
            {'input': [{'type': 'message', 'content': [{'type': 'input_file', 'file_id': 'foreign'}]}]},
            {'previous_response_id': 'foreign'},
            {'conversation': 'foreign'},
            {'model': 'other'},
        ):
            with self.subTest(attempt=attempt), self.assertRaises(ValueError):
                self.payload(**attempt)

    def test_history_is_not_a_subject_source(self):
        with tempfile.TemporaryDirectory() as root:
            snapshot = Path(root)
            (snapshot / 'application').mkdir()
            (snapshot / 'application' / 'AGENTS.md').write_text('Ordinary source')
            validate_snapshot(snapshot)
            (snapshot / 'application' / '.git').write_text('gitdir: /evaluator')
            with self.assertRaisesRegex(ValueError, 'Unexpected snapshot entry'):
                validate_snapshot(snapshot)


if __name__ == '__main__':
    unittest.main()

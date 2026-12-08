"""Synthetic Ubuntu transport checks; no private data or network."""
import os
import sys
import shutil
from pathlib import Path
import subprocess
import tempfile
import unittest

from test_transcript_zcode_export import make_db

ROOT = Path(__file__).resolve().parents[1]


@unittest.skipIf(sys.platform == "win32", "hetz-only transport: needs Linux flock and systemd")
class Transport(unittest.TestCase):
    def test_missing_flock_fails_and_logs_the_error(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            for command in ('dirname', 'mkdir'):
                (home / command).symlink_to(shutil.which(command))
            state = home / 'state'
            env = dict(os.environ, HOME=tmp, PATH=tmp, AI_HETZ_TRANSCRIPT_STATE=str(state))
            script = ROOT / 'bin/ai-transcripts-to-dropbox-hetz'
            result = subprocess.run([shutil.which('bash'), str(script)], env=env)
            self.assertEqual(result.returncode, 127)
            self.assertIn('lock_failed=127', (home / 'logs/transcripts-to-dropbox.log').read_text())

    @unittest.skipUnless(shutil.which('rclone'), 'rclone not installed')
    def test_real_rclone_local_transport_copies_the_quiet_index(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            db = home / '.zcode/cli/db/db.sqlite'
            db.parent.mkdir(parents=True)
            make_db(db).close()
            (home / '.claude/projects').mkdir(parents=True)
            (home / '.codex/sessions').mkdir(parents=True)
            index = home / '.codex/session_index.jsonl'
            index.write_text('{}\n')
            os.utime(index, (1, 1))
            auth = index.with_name('auth.json')
            auth.write_text('{}\n')
            os.utime(auth, (1, 1))
            env = dict(os.environ, HOME=tmp, AI_HETZ_RCLONE=shutil.which('rclone'),
                       AI_HETZ_TRANSCRIPT_REMOTE=str(home / 'remote'))
            subprocess.run(['bash', str(ROOT / 'bin/ai-transcripts-to-dropbox-hetz')], env=env, check=True)
            self.assertEqual((home / 'remote/codex/home/ai/.codex/session_index.jsonl').read_text(), '{}\n')
            self.assertFalse(list((home / 'remote').rglob('auth.json')))
            self.assertTrue((home / 'remote/zcode/sessions/ses_1.jsonl').is_file())
            self.assertFalse(list((home / 'remote').rglob('db.sqlite*')))

    def test_exports_without_database_upload_and_propagates_failures(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            db = home / '.zcode/cli/db/db.sqlite'
            db.parent.mkdir(parents=True)
            make_db(db).close()
            (home / '.zcode/cli/rollout').mkdir()
            (home / '.codex').mkdir()
            (home / '.codex/session_index.jsonl').write_text('{}\n')
            fake = home / 'rclone'
            fake.write_text('#!/bin/bash\nprintf "%s\\n" "$*" >> "$HOME/calls"\nexit "${FAIL:-0}"\n')
            fake.chmod(0o700)
            env = dict(os.environ, HOME=tmp, AI_HETZ_RCLONE=str(fake))
            script = ROOT / 'bin/ai-transcripts-to-dropbox-hetz'
            subprocess.run(['bash', str(script), '--install'], env=env, check=True)
            launcher = home / 'bin/transcripts-to-dropbox.sh'
            subprocess.run(['bash', str(launcher)], env=env, check=True)
            self.assertTrue((home / '.local/state/ai-devops/hetz-transcripts/zcode-export/ses_1.jsonl').is_file())
            calls = (home / 'calls').read_text()
            self.assertIn(
                f'copy {home}/.codex dropbox:ai/chat_transcripts/hetz/codex/home/ai/.codex '
                '--include /session_index.jsonl --max-depth 1 --min-age 15m --log-level ERROR',
                calls.splitlines(),
            )
            self.assertIn('hetz/zcode/sessions', calls)
            self.assertIn('hetz/claude', calls)
            self.assertIn('hetz/codex', calls)
            self.assertIn('model-io-sess_', calls)
            for source in ('.claude/projects', '.codex/sessions', '.codex', '.zcode/cli/rollout'):
                with self.subTest(source=source):
                    call, = [s for s in calls.splitlines() if s.startswith(f'copy {home / source} ')]
                    self.assertIn('--min-age 15m', call)
            export_call, = [s for s in calls.splitlines() if '/zcode-export ' in s]
            self.assertNotIn('--min-age', export_call)
            self.assertNotIn('db.sqlite', calls)
            self.assertNotIn('--delete', calls)
            self.assertNotEqual(subprocess.run(['bash', str(launcher)], env=dict(env, FAIL='1')).returncode, 0)


if __name__ == '__main__':
    unittest.main()

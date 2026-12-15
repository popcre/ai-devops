"""Run with python tests/test_edge_wake.py on either host."""
from pathlib import Path
import hmac
import sys
import unittest
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools/ci"))
import edge_wake as wake


class DemandTests(unittest.TestCase):
    def test_only_long_sleepers_reconnect(self):
        with tempfile.TemporaryDirectory() as directory:
            marker = Path(directory) / "runner.service"
            self.assertFalse(wake.registration_due(marker, 0))
            marker.touch()
            start = marker.stat().st_mtime
            self.assertFalse(wake.registration_due(marker, start + 6 * 86400))
            self.assertTrue(wake.registration_due(marker, start + 10 * 86400))

    def test_inventory(self):
        pools = wake.inventory()
        self.assertEqual(len(pools), 26)
        self.assertEqual(len({u for group in pools.values() for u in group}), 29)
        self.assertFalse(set(pools) & wake.WARM)
        self.assertNotIn("popcre/shared-db", pools)
        self.assertNotIn("actions-runner-u2giants-theoracle-docker.service",
                         pools["u2giants/theoracle"])

    def test_authentication(self):
        body = b'{"action":"queued","repository":{"full_name":"popcre/ai-devops"}}'
        key = b"fixture"
        sig = "sha256=" + hmac.digest(key, body, "sha256").hex()
        self.assertEqual(wake.target(body, sig, key, wake.inventory()), "popcre_ai-devops")
        self.assertIsNone(wake.target(body + b" ", sig, key, wake.inventory()))
        self.assertIsNone(wake.target(body, sig, key, {}))

    def test_only_sleep_when_safe(self):
        baseline = dict(signal=10, enabled=True, now=400, busy=False, ok=True, last=20)
        self.assertFalse(wake.wanted(**baseline))
        for change in [dict(busy=True), dict(ok=False), dict(signal=None),
                       dict(signal=399), dict(last=399), dict(enabled=False)]:
            self.assertTrue(wake.wanted(**{**baseline, **change}))


if __name__ == "__main__":
    unittest.main()

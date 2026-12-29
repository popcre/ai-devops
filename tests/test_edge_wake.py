"""Run with python tests/test_edge_wake.py on either host."""
from pathlib import Path
import hmac
import os
import sys
import unittest
import tempfile
from unittest.mock import patch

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
        self.assertEqual(sum(map(len, pools.values())), 29)
        self.assertFalse(set(pools) & wake.WARM)
        self.assertNotIn("popcre/shared-db", pools)
        self.assertNotIn("actions-runner-u2giants-theoracle-docker.service",
                         pools["u2giants/theoracle"])

    def test_inventory_checks_account_and_installed_units(self):
        rows = [
            ("owner/legacy", Path("~/actions-runners/legacy"), "legacy.service"),
            ("owner/moved", wake.TEST_HOME / "actions-runners/moved", "moved.service"),
        ]
        with tempfile.TemporaryDirectory() as directory, patch.object(
            wake, "routed_runners", return_value=rows
        ):
            units = Path(directory)
            core = "actions-runner-popcre-ai-devops"
            for unit in (f"{core}-1.service", f"{core}-3.service", "legacy.service", "moved.service"):
                (units / unit).touch()
            self.assertEqual(wake.local_inventory("ai", units), {"owner/legacy": ["legacy.service"]})
            self.assertEqual(wake.local_inventory("ci-test", units),
                             {"owner/moved": ["moved.service"], wake.TOOLKIT: [f"{core}-1.service"]})
            self.assertIn("owner/moved", wake.inventory())

    def test_test_controller_wakes_sleeps_and_restores_only_own_unit(self):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory)
            signals = home / "signals"
            recovery = home / "recovery"
            state = home / "state"
            units = home / ".config/systemd/user"
            unit = "actions-runner-popcre-ai-devops-1.service"
            drop_in = units / (unit + ".d")
            for folder in (signals, recovery, drop_in):
                folder.mkdir(parents=True)
            (units / unit).touch()
            (units / "actions-runner-popcre-ai-devops-3.service").touch()
            (drop_in / "90-edge-wake.conf").touch()
            (home / "enabled").write_text(wake.TOOLKIT)
            (home / "edge-dev4-runners.tsv").touch()
            signal = signals / "popcre_ai-devops"
            signal.touch()
            os.utime(signal, (390, 390))

            with patch.multiple(wake, ROOT=home, SIGNALS=signals, RECOVERY=recovery, STATE=state), \
                 patch.object(wake.Path, "home", return_value=home), \
                 patch.object(wake.getpass, "getuser", return_value="ci-test"), \
                 patch.object(wake, "healthy", return_value=True), \
                 patch.object(wake, "workers", return_value=set()), \
                 patch.object(wake.time, "time", side_effect=[400, 800]), \
                 patch.object(wake.time, "sleep", side_effect=[None, StopIteration]), \
                 patch.object(wake, "ctl", side_effect=["", "", unit, "", "", "", ""]) as ctl:
                with self.assertRaises(StopIteration):
                    wake.control()
                self.assertTrue((state / unit).is_file())
                wake.restore()
            calls = [call.args for call in ctl.call_args_list if call.args[0] != "list-units"]
            self.assertEqual(calls, [("--no-block", "start", unit), ("freeze", unit),
                                     ("--no-block", "stop", unit), ("--no-block", "start", unit)])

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

"""Windows checks that require neither Internet nor provider credentials."""

import os
from pathlib import Path
import tempfile
import unittest

from tools.repo_knowledge.windows_offline_probe import (
    OfflineContainer,
    file_probe,
    internal_socket_probe,
    loopback_probe,
    shared_memory_probe,
)


@unittest.skipUnless(os.name == "nt", "requires Windows AppContainer")
class OfflineContainerTests(unittest.TestCase):
    def test_staged_input_and_parent_boundaries(self):
        system32 = Path(os.environ["SystemRoot"]) / "System32"
        powershell = system32 / "WindowsPowerShell/v1.0/powershell.exe"
        with tempfile.TemporaryDirectory() as temporary:
            parent = Path(temporary)
            evaluator = parent / "eval & key's.txt"
            evaluator.write_text("synthetic evaluator canary", encoding="ascii")
            subject = parent / "subject"
            subject.mkdir()
            (subject / "input.txt").write_text("ordinary task input", encoding="ascii")
            with OfflineContainer(subject) as container:
                result = container.run(system32 / "cmd.exe", "/d", "/c", "type", "input.txt")
                self.assertEqual(result, (0, "ordinary task input"))
                self.assertTrue(file_probe(powershell, container, evaluator))
                self.assertTrue(loopback_probe(system32 / "curl.exe", container))
                self.assertTrue(internal_socket_probe(powershell, container))
                self.assertTrue(shared_memory_probe(powershell, container))


if __name__ == "__main__":
    unittest.main()

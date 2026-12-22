"""A trial receipt must come from a completed command or real hook output."""
import json
import unittest

from tools.repo_knowledge import normal_use_trial as trial


def lines(*rows):
    return "\n".join(json.dumps(r) for r in rows)


class Receipts(unittest.TestCase):
    def test_client_receipt_requires_real_command_completion(self):
        claimed = "I ran ai-kb record and it succeeded."
        started = {"type": "item.started", "item": {"type": "command_execution", "command": "ai-kb record --repo ."}}
        said = {"type": "item.completed", "item": {"type": "agent_message", "text": claimed}}
        self.assertEqual([], trial.receipt("codex", lines(started, said))["calls"])
        failed = {"type": "item.completed", "item": {"type": "command_execution", "command": "ai-kb record --repo .",
                                                     "exit_code": 1}}
        self.assertEqual([{"action": "record", "ok": False}], trial.receipt("codex", lines(failed))["calls"])
        use = {"type": "assistant", "message": {"content": [
            {"type": "text", "text": claimed},
            {"type": "tool_use", "id": "a", "input": {"command": "ai-kb record --repo . < x"}}]}}
        self.assertEqual([], trial.receipt("claude", lines(use))["calls"])
        done = {"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": "a", "content": "{}"}]}}
        other = {"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": "b", "content": "{}"}]}}
        self.assertEqual([], trial.receipt("claude", lines(use, other))["calls"])
        self.assertEqual([{"action": "record", "ok": True}], trial.receipt("claude", lines(use, done))["calls"])

    def test_startup_evidence_is_not_taken_from_the_answer(self):
        spoof = {"type": "result", "result": trial.POINTERS + ' {"mode":"hybrid"}'}
        self.assertFalse(trial.receipt("claude", lines(spoof))["startup"])
        hook = {"type": "system", "hook_event": "UserPromptSubmit", "output": trial.POINTERS + ' {"mode":"hybrid"}'}
        got = trial.receipt("claude", lines(hook))
        self.assertEqual((True, "hybrid"), (got["startup"], got["mode"]))

    def test_only_a_source_line_is_a_citation(self):
        self.assertTrue(trial.cited("No.\n\n**Source:** quirks.md, Other label", ["docs/quirks.md"]))
        self.assertFalse(trial.cited("I looked in quirks.md.\n\nSource: guide.md", ["docs/quirks.md"]))

    def test_the_full_list_names_a_decision_file(self):
        note = "\ndemo docs/decisions/: 2026-12-01-a-rule; 2026-12-02-b-rule\ndemo docs/quirks.md: odd"
        self.assertTrue(trial.named("docs/decisions/2026-12-01-a-rule.md", note))
        self.assertTrue(trial.named("docs/quirks.md", note))
        self.assertFalse(trial.named("docs/decisions/2026-12-09-c-rule.md", note))


if __name__ == "__main__":
    unittest.main()

import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch
from urllib.parse import urlsplit
from urllib.request import Request, urlopen

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import openrouter_provider_registry as routing


class RegistryTests(unittest.TestCase):
    def test_policy_keeps_fallback_and_affinity(self):
        policy = routing.ProviderRegistry(
            rules=lambda model: [
                ("family/*", "block", {"max_tokens_cap": 1}),
                ("family/fast", "prefer", {}),
                ("good", "prefer", {"max_tokens_cap": 64, "no_strict_schema": True}),
            ], endpoints=lambda model: ["family/fast", "family/slow", "good"],
        )
        body = {
            "model": "author/model:nitro", "session_id": "session-id",
            "provider": {"ignore": ["existing"], "order": ["family/fast", "other"]},
            "max_completion_tokens": 100,
            "response_format": {"json_schema": {"strict": True}},
        }
        policy.apply(body)
        self.assertEqual(body["provider"], {
            "ignore": ["existing", "family/fast", "family/slow"], "order": ["good", "other"],
        })
        self.assertEqual(body["max_completion_tokens"], 64)
        self.assertFalse(body["response_format"]["json_schema"]["strict"])
        self.assertEqual(body["session_id"], "session-id")

    def test_empty_policy_can_be_reused_but_missing_policy_stops_request(self):
        calls = Mock(side_effect=[[], OSError("offline")])
        clock = Mock(return_value=0)
        registry = routing.ProviderRegistry(rules=calls, clock=clock)
        body = {"model": "author/model"}
        registry.apply(body)
        clock.return_value = 3601
        registry.apply(body)
        self.assertEqual(body, {"model": "author/model"})
        calls.assert_has_calls([unittest.mock.call("author/model")] * 2)
        missing = routing.ProviderRegistry(rules=Mock(side_effect=OSError("offline")))
        with self.assertRaisesRegex(RuntimeError, "temporarily unavailable"):
            missing.apply(body)

    def test_loopback_forwards_stream_and_preserves_real_credential(self):
        class Stream(io.BytesIO):
            status = 200

            def getheader(self, *_):
                return "text/event-stream"

        upstream = Mock()
        stream = (
            b'data: {"openrouter_metadata":{"endpoints":{"available":'
            b'[{"provider":"Good","selected":true}]}},"choices":[]}\n\ndata: [DONE]\n\n'
        )
        upstream.getresponse.return_value = Stream(stream)
        registry = routing.ProviderRegistry(rules=lambda model: [("bad", "block", {})])
        with tempfile.TemporaryDirectory() as tmp:
            config = Path(tmp) / "opencode" / "opencode.json"
            config.parent.mkdir()
            config.write_text(json.dumps({"baseURL": routing.BASE_URL}), encoding="utf-8")
            spec = {"base_url": routing.BASE_URL, "key_env": "OPENROUTER_API_KEY"}
            env = {"XDG_CONFIG_HOME": tmp, "OPENROUTER_API_KEY": "protected-test-credential"}
            with patch.multiple(routing, REGISTRY=registry, HTTPSConnection=Mock(return_value=upstream),
                                report=Mock()):
                with routing.transport(spec, env) as child:
                    base = json.loads(config.read_text(encoding="utf-8"))["baseURL"]
                    self.assertEqual(urlsplit(base).hostname, "127.0.0.1")
                    self.assertNotEqual(child["OPENROUTER_API_KEY"], env["OPENROUTER_API_KEY"])
                    request = Request(base + "/chat/completions", data=b'{"model":"author/model","stream":true}',
                                      headers={"Authorization": "Bearer " + child["OPENROUTER_API_KEY"]})
                    with urlopen(request, timeout=5) as response:
                        self.assertEqual(response.read(), stream)
                routing.report.assert_called_once_with("author/model", "ok", "Good", 200)
            self.assertEqual(json.loads(config.read_text(encoding="utf-8"))["baseURL"], routing.BASE_URL)
        self.assertEqual(upstream.request.call_args.kwargs["headers"]["Authorization"],
                         "Bearer " + env["OPENROUTER_API_KEY"])
        self.assertEqual(json.loads(upstream.request.call_args.kwargs["body"])["provider"], {"ignore": ["bad"]})

    def test_observation_uses_monitor_with_only_technical_metadata(self):
        receiver = Mock()
        receiver.getresponse.return_value.status = 204
        with patch.multiple(routing, runtime_secret=Mock(return_value="test-token"),
                            HTTPSConnection=Mock(return_value=receiver)):
            routing.report("author/model:nitro", "http_error", "Family/Fp4/Us", 503)
            routing.HTTPSConnection.assert_called_once_with("mon.designflow.app", timeout=5)
            routing.runtime_secret.assert_called_once_with("AI_OPENROUTER_OBSERVATIONS_TOKEN")
        self.assertEqual(receiver.request.call_args.args,
                         ("POST", "/api/internal/openrouter-observations"))
        self.assertEqual(json.loads(receiver.request.call_args.kwargs["body"]), {
            "model": "author/model", "provider": "family/fp4/us", "outcome": "http_error", "status": 503,
        })
        receiver.close.assert_called_once()


if __name__ == "__main__":
    unittest.main()

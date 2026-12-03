from contextlib import contextmanager, redirect_stdout
from http.client import BadStatusLine, IncompleteRead
import io
import json
import os
from pathlib import Path
import socket
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch
from urllib.parse import urlsplit
from urllib.request import Request, urlopen

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import openrouter_provider_registry as routing
import deepseek_harness_chat as harness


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
        try:
            with socket.socket() as probe:
                probe.bind(("127.0.0.1", 0))
        except PermissionError:
            self.skipTest("Loopback sockets are unavailable")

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


class RequestTests(unittest.TestCase):
    def setUp(self):
        self.upstream = Mock()
        self.report = Mock()
        self.registry = routing.ProviderRegistry(rules=lambda model: [("blocked", "block", {})])
        patches = patch.multiple(
            routing, REGISTRY=self.registry, HTTPSConnection=Mock(return_value=self.upstream),
            report=self.report,
        )
        patches.start()
        self.addCleanup(patches.stop)
        self.handler = routing.OpenRouterRequest.__new__(routing.OpenRouterRequest)
        self.handler.server = Mock(token="local-token", upstream_key="upstream-key")
        self.handler.path = "/api/v1/chat/completions"
        self.handler.connection = Mock()
        self.handler.wfile = io.BytesIO()
        self.handler.send_response = Mock()
        self.handler.send_header = Mock()
        self.handler.end_headers = Mock()

    def post(self, **fields):
        body = json.dumps({"model": "author/model", **fields}).encode()
        self.handler.headers = {"Content-Length": str(len(body)), "Authorization": "Bearer local-token"}
        self.handler.rfile = io.BytesIO(body)
        self.handler.do_POST()

    def test_invalid_provider_returns_400_without_loading_rules(self):
        self.registry.rules = Mock()
        for provider in ([], "bad", {"ignore": 1}, {"ignore": [None]}, {"order": "bad"},
                         {"order": [{}]}):
            with self.subTest(provider=provider):
                self.post(provider=provider)
                self.handler.send_response.assert_called_with(400)
        self.registry.rules.assert_not_called()
        routing.HTTPSConnection.assert_not_called()

    def test_null_provider_lists_are_accepted_and_policy_still_applies(self):
        self.upstream.getresponse.return_value = Mock(
            status=200, getheader=Mock(return_value="application/json"), read=Mock(return_value=b"{}"),
        )
        self.post(provider={"ignore": None, "order": None})
        self.handler.send_response.assert_called_once_with(200)
        forwarded = json.loads(self.upstream.request.call_args.kwargs["body"])
        self.assertEqual(forwarded["provider"], {"ignore": ["blocked"], "order": []})
        self.assertEqual(self.handler.wfile.getvalue(), b"{}")
        self.report.assert_called_once_with("author/model", "ok", None, 200)

    def test_non_streaming_upstream_error_preserves_response_and_reports_provider(self):
        data = b'{"error":{"message":"unavailable","metadata":{"provider_name":"Example"}}}'
        self.upstream.getresponse.return_value = Mock(
            status=503, getheader=Mock(return_value="application/json"), read=Mock(return_value=data),
        )
        self.post()
        self.handler.send_response.assert_called_once_with(503)
        self.assertEqual(self.handler.wfile.getvalue(), data)
        self.report.assert_called_once_with("author/model", "http_error", "Example", 503)

    def test_bad_status_line_returns_502(self):
        self.upstream.getresponse.side_effect = BadStatusLine("bad status")
        self.post()
        self.handler.send_response.assert_called_once_with(502)
        self.report.assert_called_once_with("author/model", "other", None, None)
        self.upstream.close.assert_called_once()

    def test_stream_outcome_requires_done(self):
        chunk = b'data: {"provider":"Example"}\n\n'
        done = b"data: [DONE]\n\n"
        for ending, error, outcome in (
                (done, None, "ok"), (b"", None, "other"),
                (b"", IncompleteRead(b"partial"), "other")):
            with self.subTest(ending=ending, error=error):
                def stream():
                    yield chunk
                    if error is not None:
                        raise error
                    if ending:
                        yield ending

                response = Mock(status=200, getheader=Mock(return_value="text/event-stream"))
                self.upstream.getresponse.return_value = response
                response.__iter__ = Mock(return_value=stream())
                self.handler.send_response.reset_mock()
                self.handler.wfile = io.BytesIO()
                self.report.reset_mock()
                self.post(stream=True)
                self.handler.send_response.assert_called_once_with(200)
                self.assertEqual(self.handler.wfile.getvalue(), chunk + ending)
                self.report.assert_called_once_with("author/model", outcome, "Example", 200)


class HarnessSecretsTests(unittest.TestCase):
    def test_explicit_directory_reaches_relay_without_exposing_it_to_child(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            secrets = root / "custom-secrets"
            secrets.mkdir()
            (secrets / "openrouter-reviewer-key").write_text("fixture-upstream-key", encoding="utf-8")
            token_name = "AI_OPENROUTER_OBSERVATIONS_TOKEN"
            (secrets / "ai-openrouter-observations-token").write_text("fixture-token", encoding="utf-8")

            @contextmanager
            def transport(spec, env):
                self.assertEqual(routing.secret_dir(), secrets)
                self.assertEqual(routing.runtime_secret(token_name), "fixture-token")
                self.assertNotIn("AI_REVIEW_SIMPLE_SECRETS_DIR", env)
                self.assertNotIn(token_name, env)
                yield env

            argv = ["deepseek-harness-chat", "--route", "deepseek-openrouter", "--secrets-dir",
                    str(secrets), "--dsh-home", str(root / "dsh"), "--home", str(root / "home")]
            child = Mock(returncode=0, **{"communicate.return_value": (
                '{"type":"final","reason":{"kind":"completed"},"text":"answer"}', "",
            )})
            with patch.dict(os.environ, {"AI_REVIEW_SIMPLE_SECRETS_DIR": str(root / "ignored")}), \
                    patch.object(sys, "argv", argv), patch.object(sys, "stdin", io.StringIO("prompt")), \
                    patch.multiple(harness.RR, openrouter_transport=transport,
                                   resolve_deepseek_harness=Mock(return_value="dsh")), \
                    patch.object(harness.subprocess, "Popen", return_value=child), \
                    redirect_stdout(io.StringIO()):
                for name in (token_name, "AI_REVIEW_BILLING_ID"):
                    os.environ.pop(name, None)
                self.assertEqual(harness.main(), 0)


if __name__ == "__main__":
    unittest.main()

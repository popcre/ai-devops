import io
import json
import os
from contextlib import nullcontext
from http.client import BadStatusLine, IncompleteRead
from pathlib import Path
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from unittest.mock import Mock, patch
from urllib.parse import urlsplit
from urllib.request import Request, urlopen

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import openrouter_provider_registry as routing
import deepseek_harness_chat as harness

VECTORS = Path(__file__).resolve().parent / "fixtures/ai-provider-registry-test-vectors.v2.json"
SNAPSHOT = datetime(2026, 12, 4, 18, tzinfo=timezone.utc)


def rule(slug, status, tips, scope="*"):
    return {"provider_slug": slug, "status": status, "task_scope": scope, "request_tips": tips,
            "price_checked_at": SNAPSHOT.isoformat()}


class VectorTests(unittest.TestCase):
    def test_shared_db_7499_vectors(self):
        vectors = json.loads(VECTORS.read_text(encoding="utf-8"))
        self.assertEqual(vectors["version"], 2)
        now = routing.as_time(vectors["now"])
        for case in vectors["cases"]:
            with self.subTest(case["name"]):
                provider, tips = routing.resolve(case["model"], case["task_scopes"], case["endpoint_tags"],
                                                 case["rules"], case["caller_provider"], now)
                expect = case["expect"]
                self.assertEqual(provider.get("ignore", []), expect["ignore"])
                self.assertEqual(provider.get("order", []), expect["order"])
                self.assertEqual(provider.get("allow_fallbacks"), expect["allow_fallbacks"])
                self.assertEqual(provider.get("sort"), expect["sort"])
                self.assertNotIn("only", provider)
                self.assertEqual(tips, expect["tips"])

    def test_snapshot_age_boundary_and_bad_values(self):
        rows = [{"provider_slug": "a/x", "status": "validated", "task_scope": "*",
                 "price_prompt": "nan", "price_completion": None, "price_checked_at": "2026-12-04 18:00:00+00"},
                {"provider_slug": "b/y", "status": "unknown", "task_scope": "*", "price_checked_at": "junk"}]
        fresh, _ = routing.resolve("m/x", ["text"], [], rows, None, SNAPSHOT + timedelta(hours=8))
        self.assertEqual(fresh, {"order": ["a/x"], "allow_fallbacks": True})
        stale, _ = routing.resolve("m/x", ["text"], [], rows, None, SNAPSHOT + timedelta(hours=8, seconds=1))
        self.assertEqual(stale, {"sort": "price"})


class RegistryTests(unittest.TestCase):
    def test_policy_keeps_fallback_and_affinity(self):
        policy = routing.ProviderRegistry(
            rules=lambda model: [
                rule("family/*", "block", {"max_tokens_cap": 1}),
                rule("family/fast", "validated", {}),
                rule("good", "prefer", {"max_tokens_cap": 64, "no_strict_schema": True}),
            ], endpoints=lambda model: ["family/fast", "family/slow", "good"],
            now=lambda: SNAPSHOT + timedelta(hours=1),
        )
        body = {
            "model": "author/model:nitro", "session_id": "session-id",
            "provider": {"ignore": ["existing"], "order": ["family/fast", "other"]},
            "max_completion_tokens": 100,
            "response_format": {"json_schema": {"strict": True}},
        }
        policy.apply(body)
        self.assertEqual(body["provider"], {
            "ignore": ["existing", "family/fast", "family/slow"], "order": ["family/fast", "other", "good"],
            "allow_fallbacks": True,
        })
        self.assertEqual(body["max_completion_tokens"], 64)
        self.assertFalse(body["response_format"]["json_schema"]["strict"])
        self.assertEqual(body["session_id"], "session-id")

    def test_only_respects_blocks_and_caller_ignore(self):
        rows = [rule("family/*", "block", {})]
        caller = {"only": ["family/fast", "other", "good"], "ignore": ["other"]}
        provider, _ = routing.resolve("m/x", ["text"], ["family/fast"], rows, caller, SNAPSHOT)
        self.assertEqual(provider["only"], ["good"])
        caller["only"] = ["family/fast"]
        with self.assertRaisesRegex(ValueError, "Every pinned provider"):
            routing.resolve("m/x", ["text"], ["family/fast"], rows, caller, SNAPSHOT)

    def test_empty_policy_can_be_reused_but_missing_policy_stops_request(self):
        calls = Mock(side_effect=[[], OSError("offline")])
        clock = Mock(return_value=0)
        registry = routing.ProviderRegistry(rules=calls, clock=clock)
        body = {"model": "author/model"}
        registry.apply(body)
        clock.return_value = 3601
        registry.apply(body)
        self.assertEqual(body, {"model": "author/model", "provider": {"sort": "price"}})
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
        registry = routing.ProviderRegistry(rules=lambda model: [rule("bad", "block", {})])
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
        self.assertEqual(json.loads(upstream.request.call_args.kwargs["body"])["provider"],
                         {"ignore": ["bad"], "sort": "price"})

    def test_provider_validation(self):
        registry = routing.ProviderRegistry(
            rules=lambda model: [rule("bad", "block", {}), rule("good", "validated", {})],
            now=lambda: SNAPSHOT,
        )
        nullable = {"ignore": None, "order": None, "only": None}
        for provider in ("good", {"ignore": [{}]}, {"order": "good"}, {"only": 1}, nullable):
            with self.subTest(provider=provider), patch.object(routing, "REGISTRY", registry):
                body = {"model": "author/model", "provider": provider}
                data = json.dumps(body).encode()
                handler = Mock(path="/api/v1/chat/completions", rfile=io.BytesIO(data))
                handler.server.token = "test-token"
                handler.headers = {"Content-Length": str(len(data)), "Authorization": "Bearer test-token"}
                routing.OpenRouterRequest.do_POST(handler)
                if provider is nullable:
                    handler.error_response.assert_not_called()
                    body["provider"] = {"ignore": ["bad"], "order": ["good"], "allow_fallbacks": True}
                    handler.relay.assert_called_once_with(body)
                else:
                    handler.error_response.assert_called_once_with(400, "Invalid OpenRouter request")
                    handler.relay.assert_not_called()

    def test_harness_uses_explicit_secrets_directory(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            (directory / "ai-openrouter-observations-token").write_text("fixture", encoding="utf-8")
            argv = ["deepseek-harness-chat", "--route", "deepseek-openrouter",
                    "--secrets-dir", tmp, "--dsh-home", str(directory / "dsh"),
                    "--home", str(directory / "home")]

            def transport(spec, env):
                self.assertEqual(routing.runtime_secret("AI_OPENROUTER_OBSERVATIONS_TOKEN"), "fixture")
                self.assertNotIn("AI_REVIEW_SIMPLE_SECRETS_DIR", env)
                return nullcontext(env)

            proc = Mock(returncode=0)
            proc.communicate.return_value = ('{"type":"final","reason":{"kind":"completed"},"text":"ok"}', "")
            with patch.dict(os.environ, AI_OPENROUTER_OBSERVATIONS_TOKEN="", AI_REVIEW_USAGE="0"), \
                    patch.object(sys, "argv", argv), patch.object(sys, "stdin", io.StringIO("prompt")), \
                    patch.object(sys, "stdout", io.StringIO()), patch.object(sys, "stderr", io.StringIO()), \
                    patch.multiple(harness.RR, read_key=Mock(return_value="fixture"),
                                   resolve_deepseek_harness=Mock(return_value="fixture"),
                                   billing_session_id=Mock(return_value="fixture"),
                                   openrouter_transport=Mock(side_effect=transport)), \
                    patch.object(harness.subprocess, "Popen", return_value=proc):
                self.assertEqual(harness.main(), 0)

    def test_non_stream_relay_preserves_status_and_body(self):
        for status, outcome in ((200, "ok"), (408, "timeout"), (503, "http_error")):
            with self.subTest(status=status):
                data = b'{"provider":"Good"}'
                upstream = Mock()
                response = upstream.getresponse.return_value
                response.status = status
                response.getheader.return_value = "application/json"
                response.read.return_value = data
                handler = Mock(headers={}, path="/api/v1/chat/completions")
                with patch.multiple(routing, HTTPSConnection=Mock(return_value=upstream), report=Mock()):
                    routing.OpenRouterRequest.relay(handler, {"model": "author/model"})
                    routing.report.assert_called_once_with("author/model", outcome, "Good", status)
                handler.send_response.assert_called_once_with(status)
                handler.wfile.write.assert_called_once_with(data)

    def test_relay_reports_unfinished_responses(self):
        for failure in (BadStatusLine("invalid"), IncompleteRead(b""), None):
            with self.subTest(failure=failure):
                upstream = Mock()
                response = upstream.getresponse.return_value
                response.status = 200
                response.getheader.return_value = "text/event-stream"

                def stream():
                    yield b'data: {"provider":"Good"}\n'
                    if failure is not None:
                        raise failure

                response.__iter__ = Mock(side_effect=stream)
                before_headers = isinstance(failure, BadStatusLine)
                if before_headers:
                    upstream.getresponse.side_effect = failure
                handler = Mock(headers={}, path="/api/v1/chat/completions")
                with patch.multiple(routing, HTTPSConnection=Mock(return_value=upstream), report=Mock()):
                    routing.OpenRouterRequest.relay(handler, {"model": "author/model"})
                    if before_headers:
                        routing.report.assert_called_once_with("author/model", "other", None, None)
                        handler.error_response.assert_called_once_with(502, "OpenRouter transport failed")
                    else:
                        routing.report.assert_called_once_with("author/model", "other", "Good", 200)
                        handler.error_response.assert_not_called()
                upstream.close.assert_called_once()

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

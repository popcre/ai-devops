"""Apply the shared-db provider policy at the OpenRouter HTTP boundary."""

from contextlib import contextmanager
import hmac
from http.client import HTTPException, HTTPSConnection
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import math
import os
from pathlib import Path
import re
import secrets
import ssl
import sys
import tempfile
import threading
import time
from datetime import datetime, timedelta, timezone
from urllib.parse import quote, unquote, urlsplit

HOST = "openrouter.ai"
BASE_URL = f"https://{HOST}/api/v1"
REPORTER_HOST = "mon.designflow.app"
REPORTER_PATH = "/api/internal/openrouter-observations"
SLUG = re.compile(r"[a-z0-9._-]+(?:/[a-z0-9._-]+)*")
RULE_SLUG = re.compile(r"[a-z0-9][a-z0-9._-]*(?:/[a-z0-9][a-z0-9._-]*)*(?:/\*)?")
TASK_SCOPES = ("text",)
VALIDATED = ("validated", "prefer")  # prefer is the legacy name (shared-db#7499)
PRICE_SNAPSHOT_MAX_AGE = timedelta(hours=8)
RULES_CACHE_SECONDS = 300


def model_key(model):
    return model.split(":", 1)[0].lower()


def secret_dir():
    return Path(os.environ.get("AI_REVIEW_SIMPLE_SECRETS_DIR", Path.home() / ".config/ai-devops/secrets"))


def runtime_secret(env_name):
    value = os.environ.get(env_name)
    if value:
        return value
    filename = env_name.lower().replace("_", "-")
    return (secret_dir() / filename).read_text(encoding="utf-8").strip()


def db_connection():
    # Other reviewer routes have no dependency on the registry client.
    import pg8000.dbapi

    url = runtime_secret("AI_OPENROUTER_REGISTRY_DATABASE_URL")
    ca = os.environ.get("AI_OPENROUTER_REGISTRY_CA_FILE",
                        secret_dir() / "ai-openrouter-registry-ca.crt")
    if not Path(ca).is_file():
        # Supabase's public root CA, pinned in the repo (bin/setup-openrouter-registry.sh).
        ca = Path(__file__).resolve().parent.parent / "config" / "openrouter-registry" / "supabase-root-2021-ca.crt"
    address = urlsplit(url)
    if address.scheme != "postgresql" or address.query or address.fragment:
        raise ValueError("Registry must use a Postgres URL without options")
    return pg8000.dbapi.connect(
        user=unquote(address.username or ""), password=unquote(address.password or ""),
        host=address.hostname, port=address.port or 5432,
        database=unquote(address.path.lstrip("/")),
        ssl_context=ssl.create_default_context(cafile=ca), timeout=5,
    )


def load_rules(model):
    # to_jsonb tolerates the price columns being absent before shared-db#7499 lands.
    connection = db_connection()
    try:
        cursor = connection.cursor()
        cursor.execute(
            """SELECT r.provider_slug, r.status, r.task_scope, r.request_tips,
                      to_jsonb(r) ->> 'price_prompt', to_jsonb(r) ->> 'price_completion',
                      to_jsonb(r) ->> 'price_checked_at'
               FROM core.ai_provider_registry r
               WHERE r.model_id = %s
               ORDER BY r.task_scope, r.provider_slug""",
            (model,),
        )
        keys = ("provider_slug", "status", "task_scope", "request_tips",
                "price_prompt", "price_completion", "price_checked_at")
        return [dict(zip(keys, row)) for row in cursor.fetchall()]
    finally:
        connection.close()


def load_endpoints(model):
    connection = HTTPSConnection(HOST, timeout=5)
    try:
        path = "/".join(quote(part, safe="") for part in model.split("/"))
        connection.request("GET", f"/api/v1/models/{path}/endpoints")
        response = connection.getresponse()
        if response.status != 200:
            raise OSError("OpenRouter endpoint catalog unavailable")
        endpoints = json.load(response)["data"]["endpoints"]
        return [item["tag"].lower() for item in endpoints
                if isinstance(item.get("tag"), str) and SLUG.fullmatch(item["tag"].lower())]
    finally:
        connection.close()


def as_price(value):
    try:
        price = float(value)
    except (TypeError, ValueError):
        return None
    return price if math.isfinite(price) and price >= 0 else None


def as_time(value):
    if isinstance(value, str):
        try:
            value = datetime.fromisoformat(value.strip().replace("Z", "+00:00"))
        except ValueError:
            return None
    if not isinstance(value, datetime):
        return None
    return value if value.tzinfo else value.replace(tzinfo=timezone.utc)


def resolve(model, task_scopes, endpoint_tags, rules, caller_provider, now):
    """Apply the shared-db#7499 consumer rule; return (provider, tips).

    Blocks always go to ignore. A validated (legacy: prefer) list is used only
    when the model's price snapshot is at most 8 hours old, ordered cheapest
    first; otherwise OpenRouter sorts every unblocked provider by price.
    """
    model = model_key(model)
    model_rows = [row for row in rules if model_key(str(row.get("model_id") or model)) == model]
    rows = [row for row in model_rows
            if isinstance(row.get("provider_slug"), str) and RULE_SLUG.fullmatch(row["provider_slug"])]
    # The snapshot time is per model: any row, any scope, any status.
    checked = [as_time(row.get("price_checked_at")) for row in model_rows]
    checked = [moment for moment in checked if moment]
    fresh = bool(checked) and now - max(checked) <= PRICE_SNAPSHOT_MAX_AGE
    prices = {}
    for row in rows:
        prompt, completion = as_price(row.get("price_prompt")), as_price(row.get("price_completion"))
        if prompt is not None and completion is not None:
            slug = row["provider_slug"]
            prices[slug] = min(prices.get(slug, math.inf), prompt + completion)
    matches = {}
    for row in rows:
        if row.get("task_scope") not in ("*", *task_scopes) or row.get("status") not in ("allow", "block", *VALIDATED):
            continue
        slug = row["provider_slug"]
        tags = [tag for tag in endpoint_tags if tag.startswith(slug[:-1])] if slug.endswith("/*") else [slug]
        for tag in tags:
            matches.setdefault(tag, []).append((row["status"], row.get("request_tips") or {}))
    provider = dict(caller_provider or {})
    blocked = [tag for tag, found in matches.items() if any(status == "block" for status, _ in found)]
    ignored = list(dict.fromkeys([*(provider.get("ignore") or []), *blocked]))
    validated = []
    tips = {}
    for tag, found in matches.items():
        if tag in blocked:
            continue
        if any(status in VALIDATED for status, _ in found):
            validated.append(tag)
        for _, tip in found:
            cap = tip.get("max_tokens_cap") if isinstance(tip, dict) else None
            if type(cap) is int and cap > 0:
                tips["max_tokens_cap"] = min(cap, tips.get("max_tokens_cap", cap))
            for flag in ("no_strict_schema", "image_as_base64"):  # reviewer calls send no images
                if isinstance(tip, dict) and tip.get(flag) is True:
                    tips[flag] = True
    if ignored:
        provider["ignore"] = ignored
    if provider.get("only"):
        provider["only"] = [tag for tag in provider["only"] if tag not in ignored]
        if not provider["only"]:
            raise ValueError("Every pinned provider is ignored")
    hard_pin = provider.get("allow_fallbacks") is False and (provider.get("order") or provider.get("only"))
    if hard_pin:
        pass
    elif fresh and validated:
        validated.sort(key=lambda tag: (tag not in prices, prices.get(tag, 0), tag))
        provider["order"] = list(dict.fromkeys([*(provider.get("order") or []), *validated]))
        provider.setdefault("allow_fallbacks", True)
    elif "sort" not in provider and not provider.get("order"):
        provider["sort"] = "price"
    return provider, tips


class ProviderRegistry:
    def __init__(self, rules=load_rules, endpoints=load_endpoints, clock=time.monotonic,
                 now=lambda: datetime.now(timezone.utc)):
        self.rules = rules
        self.endpoints = endpoints
        self.clock = clock
        self.now = now
        self.cache = {}
        self.lock = threading.Lock()

    def cached(self, key, load, lifetime):
        with self.lock:
            prior = self.cache.get(key)
            if prior and self.clock() < prior[0]:
                return prior[1]
            try:
                value = load(key[1])
            except Exception:
                if prior is None:
                    raise RuntimeError("OpenRouter provider rules temporarily unavailable") from None
                print("OpenRouter provider registry refresh failed; using last good policy", file=sys.stderr)
                self.cache[key] = (self.clock() + 30, prior[1])
                return prior[1]
            self.cache[key] = (self.clock() + lifetime, value)
            return value

    def apply(self, body):
        model = model_key(body["model"])
        # Short rule cache: prices and the snapshot time change with every prober run.
        rules = self.cached(("rules", model), self.rules, RULES_CACHE_SECONDS)
        endpoint_tags = (self.cached(("endpoints", model), self.endpoints, 3600)
                         if any(str(row.get("provider_slug", "")).endswith("/*") for row in rules) else [])
        provider, tips = resolve(model, TASK_SCOPES, endpoint_tags, rules, body.get("provider"), self.now())
        if provider:
            body["provider"] = provider
        caps = [tips["max_tokens_cap"]] if "max_tokens_cap" in tips else []
        relax_schema = tips.get("no_strict_schema") is True
        if caps:
            token_fields = ("max_tokens", "max_completion_tokens")
            for field in (field for field in token_fields if body.get(field) is not None):
                body[field] = min(body[field], *caps)
            if all(body.get(field) is None for field in token_fields):
                body["max_tokens"] = min(caps)
        if relax_schema:
            schema = (body.get("response_format") or {}).get("json_schema")
            if schema:
                schema["strict"] = False
            for tool in body.get("tools") or []:
                function = tool.get("function") or {}
                if function.get("strict"):
                    function["strict"] = False


REGISTRY = ProviderRegistry()


def report(model, outcome, provider=None, status=None):
    slug = re.sub(r"\s+", "-", (provider or "").strip().lower())
    try:
        token = runtime_secret("AI_OPENROUTER_OBSERVATIONS_TOKEN")
        connection = HTTPSConnection(REPORTER_HOST, timeout=5)
        try:
            body = json.dumps({
                "model": model_key(model),
                "provider": slug if SLUG.fullmatch(slug) else "unknown",
                "outcome": outcome,
                "status": status,
            })
            connection.request("POST", REPORTER_PATH, body=body, headers={
                "Authorization": f"Bearer {token}", "Content-Type": "application/json",
            })
            if connection.getresponse().status != 204:
                raise OSError("Observation receiver rejected the request")
        finally:
            connection.close()
    except Exception:
        print("OpenRouter provider observation could not be recorded", file=sys.stderr)


class OpenRouterRequest(BaseHTTPRequestHandler):
    # One authenticated loopback listener per tool process, forwarding to a fixed host.
    def log_message(self, *_):
        pass

    def error_response(self, status, message):
        body = json.dumps({"error": {"message": message}}).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        if self.path != "/api/v1/chat/completions" or not hmac.compare_digest(
                self.headers.get("Authorization", "").encode(), f"Bearer {self.server.token}".encode()):
            self.error_response(404, "Unknown route")
            return
        try:
            self.connection.settimeout(10)
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= 32 * 1024 * 1024:
                raise ValueError("Invalid body length")
            body = json.loads(self.rfile.read(length))
            if not isinstance(body.get("model"), str):
                raise ValueError("Expected one OpenRouter model")
            if body.get("models"):
                raise ValueError("Model fallbacks must declare their own provider policy")
            provider = body.get("provider")
            if provider is not None:
                if not isinstance(provider, dict):
                    raise ValueError("Expected a provider object")
                for field in ("ignore", "order", "only"):
                    tags = provider.get(field)
                    if tags is None:
                        provider.pop(field, None)
                    elif not isinstance(tags, list) or any(not isinstance(tag, str) for tag in tags):
                        raise ValueError(f"Expected provider {field} to be a list of strings")
        except (AttributeError, OSError, ValueError):
            self.error_response(400, "Invalid OpenRouter request")
            return
        try:
            REGISTRY.apply(body)
        except ValueError:
            self.error_response(400, "Invalid OpenRouter provider selection")
            return
        except RuntimeError:
            self.error_response(503, "OpenRouter provider rules temporarily unavailable")
            return
        self.relay(body)

    def relay(self, body):
        upstream = HTTPSConnection(HOST, timeout=120)
        sent = False
        reported = False
        outcome = "other"
        provider = None
        status = None
        try:
            headers = {"Authorization": f"Bearer {self.server.upstream_key}",
                       "Content-Type": "application/json", "X-OpenRouter-Metadata": "enabled"}
            for name in ("X-Session-Id", "X-Title", "HTTP-Referer"):
                if self.headers.get(name):
                    headers[name] = self.headers[name]
            upstream.request("POST", self.path, body=json.dumps(body), headers=headers)
            response = upstream.getresponse()
            status = response.status
            outcome = "ok" if status < 300 else "timeout" if status == 408 else "http_error"
            content_type = response.getheader("Content-Type", "application/json")
            if not content_type.startswith("text/event-stream"):
                data = response.read()
                try:
                    provider, failed = response_metadata(data)
                    if failed and outcome == "ok":
                        outcome = "other"
                except (AttributeError, ValueError):
                    outcome = "other" if outcome == "ok" else outcome
                report(body["model"], outcome, provider, status)
                reported = True
                self.send_response(status)
                self.send_header("Content-Type", content_type)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                sent = True
                self.wfile.write(data)
                return
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.end_headers()
            sent = True
            for line in response:
                if line.strip() == b"data: [DONE]":
                    report(body["model"], outcome, provider, status)
                    reported = True
                elif line.startswith(b"data: "):
                    try:
                        name, failed = response_metadata(line[6:])
                        provider = name or provider
                        if failed and outcome == "ok":
                            outcome = "other"
                    except (AttributeError, ValueError):
                        pass
                self.wfile.write(line)
            if not reported and outcome == "ok":
                outcome = "other"
        except (OSError, HTTPException) as error:
            outcome = "timeout" if isinstance(error, TimeoutError) else "other"
            if not sent:
                self.error_response(502, "OpenRouter transport failed")
        finally:
            upstream.close()
            if not reported:
                report(body["model"], outcome, provider, status)


def response_metadata(data):
    parsed = json.loads(data)
    error = parsed.get("error") or {}
    metadata = parsed.get("openrouter_metadata") or {}
    endpoints = (metadata.get("endpoints") or {}).get("available") or []
    attempts = metadata.get("attempts") or []
    selected = next((item for item in endpoints if item.get("selected")), None)
    served = selected or next((item for item in attempts
                               if isinstance(item.get("status"), int) and 200 <= item["status"] < 300),
                              attempts[-1] if attempts else {})
    provider = (served.get("tag") or served.get("slug") or served.get("provider")
                or (error.get("metadata") or {}).get("provider_name") or parsed.get("provider"))
    return provider if isinstance(provider, str) else None, bool(error)


def write_config(path, payload):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as temporary:
        temporary.write(payload)
    try:
        os.replace(temporary.name, path)
    finally:
        Path(temporary.name).unlink(missing_ok=True)


@contextmanager
def transport(spec, env):
    if spec.get("base_url") != BASE_URL:
        yield env
        return
    if "DSH_HOME" in env:
        config = Path(env["DSH_HOME"]) / "profiles/headless/cordis.patch.yml"
    else:
        config = Path(env["XDG_CONFIG_HOME"]) / "opencode/opencode.json"
    # A force-killed prior turn may have left a now-dead loopback URL.
    original = re.sub(rb"http://127\.0\.0\.1:[0-9]+/api/v1", BASE_URL.encode(), config.read_bytes())
    if BASE_URL.encode() not in original:
        raise RuntimeError("OpenRouter tool configuration has no managed base URL")
    with ThreadingHTTPServer(("127.0.0.1", 0), OpenRouterRequest) as server:
        server.upstream_key = env[spec["key_env"]]
        server.token = secrets.token_urlsafe(32)
        host, port = server.server_address
        write_config(config, original.replace(BASE_URL.encode(), f"http://{host}:{port}/api/v1".encode()))
        worker = threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.05}, daemon=True)
        worker.start()
        try:
            yield dict(env, **{spec["key_env"]: server.token})
        finally:
            server.shutdown()
            worker.join()
            write_config(config, original)

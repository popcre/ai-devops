#!/usr/bin/env python3
"""Shared candidate reviewer routes (#2549/#2550, plan_deepseek-harness-openrouter.md).

Route data lives in config/reviewer-routes.json. This module loads and
validates it, builds the OpenCode / DeepSeek Harness runtime configuration for
one route, and owns the safe outcome mapping both entry points share (GitHub
review via bin/ai-review-simple, second opinions via bin/ai-second-opinion and
bin/ai-deepseek-agent). GitHub uses the qualified plan by default. New Muse
and ordinary DeepSeek second opinions select the qualified routes here.

Engines:
  opencode        - the pinned OpenCode runtime with a fresh private profile
  deepseek-harness - the pinned DeepSeek Harness headless profile (dsh)
  muse-code       - Meta's pinned Muse Code CLI (`muse exec`), hash-checked
"""
import hashlib
import json
import os
import platform
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROUTES_FILE = os.environ.get("AI_REVIEWER_ROUTES_FILE") or os.path.join(
    ROOT, "config", "reviewer-routes.json")
DSH_VERSION_FILE = os.path.join(ROOT, "config", "deepseek-harness", "version")

ENGINES = ("opencode", "deepseek-harness", "muse-code")
from openrouter_provider_registry import transport as openrouter_transport

OPENROUTER_URL = "https://openrouter.ai/api/v1"
# Logical reviewer ids stay separate from route ids (plan section 9 step 1).
EXPECTED_ROUTES = ("deepseek-openrouter", "muse-meta", "muse-openrouter")
NAME_RE = re.compile(r"^[a-z][a-z0-9-]*$")

_cache = {}


class RouteError(Exception):
    """An unknown or malformed route selection. Never retried, never defaulted."""


def second_opinion_default(reviewer, config_dir=None):
    """Select a route for a new read-only conversation, with a local rollback."""
    defaults = {"muse": "auto", "deepseek": "deepseek-openrouter"}
    if reviewer not in defaults:
        return None
    if reviewer == "deepseek":  # direct account retired 2026-12-08; no legacy rollback
        return defaults[reviewer]
    config_dir = config_dir or os.path.expanduser("~/.config/ai-devops")
    name = "DeepSeek" if reviewer == "deepseek" else "Muse"
    path = os.path.join(config_dir, f"{reviewer}-second-opinion-default")
    try:
        with open(path, "rb") as config:
            value = config.read(9)
    except FileNotFoundError:
        return defaults[reviewer]
    except OSError:
        raise RouteError(f"cannot read the {name} default: {path}") from None
    if value not in (b"legacy", b"legacy\n", b"legacy\r\n"):
        raise RouteError(f"invalid {name} default: {path}; expected legacy")
    return None


def _load():
    if "data" not in _cache:
        try:
            with open(ROUTES_FILE, encoding="utf-8") as fh:
                data = json.load(fh)
        except (OSError, ValueError) as exc:
            raise RouteError(f"route registry unreadable: {exc}") from None
        if data.get("version") != 1 or not isinstance(data.get("routes"), dict):
            raise RouteError("route registry schema mismatch")
        for rid, spec in data["routes"].items():
            if not NAME_RE.match(rid or ""):
                raise RouteError(f"malformed route id: {rid!r}")
            if spec.get("engine") not in ENGINES:
                raise RouteError(f"route {rid}: unknown engine {spec.get('engine')!r}")
            for field in ("reviewer", "model", "key_file", "key_env", "override", "timeout"):
                if not spec.get(field):
                    raise RouteError(f"route {rid}: missing {field}")
            if not re.match(r"^[A-Z][A-Z0-9_]*$", spec["key_env"]):
                raise RouteError(f"route {rid}: bad key_env {spec['key_env']!r}")
            if not re.match(r"^[A-Z][A-Z0-9_]*$", spec["override"]):
                raise RouteError(f"route {rid}: bad override {spec['override']!r}")
            if "/" not in spec["model"]:
                raise RouteError(f"route {rid}: model must be <provider>/<model>")
            if spec.get("base_url") and not spec["base_url"].startswith("https://"):
                raise RouteError(f"route {rid}: base_url must be https")
        _cache["data"] = data
    return _cache["data"]


def routes():
    """The validated route table (id -> spec copy)."""
    return {rid: dict(spec) for rid, spec in _load()["routes"].items()}


def route(route_id):
    """One validated route spec, or RouteError for anything unknown."""
    try:
        spec = _load()["routes"][route_id]
    except (KeyError, TypeError):
        raise RouteError(f"unknown reviewer route: {route_id!r}") from None
    if not NAME_RE.match(route_id or ""):
        raise RouteError(f"unknown reviewer route: {route_id!r}")
    return dict(spec)


def mothballed_reason(reviewer_or_route, route_id=None):
    """Return the configured mothball reason for a reviewer or route, if any."""
    data = _load()
    routes = data.get("routes", {})
    mothballed = data.get("mothballed", {})
    candidates = [reviewer_or_route]
    spec = routes.get(reviewer_or_route) if isinstance(reviewer_or_route, str) else None
    if isinstance(spec, dict):
        candidates.append(spec.get("reviewer"))
    if route_id:
        candidates.append(route_id)
        spec = routes.get(route_id) if isinstance(route_id, str) else None
        if isinstance(spec, dict):
            candidates.append(spec.get("reviewer"))
    for candidate in candidates:
        reason = mothballed.get(candidate) if isinstance(candidate, str) else None
        if isinstance(reason, str) and reason.strip():
            return reason.strip()
    return None


def routes_for_reviewer(reviewer):
    """Ordered candidate routes for a logical reviewer ([] when it has none)."""
    return [rid for rid, spec in _load()["routes"].items() if spec["reviewer"] == reviewer]


def candidate_plan(rotation_order):
    """Expand a reviewer rotation into the candidate attempt list.

    Each reviewer's slot uses its candidate routes when it has any (muse:
    meta first then OpenRouter; deepseek: the OpenRouter route) and stays the
    legacy reviewer otherwise; an optional automatic_fallback.final route (none since 2026-12-07) runs only after the
    whole primary rotation is exhausted."""
    plan = []
    for reviewer in rotation_order:
        candidate = routes_for_reviewer(reviewer)
        plan.extend(candidate or [reviewer])
    fallback = _load().get("automatic_fallback", {}).get("final")
    if fallback and fallback in _load()["routes"]:
        plan.append(fallback)
    return plan


def opencode_provider_block(spec, cache=None, affinity_id=None):
    """The OpenCode provider block for an opencode-engine route (plan section 5
    shapes, custom OpenAI-compatible connection for OpenRouter).

    cache carries {"prompt_cache_key": str, "session_id": str} (enabled by
    default for Muse routes unless AI_REVIEW_CACHE=0; opt-in via
    AI_REVIEW_CACHE=1 for non-Muse OpenRouter affinity). Both adapters forward
    model options into the request body. The direct Responses adapter uses its
    camel-case option name. OpenCode owns its session header, so send
    OpenRouter's affinity identifier in the body.
    Nothing is added when cache is None: defaults are unchanged."""
    provider_id = spec["model"].split("/", 1)[0]
    model_id = spec["model"].split("/", 1)[1]
    key = (cache or {}).get("prompt_cache_key")
    session = affinity_id or (cache or {}).get("session_id")
    if provider_id == "meta-model-api":  # the direct Muse connection (existing spec)
        model = {"name": "Muse Spark 1.3 Contributor",
                 "limit": {"context": 1048576, "output": 65536}}
        if key:
            model["options"] = {"promptCacheKey": key}
        return {"meta-model-api": {
            "npm": "@ai-sdk/openai", "name": "Meta Model API",
            "options": {"baseURL": "https://api.meta.ai/v1",
                        "apiKey": "{env:%s}" % spec["key_env"]},
            "models": {"muse-spark-1.3-contributor": model}}}
    model = {"name": model_id, "tool_call": True,
             "limit": {"context": 1048576, "output": 65536}}
    options = {name: value for name, value in
               (("prompt_cache_key", key), ("session_id", session)) if value}
    if options:
        model["options"] = options
    return {provider_id: {
        "npm": "@ai-sdk/openai-compatible", "name": provider_id,
        "options": {"baseURL": spec["base_url"] or OPENROUTER_URL,
                    "apiKey": "{env:%s}" % spec["key_env"]},
        "models": {model_id: model}}}


CACHE_VERSION = "aidv1"
MUSE_ROUTES = ("muse-meta", "muse-openrouter")


def cache_enabled(route_id=None):
    """Muse routes enable explicit caching by default unless AI_REVIEW_CACHE=0
    (owner ruling 2026-11-23). Non-Muse routes (DeepSeek) stay opt-in via
    AI_REVIEW_CACHE=1 (#2551)."""
    value = os.environ.get("AI_REVIEW_CACHE")
    if route_id in MUSE_ROUTES:
        return value != "0"
    return value == "1"


def cache_scope(repo=None):
    """The stable scope of a shared review-instructions cache key: the
    authorized repository (CI name, else a normalized local checkout). Only
    the digest leaves the machine."""
    scope = os.environ.get("GITHUB_REPOSITORY")
    if not scope:
        scope = os.path.normcase(os.path.realpath(repo)) if repo else "local"
    import hashlib
    return f"{CACHE_VERSION}-" + hashlib.sha256(
        (scope + "\0" + (os.environ.get("AI_REVIEW_CACHE_NAMESPACE") or "shared")
         ).encode("utf-8", "replace")).hexdigest()[:32]


def cache_session_id(namespace):
    """An opaque, per-review or per-conversation id: stable across restarts
    inside one namespace, derived from nothing private (namespace is a head
    SHA, session name or fixed label)."""
    import hashlib
    return CACHE_VERSION + "-s-" + hashlib.sha256(
        namespace.encode("utf-8", "replace")).hexdigest()[:32]


def cache_fields(route_id, repo, namespace):
    """The cache identifiers for a route run, or None when disabled or the
    route is not a Muse connection. Keys are scoped per repository and route;
    the session id is independent of the shared key."""
    if route_id not in MUSE_ROUTES or not cache_enabled(route_id):
        return None
    return {"prompt_cache_key": cache_scope(repo) + "-" + route_id,
            "session_id": cache_session_id(namespace)}


def cache_affinity_id(route_id, repo, namespace):
    """OpenRouter affinity applies to OpenRouter routes when caching is enabled
    for that route (default on for muse-openrouter, opt-in for others)."""
    if not route_id or not cache_enabled(route_id) or route(route_id).get("base_url") != OPENROUTER_URL:
        return None
    return cache_session_id("\0".join((cache_scope(repo), route_id, namespace)))


def route_spec(route_id):
    """An ai-review-simple PROVIDERS-shaped spec for one route, any engine."""
    spec = route(route_id)
    out = {"model": spec["model"], "engine": spec["engine"],
           "provider": opencode_provider_block(spec) if spec["engine"] == "opencode" else None,
           "key_file": spec["key_file"], "key_env": spec["key_env"],
           "override": spec["override"], "timeout": int(spec["timeout"])}
    out["route"] = route_id
    out["base_url"] = spec.get("base_url")
    return out


def opencode_spec(route_id):
    """An ai-review-simple PROVIDERS-shaped spec for a route's OpenCode run."""
    if route(route_id)["engine"] != "opencode":
        raise RouteError(f"route {route_id} does not use the OpenCode engine")
    return route_spec(route_id)


def billing_session_id():
    """Accept an explicit opaque ID for a scoped OpenRouter billing probe."""
    value = os.environ.get("AI_REVIEW_BILLING_ID")
    if value is None:
        return None
    if os.environ.get("AI_REVIEW_USAGE") != "1" or not re.fullmatch(r"bill-[0-9a-f]{32}", value):
        raise RouteError("billing probes require usage receipts and an opaque bill- ID")
    return value


def harness_patch_yaml(spec, affinity_id=None):
    """cordis.patch.yml for a deepseek-harness route's private profile
    (validated live 2026-11-16: llm-pi-ai registers the custom adapter;
    session-title-llm disabled so headless turns do not fire an extra
    title-generation LLM request)."""
    if spec.get("base_url") and not spec["base_url"].startswith("https://"):
        raise RouteError("route base_url must be https")
    headers = f"        headers:\n          x-session-id: {json.dumps(affinity_id)}\n" if affinity_id else ""
    return (
        "- id: session-title-llm\n"
        "  disabled: true\n"
        "- id: llm-pi-ai\n"
        "  config:\n"
        "    providers:\n"
        "      openrouter:\n"
        f"        apiKeyEnv: {spec['key_env']}\n"
        "        api: openai-completions\n"
        f"        baseURL: {spec['base_url']}\n"
        f"{headers}"
        "        models:\n"
        f"          - id: {json.dumps(spec['model'])}\n"
        "- id: agent-default-model\n"
        "  config:\n"
        "    provider: openrouter\n"
        f"    model: {json.dumps(spec['model'])}\n")


def read_key(spec, secrets_dir=None):
    """A route spec's credential: explicit override env, else its key file."""
    if os.environ.get(spec["override"]):
        return os.environ[spec["override"]]
    secrets = secrets_dir or os.environ.get(
        "AI_REVIEW_SIMPLE_SECRETS_DIR", os.path.expanduser("~/.config/ai-devops/secrets"))
    try:
        with open(os.path.join(secrets, spec["key_file"])) as fh:
            raw = fh.read().strip()
    except OSError:
        return None
    return raw.splitlines()[0] if raw else None


def resolve_deepseek_harness():
    """The pinned dsh binary: override, pinned install, then PATH."""
    override = os.environ.get("AI_REVIEW_SIMPLE_DSH")
    if override:
        return override
    try:
        with open(DSH_VERSION_FILE, encoding="utf-8") as fh:
            ver = fh.read().strip()
    except OSError:
        ver = None
    if ver:
        base = os.path.expanduser(f"~/.local/lib/ai-devops/deepseek-harness/{ver}/node_modules/.bin")
        for name in (("dsh.cmd", "dsh") if os.name == "nt" else ("dsh",)):
            pinned = os.path.join(base, name)
            if os.access(pinned, os.X_OK):
                return pinned
    return None


# --- Muse Code (Meta's own CLI; owner ruling 2026-12-08). -------------------
_muse_verified = {}


def resolve_muse_code():
    """The pinned Muse Code binary, or None.

    Override AI_REVIEW_SIMPLE_MUSE_CODE (tests); otherwise only the exact pinned
    file Meta's installer placed (config/muse-code version and SHA-256; Windows
    under %LOCALAPPDATA%\\Programs\\muse, Linux beside the launcher in
    ~/.local/bin). The auto-updating `muse` launcher is never run, and a file
    whose hash differs from the pin is refused."""
    override = os.environ.get("AI_REVIEW_SIMPLE_MUSE_CODE")
    if override:
        return override
    if os.name == "nt":
        pin, local = os.path.join(ROOT, "config", "muse-code"), os.environ.get("LOCALAPPDATA")
    else:
        pin, local = os.path.join(ROOT, "config", "muse-code", "linux-" + platform.machine()), None
    try:
        with open(os.path.join(pin, "version"), encoding="utf-8") as fh:
            ver = fh.read().strip()
        with open(os.path.join(pin, "sha256"), encoding="utf-8") as fh:
            want = fh.read().strip().lower()
    except OSError:
        return None
    if os.name == "nt":
        if not local:
            return None
        binary = os.path.join(local, "Programs", "muse", f"muse-bin-{ver}.exe")
    else:
        binary = os.path.expanduser(f"~/.local/bin/muse-bin-{ver}")
    if not os.path.isfile(binary) or os.path.islink(binary) or not os.access(binary, os.X_OK):
        return None
    st = os.stat(binary)
    ident = (binary, st.st_size, st.st_mtime_ns)
    if _muse_verified.get(ident) is None:
        digest = hashlib.sha256()
        with open(binary, "rb") as fh:
            for block in iter(lambda: fh.read(1 << 20), b""):
                digest.update(block)
        _muse_verified[ident] = digest.hexdigest() == want
    return binary if _muse_verified[ident] else None


MUSE_CODE_OPENROUTER_CATALOG = os.path.join(ROOT, "config", "muse-code", "openrouter-model-catalog.json")


def seed_muse_code_catalog(spec, data_home):
    """Give an OpenRouter Muse Code run a model catalog when its store has none.

    Muse Code fetches Meta's first-party catalog from the endpoint it talks to;
    OpenRouter has no such catalog, so a fresh store fails before any model
    call. A catalog an earlier Meta turn fetched is kept; otherwise the pinned
    one-row catalog for the OpenRouter model id is placed."""
    if not spec.get("base_url"):
        return
    with open(MUSE_CODE_OPENROUTER_CATALOG, encoding="utf-8") as fh:
        text = fh.read()
    data = json.loads(text)
    name = (data["provider_id"].encode().hex() + "__p" + data["profile_id"].encode().hex()
            + ".json")
    target = os.path.join(data_home, "muse", "model-catalog", name)
    if os.path.isfile(target):
        return
    os.makedirs(os.path.dirname(target), exist_ok=True)
    with open(target, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)


def muse_code_command(binary, spec, workspace, prompt_file, session_id, writable=False):
    """`muse exec` argv for one turn. The key goes on stdin (--api-key-stdin),
    the prompt in a file. Read-only turns get no file writes and no shell;
    implementation turns may write but still get no shell. OpenRouter is a
    settings-pinned bearer endpoint (Muse Code refuses a bare --base-url)."""
    cmd = [binary, "exec", "--json", "--api-key-stdin", "--model", spec["model"].split("/", 1)[1],
           "--session-id", session_id, "--workspace", workspace, "--prompt-file", prompt_file,
           "--disable-approval", "--disable-web-tools", "--disable-shell",
           "--no-foreign-personal-context", "--user-input-auto-resolve"]
    if not writable:
        cmd.append("--disable-write")
    if spec.get("base_url"):
        cmd += ["-c", "endpoint_transport=" + json.dumps(
            {"base_url": spec["base_url"], "auth": "bearer"}, separators=(",", ":"))]
    return cmd


def read_muse_code_events(stdout, model=None):
    """Split `muse exec --json` JSONL into (final text, session id, error text).

    Only a last run.terminal.completed event with text is an answer, and when
    model is given the run.model.configured event must name it."""
    final, sid, errors, configured, terminal = "", None, [], None, None
    for line in (stdout or "").splitlines():
        line = line.strip()
        if not line.startswith("{"):
            continue
        try:
            ev = json.loads(line)
        except ValueError:
            continue
        if not isinstance(ev, dict):
            continue
        stream = ev.get("stream") or {}
        if stream.get("kind") == "session" and stream.get("id"):
            sid = sid or stream["id"]
        kind = ev.get("payload_type") or ""
        payload = ev.get("payload") if isinstance(ev.get("payload"), dict) else {}
        if kind == "run.model.configured":
            configured = payload.get("model_id")
        elif kind.startswith("run.terminal."):
            terminal = (kind, payload)
        elif ev.get("type") == "error":
            errors.append(json.dumps(ev.get("error", ev))[:2000])
    if terminal is None:
        errors.append("no terminal event")
    elif terminal[0] != "run.terminal.completed" or terminal[1].get("terminal") != "completed":
        errors.append(str(terminal[1].get("reason") or terminal[0])[:2000])
    elif not (terminal[1].get("text") or "").strip():
        errors.append("completed without text")
    elif model and configured != model:
        errors.append(f"Muse Code configured model {configured!r}, not the pinned {model!r}")
    else:
        final = terminal[1]["text"]
    return final, sid, "\n".join(errors)


# --- Safe outcome mapping (plan section 8). ---------------------------------
# advance: the chain may try the next connection. terminal: that review stops
# with its actual failure; no silent substitution.
_CREDIT_RE = re.compile(
    r"\b(?:status|code|http|error)[\"' :=]{0,4}(?:402|429|1113)\b|insufficient[ _]balance|"
    r"out of credits?|exceeded your current quota|(?:quota|allowance)\s+(?:exceeded|exhausted|used up)|"
    r"rate[ _-]?limit(?:ed| exceeded)|payment required", re.I)
_AUTH_RE = re.compile(
    r"\b(?:status|code|http|error)[\"' :=]{0,4}401\b|invalid[ _-]api[ _-]?key|"
    r"incorrect api key|authentication\s*(?:failed|error)|api key\s+(?:revoked|not valid|invalid)|"
    r"unauthorized", re.I)
_TRANSPORT_RE = re.compile(
    r"\b(?:status|code|http|error)[\"' :=]{0,4}5\d{2}\b|connection(?:\s+reset)?|econnrefused|"
    r"enotfound|etimedout|timed?\s*out|network|socket hang up|fetch failed|"
    r"bad gateway|service unavailable|gateway", re.I)
_OUTAGE_RE = re.compile(r"outage|degraded|(?:provider|service)[ _-]unavailable|all\b.*\bfailing", re.I)
_POLICY_RE = re.compile(
    r"\b(?:status|code|http|error)[\"' :=]{0,4}403\b|policy|refus|content[ _-]filter|"
    r"moderation|safety system|usage policy|violat(?:es|ion|ing)", re.I)
_READONLY_RE = re.compile(r"\berofs\b|read[ _-]only file system|permission denied.*write|"
                          r"write.*permission denied", re.I)


def classify(text):
    """Map failure text to (decision, kind).

    decision: "advance" (next connection may run) or "terminal" (this review
    stops with its actual failure). Order matters: an ambiguous 403 with no
    invalid-credential wording is a policy refusal, never a failover trigger."""
    text = text or ""
    if _READONLY_RE.search(text):
        return "terminal", "readonly"
    if _CREDIT_RE.search(text):
        return "advance", "credit"
    if _AUTH_RE.search(text):
        return "advance", "auth"
    if _OUTAGE_RE.search(text) and "openrouter" in text.lower():
        return "advance", "shared-outage"
    if _POLICY_RE.search(text):
        return "terminal", "policy"
    if _TRANSPORT_RE.search(text):
        return "advance", "transport"
    return "advance", "unknown"


def main(argv=None):
    import argparse
    ap = argparse.ArgumentParser(prog="reviewer-routes",
                                 description="Inspect the candidate reviewer route registry.")
    ap.add_argument("--list", action="store_true", help="print route ids")
    ap.add_argument("--plan", metavar="ROTATION", help="expand a reviewer rotation")
    args = ap.parse_args(argv)
    if args.list:
        print(" ".join(sorted(_load()["routes"])))
        return 0
    if args.plan:
        print(" ".join(candidate_plan(args.plan.split())))
        return 0
    ap.print_help()
    return 2


if __name__ == "__main__":
    raise SystemExit(main())

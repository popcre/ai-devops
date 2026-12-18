"""Keep the OpenCode-engine suites on the OpenCode engine.

Since the owner ruling of 2026-12-08, Muse routes run Muse Code and GLM runs
the ZCode CLI. The older suites still use Muse and GLM as the vehicle for the
OpenCode engine plumbing (sessions, routes, failover, caching, transport), which
DeepSeek implementation runs and the AI_GLM_ENGINE=opencode rollback still use.
Calling use_opencode_engines() before importing the tools points them at a copy
of the route registry whose Muse routes say "opencode" and selects the GLM
rollback. Tests of the production engines remove both variables again."""
import atexit
import json
import os
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REGISTRY = os.path.join(ROOT, "config", "reviewer-routes.json")
SEAM_VARS = ("AI_REVIEWER_ROUTES_FILE", "AI_GLM_ENGINE")


def opencode_registry(*, enable_mock_muse=False):
    with open(REGISTRY, encoding="utf-8") as fh:
        data = json.load(fh)
    if enable_mock_muse:
        data.get("mothballed", {}).pop("muse", None)
    for spec in data["routes"].values():
        if spec["engine"] == "muse-code":
            spec["engine"] = "opencode"
    fd, path = tempfile.mkstemp(prefix="opencode-routes-", suffix=".json")
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        json.dump(data, fh)
    atexit.register(lambda: os.path.exists(path) and os.remove(path))
    return path


def use_opencode_engines():
    path = opencode_registry()
    os.environ["AI_REVIEWER_ROUTES_FILE"] = path
    os.environ["AI_GLM_ENGINE"] = "opencode"
    return path


def production_env(env):
    """A copy of env without the seam, for tests of the production engines."""
    return {k: v for k, v in env.items() if k not in SEAM_VARS}

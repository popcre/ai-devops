#!/usr/bin/env python3
"""Verified model-only lane for DesignFlow sandbox -> develop promotions.

A promotion may carry Sequelize model files (and their table-schema-map rows)
only when they describe tables and columns that already exist in the deployed
develop database. This module never writes: it reads Git, reads the develop
Cloud Build trigger and its DB secrets, and runs one read-only information_schema
query inside BEGIN READ ONLY ... ROLLBACK. It fails closed on anything else.

It has no main/production mode. The only accepted target branch is develop.
"""
import argparse
import fnmatch
import hashlib
import json
import os
import posixpath
import re
import subprocess
import time
import sys

TARGET_BRANCH = "develop"
PROJECT = "lithe-breaker-323913"
REGION = "us-east4"
# Repository -> exact develop Cloud Build trigger/service. Closed map.
DEVELOP_SERVICES = {
    "popcre/designflow-item-master": "popcre-item-dev",
    "popcre/designflow-backend": "popcre-core-dev",
    "popcre/designflow-tracking": "popcre-tracking-dev",
}
SCHEMA_MAP = "config/table-schema-map.js"
MODEL_RE = re.compile(r"models/db/[A-Za-z0-9_]+\.js\Z")
MODEL_EXCLUDED = {"models/db/init-models.js", "models/db/index.js"}
# Any of these anywhere in the diff refuses the lane (structure, DDL, seeds, SQL).
FORBIDDEN_GLOBS = (
    "*.sql", "*.psql", "*.ddl", "*.pgsql", "*.plpgsql",
    "migrations/*", "*/migrations/*", "migration/*", "*/migration/*",
    "seeders/*", "*/seeders/*", "seeds/*", "*/seeds/*", "*seed*.js", "*seed*.ts", "*seed*.mjs", "*seed*.cjs",
    "supabase/*", "shared-db/*", "prisma/*", "*/prisma/*",
    "*schema.prisma", "*/schema.js", "schema.js", "*.schema.sql",
    "models/db.js", "models/db/init-models.js", "models/db/index.js",
    ".sequelizerc", "config/config.json",
)
# Model files must not run structure-changing code.
DDL_TOKENS = re.compile(
    r"\b(sync\s*\(|queryInterface|createTable|dropTable|addColumn|removeColumn|changeColumn|"
    r"renameColumn|renameTable|addIndex|removeIndex|addConstraint|\.query\s*\(|"
    r"CREATE\s+TABLE|ALTER\s+TABLE|DROP\s+TABLE|CREATE\s+INDEX|TRUNCATE|INSERT\s+INTO|"
    r"UPDATE\s+\w+\s+SET|DELETE\s+FROM|bulkInsert|bulkCreate|child_process|require\(\s*['\"](?:fs|child_process|pg)['\"])",
    re.I)
# The only shape a model file may have around its single sequelize.define.
MODEL_PREFIX = re.compile(
    r"\s*(?:(['\"])use strict\1\s*;?\s*)?module\s*\.\s*exports\s*=\s*"
    r"(?:function\s*(?:[A-Za-z_]\w*\s*)?\(\s*sequelize\s*(?:,\s*DataTypes\s*)?\)|"
    r"\(\s*sequelize\s*(?:,\s*DataTypes\s*)?\)\s*=>)\s*(?:\{\s*return\s+)?\(?\s*")
MODEL_SUFFIX = re.compile(r"\s*\)\s*\)?\s*;?\s*(?:\}\s*)?;?\s*")
# Sync-style behaviour in any form (options, method calls, property access).
SYNC_OPTIONS = re.compile(r"(\b(alter|force|sync|drop|truncate|restartIdentity)\s*:)|(\.\s*(sync|drop|truncate|destroy|upsert|update|create)\b)", re.I)
# Deployed columns a model may leave unmapped, by exact schema.table.column.
UNMAPPED_ALLOW_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "config", "model-only-unmapped-columns.json")
LANE_LOG_NAME = "model-only-lane.log"


def lane_log_path():
    """Same state directory as bin/ai-task-gates (honors AI_TASK_GATES_DIR)."""
    state = os.environ.get("AI_TASK_GATES_DIR") or os.path.expanduser("~/.local/state/ai-devops/task-gates")
    return os.path.join(state, LANE_LOG_NAME)
DOC_SUFFIXES = (".md", ".csv", ".png", ".jpg", ".jpeg", ".gif", ".svg", ".xlsx", ".pdf", ".txt", ".json")
IDENT = re.compile(r"[A-Za-z_][A-Za-z0-9_]*\Z")
SQL_IDENT = re.compile(r"[a-z_][a-z0-9_]*\Z")


class Refused(ValueError):
    pass


def require(ok, message):
    if not ok:
        raise Refused(message)


def command_label(cmd):
    """Short `<tool> <subcommand>` label (skipping `git -C <root>`)."""
    name = os.path.basename(cmd[0])
    if name in ("git", "git.exe") and len(cmd) > 3 and cmd[1] == "-C":
        return f"git {cmd[3]}"
    return f"{name} {cmd[1]}" if len(cmd) > 1 else name


def run(cmd, cwd=None, env=None, stdin=None):
    out = subprocess.run(cmd, cwd=cwd, env=env, input=stdin, capture_output=True, timeout=120)
    label = command_label(cmd)
    require(out.returncode == 0, f"command failed: {label}")
    try:
        return out.stdout.decode()
    except UnicodeDecodeError:
        detail = f"{label} {cmd[-1]}" if len(cmd) > 2 else label
        raise Refused(f"command output is not UTF-8: {detail}") from None


def git(root, *args):
    return run(["git", "-C", root, *args]).strip()


def git_show_text(root, rev, path):
    """Read a tracked file at rev as UTF-8, attributing any failure to path."""
    try:
        return git(root, "show", f"{rev}:{path}")
    except Refused as exc:
        raise Refused(f"{path}: {exc}") from None


# ---------------------------------------------------------------- diff scan
def changed_paths(root, base, head):
    raw = git(root, "diff", "--no-renames", "--ignore-submodules=none", "--no-ext-diff", "--name-status", "-z", base, head)
    parts = [p for p in raw.split("\0") if p]
    require(len(parts) % 2 == 0, "unparseable diff")
    return [(parts[i], parts[i + 1]) for i in range(0, len(parts), 2)]


def forbidden(path):
    low = path.lower()
    # Documentation evidence is inert; only its SQL is still refused below.
    if low.startswith("docs/") and low.endswith(DOC_SUFFIXES):
        return False
    return any(fnmatch.fnmatchcase(low, g) for g in FORBIDDEN_GLOBS)


def scan(changes):
    """Return (model paths, schema-map changed). Refuse structure of any kind."""
    models, schema_map = [], False
    for status, path in changes:
        require(not forbidden(path), f"structure/DDL/seed/SQL file in diff: {path}")
        if path == SCHEMA_MAP:
            require(status == "M", "table-schema-map must be modified, not added or deleted")
            schema_map = True
        else:
            require(MODEL_RE.fullmatch(path) and path not in MODEL_EXCLUDED,
                    f"file outside the model-only scope (models/db/<Name>.js or {SCHEMA_MAP}): {path}")
            require(status in ("A", "M"), f"model deletion is not model-only: {path}")
            models.append(path)
    return models, schema_map


# ---------------------------------------------------------------- JS parsing
def strip_comments(src):
    out, i, n, quote = [], 0, len(src), None
    while i < n:
        c = src[i]
        if quote:
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(src[i + 1]); i += 2; continue
            if c == quote:
                quote = None
            i += 1; continue
        if c in "'\"`":
            quote = c; out.append(c); i += 1; continue
        if src.startswith("//", i):
            j = src.find("\n", i); i = n if j < 0 else j; continue
        if src.startswith("/*", i):
            j = src.find("*/", i + 2); require(j >= 0, "unterminated comment"); i = j + 2; continue
        out.append(c); i += 1
    require(quote is None, "unterminated string")
    return "".join(out)


def match_brace(src, start):
    require(src[start] == "{", "expected object literal")
    depth, i, quote = 0, start, None
    while i < len(src):
        c = src[i]
        if quote:
            if c == "\\":
                i += 2; continue
            if c == quote:
                quote = None
        elif c in "'\"`":
            quote = c
        elif c in "{[(":
            depth += 1
        elif c in "}])":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    raise Refused("unbalanced object literal")


def top_level_entries(body):
    """Split an object literal body into top-level `key: value` entries."""
    entries, depth, cur, quote, i = [], 0, [], None, 0
    while i < len(body):
        c = body[i]
        if quote:
            cur.append(c)
            if c == "\\" and i + 1 < len(body):
                cur.append(body[i + 1]); i += 2; continue
            if c == quote:
                quote = None
        elif c in "'\"`":
            quote = c; cur.append(c)
        elif c in "{[(":
            depth += 1; cur.append(c)
        elif c in "}])":
            depth -= 1; cur.append(c)
        elif c == "," and depth == 0:
            entries.append("".join(cur)); cur = []
        else:
            cur.append(c)
        i += 1
    entries.append("".join(cur))
    result = []
    for entry in (e.strip() for e in entries):
        if not entry:
            continue
        m = re.match(r"""(?:(['"])([A-Za-z_][A-Za-z0-9_]*)\1|([A-Za-z_][A-Za-z0-9_]*))\s*:\s*(.*)\Z""", entry, re.S)
        require(m, "model attribute is not a plain key: value entry")
        result.append((m.group(2) or m.group(3), m.group(4).strip()))
    return result


def string_value(expr):
    m = re.fullmatch(r"""(['"])([A-Za-z_][A-Za-z0-9_]*)\1""", expr.strip())
    return m.group(2) if m else None


def parse_model(src):
    # Comments are removed first so their wording can never decide the verdict
    # (bb654d96: a reworded comment flipped the old raw-text guard). String
    # literals stay in `code`, so a DDL/DML string still refuses.
    code = strip_comments(src)
    require(not DDL_TOKENS.search(code), "model file contains structure-changing or query code")
    require(not SYNC_OPTIONS.search(code), "model file sets sync/alter/force/drop behaviour")
    defines = list(re.finditer(r"\bsequelize\s*\.\s*define\s*\(\s*(['\"])([A-Za-z_][A-Za-z0-9_]*)\1\s*,\s*", code))
    require(len(defines) == 1, "model file must contain exactly one sequelize.define")
    model = defines[0].group(2)
    a_start = defines[0].end()
    a_end = match_brace(code, a_start)
    m_opt = re.compile(r"\s*,\s*\{").match(code, a_end + 1)
    require(m_opt, "model options object is required")
    o_start = m_opt.end() - 1
    o_end = match_brace(code, o_start)
    # Nothing may run outside the one define call (#2928): the file must be
    # exactly the canonical module.exports wrapper around it.
    require(MODEL_PREFIX.fullmatch(code[:defines[0].start()]) and MODEL_SUFFIX.fullmatch(code[o_end + 1:]),
            "model file has statements outside its sequelize.define wrapper")
    columns, has_pk = [], False
    for key, value in top_level_entries(code[a_start + 1:a_end]):
        column = key
        if not value.startswith("{"):
            require(re.fullmatch(r"DataTypes\s*\.\s*[A-Z][A-Z0-9_]*(\s*\([^()]*\))?", value),
                    f"model attribute {key} is not a literal definition")
        if value.startswith("{"):
            sub = dict(top_level_entries(value[1:match_brace(value, 0)]))
            if re.fullmatch(r"DataTypes\s*\.\s*VIRTUAL", sub.get("type", "").strip()):
                continue
            require("VIRTUAL" not in sub.get("type", ""), f"conditional or wrapped VIRTUAL type on {key}")
            if sub.get("primaryKey", "").strip() == "true":
                has_pk = True
            if "field" in sub:
                column = string_value(sub["field"])
                require(column, "model field override must be a plain string")
        require(SQL_IDENT.fullmatch(column), f"column name is not a plain lower-case identifier: {column}")
        columns.append(column)
    options = dict(top_level_entries(code[o_start + 1:o_end]))
    unknown = set(options) - {"tableName", "schema", "timestamps", "paranoid", "freezeTableName"}
    require(not unknown, f"model options outside the closed set: {', '.join(sorted(unknown))}")
    table = string_value(options.get("tableName", ""))
    require(table and SQL_IDENT.fullmatch(table), "model options need a plain tableName")
    schema = string_value(options["schema"]) if "schema" in options else None
    require("schema" not in options or schema, "model schema option must be a plain string")
    require(columns, "model declares no columns")
    require(options.get("timestamps", "").strip() == "false",
            "model option timestamps: false is required so no implicit columns are assumed")
    if "paranoid" in options and options["paranoid"].strip() != "false":
        raise Refused("model option paranoid must be false")
    if not has_pk:
        # A declared id without primaryKey would collide with the implicit one.
        require("id" not in columns, "model declares id without primaryKey")
        columns.append("id")  # Sequelize adds an implicit id primary key
    require("underscored" not in options, "underscored option is refused (implicit column names)")
    return {"model": model, "table": table, "schema": schema, "columns": sorted(set(columns))}


def parse_schema_map(src):
    code = strip_comments(src)
    m = re.search(r"\bconst\s+TABLE_SCHEMA\s*=\s*(?:Object\.freeze\(\s*)?\{", code)
    require(m, "TABLE_SCHEMA map not found")
    start = m.end() - 1
    entries = top_level_entries(code[start + 1:match_brace(code, start)])
    out = {}
    for key, value in entries:
        schema = string_value(value)
        require(schema and SQL_IDENT.fullmatch(schema), f"TABLE_SCHEMA value is not a plain schema: {key}")
        require(key not in out, f"TABLE_SCHEMA key is duplicated: {key}")
        out[key] = schema
    return out


def schema_map_additions(root, base, head):
    """table-schema-map may only gain `key: 'schema',` rows and comments."""
    diff = git(root, "diff", "--no-renames", "-U0", base, head, "--", SCHEMA_MAP)
    added = []
    for line in diff.splitlines():
        if line.startswith(("+++", "---", "@@", "diff ", "index ")):
            continue
        require(not line.startswith("-"), "table-schema-map lines may not be removed or changed")
        if line.startswith("+"):
            text = line[1:].strip()
            if not text or text.startswith("//"):
                continue
            m = re.fullmatch(r"""(?:(['"])([A-Za-z_][A-Za-z0-9_]*)\1|([A-Za-z_][A-Za-z0-9_]*))\s*:\s*'([a-z_][a-z0-9_]*)',?""", text)
            require(m, "table-schema-map change is not a plain table: 'schema' row")
            added.append(m.group(2) or m.group(3))
    return added


# ---------------------------------------------------------------- database
def gcloud(*args):
    return run(["gcloud", *args, f"--project={PROJECT}"])


def develop_target(repo):
    service = DEVELOP_SERVICES.get(repo)
    require(service, "repository has no closed develop model-only target")
    triggers = json.loads(gcloud("builds", "triggers", "list", f"--region={REGION}",
                                 "--format=json(id,name,disabled,repositoryEventConfig,substitutions)"))
    matches = [t for t in triggers if t.get("name") == service and not t.get("disabled")
               and (t.get("repositoryEventConfig") or {}).get("push", {}).get("branch") == f"^{TARGET_BRANCH}$"]
    require(len(matches) == 1, "exact enabled develop Cloud Build trigger is unavailable")
    sub = matches[0].get("substitutions") or {}
    require(sub.get("_SERVICE_NAME") == service and sub.get("_APP_ENV") == TARGET_BRANCH,
            "develop trigger service or environment differs")
    require(sub.get("_DB_PROVIDER") == "supabase" and sub.get("_DB_NETWORK_PATH") == "public-pooler"
            and sub.get("_DB_EXPECTED_PORT") == "6543" and sub.get("_DB_SCHEMA") == "dflow",
            "develop trigger is not the Supabase 6543 pooler with schema dflow")
    secrets = {}
    for part in ("HOST", "PORT", "NAME", "USER", "PASSWORD"):
        name = sub.get(f"_DB_{part}_SECRET", "")
        require(re.fullmatch(r"DB_[A-Z_]+_DEV", name), f"develop DB {part.lower()} secret is not a *_DEV secret")
        version = sub.get(f"_DB_{part}_SECRET_VERSION", "latest")
        require(re.fullmatch(r"latest|[0-9]+", version), "secret version refused")
        secrets[part] = (name, version)
    return {"trigger_id": matches[0].get("id"), "service": service, "secrets": secrets}


def secret(name, version):
    return gcloud("secrets", "versions", "access", version, f"--secret={name}")


def build_query(pairs):
    values = ",".join(f"('{s}','{t}')" for s, t in sorted(pairs))
    return ("BEGIN READ ONLY;\n"
            "SELECT 'ro', current_setting('transaction_read_only');\n"
            "SELECT c.table_schema || '.' || c.table_name, c.column_name FROM information_schema.columns c "
            f"JOIN (VALUES {values}) AS w(s, t) ON c.table_schema = w.s AND c.table_name = w.t;\n"
            "ROLLBACK;\n")


def fetch_columns(target, pairs):
    """Read-only: returns ({'schema.table': {columns}}, read_only_setting, host_digest)."""
    for s, t in pairs:
        require(SQL_IDENT.fullmatch(s) and SQL_IDENT.fullmatch(t), "unsafe identifier")
    values = {part: secret(*target["secrets"][part]).strip() for part in target["secrets"]}
    require(values["PORT"] == "6543", "develop DB port secret is not the 6543 pooler")
    env = {"PATH": "/usr/local/bin:/usr/bin:/bin:" + os.path.expanduser("~/.local/bin"),
           "PGHOST": values["HOST"], "PGPORT": values["PORT"], "PGDATABASE": values["NAME"],
           "PGUSER": values["USER"], "PGPASSWORD": values["PASSWORD"], "PGSSLMODE": "require",
           "PGCONNECT_TIMEOUT": "20", "PGAPPNAME": "ai-task-gates-model-only"}
    out = run(["psql", "-X", "-q", "-A", "-t", "-F", "\t", "-v", "ON_ERROR_STOP=1", "-f", "-"],
              env=env, stdin=build_query(pairs).encode())
    found, ro = {}, None
    for line in out.splitlines():
        if not line.strip():
            continue
        key, _, value = line.partition("\t")
        if key == "ro":
            ro = value
        else:
            found.setdefault(key, set()).add(value)
    return found, ro, hashlib.sha256(values["HOST"].encode()).hexdigest()[:16]


# ---------------------------------------------------------------- verify
def load_unmapped_allow(path=None):
    path = path or UNMAPPED_ALLOW_FILE
    if not os.path.exists(path):
        return {}
    with open(path) as fh:
        data = json.load(fh)
    require(isinstance(data, dict) and data.get("schema_version") == 1 and isinstance(data.get("columns"), list),
            "unmapped-column allow-list is invalid")
    allow = {}
    for entry in data["columns"]:
        parts = entry.split(".") if isinstance(entry, str) else []
        require(len(parts) == 3 and all(SQL_IDENT.fullmatch(x) for x in parts),
                f"unmapped-column allow-list entry must be schema.table.column: {entry}")
        allow.setdefault(f"{parts[0]}.{parts[1]}", set()).add(parts[2])
    return allow


def verify(root, repo, target_branch, fetch=fetch_columns, target_fn=develop_target, allow=None):
    allow = load_unmapped_allow() if allow is None else allow
    require(target_branch == TARGET_BRANCH, "model-only lane exists only for develop; main/production is unchanged")
    require(repo in DEVELOP_SERVICES, "repository has no closed develop model-only target")
    head = git(root, "rev-parse", "HEAD")
    develop = git(root, "rev-parse", "refs/remotes/origin/develop")
    base = git(root, "merge-base", head, develop)
    require(not git(root, "status", "--porcelain", "--untracked-files=all"), "worktree must be clean")
    changes = changed_paths(root, base, head)
    model_paths, map_changed = scan(changes)
    require(model_paths or map_changed, "no model files in diff; the model-only lane is not needed")
    schema_map = parse_schema_map(git_show_text(root, head, SCHEMA_MAP))
    added_rows = schema_map_additions(root, base, head) if map_changed else []
    models = []
    for path in model_paths:
        m = parse_model(git_show_text(root, head, path))
        schema = m["schema"] or schema_map.get(m["model"]) or schema_map.get(m["table"])
        require(schema, f"model {m['model']} has no schema in {SCHEMA_MAP}")
        m.update(path=path, schema=schema)
        models.append(m)
    pairs = {(m["schema"], m["table"]) for m in models}
    for key in added_rows:
        owners = [m for m in models if key in (m["model"], m["table"])]
        for owner in owners:
            require(owner["schema"] == schema_map[key],
                    f"table-schema-map row {key} disagrees with model schema {owner['schema']}")
        if owners:
            continue
        require(SQL_IDENT.fullmatch(key), f"added table-schema-map row is not a table name: {key}")
        pairs.add((schema_map[key], key))
    target = target_fn(repo)
    found, read_only, host_digest = fetch(target, sorted(pairs))
    require(read_only == "on", "verification transaction was not read-only")
    for schema, table in sorted(pairs):
        require(f"{schema}.{table}" in found, f"table does not exist in deployed develop DB: {schema}.{table}")
    for m in models:
        missing = sorted(set(m["columns"]) - found[f"{m['schema']}.{m['table']}"])
        require(not missing, f"columns missing in develop {m['schema']}.{m['table']}: {', '.join(missing)}")
        key = f"{m['schema']}.{m['table']}"
        unmapped = sorted(found[key] - set(m["columns"]) - allow.get(key, set()))
        require(not unmapped, f"deployed columns not mapped by the model and not allow-listed in {key}: {', '.join(unmapped)}")
    return {
        "lane": "model-only-develop", "repository": repo, "target_branch": TARGET_BRANCH,
        "head": head, "develop": develop, "base": base, "changed_paths": len(changes),
        "forbidden_scan": "clean", "db": {"trigger_id": target.get("trigger_id"), "service": target.get("service"),
        "port": 6543, "host_sha256_16": host_digest, "transaction": "BEGIN READ ONLY/ROLLBACK", "read_only": read_only},
        "tables": [{"schema": m["schema"], "table": m["table"], "model": m["model"], "path": m["path"],
                    "columns": len(m["columns"])} for m in sorted(models, key=lambda x: x["path"])],
        "schema_map_rows": sorted(added_rows),
        "schema_map_tables": sorted(f"{s}.{t}" for s, t in pairs),
        "tables_verified": sorted(f"{s}.{t}" for s, t in pairs),
    }


# ---------------------------------------------------------------- promote branch
SANDBOX_SERVICES = {
    "popcre/designflow-item-master": "popcre-albert-item-sandbox",
    "popcre/designflow-backend": "popcre-albert-core-sandbox",
    "popcre/designflow-tracking": "popcre-albert-tracking-sandbox",
}
PROMOTE_BRANCH = re.compile(r"promote/[a-z0-9][a-z0-9._-]{0,80}\Z")
REQUIRE_RE = re.compile(r"""require\(\s*['"]([^'"]+)['"]\s*\)""")


def mask_strings(code):
    """Same length as code; string/template text blanked so text inside it is never code.
    Template ${...} expressions stay visible because they are executable code."""
    out, i, n = list(code), 0, len(code)
    stack = []  # open contexts: a quote char, or "{" for a code brace (inside ${...} or plain)
    while i < n:
        c = code[i]
        top = stack[-1] if stack else None
        if top in ("'", '"', "`"):
            if c == "\\":
                out[i] = " "
                if i + 1 < n:
                    out[i + 1] = " "
                i += 2; continue
            if c == top:
                stack.pop()
            elif top == "`" and code.startswith("${", i):
                stack.append("${"); i += 2; continue
            else:
                out[i] = " "
        elif c in "'\"`":
            stack.append(c)
        elif c == "{":
            stack.append("{")
        elif c == "}" and top in ("{", "${"):
            stack.pop()
        i += 1
    return "".join(out)


def literal_end(code, start, quote):
    """Index of the closing quote of a plain literal; escapes refuse (never guessed)."""
    i = start
    while i < len(code):
        if code[i] == "\\":
            raise Refused("escaped character in require literal")
        if code[i] == quote:
            return i
        if code[i] == "\n":
            break
        i += 1
    raise Refused("unterminated require literal")


def code_requires(src):
    code = strip_comments(src)
    masked = mask_strings(code)
    found = []
    for m in re.finditer(r"\brequire\s*\(\s*(['\"])", masked):
        start = m.end()
        end = literal_end(code, start, m.group(1))
        # Only a complete single-literal call counts: require('x') — never a computed name.
        if re.match(r"\s*\)", code[end + 1:]):
            found.append(code[start:end])
    return found


def module_of(path):
    return path[:-3] if path.endswith(".js") else path


def relative_targets(root, rev, path, only_if_mentions=None):
    """Repo-relative modules named by each relative require in one JS blob.
    Fetches (rev, path) directly so any refusal always names the real file."""
    src = git_show_text(root, rev, path)
    if only_if_mentions is not None and not any(n in src for n in only_if_mentions):
        return []
    try:
        found = code_requires(src)
    except Refused as exc:
        raise Refused(f"{path}: {exc}") from None
    return [module_of(posixpath.normpath(posixpath.join(posixpath.dirname(path), t)))
            for t in found if t.startswith(".")]


def excluded_dependents_ok(root, sandbox, excluded):
    """Each excluded path is lane-forbidden, or a tests/ or scripts/ JS file that
    imports at least one excluded file and whose every relative require points
    only at excluded files or JSON data (so no surviving code loses its test)."""
    forbidden_set = {p for p in excluded if forbidden(p)}
    require(forbidden_set, "promote branch excludes no lane-forbidden file")
    excluded_modules = {module_of(e) for e in excluded}
    for path in sorted(set(excluded) - forbidden_set):
        require(path.endswith(".js") and path.startswith(("tests/", "scripts/")),
                f"excluded path is neither lane-forbidden nor a dependent test/script: {path}")
        targets = relative_targets(root, sandbox, path)
        require(any(t in excluded_modules for t in targets),
                f"excluded dependent imports no excluded file: {path}")
        surviving = sorted(t for t in targets if t not in excluded_modules and not t.endswith(".json"))
        require(not surviving, f"excluded dependent also imports surviving code: {path} -> {', '.join(surviving)}")
    return sorted(forbidden_set), sorted(set(excluded) - forbidden_set)


def no_dangling_imports(root, head, excluded):
    """No JS file that survives on the promote head may require an excluded file.
    Only files whose text names an excluded module's basename are parsed: a relative
    require of that module must spell its basename, so other files cannot dangle."""
    excluded_modules = {module_of(e) for e in excluded}
    names = {posixpath.basename(m) for m in excluded_modules}
    listing = git(root, "ls-tree", "-r", "-z", "--name-only", head)
    for path in sorted(p for p in listing.split("\0") if p.endswith(".js")):
        dangling = sorted(t for t in relative_targets(root, head, path, only_if_mentions=names)
                          if t in excluded_modules)
        require(not dangling, f"surviving file imports an excluded file: {path} -> {', '.join(dangling)}")


def sandbox_build(repo, sandbox):
    service = SANDBOX_SERVICES.get(repo)
    require(service, "repository has no closed sandbox target")
    builds = json.loads(gcloud("builds", "list", f"--region={REGION}", "--limit=20",
                               f"--filter=substitutions.COMMIT_SHA={sandbox} AND status=SUCCESS",
                               "--format=json(id,status,substitutions.TRIGGER_NAME,substitutions.COMMIT_SHA)")) 
    ok = [b for b in builds if b.get("status") == "SUCCESS"
          and (b.get("substitutions") or {}).get("TRIGGER_NAME") == service
          and (b.get("substitutions") or {}).get("COMMIT_SHA") == sandbox]
    require(ok, "no SUCCESS sandbox Cloud Build for the exact sandbox-albert head")
    return ok[0]["id"]


def remote_head(repo, branch):
    """Fresh head from the GitHub REST API (not git, so no URL rewrite or mirror applies)."""
    require(re.fullmatch(r"popcre/designflow-[a-z-]+", repo) and branch in ("develop", "sandbox-albert"), "ref refused")
    sha = run(["/usr/bin/gh", "api", f"repos/{repo}/git/ref/heads/{branch}", "--jq", ".object.sha"]).strip()
    require(re.fullmatch(r"[0-9a-f]{40}", sha), f"fresh GitHub {branch} head unavailable")
    return sha


def verify_promote(root, repo, target_branch, build_fn=sandbox_build, remote_fn=remote_head):
    require(target_branch == TARGET_BRANCH, "promote branch lane exists only for develop")
    require(repo in SANDBOX_SERVICES, "repository has no closed promote target")
    branch = git(root, "symbolic-ref", "--short", "HEAD")
    require(PROMOTE_BRANCH.fullmatch(branch), "promote branch must be named promote/<slug>")
    head = git(root, "rev-parse", "HEAD")
    develop = git(root, "rev-parse", "refs/remotes/origin/develop")
    sandbox = git(root, "rev-parse", "refs/remotes/origin/sandbox-albert")
    require(remote_fn(repo, "sandbox-albert") == sandbox, "local sandbox-albert ref differs from fresh GitHub head")
    require(remote_fn(repo, "develop") == develop, "local develop ref differs from fresh GitHub head")
    parents = git(root, "rev-list", "--parents", "-n", "1", head).split()[1:]
    require(parents == [develop], "promote branch must be exactly one commit on current origin/develop")
    require(not git(root, "status", "--porcelain", "--untracked-files=all"), "worktree must be clean")
    raw = git(root, "diff", "--no-renames", "--ignore-submodules=none", "--no-ext-diff", "--name-status", "-z", sandbox, head)
    parts = [p for p in raw.split("\0") if p]
    require(len(parts) % 2 == 0, "unparseable diff")
    changes = [(parts[i], parts[i + 1]) for i in range(0, len(parts), 2)]
    require(all(st == "D" for st, _ in changes),
            "promote tree adds or changes files relative to the sandbox-albert head")
    excluded = [p for _, p in changes]
    forbidden_paths, dependents = excluded_dependents_ok(root, sandbox, excluded)
    no_dangling_imports(root, head, excluded)
    build_id = build_fn(repo, sandbox)
    return {"branch": branch, "head": head, "develop": develop, "sandbox_head": sandbox,
            "sandbox_build": build_id, "excluded_forbidden": forbidden_paths,
            "excluded_dependents": dependents}


def log_use(evidence, path=None):
    """Append one line per lane use naming every table it verified."""
    path = path or lane_log_path()
    parent = os.path.dirname(path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    tables = sorted({f"{t['schema']}.{t['table']}" for t in evidence["tables"]} |
                    set(evidence.get("schema_map_tables", [])))
    line = {"at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "repository": evidence["repository"],
            "head": evidence["head"], "tables_verified": tables}
    with open(path, "a") as fh:
        fh.write(json.dumps(line, sort_keys=True) + "\n")
    print(f"model-only lane verified tables: {', '.join(tables)}", file=sys.stderr)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)
    v = sub.add_parser("verify")
    v.add_argument("root"); v.add_argument("repository")
    v.add_argument("--target-branch", required=True)
    v.add_argument("--promote-branch", action="store_true")
    args = parser.parse_args(argv)
    try:
        evidence = verify(args.root, args.repository, args.target_branch)
        if args.promote_branch:
            evidence["promote"] = verify_promote(args.root, args.repository, args.target_branch)
        log_use(evidence)
    except (Refused, OSError, subprocess.SubprocessError, json.JSONDecodeError, KeyError, IndexError) as exc:
        print(f"model-only lane refused: {exc}", file=sys.stderr)
        return 3
    print(json.dumps(evidence, sort_keys=True, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    sys.exit(main())

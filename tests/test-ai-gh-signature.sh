#!/usr/bin/env bash
# Offline suite for bin/ai-gh-signature — the GitHub posting signature
# (app display name + short id, docs/standing-rules-details.md). Fixtures
# only; no live session store is read.
set -u
PASS=0; FAIL=0
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/lib-test-harness.sh"
tool="$here/../bin/ai-gh-signature"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT

py="$(command -v python3 2>/dev/null || command -v python 2>/dev/null || true)"
[ -n "$py" ] || { echo "test-ai-gh-signature: no python interpreter"; exit 1; }
run() { "$py" "$tool" "$@"; }

# One fixture store per app, plus a session env that must not leak in.
export AI_GH_SIG_MIMO_DB="$work/mimo#test.db"
export AI_GH_SIG_ZCODE_DB="$work/zcode#test.db"
export AI_GH_SIG_CLAUDE_PROJECTS="$work/claude-projects"
export AI_GH_SIG_CODEX_INDEX="$work/codex-index.jsonl"
export AI_GH_SIG_ANTIGRAVITY_DIR="$work/antigravity"
unset MIMO_SESSION_ID ZCODE_SESSION_ID CLAUDE_CODE_SESSION_ID \
      CODEX_THREAD_ID CODEX_SESSION_ID \
      ANTIGRAVITY_CONVERSATION_ID AGY_CONVERSATION_ID 2>/dev/null || true

MIMO_ID="ses_ffe5e2d8d4fcdffeS1R1pHQ7vt"
ZCODE_ID="sess_9ed78740-9d9d-4622-9fbd-09f4b00dd4d7"
CLAUDE_ID="66bd69f2-fdd8-4bf0-9082-9239896851bb"
CODEX_ID="01a011c9-7fb6-7213-a61e-06cee388789d"
AGY_PBTXT_ID="924f9fa3-bca1-45f6-9d16-bca73a6defca"
AGY_DB_ID="36f3b9c9-b45d-4541-9bdc-ab2eb59996e5"
AGY_NESTED_ID="44444444-5555-4666-8777-888888888888"
AGY_NESTED_ONLY_ID="55555555-6666-4777-8888-999999999999"
AGY_OVERSIZE_ID="66666666-7777-4888-8999-aaaaaaaaaaaa"

"$py" - "$work" <<'PYEOF'
import json, os, sqlite3, sys
work = sys.argv[1]
con = sqlite3.connect(os.environ["AI_GH_SIG_MIMO_DB"])
con.execute("create table session (id text primary key, title text not null)")
con.execute("insert into session values (?, ?)",
            ("ses_ffe5e2d8d4fcdffeS1R1pHQ7vt", 'Tracing "AI" sessions'))
con.commit(); con.close()
con = sqlite3.connect(os.environ["AI_GH_SIG_ZCODE_DB"])
con.execute("create table tasks (task_id text primary key, title text not null, cli_title text)")
con.execute("insert into tasks values (?, ?, ?)",
            ("sess_9ed78740-9d9d-4622-9fbd-09f4b00dd4d7",
             "shared-db throughput follow-ups", "cli title"))
con.execute("insert into tasks values (?, ?, ?)",
            ("sess_aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee",
             "shared-db throughput follow-ups " + "x" * 90, ""))
con.commit(); con.close()
root = os.path.join(work, "claude-projects", "proj-a", "66bd69f2-fdd8-4bf0-9082-9239896851bb")
os.makedirs(root)
with open(os.path.join(root, "custom-title.json"), "w", encoding="utf-8") as fh:
    json.dump({"customTitle": "Shared-db throughput #401"}, fh)
with open(os.path.join(work, "codex-index.jsonl"), "w", encoding="utf-8") as fh:
    fh.write(json.dumps({"id": "01a011c9-7fb6-7213-a61e-06cee388789d",
                         "thread_name": "Pull latest ai-devops repo"}) + "\n")
agy_ann = os.path.join(work, "antigravity", "annotations")
os.makedirs(agy_ann)
with open(os.path.join(agy_ann, "924f9fa3-bca1-45f6-9d16-bca73a6defca.pbtxt"), "w", encoding="utf-8") as fh:
    fh.write('title:"Antigravity \\"GitHub\\" Post Signing" last_user_view_time:{seconds:1}\n')
with open(os.path.join(agy_ann, "44444444-5555-4666-8777-888888888888.pbtxt"), "w", encoding="utf-8") as fh:
    fh.write(
        '# title: "Commented title"\n'
        'meta { title: "Nested brace title" sub < title: "Nested angle title" > }\n'
        'notes: "{ title: \\"String title\\" }"\n'
        'title: "Top\\nLevel\\t\\u2014 \\\'Quoted\\\'"\n'
    )
with open(os.path.join(agy_ann, "55555555-6666-4777-8888-999999999999.pbtxt"), "w", encoding="utf-8") as fh:
    fh.write('meta { title: "Only nested title" }\n')
with open(os.path.join(agy_ann, "66666666-7777-4888-8999-aaaaaaaaaaaa.pbtxt"), "w", encoding="utf-8") as fh:
    fh.write("# padding\n" * 30000 + 'title: "Beyond Read Limit"\n')
con = sqlite3.connect(os.path.join(work, "antigravity", "conversation_summaries.db"))
con.execute("create table conversation_summaries (conversation_id text primary key, title text not null)")
con.execute("insert into conversation_summaries values (?, ?)",
            ("36f3b9c9-b45d-4541-9bdc-ab2eb59996e5", "Shared-db summary fallback"))
con.execute("insert into conversation_summaries values (?, ?)",
            ("55555555-6666-4777-8888-999999999999", "Summary fallback after nested pbtxt"))
con.commit(); con.close()
PYEOF

# expect_sig <description> <expected through "on "> <tool args...>
expect_sig() {
  local desc="$1" want="$2" got
  shift 2
  got="$(run "$@" 2>&1)" || { bad "$desc (exit $?)"; return; }
  case "$got" in
    "$want on "*) ok "$desc" ;;
    *) bad "$desc (got: $got)" ;;
  esac
}

expect_sig "mimo resolves the session title" \
  "Posted by MiMo chat \"Tracing 'AI' sessions\" (ses_ffe5e2d8)" \
  --app mimo --id "$MIMO_ID"
expect_sig "unsafe short id falls back to unknown" \
  "Posted by Codex chat (unknown)" --app codex --id $'a)\nb'
expect_sig "mimo short id keeps the ses_ prefix" \
  "Posted by MiMo chat \"Tracing 'AI' sessions\" (ses_ffe5e2d8)" \
  --app mimo --id "$MIMO_ID"
expect_sig "unknown mimo id omits the name" \
  "Posted by MiMo chat (ses_nosuchse)" \
  --app mimo --id "ses_nosuchsession00000000000"
expect_sig "zcode resolves the task title" \
  "Posted by ZCode chat \"shared-db throughput follow-ups\" (sess_9ed78740)" \
  --app zcode --id "$ZCODE_ID"
out="$(run --app zcode --id "sess_aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee")"
check "long titles are capped at 80 characters" 'printf %s "$out" | grep -qE "\"[^\"]{77}\\.\\.\\.\" \\(sess_aaaaaaaa\\)"'
expect_sig "claude resolves the custom title" \
  "Posted by Claude chat \"Shared-db throughput #401\" (66bd69f2)" \
  --app claude --id "$CLAUDE_ID"
expect_sig "claude without a custom title omits the name" \
  "Posted by Claude chat (11111111)" \
  --app claude --id "11111111-2222-3333-4444-555555555555"
expect_sig "codex resolves the thread name" \
  "Posted by Codex chat \"Pull latest ai-devops repo\" (01a011c9)" \
  --app codex --id "$CODEX_ID"
expect_sig "chatgpt alias signs as Codex" \
  "Posted by Codex chat \"Pull latest ai-devops repo\" (01a011c9)" \
  --app "ChatGPT for Windows" --id "$CODEX_ID"
expect_sig "antigravity resolves pbtxt title with display name only" \
  "Posted by Antigravity chat \"Antigravity 'GitHub' Post Signing\"" \
  --app antigravity --id "$AGY_PBTXT_ID"
expect_sig "antigravity falls back to conversation_summaries.db" \
  "Posted by Antigravity chat \"Shared-db summary fallback\"" \
  --app agy --id "$AGY_DB_ID"
expect_sig "antigravity without a title falls back to short id" \
  "Posted by Antigravity chat (22222222)" \
  --app antigravity --id "22222222-3333-4444-5555-666666666666"
expect_sig "antigravity pbtxt skips nested/comment/string titles and unescapes escapes" \
  "Posted by Antigravity chat \"Top Level — 'Quoted'\"" \
  --app antigravity --id "$AGY_NESTED_ID"
expect_sig "antigravity pbtxt with only nested title falls back to db summary" \
  "Posted by Antigravity chat \"Summary fallback after nested pbtxt\"" \
  --app antigravity --id "$AGY_NESTED_ONLY_ID"
expect_sig "antigravity pbtxt read is size-bounded and falls back cleanly" \
  "Posted by Antigravity chat (66666666)" \
  --app antigravity --id "$AGY_OVERSIZE_ID"

export ANTIGRAVITY_CONVERSATION_ID="$AGY_PBTXT_ID"
expect_sig "antigravity env supplies the id without --app or --id" \
  "Posted by Antigravity chat \"Antigravity 'GitHub' Post Signing\""
unset ANTIGRAVITY_CONVERSATION_ID

export AGY_CONVERSATION_ID="$AGY_DB_ID"
expect_sig "AGY_CONVERSATION_ID fallback supplies the antigravity id" \
  "Posted by Antigravity chat \"Shared-db summary fallback\""
unset AGY_CONVERSATION_ID

export ANTIGRAVITY_CONVERSATION_ID="$AGY_PBTXT_ID" AGY_CONVERSATION_ID="$AGY_DB_ID" \
       MIMO_SESSION_ID="$MIMO_ID" ZCODE_SESSION_ID="$ZCODE_ID" \
       CLAUDE_CODE_SESSION_ID="$CLAUDE_ID" CODEX_THREAD_ID="$CODEX_ID"
expect_sig "detect_app precedence prefers antigravity over all other apps and AGY fallback" \
  "Posted by Antigravity chat \"Antigravity 'GitHub' Post Signing\""
unset ANTIGRAVITY_CONVERSATION_ID AGY_CONVERSATION_ID MIMO_SESSION_ID ZCODE_SESSION_ID CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID

export MIMO_SESSION_ID="$MIMO_ID" ZCODE_SESSION_ID="$ZCODE_ID" \
       CLAUDE_CODE_SESSION_ID="$CLAUDE_ID" CODEX_THREAD_ID="$CODEX_ID"
expect_sig "detect_app precedence prefers mimo over zcode, claude, and codex" \
  "Posted by MiMo chat \"Tracing 'AI' sessions\" (ses_ffe5e2d8)"
unset MIMO_SESSION_ID ZCODE_SESSION_ID CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID

export CLAUDE_CODE_SESSION_ID="$CLAUDE_ID" CODEX_THREAD_ID="$CODEX_ID"
expect_sig "detect_app precedence prefers claude over codex" \
  "Posted by Claude chat \"Shared-db throughput #401\" (66bd69f2)"
unset CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID

export MIMO_SESSION_ID="$MIMO_ID"
expect_sig "session env supplies the id without --id" \
  "Posted by MiMo chat \"Tracing 'AI' sessions\" (ses_ffe5e2d8)"
unset MIMO_SESSION_ID

export ZCODE_SESSION_ID="$ZCODE_ID" CLAUDE_CODE_SESSION_ID="$ZCODE_ID"
out="$(run)"
check "zcode wins when ZCode also sets the Claude id" 'printf %s "$out" | grep -q "^Posted by ZCode chat "'
unset ZCODE_SESSION_ID CLAUDE_CODE_SESSION_ID

out="$(run)"
check "no app and no id falls back to a stub" 'printf %s "$out" | grep -q "^Posted by chat (unknown) on [A-Za-z0-9._-][A-Za-z0-9._-]*$"'
out="$(run --app claude)"
check "an app without an id falls back to unknown" 'printf %s "$out" | grep -q "^Posted by Claude chat (unknown) on "'

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]

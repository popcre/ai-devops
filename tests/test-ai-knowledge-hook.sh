#!/usr/bin/env bash
# Offline tests for bin/ai-knowledge-hook and bin/ai-install-knowledge-hook.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
check() { if eval "$2"; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL: $1"; fi; }

export HOME="$TMP/home"; mkdir -p "$HOME/.config" "$TMP/bin"
unset CODEX_HOME
HOOK="$ROOT/bin/ai-knowledge-hook"; INSTALL="$ROOT/bin/ai-install-knowledge-hook"

# The hook passes the event through and can never block a prompt.
printf '#!/usr/bin/env bash\ncat\necho " $1"\nexit "${KB_RC:-0}"\n' > "$TMP/bin/ai-kb"; chmod +x "$TMP/bin/ai-kb"
out="$(printf '{"a":1}' | PATH="$TMP/bin:$PATH" bash "$HOOK")"; rc=$?
check "event reaches ai-kb prompt" '[[ "$out" == *"{\"a\":1}"*prompt* && $rc == 0 ]]'
for code in 1 2 124; do
  printf '{}' | KB_RC=$code PATH="$TMP/bin:$PATH" bash "$HOOK" >/dev/null; rc=$?
  check "ai-kb exit $code does not block the prompt" '[[ $rc == 0 ]]'
done
out="$(printf '{}' | AI_KB_STARTUP=off PATH="$TMP/bin:$PATH" bash "$HOOK")"
check "off switch prints nothing" '[[ -z "$out" ]]'

# A lookup that could not run says so in a POP repository and stays silent elsewhere.
mkdir -p "$TMP/pop" "$TMP/other" "$TMP/slowbin"; git -C "$TMP/pop" init -q; git -C "$TMP/other" init -q
git -C "$TMP/pop" remote add origin https://github.com/popcre/example
git -C "$TMP/other" remote add origin https://github.com/someone/example
line='does not mean no rule exists'
out="$(cd "$TMP/pop" && printf '{}' | KB_RC=1 PATH="$TMP/bin:$PATH" bash "$HOOK")"
check "a crash is reported in a POP repository" '[[ "$out" == *"$line"* ]]'
out="$(cd "$TMP/other" && printf '{}' | KB_RC=1 PATH="$TMP/bin:$PATH" bash "$HOOK")"
check "a crash stays silent elsewhere" '[[ "$out" != *"$line"* ]]'
out="$(cd "$TMP/pop" && printf '{}' | PATH="$TMP/bin:$PATH" bash "$HOOK")"
check "a normal lookup adds no failure line" '[[ "$out" != *"$line"* ]]'
printf '#!/usr/bin/env bash\nexec sleep 20\n' > "$TMP/slowbin/ai-kb"; chmod +x "$TMP/slowbin/ai-kb"
out="$(cd "$TMP/pop" && printf '{}' | AI_KB_HOOK_TIMEOUT=1 PATH="$TMP/slowbin:$PATH" bash "$HOOK")"; rc=$?
check "a timeout is reported and never blocks" '[[ "$out" == *"$line"* && $rc == 0 ]]'
bare="$(dirname "$(command -v git)"):/usr/bin:/bin"
if ! PATH="$bare" command -v ai-kb >/dev/null; then
  out="$(cd "$TMP/pop" && printf '{}' | PATH="$bare" bash "$HOOK")"
  check "a missing ai-kb is reported in a POP repository" '[[ "$out" == *"$line"* ]]'
fi

for client in claude codex; do
  home="$TMP/$client"; mkdir -p "$home"
  count=2; [[ $client == codex ]] && count=3
  file="$home/settings.json"; [[ $client == codex ]] && file="$home/hooks.json"
  printf '%s' '{"keep":1,"hooks":{"UserPromptSubmit":[{"hooks":[{"type":"command","command":"other"}]}],"Stop":[{"hooks":[]}]}}' > "$file"
  cp "$file" "$TMP/original"
  bash "$INSTALL" --client $client --client-home "$home" > "$TMP/out"; rc=$?
  check "$client install succeeds" '[[ $rc == 0 ]]'
  check "$client keeps other settings and hooks" 'jq -e ".keep == 1 and .hooks.Stop and ([.hooks.UserPromptSubmit[].hooks[].command] | index(\"other\") != null and length == $count)" "$file" >/dev/null'
  check "$client backs up the original" 'cmp -s "$TMP/original" "$file.aidevops.bak"'
  bash "$INSTALL" --client $client --client-home "$home" >/dev/null
  check "$client install is idempotent" 'jq -e "[.hooks.UserPromptSubmit[].hooks[]] | length == $count" "$file" >/dev/null'
  check "$client check passes" 'bash "$INSTALL" --check --client $client --client-home "$home" >/dev/null'
  jq '(.hooks.UserPromptSubmit[].hooks[] | select(.command | contains("knowledge-hook")) | .command) |= . + " --old"' "$file" > "$file.n" && mv "$file.n" "$file"
  check "$client drift is detected" '! bash "$INSTALL" --check --client $client --client-home "$home" >/dev/null'
  bash "$INSTALL" --client $client --client-home "$home" >/dev/null
  check "$client drift is repaired in place" 'jq -e "[.hooks.UserPromptSubmit[].hooks[]] | length == $count" "$file" >/dev/null && bash "$INSTALL" --check --client $client --client-home "$home" >/dev/null'
  bash "$INSTALL" --remove --client $client --client-home "$home" >/dev/null
  check "$client remove restores the original" '[[ "$(jq -S . "$file")" == "$(jq -S . "$TMP/original")" ]]'
  printf '{broken' > "$file"
  check "$client refuses broken settings" '! bash "$INSTALL" --client $client --client-home "$home" >/dev/null 2>&1 && [[ "$(cat "$file")" == "{broken" ]]'
done
mkdir -p "$TMP/fresh"
bash "$INSTALL" --client codex --client-home "$TMP/fresh" > "$TMP/out"
check "codex reports that trust is still needed" 'grep -q "until its owner trusts it" "$TMP/out"'
check "codex registers delivery checks at prompt, tool use and Stop" 'jq -e "[.hooks.UserPromptSubmit[], .hooks.Stop[], .hooks.PostToolUse[] | .hooks[].command | select(contains(\"delivery-hook\") and endswith(\" --delivery-only\"))] | length == 3" "$TMP/fresh/hooks.json" >/dev/null'
check "codex delivery hook blocks an unmarked action" 'printf "%s" "{\"hook_event_name\":\"Stop\",\"session_id\":\"s\",\"turn_id\":\"t\",\"last_assistant_message\":\"create|SP001|tabletop\"}" | bash "$HOME/.config/ai-devops/delivery-hook" --delivery-only >/dev/null 2>&1; [[ $? == 2 ]]'
codex_event() {
  jq -nc --arg event "$1" '{hook_event_name:$event,session_id:"direct",prompt:"Draft a staff message",last_assistant_message:"Inventory"} | if $event == "Stop" then .turn_id = "t" else . end' |
    bash "$HOME/.config/ai-devops/delivery-hook" --delivery-only >/dev/null 2>&1
}
check "codex checks a staff reply without tool use" 'codex_event UserPromptSubmit && codex_event Stop; [[ $? == 2 ]]'
for client in claude codex; do
  file="$TMP/pre-$client/settings.json"; [[ $client == codex ]] && file="$TMP/pre-$client/hooks.json"
  bash "$INSTALL" --client $client --client-home "$TMP/pre-$client" >/dev/null
  check "$client registers one delivery check before tools" 'jq -e "[.hooks.PreToolUse[] | select(.hooks[].command | endswith(\" --before-tool\"))] | length == 1" "$file" >/dev/null'
  matcher="$(jq -r '.hooks.PreToolUse[0].matcher' "$file" | tr -d '\r')"
  for tool in Write Edit apply_patch mcp__teams__send_message mcp__a-1__teams_send_chat_message mcp__d__put_file mcp__s__update_values; do
    check "$client checks $tool" '[[ "$tool" =~ $matcher ]]'
  done
  for tool in Read Bash WriteNotes mcp__teams__read_messages mcp__d__search; do
    check "$client leaves $tool alone" '[[ ! "$tool" =~ $matcher ]]'
  done
  jq 'del(.hooks.PreToolUse)' "$file" > "$file.n" && mv "$file.n" "$file"
  check "$client missing delivery check is reported" '! bash "$INSTALL" --check --client $client --client-home "$TMP/pre-$client" >/dev/null'
done
display='[.hooks.MessageDisplay[]?.hooks[] | select((.command | endswith(" --display")) and .timeout == 10)] | length'
file="$TMP/chat/settings.json"
bash "$INSTALL" --client claude --client-home "$TMP/chat" >/dev/null
bash "$INSTALL" --client claude --client-home "$TMP/chat" >/dev/null
check "claude registers one chat text check" '[[ "$(jq "$display" "$file" | tr -d "\r")" == 1 ]]'
check "codex registers no chat text check" '[[ "$(jq "$display" "$TMP/pre-codex/hooks.json" | tr -d "\r")" == 0 ]]'
jq 'del(.hooks.MessageDisplay)' "$file" > "$file.n" && mv "$file.n" "$file"
check "claude missing chat text check is reported" '! bash "$INSTALL" --check --client claude --client-home "$TMP/chat" >/dev/null'
bash "$INSTALL" --client claude --client-home "$TMP/chat" >/dev/null
bash "$INSTALL" --remove --client claude --client-home "$TMP/chat" >/dev/null
check "claude remove clears the chat text check" '[[ "$(jq "$display" "$file" | tr -d "\r")" == 0 ]]'
agy="$TMP/agy/hooks.json"; mkdir -p "$TMP/agy"
printf '%s' '{"ai-devops-completion-check":{"enabled":true,"Stop":[]}}' > "$agy"; cp "$agy" "$TMP/original"
bash "$INSTALL" --client antigravity --client-home "$TMP/agy" >/dev/null
check "antigravity registers beside the Stop entry" 'jq -e ".[\"ai-devops-completion-check\"].enabled and (.[\"ai-devops-delivery-check\"].PreToolUse[0].hooks[0].command | endswith(\" --before-tool json\"))" "$agy" >/dev/null'
check "antigravity check passes" 'bash "$INSTALL" --check --client antigravity --client-home "$TMP/agy" >/dev/null'
bash "$INSTALL" --remove --client antigravity --client-home "$TMP/agy" >/dev/null
check "antigravity remove restores the original" '[[ "$(jq -S . "$agy")" == "$(jq -S . "$TMP/original")" ]]'
check "antigravity missing registration is reported" '! bash "$INSTALL" --check --client antigravity --client-home "$TMP/agy" >/dev/null'
check "codex keeps its trusted delivery commands unchanged" 'jq -e "[.hooks.UserPromptSubmit[], .hooks.PostToolUse[], .hooks.Stop[] | .hooks[].command | select(contains(\"--before-tool\"))] | length == 0" "$TMP/pre-codex/hooks.json" >/dev/null'
check "codex trust is never written" '[[ ! -e "$TMP/fresh/config.toml" ]] && ! grep -rq trusted_hash "$TMP/fresh"'

echo "passed=$pass failed=$fail"
[[ $fail == 0 ]]

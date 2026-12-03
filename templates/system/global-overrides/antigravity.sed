s/(Codex edition)$/(Google Antigravity edition)/
s/`Posted by Codex chat/`Posted by Antigravity chat/
s/name>" (<short id>) on <machine>` — omit the name when the app has none\./name>" on <machine>` — fall back to `(<short id>)` when the app has none./
s/of a UUID\. `ai-gh-signature` builds the line from `\$CODEX_THREAD_ID`\./of a UUID (used only when untitled). `ai-gh-signature` builds the line from `$ANTIGRAVITY_CONVERSATION_ID` or `$AGY_CONVERSATION_ID`./

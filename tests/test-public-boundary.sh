#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
git init -q -b main "$TMP/repo"
git -C "$TMP/repo" config user.name test; git -C "$TMP/repo" config user.email test@example.invalid
printf 'safe\n' > "$TMP/repo/README.md"; git -C "$TMP/repo" add README.md; git -C "$TMP/repo" commit -qm safe
bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null || { echo 'FAIL: safe fixture rejected'; exit 1; }
mkdir -p "$TMP/repo/claude_chats"; printf '{}\n' > "$TMP/repo/claude_chats/session.jsonl"; git -C "$TMP/repo" add -f claude_chats/session.jsonl
if bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null 2>&1; then echo 'FAIL: seeded transcript fixture passed'; exit 1; fi
git -C "$TMP/repo" reset -q HEAD claude_chats/session.jsonl; rm -rf "$TMP/repo/claude_chats"
printf 'ops%s\n' _ABCDEFGHIJKLMNOPQRSTUVWXYZ123456 > "$TMP/repo/leak.txt"; git -C "$TMP/repo" add leak.txt
(cd "$TMP/repo" && bash "$ROOT/bin/ai-public-boundary-check" -- README.md) >/dev/null || { echo 'FAIL: rootless scope rejected safe file'; exit 1; }
if (cd "$TMP/repo" && bash "$ROOT/bin/ai-public-boundary-check" -- leak.txt) >/dev/null 2>&1; then echo 'FAIL: rootless scope missed credential'; exit 1; fi
if bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null 2>&1; then echo 'FAIL: seeded credential fixture passed'; exit 1; fi
git -C "$TMP/repo" reset -q HEAD leak.txt; rm -f "$TMP/repo/leak.txt"
printf 'HostName 100.90.80.70\n' > "$TMP/repo/topology.txt"; git -C "$TMP/repo" add topology.txt
if bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null 2>&1; then echo 'FAIL: seeded topology fixture passed'; exit 1; fi
git -C "$TMP/repo" reset -q HEAD topology.txt; rm -f "$TMP/repo/topology.txt"
printf 'subjectAltName=DNS:hetz.example-tailnet.ts.net\n' > "$TMP/repo/tailnet.txt"; git -C "$TMP/repo" add tailnet.txt
if bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null 2>&1; then echo 'FAIL: seeded tailnet hostname fixture passed'; exit 1; fi
git -C "$TMP/repo" reset -q HEAD tailnet.txt; rm -f "$TMP/repo/tailnet.txt"
printf 'Tailscale cannot issue ts.net certs here.\n' > "$TMP/repo/prose.txt"; git -C "$TMP/repo" add prose.txt
bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null || { echo 'FAIL: bare ts.net prose rejected'; exit 1; }
git -C "$TMP/repo" reset -q HEAD prose.txt; rm -f "$TMP/repo/prose.txt"
printf 'The suffix is .ts.net\n' > "$TMP/repo/host.example.ts.net"; git -C "$TMP/repo" add host.example.ts.net
bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null || { echo 'FAIL: filename treated as hostname content'; exit 1; }
git -C "$TMP/repo" reset -q HEAD host.example.ts.net; rm -f "$TMP/repo/host.example.ts.net"
printf 'project-ref abcdefghijklmnopqrst\n' > "$TMP/repo/project.txt"; git -C "$TMP/repo" add project.txt
if bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null 2>&1; then echo 'FAIL: seeded project identifier fixture passed'; exit 1; fi
git -C "$TMP/repo" reset -q HEAD project.txt; rm -f "$TMP/repo/project.txt"

# The project-shaped rule is a bare 20-lowercase-letter shape, so ordinary long
# English words trip it. The escape hatch is a reviewed allowlist, never a wider
# pattern. These three cases pin that bargain: the allowlist clears a real word,
# it cannot launder an identifier sharing the line, and the failure names the
# file and line it found (the old message named neither, which cost a session
# twenty minutes of bisecting a documentation-only change).
mkdir -p "$TMP/repo/tools"; cp "$ROOT/tools/public-boundary-allowlist.txt" "$TMP/repo/tools/"
git -C "$TMP/repo" add tools/public-boundary-allowlist.txt
printf 'the word indistinguishability is ordinary English
' > "$TMP/repo/word.md"; git -C "$TMP/repo" add word.md
bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null 2>&1 || { echo 'FAIL: allowlisted English word rejected'; exit 1; }
printf 'indistinguishability abcdefghijklmnopqrst
' > "$TMP/repo/word.md"; git -C "$TMP/repo" add word.md
if bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null 2>&1; then echo 'FAIL: allowlisted word laundered a real identifier on the same line'; exit 1; fi
DIAG="$(bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" 2>&1 || true)"
printf '%s' "$DIAG" | grep -q 'word.md:1:' || { echo 'FAIL: boundary failure does not name the offending file and line'; exit 1; }
printf '%s' "$DIAG" | grep -q 'public-boundary-allowlist.txt' || { echo 'FAIL: boundary failure does not say how to clear a false positive'; exit 1; }
git -C "$TMP/repo" reset -q HEAD word.md tools/public-boundary-allowlist.txt; rm -rf "$TMP/repo/word.md" "$TMP/repo/tools"
mkdir -p "$TMP/repo/.ai/scratch"; printf '{}\n' > "$TMP/repo/.ai/scratch/issue.json"; git -C "$TMP/repo" add -f .ai/scratch/issue.json
if bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null 2>&1; then echo 'FAIL: seeded AI artifact fixture passed'; exit 1; fi
git -C "$TMP/repo" reset -q HEAD .ai/scratch/issue.json; rm -rf "$TMP/repo/.ai/scratch"
# .ai/reviewer-issues/ is an intentional publish (PR #1626) and must pass.
mkdir -p "$TMP/repo/.ai/reviewer-issues"; printf '{}\n' > "$TMP/repo/.ai/reviewer-issues/issue.json"; git -C "$TMP/repo" add -f .ai/reviewer-issues/issue.json
bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null 2>&1 || { echo 'FAIL: reviewer-issues publish path rejected'; exit 1; }
# Secret-bearing names and extensions must fail even under the publish path.
for f in leak.env leak.env.production leak.pem leak.key auth.json credentials.json id_rsa id_ed25519 token.txt secret.txt private.key TOKEN.txt Secret.json .env.local; do
  printf 'x\n' > "$TMP/repo/.ai/reviewer-issues/$f"; git -C "$TMP/repo" add -f ".ai/reviewer-issues/$f"
  if bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null 2>&1; then echo "FAIL: reviewer-issues $f fixture passed"; exit 1; fi
  git -C "$TMP/repo" reset -q HEAD ".ai/reviewer-issues/$f"; rm -f "$TMP/repo/.ai/reviewer-issues/$f"
done
# Directory-case variants must also fail (.AI/, .Ai/, .aI/ bypass a .ai/ match).
for dir in ".ai/reviewer-issues" ".AI/reviewer-issues" ".Ai/reviewer-issues" ".aI/reviewer-issues"; do
  mkdir -p "$TMP/repo/$dir"; printf 'x\n' > "$TMP/repo/$dir/secret.txt"; git -C "$TMP/repo" add -f "$dir/secret.txt"
  if bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null 2>&1; then echo "FAIL: $dir/secret.txt fixture passed"; exit 1; fi
  git -C "$TMP/repo" reset -q HEAD "$dir/secret.txt"; rm -rf "$TMP/repo/$dir"
done
git -C "$TMP/repo" reset -q HEAD .ai/reviewer-issues/issue.json; rm -rf "$TMP/repo/.ai/reviewer-issues"
# Case-insensitive Windows checkouts normalize the case-variant adds above into
# one index entry that a case-sensitive path reset never removes; the ghost
# entry then fails the next full-repo assertion. Unstage everything; later
# blocks re-add exactly what they need.
git -C "$TMP/repo" reset -q

# A repository may declare intentional evidence publishes in
# tools/public-boundary-path-allowlist.txt (popcre/shared-db#5826): matching
# paths stop tripping the path-classification rules while every content-level
# check and the universal secret-type rules still apply. A directory entry
# ends in "/"; any other entry is an exact path.
mkdir -p "$TMP/repo/.ai/reviews" "$TMP/repo/tools"
printf '# Intentional governed-review evidence (popcre/shared-db#5826).\n.ai/reviews/\n.ai/brief-1818-codex.md\n' > "$TMP/repo/tools/public-boundary-path-allowlist.txt"
git -C "$TMP/repo" add tools/public-boundary-path-allowlist.txt
printf 'report\n' > "$TMP/repo/.ai/reviews/glm.md"; git -C "$TMP/repo" add -f .ai/reviews/glm.md
printf 'brief\n' > "$TMP/repo/.ai/brief-1818-codex.md"; git -C "$TMP/repo" add -f .ai/brief-1818-codex.md
bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null 2>&1 || { echo 'FAIL: path-allowlisted evidence paths rejected'; exit 1; }
# An unlisted sibling path is NOT exempt.
printf 'x\n' > "$TMP/repo/.ai/brief-2-codex.md"; git -C "$TMP/repo" add -f .ai/brief-2-codex.md
if bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null 2>&1; then echo 'FAIL: exact-path allowlist entry exempted an unlisted sibling'; exit 1; fi
git -C "$TMP/repo" reset -q HEAD .ai/brief-2-codex.md; rm -f "$TMP/repo/.ai/brief-2-codex.md"
# Content checks still apply under an exempt path: an identifier still fails
# and the failure still names the file and line.
printf 'project-ref abcdefghijklmnopqrst\n' > "$TMP/repo/.ai/reviews/leak.md"; git -C "$TMP/repo" add -f .ai/reviews/leak.md
if bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null 2>&1; then echo 'FAIL: path allowlist laundered a project identifier'; exit 1; fi
DIAG="$(bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" 2>&1 || true)"
printf '%s' "$DIAG" | grep -q '.ai/reviews/leak.md:1:' || { echo 'FAIL: identifier failure under exempt path does not name file and line'; exit 1; }
# The word allowlist is still honored inside exempt paths.
cp "$ROOT/tools/public-boundary-allowlist.txt" "$TMP/repo/tools/public-boundary-allowlist.txt"
git -C "$TMP/repo" add tools/public-boundary-allowlist.txt
printf 'the word indistinguishability is ordinary English\n' > "$TMP/repo/.ai/reviews/leak.md"
bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null 2>&1 || { echo 'FAIL: word allowlist not honored under path-exempt evidence'; exit 1; }
# Secret-bearing file types still fail under an exempt path.
printf 'x\n' > "$TMP/repo/.ai/reviews/leak.key"; git -C "$TMP/repo" add -f .ai/reviews/leak.key
if bash "$ROOT/bin/ai-public-boundary-check" "$TMP/repo" >/dev/null 2>&1; then echo 'FAIL: secret-bearing file type passed under path allowlist'; exit 1; fi
git -C "$TMP/repo" reset -q HEAD; rm -rf "$TMP/repo/.ai" "$TMP/repo/tools"

# --- shared credential formats and failed scans (#3981) -----------------------
# Every case below only reads the fixture repository, so cases run side by side
# (six at a time) and each leaves its verdict in a file.
CASES="$TMP/cases"; mkdir -p "$CASES" "$TMP/repo/keys"
awk -f "$ROOT/tests/credential_samples.awk" "$ROOT/tests/credential-samples.tsv" > "$TMP/samples"
[ -s "$TMP/samples" ] || { echo 'FAIL: no credential samples were generated'; exit 1; }
number=0
while IFS=$'\t' read -r kind sample; do
  number=$((number + 1))
  printf 'value: %s\n' "$sample" > "$TMP/repo/keys/$kind.$number.txt"
done < "$TMP/samples"
# A format without a sample is a format nobody proved.
while IFS=$'\t' read -r kind _; do
  case "$kind" in ''|'#'*) continue ;; esac
  compgen -G "$TMP/repo/keys/$kind.*.txt" >/dev/null || { echo "FAIL: no sample for credential kind $kind"; exit 1; }
done < "$ROOT/config/credential-patterns.tsv"
openrouter="$(awk -F'\t' '$1 == "openrouter" { print $2; exit }' "$TMP/samples")"
{ printf 'PNG\0\001\002'; printf '%s' "$openrouter"; printf '\0\003\n'; } > "$TMP/repo/keys/binary.bin"
{ head -c 200000 /dev/zero | tr '\0' 'x'; printf ' %s\n' "$openrouter"; } > "$TMP/repo/keys/longline.min.js"
git -C "$TMP/repo" add -f keys

verdict() { # name, expected (pass|fail), wanted message, command...
  local name="$1" expected="$2" message="$3" out rc=0; shift 3
  out="$("$@" 2>&1)" || rc=$?
  if [ "$expected" = pass ]; then
    [ "$rc" -eq 0 ] || { echo "$name: refused: $out" > "$CASES/$name.bad"; return 0; }
  else
    [ "$rc" -ne 0 ] || { echo "$name: passed" > "$CASES/$name.bad"; return 0; }
    [[ "$out" == *"$message"* ]] || { echo "$name: failed without '$message': $out" > "$CASES/$name.bad"; return 0; }
  fi
  : > "$CASES/$name.ok"
}
started=0
case_run() {
  started=$((started + 1))
  while [ "$(jobs -rp | wc -l)" -ge 6 ]; do wait -n || true; done
  verdict "$@" &
}
check="$ROOT/bin/ai-public-boundary-check"
# rejects_hyphenated_ai_keys, rejects_provider_keys, rejects_key_in_binary,
# accepts_near_misses: each file on its own, so no format hides behind another.
for file in "$TMP"/repo/keys/*; do
  base="${file##*/}"
  case "$base" in
    near.*) case_run "accepts_near_misses.$base" pass '' bash "$check" "$TMP/repo" -- "keys/$base" ;;
    *) case_run "rejects.$base" fail 'credential-shaped tracked content found' bash "$check" "$TMP/repo" -- "keys/$base" ;;
  esac
done
# fails_when_scan_errors: the repository is readable and clean; one stage at a
# time exits 2 through a stand-in found first on PATH.
SHIM="$TMP/shim"; mkdir -p "$SHIM"
for tool in git grep awk; do
  real="$(command -v "$tool")"
  cat > "$SHIM/$tool" <<SHIM_EOF
#!$BASH
if [ "\$BREAK_TOOL" = $tool ] && [[ " \$* " == *"\$BREAK_MATCH"* ]]; then exit 2; fi
exec "$real" "\$@"
SHIM_EOF
  chmod +x "$SHIM/$tool"
done
broken() { # tool, argument text that identifies the stage
  BREAK_TOOL="$1" BREAK_MATCH="$2" PATH="$SHIM:$PATH" bash "$check" "$TMP/repo" -- README.md
}
case_run fails_when_scan_errors.none pass '' broken none none
case_run fails_when_scan_errors.list fail 'tracked file list scan could not run' broken git ' ls-files '
case_run fails_when_scan_errors.credential fail 'credential scan could not run' broken git ' -alE '
case_run fails_when_scan_errors.network fail 'private network scan could not run' broken git ' -anE (100'
case_run fails_when_scan_errors.network-filter fail 'private network scan could not run' broken grep ' -vE 100'
case_run fails_when_scan_errors.tailnet fail 'tailnet hostname scan could not run' broken git ' -F .ts.net'
case_run fails_when_scan_errors.tailnet-filter fail 'tailnet hostname scan could not run' broken grep ' -aE '
case_run fails_when_scan_errors.endpoint fail 'endpoint address scan could not run' broken git ' -anE (HostName'
case_run fails_when_scan_errors.endpoint-filter fail 'endpoint address scan could not run' broken grep ' -vF '
case_run fails_when_scan_errors.project fail 'project identifier scan could not run' broken git ' -anE (^|[^a-z])[a-z]{20}'
case_run fails_when_scan_errors.project-filter fail 'project identifier scan could not run' broken awk ' allow='
# fails_without_patterns: a copy of the tool with a missing, empty or malformed list.
for state in missing empty comments malformed; do
  copy="$TMP/tool-$state"; mkdir -p "$copy/bin" "$copy/tools" "$copy/config"
  cp "$check" "$copy/bin/"; cp "$ROOT/tools/credential-patterns.awk" "$ROOT/tools/public-boundary-version-spans.py" "$copy/tools/"
  case "$state" in
    empty) : > "$copy/config/credential-patterns.tsv" ;;
    comments) printf '# nothing\n\n' > "$copy/config/credential-patterns.tsv" ;;
    malformed) printf 'good\tabc\nno-tab-here\n' > "$copy/config/credential-patterns.tsv" ;;
  esac
  case_run "fails_without_patterns.$state" fail 'credential pattern file scan could not run' bash "$copy/bin/ai-public-boundary-check" "$TMP/repo" -- README.md
done
wait
if compgen -G "$CASES/*.bad" >/dev/null; then sed 's/^/FAIL: /' "$CASES"/*.bad; exit 1; fi
finished="$(find "$CASES" -name '*.ok' | wc -l)"
[ "$finished" -eq "$started" ] || { echo "FAIL: only $finished of $started credential and failed-scan cases finished"; exit 1; }
git -C "$TMP/repo" reset -q; rm -rf "$TMP/repo/keys"

# Native Windows Python can resolve the WSL launcher before Git Bash on PATH.
fixture_bash="$BASH"
if command -v cygpath >/dev/null 2>&1; then
  fixture_bash="$(cygpath -w "$fixture_bash")"
fi
AI_TEST_BASH="$fixture_bash" python3 "$ROOT/tests/test-public-boundary-versions.py"
bash "$ROOT/bin/ai-public-boundary-check" "$ROOT" >/dev/null || { echo 'FAIL: current repository violates public boundary'; exit 1; }
echo 'PASS: seeded transcript, AI artifact, credential, topology, tailnet hostname, and project violations fail the public boundary gate; .ai/reviewer-issues packages pass without laundering secrets; the allowlist clears words without laundering identifiers; path-allowlisted evidence publishes pass without laundering identifiers or secret types'

---
summary: Plan for five fixes from the Raven-1 audit (transcript uploads, chained push guard, GraphQL poll guard, Windows state dir, bake-off log; #4335).
kind: plan
status: open
read-when: Implementing, reviewing, or tracking popcre/ai-devops#4335 (transcript upload fixes, chained-push STOP guard, GraphQL PR poll guard, Windows task-gates state dir, or exploratory Raven-1 bake-off record)
---

# IMPLEMENTATION PLAN — Raven-1 trajectory audit remediation (2027-01-01)

**Tracking issue:** [popcre/ai-devops#4335](https://github.com/popcre/ai-devops/issues/4335)
**Handoff registration:** [`HANDOFF.d/2027-01-01T1800Z-edge-dev-antigravity-raven-audit-remediation.md`](HANDOFF.d/2027-01-01T1800Z-edge-dev-antigravity-raven-audit-remediation.md)
**Related open issue (do not duplicate):** [popcre/ai-devops#4169](https://github.com/popcre/ai-devops/issues/4169) (`edge-dev4` 8 AM transcript-store publish miss)
**Second-opinion review:** Reviewed 2027-01-01 by Codex (`raven-plan-review`, after two GLM-5.4 timeouts at 1200s and 300s); all five Blocking findings applied below.

## STATUS (read first; do not re-plan)

**Where a fresh session starts:** Step 1 (Phase A). All steps are open on `origin/main` base `c17fdad8`.

| Step | Workstream | Scope | Mark | State | Date | Evidence |
|---|---|---|---|---|---|---|
| 1 | Fix Windows Dropbox discovery in `bin/ai-transcript-upload.ps1` | Phase A | `helper-ok` | ⬜ open | 2027-01-01 | — |
| 2 | Emit `.upload-last.txt` from `bin/ai-transcripts-to-dropbox-hetz` | Phase A | `helper-ok` | ⬜ open | 2027-01-01 | — |
| 3 | Retire `edge-dev3` cleanly & parse `self_update=failed` in `tools/transcript_store/build.py` | Phase A | `helper-ok` | ⬜ open | 2027-01-01 | — |
| 4 | Log exploratory `raven-1` audit in `docs/bake-offs/` and refresh `docs/INDEX.md` | Phase A | `helper-ok` | ⬜ open | 2027-01-01 | — |
| 5 | Block chained `git push` after a `STOP`/safety checker + add managed `hooks/pre-push` outgoing-commit boundary check | Phase B | `lead-only` | ⬜ open | 2027-01-01 | — |
| 6 | Extend `bin/ai-pr-poll-guard-hook` to block GraphQL PR-state polling loops | Phase B | `lead-only` | ⬜ open | 2027-01-01 | — |
| 7 | Align Windows `STATE_DIR` with `USERPROFILE` on drive/profile drift in `bin/ai-task-gates` | Phase B | `lead-only` | ⬜ open | 2027-01-01 | — |
| 8 | Fleet install (Windows + Ubuntu/WSL) and same-day manual live proof on `#4335` (plus `#4169` check) | Phase C | `lead-only` | ⬜ open | 2027-01-01 | — |

**Build order:** Steps 1–4 (Phase A, independent PRs or one transcript-pipeline PR for Steps 1–3 + one prose PR for Step 4) → context cut point → Steps 5–7 (Phase B, reviewer-safety PRs) → Step 8 (Phase C, fleet install + immediate manual live verification).

---

## 1. The ultimate goal — what we are actually trying to achieve

Albert owns POP Creations and runs AI coding sessions across multiple Windows and Ubuntu computers every day. When this plan is finished:

1. Every active computer's daily AI transcript upload lands cleanly in Dropbox and reports accurate health — `edge-dev` stops silently failing after moving Dropbox to the `D:` drive, `hetz` stops triggering a false broken-upload alarm, and erased `edge-dev3` is treated as a completed historical archive instead of a broken computer.
2. An AI session can no longer accidentally push unsafe or unverified documents to public GitHub by chaining `git push` with `;` or `|| true` after a safety checker says `STOP`.
3. Hand-written GraphQL pull-request polling loops are stopped before they burn GitHub API quota, just like `gh pr` and `gh run` loops already are.
4. Windows computers where the user's Bash `$HOME` differs from their Windows profile (such as `ahazan2` on `al8960ofc`) stop hitting `ai-task-gates` state-directory path and permission errors.
5. Our exploratory 61-session `raven-1` evaluation is durably recorded in the repository's bake-off register so future sessions do not repeat it blindly.

**If any step below conflicts with this goal, the goal wins — stop and flag it on #4335.**

---

## 2. What this application is

- **Repository:** `popcre/ai-devops` (`https://github.com/popcre/ai-devops`), Albert's **public** multi-model AI DevOps toolkit (`bin/` CLI wrappers and hooks, `tools/` Python libraries, `hooks/` managed Git hooks, `config/` policies, `templates/` globals, `skills/`, `docs/`, and `tests/`).
- **Protected branch & landing flow:** `main` is protected with a merge queue. Never push directly to `main`; work in an isolated linked worktree on a feature branch, open a PR, and merge through the merge queue (never `--admin` or `--squash`).
- **Stack:** Bash (Ubuntu + Git Bash on Windows), PowerShell 5.1 & 7 (Windows), Python 3.10+ (stdlib only for `tools/transcript_store/` and hook parsers), `jq`, Git, `rclone` (on `hetz`).
- **Where it runs (active hosts):**
  - Ubuntu: `hetz` (server; installed via candidate worktree + `update.sh`, transcript upload via `bin/ai-transcripts-to-dropbox-hetz --install`).
  - Windows: `edge-dev`, `edge-dev4` (plus WSL Ubuntu on `edge-dev4`, which runs the single transcript-store writer `ai-transcript-store.service` and CI runners), `al8960ofc` (SSH alias `4837`, user `IML\ahazan2`), `916-alien` (SSH alias `916`).
  - Retired / excluded: `edge-dev3` was erased 2026-12-06 and replaced by `edge-dev4`; `t16` does almost no dev work; `edge-alien`, `edge-runn-envy`, `edge-runn-xps` are networking/runner-only and must never have `ai-devops` installed.

---

## 3. What triggered this work

An exploratory audit using `langchain/raven-1-20261208` across 61 recent multi-segment trajectories (December 22–31, 2026: 43 Claude, 11 Codex, 7 Antigravity) surfaced five recurring friction/safety categories. On January 1, 2027, an independent two-engine cross-check against `popcre/ai-devops` at `c17fdad8`, live GitHub issues, and live `edge-dev` + Dropbox state separated already-solved items (`#4192` session-waste fixes installed Dec 30, `#4286` GLM key-login installed Dec 30, `#4169` tracking `edge-dev4`'s publish lag) from **five concrete net-new gaps**:

1. **Live repro on `edge-dev` (2027-01-01):** `Get-ScheduledTaskInfo -TaskName 'AiDevOps-TranscriptUpload'` showed `LastRunTime: 1/1/2027 5:30:01 AM`, `LastTaskResult: 1`, and `%LOCALAPPDATA%\ai-devops\transcript-upload.log` stopped at `2026-12-28 05:30:36 EST`. `%LOCALAPPDATA%\Dropbox\info.json` still lists `"path": "C:\\Users\\ahazan\\Dropbox"`, where `ai\chat_transcripts` is `False`, while `D:\Dropbox\ai\chat_transcripts` is `True`.
2. **Live repro on Dropbox (2027-01-01):** `ai-transcript-query --stats` reports `hetz` and `edge-dev3` as `UPLOAD-BROKEN: last upload over 2 days old`. Yet `D:\Dropbox\ai\chat_transcripts\hetz` has 1,642 `.jsonl` files with newest mtime `2026-12-31 15:34:40` (vs 1,618 in the store), while `hetz/.upload-last.txt` is frozen at `2026-12-06 15:06:19 EST` (the day `edge-dev3` was erased). `edge-dev3/.upload-last.txt` is likewise frozen at `2026-12-06 15:29:40 EST`.
3. **Code-confirmed gap:** `bin/ai-pr-poll-guard-hook` blocks `git push --force` and `gh pr`/`gh run` loops, but does not block `; git push` / `|| true; git push` chained after a safety checker printing `STOP`, and has no `gh api graphql` / `ai-gh api graphql` PR-polling matcher.
4. **Code-confirmed gap:** `bin/ai-task-gates:45` defaults `STATE_DIR` to Bash `$HOME/.local/state/ai-devops/task-gates` even when Windows Git Bash `$HOME` points to a mapped network drive (`Z:`) or wrong user profile, whereas lines 1444–1470 validate against `$USERPROFILE`.
5. **Governance gap:** Owner ruling 2026-12-10 requires every model/tool evaluation to be logged in `docs/bake-offs/README.md`.

---

## 4. Scope — in and out

### In scope
- Fixing Windows Dropbox root discovery in `bin/ai-transcript-upload.ps1` and adding offline tests.
- Adding `.upload-last.txt` publication to `bin/ai-transcripts-to-dropbox-hetz` and updating `tests/test_hetz_transcript_transport.py`.
- Adding explicit retired-host handling (`edge-dev3` + `.archive-only` marker) and optional `self_update=failed` suffix parsing in `tools/transcript_store/build.py` + `tests/test_transcript_build.py`.
- Recording the exploratory `raven-1` evaluation in `docs/bake-offs/2027-01-01-raven-1-trajectory-audit.md` and `docs/bake-offs/README.md` (aggregate metrics only).
- Adding chained-push-after-safety-checker detection in `bin/ai-pr-poll-guard-hook` AND a managed `hooks/pre-push` boundary hook for `popcre/ai-devops` checkouts (installed via `bin/ai-install-post-merge-hook`).
- Adding GraphQL PR-state polling detection in `bin/ai-pr-poll-guard-hook` + tests in `tests/test-ai-pr-poll-guard-hook.sh`.
- Adding Windows `$USERPROFILE` drift fallback for `STATE_DIR` in `bin/ai-task-gates` + tests in `tests/test-ai-task-gates.sh`.
- Fleet installation and same-day manual live verification of all fixes, plus recording any `edge-dev4` upload-error findings directly on existing issue `#4169`.

### NOT in this plan (explicit out-of-scope)
- **NO `raven-1` integration into `tools/transcript_store/mine.py`, `bin/ai-transcript-store-run`, or any scheduled job.** Recurring OpenRouter use is pending Albert's policy decision (`Q50`).
- **NO widening of the 61-session `raven-1` audit** until these fixes land and `Q50` is answered.
- **NO rewriting or duplicating `#4169`** (the `edge-dev4` >25h build-hang investigation remains owned by `#4169`; Step 8 only verifies `build.py` install and checks the 3 Jan 1 upload errors to feed `#4169`).
- **NO broad `hooks/pre-push` rollout to the other 11 POP repositories** — Layer B installs into `popcre/ai-devops` checkouts only; Layer A (`bin/ai-pr-poll-guard-hook`) protects Claude Code across every repo.
- **NO changes to `bin/ai-completion-check-hook` delivery verification or proof-of-done rules** (already tuned in `#4237`, `#4256`, `#4328`, `#4331`).
- **NO changes to `bin/setup-machine.ps1` interactive prompts, M365 browser profiles, or Codex native `wait_agent`/Antigravity `manage_task` client internals** (outside toolkit hook surfaces).
- **NO shared-db, production app, or 1Password vault changes.**

---

## 5. Current state of the code (verified at `c17fdad8`)

| Area | File & lines | Exact current behavior |
|---|---|---|
| Windows transcript upload | `bin/ai-transcript-upload.ps1:41-46, 77, 160-169, 293-304` | `Find-DropboxRoot` reads only `%LOCALAPPDATA%\Dropbox\info.json` `.personal.path`, falls back to `%USERPROFILE%\Dropbox`, and never checks whether `ai\chat_transcripts` exists. When Dropbox moves to `D:\Dropbox` and `info.json` stays stale, line 169 exits `1` without writing `transcript-upload.log` or `.upload-last.txt`. |
| Reader Dropbox discovery (working reference) | `tools/transcript_store/reader.py:72-109` | Checks `%USERPROFILE%\.dropbox\info.json`, `%LOCALAPPDATA%\Dropbox\info.json`, `%APPDATA%\Dropbox\info.json` (`personal` + `business`), `%USERPROFILE%\Dropbox`, and `C:\Dropbox`–`H:\Dropbox`, returning the first root with the target subpath. |
| `hetz` rclone transport | `bin/ai-transcripts-to-dropbox-hetz:1-60` | Copies Claude, Codex, `session_index.jsonl`, exported ZCode sessions, and ZCode rollouts to `dropbox:ai/chat_transcripts/hetz/...` and logs `errors=$errors`. Never creates or uploads `.upload-last.txt`. |
| Store machine classifier & report parser | `tools/transcript_store/build.py:57-62, 410-482` | `UPLOAD_LINE_RX` (lines 61–62) anchors immediately after `errors=(\d+)\s*$`, rejecting `self_update=failed` appended by `bin/ai-transcript-upload:193` and `bin/ai-transcript-upload.ps1:154`. `classify_machine` (lines 427–451) only returns `archive-only` when `problem == "no upload report"`, so any retired host that still has `.upload-last.txt` (`edge-dev3`) stays `upload-broken` forever. `tests/test_transcript_build.py:678` unpacks `read_upload_report(p)` as a 3-tuple `(at, errors, problem)`. |
| PR/run poll & destructive guard | `bin/ai-pr-poll-guard-hook:40-476, 480-983` | Two embedded Python analyzers plus trailing regexes: `destructive_guard` (lines 40–475) checks `git reset --hard`, `checkout`, `restore`, `clean -f`, `push --force`, `rm -rf`; `run_poll_guard` (lines 480–915) parses `for`/`while`/`until`/`seq`/`sleep`/`bash -c`/`eval`/heredocs/piped-shells for `gh`/`ai-gh run view|list|watch`; lines 969–983 check `gh pr` / `ai-gh pr`. Does NOT track `;` vs `&&` between safety checkers and `git push`, and does NOT match `gh api graphql` / `ai-gh api graphql`. Installed on both Ubuntu and Windows (`bin/install-ai-devops-windows.ps1:1568`). |
| Managed Git hooks | `bin/ai-install-post-merge-hook:56-120`, `hooks/reference-transaction` | Installs/removes managed Git hooks in `$git_dir/hooks/` using exact `# ai-devops-managed:` markers, leaving foreign hooks untouched and preserving drifted managed hooks on `--remove`. No `hooks/pre-push` exists yet. |
| Task-gate state directory | `bin/ai-task-gates:45, 540-555, 1105-1123, 1444-1470` | Line 45 hardcodes `STATE_DIR="${AI_TASK_GATES_DIR:-$HOME/.local/state/ai-devops/task-gates}"`. Lines 1444–1470 already expect `USERPROFILE` as the canonical Windows home, and `bin/ai-adopt-globals:73-77` / `bin/ai-claude-permissions:57-61` resolve `USERPROFILE` via `cygpath -u`. Offline tests in `tests/test-ai-task-gates*.sh` set `AI_TASK_GATES_DIR="$TMP/state"` (and sometimes `HOME="$TMP/..."` without unsetting host `USERPROFILE`). |
| Bake-off register | `docs/bake-offs/README.md:1-48` | Current table of all `ai-devops` evaluations; no entry exists for `langchain/raven-1`. |

---

## 6. Key findings and root cause

1. **`edge-dev` upload break is stale `info.json`, not a dead scheduler.** Windows Task Scheduler still fires `AiDevOps-TranscriptUpload` daily at 5:30 AM, but `Find-DropboxRoot` trusts `%LOCALAPPDATA%\Dropbox\info.json` (`C:\Users\ahazan\Dropbox`) even when `C:\Users\ahazan\Dropbox\ai\chat_transcripts` does not exist and `D:\Dropbox\ai\chat_transcripts` does.
2. **`hetz` is actually uploading.** Live mtimes in `D:\Dropbox\ai\chat_transcripts\hetz` reach `2026-12-31 15:34:40` (1,642 files). The `UPLOAD-BROKEN` state is purely because `bin/ai-transcripts-to-dropbox-hetz` never publishes `.upload-last.txt`, leaving the dead `2026-12-06` file from the erased `edge-dev3` SSH pull.
3. **`edge-dev3` will alert forever without an explicit retired-host rule.** `classify_machine` requires `no upload report` to enter `archive-only`, and `record_machine_status` (line 468) always keeps any folder containing `.upload-last.txt`.
4. **Silent `self_update=failed` parser conflict.** Both uploaders append ` self_update=failed` on raw GitHub fetch failure, which breaks `UPLOAD_LINE_RX` (`errors=(\d+)\s*$`) and causes a transient GitHub fetch glitch to report `upload report unparseable`.
5. **Chained push after `STOP` happens because shell `;` ignores exit codes.** Every inspected checker (`ai-task-gates` exit 3, `ai-doc-safety` exit 1/2, `ai-public-boundary-check` exit 1, `ai-kb delivery` exit 1) already exits nonzero. A single-line command like `ai-doc-safety --changed origin/main; git push` or `ai-task-gates check --before ship || true; git push` bypasses the exit code. Because `ai-pr-poll-guard-hook` runs only in Claude Code, a managed `hooks/pre-push` hook in `popcre/ai-devops` is needed to fail closed across Codex, Antigravity, and terminal pushes too.
6. **Windows `USERPROFILE` override trap in tests.** As documented in `bin/ai-deepseek-agent:56`, Git Bash on Windows CI inherits the real host `USERPROFILE` while test fixtures override `HOME="$TMP/..."`. Blindly preferring `USERPROFILE` over `HOME` in `bin/ai-task-gates` would pollute the host state directory during tests.

---

## 7. Approaches considered and REJECTED, and why

1. **Auto-marking any host with a >30-day-old `.upload-last.txt` as `archive-only` — REJECTED.** That would silently mask a real active host whose uploader broke for a month. Retired hosts must be declared explicitly (constant + optional `.archive-only` marker file), while still reporting `ingest-lag` if `files_behind > 0`.
2. **Changing `read_upload_report()` return type from a 3-tuple to a 4-tuple — REJECTED.** Breaks existing callers and `tests/test_transcript_build.py:678` (`at, errors, problem = build.read_upload_report(p)`). Parse optional `self_update=failed` cleanly while preserving the 3-tuple contract (or expose a separate helper if needed).
3. **Editing `%LOCALAPPDATA%\Dropbox\info.json` from `ai-transcript-upload.ps1` — REJECTED.** Dropbox owns `info.json`; mutating it risks corrupting Dropbox client state. Candidate-probing with `ai\chat_transcripts` existence checks (matching `reader.py`) is read-only and survives any future drive move.
4. **Blocking every `gh api graphql` call inside any loop — REJECTED.** Legitimate scripts paginate or inspect distinct issues/PRs in a `for` loop without sleeping. Only block GraphQL queries that target PR/CI polling fields (`pullRequest`, `mergeQueue`, `statusCheckRollup`, `mergeStateStatus`, `checkSuites`, `checkRuns`) in a polling shape (`while`/`until`, `seq`, `sleep`, or fixed/unparameterized `for` reread).
5. **Blocking every `cmd1; git push` regardless of `cmd1` — REJECTED.** Legitimate commands like `git status; git push` or `echo pushing; git push` are harmless. Block only when `cmd1` invokes a recognized safety checker (`ai-task-gates`, `ai-doc-safety`, `ai-public-boundary-check`, `ai-kb delivery`) without an unbroken `&&` chain (or masks its failure with `|| true` / `|| :` / `|| echo`).
6. **Running `bin/ai-doc-safety` (including full link checker) inside `hooks/pre-push` — REJECTED.** Full Markdown link scans can be slow on large doc PRs and fail on legitimate WIP branch pushes. `hooks/pre-push` should run only fast, scoped `bin/ai-public-boundary-check -- <changed tracked files>` on the commits being pushed, preventing secret/topology/transcript leaks in <1s without blocking ordinary WIP pushes.
7. **Unconditionally preferring `$USERPROFILE` over `$HOME` in `bin/ai-task-gates` — REJECTED.** Breaks Git Bash tests that set `HOME="$TMP/..."` while inheriting host `USERPROFILE`. Only switch from `$HOME` to `USERPROFILE` when `$HOME` is unset, missing, a bare drive root (`/[A-Za-z]` such as `/z`), or a different `C:/Users/<other>` profile folder.
8. **Adding `langchain/raven-1` to `tools/transcript_store/mine.py` or `bin/ai-transcript-store-run` now — REJECTED.** Conflicts with the 2026-10-29 ScaleDown-only transcript-store ruling, the 2026-12-08 quality-before-adoption ruling, and unresolved OpenRouter privacy terms (`zdr: true` returned 404; tracked on `Q50`).

---

## 8. Design decisions already made (2027-01-01)

### LOCKED (do not relitigate)
- **L1 (2027-01-01):** `bin/ai-transcript-upload.ps1` keeps explicit `-DropboxRoot` authoritative; fallback probing runs only when `-DropboxRoot` is omitted.
- **L2 (2027-01-01):** `bin/ai-transcripts-to-dropbox-hetz` writes `.upload-last.txt` on EVERY run (even when `errors > 0`, recording the true `errors=$errors`) using New York time `TZ='EST5EDT,M3.2.0,M11.1.0' date '+%Y-%m-%d %H:%M:%S %Z'`, and increments `errors` if uploading `.upload-last.txt` fails.
- **L3 (2027-01-01):** Retired hosts in `tools/transcript_store/build.py` are explicit (`RETIRED_HOSTS = frozenset({"edge-dev3"})` plus any folder containing a `.archive-only` file) and STILL report `ingest-lag` if `files_behind > 0`.
- **L4 (2027-01-01):** `read_upload_report(path)` keeps its 3-tuple return signature `(at, errors, problem)` and accepts an optional trailing ` self_update=failed` without returning an unparseable error.
- **L5 (2027-01-01):** Chained-push guard in `bin/ai-pr-poll-guard-hook` stays active even when `~/.config/ai-devops/destructive-guard.off` is set, and fails open on internal/Python errors like the rest of the hook.
- **L6 (2027-01-01):** `hooks/pre-push` uses `# ai-devops-managed: public boundary pre-push guard`, is managed exclusively by `bin/ai-install-post-merge-hook` (leaving foreign `pre-push` hooks untouched and supporting `--only pre-push` removal so `reference-transaction` is never disturbed during rollback), fails closed if `bin/ai-public-boundary-check` is missing, and scans every outgoing commit's actual changed blobs (excluding only destination remote history — never relying on working-tree files alone).
- **L7 (2027-01-01):** `bin/ai-task-gates` never overrides explicit `AI_TASK_GATES_DIR` and never overrides a synthetic test `HOME` under `/tmp` / `$TMPDIR` or any non-profile directory that exists.
- **L8 (2027-01-01):** The `raven-1` bake-off record publishes aggregate counts only (zero transcript text, zero credentials, zero 1Password item names/keys) and never invents an evidence archive zip/SHA-256 that does not exist on disk.
- **L9 (2026-12-28 / 2026-12-30 owner rulings):** Verify immediately by manual runs on the affected hosts the same day; no multi-day soak windows or future-dated checks.

### OPEN (implementer's judgment within locked bounds)
- Whether Steps 1–3 land as one combined `code` PR or three small PRs (one combined PR is preferred if tests stay crisp and clean).
- Exact error wording in `bin/ai-pr-poll-guard-hook` for chained-push and GraphQL-poll blocks, as long as chained-push names `&&` and GraphQL-poll names `bin/ai-pr-wait <pr>` and `bin/ai-gh-wait`.
- Whether `bin/ai-transcripts-to-dropbox-hetz` sets `scanned=0 copied=0 skipped_hot=0` or counts local source files for `scanned` (both satisfy `UPLOAD_LINE_RX`).

---

## 9. The plan — numbered, ordered steps

### Phase A — Transcript pipeline health & bake-off record (`ai-task-gates start --class code` for Steps 1–3; `--class prose` for Step 4)

#### Step 1. Fix Windows Dropbox root discovery in `bin/ai-transcript-upload.ps1`
- **Target:** `bin/ai-transcript-upload.ps1` (`Find-DropboxRoot`, lines 41–46; `-Sync` line 77; run path lines 160–170) and `tests/test-ai-transcript-upload-windows.ps1`.
- **Changes:**
  - Replace `Find-DropboxRoot` so it builds an ordered, deduplicated candidate list mirroring `tools/transcript_store/reader.py`:
    1. `$env:LOCALAPPDATA\Dropbox\info.json` → `personal.path`, `business.path` (tolerant of missing/malformed JSON)
    2. `$env:APPDATA\Dropbox\info.json` → `personal.path`, `business.path`
    3. `$env:USERPROFILE\.dropbox\info.json` → `personal.path`, `business.path`
    4. `$env:USERPROFILE\Dropbox`
    5. `C:\Dropbox` through `H:\Dropbox` (only when `Test-Path -LiteralPath "${drive}:\Dropbox"` is true)
  - Return the first candidate where `Test-Path -LiteralPath (Join-Path $cand 'ai\chat_transcripts') -PathType Container` is true; otherwise fall back to the first non-empty candidate (preserving existing missing-Dropbox failure when no archive exists anywhere).
  - Add an optional internal env override `AI_TRANSCRIPT_UPLOAD_DRIVE_ROOTS` (semicolon-separated paths, default `C:\Dropbox;D:\Dropbox;E:\Dropbox;F:\Dropbox;G:\Dropbox;H:\Dropbox`) so offline Windows tests can test stale-`info.json` fallback deterministically without touching real `C:\`–`H:\` drives.
- **Intended behavior:** Moving Dropbox from `C:\Users\ahazan\Dropbox` to `D:\Dropbox` no longer breaks daily Windows transcript uploads even when `info.json` still references the old folder.
- **Dependencies:** None.
- **Verification gate:** You'll know it worked when `pwsh -NoProfile -File tests/test-ai-transcript-upload-windows.ps1` passes including new tests for stale `info.json` falling back to a drive candidate, malformed `info.json` falling back cleanly, `business.path` discovery, and explicit `-DropboxRoot` still winning.
- **Mark:** `helper-ok` — exact function, fallback order, and test cases are specified. **Stop-and-ask trigger:** if `tests/test-ai-transcript-upload-windows.ps1` fails on PowerShell 5.1 syntax (`powershell.exe` vs `pwsh`), or if any existing test in `tests/test-ai-transcript-upload.sh` fails.

#### Step 2. Publish `.upload-last.txt` from `bin/ai-transcripts-to-dropbox-hetz`
- **Target:** `bin/ai-transcripts-to-dropbox-hetz` (lines 1–60) and `tests/test_hetz_transcript_transport.py`.
- **Changes:**
  - Add host variable `host="${AI_HETZ_TRANSCRIPT_HOST:-hetz}"` (validated with `^[A-Za-z0-9._-]+$` and not `.`/`..`).
  - After all existing `copy` / ZCode export stages finish (lines 41–58), compute New York timestamp with `TZ='EST5EDT,M3.2.0,M11.1.0' date '+%Y-%m-%d %H:%M:%S %Z'`, format the report line:
    `<timestamp> host=<host> scanned=0 copied=0 skipped_hot=0 errors=<errors>`
  - Write atomically to `"$state/.upload-last.txt.tmp"` → `mv -f` → `"$state/.upload-last.txt"`, then upload with `"$rclone" copyto "$state/.upload-last.txt" "$base/.upload-last.txt" --log-level ERROR`.
  - If `copyto` fails, increment `errors` and log `stage_failed=upload-last`. Keep `printf 'errors=%s\n' "$errors"` and `(( errors == 0 ))` at the end.
- **Intended behavior:** Every `hetz` rclone run publishes a fresh `.upload-last.txt` readable by `tools/transcript_store/build.py:read_upload_report()`, reporting `errors=0` on healthy runs and `errors=N` on partial failures so `hetz` never masks a broken stage or raises a stale false alarm.
- **Dependencies:** None (parallel with Steps 1 and 3).
- **Verification gate:** You'll know it worked when `python3 -m unittest tests/test_hetz_transcript_transport.py` passes (on Linux/WSL) verifying `.upload-last.txt` is written and uploaded via `rclone copyto`, its line matches `build.UPLOAD_LINE_RX`, a failing stage still writes `errors=1`, and a failing `copyto` causes nonzero exit.
- **Mark:** `helper-ok` — exact file, line format, and test assertions are fixed. **Stop-and-ask trigger:** if `rclone copyto` behaves differently with local-path test remotes in `test_real_rclone_local_transport_copies_the_quiet_index`.

#### Step 3. Retire `edge-dev3` cleanly and accept `self_update=failed` in `tools/transcript_store/build.py`
- **Target:** `tools/transcript_store/build.py` (`UPLOAD_LINE_RX` lines 61–62, `read_upload_report` lines 410–424, `classify_machine` lines 427–451, `record_machine_status` lines 454–482) and `tests/test_transcript_build.py`.
- **Changes:**
  - Add `RETIRED_HOSTS = frozenset({"edge-dev3"})` and `ARCHIVE_ONLY_MARKER = ".archive-only"` near lines 57–62.
  - Update `UPLOAD_LINE_RX` to:
    `r"^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) (EDT|EST) host=\S+ scanned=\d+ copied=\d+ skipped_hot=\d+ errors=(\d+)(?: self_update=failed)?\s*$"`
    Keep `read_upload_report(path)` returning `(at, errors, problem)` unchanged (locked L4).
  - Update `classify_machine(report, files_behind, newest_mtime, last_ts, now, retired=False)` (default `retired=False` for backwards compatibility with any direct caller):
    - When `retired` is True: if `files_behind > 0`, return `("ingest-lag", f"{files_behind} files not yet in store; retired host")`; else return `("archive-only", "retired host, archive complete")`.
    - Otherwise preserve existing `classify_machine` logic verbatim.
  - In `record_machine_status`, pass `retired=(machine in RETIRED_HOSTS or (archive / machine / ARCHIVE_ONLY_MARKER).exists())`.
- **Intended behavior:** `edge-dev3` (and any future host marked with `.archive-only`) reports `ARCHIVE-ONLY` when caught up and `INGEST-LAG` if backlog appears, never `UPLOAD-BROKEN`; upload reports carrying `self_update=failed` parse cleanly instead of triggering `upload report unparseable`.
- **Dependencies:** None (parallel with Steps 1 and 2).
- **Verification gate:** You'll know it worked when `python -m unittest tests/test_transcript_build.py` passes with new tests covering: retired host with stale `.upload-last.txt` and 0 lag → `archive-only`; retired host with `files_behind > 0` → `ingest-lag`; `.archive-only` marker file → `archive-only`; `self_update=failed` suffix accepted with `errors=0` and `errors=2`; malformed suffix (`self_update=evil` or trailing garbage) still rejected as `upload-broken`.
- **Mark:** `helper-ok` — exact regex, signature default, and test assertions are specified. **Stop-and-ask trigger:** if any existing test in `tests/test_transcript_build.py` or `tests/test-ai-transcript-query.sh` fails or relies on `edge-dev3` being `upload-broken`.

#### Step 4. Log the exploratory `langchain/raven-1` audit in `docs/bake-offs/`
- **Target:** New file `docs/bake-offs/2027-01-01-raven-1-trajectory-audit.md`, `docs/bake-offs/README.md`, and generated `docs/INDEX.md` (via `ai-doc-health --repo . --fix-index`).
- **Changes:**
  - Create `docs/bake-offs/2027-01-01-raven-1-trajectory-audit.md` with four-key frontmatter (`summary`, `kind: proof`, `status: current`, `read-when`) recording:
    - Question & candidate: exploratory evaluation of `langchain/raven-1-20261208` via OpenRouter Decisions API (`POST https://openrouter.ai/api/v1/decisions`, `provider: {"data_collection": "deny"}`; `zdr: true` returned 404).
    - Sample: 61 multi-segment raw trajectories (Dec 22–31, 2026: 43 Claude, 11 Codex, 7 Antigravity), redacted via `tools/transcript_store/normalize.py`.
    - Aggregate results table: 2,027,639 input tokens, 40s wall time, `\$0.0381` total (`\$0.0188/1M` input tokens), 0 errors; aggregate evidence-backed hit counts across the 5 categories (31/61 polling, 25/61 auth/setup friction, 13/61 manual prompts, safety/STOP slip-ups, transcript pipeline health).
    - Evaluation caveats: (1) strip automated stop-hook/coordinator system messages before judging user frustration; (2) filter on non-empty `evidence` spans; (3) `normalize.py` strips secret patterns, not business prose, and OpenRouter rejected `zdr: true`.
    - Decision: **Not added to daily `mine.py` schedule.** Exploratory proof only; re-evaluate only after `#4335` fixes land, owner policy decision (`Q50`) settles OpenRouter privacy/spend, and a frozen head-to-head proves material gains over zero-LLM `mine.py` + `session_cost_audit.py`.
    - Evidence archive section: explicitly note that the exploratory run originated in an earlier closed session with no archived raw zip (do not fabricate a zip or digest); future controlled bake-off runs must archive raw outputs to `Dropbox/ai/bake-offs/ai-devops/` per `bake-off-log`.
  - Add a row at the top of `docs/bake-offs/README.md`.
  - Run `ai-doc-health --repo . --fix-index` and `bin/ai-doc-safety --changed origin/main`.
- **Intended behavior:** Future sessions checking `docs/bake-offs/README.md` find the exact `raven-1` cost, caveats, `zdr: true` 404 finding, and non-adoption status without re-running it.
- **Dependencies:** None (prose PR, independent of Steps 1–3).
- **Verification gate:** You'll know it worked when `bin/ai-doc-safety --changed origin/main` passes with exit 0 and `ai-doc-health --repo .` reports clean index sync.
- **Mark:** `helper-ok` — exact content boundaries and format are fixed. **Stop-and-ask trigger:** if `ai-doc-safety` flags any string (such as a 20-letter English word or hostname) or `ai-doc-health` reports an unrelated header error.

---

> **Context cut point (end of Phase A):** Before starting Phase B, verify Phase A PRs are merged (or cleanly separated in their own worktrees), check context wear (`fresh-session` if needed), and re-read Phase B + the Adversarial-Cases Table in full.

---

### Phase B — Safety & guardrails (`ai-task-gates start --class reviewer-safety`)

#### Step 5. Prevent chained `git push` after a `STOP` / safety checker (Hook + Managed `pre-push`)
- **Target:** `bin/ai-pr-poll-guard-hook`, new `hooks/pre-push` (mode `100755`, LF endings), `bin/ai-install-post-merge-hook`, `tests/test-ai-pr-poll-guard-hook.sh`, `tests/test-ai-review-preflight.sh` (lines 225–369 own `ai-install-post-merge-hook` tests), and `tests/test-install-ai-devops-windows.ps1` (lines 46–50 copy shipped `hooks/*` into its fixture).
- **Changes:**
  - **Layer A (`bin/ai-pr-poll-guard-hook`):** Add a quote-aware `chained_push_guard()` Python check (runs whenever `cmd` mentions `push` and any of `ai-task-gates|ai-doc-safety|ai-public-boundary-check|ai-kb`, NOT disabled by `destructive-guard.off`, fails open on Python/parse errors):
    - Tokenize commands AND preserve the exact operator (`&&`, `||`, `;`, `\n`, `&`, `|`) between statements, recursing into `bash -c`, `sh -c`, `eval`, heredocs fed to shells, and piped-to-shell scripts (same tokenizer/heredoc logic as `run_poll_guard`).
    - Recognize safety checkers in command position (after stripping wrappers `bash`, `env`, `timeout`, `command`, `time`, etc.): `ai-task-gates` (with `check` subcommand), `ai-doc-safety`, `ai-public-boundary-check`, and `ai-kb` (with `delivery` subcommand).
    - Track shell failure-propagation options active in the current scope: `set -e` / `set -euo pipefail` (cleared by `set +e`) and `set -o pipefail` (cleared by `set +o pipefail`).
    - Require **proven failure propagation** from any recognized safety checker to a subsequent `git push` in the same command list:
      1. `piped_unprotected`: piping a safety checker (`ai-doc-safety | tee log && git push`) without `set -o pipefail` active masks the checker's exit code — block a subsequent `git push`! (With `set -o pipefail` active before the pipe, allow `&& git push`.)
      2. `masked`: block a subsequent push after `||` unless the handler provably aborts before the push (`ai-doc-safety || exit 1; git push` is safe). Treat `true`, `:`, `echo`, `exit 0`, and top-level `return 1` as masked even with a later `&&` or `set -e`. Accept a nonzero `return` only inside a function or sourced script it demonstrably exits before the push.
      3. `unlinked`: always block a subsequent push if `&` backgrounds the checker or its pipeline or command list. `set -e` cannot observe its failure. For `;` or newline, require effective `set -e` on the foreground check.
    - Whenever any earlier safety checker in the same command list enters `piped_unprotected`, `masked`, or `unlinked` before `git push`, refuse with exit 2 and tell the agent: `"Blocked: git push is chained after <checker> without proven failure propagation (';', newline, background check, unprotected pipe, or non-aborting '||') so a STOP/failure would still push. Chain with '&&' (with 'set -o pipefail' if piped) or run git push only after the check exits 0."`
    - Quoted prose, commit messages, `echo`/`printf`, and non-shell heredocs are never judged.
  - **Layer B (`hooks/pre-push` + `bin/ai-install-post-merge-hook`):**
    - Create `hooks/pre-push` opening with `#!/usr/bin/env bash` and `# ai-devops-managed: public boundary pre-push guard`.
    - Read `$remote_name="$1"` (passed by Git) and read Git's `pre-push` stdin lines (`<local ref> <local sha> <remote ref> <remote sha>`). Skip deletions (`local_sha == 0000...0000`).
    - Resolve repo root (`git rev-parse --show-toplevel`). **Fail closed** (`exit 1` with clear stderr message) if `$root/bin/ai-public-boundary-check` is missing or unreadable (never silently exit 0 when the checker is absent).
    - For each pushed ref, enumerate outgoing commits excluding **only** destination remote history:
      - If `remote_sha != 0000...0000`: `git rev-list "$remote_sha..$local_sha"`.
      - If `remote_sha == 0000...0000` (new branch): `git rev-list "$local_sha" --not --remotes="$remote_name"`.
    - Scan **every outgoing commit's actual changed blobs**. For each `$sha`, run `git diff-tree --root -m --no-commit-id --name-only -r --diff-filter=AMCR -z "$sha"` in the source repo. Compare roots against the empty tree and merges against each parent. Deduplicate NUL-delimited paths per commit and extract each result with `git show "$sha:$path"` at its exact relative path, never from the working tree.
    - Use a fresh disposable repo per commit with an `EXIT` cleanup trap. Capture `git rev-parse --local-env-vars` in the source repo. In a subshell, unset every listed variable (including `GIT_DIR`, `GIT_WORK_TREE` and `GIT_INDEX_FILE`) before initializing the temp repo, staging or checking. Keep source reads outside that subshell. Copy `$root/tools/public-boundary-allowlist.txt` and `$root/tools/public-boundary-path-allowlist.txt` if present, force-stage the extracted files in `$tmp_repo` and run `bash "$root/bin/ai-public-boundary-check" "$tmp_repo"` there using absolute paths. Fail closed on enumeration, extraction, isolation, staging or checker errors. If any commit fails, print `pre-push: STOP — public boundary check failed on outgoing commit <sha>; push refused.` to stderr and exit 1.
    - Register `manage_hook pre-push '^# ai-devops-managed: public boundary pre-push guard' 'public boundary pre-push guard'` in `bin/ai-install-post-merge-hook` (add `pre-push` to the `for shipped in ...` loop at line 56), AND add `--only <hook>` (accepting `reference-transaction` or `pre-push`) to `bin/ai-install-post-merge-hook` so `--remove --only pre-push` removes ONLY `pre-push` without touching `reference-transaction`. Commit `hooks/pre-push` executable (`100755`, LF endings) and update `tests/test-install-ai-devops-windows.ps1:48-50` to copy `hooks\pre-push` (and use `-c "core.hooksPath=$NoHooks"` on fixture `git push` calls just like its `git commit` calls at lines 151/163/178/231). Foreign `pre-push` hooks stay untouched; `--remove` removes only exact unmodified managed copies.
- **Intended behavior:** Chaining `; git push` or `|| true && git push` after a safety checker is blocked immediately in Claude Code, AND any `git push` from a `popcre/ai-devops` checkout in any client (Claude, Codex, Antigravity, terminal) is locally stopped before objects reach GitHub if public-boundary content fails.
- **Dependencies:** None (Phase B; declare `reviewer-safety`).
- **Verification gate:** You'll know it worked when every chained-push row in the Adversarial-Cases Table passes in `bash tests/test-ai-pr-poll-guard-hook.sh` (including Windows shell-spelling parity), AND `hooks/pre-push` + `bin/ai-install-post-merge-hook` tests pass on both Linux and Windows proving a planted synthetic credential/private IP in a throwaway repo commit is refused before push while a clean commit and a remote branch deletion succeed.
- **Mark:** `lead-only` — touches security/trust-boundary hook parsing (`bin/ai-pr-poll-guard-hook`) and Git push hooks (`hooks/pre-push`); a parser bug could either silently allow unsafe pushes or break normal pushes.

#### Step 6. Extend `bin/ai-pr-poll-guard-hook` to block GraphQL PR-state polling loops
- **Target:** `bin/ai-pr-poll-guard-hook` (`run_poll_guard`, lines 480–920) and `tests/test-ai-pr-poll-guard-hook.sh`.
- **Changes:**
  - Widen the cheap prefilter at line 915 from `(g[h]|ai-gh).*run[[:space:]]+(view|list|watch)` to `(g[h]|ai-gh).*(run[[:space:]]+(view|list|watch)|api[[:space:]].*graphql)`.
  - In `run_poll_guard`, track simple shell variable assignments (`VAR='...'` / `VAR="..."`, plus `local`/`export` forms) in the current analysis scope, and add `parse_gh_graphql_pr(words, env_vars)`:
    - Matches `gh` or `ai-gh` calling `api` with `graphql` as the endpoint argument (skipping global/API flags `-R`, `-H`, `-X`, `--hostname`, `--paginate`, `--slurp`, `--cache`, etc.).
    - Extracts query text from `-f query=...`, `-F query=...`, `--field query=...`, `--raw-field query=...`, or adjacent `query` argument tokens, **resolving `$VAR` / `${VAR}` references against tracked `env_vars`** (so `q='... pullRequest ...'; while true; do gh api graphql -f query="$q"; done` is caught!). Treat `@file` conservatively as unknown/non-matching unless inline.
    - Matches PR/CI polling GraphQL fields (case-insensitive): `pullRequest`, `mergeQueue`, `statusCheckRollup`, `mergeStateStatus`, `checkSuites`, `checkRuns`.
    - For a `for <var> in ...` loop (no `sleep`, no `seq`): verify the loop variable **actually selects distinct PRs** — allow ONLY when either (a) the query directly interpolates `$var` / `${var}` inside `pullRequest(number: ...)` OR (b) an API variable flag `-F <gql_var>="$var"` / `-f <gql_var>="$var"` binds the loop variable AND the resolved GraphQL query references `$<gql_var>` inside `pullRequest(...)`. If `pullRequest(number: 99)` is hardcoded or `<gql_var>` is unused by `pullRequest(...)`, refuse it!
  - Wire `parse_gh_graphql_pr(sw)` into `analyse()` and `eval_frame()` using the exact same loop/sleep frame logic (`while`/`until`, `seq`, `for` + `sleep`, `for` rereading fixed query/number, or standalone `sleep` directly before `gh api graphql`), returning exit 2 with a message naming `bin/ai-pr-wait <pr>` and `bin/ai-gh-wait`.
- **Intended behavior:** Hand-written GraphQL PR/merge-queue/CI polling loops are stopped before burning GitHub GraphQL quota, while single GraphQL calls, non-PR GraphQL loops, and distinct-PR non-sleeping `for` loops remain allowed.
- **Dependencies:** Step 5 (edits the same file `bin/ai-pr-poll-guard-hook`; land sequentially or in one `reviewer-safety` PR).
- **Verification gate:** You'll know it worked when every GraphQL row in the Adversarial-Cases Table passes in `bash tests/test-ai-pr-poll-guard-hook.sh` (including Windows parity and existing 100% pass rate).
- **Mark:** `lead-only` — edits the shared PreToolUse parser in `bin/ai-pr-poll-guard-hook`; a false positive blocks legitimate GitHub API queries.

#### Step 7. Align Windows `STATE_DIR` with `USERPROFILE` on drive/profile drift in `bin/ai-task-gates`
- **Target:** `bin/ai-task-gates` (lines 44–46) and `tests/test-ai-task-gates.sh`.
- **Changes:**
  - Replace line 45 (`STATE_DIR="${AI_TASK_GATES_DIR:-$HOME/.local/state/ai-devops/task-gates}"`) with a helper `resolve_task_gates_state_dir()`:
    1. If `[ -n "${AI_TASK_GATES_DIR:-}" ]`, print `$AI_TASK_GATES_DIR` and return.
    2. Start with `base_home="${HOME:-}"`.
    3. On Windows Git Bash (`case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*)`), if `[ -n "${USERPROFILE:-}" ]` and `command -v cygpath >/dev/null 2>&1`:
       - Compute `up_posix="$(cygpath -u "$USERPROFILE" 2>/dev/null || true)"` and canonical lowercase Windows paths for `$base_home` and `$USERPROFILE`.
       - Switch `base_home="$up_posix"` ONLY when `[ -n "$up_posix" ]` AND ANY of:
         - `base_home` is empty or `[ ! -d "$base_home" ]`;
         - `base_home` is a bare drive root (`^/[A-Za-z]/?$` or `^[A-Za-z]:[/\\]?$`, e.g., `/z` on domain-joined `al8960ofc`);
         - `base_home` canonicalizes under `^[a-z]:/users/[^/]+$` AND differs from `USERPROFILE` canonicalized under `^[a-z]:/users/[^/]+$` (e.g., `c:/users/ahazan` vs `c:/users/ahazan2`).
       - Never switch when `base_home` is an existing non-profile directory (such as `/tmp/...` or `C:/Users/.../AppData/Local/Temp/...` used by offline test fixtures).
    4. Print `"$base_home/.local/state/ai-devops/task-gates"`.
  - Add an internal test seam `AI_TASK_GATES_TEST_UNAME` (or test via fake `uname`/`cygpath` in `PATH`, matching existing `tests/test-ai-task-gates.sh:287` pattern!) so Linux CI can test the Windows drift logic too!
- **Intended behavior:** Direct invocations of `bin/ai-task-gates` on Windows computers like `al8960ofc` (`ahazan2`) resolve the real local user's state directory even when Git Bash `$HOME` is `Z:` or another username, while all offline tests and `AI_TASK_GATES_DIR` overrides stay 100% isolated.
- **Dependencies:** None (can run in parallel with Steps 5–6, or right after).
- **Verification gate:** You'll know it worked when `bash tests/test-ai-task-gates.sh` (plus `part2`, `part3`, `part4`, `bulk`) passes on both Linux and Windows, including new tests for: mapped drive root `/z` switches to `USERPROFILE`; mismatched `C:/Users/ahazan` vs `C:/Users/ahazan2` switches to `USERPROFILE`; missing `$HOME` switches to `USERPROFILE`; existing temp fixture `HOME="$TMP/home"` is NOT overridden by `USERPROFILE`; explicit `AI_TASK_GATES_DIR` always wins.
- **Mark:** `lead-only` — `bin/ai-task-gates` is a `reviewer-safety` gate; a path-resolution bug could cause cross-user state leakage or break isolated test runs.

---

### Phase C — Fleet install & same-day manual live proof (`ai-task-gates start --class installation`)

#### Step 8. Install on Windows + Ubuntu/WSL and run manual live proof immediately
- **Target hosts:**
  - Windows: `edge-dev`, `edge-dev4`, `al8960ofc` (`4837`), `916-alien` (`916`) via `bin/install-ai-devops-windows.ps1` (or `bin/ai-fleet-sync` from merged `main`).
  - Ubuntu: `hetz` via candidate worktree + `update.sh` AND `bash bin/ai-transcripts-to-dropbox-hetz --install`; `edge-dev4` WSL via candidate worktree + `update.sh` + `bin/ai-install-transcript-store`.
- **Manual live proof checks (same day — no future-dated waits, per owner rulings 2026-12-28 / 2026-12-30):**
  1. **`edge-dev` transcript upload:** Run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\ai-devops\ai-transcript-upload.ps1"` manually. Verify exit 0, `D:\Dropbox\ai\chat_transcripts\edge-dev\.upload-last.txt` carries today's EST timestamp with `errors=0`, and `%LOCALAPPDATA%\ai-devops\transcript-upload.log` records the run.
  2. **`hetz` transcript upload:** Run `$HOME/bin/transcripts-to-dropbox.sh` manually on `hetz`. Verify exit 0 and `D:\Dropbox\ai\chat_transcripts\hetz\.upload-last.txt` updates to today's EST timestamp with `errors=0`.
  3. **`edge-dev4` store build & `#4169` check:** On `edge-dev4`, inspect `%LOCALAPPDATA%\ai-devops\transcript-upload-errors.log` for the 3 Jan 1 upload errors and post the concrete cause on `#4169`. Run `ai-transcript-store-run` (or verify current publish once `#4169` allows) and verify `ai-transcript-query --stats` shows `edge-dev3` as `ARCHIVE-ONLY`, `hetz` as `CURRENT`/`IDLE`, and `edge-dev` no longer `UPLOAD-BROKEN`.
  4. **Chained-push & GraphQL-poll hooks:** Run `ai-install-pr-poll-guard-hook --check` and `ai-install-post-merge-hook --dry-run` on `edge-dev` (Windows) and `hetz` (Ubuntu). In a throwaway local Git repo with a bare remote, verify `hooks/pre-push` blocks a synthetic credential commit and allows a clean commit.
  5. **Windows `al8960ofc` (`ahazan2`) state dir:** Verify `ai-task-gates status` runs cleanly under `al8960ofc` without permission errors even if invoked from a shell with `HOME=/z`.
  6. **Record receipt:** Save counts/command-only receipt in `tests/verification/raven-audit-remediation/2027-01-01-live.md`, update the STATUS table in this plan, post the signed proof comment on `#4335`, and tick `- [x] live proof` only once all live checks pass (leave any blocked host explicitly checked-off/unchecked on `#4335`, never a second issue).
- **Dependencies:** All Phase A and Phase B PRs merged on `origin/main`.
- **Verification gate:** You'll know it worked when all 5 live proofs above pass with saved receipt, `#4335` carries the verified SHA and proof comment, and `ai-transcript-query --stats` no longer shows false `UPLOAD-BROKEN` alarms for `edge-dev`, `edge-dev3`, or `hetz`.
- **Mark:** `lead-only` — protected installation + live-proof judgment across Windows and Ubuntu.

---

### Adversarial-Cases Table (Trust-Boundary Inputs)

Every parser/guard change below handles untrusted or model-generated input and MUST carry a named offline test before merging:

| Input surface | Hostile or odd case | Required behavior | Test name & file |
|---|---|---|---|
| `ai-transcript-upload.ps1` `info.json` | `info.json` points to old `C:\Users\ahazan\Dropbox` (exists, no `ai\chat_transcripts`), while fallback root has `ai\chat_transcripts` | Picks fallback root and exits 0 | `stale info.json falls back to drive root` (`tests/test-ai-transcript-upload-windows.ps1`) |
| `ai-transcript-upload.ps1` `info.json` | `info.json` is truncated/invalid JSON | Does not crash; falls back to `USERPROFILE\Dropbox` / drive roots | `malformed info.json falls back cleanly` (`tests/test-ai-transcript-upload-windows.ps1`) |
| `ai-transcript-upload.ps1` `info.json` | Only `business.path` has `ai\chat_transcripts` | Selects `business.path` | `business path discovered from info.json` (`tests/test-ai-transcript-upload-windows.ps1`) |
| `ai-transcript-upload.ps1` CLI | Explicit `-DropboxRoot` passed while stale `info.json` exists | Uses explicit `-DropboxRoot`, ignores `info.json` | `explicit DropboxRoot overrides info.json` (`tests/test-ai-transcript-upload-windows.ps1`) |
| `hetz` `.upload-last.txt` | One `rclone copy` stage fails (`FAIL=1`) | Still uploads `.upload-last.txt` with `errors>=1` and exits nonzero | `test_upload_last_written_on_success_and_failure` (`tests/test_hetz_transcript_transport.py`) |
| `hetz` `.upload-last.txt` | `rclone copyto` for `.upload-last.txt` fails after copies succeed | Exits nonzero and logs `stage_failed=upload-last` | `test_upload_last_copyto_failure_exits_nonzero` (`tests/test_hetz_transcript_transport.py`) |
| `build.py` `.upload-last.txt` | Valid line ending in ` self_update=failed` with `errors=0` | Parsed cleanly as healthy (`current`/`idle`), not `upload-broken` | `test_self_update_failed_suffix_accepted` (`tests/test_transcript_build.py`) |
| `build.py` `.upload-last.txt` | Line ending in ` self_update=evil` or trailing injection text | Rejected as `upload report unparseable` (`upload-broken`) | `test_unknown_suffix_rejected` (`tests/test_transcript_build.py`) |
| `build.py` machine classifier | Retired host `edge-dev3` with 30-day-old `.upload-last.txt` and `files_behind=0` | Classified as `archive-only` | `test_retired_host_is_archive_only_when_caught_up` (`tests/test_transcript_build.py`) |
| `build.py` machine classifier | Retired host `edge-dev3` with `files_behind=3` | Classified as `ingest-lag` (backlog never hidden) | `test_retired_host_with_backlog_is_ingest_lag` (`tests/test_transcript_build.py`) |
| `build.py` machine classifier | Non-retired host with 35-day-old `.upload-last.txt` | Remains `upload-broken` (never silently archived) | `test_active_host_stale_report_stays_upload_broken` (`tests/test_transcript_build.py`) |
| `build.py` machine classifier | Folder with `.archive-only` marker and stale `.upload-last.txt` | Classified as `archive-only` when `files_behind=0` | `test_archive_only_marker_file` (`tests/test_transcript_build.py`) |
| `ai-pr-poll-guard-hook` chained push | `ai-doc-safety --changed origin/main; git push` | Blocked (exit 2) naming `&&` | `semicolon push after ai-doc-safety refused` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` chained push | `ai-task-gates check --before ship \|\| true && git push` | Blocked (exit 2) | `masked task-gates check before push refused` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` chained push | Multi-line `ai-public-boundary-check\ngit push` without `set -e` | Blocked (exit 2) | `newline push after boundary check without set -e refused` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` chained push | `bash -c 'ai-doc-safety; git push'` | Blocked (exit 2) | `nested bash -c chained push refused` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` chained push | `ai-doc-safety \| tee log && git push` (no `set -o pipefail`) | Blocked (exit 2) — pipe masks checker exit code | `piped ai-doc-safety without pipefail before push refused` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` chained push | `set -o pipefail; ai-doc-safety \| tee log && git push` | Allowed (exit 0) — `pipefail` propagates checker exit code | `piped ai-doc-safety with pipefail before push allowed` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` chained push | `ai-doc-safety \|\| exit 1; git push` | Allowed (exit 0) — explicit nonzero abort stops push | `ai-doc-safety or exit 1 before push allowed` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` chained push | Top-level `ai-doc-safety \|\| return 1; git push` | Blocked (exit 2) | `top-level return before push refused` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` chained push | `set -e; ai-doc-safety & git push` | Blocked (exit 2) | `background check with errexit before push refused` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` chained push | `ai-doc-safety --changed origin/main && git push` | Allowed (exit 0) | `and-chained push after ai-doc-safety allowed` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` chained push | `set -euo pipefail; ai-doc-safety --changed origin/main; git push` | Allowed (exit 0) | `set -e newline/semicolon push allowed` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` chained push | `git commit -m 'do not run ai-doc-safety; git push'` | Allowed (exit 0) | `quoted chained push mention allowed` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` chained push | `destructive-guard.off` exists + `ai-doc-safety; git push` | Still blocked (exit 2) | `destructive-guard.off does not disable chained push guard` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `hooks/pre-push` | Outgoing commit adds synthetic `ghp_...` token or `100.64.x.y` Tailscale IP | Refused (exit 1) before objects leave local repo | `pre-push blocks synthetic secret commit` (`tests/test-ai-review-preflight.sh`) |
| `hooks/pre-push` | Commit A adds synthetic secret, Commit B deletes it, both pushed together | Refused (exit 1) — Commit A's blob is scanned | `pre-push blocks secret removed in later outgoing commit` (`tests/test-ai-review-preflight.sh`) |
| `hooks/pre-push` | First push to an empty remote, synthetic secret in the root commit only, deleted at tip | Refused (exit 1) at the root | `pre-push blocks root secret` (`tests/test-ai-review-preflight.sh`) |
| `hooks/pre-push` | Clean parents, synthetic secret introduced only by merge conflict resolution | Refused (exit 1) at the merge | `pre-push blocks merge resolution secret` (`tests/test-ai-review-preflight.sh`) |
| `hooks/pre-push` | Export source `GIT_DIR`, `GIT_WORK_TREE` and `GIT_INDEX_FILE` with unrelated staged edits | Clean push passes, synthetic secret refused, source index bytes and working files unchanged in both runs | `pre-push isolates temporary staging` (`tests/test-ai-review-preflight.sh`) |
| `hooks/pre-push` | `bin/ai-public-boundary-check` missing/unexecutable | Fails closed (exit 1) | `pre-push fails closed when boundary checker missing` (`tests/test-ai-review-preflight.sh`) |
| `hooks/pre-push` | New branch push while an unrelated second remote holds the bad commit | Scans against destination remote only and refuses | `pre-push scopes new branch diff to destination remote only` (`tests/test-ai-review-preflight.sh`) |
| `hooks/pre-push` | Outgoing clean commit or remote branch deletion (`0000...0000`) | Allowed (exit 0) | `pre-push allows clean commit and branch deletion` (`tests/test-ai-review-preflight.sh`) |
| `ai-install-post-merge-hook` | Foreign (unmarked) `pre-push` hook already installed | Left untouched | `foreign pre-push hook preserved` (`tests/test-ai-review-preflight.sh`) |
| `ai-install-post-merge-hook` | `bin/ai-install-post-merge-hook --remove --only pre-push` | Removes `pre-push` and keeps `reference-transaction` intact | `pre-push-only remove preserves reference-transaction guard` (`tests/test-ai-review-preflight.sh`) |
| `ai-pr-poll-guard-hook` GraphQL poll | `while true; do sleep 15; gh api graphql -f query='{ repository(...) { pullRequest(number: 1) { mergeStateStatus } } }'; done` | Blocked (exit 2) naming `ai-pr-wait`/`ai-gh-wait` | `while graphql pr poll refused` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` GraphQL poll | `q='{ repository(...) { pullRequest(number: 1) { state } } }'; while true; do gh api graphql -f query="$q"; sleep 15; done` | Blocked (exit 2) — resolves variable-held query | `variable-held graphql pr poll loop refused` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` GraphQL poll | `sleep 30; ai-gh api graphql -f query='... statusCheckRollup ...'` | Blocked (exit 2) | `sleep then ai-gh graphql status poll refused` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` GraphQL poll | `for i in 1 2 3; do gh api graphql -f query='... mergeQueue ...'; done` | Blocked (exit 2) | `for fixed graphql pr poll refused` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` GraphQL poll | `for pr in 11 12; do gh api graphql -F unused="$pr" -f query='... pullRequest(number: 99) { state }'; done` | Blocked (exit 2) — loop variable does not select distinct PRs | `for graphql loop with unused loop var refused` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` GraphQL poll | Single `gh api graphql -f query='... pullRequest(number: 1) { state }'` | Allowed (exit 0) | `single graphql pr read allowed` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` GraphQL poll | `for pr in 11 12; do gh api graphql -F number="$pr" -f query='... pullRequest(number: $number) { state }'; done` | Allowed (exit 0) | `distinct pr graphql loop without sleep allowed` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-pr-poll-guard-hook` GraphQL poll | `for r in a b; do gh api graphql -f query='{ viewer { login } }'; done` | Allowed (exit 0) | `non-pr graphql loop allowed` (`tests/test-ai-pr-poll-guard-hook.sh`) |
| `ai-task-gates` `STATE_DIR` | Windows Git Bash with `HOME=/z`, `USERPROFILE=C:\Users\ahazan2`, `AI_TASK_GATES_DIR` unset | Uses `C:/Users/ahazan2/.local/state/ai-devops/task-gates` | `windows mapped drive HOME falls back to USERPROFILE` (`tests/test-ai-task-gates.sh`) |
| `ai-task-gates` `STATE_DIR` | Windows Git Bash with `HOME=/c/Users/ahazan`, `USERPROFILE=C:\Users\ahazan2`, `AI_TASK_GATES_DIR` unset | Uses `C:/Users/ahazan2/.local/state/ai-devops/task-gates` | `windows mismatched user profile HOME falls back to USERPROFILE` (`tests/test-ai-task-gates.sh`) |
| `ai-task-gates` `STATE_DIR` | Windows Git Bash with `HOME="$TMP/fixture-home"` (exists), `USERPROFILE=C:\Users\ahazan2`, `AI_TASK_GATES_DIR` unset | Keeps `$TMP/fixture-home/.local/state/ai-devops/task-gates` | `windows temp fixture HOME is not overridden by USERPROFILE` (`tests/test-ai-task-gates.sh`) |
| `ai-task-gates` `STATE_DIR` | `AI_TASK_GATES_DIR="$TMP/custom"` with `HOME=/z` | Always honors `AI_TASK_GATES_DIR` | `explicit AI_TASK_GATES_DIR wins over USERPROFILE` (`tests/test-ai-task-gates.sh`) |

---

## 10. Tests required

### New unit/behavior tests (named above in Adversarial-Cases Table)
1. `tests/test-ai-transcript-upload-windows.ps1` — 4 new `Find-DropboxRoot` fallback cases.
2. `tests/test_hetz_transcript_transport.py` — 2 new `.upload-last.txt` success/failure/copyto cases.
3. `tests/test_transcript_build.py` — 6 new `MachineStatus` / `UPLOAD_LINE_RX` cases.
4. `tests/test-ai-pr-poll-guard-hook.sh` — 13 chained-push cases (including pipe-without-`pipefail`, pipe-with-`pipefail`, `|| exit 1`, top-level `return`, and background checks) + 8 GraphQL poll cases (including variable-held queries and unused loop vars), plus automatic Windows shell-spelling parity replay.
5. `tests/test-ai-review-preflight.sh` — 10 `hooks/pre-push` & `--only pre-push` cases (blocks synthetic secret/IP, covers root and merge secrets, isolates staging, blocks secret removed in later outgoing commit, fails closed on missing checker, scopes new-branch diff to destination remote only, allows clean push & branch deletion, preserves foreign hook, and `--remove --only pre-push` preserves `reference-transaction`) + `hooks/pre-push` committed `100755`; also update `tests/test-install-ai-devops-windows.ps1:48-50` to copy `hooks\pre-push` and pass `-c "core.hooksPath=$NoHooks"` on fixture pushes.
6. `tests/test-ai-task-gates.sh` — 4 `STATE_DIR` Windows resolution cases.

### Existing suites that MUST stay green
- `pwsh -NoProfile -File tests/test-ai-transcript-upload-windows.ps1` (and Windows PowerShell 5.1 `powershell.exe`)
- `bash tests/test-ai-transcript-upload.sh`
- `python -m unittest tests/test_transcript_build.py tests/test_hetz_transcript_transport.py`
- `bash tests/test-ai-transcript-query.sh`
- `bash tests/test-ai-pr-poll-guard-hook.sh`
- `bash tests/test-ai-review-preflight.sh`, `pwsh -NoProfile -File tests/test-install-ai-devops-windows.ps1`, `bash tests/test-uninstall.sh`
- `bash tests/test-ai-task-gates.sh`, `tests/test-ai-task-gates-part2.sh`, `tests/test-ai-task-gates-part3.sh`, `tests/test-ai-task-gates-part4.sh`, `tests/test-ai-task-gates-bulk.sh`
- `bin/ai-doc-safety --changed origin/main`
- `ai-doc-health --repo .`

If any new `tests/test-*.sh` file is added, register it in `config/ci-suites/<name>.json` and `config/ci-suite-manifest.json` (prefer extending existing suites so no new manifest entry is needed).

---

## 11. Constraints, standing rules, and gotchas in force

- **Task classes (`ai-task-gates`):** Declare `--class code` for Steps 1–3, `--class prose` for Step 4, `--class reviewer-safety` for Steps 5–7, and `--class installation` for Step 8; recheck with `ai-task-gates check --before ship` before merging.
- **Branch & merge queue:** Never push directly to `main`. Use a fresh linked worktree per PR, verify `git var GIT_COMMITTER_IDENT` shows `Albert Hazan <u2giants@users.noreply.github.com>`, queue via `bin/ai-gh pr merge <pr> --auto` (never `--admin` or `--squash`), and wait with `bin/ai-pr-wait <pr>` in the background.
- **Two operating systems, one toolkit (#1783):** Changes to `bin/ai-pr-poll-guard-hook`, `bin/ai-task-gates`, and `hooks/pre-push` run on BOTH Ubuntu and Windows Git Bash. Avoid GNU-only flags not in Git Bash, keep LF endings in `.sh`/hooks, use `tools/lib/path-identity.sh` (`ai_same_path`) instead of raw path string comparisons, and avoid overlapping local full test runs with a local self-hosted runner (`bin/ai-test-local --check-collision`).
- **Protected Linux install:** Never run `git pull` inside the installed `/worksp/ai-devops` checkout. Always install from a clean candidate worktree at the exact merged commit via `update.sh`.
- **Public repository boundary:** `popcre/ai-devops` is PUBLIC. Never commit raw transcripts, secret values, Tailscale IPs, `.ts.net` hostnames, 1Password item IDs/secrets, or private business text. Test fixtures must use synthetic strings only (and split synthetic token prefixes like `"gh" + "p_"` where appropriate so `ai-public-boundary-check` doesn't trip on test source).
- **GitHub calls:** Make every GitHub call through `bin/ai-gh`, label every new issue, and sign every GitHub comment with `python bin/ai-gh-signature`.
- **Reviews are advisory (owner ruling 2026-10-29):** Never wait on or gate merges on `ai-review`.
- **Verify immediately (owner rulings 2026-12-28, 2026-12-30):** Run every live verification manually the same day; do not schedule multi-day soak waits.

---

## 12. Access and environment

- **Authenticated local tools on `edge-dev`:** `git`, `bash` (Git Bash), `pwsh` (PowerShell 7), `powershell.exe` (Windows PowerShell 5.1), `python` / `python3`, `jq`, `bin/ai-gh`, `ai-task-gates`, `ai-kb`, `ai-doc-health`, `ai-doc-safety`, `ai-transcript-query`, `ai-fleet-sync`, `ai-codex-exec`, `ai-glm`.
- **Remote hosts:**
  - `hetz`: reachable via SSH as `ai@hetz` using the `916-alien` key (per `docs/deployment.md`).
  - `edge-dev4` (Windows + WSL), `al8960ofc` (`4837`), `916-alien` (`916`): reachable via `bin/ai-fleet-sync` / SSH aliases in `~/.ssh/ai-devops.conf`.
- **Dropbox paths:** Local Dropbox on `edge-dev` lives at `D:\Dropbox\ai\chat_transcripts\` and `D:\Dropbox\ai\transcript-store\`.
- **Secrets (location only — never paste values):**
  - ScaleDown key (for `edge-dev4` WSL store writer): 1Password vault `vibe_coding`, managed into `~/.config/ai-devops/secrets/scaledown-api-key` by `bin/ai-install-transcript-store`.
  - OpenRouter key (referenced generically only in Step 4 bake-off record; Step 4 makes zero API calls): 1Password vault `vibe_coding`, item `"openrouter ai-devops api key"` (field `credential`).
- **Running locally:**
  - Bash tests on Windows: `bash tests/<suite>.sh`
  - PowerShell tests: `pwsh -NoProfile -File tests/test-ai-transcript-upload-windows.ps1` and `powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests/test-ai-transcript-upload-windows.ps1`
  - Python tests: `python -m unittest tests/test_transcript_build.py` (run `tests/test_hetz_transcript_transport.py` on Linux/WSL because it requires `flock`)

---

## 13. Definition of done + risks and open questions

### Definition of done
- [ ] Steps 1–7 implemented on clean linked worktrees, all new + existing tests green on Linux and Windows CI, `ai-doc-safety` and `ai-doc-health` green.
- [ ] All PRs merged through the merge queue and confirmed on `origin/main` (exact SHAs recorded in STATUS).
- [ ] Fleet installed on `edge-dev`, `edge-dev4` (+ WSL), `al8960ofc`, `916-alien`, and `hetz` through each OS's official route.
- [ ] Same-day manual live proofs executed and passed for all 5 checks in Step 8; receipt saved under `tests/verification/raven-audit-remediation/2027-01-01-live.md`.
- [ ] Plan STATUS table updated, `HANDOFF.d/2027-01-01T1800Z-edge-dev-antigravity-raven-audit-remediation.md` retired once complete, and `#4335` closed with signed live-proof comment (or exact remaining host blocker noted on `#4335`).

### Risks and rollback
- **Risk 1 (`bin/ai-pr-poll-guard-hook` false positive blocks a valid push or GraphQL call):** Mitigated by the Adversarial-Cases Table, quote/heredoc stripping, and fail-open error handling. **Rollback:** Revert the Step 5/6 PR via a new PR and reinstall via `ai-fleet-sync` (for immediate local relief on one host while reverting, a session can bypass only after confirming the false positive and logging it on `#4335`).
- **Risk 2 (`hooks/pre-push` slows down or blocks legitimate pushes):** Mitigated by scanning only changed blobs in outgoing commits and skipping branch deletions. **Rollback:** `bin/ai-install-post-merge-hook --remove --only pre-push` removes only the unmodified managed `pre-push` hook while preserving `hooks/reference-transaction` and any foreign hooks.
- **Risk 3 (`bin/ai-task-gates` `STATE_DIR` switch affects a test fixture):** Mitigated by checking explicit `AI_TASK_GATES_DIR` first and refusing to override existing non-profile temp directories. **Rollback:** Revert the single helper in `bin/ai-task-gates`.
- **Risk 4 (`bin/ai-transcript-upload.ps1` finds a stale secondary Dropbox folder):** Mitigated by requiring `ai\chat_transcripts` to exist as a directory under the candidate root and keeping explicit `-DropboxRoot` authoritative.

### Open questions
- **Q50 (business/policy — does NOT block any step in this plan):** Whether Albert wants to keep `raven-1` off the daily schedule (recommended) or approve a wider/recurring OpenRouter audit without enforced `zdr: true`. Do not add any `raven-1` automation unless Albert answers `Q50` in chat with Option B or C.
- **`edge-dev4` 3 Jan 1 upload errors:** Unknown until Step 8 inspects `%LOCALAPPDATA%\ai-devops\transcript-upload-errors.log` on `edge-dev4`; route any repair through `#4169` (or fix inline if caused by a locked file/stale path).

---

## Lead launch prompt

```text
You are the lead session executing popcre/ai-devops#4335 from `plan_raven-audit-remediation.md`.

Read first:
1. `AGENTS.md`
2. `plan_raven-audit-remediation.md` (especially STATUS, §1 Ultimate Goal, §8 Locked Decisions, §9 Steps, and the Adversarial-Cases Table)
3. `HANDOFF.d/2027-01-01T1800Z-edge-dev-antigravity-raven-audit-remediation.md`
4. Model-tier routing rules: https://github.com/popcre/ai-devops/blob/main/templates/system/model-tier-delegation.md

Execution split (roles only):
- Phase A (`code` for Steps 1–3; `prose` for Step 4): dispatch `helper-ok` Steps 1, 2, 3, and 4 to your harness's lower-tier helper with compact task packets (exact files, locked decisions, and tests from §9–§10).
- Phase B (`reviewer-safety`): execute `lead-only` Steps 5, 6, and 7 yourself in isolated linked worktrees.
- Phase C (`installation`): execute `lead-only` Step 8 (fleet install + same-day manual live proofs) yourself after Phase A and Phase B land on `origin/main`.

Helper rules:
- Each helper returns finished work or a blocker with verbatim evidence; no design decisions, no commits/merges, no GitHub posts.
- If a helper hits its step's stop-and-ask trigger, decide from §8 or record the decision on #4335.
- If a helper makes no progress for 30 minutes, take the step back and complete it yourself.

Lead verification duties:
- Independently inspect every diff and re-run every gate in §9–§10 yourself before committing or opening any PR.
- Verify `git var GIT_COMMITTER_IDENT`, run `bin/ai-doc-safety --changed origin/main` and `ai-doc-health --repo .`, merge through the merge queue (never `--admin` or `--squash`), update the plan STATUS table with exact SHAs/artifacts, and post signed live proof on #4335 before closing.
```

---

## Mandatory Self-Audit (Mode A)

1. **Could a brand-new AI session with no project knowledge and no context from this conversation execute this plan to perfection, without asking me anything?**
   - **Yes.** §2 names the repo, branch policy, stack, and exact active vs retired hosts; §5 gives exact `file:line` anchors at `c17fdad8`; §8 locks every design boundary (L1–L9); §9 gives step-by-step edits, dependencies, `lead-only`/`helper-ok` marks, stop-and-ask triggers, verification gates, and a 42-row Adversarial-Cases Table (updated after the independent Codex review); §10 names exact test files and commands; §12 lists tools, hosts, and secret locations without values.
2. **Does the plan carry every piece of background, nuance, and reasoning I currently hold — including what we ruled out and why?**
   - **Yes.** §3 and §6 preserve the live `edge-dev` `LastTaskResult = 1` / stale `info.json` finding, live `hetz` mtime proof, `edge-dev3` erasure ruling, `UPLOAD_LINE_RX` `self_update=failed` bug, `read_upload_report` 3-tuple test contract, `; git push` exit-code bypass, and Windows CI `USERPROFILE` test-isolation trap. §7 explicitly documents all 8 rejected approaches so an implementer does not walk into them.
3. **Is the ultimate goal stated clearly enough that the implementer could make a correct judgment call if a step turns out to be wrong?**
   - **Yes.** §1 states all five user-visible outcomes in plain business English up top and explicitly instructs: *"If any step below conflicts with this goal, the goal wins — stop and flag it on #4335."*

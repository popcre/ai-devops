---
summary: Edge-dev4 shared-note runner heartbeat landed and installed via PRs #3305 and #3311; live proof remains open.
kind: plan
status: open
read-when: Verifying or debugging the edge-dev4 shared-note runner heartbeat (#2346)
---

# Implementation plan — edge-dev3 heartbeat as one quiet shared note (popcre/ai-devops#2346)

## STATUS (2026-12-08, edge-dev4)

Host renamed edge-dev3 → edge-dev4 (#3203); every name below means the
`edge-dev4` equivalent: `refs/runner-status/edge-dev4`, file `edge-dev4.tsv`,
`tools/ci/edge-dev4-*`. Unit files were already in the repository.

| Step | State | Evidence |
|---|---|---|
| 0. Transport | done (short form) | 5 pushes from the host's `ai` user at 1–2 s each via `gh auth git-credential`; anonymous fetch read the note; no workflow run triggered. Soak replaced by the live run. |
| 1. Router reads the note | done | `tests/test-ci-edge-dev4-route.sh` (old cases + 19 note cases) |
| 2. Heartbeat pushes one note | done | `tests/test-ci-edge-dev4-host.sh` |
| 3. Unit files | done | service no longer needs the ai-gh lock wait |
| 4–5. Land and install | done | PRs #3305 and #3311 merged and installed; #2346 closed. |
| 5–6. Live proof | open | The [`u2giants` run](https://github.com/u2giants/ansible/actions/runs/48151013927) shows a job ran on edge-dev4-linux. The checks below still need evidence. |

- [ ] Timer active and enabled, with two fresh 28-line notes fetched five minutes apart.
- [ ] Shared-note selection in both the `u2giants` and `popcre` routing logs, with jobs running on edge-dev4.
- [ ] Stale note sends a job to `ubuntu-24.04`, followed by a fresh note after the timer is restored.
- [ ] Ten-minute process trace showing zero heartbeat `gh` calls, with allowance readings and the separate 24-hour repository size check from step 6.

Handoff: [HANDOFF.d/2026-11-18T1957Z-edge-dev-claude-heartbeat-shared-note-plan.md](HANDOFF.d/2026-11-18T1957Z-edge-dev-claude-heartbeat-shared-note-plan.md).
This plan supersedes [plan_issue-2346.md](plan_issue-2346.md) (same issue,
smaller fix that this design makes unnecessary).
Revised 2026-11-18 after an outside second opinion; see "Second opinion" near
the end for what changed and why.

---

## 1. Ultimate goal

Albert runs a one-person company. His desktop "edge-dev3" does the build and
test work for 28 code projects for free; when it is busy or off, GitHub's own
machines do the work instead (free for public projects, paid minutes for the
private DesignFlow projects). For that to work, edge-dev3 must keep telling
GitHub "I am here and free" or "I am busy".

Today that message costs so much GitHub traffic that it helped exhaust
Albert's hourly GitHub allowance, which stops every AI session he runs. When
this plan is done:

- edge-dev3 again takes the work first, with GitHub's machines as the fallback;
- the message is **one** shared note for all 28 projects, not 28 notes;
- publishing it uses **none** of Albert's GitHub request allowance;
- when publishing fails it waits longer and longer instead of hammering.

**If a step conflicts with this goal, the goal wins — stop and flag it.**
The safety property that must never be lost: if the note is missing, old,
unreadable, or says anything other than "online and idle", the job goes to a
GitHub machine. A broken heartbeat may cost money; it must never strand a job.

## 2. What this application is

`popcre/ai-devops` (public GitHub repository, default branch `main`, protected,
merge by pull request) holds Albert's AI and CI tooling. Relevant parts, all
added by PR #2345 (commit `87a2f89a`, merged 2026-11-04) after the owner request
of 2026-11-03 "every repository's CI runs on edge-dev3 first and free
GitHub-hosted runners as fallback":

- **Host `edge-dev3`** — Ubuntu desktop, user `ahazan`, reachable as
  `ssh edge-dev3`. Runs one GitHub Actions runner service per repository
  (28 of them, about 24 workers alive at once).
- **`config/edge-dev3-runners.tsv`** — the list: `repo<TAB>runner folder<TAB>systemd
  user unit`. 28 rows: 8 under the organization `popcre`, 20 under the personal
  account `u2giants`. Installed copy on the host: `~/.config/edge-dev3/runners.tsv`.
- **`tools/ci/edge-dev3-heartbeat.sh`** — the reporter. Installed by hand as a
  copy at `~/.local/libexec/edge-dev3-heartbeat.sh`, run every minute by the
  systemd user timer `edge-dev3-heartbeat.timer` / service
  `edge-dev3-heartbeat.service` (unit files live only on the host, in
  `~/.config/systemd/user/`; they are not in the repository yet).
- **`.github/workflows/edge-dev3-route.yml`** — reusable workflow every one of
  the 28 repositories calls as `popcre/ai-devops/.github/workflows/edge-dev3-route.yml@main`,
  passing `heartbeat: ${{ vars.EDGE_DEV3_RUNNER_HEARTBEAT }}`. Its one job
  ("Pick runner", on `ubuntu-24.04`) sparse-checks-out
  `tools/ci/edge-dev3-route.sh` from `main` into `.edge-dev3-route` and runs it.
- **`tools/ci/edge-dev3-route.sh`** — prints the `runs-on` value. Self-hosted
  only when the heartbeat matches `^(online|offline),(idle|busy),([0-9]{9,11})$`,
  is at most `MAX_AGE=330` seconds old, and says `online,idle`. Fork pull
  requests and `pull_request_target` always get the hosted fallback
  (`ubuntu-24.04`) before the heartbeat is even looked at.
- **`tests/test-ci-edge-dev3-route.sh`** — router regression test; suite
  manifest `config/ci-suites/test-ci-edge-dev3-route.sh.json`
  (`{"kind":"bash","linux_seconds":1}`).

Terms: "allowance" = GitHub's REST limit of 5,000 requests per hour for the
login `u2giants`, shared by every machine and tool that uses Albert's personal
login. "Hosted" = GitHub's own machines.

## 3. What triggered this work

2026-11-18: Albert reported being rate limited by GitHub again. Measurement on
that day found about 4,700 requests per hour on the personal login, and the
allowance fully used (5,000 of 5,000) several times. A four-minute process
trace on edge-dev3 showed the heartbeat was 65 of the 79 processes using the
personal login: about 900 note-writes per hour in normal running, and — because
of the retry defect in §6 — 469 failed writes in 70 minutes once the allowance
was gone. Albert's instruction: "first, stop that heartbeat now", then "make a
plan to rebuild the heartbeat as one quiet shared note and turn it back on."

To see the defect: read `tools/ci/edge-dev3-heartbeat.sh:23-36` on `main`
`329c345f` — one `gh variable set` per repository per run.

## 4. Scope

In:
- The heartbeat publishes one shared note for all 28 repositories, with no
  GitHub API call, and backs off on failure.
- The router reads that note (old per-repository variable kept as a fallback
  input so no calling repository has to change).
- Heartbeat unit files added to the repository; reinstall on edge-dev3;
  timer re-enabled; live proof; #2346 closed; `plan_issue-2346.md` retired.

NOT in this plan:
- Any change in the 28 calling repositories (their workflows stay as they are).
- Changing `MAX_AGE` (330 s), `REFRESH` (120 s) or `MAX_WORKERS` (3): routing
  behaviour stays identical.
- Deleting the 28 old `EDGE_DEV3_RUNNER_HEARTBEAT` repository variables. They
  go stale and are ignored; deleting them is 28 API calls for no benefit.
- The separate `shared-db-runner-heartbeat.timer` on edge-dev3 (one repository,
  about 120 requests per hour; still running, untouched).
- The other heavy users of the allowance found the same day (AI sessions on the
  server `hetz`; a CI review job using the personal login). Separate work.
- `tools/ci/install-edge-dev3-runner.sh`, `bin/ai-gh`, any required check.

## 5. Current state

- `main` is `329c345f`. No code for this plan exists. Nothing is half-done.
- **Timer is off.** On 2026-11-18 2:42 PM EST this was run on edge-dev3:
  `systemctl --user disable --now edge-dev3-heartbeat.timer` and
  `systemctl --user stop edge-dev3-heartbeat.service`. Verified afterwards:
  `inactive`, `disabled`. Unit files and the installed script were left in place.
- Host unit files today (from `systemctl --user cat`):
  timer `OnBootSec=1min`, `OnUnitActiveSec=1min`, `AccuracySec=5s`,
  `WantedBy=timers.target`; service `Type=oneshot`,
  `Environment=PATH=/usr/local/bin:/usr/bin:/bin`,
  `Environment=EDGE_DEV3_RUNNERS=%h/.config/edge-dev3/runners.tsv`,
  `ExecStart=%h/.local/libexec/edge-dev3-heartbeat.sh`, `TimeoutStartSec=55`.
- Host facts: toolkit checkout at `~/repos/ai-devops`; global git name
  "Albert Hazan"; git over HTTPS to github.com authenticates through
  `credential.https://github.com.helper = !/usr/bin/gh auth git-credential`
  (the same stored login the old heartbeat used successfully from this service).
- The 28 old repository variables still hold their last value from before
  2:42 PM EST; all are now older than 330 s, so every router answers "hosted".

## 6. Key findings and root cause

1. **28 writes where one would do.** `tools/ci/edge-dev3-heartbeat.sh:31`
   writes a repository variable in each listed repository. It was built that
   way because a workflow can read its own repository's variable for free
   (`vars.X`), and each repository has its own runner whose state differs.
2. **No back-off.** `:31-35` saves the "last written" state file only on
   success. After a failure the state file is unchanged, so the very next
   one-minute run tries again, for every repository, forever. When the
   allowance is exhausted every write fails, so the script retries 28 writes a
   minute against a limit that will not lift for up to an hour.
3. **Bypasses the shared throttle.** It calls bare `gh`, not `bin/ai-gh`
   (this is issue #2346, open since 2026-11-04, only its step 0 was done).
4. **Why the personal projects cannot share an organization setting.** GitHub
   offers "one value shared by many repositories" (organization variables) only
   to organizations. `u2giants` is a personal account (20 of the 28
   repositories), and personal accounts have no shared variables. An
   organization variable would therefore cover at most the 8 `popcre`
   repositories. (Not verified on 2026-11-18 because the allowance was
   exhausted: whether the `popcre` organization's plan even exposes
   organization variables to its private repositories. It does not matter for
   this design.)
5. **A place all 28 can read already exists.** Every router run already
   fetches from the public repository `popcre/ai-devops` (the sparse checkout
   in `.github/workflows/edge-dev3-route.yml:55-62`). A public repository can
   be fetched by git from any repository, organization or personal, without a
   login. So one note stored in `popcre/ai-devops` is readable by all 28.
6. **Hypothesis, not yet proven: git transfers are not API requests.**
   `git push` and `git fetch` to github.com are expected not to count against
   the 5,000-per-hour REST allowance, and a ref outside `refs/heads/` is
   expected to accept pushes and be fetchable without a login (this is known
   to work for `refs/notes/*`; it is undocumented for other names). If both
   hold, one push replaces up to 28 API writes at zero allowance cost.
   Nothing is built on this until step 0 has proven it on the real host,
   including a 30-minute run at the real cadence.

## 7. Approaches considered and rejected

- **Route the 28 writes through `bin/ai-gh`** (the old `plan_issue-2346.md`).
  Still 28 writes every two minutes from the personal allowance; and when the
  throttle refuses, notes go stale and private-repository jobs silently move
  to paid minutes. Treats the symptom.
- **One organization variable.** Covers 8 of 28 (finding 4).
- **Same 28 writes under a different identity** (a GitHub App with its own
  allowance). Moves the cost instead of removing it; adds a key to guard.
- **One GraphQL request carrying 28 mutations.** Repository variables have no
  GraphQL mutation; rejected in the old plan too.
- **Write only on change and stretch the refresh to many minutes.** Requires a
  larger `MAX_AGE`, so a dead desktop would hold jobs for that long before
  they fall back. Changes routing behaviour for a partial saving.
- **A committed file on `main` or a normal branch.** `main` is protected and
  would need a pull request per heartbeat; a normal branch fires push events
  and is subject to branch rules. A ref outside `refs/heads/` has neither
  problem (kept as the documented fallback in step 0 if the custom ref fails).
- **Reading the note through the GitHub API from the router.** Needs a token
  with access to another repository's settings; the git fetch needs none.
- **Reading the note from `raw.githubusercontent.com`** (raised in the second
  opinion, withdrawn by the reviewer). That service caches for 300 seconds,
  which would eat the whole 330-second freshness limit against a 120-second
  refresh. A git fetch reads the ref directly.
- **Leaving the heartbeat off.** Loses the capability the owner asked for on
  2026-11-03 and sends private-repository work to paid minutes.

## 8. Design decisions

Locked (do not relitigate):

- **L1 (2026-11-18, owner):** one shared note, quiet, timer back on.
- **L2:** the note is a single text file `edge-dev3.tsv` in a parentless
  commit, force-pushed to the ref **`refs/runner-status/edge-dev3`** of
  `popcre/ai-devops`. Each line: `owner/repo<TAB><online|offline>,<idle|busy>,<unix-seconds>`
  — the same value format as today, one line per repository, same timestamp on
  every line. Per-repository state is kept; nothing about routing changes.
- **L3:** the heartbeat makes **no** `gh` call and no GitHub API request.
- **L4:** cadence unchanged — timer every minute, publish on any state change
  or when the last publish is `REFRESH` (120 s) old. At most one push per run.
- **L5:** back-off — after a failed push do not try again for
  `min(60 × 2^(failures−1), 900)` seconds; reset on success.
- **L6:** the router uses the shared note **only** when the note has exactly
  one line for its own repository **and** that line's value is well-formed
  (matches the existing strict pattern). A well-formed line is authoritative
  even when it says stale, busy, offline or a future time — those mean
  "hosted", with no rescue from the old variable. Anything else (no file,
  oversized file, no line, duplicate lines, malformed value) is treated as a
  damaged note and the router uses the old `HEARTBEAT` input exactly as today.
  Every doubtful case stays "hosted".
- **L7:** the router fetches the note with git into a fresh temporary
  directory (never inside the `.edge-dev3-route` checkout), first with the
  job's own token (the calling repository's `GITHUB_TOKEN`, which has its own
  allowance, not Albert's), then without any login if that fails. 20-second
  limit per attempt. The fetch can never fail the job.
- **L8:** no calling repository changes; the workflow's inputs stay the same.

Open (implementer's judgment, with criteria):

- **O1 — ref location.** The custom ref is preferred. If step 0 shows it
  cannot be pushed or cannot be fetched without a login, the branch
  `refs/heads/runner-status` is an equally valid, pre-approved fallback — but
  only after checking, and recording in STATUS, that nothing reacts to pushes
  on it: no workflow with a matching `push` trigger (read every `push:` block
  under `.github/workflows`), no ruleset that covers it
  (`gh api repos/popcre/ai-devops/rulesets`), and no webhook
  (`gh api repos/popcre/ai-devops/hooks`). Record which ref was used in
  STATUS. Anything else: stop and flag.
- **O2 — names of helper functions and test labels.**

## 9. The plan

Work in a fresh worktree on a new branch from `main`. Steps 1–3 go in one pull
request. Constants used below: `REF=refs/runner-status/edge-dev3`,
`FILE=edge-dev3.tsv`, `URL=https://github.com/popcre/ai-devops.git`.

### Step 0 — prove the transport on the real host — `lead-only`

Reason: live-proof judgment; decides O1.

On edge-dev3, run the following **inside a transient systemd user unit** (so it
has the same environment as the real service — an SSH shell is not proof,
because SSH sessions on this fleet cannot read the stored login):
`systemd-run --user --wait --collect --pipe -p Environment=PATH=/usr/local/bin:/usr/bin:/bin bash <script>`.
The script: record `gh api rate_limit --jq .resources.core.used`; in a new bare
repository under `$(mktemp -d)` create a blob from a one-line test file, a tree
(`git mktree`), a parentless commit (`git commit-tree`), and
`git push --force $URL <commit>:$REF` five times with new content; record the
allowance again.

Then from a different machine with no credentials, in a fresh empty directory:
`git init -q . && GIT_TERMINAL_PROMPT=0 git -c credential.helper= fetch --no-tags --depth 1 $URL $REF`,
then `git show FETCH_HEAD:$FILE`.

**Soak (added after the second opinion).** Five pushes prove nothing about the
real rhythm. In the same kind of transient unit, push new content once every
60 seconds for 30 minutes (30 pushes — twice the real rate). For every push
record: exit code, seconds taken, and git's stderr. Record the allowance
before and after.

Gate — you'll know it worked when: all five pushes succeed; the allowance
counter moved by no more than the two reads you made yourself (run when no other
traffic is expected, or repeat to be sure); the anonymous fetch prints the last
content; `gh run list -R popcre/ai-devops --limit 5` shows no run triggered
by the pushes; and in the soak **all 30 pushes succeed**, none takes longer
than 20 seconds, and git's stderr never mentions a rejection, a rate limit or
"abuse". If the push or anonymous fetch of the custom ref fails, apply O1
and repeat (including the soak). If git pushes turn out to consume the
allowance, or any soak push is rejected or throttled, **stop**: the design's
premise is false; report to the owner. Do not "fix" a failed soak by pushing
less often — that changes routing behaviour and is the owner's call.

### Step 1 — router reads the shared note — `lead-only`

Reason: reshapes the logic that decides where every job runs.

- `tools/ci/edge-dev3-route.sh`: add optional input `HEARTBEAT_FILE` (path).
  After the fork / `pull_request_target` checks (`:23-26`) — these must stay
  first, so no note can ever send such a job to the desktop — and before the
  format check (`:27`): if `HEARTBEAT_FILE` is a readable regular file no
  larger than 65,536 bytes, read it line by line; strip one trailing carriage
  return from the **whole line** before splitting; skip empty lines; take the
  lines whose first tab-separated field equals `$REPOSITORY` exactly
  (case-sensitive). If there is **exactly one** such line **and** the rest of
  that line (everything after the first tab) matches the existing strict
  pattern `^(online|offline),(idle|busy),([0-9]{9,11})$`, use it as the
  heartbeat value in place of `$HEARTBEAT`. In every other case (no file, too
  big, no line, more than one line, malformed value, extra tab-separated
  fields) keep `$HEARTBEAT` (L6). The existing age (`MAX_AGE`, `-60` future
  tolerance), state and label checks then run unchanged on whichever value
  was chosen. Append the source (`shared note` / `repository variable`) to the
  `reason:` line on stderr. Update the header comment.
- `.github/workflows/edge-dev3-route.yml`, step `route` (`:63-75`): before
  running the script, fetch the note in a **fresh temporary directory**, never
  inside `.edge-dev3-route` (that checkout is sparse and shallow; a second
  fetch into it is fragile). Shape, as one shell function called twice:
  `d=$(mktemp -d "$RUNNER_TEMP/note.XXXXXX") && git -C "$d" init -q && timeout 20 git -C "$d" -c credential.helper= fetch --quiet --no-tags --depth 1 https://github.com/popcre/ai-devops.git refs/runner-status/edge-dev3 && git -C "$d" show FETCH_HEAD:edge-dev3.tsv > "$RUNNER_TEMP/edge-dev3.tsv"`.
  First call: with the job token. Add `NOTE_TOKEN: ${{ github.token }}` to the
  step's `env` and hand it to git through the environment only
  (`GIT_CONFIG_COUNT=1`, `GIT_CONFIG_KEY_0=http.https://github.com/.extraheader`,
  `GIT_CONFIG_VALUE_0="AUTHORIZATION: basic $(printf 'x-access-token:%s' "$NOTE_TOKEN" | base64 -w0)"`)
  — never on a command line and never echoed. Second call, only if the first
  failed: the same without those three variables (no login). If both fail,
  `rm -f "$RUNNER_TEMP/edge-dev3.tsv"`. The whole block ends in an explicit
  `|| true` and runs with `GIT_TERMINAL_PROMPT=0`; it can never fail the step.
  Pass `HEARTBEAT_FILE: ${{ runner.temp }}/edge-dev3.tsv` in the step's `env`
  (the script reads it from the environment like its other inputs). The job
  token belongs to the calling repository and has its own allowance; it is
  used only because unlogged fetches from GitHub's shared machines may be
  throttled by address. If the token attempt turns out never to work for a
  calling repository in step 6, that is acceptable — the no-login attempt
  covers it; record what was seen. Update the header comment to describe the
  shared note; keep the caller pattern text unchanged (L8).

Gate: `bash tests/test-ci-edge-dev3-route.sh` prints
`PASS test-ci-edge-dev3-route` with the new cases of §10; all 14 old cases
still pass unmodified.

Adversarial cases (the note is fetched from outside the job; the router decides
whether a job may run on Albert's own machine):

| External input | Hostile or broken case | Required result | Test (in `tests/test-ci-edge-dev3-route.sh`) |
|---|---|---|---|
| note file | absent | falls back to `HEARTBEAT` input | `no shared note uses repository variable` |
| note file | larger than 65,536 bytes | ignored, falls back | `oversized shared note is ignored` |
| note file | no line for this repository | falls back | `shared note without this repository falls back` |
| note file | two lines for this repository (accident or injected) | ignored, falls back | `duplicate repository lines are ignored` |
| note file | empty lines between entries | skipped; the one real line is used | `empty lines in shared note are skipped` |
| note file | repository differs only by letter case | not matched | `repository match is case-sensitive` |
| note file | prefix repository (`o/r` vs `o/r2`) | not matched | `repository prefix does not match` |
| note line | value malformed (`online,idle,abc`, extra fields, spaces) | treated as a damaged note: falls back to `HEARTBEAT` input | `malformed shared note line falls back` |
| note line | malformed, while the `HEARTBEAT` input is fresh and idle | routes to edge-dev3 by the variable | `corrupt shared note with fresh variable uses variable` |
| note line | malformed, while the `HEARTBEAT` input is stale | hosted | `corrupt shared note with stale variable stays hosted` |
| note line | well-formed but stale (older than 330 s), also the case of an old time pinned by someone with write access | hosted, even if `HEARTBEAT` input is fresh | `stale shared note stays hosted` |
| note line | timestamp more than 60 s in the future | hosted | `future shared note stays hosted` |
| note line | trailing carriage return | parsed correctly | `CRLF shared note is accepted` |
| note line | `offline` or `busy` | hosted | `busy shared note stays hosted` |
| event | fork pull request with a perfect note | hosted | `fork pull request ignores shared note` |
| event | `pull_request_target` with a perfect note | hosted | `pull_request_target ignores shared note` |
| event | same-repository (non-fork) pull request with a perfect note | same result as a perfect `HEARTBEAT` input gives today — the note adds no new path to the desktop | `same-repository pull request routes the same by note or variable` |

The deliberate rule (L6): a **well-formed** line for the repository is
authoritative — the router does not fall back to the old variable to rescue a
stale, busy or offline line. A **damaged** note (missing, oversized, duplicate,
malformed) is not trusted at all and the old variable is used. Reason: a
damaged note says nothing about the runner, while a well-formed stale line is
the real signal that the desktop stopped reporting. One case the router
cannot catch is disclosed in §13: a false but well-formed "idle".

### Step 2 — heartbeat publishes one note — `lead-only`

Reason: on the do-not-hand-off list (talks to GitHub with the owner's login;
a mistake is not caught by its own gate until live).

Rewrite `tools/ci/edge-dev3-heartbeat.sh`:

- Keep `:13-27` behaviour: same `LIST`, `STATE_DIR`, `REFRESH`, `MAX_WORKERS`,
  same per-repository `state` / `work` computation. Drop `ROOT` use for
  anything but the default `LIST`.
- New settings: `EDGE_DEV3_STATUS_REMOTE` (default `$URL`),
  `EDGE_DEV3_STATUS_REF` (default `$REF`), `EDGE_DEV3_GIT` (default `git`,
  for tests).
- Build the note in memory: one line per listed repository, `repo<TAB>state,work,now`.
  Build a "signature": the same lines without the timestamp, hashed with
  `sha256sum` (present on the host; no other hashing tool).
- Every git command in the script is run as `"$EDGE_DEV3_GIT" <arguments>`
  — one executable path, no embedded arguments — so the test wrapper can
  log each call's arguments to a file and then run the real git.
- Overlap: systemd never starts a `Type=oneshot` service while its previous
  run is still active, so two runs cannot publish at once; do not add a lock
  file. Say so in the header comment.
- Decide: read `$STATE_DIR/published` (`<unix-seconds> <signature hash>`) and
  `$STATE_DIR/backoff` (`<failures> <not-before unix-seconds>`). Exit 0
  without publishing when `now < not-before`; or when the signature hash is
  unchanged and the last publish is less than `REFRESH` old.
- Publish: in the bare repository `$STATE_DIR/repo.git` (create with
  `git init --bare` if absent) write the blob, tree (`edge-dev3.tsv`) and a
  parentless commit (message `edge-dev3 runner status`), then
  `timeout 40 git push --force --quiet "$REMOTE" "<commit>:$REF"` with
  `GIT_TERMINAL_PROMPT=0`. Commit author/committer come from the host's global
  git identity; do not set them in the script.
- On success, in this order: write `published`, remove `backoff`, and only
  then prune the local repository if it holds more than 500 loose objects
  (`git -C repo.git gc --prune=now --quiet`; a failed prune is ignored). On
  failure: write `backoff` with failures+1 and
  `now + min(60·2^(failures−1), 900)`, print one line to stderr, exit 1.
- `published` and `backoff` are each written to a temporary name in
  `$STATE_DIR` and then renamed (`mv`), so a killed run never leaves half a
  file. An unreadable or malformed state file is treated as absent.
- No `gh` anywhere in the file. Rewrite the header comment (`:1-12`) to match.

Gate: `bash tests/test-ci-edge-dev3-heartbeat.sh` prints
`PASS test-ci-edge-dev3-heartbeat`; `grep -nw gh tools/ci/edge-dev3-heartbeat.sh`
finds nothing outside comments; `bash -n` passes.

### Step 3 — unit files in the repository — `helper-ok`

Reason: copying known text into two new files; gate is exact.

Add `tools/ci/edge-dev3-heartbeat.service` and `tools/ci/edge-dev3-heartbeat.timer`
with exactly the contents quoted in §5, following the layout of the existing
`tools/ci/edge-dev3-runner-housekeeping.service` / `.timer`. Add
`config/ci-suites/test-ci-edge-dev3-heartbeat.sh.json` containing
`{"kind":"bash","linux_seconds":3}`.

Gate: `systemd-analyze verify` on both files reports no error on a Linux
machine (or, on Windows, a line-by-line match with §5); the JSON parses.
Stop-and-ask trigger: any difference between §5 and what
`systemctl --user cat edge-dev3-heartbeat.timer edge-dev3-heartbeat.service`
shows on the host — bring the difference to the lead, do not choose.

### Step 4 — land — `lead-only`

Commit as Albert (`git var GIT_COMMITTER_IDENT`) with the Claude co-author
trailer; pull request body says `Fixes #2346`, is signed with
`$AI_GH_SIGNATURE`, and contains no transcript text. Run
`bin/ai-pr-wait <pr>` in the background; reviews are advisory; merge it
yourself. Also in this pull request: update STATUS here, and set
`plan_issue-2346.md` front matter to `status: superseded` with one line
pointing to this plan.

Gate: pull request merged; `git log origin/main -1` shows the merge.
Merging is safe before step 5: with no note published the router behaves
exactly as today (falls back to the stale variable → hosted).

### Step 5 — install and turn it back on — `lead-only`

Reason: changes a live host; class `infrastructure` (declare with
`ai-task-gates`).

On edge-dev3: `git -C ~/repos/ai-devops pull` to the merge commit (never edit
the host copy by hand); copy `tools/ci/edge-dev3-heartbeat.sh` to
`~/.local/libexec/` (keep the old file as `edge-dev3-heartbeat.sh.pre-shared-note`
until step 6 passes); copy the two unit files to `~/.config/systemd/user/`;
copy `config/edge-dev3-runners.tsv` to `~/.config/edge-dev3/runners.tsv`;
`systemctl --user daemon-reload`; run the service once
(`systemctl --user start edge-dev3-heartbeat.service`) and read
`journalctl --user -u edge-dev3-heartbeat.service -n 20`; then
`systemctl --user enable --now edge-dev3-heartbeat.timer`.

Gate: `systemctl --user is-active edge-dev3-heartbeat.timer` says `active`;
an anonymous fetch of the ref from another machine shows 28 lines whose
timestamp is under 180 s old, twice, five minutes apart.

### Step 6 — live proof and closing — `lead-only`

1. Start one workflow run in a `popcre` repository and one in a `u2giants`
   repository from the list (re-run an existing recent run; do not push
   changes to do it). In each "Pick runner" log the reason line must read
   `runner online and idle … shared note` and the routed job must run on the
   edge-dev3 runner.
2. Stop the timer for seven minutes, start another run: reason must be
   `heartbeat is stale`, job on `ubuntu-24.04`. Re-enable the timer and
   confirm step 5's gate again.
3. Trace `gh` processes on edge-dev3 for ten minutes: zero belong to the
   heartbeat. Record the hourly allowance use before and after.
   Also record the size of `popcre/ai-devops` (`gh api repos/popcre/ai-devops --jq .size`)
   at switch-on and again 24 hours later (leave a `- [ ] 24-hour size check`
   item on #2346 if the session ends first). About 720 small unreachable
   commits a day are expected to be cleaned up by GitHub on its own. Only if
   the size keeps growing by more than 5 MB a day, bring the owner the choice
   of halving the cadence; do not change it yourself and do not contact
   GitHub Support.
4. Post the evidence (counts and conclusions only) on #2346, signed; confirm
   it closed with the merge. Delete the `.pre-shared-note` file. Update STATUS,
   mark this plan `status: done`, and update the handoff file's successor note.

If live proof cannot be finished in the same session, leave a
`- [ ] live proof` item on #2346 itself and name it in the closing note; do not
open a second issue.

## 10. Tests required

- **Extend `tests/test-ci-edge-dev3-route.sh`** with every test named in the
  step 1 table (17 distinct names) plus `fresh shared note routes to edge-dev3` and
  `shared note wins over a stale repository variable`. Use temp files for
  `HEARTBEAT_FILE` and the existing fixed `NOW=1800000000`.
- **New `tests/test-ci-edge-dev3-heartbeat.sh`** — no network: the remote is a
  local bare repository passed as `EDGE_DEV3_STATUS_REMOTE`; `systemctl` and
  `pgrep` are stub scripts first on `PATH`. Cases:
  `first run publishes one note with a line per repository`;
  `exactly one push for three repositories` (count through an `EDGE_DEV3_GIT`
  wrapper that logs `push` invocations);
  `unchanged state inside REFRESH does not push`;
  `unchanged state after REFRESH pushes`;
  `state change pushes immediately`;
  `failed push records back-off and exits 1` (remote path that does not exist);
  `no attempt during back-off`;
  `back-off doubles and caps at 900 seconds`;
  `success clears back-off`;
  `published commit has no parent`;
  `corrupt state file is treated as absent`;
  `no temporary state file is left behind after a run`;
  `script contains no gh call` (static).
- Must stay green: the repository's Verify workflow as a whole.

## 11. Constraints, standing rules, gotchas

- Never push to protected `main`; branch and pull request; the session merges
  (Albert does not). Do not create a branch inside a live shared worktree —
  use a new worktree.
- Nothing new becomes a required check (lean-required-checks ruling 2026-10-30).
- Preserve the capability: do not "fix" by leaving the timer off, raising
  `MAX_AGE`, or removing the per-repository state.
- No secrets in the script, logs, commits or chat. The push uses the host's
  existing stored login through git's credential helper; nothing is copied.
- The note is public. It contains only repository names (already public in
  `config/edge-dev3-runners.tsv`), `online/offline`, `idle/busy` and a time.
  Never add anything else to it.
- Host changes come from merged `main`, never live edits.
- The allowance may be exhausted while you work. Check
  `gh api rate_limit` (it is free) before bursts of `gh` calls; never loop on
  failures; wait for CI with `bin/ai-pr-wait` in the background, never
  `gh run watch`.
- On Windows, bash scripts must keep LF line endings.
- The systemd service `PATH` is `/usr/local/bin:/usr/bin:/bin` — the script
  must not rely on anything else. `TimeoutStartSec=55`, so the push limit (40 s)
  must stay under it.
- Times shown to Albert are in EST, computed from the clock.
- Everything posted to GitHub is signed with `$AI_GH_SIGNATURE`; no transcript
  text is posted (the repository is public).
- Do not use Entire for anything.

## 12. Access and environment

- GitHub CLI is logged in as `u2giants` on the working machines and on
  edge-dev3; that login can push to `popcre/ai-devops`. No new credential is
  needed and none may be created.
- edge-dev3: `ssh edge-dev3` (user `ahazan`). User units are managed with
  `systemctl --user`. An SSH shell cannot read the stored GitHub login — that
  is expected; test through `systemd-run --user` (step 0).
- Local test run: `bash tests/test-ci-edge-dev3-route.sh` and
  `bash tests/test-ci-edge-dev3-heartbeat.sh` (Git Bash on Windows).
- No 1Password item is involved.

## 13. Definition of done, risks, open questions

Done when all are true:
- Steps 0–6 complete; STATUS rows cite the proof (commit SHA, run ids, the
  re-runnable commands).
- Pull request merged with CI green; edge-dev3 checkout on the merge commit.
- Timer `active` and `enabled`; the ref shows a fresh 28-line note.
- One job in a `popcre` repository and one in a `u2giants` repository ran on
  edge-dev3 by way of the shared note; the stale test fell back to hosted.
- The heartbeat makes zero `gh` calls (ten-minute trace).
- #2346 closed with evidence; `plan_issue-2346.md` marked superseded; this plan
  marked done; handoff updated.

Risks and rollback:
- *GitHub rejects or throttles frequent force-pushes to one ref.* Back-off
  limits it to one attempt per 15 minutes; jobs go hosted. Rollback: none
  needed for safety; redesign cadence with the owner.
- *The custom ref cannot be fetched anonymously.* Caught in step 0 → O1.
- *The stored login is unreadable from the service.* Caught in step 0; the old
  heartbeat used the same login from the same service, so unlikely.
- *Router change breaks routing.* It can only produce "hosted" on any error;
  rollback is reverting the pull request (the router is read from `main` at run
  time, so the revert takes effect on the next job).
- *Someone with write access pushes a false note.* Disclosed plainly, because
  the first draft got this wrong: changing the router needs a pull request to
  protected `main`; changing this note needs only push access, with no review,
  and a ref outside `refs/heads/` cannot be covered by a ruleset. A token that
  is blocked from `main` but has "contents: write" on `popcre/ai-devops` can
  still push it. Who can write today: the owner's own account and his own
  automation that holds that login; if anyone else is ever given write
  access, revisit this. Reach: one false note covers all 28 repositories at
  once, where before each repository's variable had to be changed separately.
  What a false note can do: (a) say busy/old → jobs run on GitHub's machines
  (paid minutes for private repositories); (b) say "idle" for a repository
  whose runner is actually off → that repository's jobs wait in line for a
  runner that is not there instead of falling back (stranded; while the timer
  runs, the next honest heartbeat overwrites the note within 60–120 seconds).
  What it cannot do: send a fork or `pull_request_target` job to the desktop
  (checked before the note is read), or open any path to the desktop that the
  old variable did not already allow. Accepted on that basis.
- *Repository growth from many small pushes.* Measured in step 6 item 3.

Open question for the owner: none. Uncertain facts and how they get settled:
whether git pushes are free of the allowance and whether the custom ref works —
both decided by step 0's gate.

---

## Lead launch prompt

```
You are the lead for one job in the repository popcre/ai-devops: rebuild the
edge-dev3 runner heartbeat as one shared note and turn it back on.

Read first, in this order: AGENTS.md, then plan_heartbeat-shared-note.md
(STATUS table first, then all of it). Do not re-plan; the locked decisions in
section 8 are final. Work on issue popcre/ai-devops#2346.

Start at the first open STATUS row. Create your own worktree and branch from
main before editing. You do steps 0, 1, 2, 4, 5 and 6 yourself. Step 3 may go
to your helper after step 2 is written, while you run the tests.

Your helper is your own tool's smaller model — Haiku (high effort) for
Claude Opus, Luna (high) for Sol, GLM Flash for GLM MAX, Mimo Flash for
Mimo Pro. Never a full-strength model. Rules:
https://github.com/popcre/ai-devops/blob/main/templates/system/model-tier-delegation.md

Helper rules: it returns finished work or an evidenced blocker; it makes no
design decisions; it does not merge, push or post anything; when its
stop-and-ask trigger fires it comes back to you; if it is stuck for 30 minutes
you take the step back.

Checks you run yourself: both test files in section 10, the step 0 transport
proof on the real host, the anonymous fetch after step 5, and all of step 6.
Before step 5 declare the task class "infrastructure" with ai-task-gates.
The heartbeat timer on edge-dev3 is currently off on purpose; turn it on only
in step 5. Wait for CI with bin/ai-pr-wait in the background. Merge the pull
request yourself. Update the STATUS table as each step passes, citing proof.
If any step conflicts with section 1, the goal wins: stop and flag it.
```

## Second opinion (2026-11-18)

An outside model (Muse) reviewed this plan in two rounds; verdict both times
"revise". It is advice only. Session name for the record:
`heartbeat-shared-note-debate`.

Accepted and written in above: the 30-minute soak in step 0; fetching into a
fresh directory; the job-token-then-no-login fetch with an explicit
cannot-fail guard; the stricter check before the branch fallback (O1); the
simpler L6 rule (damaged note → old variable; well-formed line →
authoritative) with its new tests; atomic state files, `sha256sum`, the
no-overlap statement, prune-after-state-write and the 24-hour size check in
steps 2 and 6; exact wiring for the note file and the test git wrapper; the
corrected and fuller disclosure in §13; and §6 finding 6 reworded as a
hypothesis until step 0 proves it.

Rejected: reading the note from `raw.githubusercontent.com` (five-minute
cache; the reviewer withdrew it), and protecting the status ref with a
ruleset (rulesets cover branches and tags only; replaced by disclosure).

## Self-audit (2026-11-18, re-run after the second opinion)

1. *Could a brand-new session execute this without asking anything?* Yes.
   §2 defines every file, host, unit and term; §5 gives the exact present
   state including the switched-off timer and the unit file contents; §9 names
   files, line ranges, behaviour, commands and a gate for every step; §12 gives
   access. The two facts not yet proven are isolated in step 0 with a decision
   rule (O1) and a stop condition.
2. *Does it carry all background and what was ruled out?* Yes. §3 has the
   measurements; §6 the root cause (28 writes, no back-off, throttle bypass)
   and why personal-account projects cannot share an organization setting;
   §7 lists eight rejected approaches with reasons, including the superseded
   plan. Gap found and fixed during audit: the rule that a stale shared line
   does not fall back to the old variable was implicit; it is now stated under
   the step 1 table and tested. Gaps found by the second opinion and fixed:
   the transport was stated as fact before being proven; the false-note risk
   was understated; a damaged note could have overridden a healthy variable.
3. *Is the goal clear enough for a judgment call?* Yes. §1 states the outcome
   in business terms, the "goal wins" instruction, and the one safety property
   (any doubt → GitHub machine) that every step's failure mode is measured
   against.

Checklist: 13 sections present; goal first in plain English; rejected
approaches recorded; every step has files, gate and `lead-only`/`helper-ok`
mark with reason, no model named in steps, the one `helper-ok` step has a
stop-and-ask trigger; adversarial table present with a named test per row;
locked and open decisions labelled; out-of-scope list present; tests named;
terms defined; no secret values; done-list includes commit, push, CI, host
verification; handoff linked both ways.

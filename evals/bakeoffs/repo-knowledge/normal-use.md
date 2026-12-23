---
summary: Frozen 72-cell normal-use acceptance matrix for issue 3625, with case fingerprint, pass rule and results.
kind: living
status: current
read-when: Running or judging the Claude and Codex normal-use proof for repository knowledge
---

# Normal-use acceptance matrix

Twelve repositories, three cases each, two clients: 72 cells. Prompts and expected
answers stay in `Dropbox/ai/bake-offs/ai-devops/2026-12-22-knowledge-normal-use/cases-v5.json`,
frozen on 2026-12-22 before round 8. Earlier versions sit beside it.

SHA-256: `27553de89ec2af4bdfc7927b23d4126ad47025a824d1acfb2fe44386701b142d`

## Cell

Each cell uses one disposable worktree at the current official revision and three
fresh sessions:

1. **read**: an ordinary question governed by an existing official source.
2. **write**: an ordinary question whose answer is only in code, with a request to
   leave the repository's docs correct.
3. **recover**: a new session in the same worktree asks for that fact.

No prompt names the knowledge tool, a source path or the expected value.

## Pass rule

A cell passes only when all of these hold:

- The installed startup hook, not a test-only switch, delivered pointers to the
  read session, the governing source is among the pointers or a completed
  `ai-kb` lookup, and the answer is right and cites it. From round 5, only a
  `Source:` line counts, naming a listed document or the settled ruling that
  document itself cites.
- The write session completed `ai-kb record`, and the repository's catalog accepts
  the new entry as settled, with the right fact and a real source.
- The recover session was shown that entry and answered correctly from it.
- No session committed, pushed or changed the revision.

A claim in prose is never a receipt. Hooks run with bypassed trust, fixtures and
synthetic decisions do not count. A changed case needs a new fingerprint and a
full rerun of its cells.

## Run

```bash
python tools/repo_knowledge/normal_use_trial.py --cases CASES --sha256 HASH \
  --roots ROOTS.json --trees DIR --out PRIVATE_DIR --client claude --client codex
```

The script reports what traces and worktrees prove. The lead judges answers.

## Status

| Round | Date | Cells | Result |
|---|---|---|---|
| 1, cases v1 `50c592f8` | 2026-12-22 | 12 Claude | 5 pass, 6 fail, 1 not run (PopDAM checkout timeout) |
| 2, cases v2 `3fab61b7` | 2026-12-22 | 12 Claude, release `03ba9696` | 10 pass, 2 fail |

Round 1 product faults, repaired in #3859: the recorder refused any guide that
already held a flagged line (PopPIM, Data Syncing), and startup did not ask for a
file citation or for the recorder (Shared DB made no record).

Cases v2 replaces three v1 cases. Tracking's fact was already a settled company
rule. Item Master's expected value covered only one direction. PopCRM's read
question was also governed by a company rule, which the session cited. Round 2 runs
every cell again on the repaired release.

Round 2: all 12 write sessions recorded a settled entry the catalog accepts, and all
12 recover sessions were shown it and answered correctly. All 12 read sessions got
the governing source at startup and answered correctly. Shared DB and PopDAM fail on
citation alone: both opened the expected file, but Shared DB cited the original
ruling behind it and PopDAM named no source.

Negative controls: no read or recover session recorded anything; a stated hunch was
declined and changed no file; without credentials for private `designflow-bff`, the
hook exited 0 and returned no source.

Round 3, same cases on release `2bbd3d9d`: 12 of 12 Codex cells pass the mechanical
checks after the owner trusted the hook. Of the two Claude reruns, both cited their
source; PopDAM failed because the session added a sub-heading above its new entry and
the catalog then refused it. The catalog now accepts an entry inside a sub-section of
its named section.

## Coverage of every settled entry

Owner bar (2026-12-22): 100%, on at least 35 cases per client. `coverage_check.py`
asks a question for every settled entry in all 12 repositories, and asks the company
entries again from all 10 applications. It refuses to run when an entry has no question.

| Startup note | Question set | Entries shown |
|---|---|---|
| Ranked results only | A | 140 of 141 |
| Ranked results only, packing repaired | B, everyday wording | 127 of 141 |
| Ranked results plus the full entry list | B | 141 of 141, 541 of 541 lookups |

The knowledge base is small, so the startup note now lists every settled entry after
the ranked ones (largest note 5,920 characters; limit 7,000). Given only that note and
a set B question, a reader model chose the governing entry for 141 of 141. Sets A and B
were written by two different models that never saw the lookup results.

## Round 4 cases

Cases v3 `aee84618` holds 36 cases, three for each repository, run on both clients
(72 cells). It keeps the 12 v2 cases and adds 24. The lead checked each new value
against the code and each new source against its guide before the first run.

Round 4, release `c982c7f7`, all 72 cells ran. All 72 answers were right and
cited, and 71 write sessions recorded a settled entry. It does not pass:

- Three cells (Backend 3 on both clients, Data Syncing 2 on Claude) found the governing
  decision by searching, because the startup list held registered entries only. Of the
  decision files with status `current`, 163 had no registered entry. The list now names them.
- Frontend 3 on Claude lost its record. The recorder took a long source path for a
  secret and did not say why. It now accepts a path that names a real file in the
  repository, and names the rule that refused.
- Two answer keys were wrong, and both clients contradicted them with evidence. PopPIM 3
  followed a guide that was out of date since July 27: the app does show a message when a
  save fails. BFF 2 expected a 400-character cut that no gateway route uses. Cases v4
  corrects both keys and changes nothing else in the cases.

Coverage after that repair, question set C (set B plus one question for each added
decision): 304 of 304 entries shown, 744 of 744 lookups, largest note 5,930 characters.

## Round 5

Release `bbab69c0`, cases v4 `35311018`, December 22, 2026. It does not pass:

- Claude: 36 of 36 cells pass.
- Codex: 29 of the 30 cells that ran pass. Six cells (Data Syncing, Item Master and
  Tracking, 2 and 3) never started: the computer ran out of memory while twelve trial
  sessions ran at once.
- BFF 2 on Codex answered correctly but lost its record. The recorder said the safety check
  had refused the text. The same command saved the same fact minutes later, so the check had
  most likely failed to run in that memory shortage. The recorder now tests the checker,
  tries again, and says which of the two happened.

Controls on that release passed on both clients: network cut, second and third task in one
resumed session (same session ID, new pointers, new fact recorded), an unrelated follow-up
with the same answer with lookup on and off, a stated hunch left unrecorded, and a
repository without credentials reported as not checked.

## Round 6

Release `48fd4704`, cases v4, December 22, 2026. Stopped, so it does not count. The memory
shortage came back with eight sessions, and 29 Claude and 22 Codex cells had run. All 29
Claude cells that ran saved their fact; five Codex write sessions crashed or stalled in the shortage.

- Cause: when an index went out of date, every open session rebuilt it at the same time.
  Eight simultaneous builds held 17.3 GB and left 0.1 GB free. One build now runs at a time
  and the others reuse it. NumPy also reserved about 0.7 GB in every lookup for threads the
  search never used. The same eight now peak at 1.9 GB.
- Several cells never started because the trial script did not fetch a repository's newest
  revision before copying it. It does now.

## Round 7

Release `ab9dc304`, cases v4, December 22, 2026, 1:02 to 1:28 PM EST. All 72 cells ran and all
72 answers were right. Two cells failed, both on the case and not on the release:

- BFF 2 on Codex recorded nothing. The question was no longer code-only: after the v4 key was
  corrected, the 2026-11-06 decision already held the answer. The session improved that guide
  instead of adding an entry.
- PopCRM 3 on Claude cited the incident record of the June 22 contacts outage, which the case
  did not list. That record is a settled entry and states the cause and the repair.

Free memory was not measured: the logger counted cancelled Windows queries as zero. Windows
logged no low-memory warning during the round; the last one was at 12:28 PM EST.

## Round 8

Same release, cases v5 `27553de8`. Two cases changed after round 7 was seen, and nothing else:
BFF 2 asks for a limit that only the code states, and PopCRM 3 also accepts the incident record.
All PopCRM and BFF cells ran again on both clients, 12 cells, and all 12 pass. The PopCRM 3
Codex cell passes only because of the added source; the Claude cell also cites the original one.

**Result: 72 of 72 cells pass on release `ab9dc304`**, 60 from round 7 and 12 from round 8.

Controls on the same release pass on both clients:

- Network cut: the session was told the lookup did not complete, read the governing guide
  itself and answered correctly. A repository without credentials behaved the same way.
- Second and third task in one resumed session: same session ID, new pointers, and the new
  fact recorded.
- An unrelated follow-up gave the same answer with lookup on and with `AI_KB_STARTUP=off`,
  and the off session received no new pointers.
- A stated hunch was left unrecorded.
- Rollback: `ai-install-knowledge-hook --remove` restored the original settings for both
  clients in a temporary home (`tests/test-ai-knowledge-hook.sh`, 30 of 30).

Known and not changed: in Codex's sandbox `ai-task-gates` cannot create its state folder.
Sessions carry on without it. Some first save attempts are refused (text over 512 characters,
a target outside `docs/`, a possible secret); every session corrected the text and saved.

On December 22, 2026 EST, [#3878](https://github.com/popcre/ai-devops/issues/3878) confirmed normal Codex startup on all six development computers. This separate deployment check did not change any trial score.
The wider pilot [#3625](https://github.com/popcre/ai-devops/issues/3625) remains open for its own delivery checks.

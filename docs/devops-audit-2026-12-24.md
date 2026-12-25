---
summary: Dated 2026-12-24 audit of CI/CD, shared database promotion and DevOps strategy, with a severity, evidence and a linked fix plan for every finding.
kind: proof
status: done
read-when: Checking known pipeline, promotion or DevOps weaknesses before changing or re-auditing them
---

# CI/CD, database promotion and DevOps audit — 2026-12-24

**Scope.** `popcre/ai-devops` at `2bca3a13` (shared CI/CD, automation, machine installs) and `popcre/shared-db` at `8a9e0c396` (the shared Supabase database and its promotion to production).

**Method.** Read the workflows, scripts, guides and owner rulings; read live GitHub settings; measured the newest 1,000 workflow runs in ai-devops (2026-12-19 6:29 PM to 2026-12-24 12:19 PM EST) and 1,000 in shared-db (2026-12-23 7:45 PM to 2026-12-24 12:27 PM EST), and the last 100 merged pull requests in each. Everything was read-only.

**Assumptions and limits.**

- The application repositories (DesignFlow, PopCRM, PopDAM, PopPIM) are private and were not audited. Statements about them come from the shared repositories only.
- Supabase backup settings, database role privileges and production load were not visible.
- The shared-db sample covers about 17 hours, so its rates describe one working day, not a trend.
- No test suite was run and no production system was touched.
- Findings are ranked by likely harm to the business, given the owner's rulings: AI review is advice only, only checks that prevent data damage or secret leaks may block a merge, no human approvals, and no wait over 30 minutes. Nothing here proposes reversing one.

## 1. Executive summary

### Maturity: 6.5 out of 10

**Why not lower.** The foundations are better than most teams of this size have. Database changes follow one automatic route with a preview rehearsal, a fresh production dry run, a ledger check and catalog verification. Every workflow declares its permissions, outside contributions never reach POP's own runners without approval, and AI review runs from trusted code. The merge queue recovered from 7.2% green on 2026-12-10 to 83% now. Changes merge in a median of 2 minutes (toolkit) and 38 minutes (database).

**Why not higher.** Safety stops at the merge and at the database. After a merge, untested code can be installed on every machine. After a database change, nobody checks that the applications still work. There is no rehearsed way to recover the database. Several protections and alarms are believed to be on but are not.

### Highest-impact issues

1. **No rehearsed recovery for the shared database** — four applications depend on it, and its history cannot be replayed. [shared-db#8185](https://github.com/popcre/shared-db/issues/8185)
2. **Applications are not checked after a production database change** — the tool exists but nothing runs it. [shared-db#8184](https://github.com/popcre/shared-db/issues/8184)
3. **Secret protection is off on both public repositories**, while our documents say it is on. [ai-devops#3981](https://github.com/popcre/ai-devops/issues/3981)
4. **Production credentials are not tied to `main`**, and the tools used beside them can be changed by their publishers. [shared-db#8181](https://github.com/popcre/shared-db/issues/8181), [shared-db#8182](https://github.com/popcre/shared-db/issues/8182)
5. **Untested code can reach every machine** — all 98 sampled queue runs finished after the merge, 18 of them failed, and installs do not look at the result. [ai-devops#3983](https://github.com/popcre/ai-devops/issues/3983)
6. **The DesignFlow release checker is nearly always red or cancelled** — 3 successes in 157 dispatched runs — so a real mismatch looks like noise. [shared-db#8183](https://github.com/popcre/shared-db/issues/8183)
7. **The automatic fixer can change some of its own safety checks**, and its changes merge unread. [ai-devops#3982](https://github.com/popcre/ai-devops/issues/3982)

### Biggest sources of waste

| Waste | Size | Plan |
|---|---|---|
| DesignFlow checker runs that give no useful answer | 152 of 157 cancelled or failed; a run that finishes takes about 19 minutes | [shared-db#8183](https://github.com/popcre/shared-db/issues/8183) |
| Pull-request tests that finish after the merge | 71 of 93 runs, median 19.3 minutes each | [ai-devops#3986](https://github.com/popcre/ai-devops/issues/3986) |
| A hold check that cannot fail | 237 of 1,000 runs | [ai-devops#3985](https://github.com/popcre/ai-devops/issues/3985) |
| Fixer runs that never start a model | about 61% of 210 runs | [ai-devops#3384](https://github.com/popcre/ai-devops/issues/3384#issuecomment-8042345605) |
| A retired database lane still on a schedule | 27 empty runs a day | [shared-db#8191](https://github.com/popcre/shared-db/issues/8191) |
| The whole database repository copied to nine others on each merge | about 98 MB and 5,263 files each | [shared-db#8190](https://github.com/popcre/shared-db/issues/8190) |
| Repeated validation of one unchanged migration | 4 runs per migration | [shared-db#6493](https://github.com/popcre/shared-db/issues/6493#issuecomment-8042443327) |

Both audited repositories are public, so hosted minutes are free. The real cost is slower feedback, busy runners and signals people learn to ignore.

### Quick wins and strategic work

- **Quick wins (hours):** turn on secret protection; widen the fixer's protected list; limit the production environment to `main`; watch every scheduled job; check preview daily; remove the empty schedules.
- **Strategic (weeks):** recovery drill; application checks after promotion; test-gated machine installs; lock protection; narrow repository mirroring.

## 2. Detailed findings

Each finding links to its full fix plan, which holds the exact files, steps, tests and rollback.

### 2.1 CI/CD pipeline design and efficiency

#### Tests continue for changes that already merged — Medium — [ai-devops#3986](https://github.com/popcre/ai-devops/issues/3986)

- **Current state and issue.** Merging does not wait for tests, by owner ruling, and that part works well. But the pull-request run keeps going after the merge and repeats part of the queue run.
- **Evidence.** `verify.yml`: the pull-request run finished after the merge in 71 of 93 cases. Median 19.3 minutes, 90th percentile about 29, against a median open-to-merge time of 2 minutes. `push-settle` (`verify.yml:83-93`) sleeps 90 seconds to save paid minutes that are now free.
- **Why it matters.** Shared runners are busy with answers nobody uses, so useful runs wait.
- **Recommendation.** Cancel the pull-request run when the change merges, start it quickly otherwise, and keep the queue run as the authority.
- **Benefit.** Most pull-request test time returned; quicker first results.
- **Complexity / risk.** Low / Low. **Changes:** `verify.yml` concurrency and events.

#### Failure reports name a group, not a test — Medium — [ai-devops#3383](https://github.com/popcre/ai-devops/issues/3383#issuecomment-8042335766)

- **Current state and issue.** One automatic issue covers a whole group of tests and mixes failures from different pull requests. It closes and reopens for unrelated reasons.
- **Evidence.** `verify.yml:603-655` passes four group names. `report-scheduled-failure.sh:72-260` keys on the group. 337 such issues are closed and 2 open.
- **Why it matters.** Whoever picks it up must search logs again, and an unreliable test stays hidden. There is no automatic retry or tracking of unreliable tests.
- **Recommendation.** Report the failing suite and keep one owned issue per suite.
- **Benefit.** Faster repair; repeat offenders become visible.
- **Complexity / risk.** Medium / Low. **Changes:** shard summary, reporter key.

#### The fixer starts too often — Medium — [ai-devops#3384](https://github.com/popcre/ai-devops/issues/3384#issuecomment-8042345605)

- **Current state and issue.** The automatic fixer is created for every update and close of every pull request, then usually finds nothing to do.
- **Evidence.** 210 of 1,000 runs (21%, target under 15%); 128 came from pull-request events that never start a model.
- **Why it matters.** Run history is harder to read and runners are used for nothing.
- **Recommendation.** Filter at the trigger, not inside the run.
- **Benefit.** Under 15% of runs with the same number of repairs.
- **Complexity / risk.** Low / Low. **Changes:** `review-fixer.yml` events.

#### Retired and duplicated database automation — Medium — [shared-db#8191](https://github.com/popcre/shared-db/issues/8191)

- **Current state and issue.** 34 workflow files remain. Some are retired but still scheduled, some do the same work twice, some produce nothing that is read.
- **Evidence.** `coldlion-licensor-property-production.yml` runs 27 times a day only to say it is retired. One suite runs in both `coldlion-promotion-contract-tests.yml` and `tools-offline-tests.yml`. The Postgres client install exists in seven copies.
- **Why it matters.** Each new session must learn which parts are real, and a repair must be made several times.
- **Recommendation.** Record consumers, then remove or combine one item per pull request.
- **Benefit.** Shorter pull-request checks and a pipeline that can be understood.
- **Complexity / risk.** Medium / Low. **Changes:** listed file by file in the plan.

### 2.2 Database promotion and migration

#### No recovery runbook, drill or targets — High — [shared-db#8185](https://github.com/popcre/shared-db/issues/8185)

- **Current state and issue.** The written rule is forward repair, never a restore, which is right for a bad migration. There is no answer for losing the database or a destructive mistake.
- **Evidence.** `production-migration-lane-design-20260802.md` lines 507-527; no general recovery runbook in `docs/`; `AGENTS.md:229` records that history cannot be replayed. The backup setting itself could not be seen.
- **Why it matters.** All four applications stop together, and the first restore would be attempted during the emergency.
- **Recommendation.** Read the real backup settings, write the runbook, rehearse in a temporary project, record a restore point before each change.
- **Benefit.** Known recovery time and known maximum loss.
- **Complexity / risk.** Medium / Low. **Changes:** new runbook, drill record, freshness alarm.

#### Applications are not checked after a change — High — [shared-db#8184](https://github.com/popcre/shared-db/issues/8184)

- **Current state and issue.** Promotion ends when the database objects are proven to exist. Whether DesignFlow or PopCRM still works is left to staff to notice.
- **Evidence.** `scripts/post_batch_app_verification.py` has 105 tests and no workflow runs it. The application tolerance contract (`:951`) requires a check after every batch.
- **Why it matters.** An intended change can pass every database check and still break a screen.
- **Recommendation.** Run the existing tool after each apply, add one read-only request per application, and raise one issue on failure.
- **Benefit.** Breakage found in minutes, with the responsible change named.
- **Complexity / risk.** Medium / Low. **Changes:** follow-on workflow, contract test.

#### Production credentials are not tied to `main` — High — [shared-db#8181](https://github.com/popcre/shared-db/issues/8181)

- **Current state and issue.** The `production` environment has no branch limit, several production jobs run outside it, and one pull-request check holds a live token while running the pull request's own script.
- **Evidence.** SSM `:246-250`, `:1651`, `:1676`, `:1875`; three other workflows; 32 lines pass a secret as a command argument. (SSM is `shared-supabase-migrations.yml`.)
- **Why it matters.** The rule "production only through reviewed code on `main`" rests on habit instead of a control. Only POP's own accounts can use this path; forks cannot.
- **Recommendation.** Limit the environment to `main` with no reviewers, so there is no approval prompt; run the check from trusted code; supply each job only what it needs.
- **Benefit.** The rule is enforced with no pause added.
- **Complexity / risk.** Medium / Medium. **Changes:** environment settings, SSM, three workflows.

#### Movable tools beside production credentials — High — [shared-db#8182](https://github.com/popcre/shared-db/issues/8182)

- **Current state and issue.** The Supabase tool and other actions are referenced by labels their publishers can move. Four places ask for whatever is latest.
- **Evidence.** `supabase/setup-cli@v1` 16 times; the Python driver installed without a content hash in five places; no update service configured.
- **Why it matters.** A compromised or faulty release would run directly against production.
- **Recommendation.** Exact commits, content hashes and weekly grouped updates.
- **Benefit.** What runs in production is what was tested.
- **Complexity / risk.** Low / Low. **Changes:** all workflow references, one shared install action.

#### Large-table and lock risk only warns — Medium — [shared-db#8186](https://github.com/popcre/shared-db/issues/8186)

- **Current state and issue.** The preflight knows production sizes but cannot stop anything, and its own crash is ignored. Most changes have no default lock limit.
- **Evidence.** `large_table_preflight.py` calls itself advisory; SSM `:2335-2367` swallows its failure; popcre/shared-db#1427 and #5165 passed preview and failed in production; 17 of the newest 100 migrations mention no lock limit.
- **Why it matters.** One waiting change can freeze every screen that uses that table.
- **Recommendation.** A default lock limit in the apply tool with safe retries, and a preflight failure that counts.
- **Benefit.** Pauses of seconds instead of minutes.
- **Complexity / risk.** Medium / Medium. **Changes:** `atomic_migration_apply.py`, SSM, `check-sql.sh`.

#### Preview drift and silent schedules — Medium — [shared-db#8189](https://github.com/popcre/shared-db/issues/8189)

- **Current state and issue.** Only production's ledger is checked daily. Ten scheduled workflows can fail without anyone being told.
- **Evidence.** `sync.yml:223` defaults to production; the alarm list at `sync.yml:28-30` names four workflows; `author-lane-abandonment-audit` failed in both observed scheduled runs.
- **Why it matters.** A rehearsal on a preview that no longer matches production proves nothing.
- **Recommendation.** Check both daily, watch every schedule, alarm on the first failed production apply.
- **Benefit.** Faults known the same day.
- **Complexity / risk.** Low / Low. **Changes:** `sync.yml`, alarm configuration and test.

#### Repeated validation in one promotion — Medium — [shared-db#6493](https://github.com/popcre/shared-db/issues/6493#issuecomment-8042443327)

- **Current state and issue.** One migration is validated four times, even when nothing changed. A recheck job waits by sleeping.
- **Evidence.** SSM `:142`, `:1201`, `:1757`, `:2026`; `automatic-production-trigger.yml:253-274`. The recheck is a deliberate, proven backstop.
- **Why it matters.** Longer time to production, more chances for an unrelated failure.
- **Recommendation.** Measure first; reuse a result only on an exact match of commit, content, validator and ledger. Added to the existing issue.
- **Benefit.** To be measured; the plan stops if it is under five minutes per change.
- **Complexity / risk.** Medium / Medium. **Changes:** SSM validation stages.

### 2.3 Overall DevOps strategy

#### Machines can install a version whose tests failed — High — [ai-devops#3983](https://github.com/popcre/ai-devops/issues/3983)

- **Current state and issue.** Merging early and testing afterwards is sound only if something checks the result before the code spreads. The machine sync does not.
- **Evidence.** All 98 sampled queue runs finished after the merge and 18 failed. `ai-fleet-sync:295-296` accepts any commit on `main` and starts all machines at once.
- **Why it matters.** One bad change can stop AI work on every machine in the same minute.
- **Recommendation.** Install the newest tested version, one machine first, then the rest.
- **Benefit.** A bad version stops at one machine.
- **Complexity / risk.** Low / Low. **Changes:** `bin/ai-fleet-sync`.

#### Shared workflows follow an untested moving version — Medium — [ai-devops#3984](https://github.com/popcre/ai-devops/issues/3984)

- **Current state and issue.** Other repositories run our shared workflows from `main` as it is at that moment, which may be a version whose tests have not finished.
- **Evidence.** `review-fixer.yml`, `docs-reachability.yml`, `edge-dev4-route.yml`, `ai-review.yml`; `actions/checkout@v4` unpinned 14 times; the outside-contributor approval setting is right but unwatched.
- **Why it matters.** One toolkit mistake spreads to every consumer at once.
- **Recommendation.** Move a release label only after tests pass; pin third-party actions; add automatic updates.
- **Benefit.** Consumers receive only tested versions.
- **Complexity / risk.** Medium / Low. **Changes:** shared workflow references and one release step.

#### A backlog nobody closes — Medium — [ai-devops#3987](https://github.com/popcre/ai-devops/issues/3987)

- **Current state and issue.** Automation opens items faster than anything retires them.
- **Evidence.** 46 open pull requests, about 45 older than 30 days; 41 open review findings, 34 already failed by the fixer; 16 old digest issues; 143 plan files in the repository root. popcre/ai-devops#2816, two live values waiting for rotation, has been open since 2026-11-24 in the same list.
- **Why it matters.** Urgent work is hidden among finished work, and AI sessions read outdated plans.
- **Recommendation.** One careful clean-up, then an owner and a closing rule for each kind of item.
- **Benefit.** An open list that means "still to do".
- **Complexity / risk.** Medium / Low. **Changes:** closing rules, archive folder.

### 2.4 Performance, waste and speed

#### DesignFlow release checker storm — High — [shared-db#8183](https://github.com/popcre/shared-db/issues/8183)

- **Current state and issue.** Every notification checks all applications, each check outlasts the gap to the next, and "an application is blocked" looks the same as "the checker is broken".
- **Evidence.** 157 dispatched runs: 3 succeeded, 28 failed, 124 cancelled, 2 unfinished. Most cancelled runs were replaced while waiting and cost under a minute each, so the harm is the lost signal more than the time. In the example read, three applications were blocked by a contract mismatch; sync pull requests for all three merged between 12:18 and 12:28 PM EST the same day. `designflow-db-release.mjs:1070` and `:1073` use the same exit code, and the second hides the error.
- **Why it matters.** DesignFlow releases can be held with no visible owner, and a real fault would not be noticed.
- **Recommendation.** Green for a completed check, red only for a checker fault; check only what changed; one owned issue after 30 minutes.
- **Benefit.** A signal people can trust, and far fewer runs.
- **Complexity / risk.** Medium / Low. **Changes:** checker, contract sync, alarm list.

#### Whole-repository copies to nine applications — Medium — [shared-db#8190](https://github.com/popcre/shared-db/issues/8190)

- **Current state and issue.** Every merge copies nearly the whole database repository to nine default branches with one powerful personal token.
- **Evidence.** `sync.yml:84-126`; 39 MB of the 98 MB are documents; the copy can be labelled with a different commit than it holds; a rejected push is not retried.
- **Why it matters.** Large histories, needless application activity, and one credential that opens every repository.
- **Recommendation.** Send only the files each application reads, only when they change, with a narrow login.
- **Benefit.** Far fewer commits and a much smaller loss if a credential leaks.
- **Complexity / risk.** Medium / Medium. **Changes:** mirror script, allow-list, login.

### 2.5 Reliability, safety and operational excellence

#### Secret protection is off — High — [ai-devops#3981](https://github.com/popcre/ai-devops/issues/3981)

- **Current state and issue.** GitHub's secret scanning and push protection are disabled on both public repositories. Our own scan misses several current key formats and treats a failed search as clean.
- **Evidence.** Live settings read on 2026-12-24; `bugs.md:223-224` and `plan_full-strategy-remediation.md:246,278` say the opposite; `bin/ai-public-boundary-check:115-128`.
- **Why it matters.** A key pushed to a public repository must be treated as stolen within minutes.
- **Recommendation.** Turn both on, share one complete pattern file, fail when the scan cannot run, and check the setting daily.
- **Benefit.** Two real layers instead of one weak one.
- **Complexity / risk.** Low / Low. **Changes:** two settings, one check, two documents.

#### The fixer can edit its own guards — High — [ai-devops#3982](https://github.com/popcre/ai-devops/issues/3982)

- **Current state and issue.** The list of files the fixer may not change covers installers and workflows, but not the scripts that decide what may merge or the fixer itself.
- **Evidence.** `review-fixer.sh:163-167`; fixer pull requests merge themselves and are skipped by AI review (`ai-review.yml:42-47`); 16 of the last 100 merges came from it. No harmful change was found.
- **Why it matters.** A well-meant repair could remove a protection without anyone reading it.
- **Recommendation.** Widen the list, keep it in one file, and read it from trusted `main`.
- **Benefit.** Automation keeps its speed without power over its own limits.
- **Complexity / risk.** Low / Low. **Changes:** one list, one script, tests.

#### Alarms that cannot ring — Medium — [ai-devops#3985](https://github.com/popcre/ai-devops/issues/3985)

- **Current state and issue.** One daily check says it reports failures but has no way to. Another runs constantly and is built never to fail. Timeouts are reported as test failures.
- **Evidence.** `required-list-drift.yml:3-12`; `hold-limits.yml` with `continue-on-error`; `linux-offline-aggregate.sh:40-43`; several limits above the owner's 30 minutes.
- **Why it matters.** A green screen is trusted more than it deserves.
- **Recommendation.** Give the drift check a reporter, repair the hold check until it may fail, and name timeouts as timeouts.
- **Benefit.** Green means healthy.
- **Complexity / risk.** Medium / Low. **Changes:** three workflows, one script.

### 2.6 Tooling and architecture

#### The GitHub wrapper crashes when given a time limit — Medium — [ai-devops#3988](https://github.com/popcre/ai-devops/issues/3988)

- **Current state and issue.** On Windows, `ai-gh` sometimes stops with a crash and an empty answer when a time limit is set.
- **Evidence.** Seen repeatedly during this audit; calls without the limit worked. The cause is not established.
- **Why it matters.** Every GitHub action goes through this tool. An empty answer can be read as "nothing found".
- **Recommendation.** Reproduce and find the cause first, then repair. Never return success with an empty result after a crash.
- **Benefit.** Reliable automation on Windows.
- **Complexity / risk.** Medium / Low. **Changes:** decided after diagnosis.

#### Architecture: what to keep

These were checked and are sound; do not rebuild them.

- One route to production, with a preview rehearsal and a fresh dry run.
- The merge queue with split Linux and Windows test groups; overall results fail closed.
- Minimal workflow permissions; outside code never reaches POP's own runners without approval.
- AI review as advice from trusted code, followed by an automatic fixer.
- A failed Linux install restores the previous version.

GitHub Actions, Supabase and the present scripts are adequate. No finding needs a new platform.

### 2.7 Observations settled on 2026-12-25

The first version listed three observations that were not confirmed enough to plan. A read-only follow-up confirmed all three. Each now has a plan.

- **The weekly document-index pull request cannot receive its required check by itself. Confirmed — Low — [ai-devops#4071](https://github.com/popcre/ai-devops/issues/4071).** In this repository it cannot even open: GitHub Actions is not allowed to create pull requests, and none has ever existed. Where opening is allowed, the checks do not start. In `popcre/designflow-tracking`, pull request 311 opened on December 7; both runs for its last commit had zero jobs and ended only when it was merged by hand on December 22. The repair also runs only when a stale index is the sole fault, and the December 25 run listed 40.
- **Tests of our own pull requests share runners with jobs that use AI sign-ins. Confirmed — Medium — [ai-devops#4070](https://github.com/popcre/ai-devops/issues/4070).** `ai-review.yml`, `review-fixer.yml` and the Linux sections of `verify.yml` use the same runner label, and `docs/deployment.md` (Runner sign-ins) says those runners share one account. On December 25 one runner did a review, a fixer job and a pull-request test section within two hours. Outside contributions never reach these runners. Whether a test could read a sign-in was deliberately not tested, and nothing found suggests that it has happened.
- **Nothing refreshes the database baseline used by CI. Confirmed — Medium — [shared-db#8446](https://github.com/popcre/shared-db/issues/8446).** It was captured on August 11 and has only been edited by hand. Compared with production on December 25, 13 of its 125 tables are gone, 104 columns are missing from it and 16 of 52 functions differ. Migrations correct most of that. The harm is that the file is applied after newer migrations: following the replay order of [run 51804354908](https://github.com/popcre/shared-db/actions/runs/51804354908), two functions return to old versions and three removed tables come back. One contract test had already dropped its access-rule checks for this reason. A scheduled re-capture would break older migrations, so the plan trims the file and adds a comparison.

## 3. Prioritized roadmap

### Phase 1 — quick wins (first week)

| Order | Work | Plan |
|---|---|---|
| 1 | Turn on secret protection and repair the scan | [ai-devops#3981](https://github.com/popcre/ai-devops/issues/3981) |
| 2 | Protect the fixer's own guards | [ai-devops#3982](https://github.com/popcre/ai-devops/issues/3982) |
| 3 | Limit production credentials to `main` (step 1 of the plan) | [shared-db#8181](https://github.com/popcre/shared-db/issues/8181) |
| 4 | Read the real backup settings (step 1 of the plan) | [shared-db#8185](https://github.com/popcre/shared-db/issues/8185) |
| 5 | Install only tested versions | [ai-devops#3983](https://github.com/popcre/ai-devops/issues/3983) |
| 6 | Watch every schedule; check preview daily | [shared-db#8189](https://github.com/popcre/shared-db/issues/8189) |

### Phase 2 — medium (weeks two to four)

| Order | Work | Plan |
|---|---|---|
| 1 | Check applications after each production change | [shared-db#8184](https://github.com/popcre/shared-db/issues/8184) |
| 2 | Repair the DesignFlow release checker | [shared-db#8183](https://github.com/popcre/shared-db/issues/8183) |
| 3 | Finish the credential boundary, then pin the tools | [shared-db#8181](https://github.com/popcre/shared-db/issues/8181), [shared-db#8182](https://github.com/popcre/shared-db/issues/8182) |
| 4 | Rehearse the recovery | [shared-db#8185](https://github.com/popcre/shared-db/issues/8185) |
| 5 | Default lock limits | [shared-db#8186](https://github.com/popcre/shared-db/issues/8186) |
| 6 | Honest alarms and failure reports | [ai-devops#3985](https://github.com/popcre/ai-devops/issues/3985), [ai-devops#3383](https://github.com/popcre/ai-devops/issues/3383#issuecomment-8042335766) |
| 7 | Find and repair the wrapper crash | [ai-devops#3988](https://github.com/popcre/ai-devops/issues/3988) |

### Phase 3 — strategic (months two and three)

| Order | Work | Plan |
|---|---|---|
| 1 | Tested release label for shared workflows | [ai-devops#3984](https://github.com/popcre/ai-devops/issues/3984) |
| 2 | Stop tests that no longer matter; fewer fixer runs | [ai-devops#3986](https://github.com/popcre/ai-devops/issues/3986), [ai-devops#3384](https://github.com/popcre/ai-devops/issues/3384#issuecomment-8042345605) |
| 3 | Narrow repository copies | [shared-db#8190](https://github.com/popcre/shared-db/issues/8190) |
| 4 | Remove retired and duplicated automation | [shared-db#8191](https://github.com/popcre/shared-db/issues/8191) |
| 5 | Measure, then shorten promotion | [shared-db#6493](https://github.com/popcre/shared-db/issues/6493#issuecomment-8042443327) |
| 6 | Clear the backlog and keep it clear | [ai-devops#3987](https://github.com/popcre/ai-devops/issues/3987) |

**Order that matters.** Pin tools ([shared-db#8182](https://github.com/popcre/shared-db/issues/8182)) before sharing install code ([shared-db#8191](https://github.com/popcre/shared-db/issues/8191)). Repair the checker's meaning of red ([shared-db#8183](https://github.com/popcre/shared-db/issues/8183)) before adding it to the alarm list ([shared-db#8189](https://github.com/popcre/shared-db/issues/8189)). Give the drift check a reporter ([ai-devops#3985](https://github.com/popcre/ai-devops/issues/3985)) before the daily secret-setting check relies on it ([ai-devops#3981](https://github.com/popcre/ai-devops/issues/3981)).

## 4. Additional recommendations

### Measures worth keeping

Publish one weekly page from data GitHub already holds:

| Measure | Today | Target |
|---|---|---|
| Merge-queue runs that pass | 83% | 90% |
| Median open-to-merge, toolkit / database | 2 / 38 minutes | hold / 30 minutes |
| Merge to production for a migration | not measured | measure, then set |
| Production changes followed by an application check | 0% | 100% |
| Scheduled workflows with an alarm | 10 of 15 in shared-db have none | all |
| Newest rehearsed recovery | never | under 90 days old |
| Fixer share of runs | 21% | under 15% |
| Open items older than 30 days | not tracked | falling each week |

### Experiments

- For one week, stop pull-request tests at merge and compare missed failures with the queue ([ai-devops#3986](https://github.com/popcre/ai-devops/issues/3986)).
- Force one harmless failure in each alarm every quarter. An alarm that has never rung is not proven.
- Try the narrow copy with one application before all nine ([shared-db#8190](https://github.com/popcre/shared-db/issues/8190)).

### Working habits

- A document that says a protection is on must name the check that proves it and the date.
- A lane is retired when its schedule, tests and guide are gone, not when a switch says off.
- A new scheduled job is not finished until its alarm has been seen.
- Finished plans move out of the repository root in the same change that finishes them.

### Alternatives considered

- **A dedicated deployment platform:** not justified; the gaps are missing connections between good parts.
- **Making more checks block merges:** against the owner's ruling, and slower. Gating at *installation* and checking *after promotion* gives the safety without slowing merges.
- **Automatic database undo:** rejected; undoing a change can destroy data entered since. Fast detection and forward repair suit this system better.

### What would improve this audit

Read access to the application repositories, the Supabase backup and role settings, and production load during a migration. Plans [shared-db#8184](https://github.com/popcre/shared-db/issues/8184), [shared-db#8185](https://github.com/popcre/shared-db/issues/8185) and [shared-db#8186](https://github.com/popcre/shared-db/issues/8186) collect the last three as their first steps.

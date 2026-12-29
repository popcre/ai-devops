# Shared-database ownership fallback and closeout check

Loaded when Quick Check question 4 is **yes** or **unknown** (after running `shared-db-handover`).

## Ownership fallback — verify before ending

Do not treat a handoff note, a stopped chat, `capacity_state: relinquished`,
lease expiry, or an owner-issued handoff-ready receipt as successful closeout.
They can leave exact-object reservations held and prevent other sessions working.

Before ending, verify the following:

- Every owned item must be either natively released or **actually accepted by a
  verified successor**.
- If there is no accepted successor, preserve and publish source/evidence, park
  the open PRs without deleting branches, and execute native ordinary
  `--release-claim` as the exact owner.
- Use the merged `--park` option where available; otherwise close preserved PRs
  with resume notes before the ordinary release.
- Never retire unfinished source, reuse a version, remove protection by hand,
  fake expiry, or claim the application outcome complete.
- For a known successor, that actual session accepts the exact ready receipt.
- Preserve dirty or remote work through the governed recovery route before
  release.
- `--stop-author` is only an intermediate step during an actual transfer; do
  not end the session with its reservation idle.

## Final closeout check

After the last ownership operation, run installed `ai-shared-db-closeout-check`
using this session's actual UUID. Save its JSON receipt and require success:
zero owned open claims and zero owned preview, merge or production stages.

- The checker rejects relinquished, expired, or ready claims and fails closed
  on unreadable data; foreign sessions' reservations are not ours to remove.
- Missing tooling requires supported reviewed installation, not a self-written
  substitute.
- No successful wrap-up statement before this final check passes.

## Active structural work check-ins

While structural work is active, use owner-bound `--check-in-author` every ten
minutes and before a protected write. Fresh author permission is at most thirty
minutes; a stopped session performs handoff immediately. A check-in explicitly
confirms that execution is still needed; no unattended timer renews an idle chat.

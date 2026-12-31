---
summary: Owner-defined four-group segmentation of the POP tailnet (who may start connections to whom, and on which ports), with the policy file and rollout steps.
kind: ops
status: current
read-when: Adding a device to Tailscale, changing who can reach a server, or debugging a blocked tailnet connection
---

# Tailscale network segmentation

Owner decision (Albert, 2026-12-16): the POP tailnet is split
into four groups. Rules control who may **start** a connection. Tailscale is
stateful, so replies to an allowed connection always flow back. A device that
is not allowed to start a connection can still answer one.

The policy itself is [`config/tailscale-policy.hujson`](../config/tailscale-policy.hujson).
It is the source of truth: change it here by PR, then paste it into the admin
console (**Access controls**). Never edit the console copy alone.

## The four groups

Owner names (2026-12-16): group 1 **fileservers**, group 2 **employees**,
group 3 **mydev**, group 4 **devinfra**. The owner may use either the name or
the number. The tags keep their original short names (`tag:nas`,
`tag:seafile`, `tag:dev`, `tag:infra`); renaming them would mean retagging
every device for no change in access.

| Group | Who | Members (2026-12-16) | Tag / identity |
|---|---|---|---|
| 1 fileservers | Everyone may reach them | edgesynology1, edgesynology2 | `tag:nas` |
| | | seafile-br | `tag:seafile` |
| 2 employees (POP Remote) | Staff laptops and desktops | every device signed in with the POP Remote login | `autogroup:member` (untagged user devices) |
| 3 mydev | Albert's working machines | 4837, 916 (916-alien), t16, edge-dev, edge-dev4, hetz, pfsense-ironcurtain (added 2026-12-16; also keeps `tag:ci`) | `tag:dev` (hetz also `tag:hetz`) |
| 4 devinfra | Servers the dev machines manage | edge-runn-envy, edge-runn-xps, kvm-97c4, edge-alien, compshop, restore-wizard, Authentik on Alibaba Cloud (owner decision 2026-12-16; powered off since 2026-12-25 and not kept, owner decision 2026-12-31) | `tag:infra` (restore-wizard also `tag:backupwiz`) |

## Who may start connections

| From ↓ / To → | 1 fileservers | 2 employees | 3 mydev | 4 devinfra |
|---|---|---|---|---|
| 1 fileservers | yes, any port (NAS-to-NAS sync) | no | no | no |
| 2 employees | limited ports, see below; never SSH | no | no | no |
| 3 mydev | yes, any port incl. SSH | yes, any port | yes, any port | yes, any port |
| 4 devinfra | yes, any port incl. SSH | no | no | yes, any port |

Employee ports:

- Synology units (`tag:nas`): SMB `tcp:445`, DSM web `tcp:5000` and
  `tcp:5001`, Synology Drive client `tcp:6690`, and ping.
- Seafile (`tag:seafile`): `tcp:443` (web and the SeaDrive client), `tcp:80`
  (redirect only), and ping. Owner confirmed 2026-12-16 that staff use only the
  web and SeaDrive; a port probe the same day found Seafile listens only on 80,
  443 and SSH.

Groups are enforced as whole groups: one rule covers every member. The tests
in the policy check groups too (for example "`tag:nas` cannot reach
`tag:dev`"), not individual devices.

Deliberate consequences:

- Employees cannot reach each other's computers.
- Infra servers (group 4) cannot start connections to dev machines (group 3),
  including hetz. Anything on an infra server that pushes to hetz over the
  tailnet stops working. Traffic over the public internet (for example the
  PopDAM agent calling a public hetz web address) is not affected.
- Employees are matched as "any signed-in user device without a tag"
  (`autogroup:member`), which keeps the employee login out of this public
  repository. Every device of Albert's carries a group tag, so it is never
  treated as an employee. An untagged device signed in under any login gets
  employee access; a tagged device outside the four tags reaches nothing.

## Exceptions (needed by systems running today)

Found by checking code and past sessions on 2026-12-16. Without these, the
group rules would break them:

| From | To | Ports | Why |
|---|---|---|---|
| `tag:backupwiz` (restore-wizard, group 4) | `tag:hetz` | SSH 22, Backrest 9898 | Restore Wizard (`u2giants/backrest-wiz`) reads Backrest and runs approved backup actions on hetz over the tailnet |
| `tag:ci` (GitHub runners joining the tailnet) | `tag:hetz` | SSH 22 | `u2giants/ansible` check, drift and apply workflows manage hetz |

Checked and not affected: the synology-monitor web app and relay on hetz call
the NAS API (dev to shared server, allowed); the PopDAM Windows agent on
edge-dev reads the NAS over SMB (allowed); Oracle's Coolify deploy step on hetz
is run from dev machines (allowed); Restore Wizard reaches Authentik and
compshop by public address, not the tailnet; CI deploys reach Coolify by its
public address; the NAS units sync with each other and with Seafile (group 1
internal, allowed).

## Devices outside the four groups

| Device | State 2026-12-16 | Treatment |
|---|---|---|
| authentik (`tag:server`) | offline 202 days | Unassigned; candidate for removal |
| edge-dev3 | offline; machine retired (now edge-dev4) | Removed from the tailnet 2026-12-24 |

## How it is enforced

- **Tags, not owners.** Albert's own devices all sit under one login, so
  owner-based rules cannot tell dev machines from infra servers. Each group-1,
  group-3 and group-4 device gets a tag. Tagging a personal device detaches it
  from the user; that is expected. Existing tags (`tag:server` and others) may
  stay on a device; the rules ignore them.
- **Grants only allow.** There are no deny rules. Anything not granted is
  dropped.
- **Built-in tests.** The `tests` block in the policy encodes the matrix
  above (employee tests need the real login in place of `POP_REMOTE_LOGIN`). Tailscale refuses to save a policy whose tests fail, so a later edit
  cannot quietly let employees SSH to the NAS or let the NAS reach 4837.
- **Tailscale SSH.** The `ssh` block mirrors the grants (dev to everything
  except employees; infra to infra and shared servers). Ordinary OpenSSH over
  the tailnet, used by the Windows machines, is governed by the grants.

## Rollout order

Validated against the Tailscale API on 2026-12-16 (`/acl/validate`): syntax
and every test pass. Tests are written against tags, so they pass before any
device is tagged; until a device is tagged it simply falls in the wrong group.

1. Replace `POP_REMOTE_LOGIN` in the tests block with the POP Remote login
   (admin console **Users** page). The repository copy keeps the placeholder
   because the repository is public.
2. Privately save the complete current policy and record each affected
   device's owner and tags. Confirm access outside Tailscale for reauthentication.
3. In **Access controls**, add only the four new `tagOwners` entries to the
   current policy. Keep existing access rules and tests. Save this version
   for rollback.
4. Assign and verify in **Machines** that edgesynology1 and edgesynology2
   have `tag:nas`, seafile-br has `tag:seafile`, and the six dev and six infra
   machines have `tag:dev` and `tag:infra` respectively. On Authentik, assign
   `tag:infra`, replacing `tag:dev` if present. Verify in **Machines** that
   Authentik has `tag:infra` and no `tag:dev`. Ensure hetz also has `tag:hetz`
   and restore-wizard also has `tag:backupwiz`. Keep all unrelated tags.
   Confirm employee access to both NAS units and Seafile before proceeding.
5. Only after those checks pass, save the full replacement policy from step 1
   in **Access controls** with all tests passing.
6. Prove it live: from 916, `tailscale ping edgesynology1` and SSH to
   edge-alien succeed; Restore Wizard's dashboard still shows hetz backups;
   the Ansible drift workflow still passes; from an employee laptop, open `\\edgesynology1` and DSM
   on 5001, and confirm SSH to edgesynology1 times out; from edgesynology1,
   connecting to 4837 times out.

## Live state

Applied 2026-12-16 at 8:55 PM EST (owner instruction): the 16 devices were
tagged and the policy in `config/tailscale-policy.hujson` was saved with every
test passing. The previous policy and tag set are in
`config/tailscale-policy-before-2026-12-16.hujson` for rollback.

Live proof the same evening:

- From 916 (dev): NAS SMB and DSM, Seafile, hetz SSH, edge-alien SSH,
  restore-wizard SSH and 4837 all reachable.
- From seafile-br (shared): NAS SMB and DSM reachable; 4837, hetz and
  edge-alien refused.
- From restore-wizard (infra + exception): hetz SSH and Backrest reachable,
  hetz Coolify refused; NAS and compshop reachable; 4837 and 916 refused.
- From edge-alien (infra): NAS and edge-runn-envy reachable; hetz and 4837
  refused.
- Not tested live: an employee device (none available to the AI); the policy
  tests cover that group on every save.

pfsense-ironcurtain joined mydev the same night (about 11:28 PM EST, owner
instruction): tagged `tag:dev` (keeping its `tag:ci`); from it, SSH to hetz
and edge-alien and SMB to edgesynology1 all connected. pfSense has no tailnet
name lookup, so tests from it use tailnet addresses.

Finding: the Synology units run Tailscale without a network interface, so
they cannot start tailnet connections at all; NAS-to-NAS traffic uses the
office LAN. Their group rules matter only if that changes.

## Rollback

1. Restore the entire step 3 policy (the previous policy in
   `config/tailscale-policy-before-2026-12-16.hujson` plus the three new
   `tagOwners`), including its original tests, in one save. This removes the new denial tests while keeping the tags valid.
2. Restore the exact previous tag sets on previously tagged devices. For
   each formerly user-owned device, reauthenticate without tags as its
   original user. Verify owners and tags against the record at the top of that file.
3. Restore that previous policy unchanged and verify employee access to both
   NAS units and Seafile and administrative access from 916.

## Adding a device

The owner request is one sentence, for example: "Add `<device>` to mydev"
(or "to group 3"). Name or number to tag: fileservers / group 1 = `tag:nas`
for a Synology unit or `tag:seafile` for a Seafile server (two tags only
because employees may use different services on each; it is one group and its
members reach each other); employees / group 2 = no tag; mydev / group 3 =
`tag:dev`; devinfra / group 4 = `tag:infra`. If the group is not named, ask
the owner which group; never guess.

- Employee device: it is signed in with the POP Remote login and stays
  untagged. Nothing to change; confirm it appears in **Machines** untagged.
- Any other device:
  1. The device must already be on the tailnet (installed and signed in).
     Find it with the read-only API (`GET /api/v2/tailnet/-/devices`, see
     "API access") and record its current tags.
  2. Add the group tag in the admin console (**Machines** → device →
     **Edit ACL tags**), keeping any unrelated existing tags (`tag:server`,
     `tag:hetz`, `tag:backupwiz`, and similar). The read-only API cannot
     change tags. A session that cannot sign in to the console must report
     the step blocked, not ask the owner to click.
  3. Verify through the API that the device carries the tag. No policy edit
     is needed: rules follow tags. A device that needs a port exception, like
     restore-wizard or the Ansible runners, needs a policy change by PR first,
     with a test in `config/tailscale-policy.hujson`.
  4. Prove one connection the group allows, and one it must refuse, from
     the device itself or from 916.
  5. Update the group table in this document by PR, with the date.

## API access

The `vibe_coding` 1Password item "tailscale Trust credentials for MCP server"
is an OAuth client with read-only policy access (`policy_file:read`,
`devices:core:read`). It can read and validate the policy
(`POST /api/v2/tailnet/-/acl/validate`) but cannot save it or change tags.

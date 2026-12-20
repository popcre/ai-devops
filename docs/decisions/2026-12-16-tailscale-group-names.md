---
summary: Owner names for the four Tailscale groups (fileservers, employees, mydev, devinfra) and the device placements decided on 2026-12-16.
kind: decision
status: current
read-when: Adding, moving or naming a device in a Tailscale group, or changing the tailnet policy
---

# Tailscale group names and placements (2026-12-16)

Owner rulings, 2026-12-16 (EST):

- Group names: group 1 = **fileservers**, group 2 = **employees**,
  group 3 = **mydev**, group 4 = **devinfra**. Either the name or the number
  may be used in a request.
- The tags keep their short names (`tag:nas` and `tag:seafile` for
  fileservers, no tag for employees, `tag:dev` for mydev, `tag:infra` for
  devinfra). Renaming tags would retag every device with no access change.
- Authentik on Alibaba Cloud is in devinfra (it only answers sign-ins).
- pfsense-ironcurtain is in mydev.

Design, member lists and how to add a device:
[`../tailscale-network-segmentation.md`](../tailscale-network-segmentation.md).

Settled decision: Owner names for the four Tailscale groups (fileservers, employees, mydev, devinfra) and the device placements decided on 2026-12-16.

Evidence: docs/decisions/2026-12-16-tailscale-group-names.md

<!-- kb-decision {"id":"ai-devops.tailscale-group-names-tailscale-group-names-and-placements-2026-12-16","kind":"rule","scope":"tailscale-group-names","authority":"application","date":"2026-12-19","status":"settled","source":"docs/decisions/2026-12-16-tailscale-group-names.md#tailscale-group-names-and-placements-2026-12-16","terms":["tailscale group names","Adding, moving or naming a device in a Tailscale group, or changing the tailnet policy"],"bindings":["docs/decisions/2026-12-16-tailscale-group-names.md"],"includes":["Owner names for the four Tailscale groups (fileservers, employees, mydev, devinfra) and the device placements decided on 2026-12-16."],"excludes":["Do not override this settled decision without a newer equal-or-higher authority ruling."],"exception_to":[],"supersedes":[]} -->

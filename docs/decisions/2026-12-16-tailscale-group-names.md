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

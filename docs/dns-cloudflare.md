---
summary: Where Albert's domain DNS lives (Cloudflare), how it was moved from DNS Made Easy, and how to change a record.
kind: ops
status: current
read-when: Changing a DNS record or nameserver, debugging a domain, or dealing with Cloudflare, Porkbun or DNS Made Easy
---

# Domain DNS on Cloudflare

Owner decision 2026-12-16: DNS Made Easy charges extra for API access, so all
DNS moved to Cloudflare, where AI sessions can manage it.

- **Registrar:** Porkbun. **DNS:** Cloudflare, nameservers
  `aida.ns.cloudflare.com` and `graham.ns.cloudflare.com`.
- **Moved 2026-12-16:** comicwalls.com, laiture.food, edgeucational.com,
  pop-creations.com, edgeho.me, alberthazan.com, popcre.com (main business
  mail). `designflow.app` was already on Cloudflare.
- **Proof 2026-12-18:** every zone is active, all three public resolvers tested
  (Cloudflare, Google, Quad9) return the Cloudflare nameservers, and records
  match DNS Made Easy.
- **One intended difference:** `www.pop-creations.com` is a CNAME to
  `shops.myshopify.com` instead of a fixed address.
- Records are DNS-only (not proxied). Turning on the proxy is a separate choice.

## Changing a record

Use the Cloudflare API with 1Password item `Cloudflare API Token - AI DNS
manager (all zones, DNS and Zone edit)`, field `CLOUDFLARE_API_TOKEN`, through
`op_run`. The older `cloudflare token` item covers designflow.app only.
Do not edit records at DNS Made Easy: the domains no longer use it.

Right after a record is created, Cloudflare can return an empty answer for a
short time. Compare again before treating it as a fault.

After a nameserver change at Porkbun, check the registry itself. The `.me`
registry took about ten minutes and one re-save; rdap.org has no service for
it, so query `a0.nic.me` without recursion.

## Home dynamic address

The home pfSense firewall (ironcurtain) updates `916.alberthazan.com` at
Cloudflare with its own token, limited to that zone: `Cloudflare API Token -
pfSense home DDNS 916.alberthazan.com (alberthazan.com DNS edit only)`.
The old DNS Made Easy client is still there and harmless; removal is tracked
in [#3782](https://github.com/popcre/ai-devops/issues/3782).
The name is also the home side's identity in the
[office VPN](ironcurtain-iml-ipsec-vpn.md), so never remove the Cloudflare client.

## DNS Made Easy account

Owner decision 2026-12-18: do not cancel it, but do not let it renew.
Automatic renewal is off; it expires 2027-02-17.

## Known website state, not caused by the move

comicwalls.com and laiture.food have no website record. edgeucational.com
points at the same two servers as before; on 2026-12-16 its main address failed
the certificate check and its `www` address timed out.

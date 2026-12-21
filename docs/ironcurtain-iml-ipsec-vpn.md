---
summary: Exact working settings of the IPsec VPN between the 916 home pfSense firewall (ironcurtain) and the Isaac Morris office.
kind: ops
status: current
read-when: Repairing, rebuilding, or changing the VPN to the Isaac Morris office, or replacing the ironcurtain firewall
---

# ironcurtain ↔ Isaac Morris office IPsec VPN

This tunnel took many attempts to get working. The settings below are the
known-good state, read directly from the firewall on 2026-12-16 at
11:36 PM EST. Change them only on purpose; if the tunnel breaks, compare the
firewall against this page first.

The repository is public, so the two public addresses and the pre-shared key
are kept in 1Password, item
`IPsec pre-shared key - ironcurtain 916 to Isaac Morris office (IML site-to-site, production)`:
field `IPSEC_PSK` (the key), `PEER` (office public address), `LOCAL_ID`
(this side's identity name), `FINGERPRINT` (first 16 hex of the key's
SHA-256, for comparing without revealing it).

## The two ends

| | 916 home (this firewall) | Isaac Morris office |
|---|---|---|
| Device | pfSense CE 2.9.2, hostname `ironcurtain`, domain `iml.isaacmorris.com` | Office firewall (not inspected) |
| Public address | WAN `igc0` by DHCP, dynamic | Fixed: 1Password `PEER` |
| Networks | LAN `igc1`: `HOME_LAN` | `OFFICE_NETS` (one /22) |
| Admin access | SSH as `root` to Tailscale name `pfsense-ironcurtain`, key `916-alien` | — |

Because the home address changes, two dynamic-DNS clients on ironcurtain keep
this side's name current: Cloudflare (`916` in the home domain) and
DNS Made Easy ("916 Home"). That name is the identity this side presents
(1Password `LOCAL_ID`).

The repository's public-safety check forbids internal addresses, so the
networks are named here and their values sit in the same 1Password item:
`HOME_LAN` (home LAN), `OFFICE_NETS` (office networks), `KEEPALIVE_HOST`
(office machine pinged to keep the tunnel up), `TAILSCALE_ADDRESS`.

## Phase 1 (IKE) — "IML site-to-site"

| Setting | Value |
|---|---|
| Key exchange | IKEv2 |
| Internet protocol | IPv4 |
| Interface | WAN |
| Remote gateway | office public address (1Password `PEER`) |
| Authentication | Mutual pre-shared key (1Password `IPSEC_PSK`) |
| My identifier | Fully qualified domain name = the 916 dynamic-DNS name (1Password `LOCAL_ID`) |
| Peer identifier | Peer IP address |
| Encryption | AES, 256-bit |
| Hash | SHA256 |
| PRF | SHA256 |
| DH group | 14 (2048-bit MODP) |
| Lifetime | 86400 s (rekey/reauth/rand left blank = pfSense defaults: rekey 77760 s, reauth off) |
| NAT traversal | On (forced) |
| MOBIKE | Off |
| Child SA start action | Start (initiate immediately) |
| Child SA close action | Start (restart if the office closes it) |
| Dead peer detection | 10 s delay, 5 failures |
| Fragmentation | Yes (generated) |

## Phase 2 (ESP) — "iml phase 2"

| Setting | Value |
|---|---|
| Mode | Tunnel IPv4 |
| Local network | `HOME_LAN` |
| Remote network | `OFFICE_NETS` |
| NAT/BINAT | None |
| Protocol | ESP |
| Encryption | AES, 256-bit |
| Hash | SHA256 (hmac_sha256) |
| PFS group | 14 |
| Lifetime | 28800 s |
| Keep-alive ping host | `KEEPALIVE_HOST` (an office machine), keep-alive enabled |

The generated strongSwan proposals are
`aes256-sha256-modp2048` for both IKE and ESP. strongSwan runs with
`install_routes = no` (pfSense default), so there is no `OFFICE_NETS` route in
the routing table; traffic matches the IPsec policy instead. That is normal.

## Firewall and NAT settings the tunnel depends on

- **Outbound NAT is Hybrid.** Its one manual rule (interface **IPsec
  (enc0)**, source any, destination any, translation = WAN address) is
  **disabled and must stay disabled.** Since the pfSense 2.9.2 upgrade on
  2026-12-16 it renders as `nat on enc0 inet all -> (enc0)`; enc0 has no
  address, so pf fails the translation (`pfctl -si` counter `map-failed`,
  matching `netstat -s -p ipsec` "invalid outbound packets") and silently
  drops every connection started from `HOME_LAN`, while office-started
  traffic still flows. Disabled 2026-12-18 about 12:15 PM EST; ping and
  TCP 6690 from a home machine to edgesynology1 then answered at once.
  No enc0 NAT is needed: the office accepts `HOME_LAN` as the source.
  Full diagnosis: [`ironcurtain-ipsec-enc0-nat-incident-2026-12-18.md`](ironcurtain-ipsec-enc0-nat-incident-2026-12-18.md).
- **MSS clamping on VPN traffic: enabled, 1350** (System › Advanced ›
  Firewall & NAT). Live pf rules clamp both directions to/from
  `<vpn_networks>` at 1350.
- **IPsec tab rules (enc0), all pass, any protocol:**
  `OFFICE_NETS` → any; `HOME_LAN` → `OFFICE_NETS`;
  `OFFICE_NETS` → `HOME_LAN`.
- **LAN rules:** "LAN address" (the firewall's own LAN address) →
  `OFFICE_NETS`, above the default allow-LAN-to-any rules.
- **WAN rules:** ICMP to the firewall ("Allow pings"); TCP from the WAN
  address to the office public address.
- A LAN-to-LAN bypass (`HOME_LAN` ↔ `HOME_LAN`, pass) is generated
  automatically so local traffic never enters the tunnel.
- Tailscale is not part of this path: ironcurtain advertises no subnet routes
  and is not an exit node. A Tailscale-interface rule allows SSH (TCP 22) to
  the firewall itself.
- **Security add-ons (owner decision 2026-12-18):** do not turn the intrusion
  detector or threat blocker back on. State read 2026-12-17: Snort settings and
  cron entries remain, but the package is not installed; pfBlockerNG is
  installed but switched off.

## Proof it was working when recorded

`swanctl --list-sas` on 2026-12-16 at 11:36 PM EST: IKE SA `con1`
ESTABLISHED (IKEv2, AES_CBC-256/HMAC_SHA2_256_128/PRF_HMAC_SHA2_256/MODP_2048);
child SA INSTALLED, tunnel `HOME_LAN` ↔ `OFFICE_NETS`, about 12.6 MB in and
2.8 MB out in its first 32 minutes.

Note: traffic counters alone do not prove the tunnel works, because
office-started traffic flows even when home-started traffic is dropped. Prove
it by pinging an office machine from a home LAN machine.

Note: a ping run from the firewall's own shell toward the office returns
"Permission denied" even while the tunnel carries traffic, so test from a LAN
machine instead.

## Rebuilding

1. Read the key, peer address and identity from the 1Password item above.
2. Enter Phase 1 and Phase 2 exactly as in the tables.
3. Set outbound NAT to Hybrid with no enabled enc0 rule, then recreate the
   MSS clamp and the firewall rules listed above.
4. Confirm both dynamic-DNS entries update, then check **Status › IPsec** for
   an established tunnel and ping `KEEPALIVE_HOST` from a LAN machine.

The office firewall must mirror these values (same algorithms, lifetimes and
key; its local network `OFFICE_NETS`, remote `HOME_LAN`; it identifies this
side by the 916 name).

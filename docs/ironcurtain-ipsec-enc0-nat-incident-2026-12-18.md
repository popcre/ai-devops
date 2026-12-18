---
summary: Incident record of the pfSense 2.9.2 upgrade silently dropping every home-to-office IPsec connection through an enc0 outbound NAT rule, and the fix.
kind: proof
status: done
read-when: Home machines cannot reach the Isaac Morris office over the ironcurtain IPsec VPN while the tunnel shows established, or before upgrading pfSense on ironcurtain
---

# ironcurtain IPsec: enc0 NAT rule dropped home-to-office traffic, 2026-12-16 to 2026-12-18

## Outcome

Fixed on 2026-12-18 at about 12:15 PM EST. Home machines reach office
machines over the VPN again. The cause was on our side (ironcurtain); the office
firewall was not changed. The settings record,
[`ironcurtain-iml-ipsec-vpn.md`](ironcurtain-iml-ipsec-vpn.md), now says the
rule must stay disabled.

Addresses are named, not written, because this repository is public:
`HOME_LAN` (home LAN), `OFFICE_NETS` (office networks), office public
address, and WAN address. Values are in the 1Password item listed in the
settings record. "The office NAS" is edgesynology1. "A home machine" is 916-alien.

## Symptom

- Albert could not ping the office NAS from home.
- `swanctl --list-sas` showed IKE SA `ESTABLISHED` and the child SA
  `INSTALLED`, `HOME_LAN` ↔ `OFFICE_NETS`, with hundreds of MB counted
  inbound. Status › IPsec looked healthy.
- Every connection started from `HOME_LAN` failed: ICMP, Synology Drive
  (TCP 6690), and DNS to office hosts. `traceroute` stopped after ironcurtain.
- Traffic started from the office kept working. That included Tailscale
  direct paths from office machines to home machines over the tunnel, which
  produced the large inbound byte counts.

## Timeline (EST)

| When | Event |
|---|---|
| 2026-11 and earlier | Tunnel in service on pfSense 2.8.1. The enc0 outbound NAT rule (translation = WAN address) had been in place since November 2023. |
| 2026-12-16 ~10:48 PM | ironcurtain upgraded 2.8.1 → 2.9.2 (`/var/log/running_pkg_set_version`, config version 24.0 → 24.6). |
| 2026-12-16 10:44–11:15 PM | Firewall rules reworked while bringing the tunnel back. The settings record was captured at 11:36 PM. Its proof of a working tunnel was based on SA byte counters only. |
| 2026-12-18 ~11:58 AM | Investigation started. |
| 2026-12-18 ~12:08 PM | IKE SA reauthenticated (`swanctl --rekey --ike con1 --reauth`) based on an old note. No change. |
| 2026-12-18 ~12:15 PM | Root cause found. The NAT rule was disabled and connectivity was proven. |

## Root cause

ironcurtain runs outbound NAT in **Hybrid** mode with one manual rule:
interface **IPsec (enc0)**, source any, destination any, translation target
**WAN address** (`<target>wanip</target>`).

On 2.9.2 that rule is generated as:

```
nat on enc0 inet all -> (enc0) port 1024:65535 round-robin
```

The translation address became the enc0 interface's own address, not the WAN
address. enc0 has no IPv4 address, so pf cannot choose a translation address.
pf drops each new outbound flow that matches this rule. It records each drop
under the `map-failed` counter, and IPsec output counts the same drop as an
"invalid outbound packet". The drop is not logged in the filter log, and pf
creates no state for the flow.

Office-started flows were unaffected. Their return packets matched an existing
inbound enc0 state, and pf does not apply NAT rules to packets that match an
existing state. That is why the tunnel looked healthy and counted traffic in
both directions.

Why the rule was there, and why it is not needed: it dates from 2023 (created by
`admin` from a `HOME_LAN` address). The office side's phase 2 already lists
`HOME_LAN` as the remote network and accepts `HOME_LAN` sources unchanged.
The working state proves this. With the rule disabled, office hosts answer
`HOME_LAN` sources directly.

## How it was proven

Each step ruled out a layer. All checks were read-only until the fix.

1. **Tunnel and selectors.** `swanctl --list-sas`: SA established, traffic
   selectors `HOME_LAN` ↔ `OFFICE_NETS`, and the office NAS address is inside
   `OFFICE_NETS`. The phase 1 and phase 2 settings matched the record, so they
   were ruled out.
2. **Upgrade timing.** `/etc/version` and the config backups in `/conf/backup`
   placed the upgrade on 2026-12-16 evening. The IPsec and NAT sections were
   unchanged by it (diff of the pre-upgrade backup with the live config).
3. **Rekey.** A full reauthentication gave a fresh SA with no change. This ruled
   out stale keys and the "rekey and compare lifetimes" fix from an old note.
4. **Far end.** Read-only commands on the office NAS through the
   synology-monitor connector: `/proc/net/snmp` `InEchos` did not move while a
   home machine pinged it, so the packets never arrived.
5. **Our wire.** `tcpdump -ni enc0 icmp` showed the home pings entering enc0.
   `tcpdump -ni igc0 esp` filtered to the size of an ESP packet carrying a
   1111-byte ping showed **no** matching ESP leaving the WAN. So the packet was
   lost inside ironcurtain, between enc0 and encryption.
6. **The counters.** `pfctl -ss` held no outbound enc0 state for any
   home-started flow. `netstat -s -p ipsec` showed 188,673 "invalid outbound
   packets", and it rose with each test ping. `pfctl -si` showed `map-failed`
   at 188,740, the same number. The only enc0 NAT rule was the one above.
   Its `pfctl -vsn` counters showed 527,737 evaluations and 0 packets
   translated.

## Fix

The manual enc0 outbound NAT rule was disabled, not deleted, with a
`descr` explaining why. A PHP call to `config_set_path(...disabled)` was used,
followed by `write_config()`. The filter was reloaded with
`/etc/rc.filter_configure_sync`. pfSense keeps the previous config in
`/conf/backup`.

After the reload, `pfctl -sn` showed no enc0 NAT rule.

Verification from a home machine, immediately after:

- `ping` to the office NAS: 4/4 replies, about 9 ms, TTL 62.
- `Test-NetConnection` to the office NAS on TCP 6690: succeeded.
- `pfctl -si` `map-failed` stopped increasing.

To undo it (not recommended): Firewall › NAT › Outbound, then enable the IPsec rule.
That brings the outage back.

## Remaining observations

- The phase 2 keep-alive host (an office machine) still does not answer
  ICMP. That machine's own firewall is the likely cause. Every other office
  host tested answers, and its keep-alive does not affect the tunnel's state.
- The settings record listed NAT traversal as "On (forced)". The live config
  value is `on`, and the generated config has `encap = no`. The traffic is raw
  ESP in both directions, and that works. This is noted here only so a future
  reader does not take the difference for a fault.

## Prevention

- **Before upgrading pfSense on ironcurtain:** after the upgrade, check
  `pfctl -sn | grep enc0` (expect nothing) and ping an office host **from a
  `HOME_LAN` machine**. SA byte counters do not prove the tunnel works:
  office-started traffic flows while home-started traffic is being dropped.
- **Watch `map-failed`:** a rising `pfctl -si` `map-failed` counter means a
  NAT rule has a translation target with no address. Treat it as packet loss.
- **Do not add NAT on the IPsec interface** unless phase 2 is changed to
  match the translated address (pfSense phase 2 NAT/BINAT setting). Outbound
  NAT on enc0 is applied after the IPsec policy lookup, so it can only break
  traffic here.
- An old note says to "rekey the tunnel and compare lifetimes" when packets go
  out and nothing returns. That fixes a different fault: mismatched SAs, where
  `netstat -s -p esp` counts decryption or no-TDB drops. Check the
  `map-failed` and "invalid outbound packets" counters first. They show
  whether the packets ever left.

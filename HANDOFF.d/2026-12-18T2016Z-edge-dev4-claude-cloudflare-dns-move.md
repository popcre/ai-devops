---
issue: 3782
status: OPEN
owner: claude/dns-cloudflare-record
---

# Finish the Cloudflare DNS move: remove one old firewall entry

## 0. Business decisions only the owner can make

- *Not part of this work, not blocking:* is the edgeucational.com website still in use? It was failing on 2026-12-16 at the same servers it used before the move. Recommendation: leave it alone unless Albert says it matters. Asked once on 2026-12-16, unanswered.

Already settled, do NOT re-ask: move everything to Cloudflare (2026-12-16); keep the DNS Made Easy account but do not renew it (2026-12-18).

## 1. What this application is

Not an app. It is the DNS (the internet's address book) for Albert's domains. Porkbun is the registrar, Cloudflare now answers for all of them, and DNS Made Easy is the former provider. "ironcurtain" is the pfSense firewall at Albert's home (916). It reports its changing home address under the name 916.alberthazan.com. Full facts: https://github.com/popcre/ai-devops/blob/main/docs/dns-cloudflare.md

## 2. What we set out to do this session, and why

Let AI sessions manage DNS. DNS Made Easy wanted more money for API access, so Albert chose to move to Cloudflare.

## 3. Current state

- Done and verified 2026-12-18: all seven domains are on Cloudflare at three public resolvers, and records match.
- Done and verified: DNS Made Easy automatic renewal is off; the account expires 2027-02-17.
- Done and verified 2026-12-16: the firewall's new Cloudflare client wrote the correct home address to Cloudflare.
- Not started: removing the firewall's old DNS Made Easy client, "916 Home". It is harmless.
- No code was changed. The documentation is in the same pull request as this file.

## 4. Everything we tried that did NOT work

- Opening the firewall's web page on 2026-12-18: Chrome stopped at its self-signed certificate warning. Albert was asked to sign in; try the SSH route in section 8 first, so he does not have to.
- Checking registry nameservers with a normal PowerShell lookup returned nothing. Use RDAP, or a non-recursive nslookup for .me.
- The first save of edgeho.me at Porkbun had not reached the registry after about seven minutes. It appeared about two minutes after a second save.

## 5. Root causes and key findings

- The 916 name is also the home side's identity in the office VPN: https://github.com/popcre/ai-devops/blob/main/docs/ironcurtain-iml-ipsec-vpn.md. Deleting the wrong client could break that VPN when the home address changes.
- The repository records a VPN incident on this firewall dated 2026-12-18. Check for active work first.

## 6. Exact next steps

1. Wait until after 10:30 PM EST on 2026-12-18, when the last old answers should have expired. You'll know it is time when the clock says so.
2. Check that no other session is changing the firewall, and take a configuration backup. You'll know it worked when the backup file exists and is not empty.
3. In Services > Dynamic DNS, confirm the Cloudflare client "916 Home (Cloudflare)" is enabled and current, then delete only the DNS Made Easy client "916 Home". You'll know it worked when only the Cloudflare client is listed.
4. Compare 916.alberthazan.com from a public resolver with the firewall's current outside address, and confirm the office VPN is up. You'll know it worked when they match and the VPN is connected.
5. Update the two documents linked in sections 1 and 5, close https://github.com/popcre/ai-devops/issues/3782 and delete this file. You'll know it worked when the pull request is merged and the issue is closed.

## 7. Constraints and gotchas in force

This repository is public: never write home or office addresses into it. Never print tokens. Do not delete the DNS Made Easy zones or cancel the account; Albert chose to let it expire.

## 8. Access and environment

- Firewall: SSH details are in the "Admin access" row of https://github.com/popcre/ai-devops/blob/main/docs/ironcurtain-iml-ipsec-vpn.md. This session did not test that route.
- Cloudflare: 1Password vault vibe_coding, item "Cloudflare API Token - AI DNS manager (all zones, DNS and Zone edit)".
- DNS Made Easy and Porkbun: web sign-in by Albert only; not needed for the remaining steps.

## 9. Open questions and risks

- If step 3 is never done, the old client will probably start failing after 2027-02-17, with no effect on the domains.
- edgeucational.com's website fault is a server matter (section 0), not DNS.

Completeness check 2026-12-18: a newcomer can continue (sections 1, 3, 6), has what this session knew (4, 5, 8), and has risks and proof steps (6, 7, 9). Yes to all three.

---
issue: 3791
status: OPEN
owner: claude/916-alien session 2026-12-18 (ironcurtain VPN fix); successor takes it on its own branch
---

# Handoff — Windows installer aborts on an empty `.git` folder (deferred at wrap-up)

Written 2026-12-18 at about 3:48 PM EST on 916 (`916-alien`) by Claude.

## 0. ⚠️ Business decisions only the owner can make

None. Nothing in this workstream needs the owner. Every remaining item is
technical, and the AI handles it.

Already settled — do NOT re-ask:
- 2026-12-18: Albert confirmed the VPN outage was caused on our side by the
  December 16 pfSense upgrade. It was fixed and documented, as described in §3.

## 1. What this application is

[popcre/ai-devops](https://github.com/popcre/ai-devops) is Albert's AI
toolkit. It holds the skills, global instructions and helper commands that get
installed onto each of his machines. On Windows it is installed and updated
only by
[`bin/install-ai-devops-windows.ps1`](https://github.com/popcre/ai-devops/blob/main/bin/install-ai-devops-windows.ps1).
A guard hook refuses a plain `git pull` on the installed checkout's `main`; see
[`docs/deployment.md`](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md),
section "Installed checkout main guard". On 916 the installed checkout is
`D:\repos\ai-devops` (the command `ai-devops root` prints it). A stray clone at
`C:\repos\ai-devops` also exists there and must not be used.

## 2. What we set out to do this session, and why

Albert asked for two things:
- pull the latest repo;
- find out why his home network could not ping the office NAS (edgesynology1)
  over the pfSense IPsec VPN.

The VPN problem was fixed and documented (see §3). The installer bug in this
file was found while pulling. It was deferred under the wrap-up scope freeze
because Albert did not ask for it.

## 3. Current state — what is true right now

Done and verified:
- **VPN fixed.** The cause was a manual outbound NAT rule on the IPsec (enc0)
  interface of the home pfSense firewall `ironcurtain`. After the 2.9.2 upgrade
  it rendered as `nat on enc0 -> (enc0)`, and pf dropped every home-started
  packet (`map-failed`). The rule was disabled on 2026-12-18 at about
  12:15 PM EST. Ping and TCP 6690 to the office NAS then succeeded. The record
  is
  [`docs/ironcurtain-ipsec-enc0-nat-incident-2026-12-18.md`](https://github.com/popcre/ai-devops/blob/main/docs/ironcurtain-ipsec-enc0-nat-incident-2026-12-18.md).
  Merged in [#3755](https://github.com/popcre/ai-devops/pull/3755) and
  [#3756](https://github.com/popcre/ai-devops/pull/3756), and copied to
  [u2giants/techsupport#5](https://github.com/u2giants/techsupport/pull/5).
- **Repo pulled.** 916's installed checkout was advanced by the installer to
  `0b2b8a69` at the time. Exit 0 after the workaround below.

Not started: issue [#3791](https://github.com/popcre/ai-devops/issues/3791),
the code fix for the installer. No branch or code exists for it yet.

## 4. Everything we tried that did NOT work

1. Plain `git pull --ff-only` in `D:\repos\ai-devops`. Refused by the
   installed-checkout guard hook, which is expected. Use the installer.
2. Running the installer with no arguments. It defaulted to
   `-InstallRoot C:\repos`, so it prepared the stray `C:\repos\ai-devops` clone,
   then threw "Managed ai-task-gates launcher routes differ from the supported
   installation". The launchers point at D:. Fix: pass
   `-RepoPath 'D:\repos\ai-devops'`.
3. Running with `-RepoPath`. It aborted in "Installing repository-scoped
   skills" with `fatal: not a git repository`, thrown from
   [`bin/repo-identity.ps1#L149`](https://github.com/popcre/ai-devops/blob/main/bin/repo-identity.ps1#L149).
   Cause: `D:\repos\dflow\.git` was an empty directory. Workaround: `rmdir`
   that empty folder. The rerun then finished with exit 0. The code bug remains.

## 5. Root causes and key findings

- [`bin/repo-identity.ps1#L138-L150`](https://github.com/popcre/ai-devops/blob/main/bin/repo-identity.ps1#L138-L150)
  scans every folder under the clone scan roots (`C:\repos`, `D:\repos`,
  `%USERPROFILE%\repos`). It treats any folder containing `.git` as a
  candidate clone, then runs `git -C $clone remote get-url origin 2>$null`.
- The installer sets `$ErrorActionPreference = "Stop"` at
  [`bin/install-ai-devops-windows.ps1#L55`](https://github.com/popcre/ai-devops/blob/main/bin/install-ai-devops-windows.ps1#L55).
  Under that setting Windows PowerShell 5.1 turns native stderr into a
  terminating `NativeCommandError`, and `2>$null` does not stop it. A broken
  or empty `.git` therefore kills the whole install.
- The `git -C $clone worktree list --porcelain 2>$null` call a few lines
  further down has the same exposure.

## 6. Exact next steps

1. Create a worktree from `origin/main` on a new branch. Do not edit the
   installed checkout.
2. In `bin/repo-identity.ps1`, make the clone scan skip a candidate whose
   `.git` is not a valid repository. Smallest fix: wrap both git calls so
   ErrorActionPreference is `Continue` locally and the exit code is checked.
   Alternatively, skip the folder when `git -C $clone rev-parse --git-dir`
   fails. You'll know it worked when calling the scan function against a temp
   root holding an empty `.git` folder returns without throwing.
3. Add a regression test in the existing PowerShell suite that covers
   `repo-identity.ps1` (search `tests/` for `repo-identity`). Create a temp
   scan root with an empty `.git` folder and assert the scan completes. Run it
   under both `powershell` (5.1) and `pwsh`. You'll know it worked when the
   test fails on current `main` and passes with the fix.
4. Open a PR referencing #3791, queue it with `bin/ai-gh pr merge <pr> --auto`,
   and wait with `bin/ai-pr-wait <pr>`. You'll know it worked when the PR shows
   `MERGED` and #3791 is closed.
5. Delete this handoff file in that same PR, since the work is then complete.

## 7. Constraints and gotchas in force

- Never `git pull` the installed checkout. Update it only with the installer,
  and on 916 always pass `-RepoPath 'D:\repos\ai-devops'`.
- Test under both PowerShell 5.1 and pwsh: quoting and native-stderr
  behaviour differ between them.
- Reviews are advisory. Merge it yourself; Albert does not merge.
- ironcurtain's enc0 outbound NAT rule must stay **disabled**. Do not
  re-enable it.

## 8. Access and environment

- `gh` is authenticated as `u2giants`.
- ironcurtain is reachable over SSH as `root@pfsense-ironcurtain` (Tailscale)
  with key `916-alien`.
- VPN secrets live in 1Password `vibe_coding`, item "IPsec pre-shared key -
  ironcurtain 916 to Isaac Morris office (IML site-to-site, production)".
- The office NASes are reachable read-only through the synology-monitor
  connector (no tcpdump or ping on the NAS; `/proc/net/snmp` works).

## 9. Open questions and risks

- 2026-12-18: the office phase 2 keep-alive host (1Password `KEEPALIVE_HOST`) does not
  answer ICMP. Other office hosts do. This is probably that host's own
  firewall. It does not affect the tunnel and is noted in the incident record.
  Nobody is assigned; there is no symptom.
- 2026-12-18: the VPN settings record lists NAT traversal as "forced", but
  the live config is `on` (auto, `encap = no`). Traffic works as raw ESP, so
  no change was made.
- Risk: until #3791 lands, any machine with an empty or broken `.git` folder
  in a scan root cannot finish an ai-devops install.

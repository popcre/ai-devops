---
name: secrets-to-1password
description: Store or update credentials (passwords, API keys, tokens, keys) in Albert's vibe_coding 1Password vault with durable titles, tags, and context. 1Password is strictly for credentials — never file storage, non-secret notes, backups, or session-to-session messaging (use repos or Dropbox/ai/ for non-credential material). Use for every 1Password create/edit, "secrets sweep", "put this in 1Password", saving credentials or keys, or before writing a secret to a file.
---

# secrets-to-1password

**1Password is for credentials only (owner ruling 2026-12-21).** Never use
1Password as file storage, a document archive, a backup store, a general
reference wiki, or a session-to-session messaging or handoff platform. Do not
upload `Document` files, HTS files, bake-off evidence zips, database backups,
chunked archives, audit records, session handoffs, historical logs, or
standalone non-credential notes.

What belongs where instead:
- **1Password (`vibe_coding`):** credentials only (passwords, logins, API keys,
  tokens, SSH/signing/encryption keys, TLS certs/private keys, service
  accounts), operational warnings folded directly into a credential's own Notes
  field, and rare credential-locator pointer entries (pointing to a single
  shared key to prevent duplicates, or to a machine-local CLI auth file).
- **`Dropbox/ai/`:** private binary/zip archives, bake-off raw outputs
  (`Dropbox/ai/bake-offs/<repo>/`), database backups
  (`Dropbox/ai/backups/<repo>/`), blind auditor records/recovery zips
  (`Dropbox/ai/oracle-private/`), and closed historical logs
  (`Dropbox/ai/private-archives/`).
- **Repositories:** durable public rules (`popcre/ai-devops`), private
  host/network topology (`u2giants/ai-devops-private-config`), app-specific
  operational lessons (that app's repo), and active handoffs (`HANDOFF.d/` or
  GitHub issues).

An entry you DO store in 1Password must be usable six months from now by a
session with zero knowledge of today's conversation — able to **find it,
understand what it is, and use it safely without guessing.** A bare title and a
pasted token is a failure.

The vault already shows both outcomes. `Supabase Runtime Keys - shared POP
database (production)` is findable and self-explanatory. `coolify-secrets`, with
no tags and no notes, tells a future session nothing — it's a mystery blob
someone has to open and reverse-engineer. Write the first kind.

Shared by Claude and Codex/ChatGPT — the standard is identical in both. Claude
loads this skill automatically on the triggers above; Codex auto-loads nothing,
so read this file whenever a task will write to the 1Password MCP.

## Two ways in

This skill runs in either mode; the title/tags/notes standard below is
identical for both, and applies to **every** create or update you make through
the MCP. If you are about to call `note_create`, `password_create`, or
`item_edit`, you are in this skill — there is no "quick save" path that skips
the standard.

- **Sweep** (from `wrap-up`, `session-docs-update`, or "secrets sweep"): scan the
  session for any credential that appeared — pasted in chat, printed by a
  command, read out of a `.env`, generated for a new service, or embedded in a
  URL or git remote. For each one, check whether it's already in the vault and
  store what isn't. If nothing turned up, say so explicitly rather than staying
  silent — "no secrets found" is a real result; silence reads as a skipped step.
- **Single entry** ("save this key"): you already have the one credential. Skip
  the scan and go straight to the rules.

Non-credential notes, files, handoffs, and archives do **not** go in 1Password —
put them in their repository or `Dropbox/ai/`.

## Moving a secret VALUE safely

The global rule says values move only through pipes or protected files. This is
the operational detail behind it — read it before you touch a live credential.

**The failure this prevents.** A secret is exposed the moment it reaches
anywhere a human or a log can read it: a chat transcript, terminal scrollback,
an error message, a process list. On 2026-08-21 a live 1Password
service-account token was exposed in a chat transcript *minutes after it was
created to replace an earlier one*, and was needlessly rotated a second time.
Both exposures had the identical cause: the value sat in a command-line argument,
and a parse error echoed the whole command back.

**Load the one-vault key first (owner ruling 2026-12-29).** AI sessions and
helpers open 1Password only with the service-account key, which reaches only
`vibe_coding`. Prefer the 1Password MCP; it loads the key itself. Before any
direct `op` command, including one inside another repository's script or skill:

```bash
export OP_SERVICE_ACCOUNT_TOKEN="$(tr -d '\r\n' < ~/.config/ai-devops/op-service-account)"
```

```powershell
$env:OP_SERVICE_ACCOUNT_TOKEN = (Get-Content -Raw "$HOME/.config/ai-devops/op-service-account").Trim()
```

Never use Albert's personal 1Password sign-in, never ask Albert to turn on
"Integrate with 1Password CLI" (it is off on every computer), and never run `op signin` or `op account add`. "No
accounts configured" means the key was not loaded: load it. A script that calls
`op` must load the key itself and stop with a clear message when it is missing.
Every `op item` command also needs `--vault vibe_coding`; the key is refused without it.

**Allowed transports**

```bash
# pipe it — the value never becomes an argument
op read "op://vibe_coding/<item>/<field>" | ssh host 'umask 077; cat > /path/file'
```

- `op run --env-file …`, `op://` references, and the 1Password MCP `op_run` tool
  with `op://` values in `env` (protected injection — the tool redacts them).
- Write it straight into a `0600` file, then have the consumer read that file.

**Forbidden — each of these has leaked a real credential**

- ANY command-line argument: after a remote command string, in `--flag=value`,
  or as a `VAR=value cmd` prefix. On a parse error, a wrong argument position, or
  a non-zero exit, the shell echoes the whole command — permanently.
- Asking Albert to paste, save, or set up a secret. Find it in 1Password or
  obtain it through the provider's authenticated tools yourself (owner ruling
  2026-09-28: AI performs all manual steps).
- `--reveal` into a terminal, or `echo`/`cat`/`grep` "just to check it looks
  right".
- Running any of this under `set -x`, a verbose/debug HTTP mode, or through a
  consumer that echoes stdin. A pipe is not safe if something downstream prints.
- Calling `op item edit` from a non-interactive subprocess that inherits a
  pipe on stdin — the CLI tries to read a JSON template from stdin and fails
  with `invalid JSON provided` even though the arguments are correct. Always
  run it with stdin redirected from `/dev/null` (learned 2026-10-27 on hetz;
  cost three failed writes before diagnosis).

**Verify by fingerprint, never by printing**

```bash
printf '%s' "$value" | sha256sum | cut -c1-16
```

Use it to answer "is this the same token?", "did the write take?", "which of the
four service-account tokens is this?" — without the value ever being displayed.

**Exposed only on this computer: redact and leave it (owner rulings 2026-10-27
and 2026-11-02).** First establish where the value went. If it appeared only in
this computer's chat transcript, terminal, files, or local logs, redact every
occurrence, including private backups of that transcript, and stop. Do not
rotate, open a rotation issue, or treat it as compromised. The AI provider
processing the session does not count as publication. The containment and rotation
guidance below applies only to a value published off this computer (GitHub, CI
logs, or an outside service); the hard rules, naming standard, and reporting
checks apply to every secret.

**Containment is not remediation for a published value.** Removing a secret from one file does not
invalidate copies already taken. Before reporting a leak handled, sweep the whole
machine — `.bak-*` files, shell history, config files and their auto-backups,
setup scripts, archives — and say plainly that only rotation retires a published
value. Search by pattern and report PATHS ONLY; never print a matched line:

```bash
grep -rl "ops_eyJ" "$HOME" --exclude-dir=.cache      # paths, not contents
```

Rotate it yourself (owner ruling 2026-09-28, Albert Hazan: "never ask a human
to approve"): report the compromise, record a rotation plan on the tracking issue naming the exact
credential, provider, and every consumer, rotate through the provider's authenticated tools, update
1Password and every consumer, and prove the new value works. For a published value, revoke
it as soon as the replacement is in place; never extend its life beyond the
swap. Never ask Albert
to approve it. **Exception:** `1Password Service Account Token - hetzner_vps` is
under a standing owner no-rotation directive (accepted residual risk, 2026-08-10;
`docs/transcript-leak-audit-2026-07-19.md`); do not rotate it, and a reviewer
must refuse any plan that does, until Albert withdraws that directive. On
2026-12-21 1Password reported that service account as deleted, and the entry was
archived in the owner-approved vault cleanup; do not restore it for use.

## Hard rules

1. **Vault is always `vibe_coding`** — the only vault the service account can
   reach. Resolve its ID with `vault_list` rather than hardcoding; today it is
   `pimcaogmxxzoafh7lsluj6uxkq`, and reading it live costs one call and survives
   a vault rebuild.
2. **Search before creating.** Run `item_lookup` on the vault for the service
   name, the app name, and the secret type. If a matching entry exists, `item_edit`
   it — a second near-duplicate entry is worse than none, because now a future
   session has to guess which one is live.
3. **Never paste secret values into files, docs, commits, or chat.** The value
   goes into the entry and nowhere else. To *use* a secret afterward, prefer
   `op_run` with an `op://vibe_coding/<item>/<field>` reference so the value never
   enters the transcript.
4. **Rotate or overwrite a live credential only with a recoverable plan.** Adding a
   new entry is safe; replacing a live value can break running apps. For a planned (not published) rotation keep the old value
   recoverable until the new one is proven; update every consumer, and prove the new value works. If the
   value you hold conflicts with what's stored, verify against the provider
   yourself. Rotation follows the reviewed plan above; never ask Albert to approve
   it (owner ruling 2026-09-28).
5. **Never store a value you can't confirm is complete.** A truncated or
   placeholder secret is worse than no entry at all: it looks authoritative, so a
   future session wires it in, gets a 401, and burns a session finding out. If the value looks partial, obtain the full one from the provider yourself rather
   than saving it with a warning attached.
6. **Tags are mandatory** (see below). Untagged entries are the ones that rot.
7. **Report each entry back** with its title, item ID, and `op://` reference so
   Albert can see it landed.

Rules 4 and 5 collide often — you hold a value and something similar is already
stored. Resolve it by shape first (a Twilio auth token is 32 hex; a Supabase key
is a three-segment JWT), and if you still need to know whether two values match,
compare hashes rather than revealing either:

```
op_run: op read "op://vibe_coding/<item title>/<field>" | sha256sum
```

Compare that against the hash of the value you hold. Matching hashes mean it's
already stored and there's nothing to do. `item_get` with `reveal: true` would
answer the same question by printing a live production secret into the transcript
permanently — reach for the hash instead.

## Which tool to use

The MCP has no generic item-create tool, so category follows from the tool:

| What you're storing | Tool | Category |
|---|---|---|
| API key, token, connection string, service-account creds, multi-field env sets, SSH keys, anything that isn't a username+password login | `note_create` | SecureNote |
| A real login (username + password, usually with a URL) | `password_create` | Login |
| A standalone password with no username | `password_create` | Password |

The older `ApiCredentials` entries in the vault predate this MCP and can't be
recreated through it — use `note_create` with concealed fields for API keys and
match the good entries' structure, not those legacy ones' category.

Need a new password rather than storing an existing one? `password_generate`
(or `password_generate_memorable`) first, then create the item.

## Title index: exact titles of items that exist (vault `vibe_coding`)

Listed 2026-10-21 through the 1Password MCP (titles only). Look here before
searching. When you create an item, add its exact title to this list in the
same change if it is safe to publish. Never add a value, private hostname,
address, or project identifier.

- ScaleDown: `scaledown.ai API key for testing`, `scaledown.ai API key for
  popdam image tagging`, `scaledown.ai API key for designflow dflow plm`
- Supabase shared database: `Supabase Runtime Keys - shared POP database
  (production)`, `Supabase DB Password - shared POP database`, `Supabase CLI
  Personal Access Token`, `Supabase Preview Branch Credentials - shared POP
  database (shared-db-schema-rehearsal)`
- `Supabase Secret Key - POP CRM background jobs (production, popcrm_jobs)`
- `Supabase DB login merch_value_reader - shared POP database (production,
  read-only)` (only for the Teams request checker)
- Reviewer/model keys: `deepseek API key for reviewer only`, `GLM z.ai API`,
  `Meta ai Muse Spark API Key tied to hello@popcre.com`,
  `ai provider api keys openai deepseek claude` (holds the per-app Claude keys)
- GitHub: `GitHub App - pop-ai-watchers`, `GitHub PAT ai-devops RUNNER pool read token`,
  `GitHub App - popcre-shared-db-mirror (production)`,
  `GitHub App - u2giants-shared-db-mirror (production)`,
  `GitHub App - popcre-shared-db-automation (production)`,
  `GitHub App - popcre-shared-db-settings-read (shared-db branch protection, read only)`
- Hosting: `Railway API`, `Coolify API Token - Hetz production VPS`,
  `cloudflare token`, `cloudflare-tunnel-tokens`,
  `Cloudflare API Token - AI DNS manager (all zones, DNS and Zone edit)`,
  `Cloudflare API Token - pfSense home DDNS 916.alberthazan.com
  (alberthazan.com DNS edit only)`
- Transcript mirror: `Dropbox OAuth token - rclone on hetz (transcript mirror)`
- Network: `IPsec pre-shared key - ironcurtain 916 to Isaac Morris office (IML
  site-to-site, production)`, `DNS Made Easy dynamic DNS password -
  ironcurtain pfSense 916 Home (older entry)`
- DesignFlow live: `DesignFlow product-type health check scheduler key -
  popcre-item-prod (production)`
- DesignFlow sandbox test logins: `DesignFlow PLM vendor account test login 1 -
  alsand sandbox (users.level=vendor)`, `DesignFlow PLM vendor account test
  login 2 - alsand sandbox (users.level=vendor)`
- `bizanalysis interview admin token - Cloudflare Worker (production)`
  (rotated 2026-12-29, popcre/ai-devops#2816 closed)
- `DigitalOcean Spaces key - Backrest (nyc3, production, backrest bucket only)`
- `Seafile NAS status token - POP Creations (production)`

For the Linode Seafile item, search 1Password for `Linode Object Storage keys - Seafile`
(rotated 2026-12-29, popcre/ai-devops#2816 closed).

## Title format

`<What it is> - <App/scope> (<qualifier>)`

The title is the only thing `item_lookup` matches on, so it must contain the
words a future session would actually search: the service, the app, and the
environment. "Which one is this?" should never survive reading the title.

Good, from the vault:
- `Supabase DB Direct URL - The Oracle (CURRENT PROD, theoracle)`; resolve its
  project ref with `ai-private-config value supabase_oracle_prod_ref` when needed.
- `Designflow - Azure Graph client secret (AZURE_CLIENT_SECRET)`
- `logo.dev publishable token - popcrm-web`

Bad: `backend-secrets`, `api key`, `token`, `notes`, `new entry` — no app, no
environment, nothing to search on.

Include the qualifier whenever more than one of a thing can exist: prod vs
sandbox vs preview, which project ref, which machine, read-only vs read-write.
Distinguishing prod from sandbox in the title is what stops a future session
running a destructive command against production.

## Tags

Six to eight lowercase tags, drawn from these axes so that any reasonable search
angle lands on the entry:

- **service**: `supabase`, `github`, `cloudflare`, `azure`, `trigger.dev`
- **app/scope**: `popcrm`, `poppim`, `popdam`, `designflow`, `the-oracle`, `shared-db`, `hetz`
- **environment**: `production`, `sandbox`, `preview`, `local-env`
- **purpose**: `runtime-secrets`, `migrations`, `ci`, `github-actions`, `browser-test`, `api`, `read-only`, `reference`, `ai-session`

Reuse existing vault tags rather than inventing synonyms — `item_list` shows
what's already in use. A fresh tag nobody else uses helps no one find anything.

## Notes: the part that actually matters

Follow the shape of `Supabase Runtime Keys - shared POP database (production)`,
which is the best entry in the vault. Write for a stranger, not for yourself
today:

```
<One or two sentences: what this is and what system it belongs to.>

<Non-secret identifiers: project ref, URL, account, host, username, endpoint.>

Use cases for future AI sessions:
- <Concrete task this unlocks.>
- <Another.>

<Where it's used / who owns it: repos, file paths, containers, CI workflows.>

<Guardrails: what NOT to do with it, and which other entry to use instead.>

Created during the <YYYY-MM-DD> <topic> session because <why it needed storing>.
```

Each block earns its place:

- **Identifiers** stop a future session from having to reveal the secret just to
  work out which project it points at. Non-secret context belongs in plaintext.
- **Use cases** are the difference between an entry that gets used and one that
  gets ignored. A session searching "how do I run migrations" needs to recognize
  this entry as the answer.
- **Ownership** answers "if I change this, what breaks?" Name the repo and the
  path. Remember the scope boundary: host-level things on `hetz` are owned by
  `u2giants/ansible`, app containers by Coolify — say which, so a future session
  doesn't hand-edit a box that Ansible will revert.
- **Guardrails** are where real damage gets prevented — e.g. *"Do not put
  service-role keys in browser app repos, GitHub Actions logs, or committed .env
  files. Frontends use anon keys only. For migrations use the separate item
  'Supabase DB Password - shared POP database'."* Cross-reference sibling entries
  by exact title so the reader can jump straight there.
- **Provenance** with an absolute date explains why it exists and how stale it
  might be. "Recently" or "last session" is meaningless to a stranger.

Put non-secret metadata attached directly to a credential in plaintext `text`
fields (they're readable via `item_get` without `reveal`, so future sessions
can orient without exposing anything). Put every actual secret in a `concealed`
field. Name fields after the env var they populate — `SUPABASE_SERVICE_ROLE_KEY`,
not `key2` — so a session rebuilding a `.env` can map them mechanically.

## Worked example

```
note_create(
  vaultId: "<from vault_list>",
  title: "Coldlion ERP API Key - x5.coldlion.com (production, read-only)",
  tags: ["coldlion", "erp", "api", "production", "read-only", "ai-session"],
  notes: """
Read-only API key for the Coldlion ERP REST API at x5.coldlion.com, used to pull
order and inventory data into POP reporting.

Base URL: https://x5.coldlion.com/api/v5
Account: integrations@popcre.com
Auth header: Authorization: Bearer <COLDLION_API_KEY>

Use cases for future AI sessions:
- Pull order/inventory data when reconciling ERP figures against PIM.
- Probe ERP endpoints while debugging a sync mismatch.
- Rebuild the sync job's env without asking Albert for the key.

Used by the ERP sync job in u2giants/poppim-web (services/coldlion/). Not
consumed by any browser frontend.

This key is read-only and cannot write to the ERP — if a task needs writes, stop and report it blocked rather than hunting for a stronger credential. Do not commit it to
.env files or echo it in CI logs; use op:// references instead.

Created during the 2026-07-15 ERP sync session because the key was living only in
a local .env and would have been lost on machine rebuild.
""",
  fields: [
    { idOrTitle: "COLDLION_BASE_URL", type: "text", value: "https://x5.coldlion.com/api/v5" },
    { idOrTitle: "COLDLION_ACCOUNT", type: "text", value: "integrations@popcre.com" },
    { idOrTitle: "COLDLION_API_KEY", type: "concealed", value: "<the key>" }
  ]
)
```

## Before you report it done

Re-read the notes as the stranger: could they find this entry by searching for
the service, and then use it with no further questions? If the notes don't say
what it unlocks, where it's used, or what not to do with it, expand them. Too
much detail costs a few seconds of reading; too little costs Albert a session.

Then confirm with `item_get` (no `reveal`) that title, tags, notes, and field
names landed, and report the title, item ID, and `op://vibe_coding/<title>/<field>`
reference. In sweep mode, report one line per secret — including the ones you
found already stored, so Albert can see the sweep actually looked.

When a secret came from a file on disk (a local `.env`, a scratch file), say so
and recommend replacing it with an `op://` reference — the vault copy doesn't
help if the plaintext original is still sitting there waiting to be committed.

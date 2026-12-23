---
name: pop-business-rules
description: Use first for everyday staff questions, including short or ambiguous ones without a company or app name, ones that sound like general knowledge, and ones about an item, picture, line or file that is not attached. Prefer POP evidence to generic industry answers about licensing contracts, guarantees, royalties and likeness rights, brands, pricing, customers, merchandise, product codes, customs classification (HTS), freight terms (FOB), delivery evidence, orders, dates, inventory, approvals, samples, transit times, schedules and stage lists, how to classify or handle an item, process owners, email, file dates and asset management. Includes requests to locate terms or figures even when no contract is attached. Also use for POP features, reports, eligibility, field meaning, counts, fixes, imports, exports, audits and rule changes in Oracle, DesignFlow, PopDAM and PopCRM. Excludes unrelated legal advice, programming and deployment conventions.
---

# POP Business Rules

The Skill is the procedure. The rules themselves live only in the canonical
`popcre/shared-db/docs/business-rules/` library.

## Start here

A staff question needs only a lookup: no task gate, `ai-kb brief`, branch check
or repository instructions. An empty folder or a missing attachment is normal
and never a reason to stop or to ask which file is meant before looking.

1. **Open the library by exact path.** Try
   `../shared-db/docs/business-rules/application-map.md` from the current
   folder, then `shared-db` directly under this computer's repositories folder
   (the parent of any known checkout). Use the file tool on that exact path.
   Do not glob or list the parent folder: it is large and times out, and a
   refused listing or shell command does not mean the library is absent. If
   neither path opens, read the canonical copy with
   `gh api repos/popcre/shared-db/contents/docs/business-rules/application-map.md -H "Accept: application/vnd.github.raw"`.
2. **Search the map** for the staff wording and one or two synonyms. Match the
   decision being asked, not only a name in the question. A licensor, customer
   or factory name can belong to several topics.
3. **No clear row? Search the topics.** Grep the `business-rules` folder itself,
   case-insensitive, for the distinctive words and synonyms. Many settled rules
   are single bullets inside a long section. Do this before saying the library
   has no answer.
4. **Read the linked passage**, with its parent status, corrections, exceptions
   and neighboring bullets, and find the sentence that supports the answer. If
   a read fails, retry with a simple text search in that file. In PowerShell:
   `Select-String -LiteralPath $topic -SimpleMatch -Pattern $heading -Context 2,12`.

The map and a search snippet only locate the passage. Never answer from them,
from general knowledge, or from a failed command. Respect access restrictions.
Give the general rule first when it resolves the question, then ask for a
specific item only if the rule needs one. Prefer the company's usage over an
industry definition. For a location question, report the most specific
authorized file or table the passage names, even when the value is unknown. For
a missing agreement, finding its authorized source differs from reading a value.

Before answering, verify the proposed answer against the actual passage:

- For a count, reconstruct each filter in order. Check which rows **remain**
  versus how many were removed. Test one inclusion and one exclusion against
  the wording. Give the method when asked how. Never present a dated example
  as a live result or repeat individual records. For any method or formula,
  give every step and condition the passage lists. "Apply the filters" is not
  a method.
- For comparisons, identify what each side measures and under which
  conditions they coincide or differ. Keep separate transactions separate.
  Check for an open question before giving a categorical answer or estimate.
- Read through corrections. Distinguish business meaning from a misleading
  implementation label. State what reliably distinguishes the cases.
- Name the authorized person or role explicitly. A staff reader is not
  automatically the owner or the speaker quoted in a decision. Write the name,
  never "you". If the rule names nobody, say that it names nobody.
- A reported case is not a general rule. Check whether examples refer to
  the same record, whether a premise is supported and what remains unknown.
- For "where" questions, check that a location explicitly belongs to the
  requested dataset. A nearby privacy instruction for a different dataset
  is not its storage address. Give the known source and custodian without
  inventing a location.
- Answer only what was asked. Include the exact topic filename, section
  heading and local business status together, even for unknowns. A current
  document can contain proposals. Don't turn unrelated gaps into requests.

For read-only staff answers give the conclusion first. Reread the passage, then
spend the remaining words on it, not on extra topics. Name the exact field,
marker, formula or list the passage gives. Then add, in a short clause each, the
limits the passage itself states: its exception or exclusion,
the paired case a reader could confuse with it (the other party, term, role,
status or source), who may not decide, and the date of a dated figure with a
note to reconfirm it. A correct conclusion without its stated limit is an
incomplete answer. End with a short source line in this form:
`topic.md → exact heading (business status)`. Check the topic's opening
business status if the passage lacks one. A sibling heading's authority
or date does not carry over. A proposal repeating an established fact
does not reopen it. Reporting a proposal or unknown completes a lookup.
Do not ask the reader for sign-off, invent a follow-up assignment, or add an
open, blocked or unassigned item merely because a rule has limits. A lookup
answer carries no "Still open" block. "The
company has not settled this" is an answer. "I could not find it" is not, so
use it only after step 3 and say what was searched.

For repository knowledge capture, recovery or retrieval work, read the [pilot STATUS](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md) first. Do not re-plan.

Translate the request into business questions before selecting data or
writing tests. Look up the entity, synonyms and action in the task map even
when the application is absent. Follow the operations and systems of record
topic for handoffs, evidence and process ownership. If the map misses a term,
search the canonical topic headings and text, then repair the missing route
when in scope. Cross-check the app's own procedure and decisions index.

Use the most specific dated authority for the decision. A document may mix
settled sections, proposals and superseded examples. Record what qualifies
and what must be excluded, the topic and heading, and any unresolved conflict.
Exercise both outcomes, including data that changes between steps. An opened
document alone does not demonstrate that the decision followed it.

1. Locate `popcre/shared-db`. Prefer a current canonical checkout. A consumer
   repo's `shared-db/` directory is a read-only mirror and may lag `main`.
2. Open `docs/business-rules/application-map.md` by searching its task column.
   From the current shared-db root in Bash, substitute a short staff phrase
   for PHRASE. Use one phrase per decision. No model or external call is needed.

   ```bash
   awk -F'|' -v q='PHRASE' '/^## Map by task/{tasks=1;next} /^## /{tasks=0}
     tasks && q!="" && index(tolower($2),tolower(q))' docs/business-rules/application-map.md
   ```

   Prefer the specific intent over a broad match. Resolve ties from the
   question, never by rank alone. Search synonyms, the application row and
   topic headings on a miss. For values, check the map's Business data
   locations and follow the authorized pointer. A formula is not a value.
3. Use each relevant link's heading text and file. To read only its passage
   and enclosing context, substitute the exact heading and path below
   (quote as literal data, never evaluate Markdown as shell input).

   ```bash
   awk -v title='HEADING' '
     {sub(/\r$/,"")}
     /^##+ / {
       n=index($0," ")-1
       if (found && n<=depth) exit
       if (!found) {
         for (i in context) if (i>=n) delete context[i]
         if (substr($0,n+2)==title) {
           for (i=0;i<n;i++) printf "%s",context[i]
           found=1; depth=n
         }
         level=n
       }
     }
     found {print; next}
     {context[level+0]=context[level+0] $0 ORS}
     END {if (!found) exit 1}
   ' 'TOPIC_PATH'
   ```

   Check that the heading is unique and matches the fragment. For duplicate
   headings, missing links or very long sections, locate line numbers and
   read the scoped range with its qualifiers. Stop at retired examples.
   Keep status and dated authority from the passage and parent, including
   exceptions. Never use audits or superseded passages as current rules.
   Cross-topic work must check every applicable passage. Before relying on
   a mirror compare the map and topic against current canonical main.
4. If the local map or a required topic is missing or stale, read canonical
   `https://github.com/popcre/shared-db/tree/main/docs/business-rules` and say
   that the canonical source was used.

Never infer a Settled business rule from code, database shape, screens, or old
plans. Those can reveal behavior, evidence, conflict, or an unanswered question.

## Rule status

- **Settled:** confirmed by Albert or an explicitly named business authority.
- **Proposed:** a suggestion awaiting approval. Do not implement it as Settled.
- **Historical:** previously true or previously documented, but not controlling.
- **Unknown:** evidence does not answer the question. Do not guess.

## Read or explain

- State which applicable topics were read.
- Separate Settled, Proposed, Historical, and Unknown findings.
- Cite the official topic and relevant heading.
- Report material contradictions instead of silently choosing one statement.
- Follow links to implementation evidence only when the question needs it.

## Check actionable business output

Determine from the request, actual content and destination whether a row
describes the current state, changes an assignment, or requests a new
record. A valid existing row may be described even when no action is needed.
For a change or creation, apply the rule and exclusions to the proposed
action and prove each row is in scope. Check descriptive and actionable
parts separately when they appear together.

Before presenting, handing off or executing an actionable business message,
workbook, load or automation, run `ai-kb delivery` on the exact final
payload and authorized destination. Check message and attachments together,
including all workbook sheets and hidden rows. Verify the current rule,
recipient's authorized role and channel or unattended target. Recheck the
digest and permission immediately before use, and repeat after any mutation.
Withhold an action when its contents or scope cannot be verified. If
`ai-kb delivery` returns `trusted-delivery-authority-unavailable`, no trusted
delivery authority is configured on this computer: do not claim the message
passed, do not remove or bypass the check, withhold sending the actionable
message or artifact, and report that authority is not configured. A pass from
the local host authority proves cooperative exact-byte preflight against that
host's configured grants, not remote server-side interception or isolation from
a hostile process running as the same OS user. A pass grants no permission to
send or execute. Routine status and read-only results do not need this action
check.

An ordinary question or update to staff needs no `ai-kb delivery` check when it
goes to a shared Teams group chat titled `<Name>+Claude+Albert` that includes
Albert Hazan (owner ruling 2026-12-23). A request to create, change or switch
merchandise-group or ColdLion codes, and any file staff will act on, still
needs the check there. Never message staff privately. This removes only the
check: it grants no permission to send.

## Add or change a rule

1. Capture the exact business question, answer, authority, and effective date.
2. Update the existing business-topic document. Create a new topic only when no
   current topic fits. Organize by business subject, never by application.
3. Mark the rule Settled, Proposed, Historical, or Unknown. Only Albert or the
   named authority can make a new statement Settled.
4. Search `shared-db` and every relevant application repo for competing current
   statements. In the same workstream, correct them, mark them Historical, or
   replace them with a pointer to the companywide topic.
5. Update `application-map.md` when relevance changes.
6. Keep application field names, screens, code paths, and technical safeguards
   in the application as implementation evidence. Do not copy the business rule.
7. If authority is missing, ask one plain business question and leave the rule
   Proposed or Unknown until answered.

## Audit an application or document

1. Build the applicable-topic list from the map.
2. Compare the application, code, workflow, and documents against Settled rules.
3. Report:
   - behavior that conflicts with a Settled rule;
   - a Proposed or Unknown rule implemented as though Settled;
   - duplicate or stale current-looking authority;
   - missing business decisions;
   - broken library links;
   - implementation evidence mislabeled as business authority.
4. A read-only audit does not authorize code or data changes. Implement fixes
   only when the user requested them.

## Boundaries

- Never copy rule content into this Skill.
- Never edit a consumer repo's `shared-db/` mirror.
- Database structure changes route through `shared-db-change` (claim-first);
  this Skill grants no database-change authority.
- Outside-sourced writes into curated Master Data retain shared-db governance.
- Licensed row contents stay in approved private repositories and never enter
  public docs, issues, commits, or outside-model prompts.
- Preserve plans and incident records as evidence when useful, but label them
  Proposed or Historical so they cannot compete with current authority.

---
name: coldlion-mg-changes
description: Mandatory pre-flight before ANY work, suggestion or answer about POP merchandise-group (MG01–MG10) codes, ColdLion merch groups, Jamielynn's ColdLion change workbook, Carlos's MG code requests, MG code duplicates, switching codes on/off, re-coding items, or DesignFlow's merchGroup mirror and parent tree. Loads the lessons from two months of mistakes and runs the live ColdLion duplicate/already-done check before anything is proposed.
---

# ColdLion merch-group changes

Two months of MG work produced repeated, costly mistakes: duplicate codes
sent to Jamielynn, codes switched off while items still used them, rows asking
for work already done, and a production sync incident. This skill is the gate.
Follow every step before you propose, sheet, or change anything MG-related —
including when you are only *answering a question* about what should change.

A staff question about what the rule is or what happens, with no change
proposed, needs only the `pop-business-rules` lookup. Answer from the rule
passage and stop. Do not search issues or code for it.

## 1. Load the knowledge (every time you propose or change something)

Read, current from GitHub:

1. `popcre/shared-db` `docs/business-rules/merchandise-and-product-taxonomy.md` — the Settled
   rules (division scope, division+category code scope, parent tree, ColdLion
   identity). Rules win over anyone's request, including Carlos's.
2. `popcre/designflow-data-syncing` `docs/coldlion-mg-lessons.md` (private; `gh api` or a local checkout on `develop`) — every past
   mistake, finding and ruling, with the check that prevents it. Read the
   "Before you propose anything" list in full; skim the log for your topic.
3. The open work issue: `popcre/designflow-data-syncing#118` (Carlos /
   Jamielynn reconciliation) and `#103` (merch-group sync repair). Read the
   latest comments; they record what is done and what is decided.

Use the `pop-business-rules` skill if a rule is unclear. Never infer a rule
from code, data shape or an old workbook.

## 2. Who decides what

- **ColdLion owns every MG code, name and active flag.** DesignFlow only mirrors
  them (nightly) and never writes them, except an exact copy of ColdLion.
- **A used value that is on in ColdLion is always on in DesignFlow.** Albert,
  2026-12-20: "if a Merchgroup (MG) value exists and is turned on in coldlion,
  and we have items tied to it, it is always active in our system." The nightly
  copy does this. Never ask him whether to switch such a value on.
- **After every nightly copy our MG list matches ColdLion's** ([rule](https://github.com/popcre/shared-db/blob/main/docs/business-rules/merchandise-and-product-taxonomy.md#designflow-never-contradicts-coldlion-on-mg-values--settled-owner-ruling-by-albert-hazan-2026-12-21)).
  A value ColdLion does not have is off here. A difference the copy does not explain
  is a fault in the copy: fix the copy. Never leave it, fix single rows by hand, or
  ask Albert about it. Only the parent tree is ours; nothing is hard-deleted here.
- **Getting rid of a value happens in ColdLion.** For a duplicate, add workbook
  rows that move the items to the most-used value, then delete the other. Do
  not switch it off in DesignFlow.
- **Every MG value has only one parent, and we never create MG values.** Albert, 2026-12-30: "we don't create MG values on our side. we only use what coldlion gives us. the only thing we can do on our side is set an MG value's parent-child relationship once it comes in on the coldlion API and is not linked to any parent"
  If the same division + type + category + code already has a parent in live
  `dflow_prod."merchGroup"`, never add a second one. Request a new ColdLion value for
  the needed MG01 > MG02, even when the same name exists under another parent, but only
  when a real product needs it. Older values with several parents are existing
  exceptions: do not copy or change them. Albert,
  same day: "if an mg value is needed we must have coldlion add that missing MG value and on our side we record the parent child relationship so that when the value comes over the coldlion API in it's automatically linked. every MG value can have only 1 parent."
  ([rule](https://github.com/popcre/shared-db/blob/main/docs/business-rules/merchandise-and-product-taxonomy.md#mg02--mg03-parent-child-tree--settled-owner-ruling-by-albert-hazan-2026-11-19)).
- **DesignFlow owns only the MG01 > MG02 > MG03 parent tree.** Changes go
  through `popcre/shared-db` (load `shared-db-change`); the DesignFlow login
  cannot insert rows.
- **Jamielynn makes ColdLion changes**, from the ONE Dropbox workbook
  `ai/For Jamielynn - ColdLion changes still to do - <date>.xlsx`. Add a tab and
  a Read me line to it; never create a new file. It must contain only work she
  can do now — no done rows, no blocked rows (blocked → a GitHub issue).
- **Only Carlos requests new MG codes**; admins review. A Carlos answer that
  contradicts a Settled rule is checked against the rules and live usage and
  raised with Albert before it goes anywhere.
- **Ask Carlos for a new MG02 or MG03 value only with the Teams tool
  `send_value_request`** (Albert, 2026-12-31). It runs the check in section 3 on the
  Teams server and sends the text or refuses it. Try `dry_run: true` first. A
  refusal is final until the facts are right; never send it another way.

## 3. Check live before proposing (mandatory)

Put every proposed row in a CSV (`action,division,mg_type,category,code,name,item,parent`,
plus `split` when needed; actions `add | on | off | rename | item`) and run the bundled checker through the
1Password `op_run` tool:

```
argv: ["python", "<this skill dir>/mg_precheck.py", "<proposals.csv>", "<tree.csv>"]
env:  K = op://vibe_coding/Coldlion ERP API key x5.coldlion.com/credential
      PYTHONIOENCODING = utf-8
```

`tree.csv` is DesignFlow's parent tree, exported fresh with the query at the top of
the checker, `items` column included. Without `items`, a code that an MG02 only
borrows cannot be told from its own value, and the row blocks.

- **The same name under another parent is allowed**, an MG02 under another MG01 and an
  MG03 under another MG02 (Albert, 2026-12-31: "it's not just MG02. allow the same MG02
  name under another MG01 and same MG03 name under another MG02."). It stays blocked under
  the same parent. This holds for `add`, `on` and `rename`. For `on` and `rename` the checker
  reads the parent from the tree, and blocks when a same-name value exists and a parent is unknown.
- **Splitting a value linked to two parents:** fill `split` on the new value's row, for
  example `C1 stays with N Soft storage`. The checker proves both links, then prints a
  `SPLIT` line. Fill it only for a decision recorded on the work issue, never to clear a block.
- **Send a whole list in one CSV.** An MG03 whose new MG02 is in the same list is blocked
  as "waits for its parent"; an item whose MG01 changes is checked in its new category.

- **BLOCK** rows never go on the workbook. Typical causes: the parent the row names
  already has its own value with that name, the code is taken
  in that division+category, switching on or renaming a code into a duplicate under the same parent,
  or an item row pointing at a code that isn't active in the item's division and category.
- **DONE** rows are already true in ColdLion: drop them.
- **WARN "similar"** rows need a human-meaning judgement: say which existing
  code you compared and why it is different, in the row's note.
- **CHECK** on every switch-off: count items using the code in **that type's
  column and that division** (ColdLion items, and `dflow_prod."itemHeader"`
  `udf_merchgroupNN_id` for all statuses). Anything above 0 is not switched off.

The checker reads ColdLion only; it writes nothing. `u2giants/teams-mcp` runs an exact
copy (`teams_mcp/mg_precheck.py`): after a change here, copy it there. Also check each row against
the division rule (CW001 = wall, tabletop, clocks; SP001 = licensed storage,
workspace, stationery, floor, garden; EH001 = generic, all categories).

## 4. Hand-off rules

- Quote the exact five-part key on every code row: company `EDGEHOME`, division,
  type, category, code. EDGEHOME only; never touch UCI.
- **Every add-code row names the division and the full MG01 > MG02 the code is
  requested for** (for an MG02, its MG01), in a "Requested for: MG01 > MG02"
  column. ColdLion does not hold the parent. Record the request, with that
  parent, on the work issue. Once ColdLion sends the code, link it under that
  parent ([ruling 2026-12-30](https://github.com/popcre/designflow-data-syncing/blob/develop/docs/coldlion-mg-lessons.md#who-decides-what)).
  The checker blocks an MG02 or MG03 add without its full `parent`.
- Item rows start from the item's **current** live codes. Codes on items created
  before 2025-05-14 carry pre-rebuild meanings: show them, never copy them.
- Switch off (Active = N) rather than delete, unless Albert asks for a delete.
  Never re-create a code that exists.
- After Jamielynn works a tab, re-run the checker; rows now DONE come off.
- Record what you sent and why on the work issue, and add any new lesson to the
  lessons doc in the same change (see its "How to add a lesson").

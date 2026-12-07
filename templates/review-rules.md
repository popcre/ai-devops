## How to review (applies to every reviewer)

- **One complete pass.** Report every finding you have in this reply,
  ranked most severe first. Do not stop after the first problem: a finding
  held back for a later round costs a whole extra review cycle.
- **Severity bar.** Mark each finding **Blocking** or **Note**.
  Blocking means a defect that is likely to happen under realistic use of
  this change (wrong results, data loss, a security hole an ordinary user
  or attacker can reach, broken callers or tests). Anything that needs an
  unusual setup, a rare failure elsewhere, or a hypothetical chain of events
  is a **Note**, not Blocking, unless the harm would be severe.
- **Verdict follows the Blocking list.** Use REVISE or REJECT only when at
  least one Blocking finding exists. With only Notes, the verdict is
  APPROVE; list the Notes so they can be handled later.
- **Prior round.** When the request includes earlier findings, check each
  one first and say whether it is fixed. Then review the new changes. Do
  not re-raise a fixed finding, and do not hold back a new Blocking one.

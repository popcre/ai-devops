# Second-opinion brief

Use these headings for the first turn of every second opinion, debate, review
or delegated change (`ai-codex`, `ai-glm`, `ai-antigravity`, `ai-muse`,
`ai-second-opinion`, `ai-deepseek-agent send`). The tool refuses a brief that
is missing a section or leaves one empty (`tools/brief_check.py`). Replace the
bracketed guidance; brackets left in place do not count as content.

The other model knows nothing about your session. Test the brief against one
question: could a stranger who walked in this morning make the right call from
this text alone? Never write "as discussed" or "the usual setup". Never include
a secret, token, connection string or `.env` value.

## Background

[What the work is, why it is happening, what led to this question, and every
prior decision, owner ruling, constraint or incident that bears on the answer.]

## Evidence

[The source problem's own proof behind your decision, quoted, not summarized:
the exact failing output, error text, log lines, data rows, test results,
reproduction steps, user reports and concrete examples you looked at. Say
where each came from (file and line, command, ticket, timestamp). If your
position rests on something, it appears here. Include the evidence against
your position too.]

## Material

[The plan, design, diff, diagnosis or config being judged. Exact paths,
functions, commits. Point at repository paths the model can read; attach or
paste in full anything it cannot read.]

## Question

[The one thing to judge or decide, stated sharply. For a delegated change,
title this section "Task" and say what "done" means and how to test it.]

## My position

[Debates only: your claim, reasoning, confidence and what would change your
mind, labelled as one input to weigh, not the expected answer. Write "None"
for a review or delegated change.]

## Constraints

[Scope limits, what must not change, and the compatibility or safety rules
that govern the answer. State that this is read-only unless it is a delegated
change.]

## Required output

[The verdict or artifact, the evidence to return for each claim, confidence,
and anything to flag as uncertain or unassessable from what was supplied.]

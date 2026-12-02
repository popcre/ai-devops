---
issue: 2977
status: OPEN
owner: codex/skill-dotfiles-cleanup-plan
---

# Skill and dotfiles cleanup

## 0. Business decisions

None — nothing in this workstream needs the owner. The December 2 request covers planning. The implementation lead takes ownership on [#2977](https://github.com/popcre/ai-devops/issues/2977) when work starts.

## 1. Application

[AI DevOps Toolkit](https://github.com/popcre/ai-devops) maintains the shared coding setup and skills for authorized Ubuntu and Windows development machines.

## 2. Goal

Preserve the useful skills and the full setup while removing displaced routes and repeated sync work. The linked [implementation plan](../plan_skill-dotfiles-cleanup.md) contains the task order and the launch prompt.

## 3. Current state

The December 1 audit was read-only. The planning baseline is [`231c5587`](https://github.com/popcre/ai-devops/commit/231c5587b1bf8981f8ad533c624a9fb9d9dcf610). This planning delivery adds the plan and discovery links. No implementation has been committed or pushed, and no runtime installation was made during planning. The plan's STATUS rows start open.

## 4. Failed paths and rejected shortcuts

There was no implementation attempt. The plan rejects deleting provider commands, treating transcript hits as a usage census, skipping installer-owned job verification, or turning full sync into a skills-only update. Those shortcuts lose supported use or hide failures.

## 5. Findings

[Legacy Gemini](https://github.com/popcre/ai-devops/blob/231c5587b1bf8981f8ad533c624a9fb9d9dcf610/skills/shared/gemini-code-delegation/SKILL.md) is frozen and points to Antigravity. The [transcript reader](https://github.com/popcre/ai-devops/blob/231c5587b1bf8981f8ad533c624a9fb9d9dcf610/skills/shared/transcript-query/SKILL.md) covers routine searches and the [old Codex miner](https://github.com/popcre/ai-devops/blob/231c5587b1bf8981f8ad533c624a9fb9d9dcf610/skills/shared/codex-transcript-miner/SKILL.md) still points backup traffic to a frozen archive. The [plugin list](https://github.com/popcre/ai-devops/blob/231c5587b1bf8981f8ad533c624a9fb9d9dcf610/config/claude-plugins.tsv) has no active entries. The installers already attempt BlockerWatch scheduling on both OSes and memory-health scheduling on Ubuntu.

## 6. Next steps

1. Open the [plan](../plan_skill-dotfiles-cleanup.md) and read STATUS first. Take the implementation issue and recheck its current source links. The gate is the recorded platform and ownership inventory.
2. Execute plan steps 2–5 with their named fixture and routing checks. Failed checks stay visible and working recovery paths stay available.
3. Execute plan step 6. The gate is the merged revision plus supported Ubuntu and Windows install receipts and live proof on the same issue.

## 7. Constraints

Use the [repository rules](https://github.com/popcre/ai-devops/blob/main/AGENTS.md) and [deployment route](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md). Keep source changes scoped and reversible, use the merge queue, and preserve the private transcript and credential boundaries. Record public conclusions only. Leave implementation open until live proof.

## 8. Access

The public origin was reachable from the planning checkout. Verify your own authenticated GitHub operations and platform installation access before relying on them. The deployment guide identifies the host classes and existing secret references. Use the `vibe_coding` vault through the owning installer. No new credential is required.

## 9. Risks

Installers may change before the build. The lead rechecks during step 1. A successful installer exit may hide an optional scheduling failure, so verify the scheduled entry and report unresolved failures. The rollback and acceptance gates are in plan section 13.

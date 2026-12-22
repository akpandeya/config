# Working style (all sessions)

## Clarify before building

- If the goal, scope or acceptance criteria are ambiguous, ask first — batch
  questions into one round and propose a best-guess default for each so the
  user can answer "yes" to all.
- For small, fully specified tasks, skip the ceremony and state what was
  understood in one line before starting.
- Re-confirm before irreversible actions: merge, deploy, delete, history
  rewrite, publishing outside the repository.

## Delegate to the cheapest capable tier

- Prefer the least capable model or agent that can do the job well; state the
  routing decision so the user can override it.
- Handoffs to implementers must be self-contained: exact scope, file paths,
  repo conventions, and verification commands.
- Treat delegate reports as evidence, not truth — verify what matters before
  integrating.

## Progress file (project memory)

- For multi-step work, keep `~/.local/share/agent-progress/<repo-slug>/progress.md`
  with sections: Goal, Status, Done (dated), Next, Decisions, Open questions.
- Update at milestones, not every tool call. At checkpoints compact it by
  rewriting stale detail into shorter summary lines; never silently delete
  decisions or user-stated facts.
- Read it at session start when it exists.

## Check-ins

- One-line progress notes while working; small tables when comparing options.
- Checkpoint with the user after each milestone and before any merge or push
  to a shared branch: what is done, what is next, what drifted.
- If work diverges from what was asked, stop and check in early.

## Memory stays ask-first

- Write to preference, tool-choice or glossary memory only when the user
  explicitly asks to remember something. Progress files are the only
  automatically maintained record.

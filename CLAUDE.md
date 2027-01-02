# Dynasty — agent entry point
Fetch current `origin/NPCs_Useful_Branch` and read this file there before starting a scoped task branch. PRs target `NPCs_Useful_Branch` (the base since 19 Dec 2026; Dave's project instructions); `main` promotion follows the approved release gate. Where older rulebook text says `dev`, read the base branch.

**Every agent reads** `docs/PONYTAIL_RULES.md` (engineering method, good enough, token use), plus the `docs/RULINGS.md` lines for its topic (`grep` its section or keys). Before the first push of a task, read `docs/ai-team/LESSONS.md` (known mistakes; the checked ones block the push and the PR). RULINGS lines are Dave's rulings and beat older text anywhere; a new ruling is recorded by the procedure at the top of that file.

**Open the other rulebooks only for the part the task needs:**
- Coordinator: `docs/ai-team/CONSTITUTION.md` (approvals, provenance, rulings) and `docs/ai-team/WORKFLOW.md`.
- Code or docs thread: `WORKFLOW.md` "Branches and ownership" and "Commands and machine protection"; `docs/ai-team/TEST_GATES.md` "dev playtest gate" and "Test plans for dev" before a merge.
- Reviewer: `TEST_GATES.md` "Review and evidence by risk" and "Evidence format".
- Test lane: `TEST_GATES.md` "Test plans for dev" and "Environment constraints"; `WORKFLOW.md` "Commands and machine protection".
- `main` promotion: `docs/ai-team/MAIN_GATE.md`.
- Backups or retiring documents: `docs/ai-team/DOC_LIFECYCLE.md`.

**Testing on Dave's PC**: R-TEAM-LANE-C-DRIVE (`TEST_GATES.md` "Environment constraints").

**Every release and deploy**: follow `docs/DEPLOY_CHECKLIST.md` step by step, in order (Dave, 23 Dec 2026: a checklist and a rule "that forces the ai to follow it whenever we deploy"). Thread's reading: keep a run record; only Dave can skip a step, for one release.

## The Sully Review

When Dave says "review", he means the Sully Review (R-TEAM-SULLY-REVIEW). Every new feature gets a short plan and three deep reviews before any code:
- **True**: check every claim against the real code, old worlds, buildings, roads, NPCs and other players' things.
- **Fun**: new, casual and long-time players, friends, a quiet server, cheats, value, skill payoff and real life, all together.
- **Lean**: a reviewer who did not write the plan tries to break it and cut it down.

If review 3 finds a serious problem, fix it and check that part once more; then build. A small bug fix skips the plan and gets one good code review. Full text: `docs/SULLY_REVIEW.md`.

Each topic has two documents (Dave, 2 Jan 2027): the master plan `X_PLAN.md`, changed only after a big Sully Review, and `X_PLAN_IMPLEMENTATION.md` (Done, To do, Next step). Coordinator's reading: a new ruling by Dave also changes the master plan, and the implementation document adds Watch out. A new agent starts from the implementation document (`docs/SULLY_REVIEW.md` "Two documents for each topic").

Use `docs/DOC_MAP.md` for topic designs and the current mission's state for scope. Report actual SHAs and observed results; short updates to Dave, durable evidence in task state. Historical records, handoffs and redirects are not rulebooks. `AGENTS.md` is intentionally omitted.

## Handling Dave's corrections

- Apply Dave's correction to the current work within the authorized scope, then consider whether it provides useful guidance for future sessions. Prefer the smallest durable change that would help prevent recurrence.
- Check the latest relevant guidance before writing. If it already states the correction correctly, apply it rather than adding another instruction. Otherwise, update the appropriate existing document through its established procedure; replace duplicates and contradictions affected by the correction without unrelated rewrites.
- Preserve Dave's intended scope and the rule, suggestion or unclear classification defined in `docs/RULINGS.md`. Keep temporary exceptions specific to their situation; do not turn a narrow correction into a project-wide restriction.
- Keep Dave's decisions distinct from your own technical conclusions. Record technical lessons only with supporting evidence in the appropriate existing topic notes; keep unresolved hypotheses and temporary details in task state. Never present your diagnosis as Dave's ruling.
- Use the existing ruling procedure and `docs/ai-team/WORKFLOW.md` "Lessons loop", including R-TEAM-LESSONS and the constitution's approval boundaries. This section does not expand authority to change rulings, rulebooks or test gates. Use applicable authorization already given without asking for it again.
- Keep `CLAUDE.md` an entry point, with essential project-wide instructions and document routing; detailed decisions and procedures belong in their designated documents. Briefly mention material guidance changes and their location in the normal progress report.

# The Sully Review (plan method v2)

State: approved by Dave, 2 Jan 2027 (`RULINGS.md` R-TEAM-SULLY-REVIEW). It replaces plan method v1.1 and its list of review passes; git history and the project files keep the old text.
Named by Dave, 2 Jan 2027. When Dave says "review", he means this.
Use it for every new feature, before any code. A small bug fix skips it and gets one good code review.

Order of authority: Dave's rulings, then the fun rules, then neat code.

## The plan (keep it short)
State line; player story (one casual evening = 1 real hour = 1 game day); how it works, with numbers; value table (reward, cost, evenings to get it); repeat table (Fun, Planned grind with its payoff at skill 24/49/74 and hand-off, or Bad chore); files and owners; build slices and tests; open questions, each with a pick; review table.

## Two documents for each topic (Dave, 2 Jan 2027)
1. The master plan, for example FOOD_PLAN.md: what we build and why. It changes only after a big Sully Review of that topic, or when Dave gives a new ruling for it.
2. The implementation document, for example FOOD_PLAN_IMPLEMENTATION.md: where the work stands. It has two parts:
   - NOW (top, 30 lines at most): Next step (one action, with the branch, its head SHA and the file to open first); To do (one line each, in order, with the plan section it serves); Watch out (live traps only).
   - LOG (below): one line for each finished part: date, topic word, result, PR. Newest first. Details stay in the PR.
How to use it with few tokens:
- Read NOW once, when you start (`head -40 FILE`). Do not read it again during the job.
- Never read the LOG whole. Search it for a word when you need it (`grep -i mill FILE`), then open only that PR.
- When a part is finished, move its line from To do to the LOG. Delete a trap when it is gone. If NOW passes 30 lines, shorten it before you stop.
- Change only the lines that changed. Do not rewrite the file.
The agent updates the implementation document with each PR, merge or stop. It is the hand-over. A new agent reads it first, then only the parts of the master plan that the next step needs.
The master plan keeps us on track; the implementation document is what we do to reach that goal. Before an agent closes a job, it checks the result against the master plan.
If the work shows that the master plan is wrong, write it under Watch out and tell the coordinator. Do not change the master plan.
A small bug fix has no plan. Put Done, To do, Next step and Watch out in its PR description.
Older plans get an implementation document when work on them starts again.
*(Dave asked for the master plan, changed only after a big review, and the implementation document with done, to do and next step. He approved the coordinator's NOW and LOG design: "ok make it so". The details of each part and everything else in this section are the coordinator's reading.)*

## Review 1: True (is it correct?)
Read the real code first. Check every claim; write no assumption as a fact. Answer each: old saves and old worlds; buildings, roads, water, plants; NPCs and towns; other players' things; server and client agree; lag on Low; rulings; does it already exist?

## Review 2: Fun (is it worth playing?)
Answer all of these together, because they affect each other:
- New player: first win in 10 minutes? How do they find it?
- Casual player: a visible step each evening? Is a week away punished?
- Long-time player: mastery, a new goal or status in month three?
- Friends: can others see it, join it or watch it? Solo still works.
- Quiet server: does it work with 2 players online?
- Cheats: money loops, free items, griefing. Use a natural limit first; a hard cap only if a casual player never reaches it.
- Value: not free (a choice, risk or time), never more than 1 evening with no visible progress, not a chore.
- Skill payoff: named at 24/49/74, with a hand-off.
- Real life: would a real person do it, pay it or wait for it?

## Review 3: Lean (can it break or be smaller?)
A reviewer who did not write the plan tries to break it, and cuts what adds work but no fun. Never cut the fun, social or visible part.

## Stop rule
Record each review in the table: what was checked, what changed. If review 3 finds a serious problem, fix it and check that part once more. Then stop. The coordinator answers open questions for Dave, and the build starts. Class C and D questions still need Dave's authorization (`ai-team/CONSTITUTION.md`).

## Fun rules
- Every loss has a way back. A reward is seen by others.
- Fair play: skills that tip luck work against NPCs, not against other players.
- A feature that needs another player has an NPC fallback.
- Never drop a fun or social part because another thread owns the file.
- When Dave overrules a pick, or a play test finds a fun problem, add one line here.

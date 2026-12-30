# Known mistakes (lessons list)
**Status: IN FORCE. Dave, 18 Dec 2026 (`docs/RULINGS.md` R-TEAM-LESSONS).**

Every worker reads this list before the first push of a task (Dave 18 Dec 2026, `docs/RULINGS.md` R-TEAM-LESSONS). Each line is a mistake that reached review more than once. A mistake with a check is blocked: `tools/check_lessons.py` runs before each push (Claude Code hook `tools/hooks/lessons_block.sh`) and in `tools/merge_check.py` (GitHub PR checks and the dev gate). A mistake without a check is a habit to follow.

The weekly lessons loop adds new lines (`WORKFLOW.md`, "Lessons loop"). Keep each line short. Give the PRs where the mistake was seen.

## Blocked by a check
- **L1. GDScript name clash or name defined twice.** Godot does not load the file. Seen: #2302, #2389. Check: `tools/parse_scan.py`.
- **L2. `next_number` not raised, or a number used twice, in `blueprints.json`, `recipes.json` or `gathered.json`.** Seen: #2426, #2542, #2543, #2579. Check: numbers unique; `next_number` above the highest (for `gathered.json`, above `items.json` too). `items.json` is checked by `merge_check.py` section 3.
- **L3. A local name that shadows a built-in function or an Object method** (`tr`, `ease`, `tan`, `round`, `load`, `snapped`). Godot adds a warning and the count goes over the baseline. Seen: #2732, #2750, #2816, #2836, #2859, #2880 (week to 23 Dec). Check: `var`, `const` and `for` names, per file and name against `tools/lessons_shadow_baseline.json`. Parameters, shadowed members and functions (#2662, #2717, #2756, #2863) are not checked: read the warning list.
- **L4. A new server-only script not in the export filter.** The client pack carries it and the base goes red. Seen: #2848, #2877 (merged red), #2860, #2888. Check: `tools/export_check.py` (fix with `--write`).
- **L5. A release run off the deploy checklist.** Build 15208 (23 Dec): the box used `-Ground Prebuild` (no console Godot on Dave's PC), the release clone was never imported, and Lane A sat idle 3 hours unasked. Check (keeps the rule wired in; it cannot see a box or a lane): `docs/DEPLOY_CHECKLIST.md` exists, `CLAUDE.md` and `MAIN_GATE.md` name it, and `tools/deploy_release.ps1` keeps `-Ground` default `Use`. The misses themselves are a habit: follow the checklist step by step (Dave 23 Dec 2026).

## Habits (no cheap check)
- **H1. Run the change plan before the PR.** Run `python3 tools/tests_for_diff.py origin/NPCs_Useful_Branch <head>`. It lists the tests that read the changed data. Stale tests after a rule change were seen in #2421, #2422, #2474, #2485, #2603. A new data row with test counts not raised (test_blueprints next numbers, test_hammer_list, test_wood_phase4, test_town prios): #2661, #2683, #2700, #2774, #2880, #2841, #2859.
- **H2. Build a new test's set-up the way the same test file already does.** Wrong fixtures were seen in #2458, #2545, #2616, #2630, #2718, #2806, #2883, #2913.
- **H3. Do not push a PR head while a lane runs it.** Settle the change and the test choice first (R-TEAM-TESTS-FINISH). Seen: #2124, #2132.
- **H4. Keep a new look under its triangle cap.** Lane B `test_look_table` catches it. Seen: #2436, #2469.
- **H5. Each new guard or branch gets a test check that fails without it.** Turn the guard off once, run the test, and name the result in the PR body, or say why it cannot be tested (`PONYTAIL_RULES.md` section 4). Review found "no test" or a check that could not fail in 16 PRs in the week to 23 Dec (#2865, #2877, #2881, #2900, #2905, #2913, #2928). Week to 30 Dec: #3136, #3143, #3162 (again).
- **H6. Do not assume a player is near.** Far blocks read INF, wild animals live only near players, and a server can be empty. Seen: #2811, #2815, #2860, #2897, #2903.
- **H7. After a FAIL review, a fix push needs an interdiff review before the merge.** Only after a PASS may a push that fixes that review's own findings skip it (`TEST_GATES.md` "Carry-over after a merge of dev"). Seen: #3164, twice (gate records at 04:49Z and 05:07Z on 30 Dec claimed carry-over for fix pushes after a FAIL; the interdiff review came last).
- **H8. When a rule changes, find every line that still tells the player the old rule.** Search the player text (`data/ui`, dialogue, `*_SAY` constants, notes) and the docs for the old wording, not only the code. Seen: #3100 (the Soaked tooltip still said a fire is needed), #3162 (the pile note and the Store Master said opposite things about stones).
- **H9. An NPC action passes the same checks as a player's (R-NPC-SAME-RULES).** Read the player's path for tools, carry weight, reach and recipe needs, and call it, or check the same numbers. Seen: #3143 (one worker took a 168 kg hand load; a loose ore piece taken from 30 m), #3146 (the crew could make a fishing spear with no knife).

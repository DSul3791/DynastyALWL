# Known mistakes (lessons list)
**Status: IN FORCE. Dave, 18 Dec 2026 (`docs/RULINGS.md` R-TEAM-LESSONS).**

Every worker reads this list before the first push of a task (Dave 18 Dec 2026, `docs/RULINGS.md` R-TEAM-LESSONS). Each line is a mistake that reached review more than once. A mistake with a check is blocked: `tools/check_lessons.py` runs before each push (Claude Code hook `tools/hooks/lessons_block.sh`) and in `tools/merge_check.py` (GitHub PR checks and the dev gate). A mistake without a check is a habit to follow.

The weekly lessons loop adds new lines (`WORKFLOW.md`, "Lessons loop"). Keep each line short. Give the PRs where the mistake was seen.

## Blocked by a check
- **L1. GDScript name clash or name defined twice.** Godot does not load the file. Seen: #2302, #2389. Check: `tools/parse_scan.py`.
- **L2. `next_number` not raised, or a number used twice, in `blueprints.json`, `recipes.json` or `gathered.json`.** Seen: #2426, #2542, #2543, #2579. Check: numbers unique; `next_number` above the highest (for `gathered.json`, above `items.json` too). `items.json` is checked by `merge_check.py` section 3.

## Habits (no cheap check)
- **H1. Run the change plan before the PR.** Run `python3 tools/tests_for_diff.py origin/dev <head>`. It lists the tests that read the changed data. Stale tests after a rule change were seen in #2421, #2422, #2474, #2485, #2603.
- **H2. Build a new test's set-up the way the same test file already does.** Wrong fixtures were seen in #2458, #2545, #2616.
- **H3. Do not push a PR head while a lane runs it.** Settle the change and the test choice first (R-TEAM-TESTS-FINISH). Seen: #2124, #2132.
- **H4. Keep a new look under its triangle cap.** Lane B `test_look_table` catches it. Seen: #2436, #2469.

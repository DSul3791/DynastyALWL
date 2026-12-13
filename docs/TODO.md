# Dynasty to-do list

This file lists work that is not built yet.
Checked line by line against dev `d24f0539` on 13 Dec 2026 (Dave: "go through our todo list and see what is outdated now or already fixed or implemented").
Reordered world first on 13 Dec 2026 (R-CORE-ROADMAP, Dave 13 Dec: "let's get the world right first").
The PR for this change lists each removed line, with the PR that did it or the reason it is outdated.

Other records:
- [BugsList_Current.md](../BugsList_Current.md) is the bug list. Tester bugs and ideas are in DynastyALWL-QA.
- [docs/RULINGS.md](RULINGS.md) records Dave's rulings.
- [Design_Ideas_Approved.md](../Design_Ideas_Approved.md) records approved designs.

How to use this file:
1. When a line gets a thread, write the thread name after the line.
2. When the work merges, delete the line.

Labels:
- **Dave only**: Dave decides or does the work.
- **Decision**: the coordinator decides and records the decision.

## World first (R-CORE-ROADMAP)

Dave, 13 Dec 2026: get the physical world right first. This is the order of the systems.
Each system has a short status from a gap check on dev `71bf5fc0` (13 Dec 2026). The check read the data and the code. Nobody played it.
"In dev, not yet played" means built, but Dave's play check is still the test.

| System | Status on dev | Gap item |
|---|---|---|
| Weather and its effects on the body | Cold, wet, wind chill (forest cuts wind), storms, storm surge, drying by fire. Cold takes health to 1, then you pass out. Warm clothes in hot air add effort. | Hot ground (desert, cactus) has no other effect: W6. |
| Food and cooking | Hunger and thirst, food effects, spoilage, cold store, 154 food rows at 12 stations. | None found. |
| Trees | Fell with aim, whole-trunk logging axe, log runs and racks, saws, sawmill, planting and regrowth. | None found. |
| Hunting and trapping | Bow, spears, tracking signs, carcasses, stick trap live catch, pit and big-game traps. | None found. |
| Farming | Till grid to 100 x 100, seeds, water, compost x1.2, big yields, perennial bushes, coops, rabbit breeding. Winter frost kills seedlings. | W1, W2. |
| Travel | Walk, run, swim, sleighs, carts, one tame horse or donkey hitched and led, bridges, roads. | No riding: W5. |
| Fishing | Rod, trap and net tiers, river nets hauled by hand. | Boats and lobster pots wait on Dave (Seafaring page). |
| Clothing | Fibre, hide, leather, fur, wool and linen sets; warmth by layers. | Wool comes only from a killed sheep: W4. |
| Fibres and textiles | Plant fibre and flax are gathered or grown; thread by hand; loom makes fibre, linen and wool cloth; tanning rack makes leather. | Spinning wheel is a dead item: W3. |

Gap items, highest playability gain first:

W1. **Compost bin works.** The Compost bin has a look and a description ("rots plant waste down into compost"). Its blueprint is locked, and no code uses it. Compost rows exist. Proposal: unlock it, and make it the place where waste rots into compost. **Decision**.
W2. **Cold frame works.** The Cold frame has a look and a description ("keeps frost off seedlings"). Its blueprint is locked, and no code uses it. Winter frost kills seedlings (`server_items.gd` crop tick). Proposal: unlock it. A seedling under a cold frame lives through the frost. **Decision**.
W3. **Spinning wheel.** The item says "spins wool and flax into thread". It is marked future and has no blueprint or row. Thread is made by hand from plant fibre only. The loom takes raw flax and wool. Proposal A: give it a blueprint and rows that spin wool and flax into thread. Proposal B: retire it (R-ITEM-PURPOSE). **Decision**.
W4. **Wool from tame sheep.** Wool comes only from a killed Sheep, Bighorn sheep (8 to 12 each) or Giant sheep (40 to 60). The Sheep can be tamed, but no tame animal gives wool. Proposal: shear a tame Sheep once a season for wool. No new item. **Decision**.
W5. **Riding.** A tame horse or donkey can be led and hitched. It cannot be ridden. Riding is only in the working-life vision ([WORKING_LIFE_VISION.md](design/WORKING_LIFE_VISION.md)), which is not approved for building. **Dave only**.
W6. **Hot ground.** Heat only makes warm clothes tiring (overheat adds effort). Hot ground (desert, cactus) has no other effect on the body. No approved design asks for more. **Dave only**.
W7. **Gap check tool reads false gaps.** `tools/progression_check.py` lists 35 items as unreached that a player can get. Examples: live trap catches, coop and hutch young, coop eggs, and `also` outputs such as Blueberry pulp. Teach the tool these sources. Then the next gap check shows only real gaps. No decision needed.

## Other work, in priority order


1. **Lakes stand over their lip.** `world_audit.gd --lakes` (23 Nov 2026) found 15 of 143 lakes 0.30 to 0.64 m above the dry ground at their rim. The water sheet folds down past the rim. Worst: 67496,81608 (0.64 m); the big lake at 57800,73392 (0.60 m); 68128,79216 (0.44 m). Others: 68072,79312; 68648,80552; 55736,73088; 49032,51640; 64248,78584; 63304,82784; 65272,84168; 63232,81768; 67480,82072; 68048,79232; 67800,82504; 65408,81632. Fix (a): lower each lake to its lip. This changes water in the live world's tiles: **Dave only**. Fix (b): draw the outlet as a waterfall. This is look work: parked.
2. **Delete the kit records (later refactor, low value).** The coordinator decided on 13 Dec 2026 not to do this now. Every retired kit is still the key that links a structure to its blueprint, refund and snap rules. A player sees no change. Dave, 20 Nov 2026: "Delete all kit records, after main". Dev still has 191 `*_kit` records. Each structure must point at its own placed item. The blueprint link and the take-down refund must use the structure. Item numbers stay retired. Some kits are live items (furniture kits such as `chair_kit`, traps, torches): decide each one first (**Decision**).
3. **Audio credits.** `assets/audio/CREDITS.csv` has 7 rows marked TODO: Dave's footsteps, frog, tree-frog, fish-splash and crow recordings. **Dave only**: give the source of each recording, or the team replaces it.
4. **Plants with no use (R-ITEM-PURPOSE).** About 30 gathered plants still say "Nothing uses it yet." (for example dye, fodder, burrs, spines, oil). Proposals are on the category design pages and in `/mnt/project-files/triage/PLANT_PURPOSE_REVIEW.md`. Ale and mead are not built. **Dave only**: approve a purpose for each group.
5. **Unpractised masteries.** DONE in the parry and sweep PR (13 Dec 2026, not yet played): B held with a sword and no shield parries a blow from the front (`server_items.gd` `_parry_share`); right click with a sword sweeps the front arc (`_sweep`, ACT_SWEEP 94). With a rapier they train Parry, Sweep and Rapier master moves. Parry, Sweep and Rapier master moves are open from 1 (R-SKILLS-OPEN).
6. **Nails by tier.** Closed 13 Dec 2026: the data already matches R-CRAFT-NAILS. One chest for each nail tier: Small chest (copper), Rustic - Chest (bronze), Large wooden chest (iron), Ornate - Chest (steel). Walls, floors and roofs use copper or bronze nails by R-BUILD-WALL-COSTS and R-BUILD-TIER-MATERIALS (Dave's later rulings). The unverified "iron for construction" note in R-CRAFT-NAILS does not change them.
7. **Facial hair.** No models exist. **Dave only**: approve the models.
8. **Roof panel out of reach.** Closed 13 Dec 2026. Reach is measured from the eyes (5 Dec), and the Roof 65 is now 25 degrees, so its middle is 2.9 m up. Take-down, repair and E now reach a roof panel at its nearest part. So the upper row of a wide Roof 45 (middle 5.4 m up) is reached from the floor under its low edge.
9. **Tied bandit after a disconnect.** A tied bandit waits for a captor whose connection dropped. After a server restart, he waits for that character with no time limit. **Dave only**: should he go free after some real time away?
10. **Animals never enter caves.** They walk on the hill above a cave. A den animal waits at the cave mouth. **Dave only**: should animals walk inside caves?
11. **Server does not check gait speed.** Part done 13 Dec 2026: the server reads the raised-shield flag (`hand_flags & 4`) only at a walking pace (`speed_watch.gd` `walking()`, 5.6 m/s over the last 0.6 s). `speed_watch.gd` still only logs a player faster than 13.5 m/s. To pull back or refuse a fast mover is **Dave only**, when player-versus-player play starts.
12. **Fruit by month: held.** Real fruit months would shorten each fruit's picking time. Dave, 23 Nov: "we are not gate keeping by limiting resources". **Dave only**.
13. **Large approved systems** (aging, children, succession, death and rescue). **Parked by Dave 13 Dec 2026**: "The whole family stuff can be left to the very end right now we're working on the world". Piece 1 (age record) is draft PR #2535. Coordinator instruction: do not merge it until Dave restarts this work. Death and rescue are parked with the plan (coordinator's reading: one plan). The plan with 11 thread-sized pieces and 5 decisions for Dave is [docs/design/LIFE_STAGES_PLAN.md](design/LIFE_STAGES_PLAN.md).
14. **Housekeeping.** Do not delete anything without permission.
    - The repository has about 1,550 branches. A thread with delete permission can remove the merged branches.
    - Old Lane A clones `testlane_a4` and `testlane_a6` are on Dave's PC (`E:\Software\godotDev`). **Dave only**: delete them, or let Lane A delete them.

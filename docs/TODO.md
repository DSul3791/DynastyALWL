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
| Weather and its effects on the body | Cold, wet, wind chill (forest cuts wind), storms, storm surge, drying by fire. Cold takes health to 1, then you pass out. Warm clothes in hot air add effort. | Hot ground (desert, cactus) has no other effect: Other work 15. |
| Food and cooking | Hunger and thirst, food effects, spoilage, cold store, 154 food rows at 12 stations. | None found. |
| Trees | Fell with aim, whole-trunk logging axe, log runs and racks, saws, sawmill, planting and regrowth. | Logging list L1. |
| Hunting and trapping | Bow, spears, tracking signs, carcasses, stick trap live catch, pit and big-game traps. | Hunting list H1-H2. |
| Farming | Till grid to 100 x 100, seeds, water, compost x1.2, big yields, perennial bushes, coops, rabbit breeding. Winter frost kills seedlings. | Compost bin, Cold frame and Trellis (peas) work since 13 Dec 2026. The Scarecrow stays decoration (coordinator, 13 Dec 2026). Farming list G1-G2. |
| Travel | Walk, run, swim, sleighs, carts, one tame horse or donkey hitched and led, bridges, roads, log raft, Outrigged Canoe. | No riding: Exploring E4. |
| Fishing | Rod, trap and net tiers, river nets hauled by hand. | Fishing list F1-F3. |
| Clothing | Fibre, hide, leather, fur, wool and linen sets; warmth by layers. | None left (a tame Sheep is shorn since 13 Dec 2026). |
| Fibres and textiles | Plant fibre and flax are gathered or grown; thread by hand; loom makes fibre, linen and wool cloth; tanning rack makes leather. | None left (Spinning wheel spins wool and flax since 13 Dec 2026). |

Riding (old W5) is now Exploring item E4. Hot ground (old W6) is Other work item 15.

## Six activities: the basics lists

Dave, 13 Dec 2026: "people want to build, fish, farm, logging, hunting and exploring so we need to make a list of things for each of those items and thouroughly make sure we provide all the basics so people can do the basic fun version of each. then we can work on each list say 1 at a time doing the first thing on each list then the second and so on".

How to work these lists:
1. Do round 1: item 1 of each list. Then do round 2: item 2 of each list. Continue in this sequence.
2. Skip a list that has no item for the round.
3. The coordinator assigns each item. Write the thread name after the item.
4. **Idea** items are tester ideas. Dave sees them first (R-TEAM-IDEAS-WAIT). Do not build them before he says yes.

Source of the lists: a gap check on dev `87f8e649` (13 Dec 2026). The check read the category design pages, RULINGS.md, the goal data (`data/items/starter_goals.json`, `camp_goals.json`), the item data, the code and the open QA issues. Nobody played it.
Not listed: work in dev already, and QA bugs with a fix in dev or in an open PR (#2565, #2566 and #2567 fix QA #133-#135, #139 and #141-#143).
Goals are listed as gaps because of Dave's goals theory (5 Dec 2026): "the entire goal system is just there to show players what they can do, why they should and how to do it."

Assumptions (the "basic fun version" of each activity, coordinator's reading, open to Dave's change):
- **Building**: build a lean-to, then a small house with foundation, walls, roof and door; put a bed and a chest in it; level the ground; take pieces down and repair them.
- **Fishing**: make a trap, spear and rod; find fish; catch them; cook and eat them; better gear catches more and bigger fish.
- **Farming**: till a bed, sow seeds, water, harvest, keep seeds and sow again through the seasons.
- **Logging**: fell a tree, carry or haul the logs, store them, saw them into planks and boards, plant new trees.
- **Hunting**: find signs and trails, trap or kill an animal, butcher it, use the meat and hide.
- **Exploring**: travel, find places worth finding (caves, mines, ruins, camps, fallen stars), mark them on the map, cross water, come home.

The check found the systems for all six activities in dev. The gaps are mostly in teaching (goals) and in a few tester reports.

### Building
B1. **QA #80: the hoe does not level lumps near shovel work.** Near a dug tunnel mouth the hoe refuses some lumps of ground with nothing on them. Ground faults come first (R-CORE-GROUND-WATER-FIRST). Bug.
B2. **No goal teaches a house.** The building goals stop at the lean-to, the bed, the workbench and the small chest. Add goals for a foundation, walls, a roof and a door.
B3. **Idea, QA #140: shelter and bed before traps.** The tester asks that the goals guide a new player to a bed and shelter before trapping. Today the trap goals come first in the list.
B4. **Tier materials above Rustic.** R-BUILD-TIER-MATERIALS (rule): each tier uses the same kind of materials across the tier. Rustic is done (#2419). Dave's list for the tiers above (stone shingles, clay) is still open (CONSTRUCTION.md, 8 Dec). Check Refined and the tiers above against the rule. **Decision**.

### Fishing
F1. **Fishing from a boat.** The log raft and the Outrigged Canoe are now in dev. Dave's idea (5 Dec 2026): "fishing boats to go check fishing traps". No design or test says that a rod, a net or a fish trap works from a moving deck. Check it first, then fix what fails.
F2. **No goal for the river net.** The River net (R-FISH-RIVER-NET, 11 Dec 2026) has no goal. Add one after the fish trap goals.
F3. **Lobster or crab pots at sea.** No such catch exists. It needs new items. **Dave only** (FISHING.md open question 2).

### Farming
G1. **No goal teaches farming.** No goal or hint tells a player to till a bed, sow seeds, water them or harvest a crop. Only the hoe is made (goal `hoe`). Add a short farming goal chain. Thread "Make basics lists for six activities" (one goals PR for G1, L1 and E1).
G2. **Idea, QA #136: which plants give food.** The tester cannot tell trees and bushes that give food from those that do not. The tester suggests fruit only on plants you can pick.

### Logging
L1. **Goals stop at the first log.** The logging goals are "Fell a tree" and "Saw hardwood boards". No goal teaches the shoulder carry, a log pile, a log sleigh, the sawmill or planting a tree seed. Add goals for the main steps. Thread "Make basics lists for six activities": goals for the Log sleigh, tree planting and planks. Still open: shoulder carry, log pile and sawmill goals.

### Hunting
H1. **QA #138: an aim mark outside Inspect.** Only the bow and Inspect mode show an aim mark. The tester cannot tell what they point at when they throw, hit or gather. Dave approved it (13 Dec 2026). Thread "Add reticle on / and move Inspect to ?".
H2. **Idea, QA #137: teach Inspect mode.** The tester asks that the early goals say how to turn on Inspect mode and what it does.

### Exploring
E1. **No goal teaches exploring.** One hint says "Press M for your map". No goal asks a player to survey new ground, put a mark on the map, find a cave or an abandoned mine, or build the log raft. Add a short exploring goal chain. Thread "Make basics lists for six activities": goals for the map, map marks, caves and mines, the Loom and the log raft.
E2. **Animals never enter caves.** They walk on the hill above a cave. A den animal waits at the cave mouth. **Dave only**: should animals walk inside caves? (Moved from Other work item 10.)
E3. **Map sharing.** Map marks cannot be shared with other players or a clan. Map Scrolls are not designed (PLAYER_CARTOGRAPHY_MAP_DESIGN.md). **Dave only**.
E4. **Riding.** A tame horse or donkey can be led and hitched. It cannot be ridden. Riding is only in the working-life vision ([WORKING_LIFE_VISION.md](design/WORKING_LIFE_VISION.md)), which is not approved for building. **Dave only**. (Old W5.)

## Other work, in priority order


1. **Lakes stand over their lip.** `world_audit.gd --lakes` (23 Nov 2026) found 15 of 143 lakes 0.30 to 0.64 m above the dry ground at their rim. The water sheet folds down past the rim. Worst: 67496,81608 (0.64 m); the big lake at 57800,73392 (0.60 m); 68128,79216 (0.44 m). Others: 68072,79312; 68648,80552; 55736,73088; 49032,51640; 64248,78584; 63304,82784; 65272,84168; 63232,81768; 67480,82072; 68048,79232; 67800,82504; 65408,81632. Fix (a): lower each lake to its lip. This changes water in the live world's tiles: **Dave only**. Fix (b): draw the outlet as a waterfall. This is look work: parked.
2. **Delete the kit records (later refactor, low value).** The coordinator decided on 13 Dec 2026 not to do this now. Every retired kit is still the key that links a structure to its blueprint, refund and snap rules. A player sees no change. Dave, 20 Nov 2026: "Delete all kit records, after main". Dev still has 191 `*_kit` records. Each structure must point at its own placed item. The blueprint link and the take-down refund must use the structure. Item numbers stay retired. Some kits are live items (furniture kits such as `chair_kit`, traps, torches): decide each one first (**Decision**).
3. **Audio credits.** `assets/audio/CREDITS.csv` has 7 rows marked TODO: Dave's footsteps, frog, tree-frog, fish-splash and crow recordings. **Dave only**: give the source of each recording, or the team replaces it.
4. **Plants with no use (R-ITEM-PURPOSE).** About 30 gathered plants still say "Nothing uses it yet." (for example dye, fodder, burrs, spines, oil). Proposals are on the category design pages and in `/mnt/project-files/triage/PLANT_PURPOSE_REVIEW.md`. Ale and mead are not built. **Dave only**: approve a purpose for each group.
7. **Facial hair.** No models exist. **Dave only**: approve the models.
9. **Tied bandit after a disconnect.** A tied bandit waits for a captor whose connection dropped. After a server restart, he waits for that character with no time limit. **Dave only**: should he go free after some real time away?
11. **Server does not check gait speed.** Part done 13 Dec 2026: the server reads the raised-shield flag (`hand_flags & 4`) only at a walking pace (`speed_watch.gd` `walking()`, 5.6 m/s over the last 0.6 s). `speed_watch.gd` still only logs a player faster than 13.5 m/s. To pull back or refuse a fast mover is **Dave only**, when player-versus-player play starts.
12. **Fruit by month: held.** Real fruit months would shorten each fruit's picking time. Dave, 23 Nov: "we are not gate keeping by limiting resources". **Dave only**.
13. **Large approved systems** (aging, children, succession, death and rescue). **Parked by Dave 13 Dec 2026**: "The whole family stuff can be left to the very end right now we're working on the world". Piece 1 (age record) is draft PR #2535. Coordinator instruction: do not merge it until Dave restarts this work. Death and rescue are parked with the plan (coordinator's reading: one plan). The plan with 11 thread-sized pieces and 5 decisions for Dave is [docs/design/LIFE_STAGES_PLAN.md](design/LIFE_STAGES_PLAN.md).
14. **Housekeeping.** Do not delete anything without permission.
    - The repository has about 1,550 branches. A thread with delete permission can remove the merged branches.
    - Old Lane A clones `testlane_a4` and `testlane_a6` are on Dave's PC (`E:\Software\godotDev`). **Dave only**: delete them, or let Lane A delete them.
15. **Hot ground.** Heat only makes warm clothes tiring (overheat adds effort). Hot ground (desert, cactus) has no other effect on the body. No approved design asks for more. **Dave only**. (Old W6.)

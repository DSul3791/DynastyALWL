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
| Weather and its effects on the body | Cold, wet, wind chill (forest cuts wind), storms, storm surge, drying by fire. Cold takes health to 1, then you pass out. Warm clothes in hot air add effort. | None left (hot ground done: Other work 15). |
| Food and cooking | Hunger and thirst, food effects, spoilage, cold store, 154 food rows at 12 stations. | None found. |
| Trees | Fell with aim, whole-trunk logging axe, log runs and racks, saws, sawmill, planting and regrowth. | Logging goals in dev. |
| Hunting and trapping | Bow, spears, tracking signs, carcasses, stick trap live catch, pit and big-game traps. | None left (H1 aim mark done, #2569). |
| Farming | Till grid to 100 x 100, seeds, water, compost x1.2, big yields, perennial bushes, coops, rabbit breeding. Winter frost kills seedlings. | Compost bin, Cold frame and Trellis (peas) work since 13 Dec 2026. The Scarecrow stays decoration (coordinator, 13 Dec 2026). Farming list G1. |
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

Round 2 (22 Dec 2026, Dave: "start working on our to-do list"): a second gap check of building, fishing, farming and logging on `NPCs_Useful_Branch` `41d91c01` (thread "Work the to-do list basics"). Round 1 had no open item left. The check found the systems complete; it found basics with no goal to teach them. Items B5, F4, G2 and L2 below. Nobody played it.

### Building
B4. **Tier materials above Refined.** R-BUILD-TIER-MATERIALS. Done 15 Dec 2026 (Dave's list, thread's amounts): Sturdy, Superior, Engineered and Fortified pieces take their own nails, planks, boards and ingots. Not yet played.
B5. **House life goals.** Done 22 Dec 2026: "Sleep through a night" and "Put things in your chest". No goal teaches the hammer repair. The hammer can repair a Crude piece only after about 44 real hours of play. The goal would hold the Goals box that long. Not yet played.

### Fishing
F3 (lobster and crab at sea): Dave 15 Dec 2026, the Quality fish trap catches them (R-FISH-TRAP-SHELLFISH).
F4. **Fish to the table goals.** Done 22 Dec 2026: "Cook a fish on the fire", "Catch three kinds of fish" and "Catch a lobster or a crab". The fire's own store (F) now counts its roasts for the cook goal when the player takes them out. Before, only the direct cook action counted, and the game client sends it only in a self-test. No bait goal: any bait in the pack goes on the hook by itself. Not yet played.

### Farming
Farming goals are in dev (#2572). QA #136 (which plants give food) is in dev (#2576).
G2. **Grain and bush goals.** Done 22 Dec 2026: "Thresh grain" and "Build a Hand mill" teach the grain loop (R-FARM-GRAIN-LOOP); "Move a bush to your camp" teaches the pickaxe dig and replant. Not yet played.

### Logging
Logging goals are in dev (#2572 and #2582: shoulder carry, log pile, Stone - Workbench, Sawmill).
L2. **Haul logs goal.** Done 22 Dec 2026: "Haul logs on your Log sleigh". New goal event `load_hauled` (the vehicle kind): once a grab, when a cart or sleigh moves with any load. No Log rack goal: the log pile goal already teaches log storage. Not yet played.

### Hunting
H1 (QA #138, an aim mark outside Inspect) is done: `/` turns a small + on and off, and `?` turns Inspect on and off (#2569, in build 13758).
H2. **Bow and meat goals.** Done 22 Dec 2026 (round 2, thread "Build approved work still not built"): "Make a bow", "Make arrows" and "Roast meat on the fire". The bow, the arrows and the roast were complete, but no goal taught them. No goal for animal signs: a player sees them only from Tracking 5 (`trail_signs.json` see_level), so the goal would hold the Goals box. Not yet played.

### Exploring
E2. **Animals go inside caves** (Dave 15 Dec 2026, R-ANIMAL-CAVES). Bears and foxes walk in and out of their cave dens. In dev with this change; not yet played. Wolf packs still den at the mouth.
E3. **Map sharing.** Built: maps are drawn on bark and given to another player (thread "Draw and share maps on bark"). No clan map sharing (Dave 15 Dec 2026). Not yet played.
E4. **Riding.** A tame horse or donkey can be led and hitched. It cannot be ridden. Riding is only in the working-life vision ([WORKING_LIFE_VISION.md](design/WORKING_LIFE_VISION.md)), which is not approved for building. **Dave only**. (Old W5.)
E5. **Map, bridge and boat goals.** Done 22 Dec 2026 (round 2, thread "Build approved work still not built"): "Make a Bark map", "Build a bridge" and "Take the tiller of your boat". The Bark map, the bridges and the tiller were complete, but no goal taught them. Not yet played.

## Other work, in priority order


1. **Lakes stand over their lip.** Done 18 Dec 2026 (#2657, Dave: "whatever makes it right"): a lake more than 0.2 m over its lowest dry rim settles to 0.1 m over it when the tile loads, on the kept world too. `world_audit.gd --lakes`: 15 to 0. Not yet played.
2. **Delete the kit records (later refactor, low value).** The coordinator decided on 13 Dec 2026 not to do this now. Every retired kit is still the key that links a structure to its blueprint, refund and snap rules. A player sees no change. Dave, 20 Nov 2026: "Delete all kit records, after main". Dev still has 191 `*_kit` records. Each structure must point at its own placed item. The blueprint link and the take-down refund must use the structure. Item numbers stay retired. Some kits are live items (furniture kits such as `chair_kit`, traps, torches): decide each one first (**Decision**).
4. **Plants with no use (R-ITEM-PURPOSE).** About 30 gathered plants still say "Nothing uses it yet." (for example dye, fodder, burrs, spines, oil). Proposals are on the category design pages and in `/mnt/project-files/triage/PLANT_PURPOSE_REVIEW.md`. Ale and mead are not built. **Dave only**: approve a purpose for each group.
7. **Facial hair.** No models exist. **Dave only**: approve the models.
9. **Tied bandit after a disconnect.** A tied bandit waits for a captor whose connection dropped. After a server restart, he waits for that character with no time limit. Done (coordinator decision, 19 Dec 2026, #2672): he goes free after his captor is away one game day (one real hour). Not yet played.
11. **Server does not check gait speed.** Part done 13 Dec 2026: the server reads the raised-shield flag (`hand_flags & 4`) only at a walking pace (`speed_watch.gd` `walking()`, 5.6 m/s over the last 0.6 s). `speed_watch.gd` still only logs a player faster than 13.5 m/s. To pull back or refuse a fast mover is **Dave only**, when player-versus-player play starts.
12. **Fruit by month.** Done (#2576, R-FLORA-FRUIT-IN-SEASON): fruit grows only in its proper months, then rots or withers; no fruit out of season (Dave 19 Dec 2026). Not yet played.
13. **Large approved systems** (aging, children, succession, death and rescue). **Parked by Dave 13 Dec 2026**: "The whole family stuff can be left to the very end right now we're working on the world". Piece 1 (age record) is draft PR #2535. Coordinator instruction: do not merge it until Dave restarts this work. Nothing to ask Dave until then. Death and rescue are parked with the plan (coordinator's reading: one plan). The plan with 11 thread-sized pieces and 5 decisions for Dave is [docs/design/LIFE_STAGES_PLAN.md](design/LIFE_STAGES_PLAN.md).
14. **Housekeeping.** Do not delete anything without permission.
    - Old Lane A clones `testlane_a4` and `testlane_a6` are on Dave's PC (`E:\Software\godotDev`). **Dave only**: delete them, or let Lane A delete them.
15. **Hot ground.** Done (coordinator decision, 19 Dec 2026): on hot desert sand on a hot day thirst runs 1.25x faster, and a cactus within 1 m pricks for 2 health every 3 s, never below 10 (warmth.json hot_ground). Not yet played. (Old W6.)

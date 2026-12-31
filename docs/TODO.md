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
| Travel | Walk, run, swim, sleighs, carts, one tame horse or donkey hitched and led, bridges, roads, log raft, Outrigged Canoe. | Riding a saddled tame horse or donkey (G1, 22 Dec 2026, not yet played). |
| Fishing | Rod, trap and net tiers, river nets hauled by hand. | Fishing list F1-F3. |
| Clothing | Fibre, hide, leather, fur, wool and linen sets; warmth by layers. | None left (a tame Sheep is shorn since 13 Dec 2026). |
| Fibres and textiles | Plant fibre and flax are gathered or grown; thread by hand; loom makes fibre, linen and wool cloth; tanning rack makes leather. | None left (Spinning wheel spins wool and flax since 13 Dec 2026). |

Riding (old W5) is now Gameplay loops item G1. Hot ground (old W6) is Other work item 15.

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
B6. **Structural support after every piece snaps (R-BUILD-SNAP-ALL follow-up, coordinator 30 Dec 2026).** Built 31 Dec 2026 (snap slices 2-3 PR): take-down traces every piece above down to the ground (server `_supported_ids`), and a ceiling held only by ceilings goes at most 3 cells out from a held one (coordinator pick B1; Dave's R-BUILD-CEILING-REACH number). Open hole (coordinator: leave it): a pillar hung under a row's last cell still offers cells round its top, so a row can go on one hung pillar at a time; placement rules cannot read the ground, and a guard would break decks on ground pillars. Not yet played.

### Fishing
F3 (lobster and crab at sea): Dave 15 Dec 2026, the Quality fish trap catches them (R-FISH-TRAP-SHELLFISH).
F4. **Fish to the table goals.** Done 22 Dec 2026: "Cook a fish on the fire", "Catch three kinds of fish" and "Catch a lobster or a crab". The fire's own store (F) now counts its roasts for the cook goal when the player takes them out. Before, only the direct cook action counted, and the game client sends it only in a self-test. No bait goal: any bait in the pack goes on the hook by itself. Not yet played.

### Farming
Farming goals are in dev (#2572). QA #136 (which plants give food) is in dev (#2576).
G2. **Grain and bush goals.** Done 22 Dec 2026: "Thresh grain" and "Build a Hand mill" teach the grain loop (R-FARM-GRAIN-LOOP); "Move a bush to your camp" teaches the pickaxe dig and replant. Not yet played.
W1. **Irrigation pipes to sprinklers (later idea).** Dave 29 Dec 2026 (QA #223): "a bucket is not the efficient way to water a garden. this should not change. eventually we want to be able to run irrigation or plumbing pipes to sprinklers to water gardens. mostly the rain handles it though." The bucket stays as it is. Not started.
W2. **Season icon on screen (later idea).** QA #222 (DungeonMaster): a small icon that shows the season. Dave 29 Dec 2026: "season icon later". Not started.
W3. **Transplant shock.** A berry bush picked bare, dug up and replanted gave a full crop again at once (found in review of Dave's 30 Dec 2026 replanted-raspberry fix, PR #3162). Coordinator's pick: a natural limit. Built 30 Dec 2026: a bush picked bare this season, dug up and planted again, stays bare until the season changes; a bush dug up unpicked bears as before. Not yet played.

### Logging
Logging goals are in dev (#2572 and #2582: shoulder carry, log pile, Stone - Workbench, Sawmill).
L2. **Haul logs goal.** Done 22 Dec 2026: "Haul logs on your Log sleigh". New goal event `load_hauled` (the vehicle kind): once a grab, when a cart or sleigh moves with any load. No Log rack goal: the log pile goal already teaches log storage. Not yet played.

### Hunting
H1 (QA #138, an aim mark outside Inspect) is done: `/` turns a small + on and off, and `?` turns Inspect on and off (#2569, in build 13758).
H2. **Bow and meat goals.** Done 22 Dec 2026 (round 2, thread "Build approved work still not built"): "Make a bow", "Make arrows" and "Roast meat on the fire". The bow, the arrows and the roast were complete, but no goal taught them. No goal for animal signs: a player sees them only from Tracking 5 (`trail_signs.json` see_level), so the goal would hold the Goals box. Not yet played.

### Exploring
E2. **Animals go inside caves** (Dave 15 Dec 2026, R-ANIMAL-CAVES). Bears and foxes walk in and out of their cave dens. In dev with this change; not yet played. Wolf packs still den at the mouth.
E3. **Map sharing.** Built: maps are drawn on bark and given to another player (thread "Draw and share maps on bark"). No clan map sharing (Dave 15 Dec 2026). Not yet played.
E4. **Riding.** Moved to Gameplay loops G1 (Dave 22 Dec 2026: taming and riding go to the front of that list). (Old W5.)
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
16. **Shop-open lines name goods no longer sold.** Done 24 Dec 2026: Durgrim says "Picks, lamps, ore and ingots." and Ithren "Axes, saws, logs and firewood." (their stock after #3007); both voice clips remade with Kokoro.

## Town runs itself (after the open mechanical work)

Dave, 22 Dec 2026: "get the mechanical stuff done first. before the new stuff." "trades go before new stuff too." "everything required to make the town run itself and grow and to build an economy must get built. once resource gathering, tool building, workers living at the in or buying a house, and town expansion per town planner then make the Work Bulletin board for players to take on jobs."
Order of work: (1) the open mechanical work in the sections above, (2) T1 to T4, (3) T5 the town trades, (4) T6 the Work Bulletin board, (5) the gameplay loops below.
Design and state: [TOWN_WORK_SYSTEM.md](design/TOWN_WORK_SYSTEM.md) ("What exists now and build stages") and [TOWN_ECONOMY.md](design/TOWN_ECONOMY.md). Each item starts with a gap check against that state.

T1. **Resource gathering.** Town workers log, mine, quarry and haul by themselves. Exists (not yet played): logging, the mine plan and ore veins stages 1 to 4, wagon hauling.
T2. **Tool making.** The town makes its own tools (make before buy). Exists (not yet played): the town smithy and the tool rule (two of the main tool). Built 22 Dec (not yet played): shovels, the smith mends worn copper and iron tools, the iron tier with the Improved smithy (TOWN_WORK_SYSTEM.md "Built (T2 tool making").
T3. **Worker housing.** Workers live at the inn or buy a house. Exists: the day cycle (home or inn), the "Inn (rustic)" plan. Not built: buying a house.
T4. **Town expansion by the town planner.** Pax plans and lays the next roads, lots and buildings as the town grows (R-NPC-TOWN-GROWTH). Exists: the build order ladder and the upgrade gate (money, staff, guards).
T5. **Town trades: shops, lots and yards.** Hunters, gatherers, bakers, butchers and the other trades each get a shop on a lot with a yard for its stations. Design v1.10: `/mnt/project-files/town-trades/Town_Trades_Design.md`. **Dave only**: approve the design before the build starts.
T6. **Work Bulletin board.** Players take paid town jobs from it ("deliver 40 logs", "hunt 3 boar") and earn coin and town reputation (G7). It replaces the "town contracts board" idea. Exists: Hob's three daily orders and Edda's bounties (#2068); the town job board for NPC workers.
T7. **Roads: water first, keep off the water.** After the town centre (square or circle), the fresh water road and the road to the nearest boulders or dig site come first. Every road keeps 15 m from the water's edge and crosses only at the nearest, shallowest and shortest place, preferably by a bridge; Pax can survey first (R-NPC-TOWN-ROADS, Dave 24 Dec 2026). Owner: the town thread (`TOWN_WORK_SYSTEM.md` "Main roads and order", town.json roads). Partly built in #3064 (road order, 15 m clearance); crossings, bridges and survey not built.
T8. **Hall beds.** Hall plan: swap the 2 upstairs straw beds back to feather beds once the town has a loom, a hunter and thatch (town_hall.json todo; HALL_STATION_PARTS.md). (Coordinator, 28 Dec 2026.)

## Gameplay loops (after the Work Bulletin board)

Source: the coordinator's 20 gameplay loop ideas and Dave's answer (22 Dec 2026, R-CORE-ROADMAP). Dave: "I like these ideas. add them to the todo list".
Dave moved taming and riding to the front and cooking to second. The other items keep the coordinator's order. The contracts board idea is now T6.
Nothing here is approved to build yet. Each item gets a short plan for Dave before the build starts.
Each item names what exists now, so that the work does not repeat it.

G1. **Taming and riding.** Dave: "taming and riding we are already working on and should be move to the front of the list." Exists: taming by food only (R-ANIMAL-TAME-FEEDING, [TAMING_BY_BAIT.md](design/TAMING_BY_BAIT.md)), cages, coops and breeding, Wren the beast master (R-TRADE-BEAST-MASTER), a tame horse or donkey led and hitched to a cart, the logging bridle (R-ANIMAL-LOG-SKID). Riding built 22 Dec 2026 (lane 5, not yet played; plan /mnt/project-files/lane5/riding/PLAN.md): Riding saddle and Leather - Bridle at the Leatherworking table, saddle a tame horse or donkey, ride it (horse walk 4, canter 11 m/s), event animal_ridden (the goal "Ride your horse" waits for its inner voice guide line and audio). Picks open to Dave. Not built: breeding horses for better stats, horse stamina, other saddles and saddlebags. Design: [RIDING_AND_HAULING.md](design/categories/RIDING_AND_HAULING.md), [WORKING_LIFE_VISION.md](design/WORKING_LIFE_VISION.md).
G2. **Cooking recipes with buffs.** Dave: "cooking recipes are vital and should be 2 on the list." Better meals give warmth, stamina or speed. Exists: the Cooking skill (R-SKILLS), 12 cooking stations, `data/items/food_effects.json`, and the approved food effects design ([FOOD.md](design/categories/FOOD.md) s3.16, three effects from three food groups). First step: compare what the game has now with s3.16, then list the missing recipes and effects. Slice 1 (#2834): a hot dish keeps you warm (warms). The cook bonus: a better cook's dish lasts longer (food_effects.json quality). Slice 2 (#3017, 24 Dec 2026): six dishes fill the thin tiers (Spring greens, Shore greens, Garden stew, Cheese and onion bread, Hedgerow cordial, Rose honey cake). Slice 3 (open PR #3031, not merged): Garden salad and Candied angelica would use the last raw foods with no dish (lettuce, angelica stems). Speed stays out (coordinator 22 Dec: leave movement alone). Not yet played.
G3. **Player shops in town.** A player rents a stall or shop lot and sets prices. NPCs and players buy from it. Exists: the Sales stall (R-TRADE-SALES-STALL). Do after T5 (town trades lots).
G4. **Goblin raids on the town.** Raids scale with town wealth. Players and guards defend walls and gates; loot drops after a win. Exists: roving goblin raiders (R-ANIMAL-GOBLIN-RAIDERS), NPC defence (`npcs.on_raid`), town guards. First loop built 22 Dec 2026 (Lane 6, coordinator picks): at night a band raids a rich town with a player near, sized by its funds; won = loot, lost = funds to the den (`raiders.town_raid`, town.json `raids`). Coins on the ground go into the purse (#2855, `server_items._pickup`). Not yet played. Walls and gates built 22 Dec 2026 (#2879 town wall and gates for raids, #2896 follow-ups). Not yet played.
G5. **Dungeons and caves with loot.** Done 24 Dec 2026 (all 4 slices merged). Each has a boss, rare ore and an heirloom item. Exists: cave dens and abandoned mines ([CAVE_DENS_AND_MINES.md](design/CAVE_DENS_AND_MINES.md)), ruin ghosts. Slice 1 built 22 Dec 2026 (thread "Let miners dig clay pits and sand"): each abandoned mine holds an old chest beside its far end's pickaxe (structures.json old_chest: take only, nobody's): copper and tin ingots and ore, and 40 to 120 copper to the first opener; it fills again 7 game days after the first opening. Slices 2 and 3 built 22-23 Dec 2026 (`server_mine_guards.gd`; #2878 a strong bear dens at each hoard, #2897 cave guardians, old remains and heirlooms). Slice 4 rare finds: #2961, merged 24 Dec 2026. Amounts open to Dave. Not yet played.
G6. **Town growth you can see (R-NPC-TOWN-GROWTH).** The town grows by itself. Dave: "growth is not locked." Players can help it along (deliveries, work, contracts). Exists: the town upgrade gate (money, staff, guards) in [TOWN_WORK_SYSTEM.md](design/TOWN_WORK_SYSTEM.md). Also start the town temple as the design docs describe it: [DESIGN_IDEAS.md](../DESIGN_IDEAS.md) s8.11 "The temple" (help, food, shelter, donations raise reputation, adoption later) and [Design_Ideas_Unapproved.md](../Design_Ideas_Unapproved.md) (the temple costs the town money and lifts the base town spirit).
G7. **Reputation (R-SOCIAL-REPUTATION).** Mostly with the town. Each NPC also has an own view of you, from love to strong dislike. The town and temple reputations also change each NPC's view. Player level (G20) sets how much each act moves reputation. Exists in design only: [DESIGN_IDEAS.md](../DESIGN_IDEAS.md) s13.3 ("Reputation is personal, not global"), s8.8 (NPC memory), and the town/temple reputation discount in [Design_Ideas_Unapproved.md](../Design_Ideas_Unapproved.md). Factions (vendors, goblins, the offering plate idea, QA #184) come later. Slice 1 built 22 Dec 2026 (thread "Let miners dig clay pits and sand"; fun-stuff/G7_REPUTATION_PLAN.md): town and temple standings, and each townsperson's view adds half the town standing and a quarter of the temple standing; the Tab screen lists the town and the temple. NPCs with no town (beyond every town's reserved land) and goblin tribes keep their own points only. Not built: dislike (needs a source, such as a hit on a townsperson). Player level weight: G20. Shares, once-a-day rules = Claude's picks, open to Dave. Not yet played. Slice 2 (PR #2875): Disliked/Hated ranks, a blow on a townsperson costs own and town standing once a game hour, worse trade and lesson prices, cold greetings. Not built: stealing (no path), arrows/sweeps, guards, refusing trade.
G8. **Master crafting and signed items.** High-skill items carry the maker's name and better stats. Exists: craft quality by skill (R-ITEM-CRAFT-QUALITY). Maybe what QA #170 meant. Slice 1 (22 Dec 2026, coordinator pick under Dave's "start on the new fun stuff"): the sell value follows the rolled quality; +75 % or more is "Superb" (name and maker's message), and the other players hear of it, each maker once a game day. Not yet played.
G9. **Seasons that matter, and a real winter (R-WORLD-SNOW, R-SURV-COLD-HUNGER).** Stock up for winter, migrations, a harvest festival. Slice 1 (22 Dec 2026, coordinator pick under Dave's "start on the new fun stuff"): the Harvest Festival, game day 260 of the year on the HUD (late autumn, one island-wide date): food trades at x1.25 at every trader, both ways, and every player online hears of it (`server_world_events.gd`, `TradePrices.festival_mult`). Not yet played. Built 22 Dec 2026: more snow in deep winter (#2884); a week before winter and on its first day every player hears a stock-up and a winter line, only where it is that season (#2885, world_events.json season_lines). Not yet played.
    - Dave: "winter needs much more snow. many days had little or now snow on the ground and the cold wasn't bothering anyone." More snow lies on the ground on more winter days. The cold must matter.
    - In cold weather, food drops a little faster to keep you warm, unless you wear good winter clothing.
    - Assumption (Claude's pick, open to Dave's change): "good winter clothing" = a worn outfit with clothing insulation 0.6 or more (`warmth.json` layers), for example a full wool or fur outfit, or a full hide set at its 0.6 cap (hide tunic, trousers and boots alone reach about 0.57). Without it, hunger runs up to 1.25x faster as the cold stress rises.
    - In PR (22 Dec 2026): lying snow lasts for days in the cold and a joining client starts with it; the cold hunger rule (`warmth.json` cold_hunger). Not yet played.
    - Follow-up (coordinator, 22 Dec 2026): in that PR the cold changes only food. In PR: winter chill (`warmth.json` winter_chill) makes the cold lower warmth, then health, without winter clothing. Not built: a server model of lying snow.
    - Exists: snow fall and blanket (#2618, #2621, #2622), warmth by layers and materials (R-CLOTH-WET-WARMTH), cold to 1 health (R-CORE-COLD), animals in winter (R-ANIMAL-WINTER).
G10. **Fishing and hunting trophies.** Size and rarity records on a town board; mount them in your house. Exists: fish weights (R-FISH-WEIGHT). Slice 1 (22 Dec 2026, coordinator for Dave): island records. The heaviest fish of each kind caught by hand, and the top hunter of each kind from 5 kills, are told to every player online; Tobin and Cadoc tell the lists (`data/items/trophies.json`). Not yet played. Later: the town board, wall mounts, animals with their own size.
G11. **Treasure maps.** Found or bought; they lead to buried chests. Exists: bark maps (R-MAP-BARK-SHARE). Slice 1 (22 Dec 2026, coordinator pick under Dave's "start on the new fun stuff"; fun-stuff/G11_TREASURE_MAPS_PLAN.md): a ruin ghost's dug-up pot holds an old Bark map half the time, with "Ruin" and "X" marks, the X 150 to 400 m off on dry ground. The first character who read it and digs with a shovel within 3 m of the X gets 60 to 150 copper, once per map (`data/map.json` treasure; Claude's picks, open to Dave). Not built: bought maps, item loot, a chest model. Not yet played.
G12. **Boat trade to other islands.** Ship goods to a vendor port for better prices, with risk at sea. Exists: log raft, Outrigged Canoe ([SEAFARING.md](design/categories/SEAFARING.md)). Slice 1 (22 Dec 2026, thread "Fix open bugs and tester reports"; plan fun-stuff/G12_BOAT_TRADE_PLAN.md): Corwin, a port factor at a landing on island 42 (about 5.5 km north of the camp by sea), sells nothing and pays x1.3 (shops.json port_mult, capped under the cheapest shelf price; server_trade.gd patch by its owner); storm waves (0.5+) under way on the sea wash ceil(25 %) of one stack from each open store on the boat every 60 s; at anchor, aground, on rivers and lakes, or with nobody aboard nothing is lost. Slice 2 #3054 (24 Dec 2026; plan design/G12_BOAT_TRADE_SLICE2_PLAN.md): Hob tells of the port ("Where could I sell for more?"), Corwin gets his cart and camp fire (R-WORLD-VENDOR-SHELTER), the port shows on the map once seen ("Corwin's landing"), and Corwin sells dried figs, olives, pomegranates and tar. Not built: covered hold, wet cargo, jetty, hut, voice clips (render on the PC); the port shelter tree is still a PC probe. Claude's picks, open to Dave. Not yet played.
G13. **Clan land and keeps.** A clan claims land, builds a hall and pays upkeep. Exists: clans and chat (R-SOCIAL-CLANS).
G14. **Hire your own NPC workers.** Pay an NPC to log or farm for you. Uses the town worker system ([TOWN_WORK_SYSTEM.md](design/TOWN_WORK_SYSTEM.md)).
G15. **Weekly world events.** A dragon sighting, a meteor with rare ore, a travelling merchant. Exists: dragons (R-CREATURE-DRAGON-TALK), fallen stars. Slice 1 (22 Dec 2026, coordinator pick under Dave's "start on the new fun stuff"): once a game week (7 game days), from the evening, a dragon is named to every player online with the way from each: one alive now, else where one was last seen (wild animals live only near players) (`server_world_events.gd`, `data/creatures/world_events.json`). Not yet played. Slices 2 and 3 (thread "Let miners dig clay pits and sand", 23 Dec 2026): the travelling merchant Odran (open PR #2959) and a falling star (open PR #2960).
G16. **Named beast bounties.** Named bears and wolf pack leaders with big rewards, on top of Edda's bounties. Slice 1 built 22 Dec 2026 (thread "Let miners dig clay pits and sand"): Edda names one beast at a time (Old Greyjaw the wolf pack leader, Ironhide the bear, Blackmaw the black bear; bounties.json edda.named, server_named_beasts.gd). "Any named beasts?" tells where it was seen; the killer is paid when he asks again. Picks (names, pay 150-220 copper, level +5, 600-2,500 m, 2 rest days) open to Dave. Not built: a name tag and a bigger model (slice 2, protocol bump); slice 2a is open in #2958. Not yet played.
G17. **Inn life.** Rest bonus, rumours with quest hints, dice or card games. Exists: the town inn plan ("Inn (rustic)"). Slice 1 (22 Dec 2026, coordinator pick under Dave's "start on the new fun stuff"): the innkeeper's "Any news?" tells one rumour a game day, the nearest copper, tin or iron source within 3 km or the nearest ruin (`server_dialogue.gd` inn_rumour). The rest bonus exists: an inn bed fills comfort (Rested). Not built: dice or card games. Slice 2 (22 Dec 2026, PR #2874): dice with the innkeeper, stake 1/5/10 copper, two dice each, high total wins, tie keeps the stake; player's throw through luck; 20 games a game day. Not built: card games. Slice 3a (PR #2874): dice between players at any table, offer 1/5/10 copper, other player joins, each throws with own luck. Not built: evening cards (slice 3b, waits for G3 evening seating). Built since: slice 3b (#2913) Twenty-one and dice with a townsman seated at the inn, 3c the week's winners; slice 4 (#2923) arm wrestling; R1 (#2947) open hands saved over a restart; the Midwinter Feast (#2900). Not yet played.
G18. **Player skill titles (R-SKILLS-TITLES).** A title such as "Master Smith" or "Huntsman" over your name. You earn the next title when you pass the training for each class (R-SKILLS: 25, 50, 75). The title comes from your highest trade skill. Done 22 Dec 2026: other players see the title as a second line under your name (`SkillWeb.title`). Not yet played.
G19. **Missions (R-GOALS-MISSIONS).** Missions for self-improvement or accomplishment, each with a simple reward. Exists: the goal system (R-GOALS-PURPOSE). The missions add to it; they do not replace it. Slice 1 (22 Dec 2026, coordinator pick under Dave's "start on the new fun stuff"; fun-stuff/G19_MISSIONS_PLAN.md): 14 "Mission:" goals at the end of the goal list (fell 50 trees, catch 30 fish and 6 kinds, 100 ore blows, 50 crops, 25 roasts, 20 carcasses, 15 wild plant kinds, 300 map steps, 10 nights, 25 sales, 3 ghosts, 20 trees planted, 200 path pieces), 25 copper each, each with an inner voice line. A character who already met one gets it marked done at the next join, without copper (as for every goal). Not built: a Missions tab, new kinds of checks, other rewards. Not yet played.
G20. **Player level weight on reputation (R-PLAYER-LEVEL).** The level (all skill levels added up) shows on the Journal's Index (22 Dec 2026, not yet played). Built 22 Dec 2026 (thread "Let miners dig clay pits and sand"; fun-stuff/G20_LEVEL_WEIGHT_PLAN.md): every reputation change from your acts is multiplied by 1 + level / 200, at most x2; good and bad acts the same; the part of a point left over is kept (`reputation.json` level_full, w_max; coordinator picks, open to Dave). The server works the level out from the same skill rows the Journal uses. Not yet played.

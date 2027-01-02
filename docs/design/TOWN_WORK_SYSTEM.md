# Town planner and worker system: design plan

**Status:** design plan; waits for Dave's approval. Stage 1 is merged (PR #2694, 503bd270). Stage 2 is in PR #2695. The thread "Build the town and NPC worker system" owns this plan.

**Related documents:** [Town economy: price audit and money plan](TOWN_ECONOMY.md) (all prices, wages and town numbers) · [Trade and coins category](categories/TRADE_AND_COINS.md) · [Town NPC roster](../../TOWN_NPC_SPEC.md).

**Source:** copy of the Claude Doc https://claude.ai/artifact/RFberT7Cw23nBuLHxzWk9n (rev 31, 19 Dec 2026). The Claude Doc is the live working copy; this file is the record in the repository. Writing standard: ASD-STE100 Simplified Technical English.

## Purpose and scope

A town is founded with one marker. Its NPCs then plan, build and supply it by game rules, with no LLM. The model is the RTS worker loop (Warcraft 1-3), made more detailed: a manager funds, a planner gives orders, workers do one job each and report back.

- The first town is at the spawn. It is the test bed for towns that players later live in and found.
- This plan covers founding, the map scan, the town hall site, the town centre, the three main roads, logging and mining on Mountain Rd, wages, tools and sales.
- Writing standard: ASD-STE100 Simplified Technical English.

## Terms

| Term | Meaning |
| --- | --- |
| Town marker | The flag that founds a town. It reserves 1,500 m. The built circle starts at 200 m. |
| Manager (Tom) | Hires staff, keeps the town funds, pays wages, sells and buys goods. |
| Planner (Pax) | Selects the town centre layout and the roads. Gives orders to workers. |
| Worker | An NPC with one assigned job (road, logging, mining, hauling). |
| Order | One task from the planner: a job, a work area and a target. |
| Work front | The point where a job stopped. The worker starts there the next day. |
| Town centre | The central area with the town well. |
| Main road | A road from the town centre to a destination: River Rd, Mountain Rd, Sea Lane. |
| Roadside pile | A long log pile beside a road, for pickup by wagon or sleigh. |
| Main tool | The tool the job needs, for example the axe for logging. |

## Priority list (manager and planner)

The manager and the planner work down this list. Each item starts only when the item before it is complete, except where noted.

1. The admin plants the town marker (Ctrl+Shift+T). Later, a player plants it with money and materials.
2. The founder hires the manager (Tom).
3. The manager hires the planner (Pax).
4. The manager hires the first 3 workers: road and logging.
5. The planner scans the map for three destinations: the sea, the nearest fresh water deep enough to fish in, and the nearest mountain area that can take a mine and a stone quarry.
6. The planner selects the town hall site and the town centre layout. The planner lays the town hall blueprint (the Town hall (rustic) plan) on the site.
7. The workers build the town centre paths.
8. The workers build the main roads: River Rd (fresh water) and Mountain Rd (rock) first, then Sea Lane (R-NPC-TOWN-ROADS).
9. The workers start logging along Mountain Rd.
10. The manager hires 3 more workers as miners. The miners mine along Mountain Rd (Mining on Mountain Rd).
11. Every day: the manager sells the work yard goods to the vendors, as much as each vendor buys.

- Items 9, 10 and 11 run at the same time once they start.
- The town grows (Dave 22 Dec 2026, `growth`): at the wage pay the manager counts the claimable worker and miner orders (not tools, fuel or cart). With `growth.backlog` (3) or more beyond that role's hands on two pay days in a row, a free bed (the inn plan's 25 beds once the inn stands, else the 12 camp beds) and the funds for `growth.hire_days` (5) days of wages, he hires one more of that role. At most `growth.hires_a_day` (2) hires a pay day (was one; 21-day run 98ef17af, coordinator 30 Dec 2026). No miner while the miners build. The funds check counts on-output pay as base plus about a day's pieces. Thread picks, open to Dave: growth hires share the beds with the staff rows not yet hired, and get the usual starter tools.
- Item 10 starts when the funds can pay all 8 staff for 3 days.
- The workers build the town hall from town stock, at its place on the build-order ladder (prio 430). The founder or players may also hit its sites with the hammer.
- Pax sets the hall at his hall site himself once he has his centre (`_pax_sets_hall`, Dave 24 Dec 2026: "the town planner [decides] where town hall goes"), then runs the yard survey. An admin Ctrl+Shift+T never sets the hall (Dave 27 Dec 2026: "Really Pax should choose the town hall location"); before Pax has his centre it says that Pax picks the site. Live repair 5 (`town_lots.gd`) moves an old admin hall spot to Pax's hall site and takes up unbuilt plans whose lot reaches a road. A building's lot follows the one levelling rule (`src/shared/level_plan.gd`; Dave 1 Jan 2027: "the blueprint gets perfectly level ground under it and the stairs and doors all land on reasonable land then the terrain heights surrounding for a reasonable distance should blend"; it replaces the 27 Dec 10 m pad). The box is level at its mean height. A buffer 3 m to 8 m wide (`lots.min_w`, `lots.max_w`, by the height step, for a walking slope of `lots.max_slope` 0.35) blends it into the land. A spot that needs more than 8 m is refused, and Pax tries the next spot. Roads, paths, other lots, pieces and trunks keep their height; the buffer eases round them (coordinator picks 1 Jan 2027). The lot's tree rows cover the box alone. Live repair 6 blends each saved lot's old flat pad into the land again (`town_lots.gd` relevel_lots). The hall, the pavilion and the job board have fixed places: if the rule refuses one because a road or building is under its box, Pax moves it to the nearest free place that passes (`lots.shift_max_m` 24 m), else levels it best effort; one too steep is levelled best effort at once; it is never refused without an end (coordinator 2 Jan 2027). The crew never changes the ground under the camp's fire and bench ring. Plan: TOWN_PLANNER_HALL_SITE_PLAN.md in the project design folder.

## Town centre layouts

The planner selects one of three layouts from the ground at the centre. The selection is a rule, not a random roll.

| Layout | Shape | Well | Selected when |
| --- | --- | --- | --- |
| Square park | Square, about 40 x 40 m, a path on each side, building lots outside the paths | Middle of the square | The ground is flat: height change 2 m or less across 60 m |
| Roundabout | Circle path, about 30 m across, roads leave it like spokes | Middle of the circle | The ground slopes or is uneven: more than 2 m across 60 m, 4 m or less across 30 m |
| Work courtyard | Open yard, about 30 x 20 m, for work, building lots on two sides | In its own small area, 15 to 25 m outside the yard | The centre is near water or the slope is steep on one side |

- Each layout keeps exits for the three main roads. The exits point to the sea, the fresh water and the mountains.
- The town hall goes on the side of the centre that faces the mountains.
- Workers mark the paths with the hoe road system. Workers level only the paths and the well spot.
- Assumption: the sizes are first picks for a settlement (200 m circle). The centre grows with the town stage.

## Main roads and order

The town has two or three main roads. Each road goes from a town centre exit to its destination. Workers build them in this sequence (R-NPC-TOWN-ROADS, Dave 24 Dec 2026: after the town square, the fresh water road and the road to the nearest boulders or dig site).

| Order | Road | Destination | How the planner finds it |
| --- | --- | --- | --- |
| 1 | River Rd | The nearest fresh water deep enough to fish in | The nearest river or lake cell with water depth 1.5 m or more |
| 2 | Mountain Rd | The nearest real pile of boulders to the camp that a straight dry line reaches | Dave 28 Dec 2026: "find the nearest Boulderfield to the camp"; a straight line from the camp that stays between the rivers, so no bridge. Pax's survey (`town_rock_seek.gd`, town.json `quarry`): rings `ring_m` apart from the flag out to `max_m`, a probe every `probe_m`, one probe a tick. A hit is a pile: `field_min` (10) boulders or more within `cluster_m` (16 m) of one boulder, within `field_m` of a probe. It counts only when the straight line from the flag to the probe and to the pile crosses no water (a read every `line_step_m`, 5 m). Pax ends the ring and keeps the nearest pile (`places.rock`, `t.rock_near`); Mountain Rd goes straight there. The survey goes to `max_m`, or with high ground to its distance + `past_mountain_m` (400 m) when farther (Lane A 7873c876). No dry pile: Mountain Rd goes to the high ground only when its line from the flag is dry; else no rock road yet, and the early mining crew takes the loose rocks (coordinator 28 Dec 2026; never a pile past water). Each case is logged.  A town in live repair (`rock_fix`) keeps the 25 Dec survey (rings from `places.mountain` out to `mountain_m`, Quarry Rd branch). Later fields (Dave 28 Dec 2026, not built): a branch off a road, with a simple bridge if needed; a tunnel only where a road is too steep or a mountain is in the way, late game (after the sawmill and smithy), fully braced, two wagons wide, a gentler slope. |
| 3 | Sea Lane | The nearest sea shore with dry sand | The nearest point where the ground goes under sea level |

- A road keeps roads.water_clear_m (15 m) from the water's edge. On a shore it moves only away from the water. A water road's last piece to its shore is the exception.
- A river crossing: when the water ahead blocks the road, Pax first looks for a way round on dry ground, at most roads.detour_x (2) times the straight way (A* on step_m cells with a heap; each step dry every 5 m; at most roads.detour_cells cells looked at in one road's searches). When there is no way round, or it is more than roads.bridge_over_m longer than the straight way (Dave 26 Dec 2026), the road crosses at the narrowest, shallowest place (`_route` crossings); a bridge must take the road past the water in its way. It gets one bridge order: the players' bridge blueprint, Rustic logs when the flow is at most roads.cross_log_flow (3), else Sturdy stone; the shortest deck (5, 10 or 20 m) that spans it. One 2 m lane on the bridge (coordinator pick). Pax lays the site as a player's hammer does (crew_place_site); the builders carry and hammer it as any site. The road past it waits for the bridge. Water wider than a 20 m deck: no bridge, the road ends at the shore. After roads.cross_tries (3) refused placings, the bridge and every road piece past it are given up. A saved town's road that ended at a shore plans on over the water once (`_extend_crossing`).
- Each main road piece gets a haul order: the logs its stations cleared go to the yard's long piles (Dave 24 Dec 2026).

- When two destinations are in the same direction (less than 30 degrees apart), one road serves both. The town then has two main roads.
- A road follows the easiest ground: it turns to keep its slope at 1 in 8 or less, and it goes round deep water.
- A road goes past standing trees where it can. It cuts a tree only when no way round is within 10 m.
- Each road gets its name now, for the street signs later: River Rd, Mountain Rd, Sea Lane.
- Mountain Rd is the main resource road. The first logging is on it (Logging on Mountain Rd).
- Assumption: 1.5 m depth for fishing and the 1 in 8 slope are first picks.

### Walking on the roads (Dave 20 Dec 2026)

- A main road has two lanes: a hoe road 1 m left and 1 m right of the centre line, so the road is 4 m wide. Old 2 m roads stay as they are.
- A walker whose goal is more than 30 m away goes to the nearest end of a finished road or path piece, follows the pieces, and leaves at the point nearest the goal (Lane A #2721: not the road's end).
- The walker keeps 1 m right of the centre line. Two Small wagons (1.4 m wide) pass each other with a 0.6 m gap.
- When the road way is more than 2 times the straight line, the walker goes straight.
- Thread picks, open to Dave: the 30 m, the 2 times and the 12 m link between road ends (town.json roads).

## Order system (planner to workers)

The planner keeps one job board per town. Workers take orders from the board. This is the proven RTS pattern: a task queue with priorities, and workers that claim one task at a time.

**Order record:** job (path, road, logging, mining, haul), area (a road section or a logging strip), target (for example "all trees to the sand line"), priority, state, assigned worker, work front.

**Order states:**

1. Open: on the board, no worker.
2. Claimed: one worker owns it.
3. Working: the worker is at the work front.
4. Stopped: end of shift, no tool, or no money for wages. The work front is saved.
5. Done: the target is met. The planner then opens the next order.

**Rules:**

- A worker takes the open order with the highest priority that matches the worker's job.
- One worker owns one order. Two workers on the same road get two sections of it.
- A worker with no order for their job takes a road or haul order. A worker never stands idle in work hours.
- The planner opens orders in the sequence in this plan: centre paths, River Rd, Mountain Rd, Sea Lane, then logging. A road piece past roads.town_m (200 m) from the flag goes after the town's own work (#3063). A worker never stands idle: on a day with no coin the staff work on and the town owes the wage (#3064).
- The board and the work fronts are saved with the town. A restart continues the same work.

**Who makes the orders (Dave, 20 Dec 2026: "We want it all to be game code as to how the workers work and then we will slowly replace the work orders with work orders made by Tom and [Pax] when we make them AI."):**

- How the workers carry out an order stays game code: `take_order`, `plan`, `_work`, `_step_job` and the step functions (`_log_step`, `_mine_step`, `_cart_step`, `_build_step`, `_saw_step`, `_smith_step`, `_drive`).
- Tom's and Pax's decisions make the orders and the buys. Now they are rules. Later an AI Tom and an AI Pax replace them, one decision at a time.
- The decisions are in one place: `_hire_next` (the hiring tick) calls them, and they only add orders to the board or buy. Pax: `survey`, `plan_centre`, `plan_next_road`, `plan_logging`, `plan_mining`, `plan_carting`, `_seek_sawmill`, `_place_in_yard`. Tom: the hires (`_hire_role`, `_start_carter`, `_start_smith`) and, at the wage pay, `_check_tools`, `_buy_for_builds`, `_buy_horse`, and the sales (`_sell`, `_sell_part`).
- A new order-making rule goes into one of these, never into a step function. Then an AI can take over that decision without a change to the workers.

### Build order (Dave 22 Dec 2026, R-NPC-TOWN-BUILD-ORDER)

**Starter-town list (Dave 24 Dec 2026, TOWN_PLAN_REVIEW.md problem 8; coordinator picks 24 Dec 2026):** town.json `town_list.rows` holds the ladder in build order, one row per works: [works, prio, trigger, why]. At load each row's prio becomes its works' prio (`houses`: houses.works; `farm`: the farm block); the prios rise down the list. Order (Dave 26 Dec 2026: "the smithy with a smelter to be built by day 2"): the Primitive smithy (`works.blacksmith`, bp stone_forge, at a yard spot once the yard is laid) and its smelter (on the ground 3.5 m beside it) first; both are `early` and skip the roads hold (the sea_go 100 logs) and the warehouse lot; the roads stay first. Then hall, inn, sawmill, warehouse, gatherer's shop (its lot needs the warehouse lot), the smithy shop (`works.smithy_shop`, the Blacksmith shop plan where the ladder had the smithy), kiln (in the smithy shop's yard), pavilion, handcart, houses, farm, hunter, butcher, baker, tanner, temple, job board. Before these come the foragers and camp (day 1), the centre paths, the yard and the first 200 m of the main roads. Each works' lot order runs at its prio - 5, so the list keeps 5 between a works and the next (smithy 412, smelter 418, gatherer's shop 451, smithy shop 457, kiln 458, pavilion 465, handcart 466). A town saved with the shop plan as its smithy keeps it as both (server_town `_smithy_shop_split`). Wagon after the smelter: thread pick; the smelter needs no bricks, so the kiln stays later (lane 2 guard notes).. Tom's ledger lists a row with no order yet as planned. Needs-driven rows come later.

Dave: "make sure things are built in the correct order from now on". The rule and the ladder below are the thread's reading of his words (open to his change). A worker takes the free order with the lowest prio each morning. A low prio number is built first.

**Rule:**
1. An order that makes what another order or a works needs gets a lower prio than the order that needs it.
2. An order that unlocks nothing (the pavilion) never stands in front of an order that unlocks other work.
3. A long or endless order (logging cycles) never stands in front of an order that a built works waits for.
4. A building's lot order is its prio minus 5. Rules 1 to 3 apply to the lot too.
5. A new order kind or works gets its place in the ladder below in the same PR. `tools/check_dave_rules.py` and `test_town` check the ladder.

**The ladder (worker orders; the miners, the sawyer, the smith and the carter each work only their own orders):**

| Prio | Order | Why here |
|---|---|---|
| -30 to 2 | Town fire fuel, camp, tools, centre paths, centre clearing and its haul | The first days (Dave 21 Dec 2026). |
| 100 to 399 | Main roads, then the miners' road pieces | Roads first (Dave 21 Dec 2026). Yard, lot, build, log, mine and drop orders wait until every road is done (`roads_first`). The town thread makes the miners' spur and extension pieces not count (ore-veins-4). |
| 401 to 403 | Yard road, yard, the yard's log haul | The yard holds all town stock. |
| 412 | Primitive smithy in the yard (`works.blacksmith`, early) | Dave 26 Dec 2026: by day 2. The first tools and parts; the smith starts when it stands. Skips the roads hold. |
| 418 | Smelter beside it (early) | Ingots from the ore; fuel charcoal or coal. Skips the roads hold. |
| 420 | The wagon | It carries the ore. Before the hall (Lane A 21 Dec 2026: the hall starved it). Coordinator pick 1 Jan 2027 (Lane A 28f70c68): while the hall is not built, the wagon ranks after it (431), unless the sites ran short in the last 3 days with more than a wagon load waiting at the drop sites (`wagon_short`); then it comes forward at 420. |
| 421 | Drop-off sites, once the wagon is planned (PR #2785, not merged yet: until then 590 and up) | The wagon loads only at a made site. |
| 425 to 435 | Town hall, inn (lots 5 before) | Dave 20 Dec 2026: the hall and the inn are the first two buildings. The first workers sleep in the camp beds round the fire until the inn stands (Dave 22 Dec 2026). |
| 438 | Sawmill | Lumber; the warehouse (mostly planks), the wagon and the smithy wait for it. |
| 445 (lot 440) | Warehouse | Up before the ore and ingots pile up. Until then the open yard holds the goods. |
| 457 (lot 452) | Smithy shop (`works.smithy_shop`, Blacksmith shop plan) | The smith's shop, store and house; 1,827 lumber and 5,190 copper nails, so after the sawmill and the warehouse. The kiln and the iron tier stand in its yard. |
| 458 | Kiln | Charcoal: the smelter's fuel. |
| 460 (lot 455) | Pavilion | Unlocks nothing. |
| 477, 478 | Improved smithy, Improved smelter | Money first (upgrade_days). |
| 484 (lot 479) | Gatherer's shop (`works.gatherer_shop`, Shop (rustic) type B) | Food for the baker, the inn and the winter store. After the iron tier: the hall waits for its metal windows (rule 1). |
| 485 (lot 480) | The farm's field, then the farm (trade stage T3a, `town.json` farm) | After the smithy (farm.after_works): the field's tools. The farmer works only the farm order; it is endless (till, thresh, carry, harvest, sow). |
| 486 (lot 481) | Hunter's shop (`works.hunter_shop`, type B) | Tom hires the hunter once it stands (snare line). |
| 487 (lot 482) | Butcher's shop (`works.butcher_shop`, type C) | Tom hires the butcher once it stands; the hunter's catch waits for him. |
| 488 (lot 483) | Baker's shop (`works.baker_shop`, type C) | Bread and pottage for the inn. |
| 489-491 | Drying rack, Smoker, Campfire pot by the butcher's shop (`works.drying_rack`, `smoker`, `butcher_pot`) | Jerky, smoked meat, tallow, candles, sea salt (T4b slice 2). |
| 489 (lot 484) | Tanner's shop (`works.tanner_shop`, type C), then his stations at 490 (`tan_table`, `tan_rack`, `tan_dry`) | Hides pile up from the hunter and the butcher. Unlocks nothing that waits. |
| 491 (lot 486), 495 | Farmhouse (`works.farmhouse`, Shop type B plan, beside the field), then the field's fence and the root cellar (trade stage T3c, `town.json` farm.farmstead) | After the farmer is hired. Their goods' W goes onto his lease. |
| 492 (lot 487) | Barn (`works.barn`, Barn (rustic) 12 x 8 m, beside the field; trade stage T3e) | After the farmhouse stands. Its goods' W goes onto the lease. |
| 498 (lot 493) | Temple (`works.temple`, G6) | Unlocks nothing. Pax lays it only from the hamlet stage (town_temple.gd). |
| 499 (lot 494) | Job board (`works.job_board`, Work Bulletin) | Unlocks no town work (player jobs only). Pax lays it after the pavilion (town_board.gd). |
| 500 and up | Logging and the log haul of each piece | Endless: logging cycles. |
| 590 and up | Drop-off sites before the wagon is planned | Until then nothing loads there. |

A saved town takes the new prios for its open build and lot orders on load (`_works_prio`).

## Worker day cycle

Each worker does this cycle each game day. A game day is 1 real hour.

| Time (game) | Step | Detail |
| --- | --- | --- |
| 6 AM | Wake | At home or at the inn. |
| 6 to 7 AM | Eat | Breakfast at the inn or at home, paid from the wage. No inn yet: at the town fire. |
| 7 AM | Get wages | The manager pays at the start of the shift. No money: the worker stays home. |
| 7 AM | Check tools | Tool rule (next section). |
| 7 AM | Take an order | From the job board. |
| 7 AM onward | Travel | On roads where possible, to the point nearest the work front. Then off the road to the work front. |
| To 6 PM | Work | The job loop for the order, at a medium pace. No wait or rest unless exertion reaches orange: then the worker lies down (R-NPC-EXERTION). |
| 6 PM | Stop | Save the work front. Walk home on the roads. |
| 6 PM to 10 PM | Free time | Dinner, paid from the wage. Sit at the inn or the fire. |
| 10 PM | Sleep |  |

- Days off: 2 in each 7-day week for each worker. The days off are staggered (town.json `stagger_days_off`, `src/stream/town_week.gd`): each worker's week moves by his hire slot, so the town works every day. A new worker works his first 5 days. On his own day off a worker does not work and gets no wage, and his shop does not trade (`ServerTown.trade_closed`). The inn staff, the temple keeper and the guards work every day (`days_off_work`) (R-NPC-TOWN-DAYS-OFF).
- Rain does not stop road or logging work. A storm (thunder) stops it.
- Needs and skills (NPC_NEEDS_PLAN; `npc_needs.gd`, `npc_skills.gd`, data `needs.json`, town.json `npc_skills`): each staff member has food, shelter, company, purpose and money needs (0-100, read for talk and by the decision step `npc_brain.gd`). Free time (N5b, `npc_free_brain.gd`): off shift, in an evening or day-off block, RuleBrain picks company or an early bed from his needs, once a block (rec `brain`); R0 (`town_free_time.gd`, traits) still picks inn or fire for company. Friendships (N7, `npc_friends.gd`): each keeps up to 8 known people (rec `known`: liking, last day met); liking starts from trait likeness, rises 3 a game hour seated at the same place in the same block and 2 a shared meal, falls 1 a day apart (floor 10); 60 or more is a friend: the brain offers a seat beside him, and "How are you?" names him. Skills are player skill records; each work step practises the order kind's skill action for one hand in turn (by the player's day cap), and use alone stops at 24 (R-SKILLS). A speed action (felling, mining) also speeds that hand.
- Building crews (coordinator pick 27 Dec 2026 under Dave's goal "let the town grow, and build the buildings it needs by itself"; Lane A 702c4c02: only the smithy and smelter stood by day 7): once River Rd is done (`BuildOrder.river_done`), Pax lays the ladder's blueprints, and each plan tick `BuildOrder.pick_crews` marks the next ready lot or build orders (`crew_now`: orders before them done, not blocked for goods today) for a crew of `build_crews.crew` (2) at the crew prio with no roads hold: `build_crews.first` (the sawmill) first, then by prio; one crew, two from `build_crews.two_at` (12) staff. The other hands stay on the road.
- Staggered days off (coordinator pick 27 Dec 2026; Lane A 702c4c02: days 5 and 6 stopped the whole town): with `stagger_days_off`, each worker keeps Dave's 5 on and 2 off, his week shifted by his hire slot (`town_week.gd`); the town itself works and pays every day, and a shopkeeper's stall closes on his own days off.
- Exertion (R-NPC-EXERTION, `npc_exertion.gd`): strain moves by the player's rule each frame, unrounded, at `npc_exertion.pace_effort` 0.56 (about 2.8 game h of work to the orange); at the orange the worker lies down, at the green (about 7 real s later) he gets up.
- Hand sawing (`hand_saw.gd`, `works.sawmill.by_hand`): once the yard holds softwood logs and before the sawmill stands, Tom hires the sawyer. Tom buys his saw in person at a vendor's stall on his buy round, with the funds above the tools reserve (a copper saw first, else the cheapest he can pay for; no tool from nothing); with none, he asks for another round every `saw_try_h` game hours. The sawyer takes one softwood log from a yard pile, saws it at the yard bench (Planks by hand: 6 lumber, one saw use) and lays the lumber at the goods end.
- Road rocks (R-NPC-TOWN-ROAD-CLEAR, `town_road_rocks.gd`): a road crew mines each boulder near the lane with its own pickaxe before it works that station; the stones go to the town stores. Farther than `roads.stone_pile_m` (40 m) from the yard they go on a town heap `roads.stone_pile_side_m` (5 m) beside the road, one a piece; once the main roads are done (`_can_build`) one stone haul order (a rocks_only order with `stone_haul`) carries the heaps to the yard; until then builders fetch stone from the nearest heap after the crates and the yard piles (`heap_pos`, `heap_take`; town thread review) (coordinator 27 Dec 2026; Lane A 6908271a: each 20-stone walk took near a game hour, River Rd waited till day 3-4). Each morning Pax looks along `roads.rock_checks` finished pieces; a rock gets a `rocks_only` order. A piece whose cells are not laid out yet ("wait") is asked again every `roads.rock_retry_h` game hours that day.
- The worker never works at night.

## Tool rule

A worker always has two of the main tool for the job. The hotbar counts as the inventory.

| Job | Main tool |
| --- | --- |
| Logging | Axe |
| Road and path | Hoe |
| Building lot, storage yard, drop-off site (earth work) | Shovel (T2) |
| Hauling | No tool. Uses a sleigh or a wagon when the town has one. |
| Mining and quarry | Pickaxe |

**At the start of each shift:**

1. Count the main tools in the inventory. Two or more that are not broken: go to work.
2. Fewer than two: walk to the vendors and the player sales stands in town.
3. Find the highest tier of the main tool for sale. Buy one.
4. Repeat until the worker has two.
5. No tool for sale, or not enough money: take a road or haul order that needs no tool. Tell the manager.

**During work:** tools wear by the normal game rules. When one breaks, the worker uses the second. The worker buys a new one at the next shift start.

- The manager pays for all tools from the town funds.

**Built (stage 6 tool rule, not yet played):**
- A new hire brings two stone axes and two wooden hoes (worker) or two stone pickaxes (miner). Thread pick, open to Dave. Hob sells stone pickaxes and wooden hoes (#2712).
- Each work step takes uses off one tool (`town.json` `tools.uses_a_step`): about 200 axe blows and 300 pickaxe blows a work day. A road or path wears the hoe by the finished station instead (`tools.uses_a_station`, 0.25): the player's hoe road wears 1 every 4 stations (NPC same rules, Dave 23 Dec 2026). A clearing row (the town centre, the yard, a lot, a drop-off site) fells each tree in its way with a player's axe blows: `tools.clear_blows_a_step` (3) blows a step with the axe of the worker whose turn it is, by its class and material, until the tree's blow count (drops.json felling) is reached; each blow wears the axe 1 use (`uses_a_step.clear` is 0). A worker with no axe strikes no blow and the turn goes to the next worker. Limit: the felled tree still lies down at once beside the row, with no fall. The road stations fell their trees with the hoe and no axe, as the player's hoe road does (Dave 18 Nov 2026). A felled tree that lands on an NPC, or a boulder that comes down on one, hurts the NPC as it hurts a player (NPC same rules, Dave 23 Dec 2026): a tree takes `drops.json` felling.crush health; a boulder leaves 1 health crushed or `GLANCE_HP` struck. A boulder that crushes an NPC, or strikes him from a drop of `BoulderFall.GLANCE_FAINT_M` or more, knocks him out as a player's faint (exertion.json faint_s + wake_s, 20 s): he lies where he is, no plan runs and he adds no work (`_at_work`), then he stands (`ServerNpcs.knock_out`). Limits: he is drawn as asleep, so his bed shows under him (npc_view.gd); a goblin is drawn standing; the knock-out is not saved (a restart wakes him). An NPC is never killed (a limit; a crushed player can die). So a logger stands `logging.stand_m` (3 m) off the tree he chops, on the road side: the tree is aimed away from the road, so away from him. A clumsy fall (`drops.json` felling.aim) can still go any way and hit him, as it can hit a player. Building works as a player's hammer: a builder needs a hammer in hand (a hire brings 2 stone hammers; the smith makes copper, then iron ones), and, as a player's hammer on a blueprint, it does not wear there and a better one gives no speed. The miners keep a hammer too, for the days they build. The builders carry the goods in person: for a good in a warehouse crate or on a yard pile they walk there, take a load (`works.<w>.carry`) and walk back, and only then it goes in. Limits: the farmer's beehive site needs no hammer yet (farming row); before the town has a yard (the camp), goods come to the site with no trip. Goods Tom buys for an order wait at the yard's goods end and are fetched the same way; a part made at the site (make_parts) gets its inputs carried in the same way; what is left over when a site stands is carried back to the yard before the order ends. Levelling (the yard, lots, drop-off sites) works as a player's Level stroke: the shovel wears 0.25 an edit (`tools.uses_an_edit`; a player's stroke is up to 4 edits for 1 wear), the soil the cuts dig out is the crew's own and pays for the fills, a patch left low for want of soil goes once to the back of the list (later cuts may pay for it), and the soil left over goes to the yard. A cut gives what a player's cut gives (`_level_cut_item`: sand on sand, gravel, clay, else Soil); what is not soil cannot fill and goes to the yard at the end. A crew short of soil with none of its own walks to the yard's soil (a crate or the goods pile), carries a load back (`yard.soil_carry`) and fills on. At 0 uses the tool breaks. A worker's own stone tool takes its recipe's goods (stone, sticks, twine twisted from plant fibre) off the yard and the piles by the fire; short of one, he makes none and first gathers it by hand round the centre (`own_fetch`), then makes the tool (NPC same rules, Dave 23 Dec 2026: no free materials). Limit: he takes the goods from afar and makes the tool at once. The town's tool and weapon store lies at the smith's forge (`t.blacksmith.at`), where he lays what he makes and mends. A worker takes a tool from it, and hands in a worn one, only at the forge (`tools.store_reach_m` 3 m): at the pay he gets `store_due` and walks there before work; a guard fetches the smith's weapon the same way. A weapon Tom buys a guard at the stalls waits at the yard's goods end (`t.guard_buys`) with his other buys; the guard walks there on duty and takes it (he gives up for the day after `tools.store_walk_s`); the smith makes him only a better one. Limits: what they carry is not drawn; Tom's buys reach the yard as he buys them (as for all his buys); before the town has a yard, the bought weapon still goes to the guard from afar.
- At the wage pay the manager buys the missing tools: the highest tier on a trader's shelf that the funds pay for. The town log records each buy.
- Workers make their own stone tools (Dave 20 Dec 2026). Tom never buys a stone tool. No better tool for sale, or not enough money: the worker makes a stone axe, wooden hoe or stone pickaxe by its recipe from the yard's goods and the piles by the fire. Short of a good, he makes none and gathers it by hand first (NPC same rules, Dave 23 Dec 2026).
- A worker with no tool for his job makes his own stone tool at once, not at the next dawn (Dave 21 Dec 2026).
- Workers hold their tool in the right hand while they have an order (Dave 21 Dec 2026): a logger the axe, a miner the pickaxe (the shovel in a dig pit, the hoe on his mine's road), a yard or lot worker the shovel (T2). On a road or path the first worker holds the wooden hoe and the others the axe (thread pick). The tool goes to clients in the NPC roster (row items 5 and 6).
- Storage yard site (Dave 21 Dec 2026 play test: the yard leveller dug "a giant hole" on a slope by the river). Dave's rule stays: at the town's edge, toward the mountains. Pax tries the mountain heading at the edge, then 22.5 and 45 degrees each way, then the same 20 m and 40 m further in. He takes the first spot with no patch in water and at most `yard.max_spread_m` (2 m) between its highest and lowest patch. If no spot is that flat, he takes the flattest dry spot. A levelled patch never goes more than `yard.max_cut_m` (1.5 m) above or below its ground.
- Roads first (Dave 21 Dec 2026): "the roads keep us from getting lost and allow us to shape and design the town." While any road or path order is not done, the orders in `roads_first` wait: yard, lot, build, log and mine. Workers who hold one of them put it down and take a road.
- Once the roads are done (Dave 21 Dec 2026): the loggers start cutting, the miners start a mine, and the builders set up the storage yard. Pax lays the building blueprints once the roads are done (before: once the yard was done). The builders work on a blueprint when the town has its material.
- First days (Dave 21 Dec 2026; thread plan posted to him). Every morning the "tools" order takes all hands, Tom and Pax too. The crew gathers sticks, plant fibre (twisted into twine) and loose stones at the founding stone, makes 3 stone pickaxes for itself, then makes stone axes and stone pickaxes. Tom sells each one at once to the tool vendors (`startup.buyers`). When no vendor buys either tool, the order is done for the day. Then the centre paths, the clearing of a 40 m circle round the founding stone (`startup.clear_m`) and the haul of its logs to the yard, then the main roads. Thread picks: the gathering is work at a spot 10 m from the stone; no plant or stone leaves the ground; the stock is a count ("kit").
- Staff talk (Dave 21 Dec 2026: "Hello Friend", simple scripts for their roles): each staff NPC gets its role's talk from `data/npcs/town_talk.json` (a greeting, "What do you do here?", "Any advice?"). The words are the thread's, open to Dave.
- Town camp (Dave 21 Dec 2026). Pax lays a campfire at the centre point and 4 Log benches round it. One build order fills them; it comes before the tools and does not wait for the roads. The camp gathers its stone (`camp.gather`). Beds (Dave 21 Dec 2026: "yes make a real bedroll item"): each staff member brings his own Bedroll (the game's item; thread pick). The first night he lays it out at his spot on the 12-spot ring and sleeps on it. Off-duty guards camp too. The workers keep the fire fed with yard logs (else sticks) for about two game days (`camp.keep_s`). The pavilion goes over the fire (it needs a tall roof). The founding stone goes beside the pavilion later. When the inn stands, each staff member rolls up his bedroll before he goes to the inn.
- Town fisher (trades T6, Town_Trades_Design.md s8 "Fisher"; not yet played; Tobin moves in at the trades' T2). Pax finds up to 4 trap spots in the fresh water River Rd leads to, 0.4 to 2.5 m deep, 6 m apart, each with a dry shore spot. On shift the fisher walks to the yard for a Primitive fish trap's sticks and twine (or plant fibre), makes it at a bench (fisher.make_s), then walks to the shore and sets it (the player's placing rules; a spot the placing refuses is dropped). Each morning he walks to each trap and takes the catch out. At the yard he puts down the catch; with a town smoker (laid with the shop's shed) he keeps the fish, takes a sea salt for each, smokes them there and brings the smoked fish back. The town keeps its fish, smoked fish, salt and tannin bark from Tom's sale (`fisher.keep`). A trap that is gone is set again. Thread picks: the numbers, the bench and smoke times (fisher.make_s, smoke_s), no bait, a fish's own weight is not kept on the piles. Town logging already keeps a felled oak's tannin bark: the cleanup carries it to the yard.
- Inn rows from the trades (T5, Town_Trades_Design.md 7.2; not yet played). Once a game hour each inn row (`inn_staff.rows`) checks its source: the town has staff of its trade and the larder (yard piles, warehouse crates) holds one batch; a fire row also needs fuel. In an hour when an innkeeper is on shift in the inn, the row gets 2 batches due (`feed_inn_rows`). No inn row refills from nothing (NPC same rules item 9, 24 Dec 2026). He cooks them in person (Dave's rule: NPCs act in person; `_inn_cook_plan`): he walks to the row's station in the inn's kitchen (the food preparation table, or the fireplace with its cooking crane), takes the needs from the town's stock and, at the fire, the fuel (one yard log fuels 4 batches, else one spare stick a batch), works the player recipe's craft time on the game clock (craft_s x 24 game s) and puts the batch on his shelf. Without a source, fuel or a cook the row gets nothing. Once a game day at the start of his shift the innkeeper also stocks the shelf in person (`town_restock.gd`): yard goods above `trades.shelf_keep` (piles and crates together) he carries in from the yard's piles, else from each good's crate in the warehouse; a row the town has no maker for and no stock of (cheese, or a dish whose trade is not in town) he buys at the cheapest outside seller's stall in reach, from the inn's purse, in the work hours of a work day (the stalls are open then; the night innkeeper only carries in yard goods). Milk has no seller, so its row stays empty. A vendor who moved into the town does the same for her shop. He buys only from Tom's outside sellers (`sell_to`), not farther than his walk's give-up time covers, and only a lot that fits the shelf and his purse; what does not fit the shelf he keeps for the next load. The inn's shelf starts empty. Limits: the load is not drawn; players' sales stalls are not visited; the shop purse's coin floor still refills coin from nothing; flour, salt and cheese have no outside seller once Marga moves in, so Tom's flour buy (`bake_buy`) and those shelf rows run dry when the town has no seed bundles or dairy. Juice: gatherer, preparation table; tea: gatherer, fire; roast and stew: butcher; pottage, bread, pie: baker; fish stew: fisher (all fire). Thread picks, open to Dave: the innkeeper cooks (T2 and T4 can move the cooking to the trades), the inn fireplace also bakes the bread and the pie, the fuel numbers, water is free, the walk to the yard is not drawn, no money moves. These rows, and the moved vendors' shelves, are not under R-TRADE-SHELF-MIN's daily refill (that is for the travelling vendors).
- Nights before the inn stands (Dave 21 Dec 2026: "they just vanished"): the staff walk to their camp beds in a ring 8 m round the town fire (`day.camp_ring_m`) and sleep there. Once the inn stands they go to the inn. Each sleeps in his own bed of the inn plan (by slot; the 3 ground-floor beds first), off-duty guards too. Inside the inn's foundations they walk on its floor (`inn_staff.floor_dy`). For a bed upstairs they walk to the stairs, up the 4 m run (the floor rises under them), to the bed on the upper floor (`inn_staff.upper_dy`), and sleep there in sight. In the morning they come down the stairs first. Before, they were away where they stood.
- Work shift (Dave 21 Dec 2026): from 1 hour after sunrise to 1 hour before sunset (`work_sun_margin_h`), so it follows the seasons. Pace (Dave 26 Dec 2026: "they pause a lot and stand around a lot"; NPC_NEEDS_PLAN 3.13, thread picks): steps a game hour log 12, road and path 80, build 60, saw 30, smith 12, tools 12; a worker at his spot plays his tool's work clip (npc_view.gd WORK_CLIPS); a trip keeps the part step (acc fmod 1). Exertion (Dave 26 Dec 2026: "workers should not be waiting unless their exertion is in the orange then they should laydown. they should also work at a medium pace to not over exert too fast."): a hand at his spot builds strain by the player's rule (`data/items/exertion.json`) at `npc_exertion.pace_effort` 0.75; at `over_on` (orange bar) he lies down where he is and is no hand; he gets up at `up_at` (green bar) (`src/stream/npc_exertion.gd`; thread picks: pace, up at green). Day-2 smithy crew (Dave 26 Dec 2026 target; thread pick inside the one-road rule): the yard smithy and its smelter (`works.<w>.early`) take up to `crew` (2) workers ahead of the roads at `crew_prio` 50 (`src/stream/build_order.gd` crew_wants); they do not wait for the yard road; their loose stone is gathered by hand round their own site into the site stock (Lane A 8cc822eb: the fire 180 m off), Tom's buy is due again the day Pax lays one (`BuildOrder.buy_now`), and until the yard is done Tom's buys go to the site. Tom's walk to the yard for the day's lot gives up after `startup.yard_walk_h` (2 game hours; Lane A 2ac87e11: 1 hour was too short on the roads) and he goes on to the stalls without it (Lane A 739f1cb2, 268b151c: every round sold only at 09:00 the next morning). An early yard works gets its pad after its build (`BuildOrder.yard_pad`: box `works.<w>.box_m`, default 3 x 3 m half sizes; the buffer round the box (the one levelling rule, never refused here) is levelled from the box's mean height once the build is done; Lane A d823b135: the pad first took the crew of 2 until day 4). The pad waits for River Rd; then `works.<w>.pad_crew` hands (default 1) take it at the crew prio, so it is levelled by day 3-4 (coordinator 27 Dec 2026; Lane A 79f53d48: one hand on the pad from day 1 cost the roads). The smithy's box is 5.5 x 5.5 m half sizes so that it holds the smelter (3.5 m beside it): the buffer runs round both. Breakfast is the hour before the shift; dinner is `day.dinner_h` (1) hour after it. The evening (G3 plan E1, Dave 22 Dec 2026: "people come out for an hour or two at night then home to bed"): seated at the nearest free inn seat, a staff member stays the meal plus 0 to 2 hours by sociability, with one drink, then goes home (`evening`, `src/stream/town_evening.gd`).
- Pay by output (Dave 20 Dec 2026). Workers and miners get a base wage of 21 copper a day: the two meals (16) and a bed at the inn (5, TOWN_ECONOMY.md; Dave 20 Dec 2026: "enough to buy two meals a day, afford accommodations for the evening and put a little money in their pocket"). Once the inn stands the bed money goes back to the town funds. The output bonus is the pocket money. They also get 4 copper for a work day at stone-tool pace, more with better tools: each tool tier over 2 adds 25% pace. The average day stays near the 20 copper wage.
- Workers buy their own tools from their savings; the town never buys them. The smithy store still comes first. With savings, one buy a pay: the best tool for sale in place of a stone tool, then (miners) the next backpack (`carry_bonus_kg`), then a handcart from the town (120 copper, +120 kg). A bigger load means fewer trips to the yard, so more output and more pay.
- Output pay is set by the town's own measure (Lane A #2730: a rate from the full work day paid about 1 copper in 4, because walking, meals and deliveries take much of the day). The town counts each order kind's real steps a stone-pace worker-day and pays 4 copper for that. Each pay moves the measure 30% toward the last day. Until measured: a quarter of the full day's steps.
- Pay ledger (Dave 20 Dec 2026): the admin town report (Ctrl+Shift+T at the town) has a row a worker a day for the last 3 days: Day (game days since the world began), Worker, Value of resources (items.json value of the logs and stone he brought in, or of the goods he built in), Salary (base wage), Bonus (output pay). No total column.
- The town notice (town founding review F3, `src/stream/town_notice.gd`, not yet played): one short text every player can read: the town's name and stage, the building going up now (pieces built of all) and the next one (else the first order), what the next stage needs, and Tom's last callback (today or yesterday). No funds, no ledger. Pax answers "What is the town working on?" with it; Tom offers it after "What does the town need?", as he does "How is <town> doing?" in debt (his first page is at the client's 9 choices); the job board's Notices page shows it after the news. Thread pick, open to Dave: the board's page, not E on the founding stone (no client change yet). Plan: TOWN_NOTICE_F3_PLAN.md in the project design folder.
- Tom's books for an admin (Dave 24 Dec 2026: "as an admin when I talk to Tom the town manager he should give me the option to look at the town ledger. and the town work list"; `src/stream/town_admin_talk.gd`, not yet played): Tom's first talk page has "Show me the town books.", then "The town ledger." (funds, pay ledger newest day first, trades ledger sums) and "The work list." (every order not done, low prio first, with its state, hands and needs; done orders counted). Only for an admin key (dialogue condition `admin`), 8 rows a page, "Next page." wraps. Thread picks, open to Dave: 8 rows a page; done orders not listed. Plan: TOM_LEDGER_WORKLIST_PLAN.md in the project design folder.
- Thread picks, open to Dave (`town.json` `pay`): the rates, the 25% pace a tier, the cart price. Clothing gives no carry in the game's data, so workers do not buy it yet. The backpack and cart are not drawn on the worker.
- Tom sells to the vendor with the most coin first. When that vendor is out of coin or at his day's limit, Tom sells the rest to the next vendor (Dave 20 Dec 2026).
- Not yet: the walk to the vendors, player sales stands, tool skill.

**Built (T2 tool making, 22 Dec 2026, not yet played):**
- Shovels. Lot, yard and drop-off work wears the shovel (`tools.main`). A new hire brings two wooden shovels. A worker from an older save makes his own at the next job or pay.
- The smith makes the axe, pickaxe, hoe and shovel (`works.blacksmith.tools`, copper). The pick is bronze first (`works.blacksmith.tools_better`, from his own bronze): iron ore needs a bronze or better pick, for NPCs as for players (Dave 23 Dec 2026). The smith makes and mends tools only from the town's own metal: the miners' copper and tin ore, smelted at the town smelter. Tom buys none for tools. Until there is enough, the workers make their own stone tools (Dave 23 Dec 2026). The sickle is set there too; he makes it once an order uses it. With the Improved smithy he makes the iron tier first (`works.blacksmithy.tools`). Tom buys the inputs for the best tier only. A lower tier is made from what is on hand.
- His inputs come from his order's stock, then the warehouse crates, then the yard piles (`_yard_take`).
- Mending (R-ITEM-COPPER-TOOLS). At the pay a worker hands in his most worn tool that has repair costs, at or under 25% of its durability (`tools.repair_at`). He keeps one to work with. The smith mends it before he makes new tools: the items.json repair cost (1 copper ingot and a stick he gathers himself), full uses, into the tool store. Iron tools need the Improved smithy (`tools.repair_works`). Stone and wooden tools are never mended.
- The farmer's sickle reaps grain (tools.main "reap", trade stage T3a). The town gatherer uses it too ("forage").
- NPC same rules for the farm (Dave 23 Dec 2026): the farmer sows and harvests only within a player's dig reach (`farm.reach_m` 4.5 m) of where he stands, then walks on. A block till wears the hoe once and a harvest step wears the sickle or scythe once (a player's till and swath swing); `uses_a_step.farm` is 0. The harvest gives worms as a player's does. He builds his beehives with a hammer in hand and fetches their lumber in person. Open: the smoker's plant fibre and the smoker's make still take from the town's stock from afar.

## Logging on Mountain Rd

Logging starts nearest to town and moves toward the mountains. Workers clear strips on both sides of Mountain Rd.

**Felling (NPC same rules, Dave 23 Dec 2026):** the logger chops with his own axe by the player's rules: the same blows for the trunk (drops.json `felling`), and the same work per blow by axe material (`wood_tools.speed`: stone and copper 1, bronze 1.5, iron 2, steel 2.5). One town step is `logging.blows_a_step` (3) blows. The tree then falls as a player's does: its stump stays (the section's cleanup takes it out), it falls the way the logger aims it (away from the road, off by his skill, pushed by the wind; thread pick: a journeyman's skill 0.5), and it comes down in logs that hurt what they land on and roll. The crew takes the logs once they have landed.

**Trees that workers cut:** all trees that do not give fruit or food and are not magical. Workers never cut a fruit tree, a nut tree, a magical tree, a camp tree or a player's tree.

**Strips:** the road is divided into sections of 20 m. Each section has a strip on the left and a strip on the right. A strip goes out from the road until it reaches water or sand.

**Tree selection (each tree):**

1. Start at the section nearest to town that is not complete.
2. In that section, find the tree that can be cut and is nearest to the road.
3. Of two trees at the same distance, select the one nearer to town.
4. Walk to the tree. Fell it, so that it falls away from the road.
5. Cut the trunk into logs.
6. Carry the logs to the roadside pile of that section (next section).
7. Repeat from step 2. When the section has no tree left that can be cut, the section is complete. Go to step 1.

- Workers on the left and right strips work the same section at the same time when there are two loggers.
- A logging order ends at the first mine or quarry site, or at the 1,500 m reserve edge.
- The work front (section and side) is saved at 6 PM. The next day the worker travels on the road to it.

**Section routine (Dave 21 Dec 2026, built in the job routines PR, not yet played):** a section is one log order (one 25 m road piece, both sides).

1. Fell every tree the loggers may cut.
2. Take out the stumps. A town felling takes the stump out with the tree; a stump a player left is broken up.
3. Pick up the crown and stump pieces (branches, sticks, seeds, leaves). Carry them to the yard's goods piles. Keep the tree seeds.
4. Plant the seeds on a 4 m grid round the spots where the trees stood, 6 m or more from the road (`logging.plant_grid_m`, `plant_off_road_m`). Carry the seeds left over to the yard.
5. The section rests for `logging.regrow_days` (6, the time a sapling needs to grow). Then it opens again, with its haul order, and the loggers recut it, the grown planted trees too.
6. With no section left to work, Pax gives the loggers the next main road (Mountain Rd, then the others in their order).

- Thread picks, open to Dave: the grid spots, the rest time, and the order of the next roads.

## Mining on Mountain Rd

Three miners work up Mountain Rd with pickaxes. They mine every rock they find along the way and bring the goods back to town.

**Goods:** stone, flint, copper ore, iron ore and tin ore.

**Miner loop:**

1. Start at the work front: the point on Mountain Rd where mining stopped.
2. Find the nearest rock, boulder or outcrop within 30 m of the road that is not mined out.
3. Walk to it and mine it with the pickaxe until it is gone or the pack is full.
4. Repeat from step 2 until the pack is full.
5. Walk back to town on Mountain Rd.
6. Put the goods on the work yard piles: one pile for each kind of good.
7. Walk back to the work front and start again.

- Miners move up the road from town toward the mountains, the same as the loggers.
- At the mountains, the miners work the first mine or quarry site.
- At 6 PM a miner with goods in the pack brings them back to the yard before going home.
- Assumption: 30 m from the road is a first pick.

**Built (PR #2704, not yet played):**

- The manager hires the 3 miners when the yard is level. A town with no road to the mountains hires no miners.
- There is one mine order for each Mountain Rd piece, after that road piece and the yard. The piece nearest the town comes first. Only miners take mine orders.
- A miner takes 2 stones from the nearest rock within 30 m for each step. An ore rock gives its ore by its grade. Flint comes by the boulders.json chance.
- The pack holds 20. The miner carries it to the goods piles at the near end of the yard: one pile for each kind of good.
- The manager sells up to 60 goods a day, in addition to the logs.
- Vendor coin floor (next PR): the purse cap is a floor; coin over it stays.
- Not yet: skills and the ore tool limits; plain rocks give no trace ore; rocks are only laid out near players, so a miner far from all players waits.

**Mining areas (Dave 21 Dec 2026, cmsg_01CXrz1MQazDDtx9aw4upYFpFwQt4Pe5sBW98nS5tfkMZs: "clear all the bowlers in one area and put them into a stockpile... continue the road further in towards the mountains or up the hillside as long as it's traversable by wagon then they can go to the next set of boulders... It should be very systematic"; not yet played):**

1. An area is `mining.area_pieces` (8) road pieces, about 200 m (thread pick).
2. The miners clear every boulder within 30 m of each road piece of the area. Each full pack goes to the area's drop-off site (below), or to the yard while the town has no wagon.
3. When the whole area is cleared and it gave rock, the road goes on `mining.extend_pieces` (8) pieces toward the mountains. Each step takes the most uphill way that a wagon can climb (no steeper than 1 in `roads.max_slope_in`) and is dry. The new pieces get their road, logging, haul, drop-off site and mine orders. The new pieces are spurs: the town's other orders do not wait for them (the miners keep to the old areas), and each new mine and drop order waits for its own piece. Their low prio still sends the workers to them first.
4. The road ends when an area gave no rock, the ground is too steep or wet for a wagon, or after `mining.max_areas` (6) areas.

- Rule: no digging (a mine shaft) starts in an area before all its boulders are cleared. Town digging is not built yet.
- Removed 21 Dec 2026: the "landing" orders (30 x 20 m, trees cleared, levelled, one each area). Dave made no landing rule; an earlier code comment quoted him wrongly.

**Staging: the yard and the drop-off sites (Dave 21 Dec 2026, project chat 17:27-17:46Z; design agreed with the coordinator; not yet played):**

1. Town storage yard: temporary, until the warehouse stands. 50 x 50 m (`yard.length_m`, `width_m`) at the town edge toward the mountains, on Mountain Rd, on the flattest dry ground. The workers clear its trees. They do not level it. They smooth only the one-way wagon loop round its middle (`yard.loop_r` 14 m), each 4 m patch toward the mean of its own and its two neighbours' ground.
2. Yard areas: the log piles along the far end, one pile for each log kind; hardwood from one side, softwood from the other. The goods piles (stone, ore, flint, other goods) along the near end. The wagon unloads on its loop at the goods side.
3. Drop-off sites (`drops`): one for each mining area, on the first level, dry spot beside the road (town end first, either side). Level: no more than `flat_m` (1.5 m) between the highest and lowest ground over the loop. A slope gets no site; its miners carry their packs (on foot, or with their hand cart) to the nearest site.
4. A site is a one-way wagon loop (`loop_r` 12 m), `off_road_m` (4 m) clear of the road, with 2 loading spots on its far side, the goods piles inside the loop by them (one pile a kind), and a waiting place on the road shoulder before the way in. The workers clear its trees and smooth only its track.
   - Order (Lane A #2761 seeded run, thread pick): once the wagon is planned, each site's order comes right after the wagon's build order and before the town buildings and the logging. The miners pile only at a site whose loop is made: their area's, else the nearest made one, else the yard.
5. Loading (Dave: "its ok to have 100% stone as long as the next is 100% copper then iron, then tin, etc. if there is not enough of one thing then they must fill it up with another. the wagon must always be empty when arriving and full when leaving"; "the driver doesn't know how much they will have so he would show up and wait"): the driver goes to the site with the most kilograms (else the site of the first open mine order). He loads one material a load in the order of `works.wagon.rotation` (stone, copper ore, iron ore, tin ore, misc), starting after the last load's first material, and fills up with the next ones. He leaves only when full (less than `full_share` of `load_kg` left), or when no open mine order feeds the site.
6. Many wagons: a wagon holds a loading spot before it drives in; with both held, it waits on the shoulder.
   One-way loops: at the yard and at each drop-off site, the wagon drives in at the ring point nearest it, round the loop counter-clockwise (`works.wagon.loop_step_m` a waypoint) to its spot, and on round until it faces its next goal. It never crosses a loop or its piles.
- Thread picks (coordinator, open to Dave): loop radii, 2 spots, the material order, flat 1.5 m, area 8 pieces.
7. Traffic: a wagon keeps `works.wagon.gap_m` (8 m) from any wagon ahead on its way. A full wagon has the right of way; between two alike, the lower id goes first.
8. Logs: the loggers' roadside piles (Dave 19 Dec 2026) stay their drop-off. A loaded sleigh or wagon turns round at the nearest made drop-off site loop within `hauling.turn_m` (150 m), not on the road, then goes to the yard.
- Not built yet: the yard closing (wagons move its stock into the warehouse), when the warehouse exists.
- Gathered goods lie on the ground as real piles (Dave 25 Dec 2026: "I can see it in the town inventory but I cant see it on the ground"). Every gathered good (sticks, plant fibre, straw, the forage foods) has an items.json `pile` look, so a stack of 6 or more draws as a pile, not as one item.
- Town stores are the town's (Dave 22 Dec 2026: "players may not take stuff from town stores. they may talk to The warehouse manager if they want to buy stuff"; "he will have a complete list of whats in the warehouse with prices"). 30 Dec 2026 (R-NPC-TOWN-STORES): goods are the town's only in its store place (the centre circle, the log lot, the yard; `town_zones.store_at`): there E on a town pile (its "by" a town id) gets nothing; a town-tagged pile outside it is loose goods anyone may take. A town's crate or chest opens only to its crew. A player's log or drop on a town pile leaves the pile the town's. The Store Master's "What do you have for sale?" opens a shop window of every good in the crates, on the yard's goods piles and on the camp piles (not logs), at the trader price with no supply factor; the coin goes into the funds. Thread pick, open to Dave: he sells only what is over the town's keep (`keep_ore`, and at least `works.warehouse.sell_keep` 50 of every good), so a buy never stops the town's own work. Crafting, building, repair, heap gathering, chopping, planting and tame-animal dragging never take a town pile.

## Ore veins: finds and the mine choice (stage 1)

Dave approved the ore vein plan, stage 1, on 21 Dec 2026 (cmsg_01CXrz1MQazDDtx9aw4upYFpP4CwxPEE2ZRFWg4YJ6vePg). Plan: `/mnt/project-files/mine-standards/Ore_Vein_Plan_v1.md`, sections 5 and 6. Not yet played.

1. Miners clear boulders as before. Each ore rock that a miner breaks is counted by its ore (town data `ore_rocks`).
2. A miner who breaks a rock within `veins.find_m` (15 m) of a source vein's line finds that vein. The town keeps the find: metal, the spot on the vein line, distance from the flag, day, miner. The town log and the town report (Ctrl+Shift+T) list it.
3. Each pay day, Tom checks each metal. A metal is short on a day when the yard and the ore Tom bought for the smith hold less than the smith needs.
4. Tom mines a find only when its metal was short `veins.short_days` (3) days in a row, the funds pay the miners `veins.pay_days` (5) days, and no other mine is being opened. He takes the nearest such find.
5. Mine kind: an adit when the ground rises more than `veins.adit_rise_m` (3 m) over the vein's first `veins.rise_look_m` (40 m). Else a small pit along its line.
6. A chosen vein shows on a player's map (a mine mark, two crossed picks) only when that player surveys within the map's `marks_radius_m` of it (Dave: "a vein shows on a player's map only after the player visits the town mine").
- Stage 2 (below) builds the adit mine. Hidden veins and surface signs are stage 3. Deposits and pits are stage 4.
- Numbers are the plan's picks, open to Dave.

## Ore veins: the town's adit mine (stage 2)

Plan: `/mnt/project-files/mine-standards/Ore_Vein_Stage2_Plan.md` (Dave's approval of stages 1 to 4, 21 Dec 2026). Not yet played. Numbers in `town.json` "mine" are the thread's picks, open to Dave.

1. Tom chooses only a vein the town can work: an adit (`veins.kinds_built`; pits wait for stage 4), within `veins.day_mine_m` (800 m) of a finished road (a day mine), and a miner's pick takes its ore (iron needs bronze or better).
2. Pax lays the mine out once:
   - The entry is the first point along the vein with no water within `mine.water_clear_m` (12 m).
   - The first Mine shaft section's floor is `mine.mouth_cut_m` (1 m) under the ground. Each next section aims its floor `mine.vein_floor_m` (1.2 m) under the vein line. The slope is at most `mine.ramp_deg` (25 degrees) and turns at most 5 degrees a section.
   - The tunnel stops at `mine.air_m` (60 m: the air limit, no second adit yet), at the vein's end, at water near or under sea level.
   - A road from the nearest finished road to `mine.road_off_m` before the mouth, and a drop-off site by that road. The road is a spur: one lane (`mine.road_lanes_m`), pieces of at most `roads.step_m`, each after the one before it. So one worker builds it, and the other work of the town does not wait for it (roads first counts no spur). Lane A #2768: one 630 m piece, two lanes, held all town work for about 36 game days.
   - The far-front camp (mine standards v1.4: camp mines travel only before and after the work week). At the shift end, a worker or miner whose front is more than `front_camp.far_m` (300 m) from the founding stone keeps a camp `ring_m` off it (rec `camp_at`). He eats and sleeps there while the next shift is on a work day. On the last evening of the week he walks home; on the first morning he walks out. Lane A #2768 pit run: a front 450 m out took longer to walk to than the shift lasted. Thread picks, open to Dave: 300 m; no fire or bedroll item yet (he sleeps in the open).
   - One "shaft" order a section, for the miners. Each waits for the road and the section before it.
3. On a section the miner lays the Mine shaft blueprint, walks to the yard for its timbers (`mine.carry` a trip), puts them in, then digs the section's grid. Each dig gives copper, tin or iron ore where it cuts the vein and the pick takes it, else stone in rock. Full packs go to the drop-off site or the yard.
4. The dug length joins the town's tunnel. NPCs walk on the tunnel floor (`tunnel_floor`). The mouth blends from the ground over `mine.mouth_ramp_m`.
5. After the last section, or when a section is refused, the mine closes. The find is "mined". The miners go back to the boulders.
- Shortcut: a walker on the hill above a tunnel walks round its strip (the floor goes by x and z only).

## Ore veins: the town's pit over a deposit (stage 4)

Plan: `/mnt/project-files/mine-standards/Ore_Vein_Stage4_Plan.md`. Not yet played. Numbers in `town.json` "pit" are the thread's picks, open to Dave.

1. Miners find deposits as they find veins (kind "deposit"). A deposit is mined as a pit. A vein under flat ground is not mined yet (`veins.vein_pits` false).
2. Pax lays the pit out once: a rectangle `pit.margin_m` round the oval, down to the deposit's bottom (at most `pit.max_depth_m` 12 m). The walls slope at `pit.wall_slope` (0.8). One short end is the handcarts' ramp at `pit.ramp_slope` (1 in 3). A road to the ramp's top and a drop-off site by it.
3. One "pit" order a layer of `pit.layer_m` (2 m). The miners dig the layer's grid. Ore comes from the deposit (the pick must take it), stone from rock, nothing from soil. Full packs go to the drop-off site or the yard.
4. NPCs walk the pit's sloped walls and the dug layers (`tunnel_floor`).
5. All deposit pits are small: no wagon road into the pit yet (thread pick, open to Dave).

## The town's gatherer, his handcart and the larder

Dave, 22 Dec 2026: "everything required to make the town run itself and grow and to build an economy must get built." And: "gatherers probably use hand wagons to walk around and gather up sticks, rocks, ores, reeds, grasses, fibers, seeds etc. everything on the ground that is useful." Before this, the town bought every meal from Marga.

1. Foragers first (Dave 24 Dec 2026, TOWN_PLAN_REVIEW.md problem 9): once Pax sets the centre, Tom hires `forage.day1` (2) gatherers (staff role gatherer, worker pay), with no coin check. Their order ("forage") stays on the board. Before the yard is done they gather food only and lay it on the camp larder: piles on an arc `forage.larder_m` (10 m) from the founding stone, on the side away from the hall and the well, `forage.larder_gap_m` (2 m) apart. Staff meals take the camp piles first, then the yard larder. When the yard is done, the order moves to the yard and the steps below apply. The handcart waits for the done yard.
2. Pax lays the Handcart blueprint in the yard (works.handcart). The workers build it like the wagon. It then follows the gatherer (no horse).
3. On shift he walks out from the yard (food forage.gather_m 150 m, the rest loose_m 60 m) to the nearest thing of each kind in turn (forage.kinds): food plants in season, loose sticks and stones, fibre plants, straw plants (tall grass, heather, reeds).
4. Food: a plant that gives a food on forage.foods, picked as a player picks it. A harvest plant (berries, wild roots and greens, herbs, mushrooms) stays, bare until its season changes. A fruit tree (apples) gives its ripe fruit, per_pick (5) a pick, from the tree in person; it is never felled, and it is bare once its fruit is gone. A plant's own yield by hand (wild garlic leaves) pulls the plant up and gives the drops.json plant_yield count (the middle of the range, no skill). Sticks and stones: only the world's loose scatter, never a player's drop or pile.
5. He picks on within near_m of him until the load is full: cart_kg (120) with the handcart, carry_kg (20) in his arms before it stands. Then he lays it all on the yard's goods piles. The food piles are the larder.
6. Tom sells only the food over larder_keep (200) a pile. Other goods sell as before.
7. At the wage pay each staff member eats meal_items (4) larder items for the day's two meals. The meal copper then goes to the town funds, all but buy_share (20%), which still goes to Marga. An empty larder: all to Marga, as before.
8. Nothing near the yard: he works at the yard until the next day.
9. Not yet: loose ore (ore lies in rocks: the miners' work) and seeds. Plants come from flora chunks already made near players; far from players he finds none.
10. Thread picks, open to Dave: the kinds, the food list, the numbers, raw food as meals (no cook yet). The Gatherer trade of the trades design builds on this; the baker and the inn kitchen take from the same larder.

## Dig pits: clay, dirt, worms and beach sand

Dave, 22 Dec 2026 (R-RES-TOWN-DIG-PITS): "the miners can always start a simple open pit mine to gather clay, and rocks and dirt and worms. they can also establish a place to dig on the beach for sand. if needed."

1. Once a game day, at the wage pay, Pax looks at each kind in town.json "dig_pits" (clay, sand).
2. He lays a pit of that kind only when a miner is on the staff, no pit of that kind is open, and the yard holds fewer than "keep" of it.
3. Spot: the first ring point round the yard (sand: round the sea place, then the fresh water, first) on that kind's own ground. Clay ground first, then loam, forest humus, silt or alluvium (clay lies under them). The whole outline with its ramp is dry, off the roads, the yard and the building lots, and apart from other pits. No building lot is laid over a pit later. A tile not in memory is skipped that day.
4. The pit is the ore pit (stage 4) at a small size: clay 8 x 6 m, 3 m deep in two layers; sand 6 x 4 m, 1 m deep. It gets a road and a drop-off site when it is away from a road.
5. Each dig gives the player's shovel yield of that ground (digging.json yield, under and finds), 3 shovel digs a sphere: soil, clay, a worm now and then; stone deeper down; sand on the beach.
6. The miners carry the goods to the yard like the ore. Sand is no longer a free good. While a pit is open the town makes that good, so Tom buys only buy_share (20%) from outside sellers.
7. The miners dig a pit with a shovel in hand, 3 shovel digs a sphere, the shovel worn once a dig, as a player's (NPC same rules, Dave 23 Dec 2026). They lay their mine's road with a hoe, as a player.
8. With no sandy ground by the sea, the fresh water or the yard, the town has no sand: mortar and glass sites wait (left out) until it has some. No trader sells sand.
9. Thread picks, open to Dave: sizes, keep, 3 digs a sphere.

## Log piles and pickup

Workers put the logs in long piles beside Mountain Rd. Anyone with a wagon and horse, or a sleigh, can pick them up later.

- Each 20 m road section has one roadside pile on each side, 2 m out from the road edge.
- A pile grows along the road (the current log run: 5, 4, 3, 2, 1, then columns of 5).
- A pile keeps one log type. A second type starts a second pile beside it.
- The piles belong to the town. Open question: a player takes logs from a town pile free, or pays the town the vendor price.
- The town's haulers move logs from the roadside piles to the storage yard when the town has a wagon or sleigh. The workers make the log sleigh from the player's cost: 4 town logs plus `hauling.sleigh_goods` (12 sticks, 8 twine) off the yard and the piles by the fire, twine twisted from plant fibre. Short of a good, it waits (NPC same rules, Dave 23 Dec 2026).

**Built (stage 7 hauling, not yet played):**
- Once the yard is ready, Pax puts one haul order on each logging piece. It starts after that piece's logging.
- The workers make one log sleigh from 4 of the town's logs. It also takes the player's 12 sticks and 8 twine (hauling.sleigh_goods; NPC same rules, Dave 23 Dec 2026). No trader sells a sleigh.
- One worker drags each sleigh. The worker loads 7 logs (a log sleigh holds 7) off the roadside piles and lays them on the yard's piles.
- Not yet: the sleigh is not drawn; the logs move with the worker. No wagon or horse.
- The manager sells logs from the storage yard to the vendors (as now: up to 20 a day).

## Money

For the numbers (meal price, wages, tool prices, start funds, town margin), see [Town economy](TOWN_ECONOMY.md).

The town funds pay for all town work. The manager keeps the funds.

| Flow | Amount | Detail |
| --- | --- | --- |
| Start funds | `start_funds` in town.json (2028 copper now) | 6 days of wages of the crew hired before the first log sale, x 1.3; the buys keep the rest of the 6 pay days back until that sale |
| Worker wage out | 2 meals + pocket money a day | Wage = breakfast price + dinner price + pocket money. Assumption: pocket money = 25% of the two meals. Paid at 7 AM on work days. |
| Manager and planner wage out | Higher than a worker (now 40 and 30 copper) | Same formula, larger pocket money |
| Tools out | Shop price | The manager pays from the town funds (Tool rule) |
| Goods sales in | Vendor buy price | Logs, stone, flint and ore from the work yard. The manager sells as much as each vendor buys each day. |

**Vendor coins (change to the current shop rule):**

- Each vendor keeps a minimum amount of coins (the floor). Below the floor, the vendor refills over time up to the floor.
- A vendor who earns more than the floor keeps the extra. There is no upper limit.
- The extra goes down only when the vendor buys from players or from the town.
- Now: each vendor has a purse cap that it refills to, and sales above the cap are lost. The floor rule replaces this.

**Other rules:**

- The town account (Dave 24 Dec 2026; TOWN_PLAN_REVIEW.md problem 1, picks D1, Q6, Q7; town.json `pay.account`): each staff wage goes into the staff member's town account each work day. No coin moves. Meals (the larder at `day.meals_copper`; Marga only when the larder is empty, paid in coin from the funds) and the bed (inn night, mortgage) come off the account. The account never goes below zero; the rest is the town's cost (`town_cost`). Cash-out: a staff member with `pay.cashout_min` on the account and a purse below `pay.shop_min` asks Tom. Tom pays up to one day's wage a day, only from the funds above the tools reserve, the largest account first. No interest. Tradespeople with a shop keep their purse and overdraft; the foragers on a wage are on the account. So work never stops for coin. The funds get coin from sales and pay only outside buys and cash-outs. The "Worker wage out" row above is now credit, not coin.
- Trades wait for food (TOWN_PLAN_REVIEW.md problem 9 step 4): Tom hires a trade (`_hire_trade`) only when the larder holds `forage.trade_larder_days` (3) days of meals for the whole staff.
- `pay.account` false (fallback): with no coin at the pay, the staff work on and the town owes the wage (`owed_copper`, #3064).
- Later: the town takes paid jobs from players. Later: players found towns with money and materials.

## Quotas and the day's mode

Dave 24 Dec 2026: a wood quota, then gathering, then a builders' day (TOWN_PLAN_REVIEW.md problem 6, pick D3: computed). town.json `quota`.

1. Each pay-day morning Tom counts each `quota.a_day` good. Logs: the yard's log piles and the loggers' roadside piles. Other goods: the yard, the crates and the piles by the fire. The count is `t.inventory` (good: [have, quota]).
2. A good's quota = what the next `quota.next_builds` (3) open build orders still need of it (parts as raw goods, lumber as logs) + `quota.days` (7) x `quota.a_day`.
3. Logs under quota: work as before.
4. Logs at quota: the log orders wait. The workers take the gather order: `quota.gather` goods (sticks, loose stones, leaves, straw, plant fibre; Dave 24 Dec 2026: rocks and leaves too) by hand onto the yard's goods piles, the good furthest under quota first. Seeds wait for the seed slice.
4a. When the mode holds an order, its workers put it down and take another. No count before the yard is done.
5. Logs and every good at quota, with a build order open: a builders' day. The log and gather orders wait; the workers take the build orders.
6. Logs over quota go on Tom's daily sale, on top of `sell_logs_a_day` (0 since 26 Dec 2026: Lane A 870be9a0 sold the logs the town needed for Sea Lane).

## Live repair of a saved town

TOWN_PLAN_REVIEW.md problem 12 (Dave's play test 24 Dec 2026, live 15208). Coordinator pick D2: repair in place. This keeps the month of play and the testers' trades.

- Once a saved town (`repair_v1` on the record), on its first morning with this code (`_repair_live`):
  - Tom puts the wages owed (`owed_copper`) onto the staff accounts at once.
  - With no rock survey yet, Pax runs it (`rock_fix`, one probe a tick).
- One road at a time (Dave 25 Dec 2026; `_waits_for_roads`, `_road_stage`): River Rd first with all hands (the yard waits only for the centre paths and its own road); then Mountain Rd to the boulders and the Quarry Rd branch; then mining, logging, the road log hauls and the ground goods, while the gatherers clear sticks and leaves within `roads.clear_m` of each built piece (`_clear_spot`); Sea Lane, lots and building sites once `roads.sea_logs` (100) logs are in stock (`sea_go`); Mountain Rd past the boulders last. Miners are hired from the harvest stage. A builders' day comes after `quota.gather_days_most` (2) gather days when the open builds have their goods (Lane A 86907d6e). Thread picks, open to Dave: while a piece of the open road is built (or, for Mountain Rd, no centre path is open) but no piece left can be worked (a bridge Pax could not lay today), the hauls, logging, mining and gathering go ahead until one can (`TownRoute.road_stuck`, Lane A 870be9a0). With `forage.full_days` (10) of meals in the larder the gatherers take only the ground goods, out to `forage.loose_m` (120 m).
- Live repair 2 (Dave 25 Dec 2026, one road; `_repair_quarry`, once, for a town whose survey ran under the old rules, no `rock_v2`): the old Quarry Rd comes off the plan (its road, haul and mine orders; laid track stays on the ground); the old mine orders lose their fallback wait; Pax surveys again near the mountains. After the survey (`_quarry_fix`), a Mountain Rd that ended short of the high ground goes on to it (`extend_any`), then a pile found gets the Quarry Rd branch. The miners mine along Quarry Rd first (`_mountain_road` gives it first). The other open mine orders move `mining.fallback_add` (100) later and stay as a fallback.
- Live repair 3 (live 15950, 25 Dec 2026: Mountain Rd stopped at a lake shore 543 m short of the mountains; `_repair_mountain` in `town_repair.gd`, once, for a town planned before this code; new towns get `repair_v3` at `plan_centre`): if Mountain Rd ends short of its place, the roads with fewer than 2 points come off, and repair 2's step runs again (`rock_fix`, `_quarry_fix`). Mountain Rd and Quarry Rd look for a way round water inside `roads.far_detour_x` with `far_detour_cells`; the other roads keep `detour_x` and `detour_cells`. A road with fewer than 2 points is never planned; the town log says "Pax found no way for ...". `_quarry_fix` never plans a second Quarry Rd. With no branch and no mine order, `mining` is cleared so mining is planned again.
- Bridge or way round (Dave 26 Dec 2026: "remember roads can go over water if we can build a bridge over it"): when water blocks every heading, a way round on dry ground is taken only if it is at most `roads.bridge_over_m` (100 m, thread pick) longer than the straight way. Otherwise Pax picks a bridge crossing (span at most `cross_span_m`). With no bridge site the road still goes round (`_route`). A river too wide to bridge (Dave 26 Dec 2026: "make it just follow upriver until its narrow enough to bridge"): the road walks up the bank upstream, `roads.water_clear_m` from the water, and bridges at the first narrow place (`TownRoute._upriver`, at most `roads.river_follow_m`). A lake (still water) with a way round is gone round. A road plan that runs past `roads.plan_ms` (300 ms) on the server tick stops; Pax surveys the plan's ground (water and ground on `roads.survey_m` cells, `roads.survey_ms` a tick) and plans from the survey (`TownRoute.survey`, R-CORE-FIRST-TIME); the plan waits while the survey runs, and each piece of the plan is checked on the world's own reads (water between the cells gets a bridge, or the road stops at it). Live repair 3 plans Quarry Rd only after the extended Mountain Rd.
- No repair step is needed for the rest. These run each morning for every town: the never-idle staff, the road hauls and the road ranks (#3064), and the quotas from the count (`_quota_day`).

## Town economy and town shops

For the price chain, vendor coin floor and town works, see [Town economy](TOWN_ECONOMY.md).

**Make before buy (Dave 20 Dec 2026, standing rule).** When the town has a station and its worker, that worker makes everything the town needs that the station can make. This applies to every station the town builds, now and later.

- The smith makes the tools, nails, hinges and other metal parts for the town.
- The trade shops (Dave 22 Dec 2026: each trade gets a shop, the 2-storey office/apartment) stand in the same trade quarter, after the smithy: each works row with `trade` (`_trade_works`, in prio order) is laid out once the one before it is laid out. Plan: Shop (rustic), `tools/make_shop_plan.py`: the office with a back door, the desk as the counter, 2 stock chests, 2 beds upstairs, and a work shed behind it (8 x 4 m, back wall, 3 pillars, 8 ceilings; open front and ends, so its fires vent). Type B has a 3 m open strip before the shed (plan 8 x 15 m; a 2 m strip let the shed's floor snap onto the shop), type C an 8 m open yard (8 x 20 m). No lot reaches over another road (`edge_clear_m` 5); the town hall is an exception, as the main roads begin at it (Lane B a683d410); the pavilion and the job board are also exempt (they stand at the centre by the roads). Each trade's stage adds its stations and its worker (Town_Trades_Design.md section 10).
- The tradespeople (Town_Trades_Design.md T2a, `src/stream/town_trades.gd`). Dave 22 Dec 2026: "the Beach vendors could move into town. also if we still need people when one is needed the server makes up a new npc for now". When a trade's shop stands and the funds hold `hire_days` (3) days of wages, the works row's `staff.vendor` moves in from the beach (Kesska, the gatherer's shop): the vendor keeps the NPC, its talk, trainer role and shop; the town's plan moves it. No such vendor: a new NPC. Tom no longer sells to a vendor who moved in. Each role in `trades.roles` has a purse that may go below zero with no limit (Dave: "unlimited overdraft limit until we can see how the town ledgers work out"), buys from the town's stock at W x `trades.markup` and sells to the town at W (Dave: "they can buy whatever they need from the town and sell whatever they have to the town"); a larder food by kcal (`food.copper_per_1000kcal`), at the full price only up to `food.buy_wage_days` of wages a day, then at the surplus share (`TownTrades.buy_value`, `food_room`; 21-day run 98ef17af, coordinator pick 30 Dec 2026). The trades ledger: a row a tradesperson a day at the wage pay (Day, Name, Trade, Income, Costs, Net, Balance), the last `trades.ledger_days` (7) in the admin town report, every row in `town_ledger.csv` beside `town.json`.
- The baker (Town_Trades_Design.md T2b): Marga moves in at the baker's shop (`works.baker_shop.staff`, wage 60) with one order, `bake`. Pax lays her stations at the shop like the smith's (works rows with `station` and `near`: quern and food preparation table inside, clay hearth and oven under the shed). Each step she makes the first of `trades.bake` whose station stands and whose product the yard holds under `bake_keep` (40): pies and bread from their dough, the dough from flour (well water free), flour from 3 seed bundles at the quern. The bread goes on the larder piles (`forage.foods`), so the staff's meals come from it. Short of flour, Tom buys it (`trades.bake_buy`). Once Marga is town staff, the meal copper's outside share goes to the town funds: her kitchen is the town's. NPC same rules (Dave 23 Dec 2026): she works only from what she holds; she fetches her inputs and a yard log for a cold fire in person and carries what she makes to its yard goods pile (the smith's carry). A spare camp stick is still taken from afar.
- The town miller (NPC same rules, 24 Dec 2026): the baker also mills the farm's threshed grain at her quern (player recipes `flour_from_wheat`, `_barley`, `_oats`, `_rye`, first in `trades.bake`), up to `bake_keep` flour. While she can mill flour from the yard's grain, Tom does not buy flour (`bake_buy`). Shortcuts: the food store's winter grain keep and the wheat the farmer could take back as seed are not held back from the mill; she mills before she bakes (thread pick).
- A moved vendor's shop is a town shop (Town_Trades_Design.md 3.3, T2c): at each wage pay (and on the first tick after a start) its shelf rows of goods the town holds stop restocking from nothing (`set_refill`, T5; rows of goods the town does not hold refill as before, and the admin reset turns refill on again) and take the town's goods of that kind above `trades.shelf_keep` (20) off the yard (`shelf_add`). Tom never buys from a moved vendor: the 20% outside share comes from outside sellers only.
- The tanner (Town_Trades_Design.md T6). When his shop stands, the town hires a new NPC (`works.tanner_shop.staff`, 60 copper). Pax lays his stations at their spots in the shop plan's frame (`spots` [x, y, z, turn]): the Leatherworking table at the counter side, the Tanning rack and the Drying rack under the work shed. The workers build them (`_trade_stations`). On shift, in person (`_tanner_plan`): at the warehouse desk (the yard's goods piles before it stands) he sells his leather and straps to the town and buys hides (scraped ones first) and 2 tannin bark a hide (his trade purse); at the drying rack he hangs the hides, and they dry 24 game hours on the rack before he collects them (the tanner fix; before it, `town_tanner.gd` scraped them at once); at the town well (`centre.well`) he draws a water for each; at the tanning rack he tans them into Leather; at the table he cuts 1 leather a batch into 2 straps while the yard holds fewer than `strap_keep` (10). A station not built yet: he keeps the goods until it stands. Once his shop stands, Tom keeps the hides and bark (`tanner.keep`). Thread picks, open to Dave: the numbers in `tanner`; his own knife and hide scraper; the nearest free lot in the quarter (the design's farthest-lot rule waits); heavy leather and leather goods later.
- The smithy stands in the trade quarter by the warehouse (Dave 22 Dec 2026: "the trades shops like the smithy should be close to the warehouse"; Town_Trades_Design.md section 5). Pax lays it beside the warehouse's own main road, either side, its lot edge `near_edge_m` (6 m) from the centre line and its front to the road, the spot nearest the warehouse front door first, within `near_max_m` (60 m, a straight line for now). It waits for the warehouse lot; if the warehouse finds no spot, it goes round the centre as before.
- The smith smelts the copper and tin ore from the town mines into ingots at the town smelter. The Primitive smithy cannot smelt, so the town puts a Primitive smelter beside it.
- The town makes its charcoal from town logs in a Primitive kiln (100 charcoal a log).
- Tom buys only what the town cannot make, or what it makes too slowly for the open work.
- The 20% rule (Dave 20 Dec 2026): even for goods the town makes, Tom buys about 20% from outside sellers when they offer them. Outside sellers are Hob and the other vendors, and the shops that players set up. The town never buys from its own makers or its own stock. The town makes the other 80%.
- Player shops are not yet a source in the code: Tom buys only from the vendors' shelves (`ServerTrade.traders()`). The player shops join when the game has them.

How it works now (`works.blacksmith.makes`, `works.smelter`, `works.kiln`, `buy_share` in `data/npcs/town.json`):

1. When the blacksmith shop stands, Pax puts the Primitive smelter and then the Primitive kiln on the free foundations of the shop's yard. The workers build them like the shop.
2. Each smith step does the first thing he can: a tool a worker misses; a batch of nails, hinges or bronze that the building sites wait for; a smelt of 4 yard ore into ingots (1 charcoal an ore) while the yard holds fewer than 20 ingots; a yard log burnt to 100 charcoal while the yard holds fewer than 40.
3. His goods go on the yard's goods piles. The building sites take them from there. Once the smith works, the site workers no longer make nails or hinges.
3a. NPC same rules (Dave 23 Dec 2026: no goods out of the air): the smith works only from what he holds. An input in the town's stock but not in his hands is a fetch: he walks to the spot of each input (Tom's buys at the yard's goods end, the warehouse crate, the yard's goods pile, a yard log pile for the kiln) and takes it there. He carries what he makes to the yard's goods end and lays it there. Tools and weapons go into the town's stores as before (the stores have no place in the world yet). Each make is now a fetch walk, the make and a lay walk, so the smith makes about a third as much an hour as before (smith_steps_per_hour 4 then; 12 since 26 Dec 2026).
4. Copper (Dave 20 Dec 2026): the town's mining crew digs the copper on its normal mine orders. No extra road goes to a copper source. When the yard holds no copper ore, Tom buys copper ore from outside sellers for the smith. He buys copper ingots only when no seller offers ore.
5. What he lacks goes on his order for Tom. For a good the town makes, Tom buys only `buy_share` (0.2) of the need, from outside sellers. When the ore runs out, the town no longer makes the ingot, so Tom buys all of it.
6. Second tier (Dave 20 Dec 2026: "The second tier Forge and smelter can make iron stuff"): when the smelter and the kiln stand, and the funds hold 3 days of wages (`upgrade_days`), Pax lays the Improved smithy and then the Improved smelter on the shop's free foundations. The workers build them like the smelter. No guard check yet: the town has no guards.
7. With the Improved smithy the smith also makes iron nails, iron hinges, iron window frames and metal windows. The Improved smelter smelts the miners' iron ore into iron ingots, and fires glass panes from sand (4 sand a pane; the miners dig the sand at the beach, see "Dig pits"). Tom buys the iron ore the yard lacks, by the same rules as copper.
7a. Once the smithy stands, Tom does not sell the ore the smelters use (copper, tin, iron), what the smelters make (ingots, glass) or the smiths' parts. He sells only what such a pile holds over 200 (`keep_ore`). The #2728 live run showed Tom selling the miners' iron ore before the Improved smelter stood.
8. A plan building's sites that were left out (a good nobody sold and the town could not make) go back to the builders when one of their goods has a source. A site that still has no source is left out again. Pax checks the site's needs as they are now, so a changed cost (horn panes to glass) counts.
8a. When a good reaches the yard, the waiting build orders try again at once, not the next day. Tom also keeps iron chunks (they work as iron ingots, `keep_goods`).
9. Glass, not horn (Dave 20 Dec 2026, card "Glass for all"): lanterns and the cold frame take glass panes. The town no longer makes horn panes.

**Town guards (Dave 20 Dec 2026, cmsg_01CXrz1MQazDDtx9aw4upYFpCRBKsS58NGeGPE4PX2qCCY: "guards to maintain the peace and patrol the roads").** The numbers and rules below are thread picks, open to Dave's change (`guards` in `data/npcs/town.json`):

1. Hire: when the yard is ready, Tom hires guards: one guard for each 4 working staff, at least 2 (4 guard rows now). He hires only when the funds hold 3 days of wages. Wage 30 copper.
2. Upgrade gate: before an upgrade stage (now the second tier), Tom checks the money (`upgrade_days`), the staff (each built work has its worker) and the guards. A short count stops the stage until it is full.
3. Shifts: the guards take turns. The first guard has the day shift (the work hours), the next the night shift, and so on.
4. Day shift: the guard walks from the founding stone to the far end of each finished main road and back, on the roads. Night shift: he stands 6 m from the founding stone and watches outward.
5. Fights: a hostile animal or goblin within 25 m of a guard on duty, or a called raid within 80 m, and he goes to it and strikes as a camp fighter does. He never drops below 1 health. He does not fall back to the camp tree.
6. Bandits: a town guard counts as a guard for tied bandits. A player can hand a tied bandit to him for the bounty, as to Edda.
7. Arms: the smith makes the guards' weapons (bronze mace with the Primitive smithy, iron mace with the Improved smithy) after the workers' tools. A guard with no weapon gets one that Tom buys from an outside seller, the best offered first. The weapon does not yet change the guard's blow.

The town brings in wood, stone, flint, iron, copper and tin, and sells them to the vendors. These sales fill the town funds. The sales must pay all wages.

**Balance rule:** the manager compares the sales of the last 3 days with the wages for 3 days. The manager hires a new worker only when the sales are more than the wages. When the funds go down for 3 days in a row, the manager hires no one and keeps the workers on the goods that sell best.

**Town shops (later, when the town builds them):**

1. The shop owner buys raw materials from the town at the wholesale price.
2. The shop makes tools and goods from the materials.
3. The shop sells to players at the retail price.

| Price | Who pays it | How it is set |
| --- | --- | --- |
| Wholesale | The town shop, buying raw materials from the town | Fixed by the town. Assumption: the current vendor buy price. |
| Town worker price | Town workers, buying from the town shop | Fixed by the town. Higher than wholesale, lower than retail. |
| Retail | Players | Moves with supply and demand: the price goes up when players buy a lot and stock is low, and goes down when stock is high and few buy. |

- The retail price uses the current shop demand system (each unit sold changes the price of the next) and adds the stock level.
- Assumption: the town worker price is halfway between wholesale and retail at the start of each game day.

**Town hunter (Town trades design T4a, 22 Dec 2026; numbers in town.json "hunt" are thread picks, open to Dave):**

- Tom hires the hunter when the works in `hunt.after_works` (the hunter shop) stand and the funds hold 3 days of wages.
- The hunter makes snares at a camp bench from the town's stock: 3 twine and 2 sticks each (recipes.json snare). With no stock, the line goes on with the snares he has. NPC same rules (Dave 23 Dec 2026): twine comes off the town's kit; the sticks, stones and plant fibre (twisted into twine) he takes at their piles by the fire in person before the bench (`_fetch`, also for the pit kit). A pile run short: what he took goes back and he makes nothing. With a set pit and no knife, he first makes a stone knife from the piles in town; he no longer makes one at the pit. A body he dresses in a pit goes into his pack only as far as a player's carry limit allows (weights.json, a 75 kg body: 52.5 kg, thread pick); the rest he lays on a pile 2 m off the pit and takes on a later visit (`h.left`); a pile that rotted or is gone drops off his list. A snare catch too heavy for his pack waits on a pile by the snare the same way.
- The snare line: up to 6 of the most worn game trail cells, outside the town circle, within 600 m of the founding stone, 20 m clear of roads and paths, 15 m apart.
- No worn trail cell (no player has walked there): he scouts. He walks `hunt.scout_m` (150 m) past the town circle on one of 8 headings in turn. The animal runs round him are worked out (`run_watch`). He takes his snare spots from the rabbit runs and a pit spot from the deer runs within `hunt.look_m` (120 m), with the same rules. Nothing there: the next heading, `hunt.scout_tries` (3) a day. Lane A #2815: without it the hunter stood all day.
- Each work day he walks the line in person. He checks each snare (the come-back roll), takes a catch whole, and sets a snare where one is missing.
- The town grows (its circle gets wider): the snare and pit spots inside the new circle leave his line. He walks to each set trap there, takes a snare's catch, and takes the trap up by hand, as a player's take-down (`crew_trap_take`). A snare, or a pit cover set over an old hole, comes back to his hands; a cover that dug its pit gives no kit back, as for a player. Goods he left on a pile there go with him, as far as his carry limit allows; the rest stays on its pile (thread pick). New spots outside the circle fill the line again. A body left in a pit inside the circle stays there (thread pick). Town audit 22 Dec 2026 finding 4.
- After the round he carries the catch to the yard goods piles. The butcher (T4b) will cut it.
- Pay by output: `pay.base_copper` a day, `hunt.spot_copper` (1) for each spot of his round, `hunt.catch_copper` (4) for each catch.
- Code: `src/stream/town_hunt.gd`; server_items `crew_snare_set` / `crew_snare_check` / `crew_trap_take`; server_trails `worn_cells`.
- Spiked pits (T4c): one pit (two at Tracking 30) on a worn trail cell within 4 m of a deer run. He picks the 2000 leaves by hand near the pit, then makes the Spiked small pit trap at a camp bench from 10 twine and 32 sticks (30, and 2 for the wooden shovel). The recipes keep a knife and a stone: he first makes his own stone knife (2 stones, 1 stick), and one stone stays on the pile. With no stock he makes no pit; the snares go on. A pit catches what walks the deer runs at night (traps.json pit away_species: deer, elk, moose; no boar runs exist). The stakes kill it; its body lies on the pit floor. Set, it digs its own hole (`crew_trap_set`).
- On his round he looks at each pit (`crew_pit_check`: the come-back roll). He dresses a body on the floor where it lies (carcass.json parts) and sets a new cover over the same hole.
- Tracking: each spot of his round within 6 m of an animal run adds 0.05 to his Tracking skill (staff `skills.tracking`, max 100).

**Town butcher (Town trades design T4b, slice 1, 22 Dec 2026; numbers in town.json "butcher" are thread picks, open to Dave):**

- Tom hires the butcher when the butcher's shop (`works.butcher_shop`) stands and the funds hold 3 days of wages. The butcher gets the skilled wage (60).
- On shift he takes up to 5 whole catches from the yard and carries them to his shop's work spot.
- He dresses each catch there: 300 game seconds a carcass.json blow. The parts are the carcass.json rolls, as a player's knife gets them.
- He roasts the raw meat at the town fire (cooking.json: raw meat into roast meat), 240 game seconds a piece. Raw meat does not keep. He also takes raw meat already on the yard (pit game the hunter dressed) to the fire. The fire is the town fire, which `_tend_fire` keeps fuelled from the yard logs. With no shop, he dresses what he holds by the town fire.
- He carries the roast meat and the other parts (hide, bone, sinew, fur, feathers) to the yard goods piles.
- Slice 2 (T4b plan section 5): Pax lays stations on the ground beside the shop, built like the smelter: a Drying rack (bp 152), a Smoker (bp 153), a Campfire (bp 366), then a Campfire pot (bp 28) over that fire (the pot hangs over a fire). The smith makes the pot's Copper - Pot (`copper_pot` in the smithy's `makes`).
- After the dressing he makes the first recipe of `butcher.recipes` he can: its station stands, its fuel and inputs are on the yard, and its product on the yard is under its keep. Order: jerky, smoked meat, tallow, candles, sea salt (the meat first). Recipes and times are the game's own (recipes.json, craft_s x `time_x`).
- Raw meat that jerky and smoked meat can take now stays raw on the yard; the rest is roasted at the town fire.
- The pot and the smoker burn 1 yard charcoal a batch (the kiln makes it). Raw meat is kept for them only while their fuel is on the yard.
- Sea water: he fills it himself at the sea edge (from the scan's sea place back toward the centre to the first spot no deeper than `wade_m`), with his own Bucket, made once from 6 yard lumber and 2 twine. What a recipe or his bucket takes off the piles by the fire (plant fibre, twine twisted from it) he fetches at the pile in person before the station (NPC same rules, Dave 23 Dec 2026); a pile run short ends the job and its goods go back. His next stone knife: the 2 stones and the stick he takes at their piles by the fire in person (as the hunter's `_fetch`), else at the yard's goods.
- Inputs: fat comes from the big game (deer, elk, moose from the pits, T4c); the small snare game gives none. Twine and plant fibre come from the town's kit and camp piles, as the hunter's.
- A job that cannot finish (station or sea gone, recipe retired, past `job_most_s`) puts what he took back on the yard.
- Code: `src/stream/town_butcher.gd`.

## Founding stone and town management (later stage)

The town marker becomes a founding stone. The town founder uses it to see and adjust the town. (Dave, 19 Dec 2026.)

**The stone:**

- A model: a stone monument with a carving.
- The carving gives the town name, the founder and the founding time. Example: "Thistownisburg was founded by Bob on or near the Winter Solstice."
- The game has no calendar. The carving uses the nearest yearly event: the solstices, the equinoxes or the season.
- The founder stands at the stone and presses E. The town management pages open. Only the founder (and an admin) can open them.

**Page 1, Coffers:** the town funds now, the income and spending of the last 7 days, and each budget.

**Page 2, Budgets:** one line for each budget (wages, tools, food, building, roads).

- The manager sets each budget by the game rules.
- The founder can set an adjustment on a budget, for example +10%.
- From then on, the manager first calculates the budget by the rules, then adds the adjustment. The adjustment stays until the founder changes it.

**Page 3, Planner list:** the steps the planner has planned next, in priority order (the job board).

- Each line has a drag icon with 3 bars on its side. The founder drags a line up or down to change its priority, like a music playlist.
- Each line has a Cancel button. A cancelled order leaves the board. Its work front is kept if the founder adds it again.
- An Add button opens a menu of jobs the planner can do: a path, a road to a place, a logging strip, a mining run, a building blueprint.
- The planner keeps control. It adds new orders by the rules, but it does not undo the founder's order changes.
- Build stage: after the basic town building system (stages 1 to 3) works. The model is made with the other town models.

## What exists now and build stages

**In NPCs_Useful_Branch now (not yet played):** town marker and hall (Ctrl+Shift+T), staff hired in stages (`hire_after_h`: Pax 1 game hour after Tom, the workers 1 hour after Pax, the miners 1 hour after the yard and Mountain Rd), wages, Pax picks a storage yard at the 200 m edge toward the highest ground, workers build a road from the hall to the yard and clear and level the yard, haul logs to piles in the yard, Tom sells logs to vendors. Vendors moved to the beach.

**Build stages after approval.** Each stage is one PR, tested on Dave's PC before the next.

| Stage | Content | Uses now |
| --- | --- | --- |
| 1 | Priority list items 1 to 4: manager, then planner, then workers. Job board, order states, work fronts. | Current jobs become orders |
| 2 | Map scan: sea, fresh water, mountain area. Town hall site, blueprint and town centre layout. Centre paths and the well spot. | Hoe road and level system, saved building plans |
| 3 | River Rd, Mountain Rd, Sea Lane, in that order, with names (R-NPC-TOWN-ROADS). | Road crew code |
| 4 | Logging on Mountain Rd: tree rules, strips, roadside piles. | Tree felling, log piles |
| 5 | 3 miners on Mountain Rd. Yard piles for each good. Daily sales of all yard goods. Vendor coin floor rule. | Rocks and ore, shops |
| 6 | Day cycle: 2 meals, home or inn, travel on roads. Wage formula. Tool rule: the town buys two of the best tool from vendors and sales stands. | Shops, NPC schedules |
| 7 | Hauling from roadside piles to the work yard by sleigh or wagon. Then the warehouse. | Sleighs, wagons |
| 8 | Town works (TOWN_ECONOMY.md "Town works"): the sawmill, the warehouse, then the smithy (Dave 22 Dec 2026). | Sawmill blueprint, saw_mill recipes |

- First milestone (Dave, 19 Dec 2026: "all of this starts with just getting the basic town building system working"): stages 1 to 3. A town that is founded, staffed, has its hall blueprint, its centre and its three main roads. Stages 4 to 7 start after it works. The current storage yard stays. Mountain Rd passes it.
- The warehouse waits for stage 7. Town shops and their prices come after stage 7.

**Built (stage 8 part 1, the sawmill, not yet played; coordinator approval 20 Dec 2026 under Dave's sale rule):**
- After the haul orders, Pax looks at spots round River Rd's end (rings 3 to 90 m, a spot every 3 m) and tries those over water at 8 turns, one try a tick. The game's own placement rules must take the Sawmill blueprint: its wheel over running water. No spot: the town log says so, and Pax looks again after 3 days. The builders and the sawyer stand on the nearest dry bank.
- The site is a real hammer blueprint site. The workers build it: lumber sawn by hand from yard logs (6 a log, the "Planks by hand" rate), stone and other goods from the yard's goods piles.
- Tom buys the rest after the wages and the tools, from the funds above the wages kept back (one day; before the first yard sale, the pay days left of 6, x 1.3), the cheapest lot first. With nothing to build with, the order waits until Tom's next buy.
- When the sawmill stands, the town hires a sawyer (wage 60). The sawyer walks to the yard's log piles, carries one log to the mill, saws it there into 6 lumber (the Sawmill recipe's yield), carries the lumber to the yard's goods end and then walks on to a log pile for the next log (NPC same rules, Dave 23 Dec 2026). Each log is three steps and three walks (pile, mill, goods end): at most about 3 logs a game hour, fewer the farther the mill. Tom sells it with the other goods.
- Thread picks, open to Dave: no saw needed for the hand-sawn lumber; the sawyer's rate (saw_steps_per_hour 30 since 26 Dec 2026, NPC_NEEDS_PLAN 3.13: each log is three steps and three walks, so at most about 10 logs a game hour).
- Durgrim sells nails and iron ingots, Ithren the water wheel, Hob clay (#2715).
- Not yet: the smithy. The warehouse.

**Built (stage 8 part 2, the wagon hauler, not yet played; Dave 20 Dec 2026: "one worker who can drive a horse and waggon out to the dig site and then he can fill his waggon with a mix of resources to haul back to town"; horse: his card pick "Tom buys one"):**
- When the sawmill stands and the miners work, Pax lays the Small wagon blueprint in the middle of the yard. The workers build it as the sawmill. Its build order comes before the town buildings (`works.wagon.prio` 420, the town hall 430), so a long building never starves it (Lane A 21 Dec 2026: the wagon was never built). See "Build order".
- No trader sells wheels, axles, pins or iron bands. The workers make them at the site from town stock by their recipes. Tom buys the iron ingots for the bands.
- When the wagon stands, Tom buys one horse from a trader who has one (the beast master, Wren), above the reserve. It stands hitched in front of the wagon. It is made again after a restart, as a pen animal.
- Then Tom hires a carter (wage 30). From then the miners pile each full pack at their dig, 4 m off the road, one pile a kind.
- The carter walks to the wagon and leads it to the dig with the most goods (at least 100 kg). He loads a mix, a few of each kind in turn, up to 300 kg, and lays it on the yard's goods piles.
- Players cannot take the town wagon's handle.
- After a server restart (world ids are given again at load) the town finds its own wagon again near where it last stood, and a works site (sawmill, wagon, smithy) at its place (Lane A #2785: the town built a new wagon after each restart). Not yet: the sites of a plan building.
- One wagon (Dave 20 Dec 2026: "If they get say three days worth of material backed up they should switch to building town buildings"): when the digs hold more than 3 days of the wagon's hauling (its last day's kilograms) and a town building waits, the miners build it. Below 1 day they mine again (thread pick).
- Thread picks, open to Dave: parts made by hand without a workbench or forge; the carter's wage; the load rides with the order, not in the wagon's own store; the horse does not walk over from the beast master; it needs no food yet.

**Built (stage 8 part 3, the smithy, not yet played; TOWN_ECONOMY.md town works, Dave 19 Dec 2026: the town's own blacksmith and sawmill):**
- When the sawmill stands, Pax lays the Primitive smithy blueprint in the yard, beside the wagon's place. The workers build it: logs and stone from the yard, clay bought by Tom.
- When it stands, Tom hires the smith (skilled wage 60). The smith makes the copper tools the workers and miners miss (axe, pickaxe, hoe), one a step, from the town's own ingots only (the miners' ore, smelted at the town smelter; Tom buys no ingots for tools, Dave 23 Dec 2026). The tools go into the town's tool store.
- At the wage pay each worker takes from the store first (TOWN_ECONOMY.md town works rule 3). With a smithy, Tom buys a trader's tool only for a worker who has none of that tool.
- With the smithy and the sawmill, Tom sells only the month's share (the sale rule).
- Thread picks, open to Dave: the Primitive smithy (the copper tools only); the smith gathers his own sticks by hand (Dave 23 Dec 2026); no tools until the town smelts its own ingots.
- Not yet: the warehouse.

**Built (town buildings from blueprints, not yet played; Dave 20 Dec 2026: the town hall and the inn are the first two buildings; the pavilion over the founding stone; every town building is a blueprint):**
- Each town building is a saved building plan in `data/npcs/plans/` (Town hall (rustic), Inn (rustic), Pavilion (sturdy)). The same code builds them all (`_place_plan`).
- When the yard is ready, Pax lays out the town hall at the hall site, its front toward the founding stone. Then the inn beside the centre, off the square and away from the roads. Then the pavilion, its middle on the founding stone.
- First the workers clear the lot's trees and level it, as the yard (the plan's box and 2 m each side). Lane A: on a 5.5 to 7.5 m slope an unlevelled lot left wall gaps and ground through the floor.
- A plan piece on a levelled lot starts no foundation levelling job of its own (Lane A #2724: those jobs dug and filled each other).
- Pax puts the first piece on the ground. The other pieces follow at its height, as a player's plan places them, a few milliseconds of pieces a tick. A refused piece is logged and left out.
- One build order fills the sites from the ground up, the lowest first, each as the sawmill's site. Tom buys for the next 20 sites at once.
- Building goods (thread picks, open to Dave): workers gather sticks, straw and plant fibre by hand in the world onto piles by the town fire, as a player does; twine is made from the fibre by its recipe (NPC same rules, Dave 23 Dec 2026). The workers make oak boards (from yard oak logs), cobblestone, mortar, bricks, horn panes, candles, copper and bronze nails and bronze hinges at the site from town stock, by the item's recipe; Tom buys the ingots and the rest. Sand is dug free. Stone shingles are made from yard stone. Bronze ingots are made from copper and tin ingots (3 and 1 to 4) until the town smelts its own.
- A site whose good is sold out for now waits. The next site goes on only if it is no more than 1 m higher than the lowest waiting site, so the building still goes up from the ground (Lane A #2724).
- No part blocks a building (coordinator 20 Dec 2026, under the make-before-buy rule). A site whose good, or a good it is made from, is on no trader's shelf list and the town cannot make is left out. Pax logs it and keeps it in the building's `left_out` list for a later stage. No source now: metal windows (brick forge and smelter), iron hinges and nails (brick forge), horn and tallow (horn panes, candles), feathers, down, cloth and thatch.
- Lots never overlap: Pax refuses a spot whose lot comes within 1 m of another building's lot (Lane A #2724: the smith's lot lay over the hall's, levelled 0.55 m apart). The pavilion's lot on the founding stone does not count.
- The smithy is now the Blacksmith shop plan (sales porch, forge shed with the Primitive smithy, house for two, yard), placed round the centre as the inn. The smith works at the forge.
- Thread picks, open to Dave: the order hall, inn, pavilion; the inn spot (beside the centre, 16 m past its edge); a refused piece is not tried again.

**Rule (the warehouse site, Dave 20 Dec 2026: "survey the area and determine the best place for the warehouse. Knowing we are going to expand the town to a city over time. And it needs to be close enough to have guards patrol the area occasionally"):**
- Pax surveys and picks the warehouse site. The town grows to a city, so the site has room to grow and later town rings do not box it in.
- The site is on a main road, so the wagons drive in.
- It is near enough to the centre for guards to patrol it.
- The warehouse is drive-through: a horse and wagon drives in at the front and out at the back (barn doors). A warehouse manager sorts the goods into their crates (game code now, AI later).

**Built (the warehouse building, part 1, not yet played):**
- After the inn, Pax lays out the Warehouse (rustic) plan; the workers build it after the sawmill (Dave 22 Dec 2026). The pavilion comes last. He looks beside each main road's points, 40 to 160 m from the founding stone, the nearest first, on both sides, 13, 17 or 21 m off the road (a diagonal road needs about 19 m for a quarter-turned lot, Lane A #2733).
- The long side lies along the road, the front (the wagon doors) toward the town, on a quarter turn. A spot whose lot reaches within 3 m of a road, or overlaps another lot, is skipped.
- The workers level the lot and build it like the other town buildings.
- Thread picks, open to Dave: the distances.

**Built (the warehouse, part 2, not yet played; coordinator 20 Dec 2026: small goods in crates, logs and bulk outside):**
- The Store Master (role key `keeper`, wage 30; Dave 25 Dec 2026: "Should be The Store Master"). Dave 25 Dec 2026: "a store master who stands with tom and pax who is responsible for keeping track of stores and where they are stored. This way players can buy and sell stuff to him also". Tom hires him with the workers, right after Pax. He stands with Tom and Pax (`stand_offsets.keeper`). "Where are the town's goods?" lists each pile and the way to it (`keeper_where`). He sells the yard's goods piles, the camp piles and the crates. He buys the ground goods and foods the town is short of, up to its quota (at least one sale lot), from the funds over `buy_reserve_days` of wages; the goods go onto the yard pile (camp piles before the yard). Shortcut: the goods appear on the pile.
- Builders' supplies (Dave 25 Dec 2026: builders "always pull supplies from the stores/warehouse through the store master"; a cart if possible, a wagon by horse for a big order, "thats up to the store master"; else carry). Per build order the Store Master picks: wagon (the town's wagon and horse, `store_master.wagon_min` 200 units or more left on the site, `wagon_load` 400 a trip), cart (the handcart stands, `cart_load` 60 a trip), else carry (the works' own `carry`, 20). No Store Master: carry. Shortcut: the cart and the wagon are not drawn moving with the builders.
- One instruction set a job title (Dave 25 Dec 2026). The Store Master's set is `src/stream/town_store_master.gd`. Older roles still share `server_town.gd`; moving them out is a follow-up.
- Each game hour on shift he moves up to 200 units of small goods (ingots, nails, hinges, glass, parts, tools) from the yard's goods piles into the crates, one kind a crate. He fills a kind up to the town's keep (200). The rest stays on the yard for Tom to sell.
- Bulk goods (stone, flint, cobblestone, ores, iron chunks, clay, sand, lumber, charcoal) and logs stay on the yard.
- The town's stock reads the crates first (builders, smith, Tom's counts). A player can open a crate to see the stock.
- Thread picks, open to Dave: the keeper's wage and rate, the bulk list. The wagon still unloads at the yard, because it carries only bulk dig goods.

**Built (growth stages and side streets, not yet played; Dave 22 Dec 2026: "town expansion per town planner"; R-NPC-TOWN-GROWTH):** code `src/stream/town_growth.gd`, data `town.json` `expand`.
- Stages: settlement 200 m, hamlet 300 m, village 450 m, town 675 m, city 1,000 m, grand city 1,500 m (the D-TODO-5 ladder, provisional). At the wage pay Tom checks the next stage: its residents (staff and the town's people), its buildings (built works and houses, not the wagon), its works (hamlet: hall and inn; village: smithy, sawmill, warehouse), 3 days of wages in the funds, and the upgrade gate (each works has its worker, enough guards). Then the circle grows to the stage's radius. A stage never goes down. The town report names the stage and what the next stage needs.
- Growth past the hamlet (founding review F11; TOWN_GROWTH_PAST_HAMLET_PLAN.md G1-G3, not yet played): residents are the staff and the town's people (NPC families). The house limit is per stage (`expand.stages[k].houses`: settlement 12, hamlet and up 25; above the village held at 25 until a lag check). Settler hire (from the hamlet on): when no backlog hire comes, a bed (inn or house) was free on `expand.settler_days` (2) pay days in a row, the next stage still needs residents, and the funds hold `growth.hire_days` (5) days of wages with him, Tom hires one worker. Thread picks from the plan, open to Dave.
- Testing only: the server flag `--dev-town-hamlet` (`src/stream/town_dev_seed.gd`, Lane A growth job G4) makes each town that is still a settlement (a new one, or one in a lane save) a hamlet fast. Pax lays out the real hall and inn plans before the roads are done. Their sites are filled from nothing. Tom hires up to the hamlet's residents, and the funds are topped up to 5 days of wages. After that the normal rules apply. Normal play never passes the flag.
- Only the hamlet is in reach now: the village needs 100 residents. Growth that a player sees comes first from the streets and houses.
- Side streets: once the inn stands and the warehouse is laid out (or found no spot), Pax keeps 2 free house lots. With fewer, he lays one side street (56 m, one hoe road line, prio 468) off Sea Lane or River Rd, never off the logging road. Streets leave the road every 40 m from 30 m past the centre's edge, both sides, the nearest the founding stone first, on the world's quarter lines so the lots and houses lie square. A street must stay dry, in the circle, no steeper than the roads, and must not run into another road.
- Lots: 3 a side, 15 m along the street, 16 m deep, 3 m from the street line, the first 8 m from the main road. A lot must be dry, rise 3 m or less, and stay clear of roads, other lots, the yard, drop-off sites, works (20 m) and the trade quarter (60 m round the warehouse). The house code takes its spots from these lots (`house_spots`, `take_lot`); its roadside spots stay the fallback.
- A street path order has `street: true`. `_roads_done` leaves it out, so a new street never holds the land orders (R-NPC-TOWN-BUILD-ORDER). No tree is planted on a lot, a building's lot or within 4 m of a street.
- With no room for a street in the circle, the town log says so and Pax waits for the next stage.
- Thread picks, open to Dave: the stage numbers as the D-TODO-5 table; streets of 56 m with 6 lots of 15 x 16 m; one-line streets; Sea Lane and River Rd only; 2 free lots kept; streets after the inn and warehouse.

**Later stages (not built; Dave 20 Dec 2026):**
- Town upgrades (cmsg_01CXrz1MQazDDtx9aw4upYFpCRBKsS58NGeGPE4PX2qCCY: "It should constantly strive to update, but at each stage, it needs to make sure it has the finances and then it needs to make sure it has the staff needs to make sure it has the guards to maintain the peace and patrol the roads"): the brick forge, the smelter, then later stages. Before each stage Tom checks the money, the staff, and enough guards to keep the peace and patrol the roads. The first step is town guards with road patrols.
- Workers who move on (cmsg_01CXrz1MQazDDtx9aw4upYFpQdqoF62vSFx8NfoTM7pjuW): workers save their pocket money. With enough savings a worker can buy a house or a farm, or change to other work. A birth trait, Enterprising (or Independence), sets how likely that is. A high skill (for example farming) pulls the worker toward that work.
- Aim (Dave, cmsg_01CXrz1MQazDDtx9aw4upYFpUydNSQpoKNVDeuf4vcioFf): "we're trying to build in traits that create personalities". Traits drive what each NPC chooses.
- Competing traits (Dave, cmsg_01CXrz1MQazDDtx9aw4upYFpHrxQLkyBQtohqsuMD1DpzL): a wish (for example "I want to farm") grows over time; an opposing trait (for example Fearful) holds it back. The traits balance each other; the worker changes direction only when one side wins out.
- AI dialogue (Dave, cmsg_01CXrz1MQazDDtx9aw4upYFp8aMphnCjXWxohdzAi2ZEHG): a new NPC's traits are rolled at random. Later the traits go to an LLM once; it gives back phrases and topics the NPC talks about when a player talks to it. Each hired staff record already keeps its traits (staff "traits" in town.json), so this can plug in later.
- Couples and houses (Dave 20 Dec 2026, cmsg_01CXrz1MQazDDtx9aw4upYFpAUrqBAyYtFp3yUrJ1ju1WL; starts after the inn is full):
  1. Tom hires new workers as an even mix of men and women, so workers can pair up as couples and share a home. BUILT (from the first hire, not only after the inn is full): `server_town.gd` `_hire` hires the one the staff has fewer of; a woman has a name from `town.json` `worker_names_women`, Body B (`women_body`) and a hair from `women_hair`. Wynn the innkeeper is a woman. Thread picks, open to Dave: the names, the hair list, Wynn, and the start from the first hire (this list says after the inn is full).
  2. When the inn is full, the town starts to give houses. The worker with the most seniority gets the first right to buy a house.
  3. Pax places a house blueprint. The builders build it like other town buildings.
  4. The worker takes a mortgage with the town and pays it from the wages until the house is paid off.
  5. The mortgage payment for each day is lower than the inn's cost for one night (Dave 20 Dec 2026, cmsg_01CXrz1MQazDDtx9aw4upYFp4dYyKv8a77VJxHEdDAj55J): about 3 copper a day, against the inn bed's 5 (Dave 20 Dec 2026, cmsg_01CXrz1MQazDDtx9aw4upYFpRdzJfd8bHWDWit4t17p8ng).
  - Built (thread picks, open to Dave; town.json "houses"; women by the women's body, is_woman): the house plan is "House (rustic)" (`data/npcs/plans/house.json`: the "Office (rustic)" plan and a second straw bed upstairs). When the inn stands and has `start_free` (2) or fewer free beds, Tom gives the next house: the most senior staff with no home (innkeepers stay at the inn), with the most senior homeless staff of the other sex as partner. A staff member of the other sex joins a single owner before a new house is placed. One house at a time, up to 12, funds for 5 days of wages. Pax takes the side streets' house lots first (`growth.house_spots`, `growth.take_lot`), then lots beside the main roads, 30 to 200 m from the founding stone, front to the road (`_house_spots`), never on the yard, a drop-off site or wet ground. Price 600 copper; each resident pays 3 copper a day in place of the inn night until it is paid. Residents sleep in their house beds upstairs (stairs walk as in the inn; the stairs ends are an assumption until a Lane A look). New hires even out men and women (`women_names`); town women wear the default body until a client change.

## Questions for Dave

1. Town piles: can a player take logs from a roadside pile free, or does the player pay the town?
2. Layout: is the rule (flat = square, uneven = roundabout, near water or steep = courtyard) correct, or does Pax pick by a preference of his own?
3. Fresh water: is 1.5 m deep enough for fishing?
4. Logging limit: workers stop at water or sand. Do they also stop at a set distance from the road, for example 50 m?
5. Inn and homes: workers eat at the town fire until an inn and homes exist. Is that correct?
6. Vendor floor: is the current purse cap (300 copper default) the right floor?
7. Stage 1 first: can I start stage 1 after you approve this plan?

- NPC same rules for dressing (Dave 23 Dec 2026): the hunter and the butcher dress a carcass only with a knife in hand. The blows are the species' blows divided by the knife's speed (carcass.json knife_speed), and each blow wears the knife one use, as a player's. A worn-out knife is gone: the hunter makes a stone knife by hand before he takes the next body out of a pit; the butcher brings a stone knife as his hire kit, then makes the next from the town's stone and sticks. A butcher with no knife and nothing to make one from first carries what he dressed before to the yard, then waits at his shop with the game in hand. Open: no skill or luck on the parts.
- NPC same rules for the fisher (Dave 23 Dec 2026): he takes a fish trap's goods at the yard and makes the trap at a bench in `fisher.make_s` (the player recipe is a workbench recipe), not at once; each fish takes `fisher.smoke_s` at the town smoker. Thread picks: the times. The smoker burns no fuel, as the player's (structures.json `smoker` has no `fuel_slot`); the butcher's `fuel` charcoal row is a thread pick.

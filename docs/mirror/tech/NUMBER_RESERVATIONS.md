# Item and recipe number reservations (BP-T61). Update BEFORE coding; Tyler keeps this file.
Current heads (generator-v2 build 791): items highest 266, next 267; recipes highest 169, next 170.
Never reuse: recipes 162, 164 (skipped). Reserved: recipe 165 = campfire pot (Sal, sal-cooking-tripod).
Next free blocks: items 267-299 = Sal; items 300-329 = Steve (fish, bed, bow rules); items 330-349 = Kathleen; recipes 170-199 = Sal; recipes 200-219 = Steve.
Claim a block here by line in the plan; if your branch needs numbers outside it, ask me once.
25 Oct 11:28 UTC: items 267 (oven) and 268 (oven_kit) = Sal (hearth/oven plan); structure state 45 = oven (Sal); blueprint ids 13 (clay hearth), 14 (oven) = Sal (ids 9-12 are the four stations in sal-hand-fine-blueprint-stations); action 49 = ACT_SHOOT and protocol 79 = ACT_SHOOT (Steve, claimed at merge).

## Snare (25 Oct, Tyler GO)
Sal: items 276 snare, 277 snare_trap; recipe 177; world state 46 (structure kind snare_trap). Next free after this: items 278, recipes 178, state 47.

## Item cut (25 Oct, Tyler GO)
Sal: items 278 beam, 279 sickle, 280 scythe (next 281); recipes 178 sickle, 179 scythe (next 180); blueprints 15 large forge, 16 master forge (next 17).

## Building tiers (25 Oct, Tyler GO)
Sal: items 350-399; recipes 180-186; blueprints 17-34; world states 47-75. Items 300-349 = Steve and Kathleen. Next free: items 400, recipes 187, blueprints 35, states 76.
25 Oct 17:55 UTC: Sal world state range extended to 47-76 (76 = thatch_doorway_open). Next free states 77. Merge note: item cut (next items 281, recipes 180) and building tiers p1 (items to 363, recipes to 186) both edit next_number; take the max (items 364, recipes 187) at merge.

## BUGLIST-001 (13 Nov 2026, construction-pieces)
Structure state 91 (`thatch_doorway_open`) is RETIRED and never reused: the Crude doorway is an open frame with no door (BUG-010); a saved one loads as `thatch_doorway` (`legacy_kinds`). New: blueprint 251, item 1255, state 291 = `thatch_roof_65` (Crude - Roof 65, BUG-011). Next free: blueprint 252, item 1256.

## BUGLIST-002 (13 Nov 2026, separate doors and empty doorway frames)
Structure states 28 (`door_open`), 82, 84, 86, 140, 142, 144, 214 and 224 are RETIRED and never reused: the nine old open twins are gone (no dead twin); each kind is in `legacy_kinds` of its doorway frame, so a saved one loads as the empty frame (state 91, `thatch_doorway_open`, was retired in BUGLIST-001). New: blueprints 252-271 / items 1256-1275 / states 292-311 = 20 empty doorway frames (double, single arched, double arched per tier; Refined has no new double); blueprints 272-299 / items 1276-1303 / states 312-367 = 28 doors (single, double, single arched, double arched per tier; shut state 312+2i, open 313+2i). Next free: blueprint 300, item 1304, structure state 368.

## GOALS-REPAIR WP-METAL (14 Nov 2026, metalworking tiers R2-R6)
R2a (PR #1092): item 1304 `improved_smelter`, blueprint 300, structure state 368. Recipes 185, 190, 191 and 192 (the old craft-queue smelts) are RETIRED and never reused; smelting is the stations' own (`src/stream/server_smelter.gd`). Next free: blueprint 301, item 1305, structure state 369.
R2b: items 1305 `copper_pickaxe`, 1306 `copper_axe`; recipes 722, 723. Next free: item 1307, recipe 724.
R3: item 1307 `iron_anvil_part` (the Iron anvil component; #827 `iron_anvil` stays the retired placed Anvil); recipe 724. Next free: item 1308, recipe 725.
R4: items 1308 `advanced_smithy`, 1309 `steel_anvil_part`; blueprint 301 (Advanced smithy); structure state 369; recipe 725 (Steel anvil). `large_forge` #93 / blueprint 201 / state 20 is now the Advanced smelter. Recipe 193 `smelt_steel` (2 Iron ingot to steel) is RETIRED and never reused: steel is the Advanced smelter's `steel` job. Protocol 121. Next free: item 1310, recipe 726, blueprint 302, state 370.
R6: items 1310 `medium_resource_bin`, 1311 `large_resource_bin`; blueprints 302, 303; structure states 370, 371. Item 1232 `open_storage_bin` / blueprint 227 / state 267 is now the Small resource bin (same id). Next free was item 1312, recipe 726, blueprint 304, state 372; see the later blocks below for the current next numbers.

## GOALS-REPAIR WP-GUIDE-UI (14 Nov 2026, tier roof panels A-35/A-36)
Block from the lead (items from 1320, blueprints from 310, states from 380, recipes from 740), clear of WP-METAL's next numbers: items 1320-1324 `log_roof_65`, `roof_section_65`, `stone_roof_65`, `brick_roof_65`, `engineered_roof_65`; blueprints 310-314; structure states 380-384 (same order). No recipes (blueprint-only, like `thatch_roof_65`). next_number is now items 1325, blueprints 315 (above every number in use); numbers below the block that nobody has used yet (items 1312-1319, blueprints 304-309, states 372-379, since R6 took 1310-1311, 302-303 and 370-371) stay free for whoever reserves them here. Next free above this block: item 1325, blueprint 315, structure state 385.

## GOALS-REPAIR WP-GUIDE-UI (14 Nov 2026, Fortified - Roof 45 and 65)
Dave (14 Nov 2026 05:29Z): "all tiers get a tier - Roof 45 and tier - Roof 65. there is no such item as just roof". Fortified had no roof: items 1325 `fortified_roof` (Fortified - Roof 45), 1326 `fortified_roof_65` (Fortified - Roof 65); blueprints 315, 316; structure states 391, 392 (385-390 are held for the A-37 roof corners' 65 degree shapes). Cost PROVISIONAL (GOALS-REPAIR A-39). No recipes (blueprint-only). Next free: item 1327, blueprint 317, structure state 393.

## GOALS-REPAIR WP-GUIDE-UI (14 Nov 2026, roof corners at both slopes A-37)
Structure states 385-390: the 65 degree shapes of the six roof corners (`thatch_roof_corner_65`, `wooden_roof_corner_65`, `log_roof_corner_65`, `stone_roof_corner_65`, `brick_roof_corner_65`, `engineered_roof_corner_65`), twin rows of the same kit, item and blueprint as each corner (states 118-122 and 220 stay the 45 degree shapes). No new items, blueprints or recipes (no catalog addition). Next free state above this block: 393 (391-392 are Fortified - Roof 45/65).
Fortified - Roof corner (lead, 14 Nov 2026; cost PROVISIONAL A-40): item 1327 `fortified_roof_corner`, blueprint 317, structure states 393 (45 degrees) and 394 (`fortified_roof_corner_65`). This thread's block runs to item 1329, blueprint 319, state 399; the map thread's starts at item 1330, blueprint 320, state 400. Next free in this block: item 1328, blueprint 318, state 395.

## GOALS-REPAIR tier pieces (14 Nov 2026, A-40)
Block from the lead: items 1330-1349, blueprints 320-339, structure states 400-419. Used: items 1330-1335 `fortified_window`, `fortified_floor` (Fortified - Ceiling), `fortified_stairs`, `fortified_fence`, `engineered_fence`, `engineered_gate`; blueprints 320-325 (same order); states 400-405 (same order) and 406 `engineered_gate_open`. No recipes (blueprint-only). next_number is now at least items 1336, blueprints 326.

## Gardening on the hoe (14 Nov 2026, tree seeds)
The coordinator gave the block items 1360-1399, blueprints 350-359 and structure states 440-459. Used here: items 1360 `birch_seeds`, 1361 `pine_cones`, 1362 `spruce_cones`, 1363 `alder_cones`, 1364 `willow_seeds`, 1365 `hardwood_seeds`, 1366 `acacia_pods`, 1367 `mangrove_propagules`, 1368 `fir_cones` and 1369 `maple_keys`. No blueprints, states or recipes are used. Dave (14 Nov 2026) ruled every tree has its own "<Tree> seed": those ten kept their ids and were renamed, and items 1370-1404 are the other 35 trees' seeds (`<species>_seed`, oak through wild_apple_sweet in flora.json order). The coordinator added items 1400-1549 to the block (checked free on dev and PR #1133); herb and plant seeds are items 1405-1471 (`<plant>_seed`, flora.json order). Dave (14 Nov 2026) ruled gardening plots come in three sizes with no tiers: item 1472 `small_garden_plot` and 1473 `large_garden_plot` (Medium is the existing `wooden_garden_plot`, item 694/695, renamed), blueprints 350 `small_garden_plot` and 351 `large_garden_plot`, structure states 440 `small_garden_plot` and 441 `large_garden_plot`. The thatch, stone and brick plots are retired (items 692-693, 696-699 kept as retired ids; blueprints 118, 120, 121 retired; states 156, 158, 159 removed, old saves load as the Medium plot). next_number is now 1474 in items.json and gathered.json; 1474-1549 stay held for gardening. Blueprints 352-359 and states 442-459 stay held for gardening.  Numbers below the block that nobody has used yet, including 1355-1359 that plumbing released, stay free for whoever reserves them here.

## Plumbing and wells (14 Nov 2026, thread "Build wooden and iron plumbing"; docs/design/PLUMBING_DESIGN.md)
Block from the coordinator, clear of the verification thread (items 1330-1349, blueprints 320-339, states 400-419) and the Journal thread (items 1320-1329, blueprints 310-319, states 380-399): items 1350-1359, blueprints 340-349, structure states 420-439. PR 1 (wells): item 1350 `primitive_well`, 1351 `advanced_well`; blueprints 340, 341; states 420, 421. `stone_well` (#713, blueprint 128, state 166) is now Improved - Well, same id. Later plumbing PRs take the rest of the block in order (wooden pipes, the Sluice and Tap open twins, Iron - Pipe tee, Iron pipe section) and one recipe number recorded here when taken. Blueprints next_number 342 (items next_number follows the highest item in use, 1370 since the tree seeds of gardening). PR 2 (wooden plumbing): items 1352 `wooden_pipe`, 1353 `wooden_pipe_elbow`, 1354 `wooden_pipe_tee`; blueprints 342-344; states 422 `wooden_sluice_open` (the Sluice's open twin, no item), 423-425 (the pipes, same order). Blueprints next_number is now 345; items stays 1370. PR 3 (stone channels and cisterns) takes no new numbers. It retires clay plumbing (Dave 14 Nov 2026: "We should remove clay plumbing altogether"): items 730 `clay_pipe`, 740, 742, 744 and blueprints 141-143 stay retired, never reused; structure states 179-181 are retired (rows kept with "retired": true, no look or water block), never reused; recipe 352 retired. **Iron plumbing is deferred to the future** (Dave 14 Nov 2026), so the block closes here: items 1355-1359, blueprints 345-349 and structure states 426-439 are RELEASED, free for whoever reserves them next; recipe 726 was never taken. Blueprints next_number stayed 345 then (gardening has since taken 350-351, see above); items next_number follows gardening's seeds (see above).

## Wood system (15 Nov 2026, TREE_WOOD_TOOLS_DESIGN.md)
Gardening is finished and in dev, so the wood system took its numbers from gardening's held but unused blocks (items 1400-1549, blueprints 350-359, structure states 440-459). Wood uses exactly these, checked against the data: items 1474 `copper_saw`, 1475 `bronze_saw`, 1476 `sawbuck`, 1477 `carving_station`, 1478 `log_double_bench`, 1479 `log_backed_bench`, 1480 `primitive_bow` (items next_number 1481); blueprints 352 `sawbuck`, 353 `carving_station`, 354 `log_double_bench`, 355 `log_backed_bench` (blueprints next_number 356); structure states 442 `sawbuck`, 443 `carving_station`, 444 `log_double_bench`, 445 `log_backed_bench`; recipes 726 `copper_saw`, 727 `bronze_saw`, 728 `saw_blocks`, 729 `primitive_bow` (recipes next_number 730). Blueprints 88 (`log_bench`) and 89 (`log_table`) are reused, not new. Phase 5 (hauling) takes the next numbers after these: items from 1481, blueprints from 356, states from 446, recipes from 730. Gardening's other held numbers (every number in its blocks above that neither gardening nor wood has taken) stay held for gardening; if phase 5 would land on one, ask the coordinator first.
Phase 5 (hauling, 15 Nov 2026): items 1481 `small_log_sled` and 1482 `small_wagon`, blueprints 356-357, structure states 446-447 (same order); no recipes. Next free: item 1483, blueprint 358, structure state 448, recipe 730.

## Backpacks and Copper nails (15 Nov 2026, Dave: "add copper nails to our items list. and implement the backpack plan.")
Taken from gardening's held items block after phase 5 (items next_number was 1483, recipes 730): items 1483 `simple_backpack`, 1484 `improved_backpack`, 1485 `quality_backpack`, 1486 `advanced_backpack`, 1487 `copper_nails`; recipes 730-733 (the four packs, same order) and 734 `copper_nails`. No blueprints or structure states. Retired, never reused: items 50 `backpack`, 767 `leather_backpack`, 983 `wicker_pack_basket`, 987 `travellers_rucksack` and their recipes 30, 361, 601, 607 (renames.json loads a saved one as its new tier). Next free: item 1488, recipe 735, blueprint 358, structure state 448.

## Torches and Tree sap (16 Nov 2026, Dave: Simple and Improved torch, tree sap; docs/design/TORCH_TREE_SAP.md)
Taken from gardening's held blocks after the backpacks (items next_number was 1488, recipes 735, states 448): items 1488 `improved_torch`, 1489 `improved_torch_doused` (retired the same day, Dave: no doused torch; the number stays taken), 1490 `improved_standing_torch`, 1491 `improved_torch_sconce`; recipe 735 `improved_torch`; structure states 448 `improved_standing_torch`, 449 `improved_torch_sconce`. Tree sap is the existing item 1115 `resin`, renamed; no number taken for it. No blueprints. Next free: item 1492, recipe 736, blueprint 358, structure state 450.

## Kilns (Dave 17 Nov 2026, thread "Make campfires leave charcoal")
Dave: "there are suppose to be 3 tiers of kilns": Primitive (stones and clay), Improved (stones, clay, iron ingots; up to 4 logs), Advanced (stones, clay, iron and steel ingots; 6 logs). The brick Kiln (item 771 `kiln`, blueprint 150, state 188) becomes the Primitive kiln, same numbers. New: items 1492 `improved_kiln`, 1493 `advanced_kiln`; blueprints 358 `improved_kiln`, 359 `advanced_kiln`; structure states 450 `improved_kiln`, 451 `advanced_kiln`. No recipes. Next free: item 1494, recipe 736, blueprint 360, structure state 452.

## Cooking stations (Dave 17 Nov 2026, thread "Plan cooking stations to replace cookware"; docs/design/COOKING_STATIONS.md)
Dave: "We dont use things like pots pans and griddles we use cooking stations", then chose the station plan. New: items 1494 `grill`, 1495 `cooking_pot`, 1496 `griddle`; blueprints 360 `grill`, 361 `cooking_pot`, 362 `griddle`, 363 `quern` (the Hand mill, item 344, is a placed station now); structure states 452 `grill`, 453 `cooking_pot`, 454 `griddle`, 455 `quern`. No new recipes: the cookware recipes kept their numbers under new ids (cook_<dish>_<station>). Retired, never reused: items 835 `copper_pot`, 1203 `clay_griddle`, 1204 `campfire_roasting_spit`, 1205 `iron_grill_grate`, 1206 `iron_frying_pan`, 1207 `iron_cauldron` and their recipes 394 (copper_pot), 465 (clay_griddle), 466 (campfire_roasting_spit), 467 (iron_grill_grate), 468 (iron_frying_pan), 469 (iron_cauldron), and recipe 221 `quern` (the Hand mill is built now). Next free: item 1497, recipe 736, blueprint 364, structure state 456.

## Mortar and pestle placed (Dave 18 Nov 2026, "Mortar and Pestle I agree with your assessment"; docs/design/MORTAR_PESTLE.md)
Item 807 `mortar_pestle` keeps its number and recipe 377 (2 Stone, crafted by hand) and becomes a placed station. New: structure state 456 `mortar_pestle`. No new items, recipes or blueprints. Next free: item 1497, recipe 736, blueprint 364, structure state 457.

## Irrigation trench (Dave 19 Nov 2026, thread "Add garden soil moisture and irrigation"; docs/design/GARDEN_MOISTURE.md)
Dave named it ("into an irrigation trench"). New: item 1507 `irrigation_trench` (items.json next_number was 1507, now 1508; gathered.json follows), structure state 457 `irrigation_trench` (dug with the hoe, no kit). Protocol 135 (coordinator), action ACT_DIG_TRENCH 83. No recipes or blueprints. Next free: item 1508, structure state 458.

## Pipes, taps and barrels (Dave 19 Nov 2026, PLUMBING_DESIGN s9; held by the coordinator)
Items 1508 `copper_pipe`, 1509 `copper_tap`, 1510 `copper_drip_head`; recipes 746 `wooden_pipe` (the pack item 1352, now made by hand), 747 `copper_pipe`, 748 `copper_tap`, 749 `copper_drip_head`; structure states 458 `copper_pipe` (a laid run), 459 `copper_tap`, 460 `copper_tap_open`, 461 `copper_drip_head`; protocol 138 (pipe_lay; 136 was held for it, 137 went to the server pick page #1312). Retired, numbers kept and never reused: items 1353 `wooden_pipe_elbow`, 1354 `wooden_pipe_tee`, 746 `iron_pipe`, 748 `iron_pipe_elbow`, 750 `iron_tap`; blueprints 342-344 and 144-146; structure states 424, 425 (load as a Wooden - Pipe run) and 182-184. Next free: item 1511, recipe 750, structure state 462, protocol 139.

Pipes follow-up (Dave 19 Nov 2026 20:11Z, the tap is drunk from and fills containers): structure state 460 `copper_tap_open` retired before any release (kept, never reused; loads as `copper_tap`). No new numbers.

## Bog iron ore (Dave 19 Nov 2026, thread "Show bog iron deposits"; PR #1316)
Dave: "it should be its own lumpy redbrown rock as Bog Iron ore. then it takes two to smelt into an ingot." New: item 1511 `bog_iron_ore` (1508-1510 went to pipes #1306; items.json and gathered.json next_number 1512). Smelting jobs `bog_iron` and `bog_steel` (structures.json, named, no numbers). No recipes, blueprints, states, actions or protocol.

## Chests by nail tier (Dave 21 Nov 2026, "we should have a chest size for each tier of nails"; docs/design/CHEST_TIERS.md)
Items 1512 `small_chest` and 1513 `steel_nails` (coordinator gave 1512-1515; 1514 and 1515 unused, handed back); items.json and gathered.json next_number 1514. Recipe 750 `steel_nails`. Blueprint 364 `small_chest`. Structure state 462 `small_chest`. Next free: item 1514, recipe 751, blueprint 365, structure state 463.


## Meteorites (Dave 21 Nov 2026, "they break into iron chunks that count as iron ingots"; docs/design/COPPER_ROCKS.md MT-1)
New: item 1517 `iron_chunk` (items.json and gathered.json next_number 1518). No recipes, blueprints, states, actions or protocol. Next free: item 1518.

## Wetland plants (Dave 21 Nov 2026, "make fens, bogs and swamps stand out"; PR #1422, BugsList 113)
Items 1514 `cattail_seed`, 1515 `tussock_sedge_seed`, 1516 `moss_hummock_seed` (Bog moss spores): 1514 and 1515 handed back by the chests, then 1516; items.json and gathered.json next_number 1517. Flora entries 161 `cattail`, 162 `tussock_sedge`, 163 `moss_hummock`, 164 `dead_tree` (flora.json next_id 165). No recipes, blueprints or structure states. TERRAIN_VERSION 79 (fen, bog and swamp ground looks). The Wicker basket (BugsList 112) is the existing Basket renamed and took no numbers. Protocol 147 is held by the animals PR #1433; no protocol was used by the bellows (#1424) or the smithy fuel slot (#1428), whose world-row extras need none. Checked against dev f616eec2 data files: next free item 1517, recipe 751, blueprint 365, structure state 463, flora 165, protocol 148, TERRAIN_VERSION 80.

## Goblin camp's own cave (Dave 21 Nov 2026, "couldn't we just make a new cave for the goblin camp"; PR #1456)
TERRAIN_VERSION 80 (reserved for #1456 by the coordinator): the Ragtooth camp's cave is worked out at load (camp_caves.gd), so the caves carved in the blocks change and the starter cache is rebuilt for stamp 80. No items, recipes, blueprints, structure states, flora or protocol. Next free TERRAIN_VERSION 81 (reserved for the ore plan, which has not used it: #1469 changes no terrain).

## Resource distribution finds (coordinator decision D-ORE-1, 21 Nov 2026, under Dave's rule that agents' questions go to the coordinator; docs/design/RESOURCE_DISTRIBUTION.md)
Items 1518 `gold_nugget`, 1519 `silver_ore`, 1520 `amethyst`, 1521 `garnet`, 1522 `agate` (coordinator gave 1518-1522, checked against dev and the open PRs #1455 to #1461; items.json and gathered.json next_number 1523). No recipes, blueprints, states, actions or protocol. Next free: item 1523.

## Storage barrel and Water barrel (Dave 22 Nov 2026 20:24Z)
Item 1545 `storage_barrel` (items.json and gathered.json next_number 1546). Blueprint 365 `storage_barrel` (next_number 366). Structure state 463 `storage_barrel`. The Barrel (`wooden_barrel`, state 133, blueprint 98) is renamed Water barrel. No recipes, actions or protocol. Next free: item 1546, blueprint 366, structure state 464.

## Chicken coops and Live chicken (Dave 2 Dec 2026, R-ANIMAL-CHICKEN-COOP)
Items 1556 `live_chicken`, 1557 `crude_chicken_coop`, 1558 `rustic_chicken_coop`, 1559 `sturdy_chicken_coop`, 1560 `superior_chicken_coop`, 1561 `engineered_chicken_coop`, 1562 `fortified_chicken_coop` (items.json and gathered.json next_number 1563); the Refined coop is the existing placeholder item 840 `chicken_coop`. Blueprints 367 to 373 (next_number 374). Structure states 467 to 473. No recipes, actions or protocol. Next free: item 1563, blueprint 374, structure state 474.

## Live rabbit, Live pheasant, Live grouse (Dave 4 Dec 2026, R-HUNT-STICK-LIVE)
Items 1584 `live_rabbit`, 1585 `live_pheasant`, 1586 `live_grouse` (items.json and gathered.json next_number 1587). 1587 to 1589 were held for this and are not used. No recipes, blueprints, structure states, actions or protocol. The cages work holds items 1590 to 1593, blueprints 375 to 378, structure states 480 to 483.

## Cages (Dave 4 Dec 2026, R-ANIMAL-CAGES)
Items 1590 `rabbit_cage`, 1591 `wicker_bird_cage`, 1592 `wooden_bird_cage`, 1593 `iron_bird_cage` (coordinator gave 1590-1593; items.json and gathered.json next_number 1594). Blueprints 375 to 378, the same keys (next_number 379). Structure states 480 to 483, the same keys. No recipes.

## Tent (Dave 4 Dec 2026, R-BUILD-TENT)
Item 1595 `tent` (items.json and gathered.json next_number 1596). Blueprint 380 `tent` (next_number 381). Structure state 485 `tent`. No recipes, actions or protocol. Next free: item 1596, blueprint 381, structure state 486.

## Coop tiers (Dave 4 Dec 2026, R-ANIMAL-COOP-TIERS)
Items 1596 `pheasant_egg`, 1597 `grouse_egg`, 1598 `whole_chicken` (coordinator gave 1596-1598; items.json and gathered.json next_number 1599). Recipes 769 `boil_pheasant_eggs`, 770 `boil_grouse_eggs` (next_number 771). No blueprints, states or actions. Items 1599 to 1610 are held for the breeding PR (males, young birds, chicks).

## Coop breeding (Dave 4 Dec 2026, R-ANIMAL-COOP-BREEDING)
Items 1599 `live_rooster`, 1600 `live_pheasant_cock`, 1601 `live_grouse_cock`, 1602 `young_hen`, 1603 `young_rooster`, 1604 `young_pheasant_hen`, 1605 `young_pheasant_cock`, 1606 `young_grouse_hen`, 1607 `young_grouse_cock`, 1608 `chick`, 1609 `pheasant_chick`, 1610 `grouse_chick` (coordinator gave 1599-1610; items.json and gathered.json next_number 1611). No recipes, blueprints, states or actions.

## Roof inside corners (Dave 5 Dec 2026, R-BUILD-ROOF-INSIDE-CORNER)
Items 1613 to 1626, blueprints 383 to 396 and structure states 488 to 501, in this order: `thatch_roof_valley`, `thatch_roof_valley_65`, `log_roof_valley`, `log_roof_valley_65`, `wooden_roof_valley`, `wooden_roof_valley_65`, `stone_roof_valley`, `stone_roof_valley_65`, `brick_roof_valley`, `brick_roof_valley_65`, `engineered_roof_valley`, `engineered_roof_valley_65`, `fortified_roof_valley`, `fortified_roof_valley_65` (items.json and gathered.json next_number 1627, blueprints next_number 397). Items 1611 and 1612, blueprints 381 and 382 and states 486 and 487 were taken by other threads the same night. No recipes, actions or protocol. Next free: item 1627, blueprint 397, structure state 502.
## Sleighs (Dave 4 Dec 2026, R-HAUL-SLEIGHS)
Item 1611 `log_sleigh` (items.json and gathered.json next_number 1612), blueprint 381 (next_number 382), structure state 486. The Small log sled keeps its id `small_log_sled`, item 1481, blueprint 356 and state 446, renamed Small sleigh. No recipes or actions.

## Rabbit breeding (Dave 5 Dec 2026, R-ANIMAL-RABBIT-BREEDING)
Item 1612 `young_rabbit` (coordinator gave 1612; 1611 is the sleighs thread's log_sleigh; items.json and gathered.json next_number 1613). No recipes, blueprints, states or actions.

## Gable ends (5 Dec 2026, coordinator under Dave's overnight order; ideas triage line 4)
Items 1627 to 1640 and blueprints 397 to 410, in this order: `thatch_gable`, `thatch_gable_65`, `log_gable`, `log_gable_65`, `wooden_gable`, `wooden_gable_65`, `stone_gable`, `stone_gable_65`, `brick_gable`, `brick_gable_65`, `engineered_gable`, `engineered_gable_65`, `fortified_gable`, `fortified_gable_65` (items.json and gathered.json next_number 1641, blueprints next_number 411). Structure states 502 to 529: each of those followed by its second-row shape (`<id>_2`). No recipes, actions or protocol. Next free: item 1641, blueprint 411, structure state 530.

## Bridges (Dave 5 Dec 2026, R-BUILD-BRIDGES)
Coordinator gave items 1661 to 1670, blueprints 411 to 420 and structure states 532 to 541 for the bridges thread (Crude 5 m, then Rustic, Refined and Sturdy at 5, 10 and 20 m). All taken: item 1661 `crude_log_bridge`, blueprint 411, state 532; items 1662 to 1670, blueprints 412 to 420 and states 533 to 541, in that order, `rustic_log_bridge_5/_10/_20`, `refined_board_bridge_5/_10/_20`, `sturdy_stone_bridge_5/_10/_20` (items.json and gathered.json next_number 1671, blueprints 421). No recipes, actions or protocol.

## Log raft (Dave 13 Dec 2026, R-SEA-LOG-RAFT)
Item 1693 `log_raft` (above the rake thread's 1689 to 1692; items.json and gathered.json next_number 1694), blueprint 427 (next_number 428), structure state 550, action ACT_RAFT 95, protocol 184, rpc `raft_captain`. No recipe: the raft is a hammer blueprint (coordinator decision, `design/LOG_RAFT.md` 5.11).
Reserved 13 Dec 2026 by the raft thread for the coordinator: raft step 2 takes no new numbers. Raft step 3 (damage, repair, break-up): item 1694, blueprint 428, state 551. Canoe: item 1695, blueprint 429, state 552. items.json and gathered.json next_number becomes 1696, blueprints 430, as each is taken.

## Outrigged Canoe (Dave 13 Dec 2026, R-SEA-OUTRIGGED-CANOE)
Item 1695 `outrigged_canoe` (raft step 3 has 1694; items.json and gathered.json next_number 1696), blueprint 429 (raft step 3 has 428; next_number 430), structure state 552 (raft step 3 has 551). No new action or protocol: the raft system (ACT_RAFT 95) serves it. Design `design/OutriggedCanoe.md`.

## Local rain (Dave 13 Dec 2026, R-WORLD-CLIMATE-LATITUDE C3)
Protocol 185 `wet_here` (#2560). 184 is the log raft's (#2553). No items, recipes, blueprints, structure states or actions. Next free protocol: 186.

## Sharpening progress (Dave 14 Dec 2026 play-test)
Protocol 186 `sharpening` (#2574), server to client. No items, recipes, blueprints, structure states or actions. Next free protocol: 187.

## New wall sizes, PR 1 (Dave 13 to 14 Dec 2026, R-BUILD-WALL-SIZES, `design/newWallPlan.md` section 9)
Wall 2x2 and Wall 2x1 for the seven tiers, in this order (Crude 2x2, Crude 2x1, Rustic 2x2, Rustic 2x1, Refined, Sturdy, Superior, Engineered, Fortified): items 1698-1711 (`thatch_wall_2x2` ... `fortified_wall_2x1`; items.json and gathered.json next_number 1712), blueprints 430-443 (next_number 444), structure states 555-568. No recipe, no kit: the hammer builds them. PR 2 takes the next numbers for Window 2x2, Pillar 2 m and Pillar 1 m (21 of each): items from 1712, blueprints from 444, states from 569.

## New wall sizes, PR 2 (Dave 13 to 14 Dec 2026, R-BUILD-WALL-SIZES, `design/newWallPlan.md` section 8 item 2)
Window 2x2, Pillar 2 m and Pillar 1 m for the seven tiers, in this order for each tier (Crude, Rustic, Refined, Sturdy, Superior, Engineered, Fortified): items 1712-1732 (`thatch_window_2x2`, `thatch_pillar_2m`, `thatch_pillar_1m`, `log_window_2x2` ... `fortified_pillar_1m`; items.json and gathered.json next_number 1733), blueprints 444-464 (next_number 465), structure states 569-589. No recipe, no kit: the hammer builds them. Next free: item 1733, blueprint 465, structure state 590. PR 3 (the saved-world load step) takes no number; the save header gets the flags `walls_4m` and `walls_4m_notes`, and a structure row gets a 26th column `paid_cost`.

## Square timber beams (Dave 19 Dec 2026, R-BUILD-BEAMS)
Items 1771-1778, blueprints 477-484, structure states 601-608, in this order: `log_beam_2m`, `log_upright_beam_2m`, `log_beam_4m`, `log_upright_beam_4m`, `log_beam_8m`, `log_upright_beam_8m`, `log_beam_12m`, `log_upright_beam_12m` (items.json and gathered.json next_number 1779, blueprints next_number 485). No recipe, no kit: the hammer builds them. Next free: item 1779, blueprint 485, structure state 609.

## Triangle foundations and ceilings (Dave 19 Dec 2026, R-BUILD-TRIANGLES)
Items 1779-1791, blueprints 485-497, structure states 609-621, in this order: `thatch_triangle_foundation`, `log_triangle_foundation`, `wood_triangle_foundation`, `stone_triangle_foundation`, `brick_triangle_foundation`, `engineered_triangle_foundation`, `fortified_triangle_foundation`, `log_triangle_ceiling`, `wood_triangle_ceiling`, `stone_triangle_ceiling`, `brick_triangle_ceiling`, `engineered_triangle_ceiling`, `fortified_triangle_ceiling` (items.json and gathered.json next_number 1792, blueprints next_number 498). No recipe, no kit: the hammer builds them. Next free: item 1792, blueprint 498, structure state 622.

## Triangle roofs (Dave 20 Dec 2026, R-BUILD-TRIANGLES)
Items 1797-1810, blueprints 498-511, structure states 622-635, in this order, Roof 45 then Roof 65 for each tier: `thatch_triangle_roof`, `thatch_triangle_roof_65`, `log_triangle_roof`, `log_triangle_roof_65`, `wood_triangle_roof`, `wood_triangle_roof_65`, `stone_triangle_roof`, `stone_triangle_roof_65`, `brick_triangle_roof`, `brick_triangle_roof_65`, `engineered_triangle_roof`, `engineered_triangle_roof_65`, `fortified_triangle_roof`, `fortified_triangle_roof_65` (items 1792-1796 are the beast master's animals; items.json and gathered.json next_number 1811, blueprints next_number 512). No recipe, no kit: the hammer builds them. Next free: item 1811, blueprint 512, structure state 636.

## Barn doorway and barn doors (Dave 20 Dec 2026, R-BUILD-BARN-DOORS)
Items 1811-1812, blueprints 512-513, structure states 636-638: `log_barn_doorway` (item 1811, blueprint 512, state 636), `rustic_barn_door` (item 1812, blueprint 513, states 637 shut and 638 open).

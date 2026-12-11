# Current Bugs

**The one bug list** (Dave, 25 Nov 2026: one bug list instead of five). Every bug goes here, whoever finds it: Dave's play, a tester's report, a robot play-tester, a test or a rule check (`tools/check_dave_rules.py`). Each new entry opens with **Found by** (Dave / tester, QA #n / robot / test / rule check), the date and the words of whoever found it, then **Status**. When its fix is merged in dev with its gate passed, the entry moves to [BugsList_Fixed.md](BugsList_Fixed.md); it comes back here only if Dave or a tester reports it again (R-TEAM-CLOSE-FIXED). Nothing waits on Dave's play check.

Where the rest lives, so nothing is listed twice:
- Tester reports arrive as issues in DynastyALWL-QA. A valid one gets an entry here naming its issue; the issue is closed with "Fixed in build N" once a build carries the fix.
- Work that is not built yet and is not a bug: [docs/TODO.md](docs/TODO.md).
- Dave's rulings: [docs/RULINGS.md](docs/RULINGS.md). A bug against a ruling names its R- key.
- The coordinator's play-test notes keep Dave's words as he said them; each bug in them is entered here by a thread.

## Work rhythm (Dave, 7 and 9 Dec 2026)

- **Fixed stays open two weeks** (7 Dec): when we think a QA bug is fixed, a note on its issue says so and in which build, and the issue STAYS OPEN. Close it as resolved only after about two weeks with no new report of the same problem on a newer build.
- **10 bugs, then 2 ideas** (9 Dec: "for every 10 bugs we fix we implement 2 ideas. this keeps it to 80/20 split for dev and improvement"). Approved ideas waiting (9 Dec): QA #106, #107, #108, #109, #114, #115, #116, #117, #118, #119, #123.
- **Count since 9 Dec 15:37Z:** 9 bugs fixed (rustic costs #2420, Dave's five play-test fixes #2421, QA #102, #110, #111), then the first 2 ideas started 9 Dec 20:03Z on the coordinator's word: QA #119 (hotbar durability) first. Count restarts at 0 after the 2 ideas. Ranked list: /mnt/project-files/triage/OPEN_BUGS_9DEC.md.

## Priority order (Dave 2 Dec 2026: "the older the wish or the bug the higher the priority")

Bugs, oldest first. Tester ideas and wishes are not built until Dave says so (R-TEAM-IDEAS-WAIT, 3 Dec 2026): they wait under "Ideas waiting on Dave"; the entries below this list keep their detail. Open tester issues are in DynastyALWL-QA; fixed ones there carry the label "fixed" or "addressed".

No open tester bugs with no merged fix (3 Dec 2026): every bug issue in DynastyALWL-QA is labelled "fixed" or "addressed", and entries 218 and 219 moved to the fixed list. Dave, 3 Dec 2026: "Make sure not to refix bugs that we have already fixed": a report filed against a build older than its fix is already fixed; label it and leave it.

Open tester bugs (TINY, build 12155, triaged on dev 7b0c400b, 5 Dec 2026), oldest first:
- Entry 238, QA #40: fire and water sounds now and then stay loud far from their source. Owner: this thread (Fix open bugs and tester reports).
- Entry 239, QA #41: the shovel is held by the spade. Owner: Use the new models in game.
- Entry 240, QA #43: in the pack, E eats the food under the mouse but not after a left click on it. Owner: Fix blueprint targeting under the reticle.
- Entry 241, QA #44 (major): waking at camp after passing out in water puts the player under the ground, bouncing and hurt. Owner: Fix waking up under the ground.
- Entry 242, QA #45: the shovel's Raise said to keep raising with no soil or clay left (stone unused); needs a server test. Owner: Build mine shafts and ore veins.
- Entry 243, QA #47: repeated "Error loading voxel block" in the client log (may go with #44). Owner: Fix waking up under the ground.
- Entry 244, QA #48: an 11 s and a 4 s freeze on first load, nearly all draw time. Owner: this thread, after a Lane A measure of 12155 against dev.

Low (test only): entry 245, test_playability_bot step 11 (health 68) flake: cause found, fix in review (11 Dec).

Already in dev, not in 12155: QA #42 map waypoints (entry 223, PR #2256).

Open, after the bugs now in work (Dave, 3 Dec 2026):
- Entry 225: item looks found by the look audit (owner: item looks thread).

Ideas waiting on Dave:
- QA #51 (sensible): 3 to 5 s with no damage after a respawn, as a safety net beside the fix of entry 241.
- QA #49 (sensible, release side): choose the install folder in the installer.

Reports that conflict with how the game is built (for Dave):
- QA #46: ground dug out from under raised ground stays floating; the ground has no gravity by design.
- QA #50: drop part of a stack; already in the game (Shift+D drops one, S splits), only the hint is missing.

Needs Dave (big, or his design or art):
- Entry 158, QA #15: the throat shows under the gambeson collar when chopping; needs proper garment models.
- QA #11: stealth gear, charms and potions; a concept to work out.
- QA #21: review how plants give seeds (carrots seed in year 2); the document on how plants reproduce is in dev (entry 237, PR #2263) for Dave to judge.

## 245. test_playability_bot step 11 flake (Lane B)

Low. On Lane B, test_playability_bot sometimes fails at step 11 with health 68, and passes when rerun at the same head. Seen on #2438, #2447 and #2459 (10 Dec 2026). Cause (11 Dec): the bot stood 2 m from the tree it felled; a new hand's tree falls any way half the time (QA #105 aim, seeded by the clock), and one falling back on it took 40 health (drops.json felling.crush). Fix, test only: the bot steps 25 m clear before the tree lands.

## 238. Fire and water sounds stay loud far away (QA #40)

**Found by:** TINY, [QA #40](https://github.com/DSul3791/DynastyALWL-QA/issues/40), build 12155, 5 Dec 2026: "Fire and water sounds intermittently remain excessively loud after the player has travelled a considerable distance away". **Owner: this thread (Fix open bugs and tester reports). Status: open.** Logs with the sound diagnostics are on the issue.

## 239. The shovel is held by the spade (QA #41)

**Found by:** TINY, [QA #41](https://github.com/DSul3791/DynastyALWL-QA/issues/41), build 12155, 5 Dec 2026. **Owner: Use the new models in game. Status: open.**

## 240. E does not eat after a left click on food in the pack (QA #43)

**Found by:** TINY, [QA #43](https://github.com/DSul3791/DynastyALWL-QA/issues/43), build 12155, 5 Dec 2026: E eats the food under the mouse, but after a left click on it E does nothing; right click, Use still works. **Owner: Fix blueprint targeting under the reticle. Status: open; check on dev first (inventory_view.gd changed a lot since 12155).**

## 241. Waking at camp after passing out in water: under the ground, bouncing and hurt (QA #44)

**Found by:** TINY, [QA #44](https://github.com/DSul3791/DynastyALWL-QA/issues/44), build 12155, 5 Dec 2026: "the player spawns partially underground. The character repeatedly bounces above and below the terrain, sustaining damage with each bounce"; health fell to 11. Reproduced several times. **Owner: Fix waking up under the ground. Status: open, major.**

## 242. Shovel Raise without soil or clay (QA #45)

**Found by:** TINY, [QA #45](https://github.com/DSul3791/DynastyALWL-QA/issues/45), build 12155, 5 Dec 2026: raising went on after soil and clay ran out while 39 stone stayed unused. The server's raise (server_items.gd, digging.json "fill": soil, sand, gravel, clay, stone) stops with "Nothing to fill with" on an empty pack, so the path that let it go on is not found by reading; it needs a server test. Digging ground always gives soil, clay or stone by design. **Owner: Build mine shafts and ore veins. Status: open.**

## 243. "Error loading voxel block" repeated in the client log (QA #47)

**Found by:** TINY, [QA #47](https://github.com/DSul3791/DynastyALWL-QA/issues/47), build 12155, 5 Dec 2026 (load_block_data_task.cpp:80, two sessions). May go with entry 241. **Owner: Fix waking up under the ground. Status: open.**

## 244. Freezes on first load (QA #48)

**Found by:** TINY, [QA #48](https://github.com/DSul3791/DynastyALWL-QA/issues/48), build 12155, 5 Dec 2026: 11.5 s and 4.4 s, 11.15 s of it draw, GTX 1070. Likely shader compiling on first load. **Owner: this thread, after a Lane A measure of 12155 against dev. Status: open, low (once, while loading).**

## 225. Item looks: the look audit's findings

**Found by:** look audit, 3 Dec 2026 (/mnt/project-files/fibre-icons/LOOK_AUDIT_3DEC.md); Dave asked for them on the bug list, to be fixed after the bugs now in work. **Status: open. Owner: item looks thread.**

1. A dead grouse, songbird, frog and seal are drawn as a deer (fix in PR #2189).
2. Whole catches (grouse, rabbit, fox, pheasant, live chicken) are drawn as a flat hide.
3. Big weapons share the small one's look: battleaxe, greataxe, greatsword, warhammer, maul, lance, pike, bolts, buckler.
4. Different items share one look: hook and toggle, skewer and meatballs, dark and plain lantern, large and small blocks, shovel sizes.
5. Pit traps and the pit cover are a plain box.
6. The obsidian knife and stone adze lie on the ground as a crate.
7. 12 items are still the grey lump.
8. 22 horse gear items have no pack icon.
9. 9 wagons and carriages have no look or icon.
10. About 20 building pieces have no icon.
11. 7 cookware and food items have no icon.
12. 5 bags and odds have no icon.

## Intended experience

The hoe should make preparing land predictable and convenient. The player can level a building site, prepare a garden in one deliberate action, or plant an orderly patch using available supplies. Terrain changes must respect buildings and obstacles. Mining should visibly use up a rock rather than provide an endless supply.

The existing entry numbers are retained for tracking. Detailed behaviour has one home below; cross-references replace repeated instructions.

## 82. Bandit camps: the toll (part 4a, switched on)

**Status: Part 4a switched on (Dave, 2 Dec 2026: "turn on the Bandits and lets see how they work", R-BANDIT-TOLL-ON); not yet played. Part 4b in entry 83.** Turned on with it: a camp with no player road near (every camp Edda names) meets players within 80 m of its fire (`toll.camp_watch_m`); no new toll at night; a paid toll counts the goal "Pay a bandit's toll". Before: Dave's agreed default, 19 Nov 2026 (docs/design/BANDIT_CAMPS.md stage 4a; part 5 is entry 79, part 5b entry 81). Built behind `robbery.enabled` false in data/npcs/bandits.json: with it off no toll is asked, no one is charged for refusing and nothing is taken from a player (the coordinator, 20 Nov 2026: turning it on is Dave's decision alone). Part 4a is PR #1359, merged to dev at 213784d5 (head e17c325e) after independent review (3 rounds; the first found the talk window left open when a toll ended, the second a payment taken after the last bandit died, both fixed; final PASS on the exact head). Lane A (Dave's PC): the first run on 8d6e7490 passed every test but showed 1 new warning (a test lambda parameter named like a local below it), fixed; on the exact head import 0 errors, 30 of 30 selected tests passed, 0 script errors, test_bandit_sites among them with its switch-off checks; warnings 381 equal to dev, zero new. No protocol, item or client change (it uses the NPC talk window). Not yet played, and cannot be until the switch is on.

Dave, 19 Nov 2026: "I agree with all 5 bandit ideas" (toll first, then attack, among them; entry 64).

**Required outcome (with the switch on):** a player within 60 m of the road point by an awake camp, once a game day, is met by up to two of its bandits, who walk up and stop 4 m off. The talk window asks "N copper to pass" (5 copper by the camp's top level) with Pay and Refuse. Paying takes the coins and the bandits go back to the fire. Refusing, not having the coins, no answer in 30 s or walking 20 m on brings the ordinary charge (harmless: health stops at the floor). They never follow past 400 m from their fire. With the switch off (as shipped) none of this happens.

**Acceptance:** with the switch off, walk past a camp's road: nobody comes and nothing is asked. Once Dave turns it on: walk past: two bandits come and the window asks the toll; pay and they leave you; the next game day refuse and they come at you.

Not done: robbery is entry 83 (part 4b), switched on with it. The player-list limit and the walk-on, leash, leaving and give-up tests came with part 4b. What is still open is in docs/design/BANDIT_CAMPS.md ("Left open when robbery.enabled was turned on"). The once-a-day memory is not saved (a restart may ask again the same day). The talk window holds the player while open.

Assumed on Dave's behalf (provisional, docs/design/BANDIT_CAMPS.md): BANDIT-30 toll 5 copper a level of the camp's strongest bandit, once a game day per character; BANDIT-31 up to 2 bandits within 60 m of the camp's road point, stopping 4 m off; BANDIT-32 Refuse, no coins, 30 s without an answer or 20 m walked on: they charge; BANDIT-33 leash 400 m from their fire.

## 83. Bandit camps: robbery into the camp's stash (part 4b, switched on)

**Status: Part 4b switched on with the toll (Dave, 2 Dec 2026, R-BANDIT-TOLL-ON); not yet played; stacks worth nothing are never taken.** Before: Dave's agreed default, 19 Nov 2026 ("beaten and robbed but left alive"; docs/design/BANDIT_CAMPS.md stage 4b; part 4a is entry 82). The coordinator, 20 Nov 2026, provisional on Dave's behalf: a smaller first cut, the stash saved with the camp instead of a chest, carts left out; a player's stolen things must never be destroyed. Built behind the same `robbery.enabled` false: with it off nothing is taken and no blow changes. Part 4b is PR #1362, merged to dev at 2c5f3a8a (head f7ce8b95) after independent review (4 rounds; the first three found ways stolen items could be lost: the pack not saved after a robbery, a dropped stash ageing away, unlaid pieces destroyed with the camp's row, the camp file written in place; all fixed; final PASS on the exact head). Lane B (David4) on the exact head: 212 of 212 selected tests passed (208 fast, 4 timing), 0 script errors, test_bandit_sites and the save and load tests (test_items_persistence, test_save_compat, test_persistence_drills, test_area_saves among them) passing; warnings 381 equal to dev; join smoke clean. No protocol, item or client change. Not yet played, and cannot be until the switch is on.

Dave, 19 Nov 2026: "I agree with all 5 bandit ideas" (beaten and robbed but left alive among them; entry 64).

**Required outcome (with the switch on):** only a bandit sent on a player's refused toll (entry 82) robs, and only when his charge leaves that player at the floor: he takes the 2 most valuable stacks of the pack, whole, with their wear and make; never the item in hand, a bag holding things or coins. The player is told to clear the camp to get them back. They are saved with the camp at once, and lie by its fire as ordinary items that never age away when the camp is cleared, dissolves or goes back to sleep. Switched off (as shipped) nothing is taken.

**Acceptance:** with the switch off, refuse nothing (no toll is asked) and fight a camp: nothing leaves your pack. Once Dave turns it on: refuse a toll and let the bandits beat you down: two stacks go and you are told; clear the camp: they lie by its fire; restart the server first: they are still there.

Not done: no stash chest (the stash is not seen until it drops); unattended carts are not robbed; quest items are not excluded by name (none exist). What is still open is in docs/design/BANDIT_CAMPS.md ("Left open when robbery.enabled was turned on").

Assumed on Dave's behalf (provisional, docs/design/BANDIT_CAMPS.md): BANDIT-34 at the floor after a refused toll, the 2 most valuable stacks, not the item in hand, a full bag or coins; BANDIT-35 the stash saved with the camp, dropped by the fire when it is cleared, dissolves or sleeps.

## 157. Floating objects and water standing in walls; rivers show two water levels and the bed through the water

**Priority** (Dave, 26 Nov 2026: "lets put it on the priority list"; R-CORE-GROUND-WATER-FIRST). Dave, 26 Nov 2026: "rivers looking like there are two different water levels and you can see right under them like there is no water", reported several times with pictures and coordinates (x 57864 z 71571, x 52986 z 68328, x 54101 z 69709). PR #1887 (in dev) changed the shallow bank fade; whether it covers this was never seen on screen. The river part is fixed by PR #2023 (merged at f559c1dc): a lake no longer lifts the river leaving it to its own level out to the chunk edge, which was the second, higher sheet with bare sand between at x 57864 z 71571. The hairline seam left along that chunk border (Dave 27 Nov: "in this case it has to be gone") is gone with PR #2026 (merged at 562cf561): each chunk sheet takes its drawn neighbour's edge, and the seam probe measured 0.000 m across the border. The 6 Nov spots (x 52986 z 68328, x 54101 z 69709) have no saved water on dev 27 Nov. The floating objects were not reproduced on dev (QA #17 below). Not yet played.

**Found by:** tester, [QA #17](https://github.com/DSul3791/DynastyALWL-QA/issues/17), build 10587, 25 Nov 2026: "floating objects / water held up by force-fields". **Status: Not reproduced on dev - reopen if reported again on a newer build.** Lane A hunted on dev (b52c401d, then 5e8c766a, 28 Nov 2026) at the spawn, three river spots and a 20-dig hole: no wall of water and nothing floating. The water wall was likely the second, higher river sheet that #2023 and #2026 removed after build 10587. Dug soil rests on the ground (drawn y 3.37 on collision ground 3.37; side pictures qa17_pile_side.png, qa17_pile_sidehigh.png). The tester's pictures (14-1, 14-2) could not be reached.

## 158. Animation: the character looks around too much, chopping arms come loose, no running jump

**Found by:** tester, [QA #15](https://github.com/DSul3791/DynastyALWL-QA/issues/15), build 10587, 25 Nov 2026: "character still looking around too much / log chopping animation limbs not attached / jumping animation odd / no running jump". **Status: Partly fixed - the leftover below waits for proper garment meshes (a Dave art question).** Looking around: the idle holds Dave's Idle on its first frame with breathing (PR #1943). Jumps: the jump, fall and land come from Dave's running-jump clip, and a running landing keeps its pace (#1943). Chop: the clothes no longer come apart. Each joint a garment covers gets a ball of its colour (#1946). On Dave's body a sleeved garment also hangs a fitted cloth layer that bends with his skin (#1951), made on a worker (#1955, entry 162). The chest pieces are turned, deepened and set back to fit his back, and the gambeson's quilting and the shirt's lacing lie on the chest (#1958; a shoulder mantle was tried and dropped as a hump, and a band up the gambeson's neck was dropped as a neck brace). Not yet played.

**Known, left for proper garment meshes (a Dave art question; the rigid pieces cannot do these):** with the arm raised in the chop, the throat shows bare under the gambeson's collar (project files qa15g_chop_gambeson_t0.1_y90.png, qa15g_sheet_chop_gambeson.jpg); the gambeson's chest reads as a squared block from the side, the shirt a little (qa15g_idle_gambeson_y270.png, qa15g_sheet_idle_gambeson.jpg, qa15g_sheet_idle_linen_shirt.jpg). The mail shirt looks right. **Gambeson's own shape (Dave, 28 Nov 2026, "get them"; no model to hand):** on Dave's body the gambeson's chest is now its fitted layer, 3 cm out from the skin, with no rigid tube (the squared block is gone); its quilting is drawn in its own "quilted" cloth (channels 5 cm apart, puffed, stitched seams) and a shirt under it shows no chest pieces through it; the mail shirt's layer moved out to 3.6 cm, over it. Far bodies keep the tube. Not yet played. The same tester said the character looked around too much in build 9257 (QA #8, about the creator's doll).

## Rewrite interpretation

Dave requested this rewrite around the intended experience rather than a literal transcript. The following implementation clarifications are interpretations, not additional verbatim directives: rock volume represents physical size; resource depletion survives reload; previews stay within the game viewport; placement validates before changing terrain; obstacle checks cover the garden blend; and occupied planting positions cannot receive duplicates. These support the described behaviour without introducing new items, recipes or progression systems.

## Assumed on Dave's behalf (provisional values, for review)

- D-TRAP-1 to D-TRAP-3 (entry 132, coordinator): goal "Snare a rabbit" and away catches with limits; rabbits 0.7 and deer 0.5 active at night; players' worn paths (stage 2c, not built yet) shown to everyone at half the animal rate on a cheap grid, fading over about a game week; the sun clock for animals only. Provisional values TR-1 to TR-8 in docs/design/ANIMAL_ROUTINES_TRAILS_TRAPPING.md. How many moose and elk a player sees is to tune after Dave plays.
- CT-1 (entry 111): the copper chest is the Small chest, 24 slots. Chest slots go in six-slot rows, so 27 would leave half a row. That made it the same size as the Crude - Chest, retired since (entry 112). The Small chest is built with a hammer from copper nails and needs no twine. Its lid lifts off, because there are no copper hinges.
- CT-2 (entry 111): Dave's "superior" chest is the existing Ornate - Chest, since Ornate is the top furniture grade. It keeps its Iron hinges, because there are no steel hinges.
- CT-3 (entry 111): the Fine - Chest is in the iron tier, so it takes Iron nails or better and Iron hinges. Nothing else about it changed.
- CT-4 (entry 111): Steel nails are 1 Steel ingot to 100 at the brick forge, level 3, value 2.
- CT-5 (entry 111): only the chests are tiered. The other buildings that use nails (about 40) take bronze nails or better.
- CT-6 (entry 112): the knife's store is the existing Basket renamed Wicker basket, keeping its cost (8 Stick, 4 Twine) and 6 slots. The Wicker - Chest is hidden and locked rather than retired, because the server tests use it as their plain container. The goblin camp's chest prop is a Small chest (Dave 20 Nov 2026: "a small chest of some sort").
- BW-1..BW-4 (entry 115): chosen by Claude. A stroke of the bellows every 1.4 s. The fire light 1.8 times as bright while worked. The flames leap to 1.35 times their size at each stroke. The bellows sound is generated (a creak, a rush of air through the nozzle and the fire roaring up, about 1.1 s), played at -9 dB.
- SF-1..SF-5 (entry 116): chosen by Claude. Charcoal counts as coal. One unit lasts 1800 s of making. The fuel slot holds one stack; more fuel is stored in the other slots but not burnt until moved in. Idle glow 0.45 energy over 3.5 m, the flare 3.2 over 12 m. Back to idle 1.5 s after the last craft.
- BI-3 (entry 114): bog iron fields, chosen by Claude. 512 m squares, half bear iron; at least 12 wetland samples; patches within 64 m of a wet-edge seed, 3 plus one per 25 wetland samples within 64 m of the seed, up to 8, 14 m apart; 6 to 12 ore; radius 2.5 to 4 m by size; edge samples are taken first (their draw scored at a quarter). Rust colour linear 0.30, 0.10, 0.025 to 0.44, 0.20, 0.04.
- BI-4 (entry 114): a hole dug on wetland silts back in after 1 game day, with the wetland's own soil; no refill under 1 m deep (tunnels) or while a player is near; at most 4 a tick.
- WL-1 (entry 113): wetland looks, densities and timings chosen by Claude. Colours are as built. Pool levels in the puddle hollows are 0.63 fen, 0.68 bog and 0.56 swamp. Pace in a pool is 0.85. Mist runs from sunrise -1 h to +2 h and from sunset -1 h to +1.5 h. Grass thickness is fen 0.3, bog 0.12 and swamp none. Plant densities are as in entry 113.
- WL-2 (entry 113): cattail, tussock sedge and bog moss hummock give their own seeds (Dave 14 Nov 2026: "All herbs and plants should produce seeds"). The dead tree is scenery, like old stumps and fallen logs.
- DG-1 (entry 120): dune grass gives 1 to 3 Plant fibre a pick, tall grass's amount, with no thatch or straw.
- BD-1 (entry 122): a board is 2.44 m long, 20 cm wide and 2.5 cm thick; a stack is 4 wide and 10 layers high; one E takes 20 (a full stack). Plank is drawn as long boards too. The Copper pickaxe icon is a recolour of the bronze one (entry 121).
- LQ-1 (entry 123): sounds stay quiet 3 s after landing and after the join window closes; more than 3 things appearing within 40 m at once is silent.
- OP-1 (entry 107): ore pile looks, chosen by Claude. Copper ore: malachite green, 30% red-brown, lumps 0.3, 3,900 kg/m3. Tin ore: dark red-brown, 40% near-black, lumps 0.15, a little shiny, 6,900 kg/m3. Iron ore: grey-brown, 35% rust, lumps 0.3, 4,800 kg/m3. Bog iron ore: red-brown, 35% ochre, lumps 0.4, 3,600 kg/m3. The densities are the real minerals' and set how wide a cone a count makes.
- LV-1: one held Level action lasts while strokes come within 1.5 s and the feet move less than 0.6 m; its target height is kept for that long.
- LV-2: Level leaves the ground within 1.2 m of the feet untouched.
- LV-3: one Soil fills 0.75 m3.
- LV-4: Level's cuts give Soil whatever the ground was (sand or clay ground too); Soil the pack cannot hold drops at the player's feet, where the next fill can use it (weight is the real limit; no ground-item cap).
- RK-1 (superseded by entry 72): boulders gave 0.04 stones per unit of volume; since 19 Nov 2026 a boulder gives its kg x 0.7 in 0.5 kg stones (boulders.json yield 0.7); since 21 Nov 2026 plain stone rocks yield 0.047 and ore rocks keep 0.7 (entry 118).
- TG-1: the garden blend is no steeper than 1 in 2 (about 27 degrees), gentler than the 45-degree limit.
- TG-2..TG-5: at most 1,500 ground edits for one garden, 8 a step; Till Soil 2m uses 0.9 m spheres; the preview asks the server every 250 ms at most.
- PG-1: Plant takes seeds from the crafting stock within 12 m.
- PA-1: Pathen makes at most 6 ground edits a click.
- HM-1: the hoe list is a 600 px plate (grows with text sizes above 1.0) centred above the hotbar caption; row names 24 px, explanation 20 px before the text size; the names stay as entry 5 has them ("Pathen" is the catalog's word, DYNASTY_MASTER_ITEMS.md).
- FF-1 (entry 51): only foundations leave the grid when nothing is near them. Other building pieces with nothing to snap to keep the grid and quarter turns. That covers a lone wall, a fence or a garden plot. Dave's ruling named only the first foundation.
- FF-2 (entry 51): a roof panel rests across the edge the player is facing, if that edge is within 45 degrees of where they look. It takes that edge's turn. Before, the facing was rounded to a quarter turn, which matched only unturned buildings.
- HE-1 (entry 52): a quick tap of the key or a click eats one bite. Eating from the hotbar never changes the selected slot or what is in hand.
- HE-2 (entry 52): a click on a food box bites when the button comes up, or after 0.2 s held, so dragging food elsewhere eats nothing. Holding still on the box longer than that before dragging eats one bite.
- HE-3 (entry 52): water containers on the hotbar still go in hand (they are needed to fill and pour). Drink from them as before.
- OR-1..OR-6 (entry 105): one placement rule for copper and tin by river, height, land scatter and own ore body; values in docs/design/COPPER_ROCKS.md.
- BW-1..BW-3 (entry 106): a rock at its last stone is a fifth of its full radius; cracks are 0.2 after the first blow, rising to 1.0; each blow eases the look over 0.15 s.
- Rock stones (entry 118; called BW-4 in boulders.json, not the bellows BW-4 of entry 115): plain stone, limestone, chalk and marble rocks yield 0.047 of their weight in 0.5 kg stones (the biggest, 2.4 m across, about 1,500); ore rocks keep 0.7. The value was the coordinator's pick for Dave while he slept (Dave gave no number); limestone counts as stone, not ore (Claude's pick).
- ET-1 (entry 104): an item the reticle is on is reached to 3 m, as fires and stations are (it was 2.5 m; the server allows 3.5 m).
- Crops need tilled soil (Plant does not till); scatter stone, flint and ores count as small rocks to pick up; wild shrubs are not checked for duplicates.
- IR-1 (entry 129): river iron chances 3% dry land, 40% by the sea to 90% by mountain water; all-ore rocks 18 and 20 cm across; no mountain-foot iron boulder.
- MT-1 (entry 129): meteorites 1.5% a try anywhere, no water chance, 40 to 70 cm across, grade 0.6 to 0.9, plain boulder yield; Iron chunk weighs 1.5 kg.
- HB-1 (entry 130): temperament shares per species from field guides and attack studies (docs/design/ANIMAL_BEHAVIOUR.md), e.g. tiger passive .4, defensive .4, aggressive .2; no friendly big cats or hyenas.
- HB-2 (entry 130): hunter chase_m / run_m: bear 25/50, black bear 15/35, puma 20/40, lion 25/50, leopard 15/35, tiger 25/45, hyena 15/60; a runner is one moving away at 5 m/s or more.
- HB-3 (entry 130): stalk speeds 1.0 to 1.3 m/s; only aggressive hunters stalk, never into fire or torch light.
- HB-4 (entry 130): rabbit groups 2 to 4, pull 8 m, spacing 2 m, alarm 0.1 to 0.6 s. Lying share by active chance (no new number).


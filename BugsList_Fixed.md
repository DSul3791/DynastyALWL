# Fixed Bugs

All Fixed Bugs Go here.

## 245. test_playability_bot step 11 flake (Lane B)

Low. On Lane B, test_playability_bot sometimes fails at step 11 with health 68, and passes when rerun at the same head. Seen on #2438, #2447 and #2459 (10 Dec 2026). Cause (11 Dec): the bot stood 2 m from the tree it felled; a new hand's tree falls any way half the time (QA #105 aim, seeded by the clock), and one falling back on it took 40 health (drops.json felling.crush). Fix, test only: the bot steps 25 m clear before the tree lands.

**Moved to fixed 11 Dec 2026:** test fix in PR #2460 (11 Dec 2026). The QA issue stays open for its two-week watch.

## 238. Fire and water sounds stay loud far away (QA #40)

**Found by:** TINY, [QA #40](https://github.com/DSul3791/DynastyALWL-QA/issues/40), build 12155, 5 Dec 2026: "Fire and water sounds intermittently remain excessively loud after the player has travelled a considerable distance away". **Owner: this thread (Fix open bugs and tester reports). Status: open.** Logs with the sound diagnostics are on the issue.

**Moved to fixed 11 Dec 2026:** fixed in dev, noted on QA #40 (7 Dec 2026), watching. The QA issue stays open for its two-week watch.

## 239. The shovel is held by the spade (QA #41)

**Found by:** TINY, [QA #41](https://github.com/DSul3791/DynastyALWL-QA/issues/41), build 12155, 5 Dec 2026. **Owner: Use the new models in game. Status: open.**

**Moved to fixed 11 Dec 2026:** fixed by PR #2300, noted on QA #41 (7 Dec), watching. The QA issue stays open for its two-week watch.

## 240. E does not eat after a left click on food in the pack (QA #43)

**Found by:** TINY, [QA #43](https://github.com/DSul3791/DynastyALWL-QA/issues/43), build 12155, 5 Dec 2026: E eats the food under the mouse, but after a left click on it E does nothing; right click, Use still works. **Owner: Fix blueprint targeting under the reticle. Status: open; check on dev first (inventory_view.gd changed a lot since 12155).**

**Moved to fixed 11 Dec 2026:** fixed (PR #2308 and E eats anywhere), noted on QA #43 (7 Dec), watching. The QA issue stays open for its two-week watch.

## 241. Waking at camp after passing out in water: under the ground, bouncing and hurt (QA #44)

**Found by:** TINY, [QA #44](https://github.com/DSul3791/DynastyALWL-QA/issues/44), build 12155, 5 Dec 2026: "the player spawns partially underground. The character repeatedly bounces above and below the terrain, sustaining damage with each bounce"; health fell to 11. Reproduced several times. **Owner: Fix waking up under the ground. Status: open, major.**

**Moved to fixed 11 Dec 2026:** fixed by PR #2305, noted on QA #44 (7 Dec), watching. The QA issue stays open for its two-week watch.

## 242. Shovel Raise without soil or clay (QA #45)

**Found by:** TINY, [QA #45](https://github.com/DSul3791/DynastyALWL-QA/issues/45), build 12155, 5 Dec 2026: raising went on after soil and clay ran out while 39 stone stayed unused. The server's raise (server_items.gd, digging.json "fill": soil, sand, gravel, clay, stone) stops with "Nothing to fill with" on an empty pack, so the path that let it go on is not found by reading; it needs a server test. Digging ground always gives soil, clay or stone by design. **Owner: Build mine shafts and ore veins. Status: open.**

**Moved to fixed 11 Dec 2026:** fixed by PR #2302, noted on QA #45 (7 Dec), watching. The QA issue stays open for its two-week watch.

## 243. "Error loading voxel block" repeated in the client log (QA #47)

**Found by:** TINY, [QA #47](https://github.com/DSul3791/DynastyALWL-QA/issues/47), build 12155, 5 Dec 2026 (load_block_data_task.cpp:80, two sessions). May go with entry 241. **Owner: Fix waking up under the ground. Status: open.**

**Moved to fixed 11 Dec 2026:** fixed with entry 241 (PR #2305), noted on QA #47 (7 Dec), watching. The QA issue stays open for its two-week watch.

## 244. Freezes on first load (QA #48)

**Found by:** TINY, [QA #48](https://github.com/DSul3791/DynastyALWL-QA/issues/48), build 12155, 5 Dec 2026: 11.5 s and 4.4 s, 11.15 s of it draw, GTX 1070. Likely shader compiling on first load. **Owner: this thread, after a Lane A measure of 12155 against dev. Status: open, low (once, while loading).**

**Moved to fixed 11 Dec 2026:** fixed in dev, noted on QA #48 (7 Dec), watching. The QA issue stays open for its two-week watch.

## 237. How plants give seeds: a document (QA #21)

**Found by:** HannibalSpecter, [QA #21](https://github.com/DSul3791/DynastyALWL-QA/issues/21): "build a document about how other plants accomplish this"; built 5 Dec 2026 under Dave's night order. **Status: done in dev by PR #2263 (docs only).** docs/design/SEEDS_HOW_PLANTS_REPRODUCE.md: the game's seed rules and how each real plant reproduces; nothing in the game changed.

## 236. The server watches running speed

**Found by:** ideas triage line 11, 5 Dec 2026, built under Dave's night order. **Status: in dev by PR #2261, not yet played.** The server writes one log line when a player moves faster than 1.5 times running speed; nothing is pulled back or refused.

## 235. Gable ends for every roof tier

**Found by:** roof work after Dave's Roof 65 report, 5 Dec 2026 (entry 233). **Status: in dev by PR #2260, not yet played.** A Gable 45 and a Gable 65 for every tier fill the wall top under a roof's open end.

## 234. Take-down and repair reach measured from the feet: a Roof 65 panel could not be reached from the floor

**Found by:** shelter walk, 23 Nov 2026 (docs/TODO.md); built under Dave's night order, 5 Dec 2026. **Status: fixed in dev by PR #2258, not yet played.** Reach for take-down, repair and use is measured from the eyes.

## 233. Roof 65 too steep; no inside corners

**Found by:** Dave, play test of build 12155, 5 Dec 2026: "we are missing the Roof 45 Inside Corner ... the 65 is the wrong angle" (R-BUILD-ROOF-65). **Status: fixed in dev by PR #2255, not yet played.** A lower Roof 65 slope and inside roof corners for every tier.

## 232. The inner voice was silent until food sickness, then loud

**Found by:** Dave, play test of build 12155, 5 Dec 2026: "out of nowhere a loud voice just started saying random stuff"; "it should have started from the beginning." **Status: fixed in dev by PR #2254, not yet played.** The inner voice says the next goal from the start, quieter, and is shown on the welcome card.

## 231. The hammer's build screen opened on R as well as right click

**Found by:** Dave, play test of build 12155, 5 Dec 2026: "the hammer menu should only be right click. not R" (R-BUILD-HAMMER-MENU). **Status: fixed in dev by PR #2253, not yet played.** Right click opens the build screen, R turns pieces, roof panels lean in from inside.

## 230. Dropped logs do not pile like stones

**Found by:** Dave, play test, 4 Dec 2026: "the same way when we drop stones they join in a pile it would be nice if logs did the same thing" (R-RES-LOG-PILES). **Status: fixed in dev by PR #2250, not yet played.** A log dropped near another joins it in a pile lined up with the first log.

## 223. Mark the map by hand (wish, later)

**Found by:** tester, [QA #36](https://github.com/DSul3791/DynastyALWL-QA/issues/36), 2 Dec 2026. **Status: built in dev by PR #2256 (protocol 173), not yet played.** (coordinator, 2 Dec 2026). Marks the player sets on the map, shown by a pointer on the HUD.

## 229. Rock piles do not look natural

**Found by:** Dave, play test of build 12155, 4 Dec 2026: "the rock piles don't look natural ... they should never be a perfect pyramid they would be more rounded I think." **Status: fixed in dev by PR #2237, not yet played.** Stone and ore piles draw as loose spills and rounded mounds.

## 228. The small log sled is a sleigh; logs need a bigger Log sleigh

**Found by:** Dave, play test of build 12155, 4 Dec 2026 (R-HAUL-SLEIGHS). **Status: fixed in dev by PR #2246, not yet played.** The Small sleigh carries small goods; a new Log sleigh holds and shows 1 to 4 logs.

## 227. Comfort does not come back after drying

**Found by:** Dave, 5 Dec 2026: "when you get wet your comfort goes down two but when you become dry it doesnt go back up. it should". **Status: fixed in dev by PR #2248, not yet played.**

Getting wet took 2 points off the comfort meter at once; drying only raised the meter's target, so a meter standing above its target kept falling and never got the 2 back. Fix: the points wet took are kept on the character (`comfort_wet`, saved) and given back when the clothes dry. Test: `test_comfort.gd` goes wet then dry and checks the meter returns.

## 226. It is not clear how to found a clan or join one

**Found by:** Dave, play test of build 12155, 4 Dec 2026: "its not clear how to found a clan or to join one." Then: "On the clan page it should tell us." **Status: fixed in dev, not yet played.** Out of a clan, the Clan page (L) now explains both ways in: Found a clan (type a name of 3 to 24 letters, press Found the clan or Enter, and you become its first elder) and Join a clan (an elder invites you while you are both playing, and you press Join). The right side lists your invites ("No invites yet." when there are none), and a plain Found the clan button replaces the small link. The server's latest clan message (a refused name, an invite) now shows on the page itself, because the chat lines are hidden while the Journal is open. The invite message names the Clan page (L) and Join. How clans work is unchanged. Test: test_goal_ui.

## 219. The paper doll moved off the inventory screen

**Found by:** tester, [QA #30](https://github.com/DSul3791/DynastyALWL-QA/issues/30), 2 Dec 2026: "paper doll moved from inventory screen, on purpose?" **Status: Answered, not a bug.** The paper doll left the inventory screen on purpose (R-HUD-INVENTORY-WORN, 27 Nov 2026); the issue is labelled "addressed".

## 218. Fiddleheads and chestnuts "became the same food"

**Found by:** tester, [QA #35](https://github.com/DSul3791/DynastyALWL-QA/issues/35), 2 Dec 2026. **Status: Fixed in dev by PR #2147.** The raw items were always separate (gathered.json 1051 and 1025); what merged was the cooking: every hearth roast gave one shared Roasted forage. Each roast now gives its own roasted food, which borrows its raw food's icon.

## 224. A chain craft lights for one player and not another at the same spot

**Found by:** Dave, play-testing build 11689 with a friend, 3 Dec 2026: "If I open my inventory and search for stone spear it comes up as highlighted and craftable. for him its not"; "he can make the twine, he can make the wooden spear. but it wont pre make them on his like it does on mine". **Status: Fixed in dev (this PR).** Not yet played. Two causes. (1) Twine has three recipes (fibre, bark, sinew); when the stock in a player's 12 m held more than one, the parts planner refused to pick and greyed the Stone spear. It now uses the first the stock covers in recipe order, fibre first (Dave: "always pick fiber first"; R-CRAFT-AUTO-PARTS, craft_planner.gd). (2) The open crafting window asked for the ground stock only when it opened or the pack changed, so with an empty pack a stack dropped nearby never reached the list; the window now asks once a second (ACT_CRAFT_STOCK a = 2, answered only when it changed). Tests: test_auto_craft, test_craft_stock.

## 208. The stone heap cairn draws smaller than set

**Found by:** coordinator, Lane A pictures cairnview_*_8b7cd881.png (project files), 2 Dec 2026, on the QA #28 fix (PR #2132). **Status: Fixed in dev (this PR).** Not yet played. The cairn now draws to its numbers (pile_look.gd _cone_mesh cairn branch: the outer stones reach r_m, the top stone's top h_m) and is bigger: the first fix's Lane A picture at 6 m (pr2144_cairn_6m_high_4b7fd1cf.png) still showed a small pale lump, its lower half behind the grass at the clearing's edge, so it is now a knee-high heap about 1 m across and 55 cm tall of 14 cm stones (items.json stone pile cairn). Test: test_pile_cost (an 8-stone heap reaches within 5 cm of 50 cm from its middle and 6 cm of 55 cm tall). Was: items.json stone pile `cairn` asks for 0.3 m radius (60 cm across) and 0.37 m tall; the pictures show about 45 cm across and 25 to 30 cm tall. On Low at 6 m the clearing and the cairn's top are plain; on High at 6 m the cairn's top is a small pale lump, easy to miss. Find why it draws under its numbers (pile_look.gd _cone_mesh: the stones sit inside the cone's skin, `at` minus `out * size * 0.3`, and the core is 0.9 of it), then draw it to its numbers.

## 217. The character walks the river bottom instead of swimming

**Found by:** tester, [QA #32](https://github.com/DSul3791/DynastyALWL-QA/issues/32), build 11689, 2 Dec 2026: "character doesn't swim, runs along the bottom". **Status: Fixed in dev (this PR).** Not yet played. Lane A walked the real controller through the pond east of the spawn (x 57864-57897, z 71566, dev 937210db): the water was read right, but it is at most 1.1 m deep, under the old 1.3 m swim depth, and the body kept a full 3 m/s on the bed. Now water 1.0 m over the bed floats a player, and a wader is held to a top speed by depth: no running past the knee (3.2 m/s at 0.5 m), a slow push at the waist (1.4 m/s at 0.9 m) (data/movement.json swim_depth_m and wade_cap, swim.gd). Test: test_swim.

## 222. A warning before passing out (wish)

**Found by:** tester, [QA #38](https://github.com/DSul3791/DynastyALWL-QA/issues/38), 2 Dec 2026. **Status: Fixed in dev (this PR).** Not yet played. Coordinator's call: no new always-on readout (R-HUD-NO-HEALTH-BAR), a brief in-world cue. Going over-exerted already brings heavy breathing, the heartbeat and a slower pace; now one line comes with it, "You are gasping for breath. Slow down or you will pass out." (exertion.json say_over, not again within 2 minutes). Energy falling past 10 says once "You are worn out. Rest soon or you will collapse." (energy.json warn_at). Test: test_server_items. **Both lines removed** (Dave, 2 Dec 2026, R-HUD-NO-PASS-OUT-TEXT: "get rid of them"; the heartbeat line, the beating heart and the loud heartbeat are the warning).

## 221. The wet icon looks like rain (wish)

**Found by:** tester, [QA #39](https://github.com/DSul3791/DynastyALWL-QA/issues/39), 2 Dec 2026: is the storm-cloud icon rain or wetness? **Status: Fixed in dev (this PR).** Not yet played. It is wetness; the icon is now a dripping shirt (art_kit.gd "soaked"). Drying by a fire already follows Dave's R-SURV-DRYING (under cover by any heat source, soaked to dry in 2 real minutes at most; in the open by a fire, slower).

## 220. The HUD goal follows the one picked on the G screen (wish)

**Found by:** tester, [QA #37](https://github.com/DSul3791/DynastyALWL-QA/issues/37), 2 Dec 2026. **Status: Fixed in dev, redone.** Not yet played. #2140 made the goal picked on the Goals page lead the box; Dave, 3 Dec 2026, overruled that (an idea built without his input) and set R-HUD-GOAL-TRACK: the first line is always the next goal not done; a goal's page has "Track this goal on the Goals box", which puts it on the second line until it is done (goal_book.gd shown/track, journal_view.gd). Client only; goal notices still follow the first two not done. Test: test_goal_ui.

## 216. The stick trap would not take raspberries as bait

**Found by:** tester, [QA #35](https://github.com/DSul3791/DynastyALWL-QA/issues/35), build 11689, 2 Dec 2026: "tried to bait stick trap with raspberries, didn't work". **Status: Fixed in dev (this PR).** Not yet played. The stick trap's bait list named only the mixed "berries" item; every picked edible wild berry is bait now (traps.json bird_trap_set bait_items; no poison berries). Test: test_traps. His other question there, "snare trap needs no bait?": right, a snare catches without bait; food lying by it raises the chance.

## 215. The paper doll spins too fast and its hips turn apart from the chest

**Found by:** tester, [QA #34](https://github.com/DSul3791/DynastyALWL-QA/issues/34), build 11689, 2 Dec 2026: "paper doll on character screen, rotating too fast, paper doll hips moving separate from torso". **Status: Fixed in dev (this PR).** Not yet played. The character screen's body turned at 0.5 rad/s and its leg-turn kept the feet planted like a player turning on the spot, so the hips swung against the chest. It now turns at 0.2 rad/s (about half a minute round) with the leg-turn off (character_screen.gd).

## 214. The axe goal says to put the axe on the hotbar, but it goes there by itself

**Found by:** tester, [QA #33](https://github.com/DSul3791/DynastyALWL-QA/issues/33), build 11689, 2 Dec 2026. **Status: Fixed in dev (this PR).** The goal hint now says the axe goes to a free hotbar slot by itself (drag it there when the hotbar is full) and to press its number to hold it (starter_goals.json).

## 213. Drinking and then walking off glides the body across the ground

**Found by:** tester, [QA #32](https://github.com/DSul3791/DynastyALWL-QA/issues/32), build 11689, 2 Dec 2026: "when you're drinking and you move, the drink animation plays and you glide across the map". **Status: Fixed in dev (this PR).** Not yet played. Moving now ends the drink clip (and any other one-shot) at once, so the legs walk (avatar_driver.gd hook_clip). Test: test_avatar_hooks. His "can't turn when the goal notices pop up" in the same report is QA #24, fixed by #2128.

## 212. Many items have no inventory picture (tree and plant seeds among them)

**Found by:** tester, [QA #31](https://github.com/DSul3791/DynastyALWL-QA/issues/31), build 11689, 2 Dec 2026: "lots of the item icons, such as certain seeds, don't have thumbnails". **Status: Fixed in part in dev (this PR).** 662 of 1,517 items had no icon. An item without its own now borrows one (inventory_look.gd icon_ids): every tree and plant seed, cone, key, pod and propagule the seed pile; a kit, a doused torch or a sized shovel the thing itself; a log, lumber or beam of a wood without one the plain one. 283 are still name-only (mostly armour, weapons, clothing, carts, furniture and doors); painting those is a bigger art job for later. Test: test_inventory_look.

## 211. The loading screen is full of technical text

**Found by:** tester, [QA #29](https://github.com/DSul3791/DynastyALWL-QA/issues/29), build 11689, 2 Dec 2026: "loading screen, filled of technical instructions, maybe needs loading bar eventually?" **Status: Fixed in dev (this PR).** Not yet played. Joining now says "Looking for the server.", "Server found. Waiting for it to let you in." and "Loading the land around you." with a bar that fills as the ground arrives (connect_window.gd set_progress). The numbers come back only when it is slow (over a minute) and the failure messages are unchanged. His title art remark is AI art, ignored by the standing rule.

## 210. Wild cabbage cannot be eaten

**Found by:** tester, [QA #30](https://github.com/DSul3791/DynastyALWL-QA/issues/30), build 11689, 2 Dec 2026: "can't seem to eat wild cabbage". **Status: Fixed in dev (this PR).** Not yet played. Sea cabbage gives the Cabbage item, which had no food value. Raw cabbage, carrot, turnip, peas and beet are food now (vitals.json, kcal by real weight: a 0.8 kg cabbage 200). Test: test_apples_edible. In the same report, "inventory and clothing wiped on first log in, on purpose?": yes, every release starts a fresh world (R-RELEASE-CLEAN); nothing can be restored, the old world was removed.

## 209. Public, party and proximity chat (QA #22)

**Found by:** tester, [QA #22](https://github.com/DSul3791/DynastyALWL-QA/issues/22): public, party and proximity chat. **Status: built in dev, not yet played.** Dave's design, 2 Dec 2026 (R-SOCIAL-CHAT, R-SOCIAL-CLANS): T opens a chat window bottom left with Public, Clan and 50m buttons; the party is a clan of members and elders, kept on the server (clans.json), with a Clan page in the Journal (L) and a vote of every elder to remove someone. Protocol 172 (src/stream/server_clans.gd, src/client/ui/chat_box.gd). Test: test_clans. Goal: "Join a clan".

## 207. Loose stones are too hard to find

**Found by:** tester, [QA #28](https://github.com/DSul3791/DynastyALWL-QA/issues/28), build 11689, 2 Dec 2026: "We need a way to find stones easier. Either make them bigger, or have bigger stones we would hit to break off pieces." Lane A pictures on fc3b43fa (stones_*_fc3b43fa.png, project files) showed 0 loose stones in view at the spawn on Low and High and 1 small chip 1 km off. **Status: Fixed by PR #2132, merged to dev.** Not yet played.
- More lone stones (drops.json ground_scatter): flat ground 0 to 3 a 32 m cell (it was always 0), up to 4 on slopes, up to 5 a cell near the spawn (was 2). They keep their fist size (Dave 5 Nov 2026).
- Small heaps: every cell lays 1 or 2 heaps of 6 to 9 stones (2 or 3 near the spawn), none in water, from their own random stream; one row each, picked up whole. A heap smaller than 60 cm draws as a cairn (items.json stone pile `cairn`, look only) in a patch of pressed grass about 3.5 m across. Lane A cairnview_*_8b7cd881.png: plain at 6 m on Low; on High a small pale top in a hole in the grass (entry 208 follows up).
- A ground fault found on the way: a loose item's drawn height snap gave up after 10 s, so a stone could stay 0.45 m under the drawn ground; it now tries for up to a minute, and natural stones and sticks keep their own small sink (inventory_view _snap_loose). Lane A: drawn height within 0 to 5 cm of the collision ground everywhere.
- Tests: test_server_items (stones far from the spawn, heaps in new cells), test_save_9257 (stone total 191).

## 206. A cherry tree glows at night; no sound on hovering a title page button

**Found by:** tester, [QA #8](https://github.com/DSul3791/DynastyALWL-QA/issues/8) and [QA #14](https://github.com/DSul3791/DynastyALWL-QA/issues/14), build 9257, 24-25 Nov 2026. **Status: Addressed.** Hover: title page buttons play the menu click, quieter, on hover (PR #2130, merged to dev; test_title_page). Glow: Lane A pictures on dev 22651158 at 23:00 1 km from the spawn (cherry2_*_22651158.png, project files) show the wild cherry as dark as an oak beside it, summer and winter; the first set at the spawn showed trees lit orange by Hob's camp fire, which is what the tester most likely saw. Not yet played.

## 205. The Goal Achieved placard stays on screen too long

**Found by:** tester, [QA #27](https://github.com/DSul3791/DynastyALWL-QA/issues/27), build 11689, 2 Dec 2026: "the little box/widget that pops up stays too long on the screen". **Status: Fixed by the PR after #2130.** It now stays 2.5 s instead of 4 (goal_placard.gd HOLD_S). No click to close: in play the mouse turns the view, so a click would swing the camera or strike. Not yet played.

## 204. Players can push one of Hob's horses around the camp

**Found by:** tester, [QA #26](https://github.com/DSul3791/DynastyALWL-QA/issues/26), build 11689, 2 Dec 2026: "After about half a second of "walking" into the horse, he moves. I am able to PUSH the horse around this way. This needs to be fixed as it could cause griefing". **Status: Fixed by the PR after #2130.** A big animal a player leans on shifts aside at 0.5 m/s (server_animals make_way), so walking on kept shoving it. Hob's tame horses now stand when leaned on; wild animals keep the nudge and step out if a player ends up inside them. Test: test_animal_contact. Not yet played.

## 203. With a goal notice up the player can walk but not look round

**Found by:** tester, [QA #24](https://github.com/DSul3791/DynastyALWL-QA/issues/24), build 11689, 2 Dec 2026: "When we have a dialog box up, discussing our quests, we lose the ability to look around. We can still move, but we can't look up, down, left, or right." **Status: Fixed by PR #2128, merged to dev.** Not yet played. The goal notice card freed the mouse for its OK button; it now never touches the mouse, and Enter closes it (Shift+Enter turns notices off). Test: test_hint_card.

## 196. Crafting the Stone spear with no Wooden spear fails; each made separately works

**Found by:** Dave, play on dev, 30 Nov 2026: "when I tried to make a stone spear it failed trying to make the wooden spear and then make the stone spear but if I did them individually it had no problem". **Status: Fixed by PR #2094, merged to dev.** Cause: the auto-make (src/shared/craft_planner.gd) queued the Wooden spear first, but the server takes every queued step's ingredients at once, so the Stone the Stone spear uses left the pack before the Wooden spear, which keeps a Stone to sharpen with, had run; the Wooden spear was cancelled for want of it and the Stone spear after it. Fix: an ingredient that an earlier step keeps is taken when its own step starts, and the plan is walked through in order before it is queued. Every recipe is covered; in recipes.json the same shape was also on the Stone shovels and Stone hoe, all retired. Test: test_auto_craft.gd (1 Stone, 1 Stick, 2 Twine makes the Stone spear in one go).

## 199. Fish jump mid-river where it is too deep to fish, and no fish shadows by the banks

**Found by:** Dave, play on dev, 1 Dec 2026: "Im at a point in the river where its to deep in the middle to fish but thats where the fish jump keeps happening. when I explore both sides there are no fish shadows anywhere". **Status: Fixed by PR #2101, merged to dev.** Cause: a school was placed on the first point of suitable water at any depth (src/server/server_fish.gd placements), and shadows showed only in water no deeper than 2 m. Fix (Dave's ruling R-FISH-SHALLOWS, 1 Dec 2026: "fish shadows show no matter what the depth ... but there should also be some in the shallows"): shadows show at any depth. A cell's first school takes the first of up to 12 tries no deeper than fish_schools.json shallow_m (2 m), else a deeper one, and a school in the shallows never drifts out deeper; the others sit at any depth. Also built on his order the same night: a spear thrown into a school at any depth has a chance at a fish, and every caught fish has its own weight, bigger in deeper water, setting how many Roast fish it cooks into (R-FISH-WEIGHT). Then (R-FISH-GOALS): the goal list teaches a Fish trap, the Fishing spear and a Fishing rod before "Catch a fish", and a fish taken from a trap counts as a catch. **Acceptance:** by day, fish shadows show over deep water too, and along a river some schools jump and show in the shallows, within reach of a spear or a rod from the bank.

## 201. A Roast fish said to last 6 game days was under half fresh the same day

**Found by:** Dave, play on dev, 1 Dec 2026: "I have fish that says it lasts 6 game days in a pack but it is still the same day and its below half fresh". **Status: Fixed by PR #2103, merged to dev.** Cause: the spoil clock was right (a game day ages a Roast fish 1/6), but cooking (server_items._cooked_age) gave the roast 2 times the raw item's hours left instead of its own life: raw Trout keeps 2 game days, so a fresh one roasted at 67 % fresh and one caught half a day earlier at 50 % or less. Every roast had it (meat too). Fix, by Dave's ruling R-FOOD-COOKED-FRESH (1 Dec 2026): a roast starts 100 % fresh whatever the raw item's freshness, so a Roast fish keeps its full 6 game days. Tests: test_server_items (hand and fire-store roast), test_hunting_loop.

## 200. Weapon and fighting skills show "locked" in the Skills page

**Found by:** Dave, play on dev, 1 Dec 2026 (picture of the Skills page: Broadswords, Daggers, Fighting, Hand to hand, Knives, Rapier, Spear, Swordplay "locked"): "no skill should ever be locked accept magic skills. you need training before you can even try a magic skill. all other skills always start at 1" (R-SKILLS-OPEN). **Status: Fixed by PR #2102, merged to dev.** Not yet played.

Cause: `data/items/skills.json` gave those eight skills `needs` (Athleticism or a parent at 15); a locked skill showed "locked", gained nothing, and its practice went to the nearest open parent (Edda's sword lesson waited too). Fix: the `needs` are gone, so every non-magic skill is open at 1 for new and existing characters (no save change); the lock stays only for magic skills (none yet) and the hidden, unbuilt rapier moves. Using a weapon was never weaker for it: a locked skill already read 1.

## 201. Traps catch nothing over a night slept through; bird traps take no bait

**Found by:** Dave, play on dev, 1 Dec 2026: "if you choose to sleep at night all traps and such should do all their hourly checks once you check them" (R-HUNT-TRAP-CATCH-UP); bird trap design the same night (R-HUNT-BIRD-BAIT). **Status: Fixed by PR #2105, merged to dev.**

Cause: the bird trap only rolled when a live bird walked past (away_per_hour 0), so with everyone asleep it never caught; bait was any food dropped beside it. Snares, pits and nets already rolled the skipped night at dawn (`night_skip_finish`), fish traps on opening. Fix: the bird trap rolls each game hour (near or not, 5%, up to 24 hours, so a slept night is rolled at dawn), only once set with E, which takes one wild grain, grain, berries or seed from the pack; a catch eats the bait; anything a player made within 30 m takes 1% off per 5 m nearer (none under 10 m), and placing one says how near the nearest made thing is.

**Acceptance:** set a bird trap 30 m from anything built, press E with seeds in the pack: it says it is baited. Sleep the night: at dawn it often holds a bird; E takes it, E again sets it with new bait. With no seeds or berries E says so and it never catches.

## 202. The Fibre - Backpack gives more spaces instead of more carry weight

**Found by:** Dave, play on dev, 1 Dec 2026: "fibre backpack doesnt work like backpacks are suppose to. it just gives me more spaces. check how our documents say backpacks should work and fix it."

**Status: Fixed by PR #2106, merged to dev.** Cause: the Fibre - Shoulder bag was renamed Fibre - Backpack (entry 143, 24 Nov) but kept the shoulder bag's 4 slots and no carry bonus, against Dave's 13 Nov ruling that backpacks have no slots and only raise the carry weight (docs/design/BACKPACKS.md). Fix: no slots, worn on the back, +3 kg (below the Simple pack's +5; coordinator's pick). An older save's contents of a backpack are spilled at load into the same pack or chest, or beside it on the ground; a worn one's into the owner's pack, never lost.

## 199. A wide, slow river sounds like roaring rapids

**Found by:** Dave, play on dev, 1 Dec 2026: "im traversing a river that is low flow very wide and it is slow moving with little to no waves but it sounds like a grand rapids. roaring water sounds. its too much". **Status: Fixed by PR #2100 (dev gate: independent review and Lane B before merge).** Not yet played.

Cause: `src/client/water_sounds.gd` counted any 0.5 m surface step between neighbouring 8 m squares as rapids and played it at the full fast-water level (plus up to 5 dB for the step), whatever the drawn current; a wide river's flat reaches are joined by such steps.

**Fix:** a step is still heard, but at its drawn current's level (slow water about 18 dB down, as everywhere else), and the step boost scales with the current (`fast_share`); only fast water or an unknown current keeps the rapids level. Falls are unchanged.

## 198. A felled tree plays the old generated falling sound as well as Dave's recording

**Found by:** Dave, play on dev, 1 Dec 2026: "when a tree falls you added my falling tree sound but you forgot to get rid of the midi version of the tree falling sound." **Status: Fixed by PR #2099 (dev gate: independent review and Lane B before merge).** Not yet played.

Cause: his recording (25 Nov, `assets/audio/recorded/trees/tree_crash_0.ogg`) replaced only the generated crash; `src/client/tree_sounds.gd` `fall()` still queued the generated `tree_creak` (as the trunk starts to go) and `tree_leaves` (0.8 s later) before it.

**Fix:** `fall()` queues only the crash, so his recording is the one falling-tree sound; the stump chips are unchanged.

## 197. Wet clothes: the number sits still while drying, then vanishes

**Found by:** Dave, play on dev, 30 Nov 2026: "Im under cover near a fire and i was 40% wet. it dropped to 30% then did nothing for a few minutes then was gone. I should have been able to watch it dropping". **Status: Fixed by PR #2095, merged to dev 1 Dec 2026** (independent review PASS; Lane B on f98138de 361 pass, 1 fail test_fell_autosplit from dev's #2077, not this change; warnings 355).

Cause (not from the 30 Nov vitals cuts, PR #2066 and #2076; the drying itself ran every full vitals look): the server sent the soak in steps of 10 percent (src/stream/server_items.gd `_sync_soak`), and the status strip hid the Soaked symbol below 30% (scenes/terrain_client/terrain_client.gd). Under cover the clothes dry 10% a game hour (2.5 real minutes), by a fire 40% a game hour (body_703 in data/items/warmth.json), so the number stood still for minutes, then the symbol went away at 20% while the clothes were still wet.

**Fix:** the soak is sent in whole percent (still only when it changes, from the full vitals look, so no more server work than one tiny message every few seconds while drying), and the symbol shows while any wet is left, counting down to dry. Same wire, no protocol change.

Dave's rulings the same night, in the same PR: under a tree or roof near any heat source (fire, Fireplace, brazier, lit kiln, smelter or large forge, or a smithy's forge station, which has no fire to light and always counts) soaked to dry takes at most 2 real minutes (R-SURV-DRYING: warmth.json dry_heat_cover_per_h 1.5, 100 real seconds); wet takes 2 comfort points until dry (R-COMFORT); no sleep while wet, with "You can't sleep, you are still wet. Stand by the fire to dry out." (R-SLEEP-WET). Lying down on a bed while wet is refused with the same line; lying on the ground is allowed.

**Acceptance:** get wet in rain, stand under cover by a fire: the Soaked number drops a percent at a time and is gone within 2 minutes from 100%; comfort shows 2 lower while wet; lying down on a bed, or asking to sleep, while wet gives the line and no sleep.

Not yet played.

## 108. The game lags or pauses while running

**Status: Fixed by the PRs under "As built" and the 26 Nov notes below, all merged in dev; acceptance measured on Lane A, Low, dev 45027b55, 30 Nov 2026** (robot route at Low on 4 cores, 487 s, 13842 frames; the lane summary as relayed by the coordinator, log extract lowroute_45027b55.txt in project files). Running the route, no leg had a frame over 100 ms apart from two first-sight frames (109 and 124 ms, both "pipelines built", the renderer meeting a new look), which the acceptance allows. The slowest frames (184 to 3023 ms) all fall at the join, under the connection window, which stays up until the player has landed. The welcome frame is 3023 ms there (rain and snow 1296 ms, items 830 ms); that route skips the menus, so the looks made during them (look_warm.gd) were not ready. Join frames under the connection window are not play pauses; reopen if a player reports a pause in play. Dave, 21 Nov 2026 (05:26Z): "I find the game lags or pauses a lot when I am running. please try to find what is causing this and fix it."

**Required outcome:** running across the world feels smooth. The cause is found with evidence and fixed, not hidden by raising thresholds.

**What the evidence showed (Lane A frametime runs on diagnostics heads 46be88c1, 42b39933 and 989fc2f1, running north 500 m on d3d12 and Vulkan):**
- Client frames of 205 to 521 ms were the crash report and telemetry logs. They wrote and flushed their files on the main thread, and cut them by reading and rewriting the whole file. The disk on Dave's PC is slow.
- Server ticks of hundreds of ms (vitals, fires) were the flora lock. A flora worker held it while walking every item of a 256 m chunk into the shelter index, and every shelter check on the main thread waited for it.
- Frames of 0.5 to 0.9 s in "flush" and "draw" are the graphics driver building shaders the first time something new comes on screen. The join freezes are the same thing.

**As built:**
- PR #1437 (reviewed head f770eeb2, dev 33009aa1): log lines are queued and written on a worker (src/shared/line_writer.gd), for the client's breadcrumbs and telemetry and for the server's event log. A report or exit writes out what is still queued first.
  - Lane A: 33 pass, 0 fail, warnings 381.
  - Standing frametime: max 146 ms, p99 16.7 ms (before: max 597 ms, p99 29.5 ms).
- PR #1434 (reviewed head 3f225892, dev 9dfc3030): the chunk's shelter rows are built before the flora lock is taken, so only a quick merge runs under it.
  - Every main-thread wait over 20 ms, and every worker hold over 20 ms, now prints a "server flora:" line.
  - Lane B: 291 pass, 0 fail, warnings 381. The join smoke had no slow-tick or lock lines.

**Still open (for after main):**
- First-sight shader builds on d3d12 (0.5 to 0.9 s): needs a shader warm-up or a renderer choice by Dave. **22 Nov:** the renderer is now Vulkan on Windows (#1544, coordinator decision, see BugsList 93).
- Single physics steps of 44 to 51 ms, and clock and weather at 31 to 37 ms: small regular hitches.
- The server can pause in cheap code (goals, the world-item scan) when the PC is busy loading new ground tiles. Tuning thread counts would fix it, but that is too risky now.
- A server save can hold a tick about 1.2 s while it waits for the previous save to finish writing. The wait is now logged.
- Server calls that read an unloaded ground tile (zone, rock and ground type) still wait for the file. Bog iron is guarded (#1423).

- **26 Nov 2026 (Low on 4 cores, tester QA #8):** Lane A's route at Low (PR #1953's timed network poll) put 9 of 13 hitches of 70 to 166 ms in server messages handled on the main thread. The live water window (twice a second) cost 41 to 47 ms each time. That cost was a GDScript pass over its 128 x 128 texels, which now runs on a worker: after the fix, no slow water lines (31 windows, 0.36 ms average on the main thread), with wading and river sounds unchanged. Making one new animal body still costs 50 to 73 ms. Spreading the bodies over later batches was tried and taken out again: the town stretch got worse (8 frames over 100 ms against 4). The clip measurements kept per model file stay, and each body's cost is now named on HITCH lines ("animals: make a body"); it is the next fix.
- **26 Nov 2026 (the body cost split):** Lane A's route with each step of a body named (133 bodies) put the slow bodies at the first body of each kind: 40 to 57 ms of a 63 to 73 ms body was its clips, and most of that is measuring how fast the feet of its walk, trot and run move (41 samples of every bone each). That measurement now runs on a worker; the clip plays at the row's speed for the frame or two until it is in. A kind's first materials sometimes took 15 to 29 ms more; the texture load and the see-through test are now named on HITCH lines to find which step that is. Not yet measured.
- **26 Nov 2026 (what was left):** Lane A's route with every step of an animal batch named found that the unnamed time was reading each colour texture back from the graphics card when a kind's files came in, to see whether it has see-through pixels: 38 times, 23 ms on average and up to 170 ms in one frame. The answers are now kept with the models (data/animals/texture_alpha.json, made by tools/texture_alpha.gd), so nothing is read back. The second-largest step, measuring each clip's height for a kind's first body (20 to 39 ms), now looks each track's node and bone up once per body instead of once per clip. Not yet measured.
- **26 Nov 2026 (the first body of a kind):** after the texture fix, Lane A's route still had the first body of each kind at 76 to 106 ms: the clip heights 25 to 38 ms (looking tracks up once per body did not cut them), the idle variants' heights up to 41 ms and the skin check 16 to 23 ms. Those steps only decide things that are the same for every player (which clips lay the body flat or throw it up, whether a skin's binds need rebuilding), so the answers are now kept with the models (data/animals/clip_answers.json, made by tools/clip_answers.gd on a machine with the model pack); a model with no kept answers is measured as before, and the merge check fails on one. Moving the first build to a worker was weighed and not done: it shares about ten of the view's tables, its renderer calls can wait on the main thread while leaving the game waits on it, and none of that can be tested headless. Not yet measured.
- **26 Nov 2026 (opening a chest):** with the animal bodies fixed, the largest player hitch on Lane A's Low route was the chest step, 437 ms in one frame: opening the chest sent three pack slot messages in one poll, and each redrew the chest screen, the storage window and the hotbar at once (185, 98 and 109 ms). Those redraws now wait for the end of the frame with the inventory window and happen once, each named on HITCH lines ("inventory: chest screen after slots" and the rest). Not yet measured.
- **26 Nov 2026 (the trail sign glow):** two of the four in-play frames on Lane A's Low route with "pipelines built" (255 and 137 ms) came right after the first spotted scrape and the first latrine: the renderer built the glow's look the first time one was drawn, and the glow switched its light on after it was first drawn, which made a second look. The glow is now made with its light, and each sign look is drawn once under the ground while the loading screen is up (trail_signs.gd _warm_looks), so those builds happen at join. The other two followed the first dog and horse bodies. Not yet measured.
- **26 Nov 2026 (ore by the rivers):** on Lane A's Low route the first copper ore, iron ore and iron chunk the player came near each took 57 to 64 ms to build, inside a world items message. The ores, chunks, coal, salt, limestone and pocket finds a rock can give (boulders.json) are now built with the other loose items while the world loads. Not yet measured.
- **26 Nov 2026 (the join):** on Lane A's Low route the welcome took 3.5 s with about half of it in no named step, and the frame that made the player's own body took 1013 ms, 276 ms of it making the body's 143 clips. The welcome's untimed steps are now named on the JOIN welcome line, and in the game's window the clips are made on a worker thread (dynasty_body.gd), the body wearing them a few frames later. Not yet measured.
- **26 Nov 2026 (the join, the sea):** with the welcome's steps named (Lane A Low, ac3f6124), "environment made" took 403 ms: the sea's 148 thousand vertex grid was built in script loops in the welcome's one frame. Its arrays are now made on a worker thread from the client's start, and the welcome only hands them to the renderer. The ice/mist/growth (1080 ms), weather (597 ms) and loose-item start (795 ms) steps are split into named parts for the next fix. Not yet measured.
- **26 Nov 2026 (the join, mist, rain and snow, pickups):** the named parts (Lane A Low, fbce6668) put 1011 ms in the waterfall mist, 450 ms in the rain and snow and 406 ms in reading the stone, stick and driftwood models, all in the welcome's one frame. The pickup models now load on loader threads from the client's start, and the mist, rain and snow looks are made during the title and character menus, one a frame (or in the frames before the welcome when the menus are skipped), and the welcome takes them (look_warm.gd); the rain's splash too (1307 ms on 98617e37), made first. Measured on Lane A df3cda1f: looks 24-53 ms each before the welcome, splash gone from it. Left: "weather setup: rain and snow" now 1325 ms in the welcome (the cost moved there; likely the first draw-side build of the taken looks, not yet named), and an unexplained 2464 ms frame 5 right after it (timed parts about 0.3 s). Not yet played.

**Acceptance:** run for a minute in open country. There should be no pauses beyond the first sight of new things.

Not yet played.

## 195. Animals jump a few metres in one moment

**Found by:** robot, goals run 4 on Lane A (head 3c24395e, 29 Nov 2026), against Dave's rule of no teleporting or sliding: on the server a fleeing seal went 3.1 m in a 0.13 s step (24 m/s, twice its flee speed); on the robot's screen a rabbit, a deer and two seals were drawn 1.7 to 6.1 m on in one frame, with no freeze before them. **Status: Fixed by PR #2064, merged to dev at cf569501.** Not yet played. The server now cuts any walking animal's step to its kind's top speed (x 1.25) and prints which part of its step code moved it, as the seal's cause was not found by reading. On screen an animal is drawn no faster than its kind runs (x 1.25, the room to catch up), and two slow frames in a row no longer count as a stall that put every animal straight onto its point. Test: test_animal_flee_way.gd (the seal's step is cut, a normal one left alone). The seal's cause (30 Nov 2026, PR follow-up): the server's frame times catch up faster than the clock after a stall, so the seal ran 0.26 s of steps in 0.13 s of real time (the robot audit's frame measure missed the stall, as it used the clipped frame time; it now reads the clock). Its step's time is now capped by the real time since its last step (server_animals tick), so the cap above was not what caught it. Test: test_animal_flee_way.gd (a fleeing seal on frames running ahead of the clock never goes over 12 m/s by the clock).

## 194. The alligator walks its crawl on the water instead of swimming

**Found by:** the coordinator, 29 Nov 2026, against Dave's ruling that animals behave like the real animal: in water the alligator played its land walk (legs stepping at the surface), because its model has no swim clip. **Status: Fixed by PR #2063, merged to dev at b1099e68.** Not yet played. It now swims with a hand-made gait from its own bones (models.json gait "swim"): legs held back flat along the body, the tail sweeping side to side as a wave growing to the tip, the trunk and neck a little against it, whenever its body is below the water; on the bank it crawls as before, the change a 0.25 s blend on the server's smooth height. Test: test_swimmers.gd (every swimmer with a model has a swim look; the alligator's swim moves only its tail and spine). Design: docs/design/ALLIGATOR_SWIMMING.md.

## 193. The stone pillar's cap floats; a fence or gate post hangs in the air on a slope

**Found by:** the picture checker's confirm run on the laptop (26 Nov 2026, piece_stone_pillar, piece_iron_gate_open): "The capital slab floats detached with a clear gap above the pillar shaft"; "The latch post hovers above the ground". **Status: Fixed by PR #2062, merged to dev at f68d9168.** Not yet played. The stone pillar's six 0.34 m blocks stopped at 2.29 m under a cap that starts at 2.46 m; they are now 0.37 m and meet it. A piece stands at the ground under its middle, so on a slope the downhill post of a 2 m fence or gate hung up to 0.5 m in the air; every fence and gate post is now drawn 0.5 m down into the ground (its solid is unchanged). Checked in pictures from tools/piece_view.gd.

## 192. A hand craft waits forever behind a station craft you walked away from

**Found by:** robot, goals run 3 on Lane A (head 350332b9, 28 Nov 2026): Twine, a Bone - Needle and a wicker basket queued behind a Clay hearth craft never came; the game said "Your craft waits: go back to the clay hearth". **Status: Fixed by PR #2061, merged to dev at 8582a7e9.** Not yet played. The craft queue only ever worked its first craft, so a station craft waiting for its station held every craft behind it. Now, while the first craft waits for a station you are not at, the first craft behind it that can be made where you are (a hand craft, or one for a station you are at, with its parts in reach) moves in front and is made; the waiting craft is next again with the time it had already worked. A server restart in between starts the waiting craft over. Test: src/worldgen/tools/test_craft_finish.gd (case 6).

## 191. Baby deer have antlers

**Found by:** Dave, play, 29 Nov 2026: "the baby deer have antlers is there any way to remove the antlers". **Status: Fixed by PR #2059, merged to dev at a479e370.** Not yet played. A fawn was drawn as its mother's species at half size, from a look picked by its id, and four of the deer's seven looks are stags, so most fawns were small stags. The moose and elk calves were the adult model shrunk, antlers and all, and the code-built stand-in (drawn while model files load) grew antlers on every second young one. Now a fawn is only ever one of the three hind looks (deer variants marked `antlers: true` are skipped for the young), the moose and elk calves have the adult's antler surface hidden (`young_hide` in data/animals/models.json), and the code-built young never grow antlers. Adults keep theirs. Horned young (bighorn, goats, buffalo, wildebeest, rhino) are not changed. Test: src/worldgen/tools/test_animal_model_load.gd.

## 190. Animal looks: the calf's lie froze half way down, the tiger's paws sank when grazing

**Found by:** the every-look picture check (laptop, dev ee0ea9a2, 28 Nov 2026: 58 looks, adult and young, project files looks_*_report.txt, looks_ground_check.txt, looks_pictures_1..5.zip). Everything else stood on the ground and looked like its animal. **Status: Fixed by PR #2058, merged to dev at 9b4732f6.** Not yet played. (1) The calf (the cow's young) had no lying clip of its own, so it lay with its stand-to-lie step and froze bowed half way down; it now plays its own Lying clip (models.json cow young_model clips "19"). (2) The tiger's grazing clip (Eating_01-IP) put its paws 8.6 cm into the ground; that clip is now lifted 8.5 cm (ground_clips), as its Idle_2 already was.

## 186. Resource layers: the richest ground was on the peaks, not at the mountain foot

**Found by:** Dave, 27 Nov 2026, restating the resource design as a layered cake (R-RES-LAYERS): "we need to make sure that super rich layer is right around the bottom of the mountain or on the first plateau"; the coordinator's check against dev found three gaps and he said go. **Status: Fixed by PR #2034, merged to dev at 882f7310.** Not yet played. (1) Ore chances and sizes and source size rose with the journey all the way to the peaks; now they follow `rich` (RD-16 in docs/design/RESOURCE_DISTRIBUTION.md), highest at the foot and first plateau, still good above. (2) Copper and tin lay on dry land at 1% a try; now 2.5% inside their area. (3) The shore strip had no iron and iron sizes did not grow; now iron covers the whole island and is small by the shore, bigger going up. Takes effect on a server restart (scatter and sources are built from the seed at start, not baked or saved): no re-bake or world reset. Tests: test_resource_landscape (rich layer, iron to the shore), test_copper_rocks (iron sizes by height).

## 189. Iron and mail armour draws flat black

**Found by:** the picture checker's worn-item sweep on the laptop, 26 Nov 2026: the iron helm, brigandine, breastplate, mail shirt, hauberk, coif and chausses showed as flat black shapes with no shading. **Status: Fixed by PR #2032, merged to dev at 23a0fb96.** They used the shiny metal look (85% metallic), which draws black wherever nothing bright is there to reflect. Iron and mail now have their own drab, matt grey look (R-ITEM-IRON-LOOK); steel and bronze keep the shiny one. The same pictures showed the steel half plate near black too (shiny metal at 85% and a mid-grey colour): steel now has a bright steel colour (#c0c6ce) and the metal look is smoother with 30% of its colour lit as paint, so steel reads bright and shiny beside the drab iron. Not yet played.

## 177. A held tool sits in a ball at the wrist with the open hand hanging below it

**Found by:** the picture checker's held-item sweep (held_spear_*.png, held_stone_axe_*.png, held_wooden_spear_*.png in the project files), 26 Nov 2026: "a smooth fingerless ball at the wrist with the shaft through it, and the open real hand below". **Status: Fixed by PRs #2029 and #2033, merged to dev at e14e5006 and 258d9986.** Dave picked the real hand, 27 Nov 2026 ("2. real hand"); the hand drawn shorter and a finger bone made at load both left the fingers open, and Dave then ruled, 27 Nov 2026: "ok for now just keep the hand open but place the tools and weapons right on the hand where it should be when the hand is closed." Cause: Dave's body has no finger bones, so since his decision card of 5 Nov 2026 a 10 cm skin-coloured ball is drawn round every third-person grip (`held_item.gd third_fist_on`); the hand stays open and its fingers hang 10 to 15 cm below the ball. The code option (`dynasty_grip.gd`, a modifier on the body): while a hand mount holds a gripped tool (one that got the ball: not food or a kit carried in the palm, nor the bow), the ball is not drawn and the open hand is drawn as it is (CLOSED_LENGTH and CLOSED_THICK 1.0); the handle crosses the hand 11 cm from the wrist (`dynasty_body.gd` GRIP_FROM_WRIST_M), where the fingers meet the palm and a closed hand would hold it, and lies on the palm, 5 cm off the hand's line (GRIP_PALM_M; Dave 27 Nov 2026: "the tools should be on the inside of the hand on the palm. same orientation"); with nothing held the hand opens again, eased over 0.12 s. Each hand mount hangs on a bone of its own under the hand whose scale undoes the hand's, so the tool keeps its size and turn even when code reads the hand before the frame's modifiers ran (another player's spear, `player_view.gd follow_hand`). Bodies without the modifier keep the ball. `test_hand_grip`; `tools/shot_held.gd` and `tools/body_pose_shot.gd` take `--fist=ball` for the before pictures. Not yet played.

## 188. Backpacks, bags, the bedroll and quivers have blocks instead of straps

**Found by:** Dave, 27 Nov 2026: "backpacks were sitting on the back but they dont have straps they have big blocky things pretending to be straps." (The picture checker's "pack on the chest" was these blocks.) **Status: Fixed by PR #2031, merged to dev at 91ee05c1.** The pack builder (`worn_look.gd` "pack", all nine pack items) had two 26 cm deep slabs through the chest as straps; it now has two thin 4 cm bands over the shoulders and down the front of the chest, sloping over the shoulder and lying on the bare chest or on the shirt or armour worn under it. The bedroll and the quivers then still drew as the backpack box; since this branch's PR they have looks of their own from the shared shapes (worn_look.gd "bedroll": a roll across the top of the back with ties and a shoulder strap; "quiver": a slanted tube on the back, mouth above the right shoulder with fletchings, a strap across the chest). Not yet played.

## 187. Skin shows through worn clothes and armour

**Found by:** the picture checker's worn-item sweep on the laptop, 26 Nov 2026 (58 of 79 worn items): shins, knees, feet, hands and the midriff poke out through the rigid worn pieces. **Status: Fixed by PR #2030, merged to dev at 0d37a525.** Dave's body now has one tuck-in shape per group of bones (`dynasty_shapes.gd` COVERS): wherever a worn piece sits on a bone (boots on the shins and feet, trousers on the hips, thighs and shins, gloves on the hands, a shirt on the chest and arms), that skin sits about 2 cm further in, inside the pieces. Headwear, cloaks, packs, belts and sandals leave the skin as it is. Not a garment remodel: clothes still do not bend at the joints (R-CORE-GOOD-ENOUGH). Not yet played.

## 185. Running water sounded like a windstorm, even when slow

**Found by:** Dave, 26 Nov 2026: "river running sounds shouldnt be so loud if the water isnt running real fast. right now any moving water sounds like a windstorm"; "slow water should have no ripple sounds other than fish jumping or splashing". Priority (R-CORE-GROUND-WATER-FIRST). Brook and river water slower than 0.4 m/s makes no sound, unless the reach is steep. From there the sound rises 18 dB to full at 1 m/s, and faster water adds at most 3 dB. Rivers now play the brook recording instead of the generated steady noise. Fish splashes and lake laps are unchanged. Fixed by PR #2020, merged to dev at 85d3a5b6. Automated: test_water_width on Lane B. Not yet played.

## 49. Shovel name

Dave asked on 16 Nov 2026 for every Spade to be called a Shovel, including icons and internal names. Fixed by PR #1182, merged to dev at bcd02908. Verified in a Dave play test on 19 Nov 2026 ("Yes it is now called shovel in game").

## 1. Level terrain without lifting the player or creating free fill

Level keeps the feet height from the start of the held action, never edits within 1.2 m of the feet, and every fill costs Soil from the crafting stock. Fixed by PR #1252, merged to dev at a9fd033a. Automated: test_server_items on Dave's PC. Verified in a Dave play test, reported 24 Nov 2026 ("they have all been tested").

## 2. Foundations must use the edited ground surface

Placement height, slope and roof-panel checks read the saved digs and fills. Fixed by PR #1252 (dev a9fd033a). Automated: test_server_items foundation on raised ground. Verified in a Dave play test, reported 24 Nov 2026 ("they have all been tested").

## 3. Rocks must visibly deplete as they are mined

Boulders hold stones by volume at 0.04 a unit (RK-1), crack as they are worked and crumble when mined out; the count survives reload. Fixed by PR #1252 (dev a9fd033a). Automated: test_server_items stone counts. Verified in a Dave play test, reported 24 Nov 2026 ("they have all been tested").

## 4. Keep the hoe menu readable on screen

At most 75% of the window wide, wrapped, in view. First fix PR #1252; second fix after the 19 Nov play test, PR #1283 (dev df8716cf). Verified in a Dave play test, reported 24 Nov 2026 ("they have all been tested").

## 5. Present the hoe actions in a practical order

Level, Plant, Till Garden Grid - 20m Edge Blend, Till Soil 2m, Pathen (one click, one spot), Survey a Path unchanged. Fixed by PR #1252 (dev a9fd033a). Automated: test_server_items Pathen checks. Verified in a Dave play test, reported 24 Nov 2026 ("they have all been tested").

## 6. Make gardening and planting deliberate, quick and predictable

Server-checked neon preview; obstacles and 2 m building clearance refuse before any change; garden grid averages, levels, tills and blends within 20 m, then a 20 s countdown; Till Soil 2m; one-click Plant grid from the crafting stock. Fixed by PR #1252 (dev a9fd033a), validator follow-up PR #1260 (dev a57c24cb). Automated: test_farming and test_farm_prompt on Dave's PC. Verified in a Dave play test, reported 24 Nov 2026 ("they have all been tested").

## 50. Level gives no soil back when it cuts ground

Cutting with Level gives Soil back at the rate a fill of the same depth costs. Fixed by PR #1286, merged to dev at e5272847. Automated: Lane B 201 of 201. Verified in a Dave play test, reported 24 Nov 2026 ("they have all been tested").

## 84. Sixty NPCs cost over 1 ms a server tick (test_npcs timing check red on Lane A)

**Status: Fixed in dev - nothing to play (no behaviour change).** Not found in play: the coordinator, 20 Nov 2026, from Lane A (Dave's PC). test_npcs "60 NPCs cost under 1 ms a tick", run alone, read 1.019 and 1.022 ms on dev 8b83b176, 1.036 and 1.031 on 95bb7530, and 1.036 and 1.039 on 00d407d5 (limit 1.00, load scale 1.00); it passed on David4 and would block the full pass before main. Cause: the goblin camp (entry 71) added three tribe NPCs and their three own markers; most of the test's NPCs (60, 63 with the tribe members) find no free chair on every 10 Hz step and each such claim scanned every marker, and each dormant tribe NPC worked out its anchor twice per player every tick. Fix: PR #1364, merged to dev at 763b8531 (head 0471044d) after independent review (PASS, no Must-fix or Should-fix findings): a claim reads only the markers of its kind (same order, so the same choice), and a dormant NPC's anchor and the tick's settings are read once a tick. The test and its limit are unchanged. Lane A on the exact head: test_npcs alone passed twice at 0.678 and 0.677 ms (the same step count on both runs), test_goblin_camp 0.113 ms at chores (dev 0.127); import 0 errors; 37 of 37 selected tests passed (35 fast, 2 timing), 0 script errors; warnings 381, identical to dev per file.

**Required outcome:** the server's NPC tick stays within its 1 ms budget for 60 NPCs on Dave's PC, with every NPC doing exactly what it did before.

**Acceptance:** test_npcs passes on Lane A run alone; nothing to see in play.

Moved to Fixed on 24 Nov 2026: a test or tooling fix with nothing for a player to check.

## 85. The warning check passed when a script did not parse (merge gate hole)

**Status: Fixed in dev - nothing to play (test tools only).** Not found in play: the coordinator, 20 Nov 2026, from Lane A (Dave's PC). A PR head had a parse error in tools/creature_check.gd. tools/check_warnings.gd runs under --debug, so Godot 4.7.2 stopped it at the local debugger's "debug>" prompt; it never printed its "scripts checked" line and hung to the 600 s timeout, and tools/check_warnings.sh still exited 0 with empty output, so tools/local_check.sh passed ("0 total"). Fix: PR #1365, merged to dev at d0aae1d3 (head 4f27e26d) after independent review (PASS on fb946102; delta PASS on 8a57768a and 4f27e26d). check_warnings.sh passes --ignore-error-breaks (no wait at the prompt), exits 2 when the check did not finish (no godot, timed out, no "scripts checked" line) and 3 when a script does not parse, named on stderr; check_warnings.gd names each script that loads invalid; local_check.sh fails on any of these, and its three-script parse check fails when godot cannot start or times out; --update-baseline refuses to write from a failed run. New self-test tools/test_check_warnings.sh (stub cases and a real-engine case on a broken script in a temp folder). tools/warning_baseline.txt is unchanged. Lane B (David4) on the exact head: the self-test all ok including both real-engine cases; check_warnings exit 0, 381 warnings; local_check PASS; 11 of 11 selected tests passed. Lane A on the exact head: the self-test exit 0 in 23 s; check_warnings exit 0 in 76 s; with the creature_check.gd parse error put back in the lane clone, exit 3 after 77 s, "script does not parse: tools/creature_check.gd", no hang (then discarded); local_check PASS; 11 of 11 selected tests passed.

**Required outcome:** a script that does not parse fails the warning check quickly and by name, on Windows and Linux; a check that did not finish is never reported as a pass.

**Acceptance:** `REQUIRE_GODOT=1 bash tools/test_check_warnings.sh` passes on both lanes; nothing to see in play.

Moved to Fixed on 24 Nov 2026: a test or tooling fix with nothing for a player to check.

## 87. The first look build cost check failed now and then on Lane A (test_look_build_cost flake)

**Status: Fixed in dev - nothing to play (no behaviour change you can see).** Not found in play: the coordinator, 20 Nov 2026, from Lane A (Dave's PC), where test_look_build_cost failed now and then and passed on a rerun, which tonight's gate does not accept. Cause, most likely (not measured apart): the saws are model looks, and the first build of each read its .glb file cold inside the timed build, 56 ms and 248 ms on Dave's PC against the 40 ms limit, 9 to 11 ms on later runs. Fix: PR #1371, merged to dev at c081b92a (head 3389f369) after independent review: BasicLook.warm_models() reads every model look's file ahead when the inventory looks are prewarmed at join (on the loader thread in a window, on the main thread headless), so the first build should no longer wait on the disk. The test reads them ahead the same way, checks that every model look's file was read ahead, and keeps the 40 ms limit; it now runs alone in the serial lane (tools/test_lanes.json). Lane B (David4) on the exact head: local_check PASS, 381 warnings zero new, 120 of 120 selected tests passed, 0 script errors, join smoke clean; test_look_build_cost alone 3 of 3 PASS, files read ahead in 19.6, 19.3 and 20.5 ms (3 files), slowest look plant_fibre 5.5 ms. Lane A (Dave's PC) on the exact head: test_look_build_cost alone 3 of 3 PASS, files read ahead in 31.2, 31.4 and 29.7 ms (3 files, every model look's file read ahead), slowest look plant_fibre 6.9, 7.2 and 6.9 ms, no saw among the slowest.

**Required outcome:** the first build of every item look stays under 40 ms on Dave's PC, with the cost of reading model files paid once at join, not in the middle of play.

**Acceptance:** test_look_build_cost passes alone on Lane A every time; nothing to see in play. In a window the read ahead runs on the loader thread, not yet seen on screen.

Moved to Fixed on 24 Nov 2026: a test or tooling fix with nothing for a player to check.

## 96. Picture rig character started high in the air, so the ground loaded slowly before it dropped to the spot

**Status: Implemented - debug tooling only; verified on Lane A, nothing for a player to check.** Dave, 20 Nov 2026, after watching the rig run on his PC: "the character is spawning way up in the air which causes ground loading to go slower and they eventually load in drop to the ground and then quit."

**Required outcome:** "they should start 1m above ground then face whatever it is they need to photograph and take the images."

**Cause:** the shot runner (src/debug/shot_runner.gd) held the body at 400 m above each spot until the ground there loaded, and only then put it at the shot height. --frametime started counting 10 s after joining, wherever the body was at that moment.

**As built (PR #1384, reviewed head 07a92b06, dev 51352924):**
- The runner asks the server for the ground height at the spot. It starts the body 1 m above that height (aerial shots over 40 m and absolute-height shots start at their own height), held so it cannot fall through ground that has not loaded. Once the ground under it has collision, the body moves to the shot height. The 400 m hold is deleted.
- Subject shots (--pieces, --look, --showroom and held items) also hide the plants, so a reed bed cannot block the subject.
- A plain spawn view faces the camp fire, the way a new character does.
- --frametime measures standing at the spot after landing, and look_rig.sh prints the frametime line itself.

This changes debug tooling only. There is no game, protocol, save or terrain change.

**Evidence:**
- Independent review PASS on 07a92b06.
- Lane B: 26 PASS / 0 FAIL, and warnings stay at 381.
- Lane A, windowed, 5 runs, all exit 0. Every start was about 1 m over the server ground (y 5.7 over 4.7), and every landing was 1.7 m over it. The camp fire, pieces, saw and showroom were visible.
- Remaining issues found by these runs, outside the rig: the spawn frame time had 4 frames over 100 ms (max 138.5 ms); two showroom pictures miss their items on the sandy slope at the new spawn (the framing was already like that before this change); and reeds stand in front of a new player's first view.

**Acceptance:** run tools/look_rig.sh at the spawn. The log shows "starts at y" about 1 m over the ground, then "landed", and the picture shows its subject. A --frametime run prints its frametime line from the script.

Not a game change; nothing to play.

Moved to Fixed on 24 Nov 2026: a test or tooling fix with nothing for a player to check.

## 119. The goblin camp is at the cave nearest the spawn

**Status: Replaced by entry 131 (the camp brings its own cave, PR #1456).** The camp no longer stands at 3,4#8006; the text below is history. Dave, 21 Nov 2026: "I think we should move the goblins cave much closer to spawn so people might actually find it. it should probably be right in the closest mountain or hill to the spawn point then we can make a path to it for players later." And: "include that before merging to main."

**What was found:** the Ragtooth camp sat at spring cave 3,4#8013, about 3.6 km north-north-west of the spawn. The nearest cave is 3,4#8006, about 1.6 km west-south-west. The nearer hills, about 1.2 km south and north of the spawn, have no cave.

**Required outcome:** the whole camp (cave, five goblins, props, stock, keep zone) at the nearest hill or cave to the spawn, nothing left at the old place, existing worlds loading with the camp at the new place. No path yet.

**As built (PR #1378, reviewed head e5846163, merged to dev at 1acec47b):**
- data/creatures/goblin_tribes.json: the camp moves to cave 3,4#8006, with its mouth at x 56560 z 71776 and its fire at x 56608 z 71800. The fire, Small chest, two Log benches, Drying rack, Tanning rack and the five goblins stand on a dry bench of 3 to 11 degrees on the brook's south bank. The bench is about 50 m south-east of the mouth. The wood and fibre points are on the slope 25 to 40 m further east. Every spot was read from the baked tile and is checked on it by test_goblin_camp.
- TileTerrainData.CAMP_CAVES keeps wild goblins and animal dens out of the camp cave. Without it, 8006 would hold a goblin band and a wolf den. 8013 is no longer reserved; by its id it holds neither, and the tile's always-goblins cave stays 3,4#8002.
- The new mouth is farther from the camp than angry_keep_m. A struck goblin running for the mouth now goes all the way in, and gives up after twice the run time plus 10 s. While in the cave it also counts a striker who waits at its camp spot, so it stays in until that striker goes.
- Existing worlds: the fire and props are laid by the server and never saved, so after a restart the camp is at the new cave and nothing is left at the old one. Standing, anger and the stock clock carry over per tribe.
- The test that the camp's stock carries over a server restart (entry 86) went in with it.
- Provisional: GOBLIN-19 in docs/design/GOBLIN_CAMP.md. A possible follow-up for Dave is a cave carved into the nearer hill about 1.2 km from the spawn; it needs cave carving, a TERRAIN_VERSION and a new starter cache.

**Evidence:**
- Independent review PASS on d9d5b30b, 948659f8, 6673aad0, d97be1f2 and e5846163.
- Lane B on 6673aad0: 268 pass / 1 fail. test_goblin_camp failed because Skritch stopped short of the mouth; this was fixed.
- Lane B on e5846163: 270 pass / 0 fail (260 fast, 8 timing, test_worldgen and test_bake_from_record), test_goblin_camp 0 failures. Warnings stay at 381, validate_items had 0 errors, all 340 looks are drawable, and the join smoke was clean.
- Tile 3,4's mines are identical before and after the move (a one-off Lane B check, print_tile_mines_3_4.gd in the project files: MINES 2 on both), so the version 79 starter cache stays valid.

**Acceptance:** walk about 1.6 km west and a little south from the spawn to the brook coming out of the hill. The Ragtooth camp is by the cave mouth, with the goblins at their chores. Strike one and they all run into the cave, staying in while you wait at the camp. Nothing is left at the old cave.

Not yet played.

Moved to Fixed on 24 Nov 2026: superseded by entry 131 (still in BugsList_Current.md), nothing left to play.

## 137. The fibre backpack did not show as something to take off

Tester DungeonMaster, build 9257, [QA #8](https://github.com/DSul3791/DynastyALWL-QA/issues/8) ("fibre backpack not appearing as unequippable"). The tester's "fibre backpack" was the Fibre - Shoulder bag, renamed Fibre - Backpack by Dave's ruling of 24 Nov 2026 (entry 143). Worn, it is listed on the Tab character screen's worn list with Take off, and its gear well opens it like any worn bag (CONTROLS.md). Closed 24 Nov 2026 with the rename; nothing else was found wrong.

## 7. Sickle and scythe do nothing when swung

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

Dave, 18 Nov 2026: "the first time I tried to use a sickle and a scythe they didn't actually do anything. I left clicked and they just said nothing to use on." Cause: no left-click action was ever built for either tool; the swing fell through to the generic "nothing to use it on yet" line. A sickle only raised a grain crop's E harvest to the full yield when it was on the hotbar, and the scythe did nothing at all.

Intended behaviour (Dave, 18 Nov 2026):

- "the sickle should be faster than picking grass by hand so it can gather everything in a 1.5 circle instantly one swing. the scythe gathers everything in a 3m circle instantly. the sickle is a nice light tool, the scythe is a large heavier tool"; "its radius".
- "they only gather grasses or destroy bushes. they do not pickup bushes like a pickaxe. and they do not pick berries. they only pick grasses and grains like tall grass, wheet, barley, they are great for harvesting a garden full of grains."
- "if you use them on bushes or tall grasses they should gather more faster. just like the pickaxe on a rock" (higher tiers give more).

Status: Implemented - fixed in dev. Found in Dave's play test, 18 Nov; PR #1269, fix not yet played. One left click with the tool in hand, round the player: grasses gathered, ripe grain on beds and plots reaped at the full yield, bushes cut down, everything else left; the ground grass in the circle lies down. Every sickle and scythe works by its material, so the Copper sickle and scythe the tool tiers change is adding get the Copper factor without further work. Values in `data/items/drops.json` `swath`.

Assumed on Dave's behalf (provisional):

- SW-1: the circle is centred on the player.
- SW-2: grasses give more by tier: Copper 1.5x, Bronze 2x, Iron 2.5x, Steel 3x what one pick by hand gives. Grasses: tall grass, thatching grass, dune grass, cotton grass, common reed, stormreed.
- SW-3: a bush cut by a swing gives nothing (no sticks, leaves or berries).
- SW-4: grain is wheat, barley, oats and rye; unripe grain stays standing; flax and other crops stay for E; reaped grain gets the normal full yield, not the tier bonus. A scythe now also gives grain its full yield, as a sickle does.
- SW-5: one sickle swing every 0.45 s at light effort (0.5), one scythe swing every 1.1 s at heavy effort (0.95); weights are unchanged (sickle 0.4 kg, scythe 1.8 kg). One wear per swing.

## 8-48. Problems Dave found in play, 12-18 Nov 2026 (49 is in BugsList_Fixed.md)

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

Recorded 19 Nov from Dave's own messages. Each of his lists of answers and problems was the result of a play session, so each row comes from a message of his, nearly all of them reports from play (rows 15 and 24 were questions). "Fix in dev" is the change made after his report; "Fix not yet played" means no message from him about the fixed version yet. Where a row says *inferred*, his words imply it rather than say it. Dates are UTC. An entry moves to BugsList_Fixed.md once Dave confirms its fix in play.

| # | What Dave found in play (date) | Fix in dev | Play status |
|---|---|---|---|
| 8 | Merchant silently stopped buying; Hob's talk window too low "now that we have a hotbar" (12-13 Nov) | #1062, #1080 | Fix not yet played |
| 9 | Admin Reset World removed things the server placed, like dens (12 Nov, *inferred* from play) | #1051 | Fix not yet played |
| 10 | Started at spawn after quitting, campfire gone (13 Nov) | #1160 (start where you quit) | Fix not yet played |
| 11 | Goals should show counts like "Gather plant fiber 0/50" (14 Nov) | #1138 | Fix not yet played |
| 12 | Inventory pauses a few seconds when opened (14 Nov) | #1139 | Fix not yet played |
| 13 | Coins change denomination away from a vendor (14 Nov) | #1140 | Fix not yet played |
| 14 | Fog-like haze under a bright blue sky (14 Nov) | Fog PRs #1137, #1142, #1143, #1146, #1158 | Fix not yet played |
| 15 | Planting pause: Dave asked whether planting a bush or sapling could avoid rebuilding the whole square (15 Nov; unclear whether he hit the pause in play) | #1166 | Fix not yet played |
| 16 | Felled trees fell whole with a yellow line instead of in logs (16 Nov) | #1177 | Fix played (*inferred*: on 16 Nov he then walked through the fallen logs and reported only their rolling, entry 17) |
| 17 | Logs flipped into the terrain instead of rolling (16 Nov); after that fix, logs rolled in stops and starts (17 Nov) | #1188, then #1238 | Fix played: #1188 on 17 Nov (stops and starts); #1238 fix not yet played |
| 18 | Hammer right-click list too long to find anything (16 Nov) | #1181 build screen | Unclear: the old long list was played; right after #1181 merged he asked that "search should look in every group" (it already does while text is typed), so it is not known whether he had tried the new screen |
| 19 | Forest rain "sounds nice" apart from a puddle bloop (16 Nov) | #1184 | He said the rain on the trees "sounds nice"; bloop fix not yet played |
| 20 | Torch recipe had been changed; doused torch should not exist (16 Nov) | #1187, #1198 | Fix not yet played |
| 21 | Could not drop items, "too much on the ground" (16 Nov) | #1199 | Fix not yet played |
| 22 | Copper rocks not found; tin and limestone found (16-17 Nov) | Copper and tin rocks #1202, #1203, #1206, #1209, then #1227 | He liked the new rock pictures (17 Nov, "I like them"); #1227 not yet played |
| 23 | Smelter: fuel slot wording, fire showing before lit, prompts (17 Nov) | #1205 | Fix not yet played |
| 24 | Asked whether campfires leave charcoal yet (17 Nov; a question, not a play fault) | #1204, #1207 | Fix not yet played. He placed a Primitive kiln on 17 Nov (entry 37, his words) |
| 25 | Stations listed every recipe; Primitive smithy had a separate chest (17 Nov) | #1208, #1212, #1219, #1220 | Fix played (*inferred*, 17-18 Nov: his later reports, entries 31 and 46, are about the new station windows) |
| 26 | Did not know how to use the saw on a log (17 Nov) | #1211 (saw opens the Carpenter's tab) | Fix not yet played |
| 27 | Saw held stabbed through the hand (17 Nov) | #1213 | He said "it looks great" to the close pictures (17 Nov); in game not yet played |
| 28 | Survey a Path stopped at longer distances (17 Nov); after the fix, road building ran slow then fast (18 Nov) | #1214, then #1232 | Fix played: #1214 on 18 Nov (worked, uneven pace); #1232 fix not yet played |
| 29 | Blueprints stayed green when blocked; nothing could be placed on a foundation (17 Nov) | #1216 | Fix not yet played |
| 30 | Edda and Hob still in the old place, no fire, after pulling dev (17 Nov) | #1222, #1223 | Fix played: #1222 on 17 Nov (did not appear); #1223 fix not yet played |
| 31 | Inventory highlights wrong at a campfire (fiddleheads) (17 Nov) | #1237 | Fix not yet played |
| 32 | Couldn't make a shovel near the water; craft countdown hangs at zero (17 Nov) | #1242 | Fix not yet played |
| 33 | Primitive smithy blueprint already burning; needs a stone anvil (17 Nov) | #1240 | Fix not yet played |
| 34 | Arm waving when picking things up (17 Nov) | #1239 | Fix not yet played |
| 35 | Goal list asked for a Hoe without the stations first (17 Nov) | #1244 | Fix not yet played |
| 36 | Mortar and pestle made a hammer-like tool (17 Nov) | #1245 | Fix not yet played |
| 37 | Primitive kiln asked for more than its recipe (17 Nov) | #1246 (blueprints take supplies only from hammer hits) | Fix not yet played |
| 38 | Holding E to eat: played the first version, wanted 3x faster and no sound (17 Nov) | #1225, then #1226 | Fix played: #1225 on 17 Nov; #1226 fix not yet played |
| 39 | Characters start feeble, fitness zero (17 Nov) | #1235 | Fix not yet played |
| 40 | Chests show a craft window; sizes should follow slots (18 Nov) | #1229, #1231 | Fix not yet played |
| 41 | Torch light feels too dim (18 Nov) | #1230 | Fix not yet played |
| 42 | Fire stops lighting things a few steps away (18 Nov) | #1233 | Fix not yet played |
| 43 | Picking up only 5 at a time (18 Nov) | #1234 | Fix not yet played |
| 44 | "Make a bed" goal not completed by the straw bed; bed has no use and does not look flat (18 Nov) | #1241, #1243 | Fix not yet played |
| 45 | Terrain unloaded for many minutes by the stream, then levelled (18 Nov) | #1248 | Fix not yet played |
| 46 | Craft button should be Craft 1 / Craft x (17 Nov, *inferred* from using the Craft button of #1056) | #1228 | Fix not yet played |
| 47 | Crafting ran on past the quantity; click should only select (12 Nov) | #1056 | Unclear (two-step inference: he used a Craft button and asked for it to be split, entry 46) |
| 48 | Felling, carrying and processing of the 15 Nov wood system | #1148-#1153 | Partly played: felling (entry 16), logs (17), saw (26); chopping block, sawbuck, carving station, bows and benches unclear |

Delivered with no play evidence yet (not yet played): door system (13 Nov), plumbing and wells, backpack tiers #1171, cooking stations #1218, no spawning near builds #1215, tool tiers #1247 #1267, chisel tiers #1272, dig water #1268, the 18 Nov audit fixes, and the server and client split pieces.

## 51. The first foundation snaps to an invisible grid

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented — fixed in dev.** Found in Dave's play test on 19 Nov 2026, on dev around 607e25db. Fixed by PR #1284, merged to dev at 5d10056e after independent review. Lane B (David4) passed on the exact head 0000caa0: 30 of 30 placement and always-set tests, plus the startup and world-load smoke. The fix has not been played yet.

Dave, 19 Nov 2026: "trying to place a foundation down and it seems to be snapping to some imaginary grid but there are no other foundations down. the first foundation should be able to be placed anywhere facing any direction according to which way I am facing. if I turn it should turn with me."

**Cause:** in `src/shared/placement_rules.gd`, `snap()` handled a foundation with no other foundation within reach the same way as any other building piece. It rounded the spot to a 2 m grid and the turn to a quarter turn. The ghost and the server both use `snap()`, so both snapped the same way. This has been the behaviour since building pieces were first added. Entries 1 to 6 and the placement work in #1216 did not cause it.

**Required outcome:**
- **First foundation:** with no foundation beside it or under it, a foundation of any tier, including the Crude thatch floor, goes exactly where it is aimed. It faces the way the player faces and turns as the player turns. The ghost and the server agree.
- **Later foundations:** a foundation placed next to or on top of a standing one still snaps to it, edge to edge, corner to corner or stacked, at that foundation's turn.
- **Pieces on a turned foundation:** everything that snaps to a foundation follows its turn. That covers:
  - walls, doorways and windows on its edges;
  - floors, pillars and railings;
  - the next foundation;
  - stations and furniture on its top;
  - roof panels and roof corners on its walls and ceilings;
  - saved building plans.
- **Slopes:** the ground under a turned foundation is read at its own turn. So on a slope, a foundation turned 45 degrees can be too steep where the same foundation square on is not. The red ghost and the server's refusal agree.

**Acceptance:** with no foundation nearby, hold a foundation and turn. The ghost turns smoothly with you and follows the aim with no jumps. Place it at an odd angle. Then add a second foundation, walls, a doorway and a roof: each one lines up with the turned first foundation.

## 52. Eat food straight from the hotbar

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test on 19 Nov 2026. Fixed by PR #1287, merged to dev at 356f73ba (head deade241) after independent review. Lane A (Dave's PC) passed on the exact head: 60 of 60 fast tests, including the new test_hotbar_eat. The fix has not been played yet.

Dave, 19 Nov 2026: "if you click on foot in a hotbar or hold down the hotbar key on a food item it should just eat the food and keep eating it like holding E in the inventory."

**Required outcome:** food, drink or medicine on the hotbar is eaten, not taken in hand. Its number key, or a left click on its hotbar box with the inventory open, eats one bite. Holding the key or the button keeps eating through the same hold as E in the inventory, with the same pace, sounds, fullness limit and server checks. It stops when you let go, the stack runs out (the slot empties) or you are full. The hand keeps whatever it held.

**Acceptance:** put berries in a hotbar slot with an axe in hand. Tap the berries' key: one bite, and the axe stays in hand. Hold the key: bites keep coming until you let go or the berries are gone. With the inventory open, click the berries' box for one bite, or hold it to keep eating. Dragging the berries off the hotbar eats nothing.

## 53. Chests refuse items when they are not full

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test on 19 Nov 2026. Fixed by PR #1281, merged to dev at 16cee6e4 (head 691c3893) after independent review. Lane A (Dave's PC) on the exact head: 272 of 273 selected tests passed, with all chest, crate, cart and cooking tests passing; the one failure was an unrelated sickle swing-pace timing check (test_swath) that passed when run alone. Fix not yet played.

Dave, 19 Nov 2026: "chests must have a weight limit which they shouldn't because they are not full but I cant put anything in them."

**Cause:** every storage container had a weight cap in its data (`data/items/structures.json` `max_kg`: Woven chest 40 kg, Plank chest 150 kg and so on, placeholders since the first chest), and the server refused a put past it even with free slots. It was not a recent change and not the player's own carry check.

**Required outcome:** a chest takes items until its slots are full, whatever they weigh. No storage container has a weight limit (chests, crates, shelves, barrels, cupboards, racks, the cellar and the rest). Only a handcart, sled or wagon keeps its payload, which also limits a crate riding on one. The validator refuses a weight limit on anything but a vehicle.

**Acceptance:** fill a Woven chest with stone, logs and other heavy things: it takes them until every slot holds something, and only then refuses.

Assumed on Dave's behalf (provisional):

- CH-1: the ruling covers every storage container, not only those named chest; vehicles keep their payload.
- CH-2: this supersedes the 18 Nov ruling that the Large wooden chest holds more weight than the Ornate chest; the Large wooden chest now differs by its larger footprint and its slots (42 against 48).

## 54. Stumps hang in the air after digging out a tree

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test on 19 Nov 2026. Fixed by PR #1294, merged to dev at 4bd5b878 (head ae18b8a5) after independent review. Lane B (David4) on the exact head: 252 of 252 selected tests passed, including the new test_stump_undermined; validate_items 0 errors; join smoke clean. Fix not yet played.

Dave, 19 Nov 2026: "when I dig under trees with a shovel and remove all the dirt the trees fall but the stumps get stuck in the air and cant be broken or chopped up. they should just break and fall to the gorund." Then: "I was thinking the stump can just break into its components and fall".

**Cause:** a tree brought down by digging always left its stump at the old ground height, and nothing looked at a stump's ground again (loose things settle after a dig; stumps were skipped). A stump has no collision for the axe, so over a hole the swing went through it to the bottom of the hole and never named the stump.

**Required outcome:** a stump whose ground is dug away breaks into what chopping it gives (firewood, kindling, sticks by stump size, the existing stump drops) and the pieces fall to the ground below. A dug-out tree leaves no stump. Stumps already hanging over holes in a saved world break on their own soon after the server starts. Only the stumps near the dig are looked at.

**Acceptance:** dig all the dirt from under a tree: it falls, its stump breaks, and firewood, kindling and sticks lie in the hole. Dig the ground from under an old stump: the same. Load a world with a floating stump: it is gone within a minute or so, its pieces on the ground.

Checked, not changed: standing trees already fall when dug under; loose items and logs already settle. Boulders do not move when dug under either; not reported, left as they are.

Assumed on Dave's behalf (provisional):

- SU-1: a stump other than a dug-out tree's breaks when less than 35 % of the ground is left in a disc under it whose radius is twice the stump radius plus 0.5 m, 0.6 m deep (drops.json dig_fell stump_*).
- SU-2: the pieces are world drops (no player's luck), as when a road clears a stump.
- SU-3: stumps loaded from a save are checked 25 at a time each slow tick.

## 55. An axe does no damage to an animal

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test on 19 Nov 2026. Fixed by PR #1285, merged to dev at 2ccc6bbf (head 7097aa2c) after independent review. Lane B (David4) on the exact head: 420 of 420 tests passed, including test_hit_numbers; validate_items 0 errors; join smoke clean. Fix not yet played.

Dave, 19 Nov 2026: "I just tried to hit a pig with an axe and it is doing no damage." Then: "also any thing in your hand should be able to be used as a weapon."

**Cause:** only a spear's left click ever sent an attack. An axe or pick swing at an animal went down the ground, tree and rock path, and every other tool, and every weapon that is not a spear (swords, maces, pikes, shields), only showed a hint. The server also refused a blow from anything that was not a weapon with damage. It was not caused by the 18 Nov tool-tier or audit work. Spears (jab and throw) and bows were not affected: Dave's spear killing a bear on 18 Nov is play evidence that spear damage works.

**Required outcome:** a left click with anything in hand at an animal in reach hurts it. An axe or pick hits it at the impact of its normal swing. A weapon keeps its own damage and reach. A spear still jabs and a bow still shoots. Placing a piece, the hoe's list and the build screen keep their clicks. A broken item, or logs on the shoulder, strike nothing.

**Acceptance:** swing a Stone axe at a boar (the game's pig; there is no pig animal): it takes damage and dies in about six blows. Do the same with a pickaxe, a hammer, a sword and a knife: each hurts it. Swing an axe at a tree with no animal near: it chops as before.

Assumed on Dave's behalf (provisional):

- MELEE-1: the damage of an item with none of its own (`data/items/melee.json`): axe 7, pick 6, hammer 5, knife 4, shovel 4, scythe 4, hoe 3, sickle 3, saw 2, chisel 2, any other tool 2, a weapon with no damage (a shield; a sling shoots instead) 3, anything else 1. Tools and such weapons gain 1 for each tier above Stone and Copper: Stone axe 7, Bronze 8, Iron 9, Steel 10. Reach 2.5 m, and 1.8 m for a knife, sickle, saw, chisel or anything else. Picked against animal health (rabbit 5, deer 20, wolf 30, boar 40, bear 120) and the Stone spear's 8.

## 56. Hits on an animal are hard to see or hear

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test on 19 Nov 2026 (the bear he killed with a spear on 18 Nov). Fixed by PR #1295, merged to dev at 4d37e7c2 (head e7332402) after independent review. Lane B (David4) on the exact head: 270 of 270 selected tests passed, including test_hit_numbers, test_slot_sounds and test_hunt_feedback; validate_items 0 errors; join smoke clean. Fix not yet played.

Dave, 19 Nov 2026: "yesterday I hit a bear with a spear and it killed it but I couldnt tell it was doing damage. there need to be damage numbers or better hit sounds. or both"

**Cause:** damage numbers already existed (on by default, Esc > Settings > Gameplay) but floated 1.5 m in front of the eye, small, for under a second. The flesh thud played for every number, tree and rock blows too, so it did not mean "you hit the animal", and the animal itself showed nothing.

**Required outcome:** both. Every blow in hand that lands on an animal shows its damage as a large number at the wound that pops in, holds and floats up. It thuds with the flesh sound at the wound, which every player near can hear. The animal flinches. A miss is only the swing or the jab. Tree and rock blows no longer thud as flesh.

**Acceptance:** jab a deer with a spear and hit a boar with an axe: each hit shows a number on the animal, thuds and makes the body jolt. Swing at the air: no number, no thud. An arrow or a thrown spear also thuds and makes the body jolt; its number shows at the animal's feet, as before.

Not done: a boar or pig makes no pain call when hit, since there is no boar or pig sound. Bears, wolves, deer, rabbits, foxes and moose already call when a hit makes them flee or charge. A hit always does at least 1 damage, so there is no zero-damage hit to tell apart.

Assumed on Dave's behalf (provisional):

- HIT-1: the number is 96 px (was 64), pops in 1.35 times larger and settles in 0.12 s, holds 0.5 s and is gone at 1.4 s (was 0.9 s), 0.3 m above the wound. Same gold colour as before.
- HIT-2: the flinch squashes the body to 1.08 wide and 0.88 tall and springs back in 0.2 s.
- HIT-3: the flesh thud is the same loudness for every hit (the hit message carries no damage).

## 57. Seeds planted without the hoe, and seedlings drawn as green boxes

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test on 19 Nov 2026. Fixed by PR #1291, merged to dev at a800f0ba (head c37c0a36) after independent review. Lane B (David4) on the exact head: 423 of 423 tests passed, including test_farming, test_farm_view, test_farm_prompt and test_goal_events; validate_items 0 errors; join smoke clean. Fix not yet played; the plant models are not visually checked.

Dave, 19 Nov 2026: "testing the hoes functionality for placing a garden and somehow after I made the garden and didnt have the hoe in my hand I planted these flowers." Then: "that look like green boxes which makes no sense because they have a model in the game".

**Cause:** pressing E on an empty tilled bed sowed the seed in hand, else the first seed in the pack, with no check of the tool in hand (an older provisional choice, GOALS-REPAIR A-6). Every crop on a bed was drawn with placeholder boxes, even crops whose wild plant has a model.

**Required outcome:** only the hoe in hand with Plant chosen sows. The server checks the hoe on every planting click. E on a bed only waters or harvests; on an empty bed it says to use the hoe's Plant. A crop that also grows wild (chamomile, yarrow, nettle and the other wild herbs, flowers, berries, ferns, reeds and grasses, 70 of 84 crops) wears its wild plant's model, smaller while young. A part-planted plot can be watered with E.

**Acceptance:** with seeds in the pack and no hoe in hand, E on a tilled bed plants nothing and says to use the hoe. With the hoe in hand and Plant chosen, the grid plants. Chamomile seedlings look like small chamomile plants, not boxes.

Follow-up, 19 Nov 2026: wheat, barley, oats, rye, carrot, potato, turnip, cabbage, onion, peas, beet, radish, lettuce and parsnip (no wild plant) now wear Dave's own pictures as crossed picture cards, and the ten vegetables' item icons are cut from his picture of them picked. PR #1304, merged to dev at 25b6ec0f (head 54afede0) after independent review; Lane B (David4) on the exact head: 61 of 61 selected tests passed, including test_farm_prompt and test_farm_view; join smoke clean. Not yet played; the cards and icons are not visually checked in game. The vegetables on the ground or in hand keep their old look. Plants already in Dave's world stay where they are.

**Acceptance (follow-up):** a bed of wheat shows green blades while young, greener ears while growing and golden ears when ripe; each vegetable looks like its picture, smaller while young; the picked vegetables' inventory icons match Dave's picture.

Assumed on Dave's behalf (provisional):

- G-15 (coordinator for Dave): a dug-up bush or a tree seed held in hand is still planted by clicking open ground without the hoe; only bed crops need the hoe.
- CL-1: a crop's wild model is 35, 60, 85 and 100 % of the wild plant's usual height from seedling to ripe, four to a square metre, and is drawn within 40 m.
- CL-2 (#1304): grown heights of the painted crops: wheat 1 m, barley 0.9, oats 1, rye 1.3, carrot 0.35, potato 0.6, turnip 0.4, cabbage 0.4, onion 0.45, peas 0.9, beet 0.4, radish 0.3, lettuce 0.3, parsnip 0.5. A grain is green blades at 12 % and 35 % of its height, then its picture at 85 % tinted green, then as painted when ripe; a vegetable is its picture at 35, 60, 85 and 100 %.

## 58. Garden soil moisture you can see, and irrigation from pipes

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test on 19 Nov 2026. Built in two stages, each independently reviewed. Stage 1, moisture: PR #1292, merged to dev at e93f7cea (head 32e7973c). Lane B (David4): 255 of 256 on 88106362, where the one failure was a note-prefix check; the scoped rerun on 32e7973c passed 15 of 15. Stage 2, irrigation: PR #1299, merged to dev at 921d9950 (head bf3ec38b). Lane B on the exact head: 424 of 424, including test_irrigation, test_farming and test_farm_prompt; validate_items 0 errors; join smoke clean. Fix not yet played; the trench look is a placeholder and has not been seen on screen. Design: docs/design/GARDEN_MOISTURE.md.

Dave, 19 Nov 2026: "now the text does mention watering it which should be a possibility. I also think the rain should water it pretty good. also if it needs water it should show its moisture content that can slowly reduce on hot days with no rain. Im hoping in a temperate climate the rain will provide enough but if not we should be able to run pipes from a water source uphill and have the water run out of irrigation taps or just the end of the pipe onto the garden or into an irrigation trench that should improve the moisture level of the soil around it for upto 30 meters in either direction." Then: "or something like that. think it over come up with a plan and implement it."

**Cause:** soil moisture, rain, drying and hand watering already existed, but nothing showed the moisture. A bucket added only 8 percent, once a day, and a dry day barely mattered. No pipe or channel could reach a bed.

**Required outcome:** aiming at a bed or plot shows its soil as a percentage and as wet, damp or dry (needs water). Rain waters well. Hot dry days dry the soil slowly. A bucket or waterskin pour is worth doing, and dry soil slows the crop. The open end of a pipe or channel over a garden plot pours into it. The hoe's new Irrigation Trench mode digs a trench, and water poured into it soaks every bed and plot within 30 m that is not more than 0.5 m higher.

**Acceptance:** a bed's prompt shows e.g. "soil 15% dry, needs water", and the figure rises after rain and after a bucket pour. With a well or pump uphill and a channel ending over a Medium plot or over a trench dug with the hoe, working the pump raises the moisture of the plot, or of the beds round the trench.

Irrigation taps: the Copper - Tap and Copper - Drip head came with the pipe rework (entry 65). A trench cannot be filled in or picked up yet. A pipe joint in the middle of a run that sits over a plot or trench also pours into it. A plot's room can be one solve out of date, so it may take a little more water than it has room for.

Assumed on Dave's behalf (provisional):

- GM-1: rain adds 600 percent a day times its strength (was 200); heavy rain still fills a bed at once.
- GM-2: a hand pour is up to 8 L into the soil store (25 mm over the bed): 32 percent on a 1 m bed, 8 on a Medium plot. No daily limit; refused at 99 percent.
- GM-3: a day ending below 25 percent grows the crop half a day.
- GM-4: wet from 70 percent, damp from 25, dry below; shown in 5 percent steps.
- GM-5: garden plots catch a pipe or channel end within half their side plus 0.3 m and up to 1.5 m above.
- GM-6: Irrigation trench, new item 1507, structure state 457, no recipe: dug with the hoe, 2 m by 0.5 m, catches water within 1.2 m and up to 1.5 m above.
- GM-7: a trench waters every bed and plot within 30 m of it in any direction that is no more than 0.5 m higher, shared by how much room each soil has.
- GM-8: the hoe's list gains Irrigation Trench as its last row; the other six keep Dave's order.

## 59. Crafting search only looked inside the chosen tab

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's ruling on 19 Nov 2026. Fixed by PR #1308, merged to dev at 63166c94 (head 3267cf27) after independent review. Lane B (David4) on the exact head: 62 of 62 selected tests passed, including test_craft_menu, test_craft_search, test_craft_search_long and test_station_recipe_list; validate_items 0 errors; join smoke clean. Fix not yet played.

Dave, 19 Nov 2026: "the build screen I assume you mean crafting should always search all items. there is no need to have it only search specific categories."

**Cause:** the crafting screen's search (also every station window's) matched only recipes in the chosen tab. The build screen (#1181, entry 18) already searched every group while words were typed, so it is unchanged.

**Required outcome:** words typed in the crafting or station search box search every recipe, whatever tab is chosen. With the box empty a tab shows only its own. No tab is lit while typing; clicking a tab clears the box. A station window still lists only what that station makes.

**Acceptance:** with the Medicine tab chosen, typing "axe" lists the axes. Clearing the box shows only Medicine again.

## 60. Luck rolled below zero; every attribute 0 to 100

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test on 19 Nov 2026. Fixed by PR #1309, merged to dev at 62190765 (head 2940ac6a) after independent review. Lane A (Dave's PC) on the exact head: 253 of 253 selected tests passed (249 fast + 4 timing), including test_server_items, test_save_compat, test_persistence_drills, test_corrupt_character, test_skills, test_trade, test_traps and test_fish_balance; parse check ok; validate_items 0 errors. Fix not yet played. Design: docs/design/ATTRIBUTES.md.

Dave, 19 Nov 2026: "I noticed two different new characters had lucky attribute less than zero. that shouldnt be a thing. all attributes should be between 0 and 100 acting like a percentage." Then: "the most common attribute number people will ever have should be between 40-60 making it like an average attribute but lower or higher like 20-39 or 61-80 should be uncommon and 0-19 and 81-100 should be even rarer but not impossible." On fitness: "no fitness should just start rolled in the middle range", "but only for player characters. when rolling NPCs they could be all over the place".

**Cause:** luck was rolled as two dice of -5 to +5 centred on zero, so about half of new characters went negative; every attribute lived on -10 to +10.

**Required outcome:** every attribute (luck, fitness, strength, memory, dexterity, perception, charisma) is 0 to 100, shown as a percent, and the server never lets one leave that range. A new player character rolls each one: 5 % get 0-19, 20 % 20-39, 50 % 40-60, 20 % 61-80, 5 % 81-100; a player's fitness rolls 40-60. 50 is average. Existing characters keep their values, moved onto the new scale.

**Acceptance:** several new characters on the Tab screen show luck, fitness, strength and memory as percents, none below 0 or above 100, most luck/strength/memory between 40 and 60, fitness always 40 to 60. An existing character loads with its old luck moved onto the new scale (old 0 shows 50).

Not done: NPCs have no attributes yet (the roll has an NPC switch for later). The character creator's draft attribute screen is not connected to the game and still uses the old scale.

Assumed on Dave's behalf (provisional):

- ATTR-1: 50 is the neutral point; below hinders, above helps, each 5 points worth one old point.
- ATTR-3: existing characters are converted (50 + 5 x old), not re-rolled; attributes they never had read 50.
- ATTR-4: the band weights 5/20/50/20/5 (data/items/attributes.json).

## 61. Grass grows back onto paths in patches

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test on 19 Nov 2026. Fixed by PR #1313, merged to dev at 7f80e652 (head e33a3a8c) after independent review. Lane A (Dave's PC) on the exact head: 52 of 52 selected tests passed (51 fast + test_flora_density), including test_placed_clearing; parse check ok. Fix not yet played.

Dave, 19 Nov 2026: "often grass is regrowing into the paths in patches can you check to see why that is happening. it should not be happening."

**Cause:** the grass checked "is this a path or a cleared spot" only at a few ground points per 6 m cell. Each point then scattered its clump of blades up to half the point spacing away (about 0.6 m near, up to 2.85 m far off). A point just beside a path dropped its clump onto it; a trodden path is only 0.6 m wide. Forest litter had the same flaw.

**Required outcome:** no grass blade or litter leaf stands on a trodden path, a surveyed road's 3 m strip, or a placed piece's clearing, near or far.

**Acceptance:** walk a long trodden path and a surveyed road, near and looking far down them: no grass tufts or leaves on them; grass stands right beside them as before.

Not changed: shore reeds and pebbles at a water's edge, and wild small plants (a separate system). A wide grass blade beside a path can still lean over its edge by up to about 0.4 m.

## 62. Server pick page: passwords and server status (part 1 of 2)

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Part 1 implemented - fixed in dev (part 2 is entry 68).** Dave's request and design approval, 19 Nov 2026 (docs/design/SERVER_PICK_PAGE.md). Part 1 is PR #1312, merged to dev at ed566c9b (head 0fa7a0db) after independent review (4 rounds, final PASS on the exact head). Lane A (Dave's PC) on the exact head: 426 of 426 selected tests passed (417 fast + 9 timing), including test_server_auth and test_server_list; join_remote_smoke and join_password_smoke ok (right password welcomed, wrong refused). Protocol 137. Nobody has played it or seen it on screen; part 2 (the page itself and the password box) is next.

Dave, 19 Nov 2026: "servers need the ability to also have a password. so once you pick your server and try to connect we will have a popup that asks for the password. you get 3 tries if you get it wrong. then you get a message that says. you got it wrong 3 times. check your caps lock, and take a minute to recompose. then it should set you back at the pick a server page." And on remembering it: "yes it should."

**Required outcome:** a server can have a password, checked by the server and never sent over the network; the server keeps only a salted hash once it has started (a password typed into server.json is replaced at start; DYNASTY_SERVER_PASSWORD lives in the container's settings); 3 tries per join; the server pick page can see each server's name, players and padlock before joining.

**Acceptance (after part 2):** set a password in the server's server.json (or DYNASTY_SERVER_PASSWORD for Docker); the row shows a padlock; Join asks for it; the right one gets in and is remembered; three wrong ones show the Caps Lock message and go back to the server page.

Assumed on Dave's behalf (provisional):

- SP-1: 5 wrong passwords from one address within a minute refuse that address for a minute.
- SP-2: a client waits 15 s for the server's first handshake word, then 180 s while the player types.

## 63. Animals float when the ground is dug from under them (part 1 of 3 of the animal fixes)

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test on 19 Nov 2026. Fixed by PR #1317, merged to dev at 845b33d0 (head 13258218) after independent review (3 rounds, final PASS on the exact head). Lane A (Dave's PC) on the exact head: 78 of 78 selected tests passed (75 fast + 2 timing + 1 slow), including test_animals_dug_ground; parse check ok. Fix not yet played.

Dave, 19 Nov 2026: "the animals are not moving naturally they are floating in the air if I dig the dirt out under them."

**Cause:** the server placed animals on the generated ground only, never on the digs and fills, and an animal standing still never read the ground again. A hole's steep rim was also a wall to animal walking, so none entered a hole and one dropped in could not leave.

**Required outcome:** an animal stands on the ground as it is now; one dug out from under drops to the new ground, one on a fill stands on it; animals walk into and out of shallow dug holes; natural slopes are unchanged.

**Acceptance:** dig out the ground under a standing animal: it drops into the hole at once; fill under one: it stands on the fill; animals walk over dug ground on its surface, not in the air.

Not changed: boulders (planned separately), NPCs (still on the generated ground), animal attacks.

Assumed on Dave's behalf (provisional):

- GS-1: an animal jumps down at most 2 m and scrambles up at most 1 m in one step where a dig or fill touches its spot; deeper holes stay pits.

## 64. Bandit camps: sites woken by road traffic (part 1 of 5)

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Part 1 implemented - part 2 in entry 75, part 3 in entry 77.** Dave's request and plan approval, 19 Nov 2026 (docs/design/BANDIT_CAMPS.md). Part 1 is PR #1319, merged to dev at 68aad2dd (head e99987a4) after independent review (2 rounds, final PASS on the exact head). Lane B (David4) on the exact head: 204 of 204 selected tests passed (201 fast + 3 timing), including test_bandit_sites; parse check ok, warnings unchanged; join smoke ok. Part 2 (the camp itself) is merged: see entry 75; part 3 (the warnings): entry 77.

Dave, 19 Nov 2026: "We also need to introduce bandit camp spawn areas. I'm thinking these should be predetermined by the seed like plants and trees but they only activate if someone builds a road within 500m of a spawn point. then it will also check to make sure there are no other bandit camps spawn activated within a few kms." Then: "it should be an actual camp though. so in a good spot place a campfire maybe a couple of tamed horses with saddles and a tent or two and from 1 to 5 bandits." And: "I agree with all 5 bandit ideas."

**Required outcome:** bandit camp sites are fixed by the world seed and wake only when a road near them gets busy, with no camp near the starter town, the spawn, buildings or another camp; later parts place the camp, its warnings, the toll and robbery, and the clearing.

**Acceptance (after part 2):** walk or pull a loaded cart up and down a surveyed road far from town for a while: a camp appears 100 to 300 m off the road; none appears near town, near buildings, or within 3 km of another camp.

Assumed on Dave's behalf (provisional):

- BANDIT-1 to BANDIT-7 (docs/design/BANDIT_CAMPS.md): one chance of a site per 1 km square; trip points per 100 m stretch (road 1, hand path 0.5, loaded cart 3), halving every 3 game days; 30 points within 500 m wake a site; sites sit 100 to 300 m off a road on gentle dry ground, 1.5 km from town and spawn, 150 m from buildings, 3 km from another camp; checked once a game hour.

## 65. Pipes, taps and barrels: laid from the hand, copper tier, drip head and tap

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's request, 19 Nov 2026 (voice notes 15:06-15:11Z and rulings at 20:09Z, 20:11Z, 20:26Z, 20:31Z and 21:56Z; design docs/design/PLUMBING_DESIGN.md s9). PR #1306, merged to dev at 893ba95e (head 90398db8) after independent review (several rounds, final PASS on the exact head). Lane A (Dave's PC) on the exact head: 427 of 427 selected tests passed (418 fast + 9 timing), 0 script errors, including test_pipe_runs, test_water_network and test_wooden_plumbing; parse 20 of 20, warnings 407 equal to dev, validate_items 0 errors. Lane B (David4) passed 427 of 427 on the head before (8e2dca0e). Not yet played. The pipe, tap, drip head and barrel looks are not yet seen on screen (the picture checks were skipped while Dave was away).

Dave, 19 Nov 2026: two pipe tiers only, wood (the starter, thick, wears) and copper (the best, 1 copper makes about 3 m); no stone, iron or steel pipe. Pipes are laid click to click from glowing points and ignore collision; barrels linked by pipe share their water. "where ever there is a drip head it will irrigate the soil for 10m in all directions ... as long as that drip head is connected with pipes to a water source that contains any water." "copper taps are objects you can interact with to take a drink like Press E to take a drink or they have a small inventory like 3 spaces if you Press F ... if you put a water container in there it will fill with water". "pipes without taps or drips do not leak any water ... I can place a drip head or tap or barrel anywhere on the pipe where they join. remember pipes are segments and each section has a connection point". "the barrel should have a connection point near the bottom in the center of the barrel so when you put it on the pipe it should snap the middle of the bottom of the barrel to the end of the pipe".

**Required outcome:** with a pipe in hand, laid pipes glow blue and connection points show rings; the first click starts a run, a line shows green or red, the second click lays it from the pack (it may end on the ground). A pipe end with nothing on it loses no water. A tap, drip head or barrel goes on any pipe end or joint. A tap gives a drink with E and fills water containers in its 3 slots (F); a drip head keeps every bed within 10 m fully watered; both only while their pipes reach a barrel or other tank holding water. Linked barrels level their water.

**Acceptance:** fill a barrel, lay copper pipe from its bottom across a garden to the ground, fit a drip head on a joint: beds within 10 m show full moisture while the barrel has water. Fit a tap on the end: E drinks, a Waterskin in its slots fills, and the barrel's water falls. Set a second barrel on a joint: the two barrels level.

Not done: the new item icons need a Godot icon pass. A tap or drip head reaches water through its pipes whatever the height (PV-4). A junction in a network already at its 256-piece cap can leave one half unlinked.

Assumed on Dave's behalf (provisional): PV-1 to PV-10 in docs/design/PLUMBING_DESIGN.md (piece lengths, 30 m longest run, rain into a barrel 1 L a minute, tap fills at 30 L a minute, drip head draws 2 L a minute, a barrel snaps onto a pipe end or joint within 0.6 m, an end laid over a trough or trench still pours into it).

## 66. Animals jump about when they move (part 2 of 3 of the animal fixes)

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test on 19 Nov 2026. Fixed by PR #1324, merged to dev at b7d8e95b (head 70e9a9c5) after independent review (PASS on the exact head after one round of fixes). Lane A (Dave's PC) on the exact head: 50 of 50 selected tests passed, 0 script errors, including test_animal_motion_buffer; parse ok; warnings 407 equal to dev. Not yet played; the smoothness has not been seen on screen.

Dave, 19 Nov 2026: "they are teleporting when they move or whenever I move ... we need to fix the animals to make their movement smooth".

**Cause:** the server moves animals smoothly. A diagnostic run on Lane B (David4) measured at most 1.6 m between sends and no pop-in or pop-out. The client chased each new position as it arrived, about four times a second. The body lunged after every send and slowed before the next, and its walk clip flicked between walk, run and stand.

**Required outcome:** each animal is drawn a little in the past, on the line between the positions it was sent, at a steady speed (src/client/motion_buffer.gd). A late or lost send is bridged for up to 0.3 s. An animal that stood still walks off instead of sliding, and a jump over 25 m (out of a burrow) is drawn at once.

**Acceptance:** stand near a grazing herd, then walk and run past it: animals walk, trot and run without jumps or stutters, and their legs match their speed.

Not changed: NPCs (still their own chase), animal attacks.

## 67. Animals do not react to a player nearby (part 3 of 3 of the animal fixes)

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test on 19 Nov 2026. Fixed by PR #1330, merged to dev at e4f7dc2d (head 3d6ae837) after independent review (PASS on an earlier head; follow-up delta PASS on the exact head). Lane A (Dave's PC) on the exact head: 63 of 63 selected tests passed (62 fast + 1 timing), 0 script errors, including test_animal_reactions; parse ok; warnings 407 equal to dev; validate_items 0 errors. Not yet played.

Dave, 19 Nov 2026: "they are not reacting most of the time to a player nearby ... they also need to react accordingly from reasonable distances."

**Cause:** the sense factors multiply each other down. Being upwind cut sight and hearing by half as well as scent, and trees cut more. A deer noticed a walking player in woods from upwind at about 11 m. Neutral animals ignore players by Dave's 6 Nov rule; that is unchanged.

**Required outcome:** every species' notice, flee and safe distances are in one table (animals.json reactions.notice_flee_safe_m); flock birds notice at their flock's own distance. Deer notice at 60 m, bolt at 35 m and stop at 70 m; elk 70/40/80. Upwind now cuts the whole sense factor only to 0.75 at full wind (was 0.5). A running player (5 m/s or more) is seen and heard 1.5 times farther.

**Acceptance:** walk toward a deer in the open on a calm day: it looks up at about 60 m and runs at about 35 m. Walk toward one from upwind in woods: it notices you much farther off than the old 11 m. Run at one: it bolts sooner than when you walk.

Assumed on Dave's behalf (provisional, in docs/design/ANIMAL_REACTIONS.md): RX-1 the deer and elk distances, RX-2 the upwind cut 0.25, RX-3 running 5 m/s and 1.5 times. Animal attacks doing nothing to him is fine for now (Dave); the attack path does call server_items.hurt_player, and why it does nothing in play was not looked into (docs/design/ANIMAL_REACTIONS.md).

## 68. Server pick page: the page, the password box and Back to servers (part 2 of 2)

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's request and design approval, 19 Nov 2026 (docs/design/SERVER_PICK_PAGE.md; part 1 is entry 62). Part 2 is PR #1321, merged to dev at 0fdc302e (head 159d4b54) after independent review (PASS on a6ebf2be with nits, the should-fix ones fixed; delta PASS on e2f3a82d and on 159d4b54). Lane B (David4) on the exact head: 28 of 28 selected tests passed, including test_server_pick, test_server_list, test_join_address, test_title_page and test_build_stamp; join_remote_smoke and join_password_smoke ok; check_warnings 407, the same as dev; validate_items 0 errors. Not yet played; nobody has seen the page on screen.

Dave, 19 Nov 2026: "if you select play it needs to take you to our server selection page where the top choice is the offical server then all your previously directly connected servers. those servers should show up on the list even if they don't ping just incase they are down for some reason. they could be listed in red. working servers would look normal white or grey text. they should all show server name, ping, status. or something like that and at the bottom of the page could be a button just say add new server, join server(which would join the picked server) you could also join a server by double clicking it on the list."

**Required outcome:** in the testers' client, Play opens the server pick page: the official server on top, then every server added before (last played first); a server that does not answer stays listed in red; each row shows name, players, ping, status and last played; Add new server and Join server buttons, and double-click joins. Join asks for a password when the server has one (3 tries, then the Caps Lock message and back to this page) and remembers it. Joining shows Cancel, and a failed join offers Back to servers. The old one-box join page is deleted (REMOVALS.md).

**Acceptance:** start the client-only build, press Play: the page lists the official server and your saved ones; add an IP and a name such as hannibalshouse.duckdns.org; a server that is off shows red; double-click a working one to reach the character page; a password server asks once and is remembered next time; three wrong tries show the message and return to the page.

Settled by Dave, 21 Nov 2026: "yes continue goes straight in with the last server and character and it remembers the password. yes each row can show server ip, name, player count, ping and status online or not". Continue (when there is a last server and character) goes straight in, with Cancel on the joining screen; with neither it opens the server page. Rows show the player count, not who is online, and under the name the address plus the IP a name points to now: PR #1425, merged to dev at 31dc7fa4 (head e96a76d2) after independent review; Lane A on the exact head: 26 of 26 selected tests passed, including test_server_pick ("a row named by a host name shows the IP it points to"); warnings 381, zero new; join smoke clean. Not yet played.

Assumed on Dave's behalf (provisional):

- SP-5: "Remember on this computer" in the password box is ticked by default.

## 69. Bog iron: stains you can find, Bog iron ore, iron rocks marked

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's request, 19 Nov 2026 (thread "Show bog iron deposits"). PR #1316, merged to dev at 54d66fe3 (head f0dde8b1) after independent review (PASS on f0dde8b1; earlier rounds fixed gathered.json next_number and the stain's triangle count). Lane A (Dave's PC) on the exact head: 311 of 311 selected tests passed (307 fast + 4 timing), 0 script errors, including test_bog_look, test_bog_rows, test_bog_iron, test_iron_saw_route, test_mission001_walkthrough, test_copper_rocks and test_look_table; validate_items 0 errors, warnings 407 equal to dev. Not yet played. The stain, the Bog iron ore lump and the iron rocks are not yet seen on screen (picture checks skipped while Dave was away).

Dave, 19 Nov 2026: "yes bring in the red dirt stains make sure they are obvious and visible for characters to find." "it should be its own lumpy redbrown rock as Bog Iron ore. then it takes two to smelt into an ingot." "bolders that have iron in them should have red brown lines all over them like the limestone and the copper but it should also have red brown streaks down the sides" (with a reference photo of iron-stained slabs, used for colour only).

**Required outcome:** every bog iron deposit shows a bright rust-orange stain about 5 to 6 m across, with no grass or small plants on it, seen from 50 m (was 30 m), still readable at dusk and in rain; dry, wet (orange water and an oily film) and dug (shovel cuts) looks. Digging one with any shovel gives Bog iron ore (item 1511), a knobbly red-brown lump with its own icon, not Iron ore. Two Bog iron ore smelt to one Iron ingot at the Improved smelter (bellows worked) or the Advanced smelter; rock Iron ore stays one to one. Iron boulders are rust orange with red-brown blotches, thin dark lines all over and rust streaks down the sides. Deposit sizes and amounts per dig are unchanged.

**Acceptance:** walk through a fen or marsh: rust-orange stains stand out from 50 m and grass does not hide them. Dig one: Bog iron ore comes up. Put 4 Bog iron ore and fuel in an Improved smelter and work the bellows: 2 Iron ingots. Find an iron boulder near hills: it is clearly rust-coloured with lines and streaks.

Not done: a stain under deeper standing water may be hidden by the water surface. The stain glows faintly at night. An odd Bog iron ore left in a smelter waits without a message. Frame cost not measured.

Assumed on Dave's behalf (provisional): BI-2, Bog iron ore still makes steel at the Advanced smelter, two Bog iron ore and the carbon to one Steel ingot (the coordinator confirmed it for him while he was away).

## 70. Autoload: a container loads an item from the ground, once or every 10 minutes

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's request, 19 Nov 2026 (thread "Add autoload for carts and containers"). PR #1329, merged to dev at 5dca8ca1 (head ee19903a) after independent review (PASS; earlier rounds made a vehicle's payload worked out once per press, left fish traps out, refused unknown items and fixed the list's pick). Lane B (David4) on the exact head: 430 of 430 selected tests passed (421 fast, 9 timing), 0 script errors, test_autoload among them; warnings 407 equal to dev; join smoke clean. Not yet played. The Autoload list, the Every 10 min box and a barrel holding water refusing goods are not yet seen on screen.

Dave, 19 Nov 2026: "it would be cool if we had an autoload button on carts and wagons or barrels and such where you could push the button and it could show you everything on the ground around you within say 30 meters in a list where you could choose an item and it would just pick up as much of it as it can until it fills the capacity or the weight limit onto the card or into the barrel." "this could work on crates and boxes too." "maybe just have autoload with a check box beside it to make it continuously autoload every 10 minutes or something"

**Required outcome:** the container window of a chest, crate, barrel, shelf, rack, bin, Handcart, Small log sled or Small wagon has an Autoload button and an Every 10 min box. Autoload lists what lies on the ground within 30 m of the container that it takes, with the total and the nearest distance. A pick loads as much as fits, nearest piles first, part of a big pile when only part fits: slots for storage (no weight limit), the payload for the vehicles. Ticked, it loads that item again every 10 minutes, kept after a restart; unticked it stops. Fires, kilns, smelters, stations, platters, fish traps and remains have no Autoload. Design: docs/design/AUTOLOAD.md.

**Acceptance:** drop a pile of stone 10 to 20 m from a Small wagon, open the wagon and press Autoload: the stone is listed with its count; pick it and the wagon fills to its payload, the rest stays on the ground. Tick Every 10 min on a chest, pick clay, drop more clay nearby: within 10 minutes it is in the chest. A barrel holding water loads nothing.

Not done: what Autoload gathers does not count toward goals. Once one pile does not fit, farther piles are not tried in that press. Frame cost not measured.

Assumed on Dave's behalf (provisional, docs/design/AUTOLOAD.md): AL-1 the 30 m is measured from the container; AL-2 one item per standing autoload, a one-off load of another item ends it; AL-3 instant; AL-4 anyone who may open the container may use it, and the standing autoload also picks up other players' drops in range; AL-5 no goal credit.

## 71. Goblin camp: the Ragtooth goblins trade at a cave mouth by a river

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's request, 19 Nov 2026 (thread "Build a goblin trading camp"). PR #1325, merged to dev at 8a4084e4 (head c8bc4e08) after independent review (PASS; earlier rounds put the test spear on the hotbar, brought the trader's keep inside the 3 m talk reach, made melee pick the nearer of goblin and animal, kept one refusal message, and kept zero new warnings). Lane B (David4) on the exact head: 245 of 245 selected tests passed (241 fast, 4 timing), 0 script errors, test_goblin_camp among them; warnings 407 equal to dev; join smoke clean. Not yet played. The camp, the goblins, their backing off and hiding, and Skritch's shop are not yet seen on screen.

Dave, 19 Nov 2026: "we also already have goblins in our game so we should build them a goblin camp somewhere near the river or in a cave. I want the goblins to be apprehensive but willing to communicate and trade/buy and sell. in the future the game will have various goblin tribes/camps etc that are friendly, not friendly, indifferent etc." "the goblin camp could be a cave somewhere near a river."

**Required outcome:** at the mouth of spring cave 3,4#8013, about 2.8 km east of Edda and Hob's camp with its river 50 m west, the Ragtooth goblins keep a camp fire. Three goblins (Skritch the trader, Rukz the lookout, Snag at the fire) are drawn with the wild goblin model and names. They keep a distance by your standing with the tribe (6/4/3/2 m; the trader 2.5/2/1.5/1.2 m), back off if you come closer, watch you within 20 m, and keep 4 m further while you run or carry a weapon on the hotbar within 10 m, when the trader will not talk or trade. Skritch talks and trades in coins in Hob's shop window. A completed deal earns 1 standing a game day, shared by the whole tribe. Striking a goblin hurts nobody: the tribe refuses that character for 3 game days and hides in the mouth while they are within 25 m. The fire cannot be used and nothing can be built within 8 m of it. Design: docs/design/GOBLIN_CAMP.md; tribes and attitudes in data/creatures/goblin_tribes.json.

**Acceptance:** walk to the cave mouth 2.8 km east of Edda and Hob: a fire and three named goblins stand on the bench east of the mouth. Walk at Skritch: he backs away and holds about 2.5 m off; press E to talk and open his shop, buy and sell. Hold a spear on the hotbar: he refuses to talk. Strike a goblin: they go into the mouth, come back when you leave, and refuse you for 3 game days. Try to put a building piece by the fire: refused.

Changed since by entry 80 (camp life): a weapon in hand, not on the hotbar, counts; anger lasts 1 game day and costs 3 standing; the goblins come out about 30 s after the attacker leaves (GOBLIN-4 and GOBLIN-7 replaced by GOBLIN-13 and GOBLIN-12).

Not done: no voice clips; torches are not refused in trade; nothing checks that no tree or rock stands on a goblin's spot; the other attitudes are data rows no tribe uses yet. Pipes can be laid through a camp's 8 m keep (Edda's too, not a regression; on the list for Dave).

Assumed on Dave's behalf (provisional, docs/design/GOBLIN_CAMP.md): GOBLIN-1 the cave 2.8 km east; GOBLIN-2 three goblins, Ragtooth and Skritch names; GOBLIN-3 the keep distances; GOBLIN-4 any weapon on the hotbar counts; GOBLIN-5 coins in Hob's window, stock and purse 120; GOBLIN-6 Skritch's speech; GOBLIN-7 unkillable, 3 game days of anger; GOBLIN-8 +1 standing a game day.

## 72. Boulders stage 1: 0.5 kg stones, cone piles, drops behind the miner, dug-under boulders settle

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's request, 19 Nov 2026 (thread "Plan boulders and rocky terrain"; his words below as relayed in that thread). PR #1322, merged to dev at f0526b6b (head 6b03ed99) after independent review (PASS; earlier rounds stopped piles only at what stands in their height range, freed the drop spots, put a stopped pile beside the building, gave the rock pile back its 90 stones, took ore by weight, and found the pile and its blockers through the sync grid instead of every record). Lane A (Dave's PC) on the exact head: 309 of 309 selected tests passed (302 fast, 5 timing plus lanes and selftest), 0 script errors, test_server_items and test_pile_cost among them; warnings 407 equal to dev. pile_cost on Dave's PC: 0.643 ms a stone onto a 20,000-stone pile among 6,001 records, 11.87 ms a mesh rebuild of a 20,000-stone cone. Not yet played. The cone pile look is not yet seen on screen.

Dave, 19 Nov 2026: "boulders to be just like normal rocks. they are large and they can be broken down with tools all though they would take a long time because they are huge. I would like the material gains and the actual sizes scaled linear." "its ok if a person has filled their back pack and cant carry anymore to deposit the gained resources on the ground behind them. just drop it right behind them and let them pile up." "realistically when you just drop rocks or items in a pile they eventually make a cone shape. there shouldnt be a limit to the pile size" "if it hits a building or solid object it has to stop ... roads shouldnt effect them at all." "lets make stones 0.5kg ... with about 30% loss of material." "I don't want that video game thing where a bold just gets broken in 5 minutes because its a video game." 20 Nov 2026: "campfire 16 stones."

**Required outcome:** a stone weighs 0.5 kg and a boulder gives its weight in stones less 30% (a rock 1 m in radius, 2 m across, gives about 12,960 stones and takes about 3.6 hours with a stone pick); blow rates are unchanged. Bulk stone costs are doubled so builds keep their weight; small tools keep their counts; the Stone stack is 40. A full pack is never refused: what does not fit lands 1 m behind the miner in one pile, ore and flint beside it. A stone pile is one solid cone at 35 degrees with no count limit; a drop at its foot joins it; it never grows into a building, boulder or fire (then a new pile starts beside it), and trees, bushes, roads, paths and plots are ignored; a pile on a floor or under a roof stays one pile. An ore piece takes its own weight out of the rock, so the grade is the share of the rock's weight that comes out as ore. A boulder dug under comes down into the hole. Older saves keep a half-mined rock half mined. Design: /mnt/project-files/boulders/PLAN.md (stage 1).

**Acceptance:** mine a boulder with a full pack: the stones pile up behind you as one cone that grows as you work; walk round the rock and keep mining: the same pile grows. Mine next to a hut: the pile stops at the wall and a second pile starts beside it. Dig under a boulder: it settles into the hole. Unpile a rock pile: 90 stones. The campfire kit takes 6 sticks and 16 stones (Dave 20 Nov; PR #1339, merged as 5ad5098e); its value went from 8 to 9 so the economy guard passes (provisional).

Not done: rocky ground (stage 3) waits for a density test on Dave's PC; the cone look is unchecked; a new pile is not checked against buildings when it is created, only when it grows; per kg, stone demand at a trader recovers half as fast as before (counted per piece).

Assumed on Dave's behalf (provisional, /mnt/project-files/boulders/PLAN.md): RK-2 3 m common, 5 m rare boulders; RK-3 bulk stone costs double, stack 40; PL-1 a pile stopped by a building starts beside it; ORE-1 ore by weight.

## 73. Cave dens: bears, wolves and foxes live in caves

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's request, 19 Nov 2026 (thread "Plan caves and abandoned mines"). PR #1320, merged to dev at 5873c8e5 (head 0b22542d) after independent review (PASS; earlier rounds checked the den mouth against the species' own ground, made a bear ranging out still hold its den, kept the claim distance in data and noted goblins next to bear caves). Lane A (Dave's PC) on the exact head: 437 of 437 selected tests passed (426 fast, 9 timing, 2 slow including test_worldgen and test_bake_from_record), 0 script errors, test_cave_animal_dens and test_cave_dressing among them; warnings equal to dev. Not yet played. The den signs and an animal at its cave are not yet seen on screen.

Dave, 19 Nov 2026: "we need to start adding stuff into the world for players to discover like natural caves or abandoned mines that already have bracing." "more than likely natural caves will become dens for animals or creatures."

**Required outcome:** most inland caves with passages that hold no goblins are an animal's den, by the cave's size: a large cave or lava tube a bear's, a medium one a wolf pack's, a small one a fox's. A few metres in from the mouth, off the stream, lie droppings (and old bones at a bear or wolf den); a trampled bed of leaves, grass and fur lies at the den spot deeper in. A bear or fox appears at an empty den's mouth near a player, never with a player beside it and only on ground it lives on; a wolf pack whose range holds a wolf cave keeps its den there. The goblin camp cave (3,4#8013) holds no animal. Design: docs/design/CAVE_DENS_AND_MINES.md (stage 1).

**Acceptance:** walk into a spring cave with a side branch that has no goblins: droppings near the mouth and a bed deeper in (about 7 caves in 10 hold a den; try another if one has none). At a large cave, a bear appears at the mouth when you come within about 250 m (not closer than 60 m) and goes back to it. The goblin camp cave has no den signs.

Not done: the animal can appear at its cave mouth with a player as close as 60 m (watch for pop-in at a mouth in view). Dry caves stay off, so dens are only in the spring caves and lava tubes that exist.

Assumed on Dave's behalf (provisional, docs/design/CAVE_DENS_AND_MINES.md): CD-1 bears, wolves and foxes; CD-2 dry natural caves stay off; CD-3 70 % of such caves hold a den, the animal by cave size; CD-4 the goblin camp cave kept free.

## 74. Abandoned mines: braced adits, drifts and stopes driven to real ore

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's request, 19 Nov 2026 (thread "Plan caves and abandoned mines"). PR #1337, merged to dev at 9a17710b (head 87e1bc4a) after independent review (PASS; earlier rounds read halo ore bodies right, kept drifts and stopes 2 m under the hill, cleared the open cut of flora, kept spoil outside the mouth, dropped the legacy stone pickaxe and any bronze tool, kept goblin camps clear, checked the adit's far end, and rebuilt the starter ground for the new terrain version). Lane B (David4) on the exact head: 437 of 437 selected tests passed (428 fast, 9 timing) plus slow test_worldgen and test_bake_from_record, 0 script errors, test_mine_sites, test_cave_dressing and test_starter_cache_stamp among them; warnings 407 equal to dev; join smoke clean. Not yet played. The mines, their timbers, props, spoil heaps and leftovers are not yet seen on screen.

Dave, 19 Nov 2026: "we need to start adding stuff into the world for players to discover like natural caves or abandoned mines that already have bracing. we should research how they build mines in the medieval times just for the direction, slopes and depths and sizes."

**Required outcome:** each tile tries for 2 to 4 abandoned mines, driven into a hillside toward a copper, tin or iron ore body that is really there; a tile with no such ore under a fitting hillside gets fewer or none. On the start tile the nearest one is as close to the spawn as the ore allows, outside the 400 m kept clear (Dave's "about 1 km" is not forced). A mine is an adit 1.8 m wide and 2.4 m tall rising 1 in 100 inward from a 6 to 20 m open cut. Timber sets (two posts, a cap and boards) stand every 2.7 m from the mouth inward for 6, 10 or 15 m by the mine's size, so on gentle ground they stand in the open cut and the roofed tunnel beyond is bare rock. At the ore, drifts run along the body as far as the hill stays thick enough (a mine may have none), and stopes (rooms 2.4 to 3.8 m tall) open off the drifts or the adit's end where the rock allows (a mine may have none); a stope 3.6 m or taller has two props. A large mine can have an air shaft, fallen in under a hollow on the hill. A spoil heap of stones and boulders lies downhill of the mouth. A worn copper pickaxe (three quarters used), maybe a bucket, rope or burnt-out lantern, lie in the last stope, or at the adit's far end when no stope was cut; pieces of the body's ore lie in each stope. All are taken like any item. Timbers are looks only (cannot be taken down). No goblin or animal dens are in mines, and goblin camps are kept 150 m from a mine's mouth. Design: docs/design/CAVE_DENS_AND_MINES.md (stage 2); research in the Library, caves-mines/PLAN.md.

**Acceptance:** find a spoil heap on a hillside and the mouth above it: a trench into the hill closing into a tunnel you can walk up, slightly uphill, with timber sets from the mouth in. Walk in: rooms (stopes) off the drifts or the adit's end (some mines have none), propped when 3.6 m or taller (about 1 in 3), with ore pieces; the copper pickaxe lies in the last room cut, which is not always the farthest in, or at the adit's far end in a mine without a room; it can be picked up. The timbers do not block you and cannot be taken. A new world and the existing one both show the mines (ground you have dug stays dug).

Not done: a mine is carved into ground that may already be built on: only the start area (400 m) is kept clear. Past the open cut a mine is at least 2 m under the surface, but the open cut (a trench up to 20 m long) and a large mine's shaft hollow reach the surface, so a build there could end up over a trench, a hollow or a narrow tunnel; unlikely, but not checked. A long adit is not checked against a cave's inner passages. How many mines and stopes real tiles get is not yet counted; frame cost at tile load not measured. Timbers have no collision.

Assumed on Dave's behalf (provisional, docs/design/CAVE_DENS_AND_MINES.md): CD-5 2 to 4 mines per tile, one about 1 km from the spawn (not forced: the nearest the ore allows); CD-6 the old timbers are looks only; CD-7 bell pits wait for the iron work. The leftover pick is copper only (no bronze), so a mine never hands out a tier not yet smelted (thread's choice).

## 75. Bandit camps: the camp itself (part 2 of 5)

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Part 2 implemented - part 3 in entry 77, part 5 in entry 79.** Dave's request and plan approval, 19 Nov 2026 (docs/design/BANDIT_CAMPS.md; part 1 is entry 64). Part 2 is PR #1327, merged to dev at cd854010 (head 1c02a340) after independent review (3 rounds; the first found a missing reactions row, a slot test, a bandit killed after it moved and a shadowed name, all fixed; final PASS on the exact head). Lane B (David4) on the exact head: 438 of 438 selected tests passed (428 fast, 10 timing), 0 script errors, test_bandit_sites, test_animal_reactions, test_slot_sounds and test_animal_spawn_wiring among them; warnings 407 equal to dev; join smoke clean. Protocol 143. Not yet played. The camp, the bandits sitting and lying, and the saddled horses are not yet seen on screen.

Dave, 19 Nov 2026: "it should be an actual camp though. so in a good spot place a campfire maybe a couple of tamed horses with saddles and a tent or two and from 1 to 5 bandits. bandits would have to be an appropriate level/strength for the area so if they were close to where ever we decide the starter town eventually is they would mostly be level 1 with maybe 1 guy at level 2."

**Required outcome:** an awake site (entry 64) has a real camp on the ground: a lit campfire nobody can use, one Lean-to for 1 or 2 bandits or two for more (a Lean-to for now, no Tent: Dave, 19 Nov 2026, "I agree with all 5 bandit ideas", entry 64), and two saddled horses tethered behind the fire. While a player is within 200 m its 1 to 5 bandits are there, their number and levels fixed by the seed by distance from the starter town (near the town 1 or 2 at level 1, about a quarter of camps with one at level 2; further out more and stronger). They sit round the fire, lie down at night, and one stands lookout; hit, they fight back (harmless, like all attacks for now); badly hurt, a bandit runs. A killed bandit is gone from its camp for good and drops its weapon and clothes; a killed camp horse is gone too. No camp within 1.5 km of a goblin tribe camp or 150 m of a cave, den or mine mouth; pacing one road boundary counts once.

**Acceptance:** walk or pull a loaded cart along a surveyed road far from town until a camp wakes (entry 64), then go near it: a fire, Lean-to(s) open to it, two horses with saddles, bandits round the fire in hide clothes (lying at night, one standing). The fire cannot be fed or taken; the Lean-tos cannot be taken down. Strike one: it fights back; strike it hard: it runs. Kill one: a club (or spear or sword further out) and its clothes drop; leave and come back: it is still gone. None near the goblin camp, a cave or a mine mouth.

Not done (parts 3 to 5; part 3, the warnings, is entry 77): no toll, robbery, bounty, claiming the horses, dissolving or dormancy; the horses cannot be ridden or led away; no stash chest; bandits have no footstep sounds; bandits hold no weapon and wear one outfit (hood included) at every level, so the look does not match what a low-level bandit drops; a camp is made again only when none of its members is in the world, so one bandit that wandered off alone comes back with the others; an empty camp stays awake (dissolving is a later part). Client load of up to 5 ragdoll bandits per camp not measured.

Assumed on Dave's behalf (provisional, docs/design/BANDIT_CAMPS.md): BANDIT-8 to BANDIT-16: bands by distance from the town (under 3 km 1-2 at level 1, a quarter with one at level 2; 3-5 km 2-3 at levels 1-3; 5-8 km 2-4 at 3-6; beyond 3-5 at 5-10); Lean-tos 5 m from the fire; two horses 9 m behind; bandits appear within 200 m; gear by level (club and hide clothes, then bronze spear and hood, then iron sword and fur cloak); a bandit runs under 30% health, up to 40 m; health 40 scaled by level; 1.5 km from goblin camps; 150 m from cave, den and mine mouths.

## 76. Tunnels under the island hit sea water

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's report, 20 Nov 2026 (thread "Remove water under the island"). PR #1346, merged to dev at 57adfeea (head 4083a437) after independent review (2 rounds; the first found that a cave pool below sea level showed a dry view while the player swam, fixed; final PASS on the exact head). Lane A (Dave's PC) on the exact head: 152 of 152 selected tests passed (149 fast, 3 timing), 0 script errors, test_fog_ground among them; warnings 381 equal to dev, zero new; look names clean; no shader errors in any log. Client only: no protocol, terrain version, world or save change. Not yet played. The sea surface no longer drawn under the island is not yet seen on screen.

Dave, 20 Nov 2026: "I was digging a tunnel and at one point I got so deep I hit water and that is going to be problematic. I image that at the ocean but not under the island. is there away to remove the water under an island?"

**Required outcome:** below sea level is sea only where the generated ground round the point is sea bed (the lowest baked ground within 64 m is at or under 0.5 m). Under the island a tunnel dug below sea level is dry: no underwater view, no swimming, no sea surface drawn across it, no sea-water prompt, ordinary footsteps and no swim sounds. Lakes, rivers and spring cave pools stay water wherever they are, and the open sea, beaches and the sea's edge work as before. Digging never makes a sea. The server already read the generated ground for breath, so the two sides now agree.

**Acceptance:** dig a tunnel down from inland ground until it is well below sea level: the view stays clear, you walk with normal footsteps, no oxygen symbol, and no sheet of sea across the tunnel where it passes sea level. Swim in the sea and walk a beach: as before. Dive in a spring cave pool: under water as before.

Not done: within about 64 m of the shore a tunnel below sea level still counts as sea (the old rule), and an inlet narrower than about 32 m far from other sea could read as land. There is no real flooding: a tunnel dug out to the sea under the waterline does not fill. Near sea level the client now asks for the coarse ground window even when no fog is drawn (one ask per 1 km moved); server load not measured.

## 77. Bandit camps: the warnings before a camp (part 3 of 5)

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Part 3 implemented - part 5 in entry 79.** Dave's plan approval, 19 Nov 2026 (docs/design/BANDIT_CAMPS.md stage 3; part 1 is entry 64, part 2 entry 75). Part 3 is PR #1344, merged to dev at 83209648 (head 7c28af8d) after independent review (4 rounds; the first found the boot prints were never sent to a player on the road, a killed lookout replaced at once and the camp's people round the cold pit; the second a tile read before its load check and a test that read stale spots; the fourth checked a rename; final PASS on the exact head). Lane B (David4): the first run on 9b4bbe59 passed every test but showed 2 new warnings (a local named like the built-in print), fixed; on the exact head 438 of 438 selected tests passed (428 fast, 10 timing), 0 script errors, test_bandit_sites among them; warnings 381 equal to dev; look names clean; join smoke on protocol 144 clean. Not yet played. The pit, the boot prints and the lookout are not yet seen on screen.

Dave, 19 Nov 2026: "I agree with all 5 bandit ideas" (the plan's warning stages among them, entry 64).

**Required outcome:** a site that wakes (entry 64) does not show its camp at once. First come signs: a cold fire pit at the site (nobody can use it) and boot prints, pairs 0.8 m apart for 25 m, leading off the nearest road toward it. After 2 game days, if the road is still busy, one bandit stands lookout 60 m off the road on the line to the camp, facing the road; when a player comes within 40 m he walks back to the camp, so following him finds it; a killed lookout is not replaced. After 2 more game days the camp (entry 75) is laid over the pit. If at either step the road has fewer than half the trip points that woke the site (15), the pit, the prints and the lookout go and the site sleeps again; it can wake later like any site. A site woken before this change is already a camp. Nothing here hurts or robs anyone.

**Acceptance:** wake a site (entry 64), then walk the road near it: dark boot prints lead off the road into the land, and inspecting them says "Boot prints"; follow them toward the site and find a cold fire pit that cannot be fed or taken. Two game days later with the road still used: a bandit stands off the road watching it; walk up to him and he walks away to the pit. Two more game days: the camp stands where the pit was. On a site whose road you stop using before then, the prints and the pit are gone.

Not done (parts 4 and 5): no toll, robbery, bounty, claiming the horses, dissolving or dormancy. The Tracking skill does not read the prints; rain, snow and night do not change them. A site whose road was taken up shows the pit with no prints. The lookout goes back only once and stays by the pit; he is there only while a player is within 200 m of the camp or his post. The client's placement ghost still turns red right by the prints, though the server allows the placement. A pot can still be hung on the cold pit, as on Edda and Hob's fire.

Assumed on Dave's behalf (provisional, docs/design/BANDIT_CAMPS.md): BANDIT-17 to BANDIT-20: signs are a cold pit and up to 32 prints (pairs 0.8 m apart for 25 m off the road); each stage lasts 2 game days; the lookout stands 60 m off the road and walks back when a player is within 40 m; a site sleeps again below half the wake points before the camp. Also accepted provisionally by the coordinator: the prints hang on their own mark at the road (a world row reaches a player only within 100 m and a site stands 100 to 300 m off the road), and a killed lookout is not replaced before the camp.

## 78. "Press E to drink" on a hillside far from the water (parts 1 and 2 of 2)

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's report, 19 Nov 2026 (thread "Fix drink prompt far from water"). Part 1 is PR #1348, merged to dev at 83bd2145 (head 63106f85) after independent review (2 rounds; the first found the client read rain from its own sky while the server reads one weather over the starter row, fixed; final PASS on the exact head). Lane A (Dave's PC) on the exact head: 214 of 214 selected tests passed (210 fast, 4 timing), 0 script errors, test_drinking_water among them; warnings 381, zero new. Client only: no protocol, item or save change. Not yet played. Dave, 20 Nov 2026, asked which prompt he saw and whether he held a water container: "I think it said Brook and no I was not holding a container". So his case is most likely the dry stream bed that part 1 fixes, with part 2 as the backstop. Part 2 is PR #1351, merged to dev at ba397142 (head 50878293) after independent review (a pre-PR round found the Spring prompt lacked the drop and asked for brook-bed and sea tests, fixed; final PASS on the exact head). Lane A on the exact head: 214 of 214 selected tests passed (210 fast, 4 timing), 0 script errors, test_drinking_water among them; warnings 381, zero new. Server and client, no protocol, item or save change. Not yet played.

Dave, 19 Nov 2026: "I can see the river below and Im on the hillside maybe 100 meters away and about 10 meters above the water but when I look at the ground sometimes it says press e to drink." And: "I have also noticed our action range seems pretty long so that might be us looking right through the terrain then seeing the water below."

**What was found:** three things offer E to drink, and none follows the look ray, so none sees water far away; they show "when looking at the ground" only because anything aimed at (a tree, an item) takes the prompt first. Water at the feet or up to 2 m ahead needs real water standing there, so it cannot fire 100 m from the river. A drink from a water container in hand shows the plain "Press E to drink" anywhere. The record's stream beds ("Brook — Press E to drink") showed on every channel cell within about 3 to 8 m, dry gullies included, where pressing E then said "The bed is dry"; hillsides above a river are crossed by such gullies. Looking through the terrain cannot cause it: the look ray stops at the first solid thing it hits, and its "Water — Press E to drink" also needs water at the feet. Every "Press E to ..." line shows only while the / inspect key is on. With it on, the crosshair name ("Water", "Rock") reads up to 30 m; picking up and gathering need you within 2 m and aimed within about 25 degrees (E reaches 2.5 m); drinking reads 3 m round the feet.

**Required outcome:** a dry stream bed (an ephemeral gully out of rain, an intermittent brook in a dry summer) shows no drink prompt, since pressing E there gives none; a running one does, as does water you can see. Water counts as within reach for drinking or filling only if its level, a brook's bed or a spring head is no more than 2.5 m below your feet: the server refuses beyond that and the prompt does not show (part 2). Ordinary and steep banks up to about 2.4 m above the water, and sloping rivers, still drink.

**Acceptance:** with the / inspect key on and nothing in hand, walk across a hillside above a river, away from visible water, springs and running brooks: dry gullies show no drink prompt. Stand by a river or pond: the prompt shows and E drinks, as before. Stand on a bank or cliff 3 m or more above a river with the water within a few metres: no prompt, and E gives no drink. With a whetstone and no filled water container in the pack, sharpening needs water within the same 2.5 m.

Not done: a ground spring whose flow fails in a dry summer still shows "Spring — Press E to drink" there (the server answers "The bed is dry"; the client is not sent the spring's dry flow). In the hours after rain an intermittent or ephemeral bed still drinks on E without showing the prompt (the client does not know when it last rained), and so does an intermittent brook that keeps its baseflow in a dry summer (the client is sent only the regime). A running brook too narrow to draw is a drink with no water shown. Water far above the head (a brook over a cave) still counts. Placed piers or bridges more than 2.5 m above the water cannot fill. The sideways reach (3 m round the feet on 8 m samples) is unchanged.

Assumed on Dave's behalf (provisional): DRINK-1 water no more than 2.5 m below the feet for drinking, filling and the whetstone's water (`DrinkRules.REACH_DROP_M`; the coordinator's ruling, 20 Nov 2026; docs/design/drinking_water_design.md).

## 79. Bandit camps: clearing a camp (part 5 of 5)

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Part 5 implemented - part 5b in entry 81, parts 4a and 4b (switched off) in entries 82 and 83; fixed in dev.** Dave's plan approval and additions, 19 Nov 2026 (docs/design/BANDIT_CAMPS.md stage 5; part 1 is entry 64, part 2 entry 75, part 3 entry 77). Built before part 4 because it takes nothing from a player (the coordinator, 20 Nov 2026, provisional on Dave's behalf). Part 5 is PR #1355, merged to dev at f9eaa692 (head 2e7672cf) after independent review (2 rounds; the first found a bandit made again after a despawn could drop a second weapon, a notice sent to a player who had left, a missing test of the hook order and dormant sites never pruned, all fixed; final PASS on the exact head). Lane A (Dave's PC) on the exact head: import 0 errors; 212 of 212 selected tests passed (208 fast, 4 timing), 0 script errors, test_bandit_sites among them; warnings 381 equal to dev, zero new. No protocol, item or save-format change beyond the camp's saved rows. Not yet played. Giving up, tying, leading and the bounty are not yet seen on screen.

Dave, 19 Nov 2026: "once all the badits are apprehended or killed ... in a couple days the camp just dissolves back into the ground. once a camp is used it will become dormant".

**Required outcome:** a camp bandit hit below 15% of his health gives up: he sits, throws down his weapon and no longer fights or runs; he can still be killed (then only his clothes drop). A strike at him with Rope or Twine in hand ties him and uses one. A tied bandit follows the player who tied him about 2 m behind; led more than 30 m ahead, or a game hour after giving up or being tied, he slips free and walks back to camp, still badly hurt. Led within 5 m of Edda (role guard) he is handed over for good and the player gets 10 copper for each of his levels. When the camp's last bandit is killed or handed over the camp is cleared; 2 game days later its fire, Lean-tos and horses go, and the site stays dormant 10 game days however busy the road. A bandit who threw down his weapon is remembered with the camp, so one made again after leaving and returning drops no second weapon.

**Acceptance:** at a camp (entry 75), beat a bandit almost to death: he sits and his weapon drops. Strike him with Rope or Twine in hand: a notice says he is tied and one is used. Walk away: he follows close behind; walk to Edda and stand by her: he is taken and coins are added. Kill or hand over the rest: two game days later the camp is gone, and the road past it wakes no camp there for ten game days.

Not done: the toll and robbery are entries 82 and 83, switched off until Dave turns them on; claiming the horses is entry 81 (a horse nobody claims goes when the camp dissolves). No "Press E" prompt for tying; the surrender pose is the sitting pose and a tied bandit shows no rope. The guard must be placed (Edda out at her camp). No patrols yet: the quiet time is a fixed 10 game days, not "while patrols pass". An escaped bandit's health does not come back.

Assumed on Dave's behalf (provisional, docs/design/BANDIT_CAMPS.md): BANDIT-21 to BANDIT-27: giving up below 15% health; tying with a Rope or Twine strike, one used; following 2 m behind, free past 30 m; escaping after a game hour; bounty from Edda within 5 m, 10 copper a level; dissolving 2 game days after the last bandit; dormant 10 game days. Edda is the only bounty guard for now (the coordinator, 20 Nov 2026).

## 80. Goblin camp life: chores, camp props, spears, guard at a weapon in hand, run and return

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's request, 20 Nov 2026 (thread "Build a goblin trading camp"; the camp itself is entry 71). PR #1354, merged to dev at 95bb7530 (head 254423c3) after independent review (4 rounds; the first found a test that measured motion at the wrong step rate and no PROTOCOL.md row for 146, plus a back-off that could walk a goblin past the player, no watching over a chore, no give-up on a blocked chore walk, unchecked chore points on the ground and a hiss that could repeat; the second a give-up clock that kept running while a player held a goblin up; the fourth checked a rename; all fixed, final PASS on the exact head). Lane B (David4): the first run on a9186f6f passed every test but showed 1 new warning (a repair local named like the new held_number function), fixed; on the exact head 438 of 438 selected tests passed (428 fast, 10 timing) plus slow test_worldgen and test_bake_from_record, 0 script errors, test_goblin_camp among them; warnings 381 equal to dev; look names and items clean; join smoke on protocol 146 clean. Camp cost measured there: 0.089 ms per 10 Hz tick at chores, 0.133 ms with a weapon carrier by the fire (3 goblins, whole NPC tick). Not yet played. The props, spears, chores, guard stance and motion are not yet seen on screen, and the sounds not yet heard.

Dave, 20 Nov 2026: "they should all keep themselves busy in the area around the camp, either gathering firewood and putting in the fire or gathering supplies around the area like plant fiber to make twine or hunting for meat, hide etc. they should have a small chest of some sort, probably a few drying racks or tanning racks, a campfire maybe some wooden benches around the fire. they should carry spears for weapons. If a character approaches them with no weapon in hand they will be aprihensive but approachable. if the player has a weapon they will take up defensive positions with thier spears and make angry sounds. they will run away if the player attacks and it will hurt the players reputation with the Ragtooth Clan. If the player leaves they will eventually come back to their camp." "remember to keep their motions fluid and smooth. Aim for natural."

**Required outcome:** along the ledge east of the cave mouth stand a Crude chest, two Log benches, a Drying rack and a Tanning rack; none can be taken down, used, locked or repaired (it says "That belongs to the Ragtooth camp."); the chest has no store and does not open; the benches can still be sat on (see Not done); nothing can be put down within 2.5 m of any of them. Each goblin holds a Wooden spear in its right hand. Between rests by the fire each goblin works its own round: firewood (walk up the ledge, gather, work at the fire), fibre (gather, take it to the chest), tending the fire and chest (Skritch, who stays near the fire), and hunting (Rukz, through the cave mouth for 2 to 4 minutes, then work at the rack); one hunts at a time. Their moves are eased (speed changes at 1.5 m/s squared, turns at most 160 degrees a second). With nothing dangerous in hand you may walk up and trade as before; they watch you even at a chore. With a weapon in your hand (not just in the pack) within 10 m they back off to their keep distance and square up facing you with the spear forward, and chitter and hiss, and Skritch will not talk ("Put it away."). Strike one: nobody is hurt, the goblins within 25 m run into the cave, you lose 3 standing with the clan (once per anger) and they refuse you for 1 game day; about 30 s after you are more than 30 m away they walk out and go back to work. Design: docs/design/GOBLIN_CAMP.md "Camp life, stage 2". Protocol 146.

**Acceptance:** at the camp, watch for a few minutes: the goblins walk up the ledge, gather, come back to the fire and chest, and one goes into the cave and returns later; nobody slides, lunges or spins. Try to open or use the chest or racks, or take any prop down: refused. Walk up empty-handed: they watch and keep their distance; talk to Skritch and trade. Take a spear in hand within 10 m: they square up facing you, spears forward, with angry calls; put it away and they go back to work. Strike one: the goblins near you run into the cave, the standing drops, they refuse you; walk more than 30 m away and they come back out after about half a minute.

Not done: the chores are show only (nothing gathered, carried, stored or cooked; the fire never runs low; the chest is shut; since entry 86 its stock is told in words). The server trusts the client's word on which item is in hand (it checks only that the pack holds it). The benches can still be sat on by the client like any bench. Spear angle, props on the slope and the guard clips are unchecked on screen. Vrixa and Grikka (goblins PR) join the chores by data when they land.

Assumed on Dave's behalf (provisional, docs/design/GOBLIN_CAMP.md): GOBLIN-9 "friendly but nervous" is the existing wary row; GOBLIN-10 chores are show only (a first cut: Dave described real gathering); GOBLIN-11 the five props from the catalog, none usable; GOBLIN-12 an attack costs 3 standing once per anger and 1 game day of anger (was 3 days); GOBLIN-13 "a weapon in hand" means any item of kind weapon (melee, bows, slings), not tools or torches; GOBLIN-14 a hunt is 2 to 4 real minutes out of sight, one at a time; GOBLIN-15 they come back about 30 s after the attacker leaves.

## 81. Bandit camps: claiming the camp's horses (part 5b)

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Part 5b implemented - parts 4a and 4b (switched off) in entries 82 and 83; fixed in dev.** Dave's addition, 19 Nov 2026 (docs/design/BANDIT_CAMPS.md stage 5b; part 5 is entry 79). Split from part 5 by the coordinator (20 Nov 2026, provisional on Dave's behalf). Part 5b is PR #1357, merged to dev at 560ad2b0 (head 81e9b3d3) after independent review (2 rounds; the first asked that the claim be saved at once, that a horse dying beside the tether never take a tethered horse's place, and that horses not lie down like dogs, all fixed; final PASS on the exact head). Lane A (Dave's PC) on the exact head: import 0 errors; 66 of 66 selected tests passed (65 fast, 1 timing), 0 script errors, test_bandit_sites, test_dog_companion, test_horses, test_items_persistence and test_save_compat among them; warnings 381 equal to dev, zero new. No protocol, item or client change. Not yet played. A claimed horse following its owner is not yet seen on screen.

Dave, 19 Nov 2026: horses are claimed and brought to town (his additions to the bandit camp plan, entry 64).

**Required outcome:** once a camp has no bandit left (killed or handed over, entry 79), a strike at one of its horses with Rope or Twine in hand puts a lead on it and uses one; while any bandit of the camp is left it is an ordinary blow. The horse is then that player's companion: it follows about 4 m behind, needs no feeding, never leaves its owner and never lies down; it goes with them when they leave the game and is made again beside them when they return; the camp dissolving does not take it. Both horses of a camp can be claimed, by one player or two, and stand apart.

**Acceptance:** clear a camp (entry 79), then strike a horse with Rope or Twine in hand: a notice says it is yours and one Rope or Twine is used. Walk off: it follows; walk to town: it comes along. Claim the second: the two stand apart. Leave the game and come back: both are beside you. Two game days later the camp is gone but your horses stay.

Not done: the toll and robbery (entries 82 and 83) are switched off. No riding, saddle shown while following, hitching or stabling; no way to let a claimed horse go. Names come from a short first-try list.

Assumed on Dave's behalf (provisional, docs/design/BANDIT_CAMPS.md): BANDIT-28 claiming with a Rope or Twine strike at a horse of a camp with no bandit left, one used; BANDIT-29 a claimed horse follows 4 m behind, no feeding, never leaves its owner.

## 86. Goblin camp, the light version: the chest and racks fill to a small stock

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's choice, 20 Nov 2026 (thread "Build a goblin trading camp"; the camp is entry 71, camp life entry 80). PR #1369, merged to dev at 0d6415cc (head 00193ed4) after independent review (3 rounds; the first asked for the stock to start filling when the server first runs rather than at the first look, and for wording; the third re-read it after the Vrixa and Grikka merge; final PASS on the exact head). Lane A (Dave's PC, clean clone) on the exact head: 265 of 265 selected tests passed (255 fast, 8 timing, 2 slow), 0 script errors, test_goblin_camp among them; warnings 381, zero new. Camp cost measured there with five goblins (whole NPC tick): 0.181 ms per 10 Hz tick at chores, 0.275 ms with a weapon carrier by the fire; test_npcs 65 NPCs 0.714 ms against 1 ms. No protocol or item change; tribes_state.json gains a stock_from key (same version, old files load). Not yet played.

Dave, 20 Nov 2026: "Build the light version of the goblin camp." (Offered to him as: the goblins keep their chores for show while the camp chest and racks slowly fill to a small capped stock on a timer, with nothing taken from the world.)

**Required outcome:** at the Ragtooth camp the Crude chest holds Firewood and Plant fibre, the Drying rack Raw meat and the Tanning rack Hide, all existing items. Each game day brings 6 Firewood, 4 Plant fibre, 2 Raw meat and 1 Hide, up to 20, 12, 4 and 3, so the camp is full in about 3 to 4 game days; it fills from the server's first run whether or not anyone is near, and a restart keeps it. Nothing is taken from the world and the stock never spoils or burns. Nobody can take it: opening the chest or using a rack is refused, and the refusal says what the piece holds, for example "That belongs to the Ragtooth camp. In it: 20 firewood and 12 plant fibre." An empty piece says "It is empty for now." A bench holds nothing. Design: docs/design/GOBLIN_CAMP.md "Camp stock, the light version".

**Acceptance:** on a fresh server, go to the camp at once and try the chest: it says it is empty or nearly so. A few game days later try the chest, the drying rack and the tanning rack: each says what it holds, up to the caps, and nothing can be taken out.

Not done: the stock is told only in words, nothing is drawn on the racks or by the fire; it cannot be traded for or taken (no theft rule yet); the chores still carry nothing real.

Assumed on Dave's behalf (provisional, docs/design/GOBLIN_CAMP.md): GOBLIN-16 the amounts and caps, filling from the server's first run; GOBLIN-17 nobody can take the stock, no theft rule yet; GOBLIN-18 the stock is shown in words only.

## 88. New goblins Vrixa Thornfang and Grikka Ragtooth at the Ragtooth camp; goblin textures committed

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's request, 20 Nov 2026 (the project thread for the new goblins): "here is our new Goblin" (Vrixa), "for now she will be a named goblin at the Ragtooth camp. they are friendly goblins but nervous.", and "this is Grikka Ragtooth please add her to the game". PR #1345, merged to dev at 92351bf9 (head 55de0b20) after independent review (first round: no code bug, doc fixes; a parse error in tools/creature_check.gd found on Lane A and fixed (entry 85), then a warning scan PASS; final review PASS on 6a2b7197 with doc fixes in 55de0b20, docs re-review PASS). Lane A (Dave's PC), brand new clone: import exit 0 with no missing or uncompressed texture lines, no goblin file changed by the import, all 10 goblin textures VRAM Compressed (.s3tc.ctex); the selector's 277 tests passed (267 fast, 8 timing, slow test_worldgen and test_bake_from_record), 0 script errors; test_npcs 0.725 ms per tick for 65 NPCs; local_check PASS, 381 warnings, zero new. Lane B (David4, Linux), new clone: the same import result, test_goblin_looks and test_goblin_camp PASS, 381 warnings equal to dev, join smoke clean. Not yet played; neither goblin has been seen on screen.

**Texture storage (Dave, project chat 20 Nov 2026: "if I want be performance what would you recommmend", then "yes" to committing the texture pictures):** the extracted goblin textures are committed with their import settings for all four goblins (about 146 MB). Godot 4.7's glTF importer never writes an extracted texture whose .png.import is already there, so committing the settings alone gave no goblin textures on a fresh clone (seen on Lane A); docs/design/CHARACTER_MESHES.md has the details and the steps for a new mesh.

**Required outcome:** Vrixa (her own look, body 2) and Grikka (her own look, body 3) are Ragtooth goblins at the camp, resting on the ledge east of the fire, gathering firewood and fibre like Snag, carrying spears and standing guard at a weapon in hand like the others, with their own short nervous-but-friendly lines that send you to Skritch. Standing earned with the tribe counts with them, and they refuse an attacker like the rest. Wild goblins keep the two old looks (Skritch's and Rukz's). Every goblin's textures are VRAM Compressed with mipmaps on every machine. No new items; no protocol bump (an older client draws them with the two old looks, PROTOCOL.md protocol 45 note).

**Acceptance:** at the Ragtooth camp, five goblins: Vrixa and Grikka look different from Skritch, Rukz and Snag, face the right way, idle, walk, gather (Collect_Object) and crouch on guard (Squat_Stance) smoothly, with their spears in hand. Talk to each: short lines in the camp's voice, then sent to Skritch. Wild goblins at a cave mouth never look like Vrixa or Grikka.

Not done: their spots, lines, voices (no clips rendered yet), clip picks and Grikka being Skritch's kin are PROVISIONAL (GOBLIN-2, GOBLIN-6 in docs/design/GOBLIN_CAMP.md). Whether to clear the glTF double-sided flag on the goblin meshes waits until they are seen on screen. VRAM for the four goblin looks (all textures 4096x4096; about 210 MB with mipmaps if all four are on screen, an estimate from texture sizes) is not measured at the Low tier.

## 89. Starter town on the Site A plain: Edda and Hob's camp, the town and the spawn moved there

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's request, 20 Nov 2026 (project thread "Place the starter town and move the camp"): he set the town centre with the grand-city circle as a guide, then picked the Site A plain on the east side of the starter island, town centre x 58160 z 71360 (decision card, 4:37 AM; research /mnt/project-files/starter-town/SITES.md), and asked to "place Hob and Edda right in the circle center under the nearest tree with a campfire just like they are now. then move character spawn down next to them."

**Required outcome:** Edda and Hob's camp stands under the tree nearest the town centre, laid out as before, and a new character appears beside them.

**As built (PR #1372, reviewed head 0aa77e05, dev 2ad6e58c):** the camp tree is a summer apple 5.3 m from the centre (foot 58157.07, 71364.44; 7.0 m tall). The fire is on its east side, toward the sea, with Hob standing south of it and Edda sitting north, both facing the fire. The town markers (beds, chairs, posts, table, square, shelters) moved with the camp. The spawn is at x 58167.0 z 71364.4, 10 m east of the tree. TERRAIN_VERSION 78: tile 3,4's abandoned mines take the new camp as the start area. The starter ground cache was rebuilt around the new spawn. The camp refusal now reads "build away from their tree". Details: docs/design/NPC_CAMP.md "Moved to the starter town"; CAMP-7 is provisional (the apple is smaller than the oak, so the fire is 2.0 m from the trunk and Hob and Edda about 2.2 m from the fire; unlike the oak, the apple shelters all year).

**Evidence:** independent review PASS on 0aa77e05. Lane B on 0aa77e05: selector 317 fast + 9 timing = 326 PASS / 0 FAIL, slow 2/2, warnings 381 with 0 new, join smoke "spawn (58167.0, 6.74, 71364.4)" with ground ready at +12.8 s.

**Acceptance:** start a new character. You appear on the flat plain a few metres from a burning fire under an apple tree, with Hob and Edda at the fire, the sea to the east and a river nearby. Talk and trade work as before. Nothing can be built within 8 m of the tree, and the tree cannot be felled.

Not yet played. Characters saved before the move keep their saved positions; only new or dead characters come back at the new spawn.

## 90. Body 2: Dave's female player character in the creator, fully adjustable, with a bust slider

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's request, 20 Nov 2026 (project thread for the female character): "add this female character to our character creation choices. import it. it has 96 animations. she should be the female selection now and be fully adjustable.", then "yes we need a bust slider", then for his third file "I tried to fix her. try this one". PR #1380, merged to dev at 9f3cabe3 (head 97b44ecb), after independent review on every head (no findings on 97b44ecb) and green CI.

**Required outcome:** the creator's Body pick offers "Body 2", Dave's female character (Playercharacter_Female_01.glb, his 99-action v2 file: her own 4 clips and Body 1's set retargeted to her rig). She moves with the game's walk, run, crouch, sit, lie and swing animations, and every creator slider that works on Body 1 works on her: height, legs, arms and the other bone lengths, the width and face shapes, skin colour and the new Bust slider. The Bust slider works on both bodies: it does nothing up to the Even frame's -0.6 and is fullest at +1; NPCs have none. Each character keeps its own body; NPCs wear Body 1.

**Evidence:** Lane B (David4) on 97b44ecb: true first import in a fresh clone, exit 0, with no change to any female file; selector 144 fast + 3 timing = 147 PASS / 0 FAIL, 0 script errors; validate_items 0 errors; warnings 381 with 0 new; join smoke clean (STALL 0, WATCHDOG 0); "136 clips for body_2 made in 144 ms". Lane A (Dave's PC) on the earlier 4fdbbee1 (runtime carry-over version, since replaced): 147 of 147. Offline checks on the file: mesh, skin and textures match his first file; retargeted turns within about 5 to 10 degrees of Body 1's clips turned onto her rig; idle toes within 1 cm of Body 1's.

**Acceptance:** make a new character, pick Body 2 and move every slider, Bust included (hair length is drawn on neither body): she changes smoothly and stays standing on the ground. Play her: walk, run, crouch, sit, sleep and swing a tool look natural, with arms at her sides at rest. A saved Body 1 character still looks as before (a saved bust above -0.6 now shows).

Not done: her first-person arms are still Body 1's; the walk and run retimes were measured on Body 1, so her feet may slide a little; the grip and the shoulder log offset were fitted to Body 1; her sleep pose lies about 8 cm lower than Body 1's; her own Walking and Running stand up to 11 cm higher on the toe joints than Body 1's clips; hair length is drawn on neither body; the label "Body 2" (BM-1) is provisional. Not yet played; nothing seen on screen.

## 91. Character creator: the body turns only when dragged, and the view zooms to the part being changed

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's request, 20 Nov 2026 (project thread "Add zoom and drag to character creator"): "I want to be able to zoom in on our character during character creation. when adjusting each part of the body it should just zoom to that part. I dont want the body to spin around like it does either unless I use the mouse to move it. I should me able to click on the image and drag it to turn it. I want it to only turn right to left. do not let it rotate up or down."

**Required outcome:** the creator's body stands still; a click and drag on the picture turns it left or right only; changing a part of the body brings the view in to that part; the player can zoom in on the character.

**As built (PR #1382, reviewed head 7645e481, dev c8294e49):** the auto-spin is deleted. A left drag turns the body about its upright axis only. Clicking or tabbing onto a slider eases the camera to its part (face sliders, Neck and Hair Length: head; Chest, Bust, Shoulders: chest; Belly, Torso, Arms: upper body; Hips, Legs, Hands, Feet: their own). Height, Build and Muscle show the whole body. Opening Head and face or Hair zooms to the head; any other section, or closing them all, shows the whole body. The mouse wheel zooms toward the height under the pointer and back out to the whole body. The camera eases there in about half a second. Part heights come from the drawn bones, so they follow the sliders and work for Body 1 and Body 2. Controls: CONTROLS.md "Character creator".

**Evidence:** independent review PASS WITH NITS on 7645e481. GitHub CI green; merge_check all clear. Lane B on 7645e481: selector 26 fast PASS / 0 FAIL including the new test_creator_preview, warnings 381 with 0 new, 0 script errors. A lane run of test_creator_preview on the merged dev (with Body 2) and a window look on Lane A are follow-ups.

**Acceptance:** open the creator. The body does not turn by itself. Drag on it left and right and it turns; drag up and down and nothing happens. Click the Nose slider: the view glides in to the face. Click Feet: it glides down to the feet. Scroll the wheel to zoom; scroll out or close the sections to see the whole body again. Same with Body 2.

Not yet played.

## 92. New characters loaded looking away from Edda and Hob

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave play test 20 Nov 2026 at the new starter spawn: "these tests keep loading in looking away from edda and hob. what are they looking for". Asked whether a new player should be turned to face the campfire on arrival, he answered "yes please".

**Required outcome:** a new character's first view shows the campfire with Edda and Hob beside it.

**Cause:** the client made the character's body with yaw 0, which looks north, and nothing turned it. Edda and Hob's fire is due west of the spawn, about 8 m away, so they were off to the player's left and out of view.

**As built (PR #1385, reviewed head cde1a9a3, dev 84ffbca4):** the client turns the body toward the camp fire (src/shared/npc_camp.gd face_fire_yaw, within 60 m of the fire) whenever it sets a character down at the starter spawn: on first arrival, after a death that brings the character back to the spawn (cave-in deaths too), and on Admin "Go to spawn". A respawn at a shelter or bed keeps the facing it had. A returning character who resumes where they left off is moved there as before, and now arrives facing west (the bearing from the spawn to the fire) instead of north. Facing is a client-side look only: no protocol, save, TERRAIN_VERSION or starter cache change, and the camp and spawn positions are unchanged.

**Evidence:**
- Independent review PASS on cde1a9a3.
- Lane B on cde1a9a3: selector 238 fast + 4 timing = 242 PASS / 0 FAIL, warnings 381 with 0 new.
- Join smoke: spawn (58167.0, 6.74, 71364.4).
- test_spawn_picker checks that a character at the spawn faces the fire.

**Acceptance:**
- Start a new character: the first view shows the campfire with Hob and Edda beside it.
- Die and come back at the spawn: you face the fire again.
- Esc > Admin > Go to spawn: the same.

Not yet played.

## 93. First start: a clear note that the game is preparing its graphics

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** On a computer with no saved shaders, the first windowed join freezes for about 25 s right after the server's welcome, and Windows may say "Not responding" (Lane A, 20 Nov 2026; also on main be491ba6). Dave, 21 Nov 2026: "thats not a problem. its expected on the first load" and "we should have a message that is clear that tells people that."

**Required outcome:** on a first start the player sees a plain message explaining the pause, on screen during it.

**Cause of the pause (not changed):** Godot builds the world's shaders after the welcome (DIAG-93: with only the shader cache deleted the 25 s freeze came back; with it kept the freeze was gone). An attempt to spread the building over frames (PR #1393) did not shorten it and was closed unmerged.

**22 Nov 2026, renderer:** Windows now uses Vulkan with the d3d12 fallback, and the Windows package bakes its shaders (#1544, dev 8fd7dd8c; coordinator decision under the questions rule). Lane A, six interleaved cold windowed plays on e0c1ef58: longest FREEZE median 7959 ms on Vulkan against 23910 ms on d3d12, ground ready +22.6 s against +48.7 s, running frames the same, picture normal. Not yet played by Dave. The note above still fits the shorter pause.

**As built (PR #1405, reviewed head 6e5bcce5, dev 58d03b3b):** the Joining window shows, in yellow under its steps: "First start on this computer (or after an update): the game is preparing its graphics. Once the server answers, this can take up to about half a minute. The window may stop moving, or Windows may say "Not responding". Please wait: the game is not stuck. Later starts are much quicker." The note shows until a join with the same Godot version, graphics driver, graphics card and game build has reached the ground (user://graphics_prepared.txt), so it returns after an update. While it is up, the window stays until the player has landed, so it is still on screen through the freeze.

**Evidence:**
- Independent review PASS on 6e5bcce5.
- Lane A on 6e5bcce5: selector 29 fast PASS / 0 FAIL, warnings 381, 0 new.
- Lane A cold windowed join: the note was on screen just before the 23.9 s freeze and the same frame was held through it. The window closed after "JOIN: ground ready" (+67 s), and the mark file was written.
- Second join: no note; window closed after 4 s.
- Pictures in the Library: 1405_6e5bcce5_cold_note_before_freeze.png, 1405_6e5bcce5_cold_note_held_after_freeze.png, 1405_6e5bcce5_second_join_no_note.png.

**Known, for later:** during the freeze the held frame still reads "2. Waiting for the server's welcome: 0 s" although the welcome has arrived.

**Acceptance:** on a computer that has never run the game (or after an update), the Joining window shows the yellow note and keeps it up through the pause. The next start shows no note.

Not yet played.

## 94. Hair styles in the character creator: Dave's hair models, one lineup for every body

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's request, 20 Nov 2026 (project thread "hair styles"): "I want to create a male and female character and I want to try hair does. If the hair does work on the male, I want to include them for the female also. everyone is allowed to use any hair style and or facial hair on males or females. we won't label them male and female we will just include them all in the lineup on the hair selection page." After the first in-game pictures he chose to have Short curly's back of the neck tidied before dev.

**Required outcome:** the creator's Hair section offers one lineup (No hair, then every style) with no male or female labels, and any body can wear any style. Adding a style is cheap.

**As built (PR #1389, reviewed head 44d3f5cd, merged to dev at 5e51bb9e):**
- Dave's three Meshy hair models (Crew cut, Short curly, Slicked back) are in assets/character/Hair/. Their textures are reduced from 4K to 2K and VRAM Compressed, with the import settings committed. The meshes are one-sided and Cast Shadow On (docs/design/CHARACTER_MESHES.md).
- tools/hair/prepare_hair.py makes each one from Dave's file:
  - It cuts out the mannequin head Meshy included, by colour, using an alpha-scissor hairline.
  - It fits the hair to Body 1's skull and pushes it clear of every body's head.
  - It fills bald gaps with a dark cap that stays above the hair's lower edge.
  - It ends the hair at an even nape line. Short curly's line is higher across the back.
- tools/hair/body_fit.py gives Body 2 its "hair_fit" row in body_models.gd.
- A new style = run the tool, plus one row in src/client/character/hair_models.gd.
- The style is genome key hair_model. Share codes are version 5 and keep the style. Older codes load with no hair.
- The Hair dice picks from the lineup. The old Hair Length slider is no longer offered.

**Evidence:**
- Independent review PASS WITH NITS on 44d3f5cd.
- Lane B on 44d3f5cd: 71 PASS / 0 FAIL, including the new test_hair_styles. The creator, body generator, character store and chest checks had 0 failures. Warnings stay at 381, and the join smoke was clean.
- Lane A on 44d3f5cd: 24 in-game pictures, each style on both bodies from the front, three-quarter, side and back (/mnt/project-files/hair_44d3f5cd_contact_sheet.png). Fronts and sides fit both bodies.
- Known leftovers:
  - Crew cut sits like a cap band above the ears, because Meshy painted it onto the head.
  - Short curly has a few small dark tabs behind the character's right ear and a faint smooth patch just above its nape edge.
  - Short curly is about 32,000 triangles; its frame cost is not measured.

**Acceptance:** make a new character with Body 1 and one with Body 2, and try each style and No hair. The hair sits on the head from every side, follows the Head slider, and takes the Hair colour. Copy a share code and load it: the style comes back.

Not done: facial hair (no models yet); deleting the old drawn hair styles in body_generator.gd waits until everything is in main (Dave's cut-off line). Not yet played.

## 95. Pumps retired: water moves by gravity and rain

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 20 Nov 2026 (project chat 22:04Z): "In my world we are still medievalish and using buckets in wells and dont have pump technology yet." He chose "Retire all pumps" on a decision card, then at 22:42Z: "the wooden hand pumps should be gone too. I did not approve ever having those. they were an ai accident."

**Required outcome:** no pump can be built or used. Water comes from wells by bucket, from rain and by gravity through pipes. A pump already standing in a saved world is gone, and its owner gets the materials back.

**As built (PR #1388, reviewed head 11d1672e, dev e4c06e2a):**
- The Wooden - Hand pump, Iron - Hand pump and Deep-well pump (items 715, 717, 752; blueprints 129, 130, 147) are retired. Their numbers are kept and never reused, and they are gone from the hammer list.
- A pump standing in a saved world is removed when the world loads. Its whole blueprint cost is left on the ground where it stood; the Wooden hand pump leaves 6 Plank, 20 Nails, 2 Twine and 1 Hide. A pump site that was never finished leaves what had been put into it. Those piles never despawn (PROVISIONAL, PLUMBING_DESIGN PV-11).
- The pump-only code is deleted: the pump rate, the suction height rule, the force pump's lift and the pump prompt. Wells and their windlass are unchanged.
- The Raised cistern is not a pump and stays (entry 97).

**Evidence:**
- Independent review PASS on 11d1672e.
- Lane B on 11d1672e: 294 PASS / 0 FAIL, warnings 381 with 0 new. This includes "a loaded pump is gone, its materials on the ground where it stood (lumber 6, nails 20)" and the save and reload checks: nothing is given twice, and the piles never despawn.
- The first Lane B run on c6d83b96 failed 3 tests on old hammer-list counts and a nails count. All three were fixed before merge.

**Acceptance:**
- Press R with a hammer: no pump is offered.
- Load a world that had a Wooden hand pump: the pump is gone, and its materials lie where it stood.

Not yet played.

## 97. The Raised cistern is a big tank: copper lined, on a wooden frame, fed by rain and gravity

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 20 Nov 2026: "the cistern can be copper lined and the frame can be made of wood and iron nails etc. cisterns are not pumps" (22:06Z), "they are just big tanks" (22:07Z), "yes make the cistern" (22:42Z). Before this the Raised cistern was locked, because only a force pump could fill it.

**Required outcome:** anyone can build a Raised cistern. It is a big tank that fills from rain and from water coming down from higher up, and it feeds pipes below it. Water never climbs into it.

**As built (PR #1391, reviewed head 49798654, dev 7ee7ebe7):**
- It is unlocked in the hammer list. It costs 16 Plank, 20 Hardwood board, 6 Copper ingot and 40 Nails, and needs a Bronze chisel like the Barrel (PROVISIONAL, PLUMBING_DESIGN PV-12).
- It holds 2,000 L. Its open top is 3 m up and catches rain (12.8 L a real minute at full rain), plus any pipe end or spout over it.
- Pipes join at its foot. A pipe from there runs as if the water stood 2.5 m over the foot. Linked to barrels, it shares water by water level, so a lower barrel fills first.
- New look: a timber frame with a plank tank on top, iron banded and copper lined, a copper downpipe and a painted icon. It is 288 triangles, under the 300 cap.
- The riser rule that only served the force pump is deleted. The stone Cistern is unchanged.

**Evidence:**
- Independent review PASS WITH NITS on 49798654.
- Lane B on 49798654: 314 PASS / 0 FAIL, warnings 381 with 0 new, validate_items 0 errors. This includes "a spout 3.5 m up fills the raised cistern", "a spout 2.0 m up cannot fill the raised cistern", "its water runs down and fills the barrel first" and "a raised cistern drives a level log pipe at its full 60 L/min".
- The first Lane B run on d4512c9b failed on the look's triangle count and two over-long descriptions. Both were fixed before merge.
- Lane A pictures on 49798654 show the tank on its wooden stand. From the ground it reads more as a wooden crate, because the copper lining is inside. A clearer picture can be taken on dev with the rig fix.

**Acceptance:** build a Raised cistern on a slope below a rain barrel or another water source. Lay a copper pipe from higher up to end over its top: it fills. Lay a pipe from its foot to a lower barrel or tap: water comes out. Leave it out in rain: it fills slowly.

Not checked on screen: setting it down near a free pipe end may pull it onto the pipe, as a barrel does. Not yet played.

## 98. Raised cistern corrections: a brace on every face, 700 L (barrel 60 L), copper lining, and its code name is raised_cistern

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 21 Nov 2026:
- 00:44Z: "the raised cistern is clearly made from wood but its labeled stone raised cistern"
- 00:45Z: "it has a brace on both sides but it needs a brace front and back and preferably they are opposite on another. the braces on the side should have one switched the other way as well."
- 00:47Z: "a barrel should hold around 60Liters of water and the raised cistern should hold around 700L."
- 00:49Z: "I want the code to have to correct name also. no half assing it. correct the code name"

**Required outcome:** one diagonal brace on each of the four faces, with opposite faces slanting opposite ways. A barrel holds about 60 L and the Raised cistern about 700 L. The internal name says what it is, with nothing left calling it stone.

**As built:**
- PR #1396 (head d0c4cb2b, dev 8fab3cfd):
  - A brace on the front, back and both sides, with opposite faces slanting opposite ways. A deck on the posts replaces the top rails. 264 triangles.
  - A Wooden barrel holds 60 L (was 200 L). The Raised cistern holds 700 L (was 2,000 L; full line 0.85 m deep). The stone Cistern is unchanged at 2,000 L.
  - A saved tank holding more than its new size loads full.
- PR #1397 (head 26b6651f, dev 94c7e028):
  - The internal id is now `raised_cistern`, kit `raised_cistern_kit` (was `stone_raised_cistern` / `stone_raised_cistern_kit`). This covers data, look, icon, tests, tools and goal docs. Item numbers 755/756, state 187 and blueprint 149 are unchanged.
  - A placed cistern in an old save loads under the new name through `legacy_kinds`, kept for good. Kits in packs and chests, and learned blueprints, are saved by number and need nothing.
  - The copper lining now runs up the inside walls to the full line at 2.9 m, and the water is drawn full. Same triangle count. Icon repainted.
- Entry 97's 2,000 L and 288 triangles are superseded by this entry.

**Evidence:**
- Independent review: PASS WITH NITS on d0c4cb2b and PASS on 26b6651f.
- Lane B:
  - d0c4cb2b: 309 pass / 0 fail. Includes "a barrel saved with 150 L loads with 60 L, a raised cistern saved with 2,000 L with 700 L".
  - 26b6651f: 319 pass / 0 fail. Includes "a saved stone_raised_cistern loads as the raised_cistern and joins the water network".
  - Warnings 381 on both runs, the same as the baseline.
- Lane A eight views on both heads: each face has one brace, and opposite faces slant opposite ways. On 26b6651f the top view reads copper-lined and full, and the rig tag reads "raised_cistern".

**Acceptance:**
- Walk round a built Raised cistern: each face has one brace, and the back slants the other way from the front.
- Look in from above: copper inside and water.
- Fill a barrel: it stops at 60 L.
- Fill the cistern: it stops at 700 L.

Not yet played.

## 99. Wooden pipe carved at the Wood carving station with a knife, no twine

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 21 Nov 2026 (01:32Z): "I would imagine the wooden pipe should be made at the wood carving station with a knife. and it shouldnt need twine. that doesnt fit." Before this it was made by hand from 1 Log and 1 Twine.

**Required outcome:** the Wooden - Pipe is made at the Wood carving station from a Log, with a knife, and takes no twine.

**As built (PR #1400, head 29bcfd4b, dev ae93aa0c):**
- Recipe 746 takes 1 Log at the Wood carving station and keeps a knife, the same pattern as the quarterstaff and the club. It is still known from the start and takes 30 s (PROVISIONAL, kept from before).
- A laid run's hammer repair share is now 1 Log. Taking a run down still gives back the pipes it took, so runs in old saves are unchanged.
- The encyclopedia line, PLUMBING_DESIGN (PV-1) and DYNASTY_MASTER_ITEMS are updated. The retired elbow and tee keep their old costs.

**Evidence:**
- Independent review PASS on 29bcfd4b.
- Lane A on 29bcfd4b: 288 pass / 0 fail. Warnings 381, the same as the baseline. validate_items 0 errors.
- The run includes "a Wooden - Pipe is carved from a Log at the Carving station, no twine".

**Acceptance:** stand at a Wood carving station with a knife and a Log. The Wooden - Pipe is in its list and makes one pipe from the Log. Away from the station it is listed greyed "at Carving station" and cannot be made.

Not yet played.

## 100. Hair styles: Dave's Medium bob added to the lineup

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 21 Nov 2026: "in the same folder I had the other hair styles there is now a medium hair style you can add and I will be adding more as they finish", and "show me the pictures of the medium hair style on the players when they are ready".

**Required outcome:** the Medium bob appears in the one hair lineup (entry 94) for every body.

**As built (PR #1398, reviewed head f0418a0b, merged to dev at a0ad2c3c):**
- His Hair_Medium_Bob.glb is hair only, with no mannequin head. tools/hair/prepare_hair.py builds it with the new --nape 1.45, because a jaw-length bob ends lower than the short styles.
- The hair is now pushed clear of the neck only, not the tops of the shoulders, and the cap leaves out stretched triangles. The first pictures showed the bob's lower corners flaring into flat dark wings.
- One row in hair_models.gd: "Medium bob".
- test_hair_styles now centres the hair's crown on the fitted skull, not the whole box on the top bone, and its size bounds allow a jaw-length style.

**Evidence:**
- Independent review PASS WITH NITS on every head.
- Lane B on f0418a0b: 70 PASS / 0 FAIL. Warnings stay at 381.
- Lane A pictures on 596b9fce (/mnt/project-files/hair_596b9fce_medium_bob_sheet.png), shown to Dave.
- Known leftovers:
  - two small dark tabs at the lower corners;
  - a dark diamond on the back of the head and a dark leaf on the crown, where holes in Meshy's hair show the cap;
  - a few skin slivers low on the back.

**Acceptance:** pick Medium bob on Body 1 and Body 2. It hangs to the jaw with no wings at the shoulders and follows the hair colour.

Not yet played.

## 101. Hair styles: Dave's Medium shag added to the lineup

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 21 Nov 2026: "new shag hair in folger".

**Required outcome:** the Medium shag appears in the one hair lineup (entry 94) for every body.

**As built (PR #1401, reviewed head 99d43e1a, merged to dev at ea3e8578):**
- His Hair_Medium_Shag_Hair.glb is hair only. It is built with prepare_hair.py --nape 1.45 and has 11,199 triangles.
- One row in hair_models.gd: "Medium shag".
- test_hair_styles cuts the crown band in the hair's own space, so the idle pose's tilt no longer counts the shag's thick back hair. Its depth bound is 28 cm.

**Evidence:**
- Independent review PASS on 99d43e1a.
- Lane B on 99d43e1a: 70 PASS / 0 FAIL. Warnings stay at 381.
- Lane A pictures on da065805 (/mnt/project-files/hair_da065805_medium_shag_sheet.png), shown to Dave: dense, no holes, ending just above the shoulders.
- Known leftovers:
  - a short point flicks out at one lower edge;
  - spiky shards at one side of the face on Body 1;
  - one thin stray strand at a temple;
  - flat glossy shards on the crown.

**Acceptance:** pick Medium shag on Body 1 and Body 2. It sits on the head from every side and follows the hair colour.

Not yet played.

## 102. Raised cistern costs 30 Copper ingot

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 21 Nov 2026 (02:29Z): "the cistern probably needs something like 30 copper ingots." Before this it cost 6 Copper ingot (entry 97).

**Required outcome:** the Raised cistern takes about 30 Copper ingot to build.

**As built (PR #1404, head ee0adc37, dev 38850ea5):**
- Blueprint 149 costs 16 Plank, 20 Hardwood board, 30 Copper ingot and 40 Nails. Only the copper changed.
- Taking it down gives back the full cost, so the refund follows automatically. Any hammer repair is charged as a share of this cost.
- The encyclopedia line, PLUMBING_DESIGN (PV-12), DYNASTY_MASTER_ITEMS and the goals draft are updated. Entry 97's "6 Copper ingot" is superseded.

**Evidence:**
- Independent review PASS on ee0adc37.
- Lane B on ee0adc37: 269 pass / 0 fail, warnings 381 (same as the baseline), validate_items 0 errors.
- The run includes "the Raised cistern is a big tank anyone can build: copper lined with 30 Copper ingot".

**Acceptance:** open the hammer menu. The Raised cistern lists 30 Copper ingot. Build one, then take it down: 30 Copper ingot come back.

Play note: 30 ingots weigh 51 kg, close to the carry limit. Building also takes materials from nearby boxes and the ground. Not yet played.

## 103. Hair styles: Dave's Medium swept back added to the lineup

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 21 Nov 2026: "new medium swept back in hair".

**Required outcome:** the Medium swept back appears in the one hair lineup (entry 94) for every body.

**As built (PR #1406, reviewed head c6c2341e, merged to dev at 9597210c):**
- His Hair_Medium_Swept_Back.glb is hair only. It is built with tools/hair/prepare_hair.py --nape 1.45, the same as the bob and the shag, and has about 16,900 triangles.
- One row in hair_models.gd: "Medium swept back". No share code or save change.

**Evidence:**
- Independent review PASS WITH NITS on c6c2341e. The glb and textures rebuild byte-identical.
- Lane B on c6c2341e: 70 PASS / 0 FAIL. Warnings stay at 381. Join smoke clean.
- Offline preview on Body 1 and Body 2 (/mnt/project-files/hair_swept_back_preview.png), shown to Dave.
- PC pictures wait until his Godot is closed.

**Acceptance:** pick Medium swept back on Body 1 and Body 2. It sits on the head from every side, ends level at the collar and follows the hair colour.

Not yet played.

(Medium curtains was dropped by Dave on 21 Nov, "lets just remove the curtains they are terrible"; it was never built.)

## 104. E acts on what is nearest the reticle

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test, 21 Nov 2026: "Im still having issues where Im looking straight at something I want to pick up and i press e but it puts out the fire or lights the smelter or picks up something else. it should always effect whatever is closest to my reticle first." Then: "that needs fixing right now".

**What was found:** the 1 Nov rule (the thing the cursor is on wins) held only between kinds of thing. The pick-up offered the item nearest the feet, not the one looked at, so a nearer item to the side hid it and a fire or station in view won. The cursor also had to be within the 2 m prompt reach, and items were offered only to 2.5 m while fires and stations reach 3 m.

**Required outcome:** E, its prompt and F act on the one thing nearest the reticle: items, fires, stations, chests, plants and people alike. Only when the reticle is on nothing does E fall back to the old order (the nearest loose item first).

**As built (PR #1409, reviewed head dd9509ff, merged to dev at 6995ae3e):** every kind offers its best centred thing inside the aim cone (about 25 degrees); the best centred of those wins. F opens the same one. An aimed plant that cannot be picked says why, and E does not pick the one beside it. The server acts on the id the client sends, so it acts on the thing shown.

**Evidence:**
- Independent review PASS on b5841f25 and on dd9509ff.
- Lane B on dd9509ff: 65 PASS / 0 FAIL, test_e_priority among them (an item beside a lit fire, an item beside a smelter, two items close together, two workbenches side by side). Warnings stay at 381. Join smoke clean.

**Acceptance:** drop a stick beside a lit campfire and look straight at it: E picks it up and the fire keeps burning. Do the same beside a cold smelter: E picks up the item, not "light". Lay two items close together: E takes the one under the reticle. Look at the fire or smelter itself: E works it.

Not yet played. Not done: drinking (from water or from what you hold) and the sea edge have no single spot, so they never win on the reticle; with the reticle on nothing a fire within 3 m still comes ahead of drinking, as before.

## 105. Copper and tin rocks along every river

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test, 21 Nov 2026: "why is it i can find normal stones and copper all around the river but I can't find any tin". Then: "both copper and tin should be placed along or close to rivers being more abundant and bigger near the mountains and smaller and less abundant closer to the ocean but they should both be there. they should even have a small chance of randomly being almost anywhere", "they should also be very abundant if they are right over an ore vein of their type" and "that needs to be fixed now".

**What was found:** tin rocks lay only by water within 80 m of a tin body of the geology, and never on land. Copper lined every river. The new spawn (58167, 71364) is outside every tin body, so its river had copper and no tin.

**Required outcome:** copper and tin follow one rule. Both lie along every river. They are commoner and bigger toward the mountains and rarer and smaller toward the sea, but always present. Either can turn up anywhere, rarely. Both are very abundant over a body of their own ore.

**As built (PR #1411, reviewed head cea2e192, merged to dev at 73b1a4b4):** boulders.json `ore_rocks` holds the one shared rule; copper_rocks and tin_rocks keep only their slot and grade. By a river (shallow water or within 8 m of it) a spot takes a rock 30% of the time at 10 m above the sea or lower, rising to 80% at 300 m or higher. Sizes are cut to half by the sea and reach 0.5 to 2 m across up the valleys. On any dry land the chance is 1% a spot. Within 40 m of its own ore body it is 70% a spot anywhere, with bigger rocks. Both ores get the mountain-foot boulder. No TERRAIN_VERSION, protocol, save or starter cache change: the rocks are laid by the server when a cell loads, so a server restart shows them and no world reset is needed. Provisional values: docs/design/COPPER_ROCKS.md OR-1..OR-6.

**Evidence:**
- Independent review PASS on fbfbd6ec and on cea2e192.
- Lane B on cea2e192: 250 PASS / 0 FAIL (245 fast + 5 timing), test_copper_rocks, test_server_items, test_ore and test_flint among them. validate_items had 0 errors. Warnings stay at 381. The join smoke had no crash. The slow-cell lines show copper and tin rocks at 2 to 3 ms a cell.
- outcrops_near at the spawn, radius 400 m: 22 copper and 70 tin rocks to break. The nearest copper is 83 m away and the nearest tin 137 m.

**Acceptance:** walk the river by the spawn. Copper and tin both lie in the shallows and on the banks, mostly small pieces picked up by hand. Follow a river up toward the mountains: there are more rocks, and bigger ones. Now and then one lies on open land far from water.

Not yet played.

## 106. Rocks crack and shrink from the first blow

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test, 21 Nov 2026: "I just used a pick on a rock until it finally broke and I noticed the system is designed for it to keep its normal size until the last few hits then it shrinks. it should crack and start to shrink right from the first hit. it should shrink right along with however many stones or ore it has left and crack accordingly". Then: "fix immediately".

**What was found:** a worked rock's radius was the cube root of the share of stones left, so it kept 79% of its width with half its stones gone and 97% after a tenth. The cracks were drawn as the share gone, so a big rock showed none for its first blows.

**Required outcome:** every rock a pick or hammer works (stone boulders, copper and tin rocks, iron and limestone outcrops, cave boulders) shrinks in step with the stones or ore it has left and cracks from the first blow, more as it is used up. Motion stays smooth, and the server and the player's view agree.

**As built (PR #1412, reviewed head a23944bf, merged to dev at bf9c2f45):** one rule, src/shared/boulder_wear.gd, sizes a rock for the server (reach, blocking, settle, survey, log physics) and the client (look and solid shape). The radius falls in a straight line from full to a fifth at the last stone. Cracks start at 0.2 after the first blow and rise to full. Each blow eases the look to its new size over 0.15 s. No new network traffic.

**Evidence:**
- Independent review PASS on e2ea13d4 and on a23944bf.
- Lane B on a23944bf: 237 PASS / 0 FAIL (233 fast + 4 timing), test_boulder_wear and test_fell_autosplit among them. Warnings stay at 381. Join smoke clean.

**Acceptance:** hit a boulder once with a pick: fine cracks show at once. Keep going: it grows smaller and more cracked at a steady rate until it breaks. A small copper rock visibly shrinks on every blow.

Not yet played. On a big boulder (thousands of stones) one blow shrinks it by under a millimetre, so there the cracks show first and the shrink shows as it is used up. The boulders.json note still said "cube root"; fixed in entry 118.

## 107. Ore piles stack up like stone piles

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test, 21 Nov 2026: "ore piles should stackup like stone piles do just with different colors and lumps." Then: "you can fix that now too".

**What was found:** the server already joined dropped ore into one ground record, but Copper ore, Tin ore, Iron ore and Bog iron ore had no pile row in items.json, so the client drew a heap of any size as a single lump.

**Required outcome:** a heap of any ore grows as a cone the way stone does, each ore in its own colour with lumpy pieces, at no more cost per piece than stone.

**As built (PR #1413, reviewed head ffb8e5e2, merged to dev at c98408c7):** the four ores have cone pile rows, the same system stone uses (src/shared/pile_rules.gd sizing, server merge reach and the building check, PileLook._cone_mesh). The cone row may now set a second colour with a share of pieces (color2, mix), lumps (each piece is one of four knobbly shapes built once) and rough. Stone sets none of them and looks as before. validate_items now checks every non-log pile row's common fields as well as the new keys.

**Evidence:**
- Independent review PASS on 5951aeec and on ffb8e5e2.
- Lane B on ffb8e5e2: 270 PASS / 0 FAIL (265 fast + 5 timing). test_pile_cost passes: every ore's drops join one pile, and its mesh has the same number of points as the stone cone and rebuilds within the same budget. validate_items 0 errors, look names 340, warnings 381 = baseline. Join smoke clean.

**Acceptance:** drop 20 or more of each ore: each makes one cone that grows as more land on it. Copper is green with red-brown pieces, Tin is dark red-brown and a little shiny, Iron is grey-brown with rust, and Bog iron is red-brown with ochre and the lumpiest. Stone piles are unchanged.

Not yet played; not yet seen in a picture. The colours, lumps and densities are provisional (OP-1, below).

## 109. Costs say which nails and hinges they take

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test, 21 Nov 2026: "Im trying to make a chest and it says I need nails and I have 100 copper nails but it wont use them. it should tell me what type of nails it wants". Then: "fix this now".

**What was found:** the item shown as "Nails" is iron (1 Iron ingot makes 100 at the brick forge), and "Hinges" are iron too. Every cost that asked for them took iron or bronze, never copper, but the cost line, the build site's "Still needed" and the repair messages all said only "nails" or "hinges".

**Required outcome:** wherever a cost needs nails or hinges, the player sees exactly which items fill it, and no item name is ambiguous beside Copper nails.

**As built (PR #1416, reviewed head d41fddae, merged to dev at e971621d):** Nails are named Iron nails and Hinges are named Iron hinges (items, recipes, encyclopedia). Their costs read "Iron or bronze nails" and "Iron or bronze hinges", and a Copper nails cost reads "Copper, bronze or iron nails", in the hammer list, the site list and the recipe cards. The server's build site, structure repair and item repair sentences use the same labels. Item ids, numbers and saves are unchanged.

**Evidence:**
- Independent review PASS WITH NOTES on 7202c6a2 and on d41fddae (the one note, a stale "Used in Hinges" line, is fixed in d41fddae).
- Lane B on d41fddae: 272 PASS / 0 FAIL (267 fast + 5 timing). validate_items 0 errors, look names 340, warnings 381 = baseline. Join smoke clean.

**Acceptance:** open the hammer list with copper nails only: the Rustic - Chest line says it wants iron or bronze nails. Set down a chest site and hit it: "Still needed" names iron or bronze nails.

Not yet played. Dave then asked for a chest for each nail tier (PR #1419), which changes these labels to "... or better".

## 110. The Rustic - Chest needs no chisel

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test, 21 Nov 2026: "now Im trying to make a rustic chest which is in the blueprints on the hammer and it wants me to have a chisel. this shouldnt need a chisel." Then: "fix it please".

**What was found:** the 18 Nov 2026 chisel tiers (TT-3) gave the Rustic - Chest a Bronze chisel, checked on the hand bar beside the hammer.

**Required outcome:** the Rustic - Chest is built with any hammer and its blueprint, with no chisel.

**As built (PR #1416, reviewed head d41fddae, merged to dev at e971621d):** the chisel requirement is removed from the plank_chest blueprint, and the TT-3 record is amended. The Rustic chair and table, Cupboard and Barrel keep their Bronze chisel (TT-3). The Raised cistern's Bronze chisel was a provisional pick (PV-12). The Canopy bed's Steel chisel is also unchanged. All are listed for Dave.

**Evidence:** same review and Lane B run as entry 109. test_tool_ladder: "plank_chest needs chisel tier 0" and "plank_chest with no chisel: builds".

**Acceptance:** with only a hammer and the materials, build a Rustic - Chest: it goes up with no chisel.

Not yet played.

## 111. A chest for each tier of nails

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's design during his play test, 21 Nov 2026: "we should have a chest size for each tier of nails. so copper nails can make a smaller chest with an appropriate name, then bronze makes the rustic, iron can make the large, and steel could make the superior. just use the same names we use on all other tiers whatever the convention is." Then: "fix it now".

**What was found:** only iron and bronze nails filled any chest; Copper nails built nothing but the Quality - Backpack, and there were no Steel nails.

**Required outcome:** one chest per nail metal, bigger with each tier, each a hammer blueprint with no chisel at the lower tiers, using the existing naming convention; a better nail always serves for a lesser one.

**As built (PR #1419, reviewed head 250ad249, merged to dev at 53a25ccf):**

| Chest | Nails | Hinges | Slots | Cost |
|---|---|---|---|---|
| Small chest (new) | Copper nails or better | none (lift-off lid) | 24 | 4 Hardwood board, 8 Copper nails; any hammer, no chisel |
| Rustic - Chest | Bronze nails or better | Bronze hinges or better | 30 | 6 Hardwood board, 12 nails, 2 hinges; any hammer, no chisel |
| Large wooden chest | Iron nails or better | Iron hinges | 42 | 14 Hardwood board, 20 nails, 2 hinges; any hammer, no chisel |
| Ornate - Chest | Steel nails | Iron hinges | 48 | 10 Hardwood board, 24 nails, 2 hinges, 2 Iron band; Bronze hammer or better, Steel chisel |

The Fine - Chest (36 slots) is in the iron tier and is otherwise unchanged. Steel nails are new: 1 Steel ingot makes 100 at the brick forge, level 3. Every other building and recipe that took nails or hinges now reads "Bronze nails or better" / "Bronze hinges or better", which covers the same metals as before plus steel. Items 1512 (Small chest) and 1513 (Steel nails), recipe 750, blueprint 364, structure state 462. Saves are unchanged. Design and provisional picks: docs/design/CHEST_TIERS.md.

**Evidence:**
- Independent review PASS WITH NOTES on cd6624c5 (two test fixes first found on f00f7542) and PASS on 250ad249.
- Lane B on cd6624c5: 318 pass and 1 fail (a stale row count in test_wood_phase4), fixed in 250ad249.
- Lane B on 250ad249: 319 PASS / 0 FAIL (314 fast + 5 timing). validate_items 0 errors, look names 340, warnings 381 = baseline. Join smoke clean.

**Acceptance:** with 8 Copper nails and 4 Hardwood boards, any hammer builds a Small chest that holds 24. The Rustic - Chest refuses copper nails and takes bronze, iron or steel. The Large wooden chest refuses bronze nails. The Ornate - Chest takes only Steel nails. Taking a chest down gives back the lowest nails that fill its cost.

**Gate fix (PR #1429, reviewed head 06cf88b7, merged to dev at de64880b):** the main gate's delta review found that the Tool cabinet and the Ore and metal rack still listed "nails" and "hinges" in what they take. Since this change those mean iron or steel nails and iron hinges only, so the two containers refused copper and bronze nails and bronze hinges. Both now list every nail and hinge by id. test_storage_locks checks each metal in both containers. Lane B on 06cf88b7: 291 pass / 0 fail, validate_items 0 errors, warnings 381 = baseline.

Not yet played; not yet seen in a picture.

## 112. The knife makes a Wicker basket, not the two knife chests

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, during his play test on 21 Nov 2026, of the Wicker - Chest (18 slots) and the Crude - Chest (24 slots), both knife builds: "get ride of both of those. the knife can make a wicker basket that could have 6 slots." When asked about chests already placed: "there are none".

**What was found:** the knife listed two chests next to the hammer's chest per nail tier (entry 111).

**Required outcome:** no knife chest. The knife builds a Wicker basket with 6 slots (one row). A saved world that holds one of the old chests still loads.

**As built (PR #1421, reviewed head 6b97ba23, merged to dev at aae56232):**
- The knife's store is the existing Basket, renamed **Wicker basket**: 8 Stick, 4 Twine, 6 slots, item 785, blueprint 157. No new numbers. It takes the Wicker - Chest's storage comfort point.
- The Crude - Chest is retired (blueprint 186, item 914).
- The Wicker - Chest (blueprint 26) is hidden and locked, so no player lists or builds it. It is not retired, because about a dozen server tests place it as their plain container. Taken down, it gives back its sticks and twine.
- A saved Crude - Chest or Wicker - Chest still loads with its contents. Nothing clears them at load.
- The Ragtooth goblin camp's chest prop is now a Small chest.
- The chest ladder is now Crate 10, Small 24, Rustic 30, Fine 36, Large wooden 42, Ornate 48.
- Design: docs/design/CHEST_TIERS.md.

**Evidence:**
- Independent review first found 3 must-fixes on c96b974c (a parse error, retired-kit test placements, a validate_items collision). It passed on dcda0248 and again on 6b97ba23.
- Lane B on dcda0248: 2 fails (test_cooking_route still built the hidden chest; the walkthrough read the basket's slots before opening it), fixed in 6b97ba23.
- Lane B on 6b97ba23: 320 pass / 0 fail (fast 309, timing 9, slow 2). validate_items 0 errors, look names 340, warnings 381 = baseline. Join smoke 26 s, client --chest self-test (now the Wicker basket) exit 0.
- test_save_compat loads a saved Crude - Chest and Wicker - Chest with their contents.

**Acceptance:** the knife's list shows the Wicker basket and no chest. With a knife, 8 Sticks and 4 Twine, a Wicker basket goes up and holds 6 stacks. No build list, knife or hammer, shows a Wicker - Chest or Crude - Chest; the hammer's chests are the Small, Rustic, Fine, Large wooden and Ornate.

Not yet played.

## 113. Fens, bogs and swamps stand out

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 21 Nov 2026, on wetlands: "they should be readable but lets talk about that. there are reeds everywhere there is a river. how can we make fens, bogs and swamps standout". Shown the plan (dark wet ground, shallow pools, plants of their own, mist and wetland sounds), he said: "make them all. I like it. do that now".

**What was found:** fen and bog ground drew as plain grass, with no reeds, water or sound of its own (Dave's play-test note 17, 20 Nov 2026, in the coordinator's play-test notes). The flora placer kept every plant off fen, bog and swamp cells, so they were bare.

**Required outcome:** each wetland reads from a distance and up close, and none of its plants grows on river banks. Fen is green and wet with cattails. Bog is brown and mossy with white tufts. Swamp is dark, with dead trees and standing water. Marsh keeps its mud, reeds, willow and mint.

**As built (PR #1422, reviewed head 820f1c62, merged to dev at b8a9bc54):**
- Ground: new draw-only material ids 29 fen, 30 bog and 31 swamp. Digging still gives peat (fen, bog) or mud (swamp). Fen is near-black peat with sedge-green flecks, bog is brown with rust-red and ochre-green moss, and swamp is black mud, all with a wet sheen. TERRAIN_VERSION 79; the starter ground was rebuilt for it.
- Pools: still brown water lies in the hollows whatever the weather, on flat ground only (about 17% of fen, 10% of bog and 30% of swamp, as test_wetland_signs printed on Lane B at 820f1c62). It freezes and takes snow like puddles. Wading one splashes and slows you to 0.85 of your pace.
- Plants (flora layout 32): Cattail on fen, 700 a hectare. Tussock sedge on fen (400) and swamp (150). Bog moss hummock on bog (500). Cotton grass on bog (1,000; no longer on the marsh edge). Dead tree with hanging moss in swamp (30). None of them grows on river banks.
- Seeds: Cattail seed (item 1514), Tussock sedge seed (1515) and Bog moss spores (1516). Each comes from its wild plant late in its season and grows in a garden. The dead tree is scenery.
- Sound: wetland steps squelch (existing step_mud and wet_squelch). Frogs, crickets and insects call over wetland. No new sound files.
- Mist: up to 4 low patches near the player, from 1 hour before to 2 hours after sunrise and from 1 hour before to 1.5 hours after sunset. Wind thins it and rain clears it.
- One-time effects on the first server start: the ground blocks regenerate (a first-load pause), and felled trees and picked plants come back once. Ground edits, structures and their contents are kept. No world wipe.

**Evidence:**
- Independent review first found 4 bugs on 2253f818: wetland digs gave loam, an invisible log wall at dead trees, no frogs in a fen without open water, and the ground name. It passed on 76e717af, 9a601076 and 820f1c62.
- Lane B on 76e717af: test_farming failed because the new plants had no seeds; fixed in 9a601076.
- Lane B on 9a601076: validate_items failed because the Bog moss spores description was too long; fixed in 820f1c62.
- Lane B on 820f1c62: 376 pass / 0 fail (fast 365, timing 9, slow 2). validate_items 0 errors, look names 340, warnings 381 = baseline. Join smoke time to ground 34 s.
- test_worldgen: a terrain version bump keeps digs, tile revisions and world_items saves. test_wetland_signs covers the look ids, sounds, pools, pace, plant rows and mist hours.

**Acceptance:** at the fen patches 58408,71560 or 58576,71776 near the spawn (the bog iron answer to Dave, 21 Nov 2026) the ground reads as a dark wet patch from a distance. Close up there are cattails, sedge and still brown pools that splash and slow you. Bogs are brown with moss hummocks and white cotton tufts, and swamps are black with dead trees and standing water. Near dawn and dusk low mist lies over them and frogs call. River banks have none of these plants.

Not yet played; not yet seen in a picture.

## 114. Bog iron is the ground's own colour, in fields

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 21 Nov 2026, after finding a stain at night: "it gave me 6 bog iron but i actually cant dig the ground? it just makes digging sounds and giving me soil but not digging a hole." Then: "it shouldnt just be a big bullseye. it should be the actual color of the ground so change the grounds color and when I dig it the color goes away as I get the ore. also since its in water we can just assume the water washes the dirt back into the hole over a given period of time. but really if that area is going to have bog iron it should have some all around not just in one spot." On the plan of stained ground, fading as dug, silting holes and fields along the wet edge, he said: "yes make it so." Replaces the stain sheet of entry 69.

**What was found:** the hole was dug, but the flat 6 m stain sheet (entry 69) was laid over the ground only when first drawn, so it covered the hole like a lid. The deposits were single 8 m samples scattered over a fen.

**As built (PR #1423, reviewed head e15c1c10, merged to dev at f2ab4524):**
- No stain sheet. The ground shader tints the ground rust: an uneven, soft-edged blotch strongest at its heart, with a faint tinge out to five radii so a field's patches show between them. All of it scales with the ore left, so no colour means no ore. Ground dug below the patch's level shows the wetland's own dark ground. A few small ore lumps (up to 4) thin out as the ore is dug and are gone when it is empty.
- Fields: the world is cut into 512 m squares; about half bear iron. A bearing square with enough wetland gets 3 to 8 patches round a seed on its wet edge, edge samples first, more for a bigger wetland, at least 14 m apart. A patch holds 6 to 12 Bog iron ore and is 2.5 to 4 m across its radius. A dig within that radius gives ore as before (1 to 2 a dig, one back every 3 game days).
- Holes: a dig on fen, marsh, swamp or bog silts back in one game day later, filled with that wetland's own soil (peat or mud) up to the old surface, never over it. Not while a player stands by it, nor a tunnel more than 1 m under the bog; at most 4 holes a server tick. Waiting holes are saved with the world.
- The server never reads a tile from disk for bog iron on its main thread (lag work).

**Evidence:** independent review found 2 blockers on 8b38166d (the validator still checked the removed keys; patches could land 12 m apart) and 6 smaller items; fixed and passed on 711ddac2, 4e622b79 and the head merged with the wetland work, e15c1c10. Lane B on 4e622b79: 294 pass / 0 fail. Lane B on e15c1c10: 301 pass / 0 fail, validate_items 0 errors, look names 340, warnings 381 = baseline, join smoke time to ground 33 s. test_bog_iron on the baked tile 3,4: 6 bearing fields, 21 patches and 199 ore within 2.5 km of the spawn, all on wetland.

**Acceptance:** near the spawn's fens a rusty patch shows on the dark wetland ground, with others nearby. Digging it gives Bog iron ore, the hole shows, the rust goes where you dug and fades as the ore runs out, and the lumps go. A game day later the hole has silted in. Three game days later some rust is back.

Not yet played; not yet seen in a picture.

## 115. Working the smelter bellows shows and sounds

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, play-testing on 21 Nov 2026: "Im using an improved smelter and it says press e to work the bellows. so I do and it gives me the spiel then it says press e to work the bellows again. when I do it says you leave the bellows. if pressing e the first time puts me on the bellows. the light should get brighter, the smoke should puff and their should be a bellows sound." Then: "and it should then say press e to stop using the bellows".

**What was found:** the server knew who worked the bellows, but the client was never told. The look-at line was always "Press E to work the bellows, E again to stop", so the second press read as a second start. Nothing in the look or the sound changed while the bellows were worked, and the sound pack had no bellows sound.

**Required outcome:** on the bellows, the prompt says "Press E to stop using the bellows". The fire light is brighter, the smoke puffs and a bellows sound plays, and all of it stops when he leaves. Other players near see and hear it. Nothing runs on the server per frame.

**As built (PR #1424, reviewed and tested head 7c15c21a, merged to dev at 9aff47a1):**
- The smelter's world row carries `bellows`: 2 when this player works them, 1 when another player does (`server_smelter.bellows_peer`). Starting or leaving the bellows sends that smelter's row at once, through a quick sync of it alone.
- The prompt says "Press E to stop using the bellows" while you work them, "Someone else is working the bellows" while another player does, and "Press E to work the bellows" otherwise. Each adds "(hold E to put it out)". The start notice no longer says "E again to stop".
- While they are worked, the fire light is 1.8 times as bright. Every 1.4 s the flames leap, a puff of smoke goes up the chimney and the new sound `bellows_blow` plays (`BuildingLook.show_forge_bellows`, a Timer in the model). It stops when the worker leaves, walks away or logs out, or when the smelter goes out.
- New generated sound: `assets/audio/workshop/bellows_blow_0` and `_1` (make_workshop.py). It has a manifest slot, which asks for a real recording.
- Covered: the Improved smelter only, the one station with player-worked bellows. The Advanced smelter's bellows run from its windmill. The standalone Bellows are retired.

**Evidence:**
- Independent review: PASS on 7ae7a0a1 and 7c15c21a. The first pass found a test check that could miss the change, and a full world sync forced on every E press. Both were fixed in 7ae7a0a1.
- Lane A tests on 7ae7a0a1: 275 pass / 0 fail. On 7c15c21a: 276 pass / 0 fail, script errors 0, warnings 381 = baseline, join smoke ground ready +7.9 s.
- test_smelters 3b checks the row on leaving and going back: no bellows to both players when left, and 2 to the worker and 1 to the other when back.

**Known limits:**
- ~~A smelter already being worked when you log in plays its bellows strokes while the world loads.~~ Fixed in #1632: the bellows wait for the quiet load too (not yet played).
- The look and the sound have not been seen or heard in game.

**Acceptance:** light an Improved smelter and press E. The prompt turns to "Press E to stop using the bellows", the fire brightens, and the smoke puffs with a bellows sound about every 1.4 s. Press E again: "You leave the bellows", and the light, puffs and sound stop while it stays lit. A second player nearby sees and hears the same.

Not yet played.

## 116. Every smithy takes coal in a fuel slot

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 21 Nov 2026: "smithys should just take coal in a fuel slot. same for all smithys. dont need to be lit. they should have red coals when idle and flare really bright while making stuff." Then: "the anvil on the side looks fine". Earlier in the project chat: the Primitive smithy needed no coal while the Improved one needed coal in the inventory; "standardize… a slot for fuel where you put the coal", "both of them should".

**What was found:** the Primitive smithy (stone_forge) and the Blacksmithy had to be lit and burned fuel by the second, whether or not they were making anything. The Advanced smithy and the Master forge took coal straight from the inventory. The built Primitive smithy always showed a burning fire.

**Required outcome:** all four smithies take Coal in a slot of their own, need no lighting, show red coals while they have fuel and nothing to make, and flare bright while making something.

**As built (PR #1428, reviewed and tested head 4530f0dc, merged to dev at bf327172):**
- Primitive smithy, Blacksmithy, Advanced smithy and Master forge: the first slot of the smithy's store is its fuel slot. It takes Coal or Charcoal only; anything else put there is refused with "Its first slot is its fuel slot: Coal or Charcoal only." Fuel put into the smithy goes to that slot first. Sort leaves it alone.
- No lighting: a smithy with fuel serves its recipes; one with none does not. Fuel burns only while a craft is being made, one unit per 1800 s of making, and not while a finished craft waits.
- Looks: no fuel, cold. Fuel and idle, red coals with a soft glow (0.45 energy, 3.5 m). Making something, a bright flare (3.2 energy, 12 m), back to idle 1.5 s after the last craft. The world row carries the state, so other players see it.
- The station window notes "Fuel (slot 1): Coal or Charcoal, burnt only while it makes something".
- Design: docs/design/SMELTER_LIGHTING.md, "Smithies: a fuel slot, no lighting" (SF-1 to SF-5). PS-3 and PS-4 are superseded.

**Evidence:**
- Independent review: PASS on the merged head. The first pass found Sort moving the fuel slot, fuel burning while a finished craft waited, the busy state saved with the smithy, and missing tests. All were fixed before the PASS.
- Lane A tests on 4530f0dc: 302 pass / 0 fail, warnings 381 = baseline.
- Tests cover the fuel slot, the refusal, Sort, burning only while making, and the three looks (test_stations, test_resource_bins 9a-9d, test_forge_models, test_mission001_walkthrough and the bronze and iron routes).

**Known limits:**
- ~~The part-burnt unit is not saved.~~ Fixed in #1632: it is saved in smithies.json "fuel"; a save from before #1632 starts the next unit, as before (not yet played).
- The coals and flare have not been seen in game.
- Release note, old saves: a smithy built before #1428 may still hold a product in its first slot, which is now the fuel slot. It then reads "no fuel" until the player takes that item out and puts Coal or Charcoal in. Nothing is lost.

**Acceptance:** build a Primitive smithy. Before fuel it is cold and offers no recipes. Put Coal in slot 1: red coals glow. Make something: the fire flares bright and drops back to red coals when done. The same for the Blacksmithy, Advanced smithy and Master forge.

Not yet played.

## 117. Fitness: tiring scale and idling below the start

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's rulings during his play test, 21 Nov 2026, after asking what fitness does: "at 100 it should use 50%", "scale in between 50 fitness being 100% and 100 being 50%", and "being Idle can lower it below your start. that was not my rule. remove it." (reading confirmed: "that correct").

**What was found:** exertion rose at exp(-(fitness - 50) / 5 x 0.05) of the average rate, so 61% at fitness 100 and 78% at 75. True rest took fitness back only as far as the starting value.

**Required outcome:** 100% at fitness 50 falling evenly to 50% at 100. Idling may lower fitness below where the character started.

**As built (PR #1426, reviewed head 55f68a66, merged to dev at faf0e33e):**

| Fitness | Exertion rises at |
|---|---|
| 0 | 165% (unchanged) |
| 40 | 110% (unchanged) |
| 50 | 100% |
| 75 | 75% |
| 100 | 50% |

- From 50 up the rise is a straight line to `top_mult` (0.5, data/items/fitness.json). Under 50 the old curve is kept. Both meet at 50 with the same slope, so there is no kink. Recovery is the same for everyone.
- Idling (effort under 0.02 for over 10 minutes, awake) takes a point per 8,640 s, below the starting value too, down to 0. Sleep still costs nothing. Training still adds at most 50 points above the starting value.
- Whole points now use floor (as positive training always did), so a character idling at exactly their start loses the first point as soon as the 10-minute grace has passed, then one more per 8,640 s.
- Saves unchanged; existing characters load as before.

**Evidence:**
- Independent review: one stale strain-ratio test found on 55007e1f, fixed; PASS on 55f68a66.
- Lane A on 55f68a66: 251 pass / 0 fail (246 fast, 5 timing); test_slot_sounds failed once on a pace check under load and passed on retry (unrelated). validate_items 0 errors, warnings 381 = baseline, join smoke clean.

**Acceptance:** a fitness 100 character runs about twice as long as a fitness 50 one before winded; 75 about 1.33 times as long. A character left idle for days drops below the fitness they started with and stops at 0.

Not yet played.

## 120. Dune grass is picked for plant fibre

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test, 21 Nov 2026: "Dune grass should be pickable like long grass giving plant fiber". Ordered before main on 21 Nov 2026 ("complete all the bugs and everything I gave you earlier").

**What was found:** dune grass had no hand yield in drops.json, so E gave nothing but its seed, and that only in autumn.

**Required outcome:** dune grass is picked by hand like tall grass and gives plant fibre.

**As built (PR #1430, reviewed and tested head 07edcd2f, merged to dev at 37690c22):** drops.json by_species dune_grass gives 1 to 3 Plant fibre, in the plant's seasons (spring to autumn); its autumn seed still comes with it, and a sickle or scythe swing gets the fibre too.

**Evidence:** independent review PASS on 07edcd2f. Lane A on 07edcd2f: 338 PASS / 0 FAIL (330 fast + 8 timing), validate_items 0 errors, look names 340, warnings 381 = baseline, join smoke clean. test_farming: dune grass is picked for fibre in spring, not in winter.

**Acceptance:** on a beach in summer, E on dune grass gives 1 to 3 Plant fibre; in autumn also Dune grass seed.

Not yet played. The amount is provisional (DG-1, below).

## 121. Every tool has an icon

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test, 21 Nov 2026: "how does the copper pickaxe not have an icon. its the same as the rest of them with a different color".

**What was found:** 22 tools had a look but had never been baked to an icon: the Copper pickaxe and 21 more.

**Required outcome:** the Copper pickaxe has an icon like the other pickaxes in copper colour, and every other tool tier has one too.

**As built (PR #1430, merged to dev at 37690c22):** the Copper pickaxe icon is the Bronze pickaxe icon with its metal recoloured copper (tools/recolour_icons.py METAL_TIERS; the bake's copper pick read as bronze at 32 px). The other 21 were baked on Lane A with tools/icon_bake.gd (dev 0bb4349f, 0 need painting): Copper, Iron and Steel axe and knife; Copper hammer and chisel; Copper and Bronze hoe and shovel; Stone and Steel saw; Copper, Bronze, Iron and Steel sickle; Copper, Bronze and Steel scythe.

**Evidence:** same review and Lane A run as entry 120. The icon sheet is in the project files (icon_sheet_tools.png).

**Acceptance:** every tool in the pack shows a picture, not its name.

Not yet played. Known, for after main: the hoe, shovel, sickle and scythe looks draw every metal the same colour (basic_look.gd ignores the looks.json colour for them), so their tier icons look alike. Weapons without icons still use the grey placeholder look.

## 122. Boards look like 8 ft boards

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test, 21 Nov 2026: "dropped hardwood boards look like tin ore. they should look like 8ft long boards".

**What was found:** Hardwood board still had the grey placeholder lump; Plank drew a small stack of half-metre pieces.

**Required outcome:** a dropped board is one long board lying flat; several stack as boards.

**As built (PR #1430, merged to dev at 37690c22):** a new "board" look, 2.44 m x 20 cm x 2.5 cm with pale cut ends and grain, drawn at its real size on the ground (not enlarged like small items). Two or more lie in a lumber stack (pile shape "boards": 4 side by side a layer, 10 layers a stack, 12 triangles a board). Used by Hardwood board (off the placeholder list; its icon is the Plank icon in oak brown) and Plank. Fine board is retired and unchanged. One E on a stack takes 20.

**Evidence:** same review and Lane A run as entry 120. test_pile_logs: one board is 8 ft, a stack is 12 triangles a board on the ground, the fifth board starts a new layer. Pictures: the first try was hidden in bushes; a retake is pending.

**Acceptance:** drop 1 Hardwood board: one long dark board on the grass. Drop 20: a neat stack, four wide. Plank is the same in a lighter wood.

Not yet played. Sizes are provisional (BD-1, below).

## 123. No building sounds while the world loads

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test, 21 Nov 2026: "when a person logs in and it loads everything around you it makes the sounds of building everything really fast. during this time it shouldn't. it can mute sounds until they land on the ground and everything is loaded."

**What was found:** the place sound plays for every placed thing that appears within 40 m. At login the town arrives in batches after the first look, so each batch sounded as if it were being built.

**Required outcome:** silence for things appearing while the world loads; normal sounds after.

**As built (PR #1430, merged to dev at 37690c22):** PlacedSounds only notes rows while the world loads (terrain_client._world_loading: until joined, on loaded ground, the join window closed, and 3 s after landing or after the window closes). After that, more than 3 things appearing near at once is taken as the world streaming in and is silent too.

**Evidence:** same review and Lane A run as entry 120. New test_placed_quiet: nothing is heard while loading, a late batch of 8 is silent, one chest set down after the load is heard.

**Acceptance:** log in beside the starter town: no building sounds while it appears. Then set down a chest: its sound plays.

Not yet played. Provisional (LQ-1, below). Side effect: a building plan that sets down several pieces at once is silent.

## 124. The bust slider grows round, not pointed

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, play-testing the character creator on 21 Nov 2026: "I just noticed when making a new character that is female if you increase the breasts they get pointy they should get big, round and voluptuous."

**What was found:** the bust shape (`dynasty_shapes.gd`) pushed a narrow mound straight forward, up to about 8 cm on her. Most of the push sat within a few centimetres of its centre, so the breast drew as a cone. The shape also kept the base normals, so the light did not follow it.

**Required outcome:** raising the slider gives a full, round, natural shape through the whole range. No cone, no tearing or clipping, and the shading is right. The low end is unchanged, and saved characters keep their value.

**As built (PR #1431, reviewed head fedee321, merged to dev at c5ccbd9e):**
- Each breast's own front is found on the mesh, and the two sides are mirrored to one pair.
- The chest round each breast is pushed 60% of the way out onto a rounded shape (an ellipsoid) centred behind that front. It joins softly above and with a fold below, and fades out at the breastbone and at the shape's edge. At +1 the front comes about 5.7 cm forward on her.
- The last 40% of the chest's own relief is kept. Going all the way made the top's creases meet and crumple through each other in the first in-game pictures (80e0542c).
- The shape carries its own normals.
- Shoulder-weighted chest vertices move too. Body 1's pectorals are mostly shoulder weighted, so both bodies round alike.
- The slider from -1 to -0.6 still does nothing. Genomes and share codes are unchanged, and a saved character keeps its value.
- New picture tool `tools/bust_shots.gd`: each body at -0.6, 0, 0.5 and 1, front, three-quarter and side.

**Evidence:**
- Offline, on both glb meshes with a transliteration of the code, the cone was reproduced. In the new shape no fold layers meet, 1 triangle turns over on her and none on Body 1, and 3 cm from the front the surface falls at most 1.5 cm (the cone fell 4.4 cm).
- Independent review: PASS on 80e0542c, d508e4d3 and fedee321.
- Lane A pictures on 80e0542c: round, but a crumple under one breast at +1, which d508e4d3 fixed. Lane A pictures on fedee321 (`bust_fedee321_body_*` in the project files): round and full from every side on both bodies, no crumple, -0.6 as modelled.
- Lane A tests on fedee321: 71 pass / 0 fail (70 fast plus timing test_dynasty_arms_prebuild), script errors 0, warnings 381 = baseline, join smoke ground ready +14.6 s.
- test_dynasty_body_2 adds a roundness check, a check that the normals turn, and a turned-over-triangle check.

**Known limits:**
- Her mesh has a few small holes near the nipples and by the armpit in Dave's own model. They stretch a little with the shape but were not visible in the pictures.
- Body 1 has no check of its own in the tests.

**Acceptance:** in the character creator, with Body 2, moving Bust from the left end up to the right grows the breasts big and round, with no point. At the right end the top's folds stay smooth, and the side view is a round curve. The left fifth of the slider still changes nothing.

Not yet played.

## 118. Big rocks hold far fewer stones, so mining visibly shrinks them

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Found in Dave's play test, 21 Nov 2026, on entry 106: "so far I have mined over 3200 stones from this big rock and it feels accessive. it also hasnt shrunk any that we can see." Then: "work on it now".

**What was found:** shrinking worked (entry 106), but the rock was huge in stones. Since 19 Nov a rock gave 0.7 of its weight as 0.5 kg stones, so one about 1.9 m across held about 11,000 and the biggest (2.4 m) about 22,400. His 3,200 was under a third of it, and its width had come down only about a fifth.

**Required outcome:** a big plain rock holds a sensible number of stones, so it visibly shrinks as it is mined. Copper and tin stay abundant (answered for Dave by the coordinator while he slept: cut plain stone rocks only).

**As built (PR #1427, reviewed head d02fea51, merged to dev at 00239051):** boulders.json yield 0.7 -> 0.047 for plain stone rocks, and for limestone, chalk and marble rocks. The biggest common boulder (2.4 m across) holds about 1,500 stones, and every size keeps the same stones per volume: 2 m about 870, 1.5 m about 370, 1 m about 110, 0.6 m about 23. Rocks with an ore (copper, tin, iron, coal, salt) keep ore_yield 0.7, so their amounts are exactly as before. Rocks already worked in a save keep their share: the save now holds both rates, and a rock saved at other rates is scaled once by its own kind's rate when it is laid out. The boulders.json note no longer says "cube root".

**Evidence:**
- Independent review PASS on e0d002b3, d8edac53, 05baa8b7 and d02fea51.
- Lane B on d02fea51: 251 PASS / 0 FAIL (246 fast + 5 timing), test_server_items among them (counts by kind, a 19 Nov save scaled by kind, a waiting rock kept through a save). validate_items had 0 errors. Warnings stay at 381. Join smoke clean.
- An earlier Lane B run on d8edac53 failed to parse (a test variable name used twice); fixed in 05baa8b7.

**Acceptance:** mine a big grey rock with a pick: it gives at most about 1,500 stones and is plainly smaller well before the end. A copper or tin rock gives as much ore as before.

Not yet played. A big ore rock (an iron outcrop, or copper or tin under the mountains) still holds thousands of stones, so it still shrinks slowly. The rock in Dave's picture may have been one of those; if so, this change does not alter it.

## 125. Animals still teleport instead of running

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, play-testing dev def5ca64 on 21 Nov 2026: "animals are still teleporting and not actually running". Entry 66 (PR #1324) had made the client draw animals between the points the server sent.

**What was found:** the client timed each sent point by when its rows arrived. Each animal steps on the server on its own beat, 3 to 10 times a second, while the rows go out four times a second. A client frame hitch held rows back and handed two over at once (the lag thread measured hitches of 100 to 150 ms about once a second). On arrival times a running animal covered two steps in one interval and none in the next, so it jumped, stood, and its run clip flicked to walk. Server tick stalls of 0.4 to 1.2 s (vitals, fires, save; fixed or named in the lag thread's own PRs) also make animals stand and then jump.

**Required outcome:** an animal that runs is drawn running at a steady speed, with its run clip, through frame hitches. A stopped one stops where it stopped.

**As built (PR #1433, reviewed head 68ba7d6f, merged to dev at 1818d9aa; protocol 147):**
- Each animal row carries the server milliseconds at which its animal reached that position, plus its first still moment after a run. Each batch carries the server clock.
- The client puts those times on its own clock (`MotionBuffer.clock_off`: the fastest delivery seen, re-anchored only when the server clock goes back 2 s or jumps 10 s). It draws between points by them, 0.4 s behind the newest moment (one gap between rows plus `LEAD_S` 0.15).
- No extra server work; each row is about 8 bytes bigger.
- Goblin NPCs use the same buffer with arrival times, so they are now drawn about 0.15 s further behind as well.

**Evidence:**
- Independent review PASS on b411a13d, then on 617de491 and 9a3b08f4 after review fixes (stopping, re-anchoring), and on 68ba7d6f after merging dev.
- Lane B (David4) on 68ba7d6f: 448 PASS / 0 FAIL (438 fast + 10 timing), 0 script errors, warnings 381 with 0 new, validate_items 0 errors, join smoke clean.
- test_animal_motion_buffer: an elephant at 10 m/s, stepped every 0.1 s, through a 150 ms hitch is drawn at 8.5 to 11.5 m/s every frame (a model of the old arrival-time drawing gives 7.5 to 20). A runner that stops stays where it stopped.

**Acceptance:** startle a deer herd or an elephant and watch it run off: steady speed, legs running, no jumps or stops. It stops where it stops, with no slide back.

Provisional: MV-1, the 0.4 s draw delay (docs/design/ANIMAL_REACTIONS.md).

Not yet played.

## 126. Stabbed elephants face the player and never attack

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 21 Nov 2026: "I just stabbed two elephants to death with a stone spear while standing under them because they never actually attacked me. they turned to face me but just stood there and died."

**What was found:** a blow from a player within `provoked_m` starts a short warning (0.8 s for the elephant), then the charge. A melee jab lands every 0.6 s. The next jab came during the warning, which refused to restart, so the blow fell through to "run away". On its next step the player was inside `threat_m`, so a fresh warning started, facing the player. Each jab reset it, and it stood facing the player until it died. Every animal with a `defend` row had this, not only the elephant.

**Required outcome:** an attacked big animal fights back or runs, as its temperament says. A huge animal is very dangerous at close range, including to a player standing against it or under it.

**As built (PR #1433, reviewed head 68ba7d6f, merged to dev at 1818d9aa):**
- `server_big_game.provoke`: one already warning charges at once, pressing home with no bluff; one charging carries on; one recovering or cooling down after a charge warns again (short). The one hurting it becomes its foe in place of a dog.
- The charge hits a player within `hit_m` of the ground it covered in the step, so a player under it is hit.
- Elephant and mammoth: `hit_m` 3.0 (was 2.2; the body is about 6 m long), `damage` 40 (was 25). A charge is still not lethal on its own: health stops at 10 and the player is maimed.
- Passive and friendly animals still run when hurt.

**Evidence:**
- Independent review as in entry 125.
- Lane B on 68ba7d6f as in entry 125, including the new test_big_animal_close: elephant, mammoth, rhino, buffalo, moose, elk, bear, black bear and boar, each stabbed every 0.6 s by a player 0 to 3 m from its centre, all hit back within 6 s; a neutral elephant does too; a passive deer runs and never hits.

**Acceptance:** stand under or against an elephant and stab it with a Stone spear: within a second or two it charges and hits, and you are badly hurt. Keep stabbing after it recovers: it charges again. Stab a deer: it runs.

Provisional (accepted for Dave as provisional by the coordinator): AT-1, being hurt overrides the cool-down after a charge; AT-2, the elephant and mammoth reach and damage above (docs/design/ANIMAL_REACTIONS.md).

Not yet played.

## 127. One scatter cell's copper and tin rocks stalled the server for 409 ms

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Seen in the slow-cell log on Dave's PC, 21 Nov 2026, while a player ran north: scatter cell (1815, 2229) took 411 ms, and 409 ms of that went to copper and tin rocks. The coordinator asked for the fix on Dave's behalf (his standing order of 21 Nov, 4:39 AM Halifax).

**What was found:** every ground, water and ore read in the boulder and copper/tin layout went through the server's general callables. Each of them looks up the tile with generator.get_tile, which takes the generator's lock. The block and flora workers hold that lock thousands of times a second while a player runs into new ground. The same cell took 3 ms on an idle Lane B, so the 409 ms is the main thread waiting on that lock (not proven by a PC run yet).

**Required outcome:** a few ms a cell, with exactly the same rocks in the same places.

**As built (PR #1436, reviewed head 679faa73, merged to dev at a7acd989):** new src/stream/cell_reads.gd binds the ground, water and ore reads to the cell's tile once a cell (server_items._cell_reads, wired as items.cell_reads in terrain_server.gd). In the boulder and copper/tin layouts, the ground, water, depth and ore reads use these bound reads and never take the generator lock. A probe past the tile edge falls back to the general path, so every answer is unchanged. The slow-cell line now splits the copper and tin time into reads bound, ore bodies, water and settling, so a slow cell on the PC will show where its time went. No TERRAIN_VERSION, protocol, save or starter cache change. Still on the locking path, left for later: the settle step (_settled) for each rock, rock_near for each boulder, bank stones, and stones and sticks. So the few ms a cell under load is not yet proven.

**Evidence:**
- Independent review PASS on the earlier head and again on 679faa73 after the merge with #1427.
- Lane B on 679faa73: 215 PASS / 0 FAIL (211 fast + 4 timing). Warnings stay at 381. validate_items had 0 errors. Join smoke clean (welcome 13 s, ground 21 s).
- test_cell_reads, 162 cells round the spawn and the tin body, including (1815, 2229): the same 710 rows (512 copper or tin) both ways. General reads went from 10,533 to 0, with one tile look a cell. Idle time was 155.7 ms before and 145.2 ms after (about 1 ms a cell either way, since an idle machine has no lock waits). With running water the result was the same: 711 rows matched and 0 general reads.
- Not yet run: a run north on Dave's PC to see the slow-cell line under load.

**Acceptance:** run north from the spawn on Dave's PC. The slow-cell line stays under 50 ms for copper and tin rocks, and the same rocks lie where they did before.

Not yet played.

## 128. Each nail metal has its own use, and stone-age pieces need no metal or chisel

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 21 Nov 2026 17:53Z: "anything that uses copper cladding should use copper nails to attach the copper sheets. copper nails are also good for light duty connections like decorations or small light boxes and such. bronze are slightly stronger and bigger and better for stronger construction like chests, cabinets, upholstery, iron are stronger and great for construction and building strong boxes, etc. steel is the strongest and is best for fortification level strength like steel rivets and fortified doors etc. use judgement based on these suggestions." The chisel and stone-age follow-ups were ruled by the coordinator under Dave's 21 Nov questions rule (D-CHISEL-1, GR-1, GR-2, GR-3).

**What was found:** after entry 111 every non-chest build asked for Bronze nails and Bronze hinges, whatever it was. Plain nailed furniture needed a Bronze chisel. The Sawbuck and the Palisade gate needed bronze before any smithy, and laid stone pieces needed an Iron chisel.

**Required outcome:** each build asks for the nail metal its use needs ("or better" still serves). A chisel only where something is carved. Stone-age pieces need no metal.

**As built (merged to dev in order; dev 0703e012 after the last):**
- PR #1460 (reviewed head 2f9ea1ef, merged at 4afeb074). Copper nails: Raised cistern, Crate, garden plots, Bottle and jar rack. Iron nails: Sawmill, Advanced smithy, resource bins, Ore and metal rack, Warehouse crate, iron fence and railing. Iron hinges: the iron, stone, brick, engineered and fortified gates, the Advanced smithy. The Fortified gate takes Steel nails. The Water wheel takes Iron nails. The Sawbuck (until GR-1), the Improved smithy and the Improved smelter keep bronze, because they come before iron. The four nail descriptions say what each is for. Design: docs/design/CHEST_TIERS.md "Nails for every build".
- PR #1466 (reviewed head 02b2d9ed, merged at 21583b78), D-CHISEL-1. The Rustic - Chair, Rustic - Table and Cupboard take no chisel. The Barrel and Raised cistern keep Bronze. The Canopy bed goes from Steel to Iron.
- PR #1470 (reviewed head 071ae4e1, merged at 0703e012):
  - GR-1: the Sawbuck takes 8 Lumber and 16 Wooden pins instead of 16 Bronze nails.
  - GR-2: the Palisade gate takes 8 Log, 3 Twine and 1 Rope, with no hinges.
  - GR-3: the Stone - Planter, Trough, Channel, Channel corner and Channel tee take no chisel.
- Decisions: REPAIR_DECISIONS.md TT-3; TREE_WOOD_TOOLS_DESIGN.md W-4.

**Evidence:**
- Independent review PASS on 7425a191, 4ffd023d and 77bff927, and on 2f9ea1ef, 02b2d9ed and 071ae4e1 after the description fix.
- Lane B on 77bff927, one run for the whole stack: 298 pass / 0 fail. validate_items had 1 error, because the Copper nails description was 119 characters (the limit is 110). It was fixed on #1460 and merged up the stack.
- Lane B on 071ae4e1 (trial merge onto dev e10712cb):
  - 298 pass / 0 fail.
  - validate_items 0 errors.
  - Warnings 381, which is the baseline. Look names 340.
  - Join smoke 20 s to welcome.

**Acceptance:**
- Hover a Crate's cost: it asks for Copper nails or better.
- A Sawmill asks for Iron nails, and a Fortified - Gate asks for Steel nails.
- A Rustic - Chair goes up with no chisel on the hand bar. A Barrel still needs a Bronze chisel or better.
- A Sawbuck goes up from Lumber and Wooden pins, and a Palisade gate from Logs, Twine and Rope, both before any smithy.
- A Stone - Trough goes up with no chisel.

Not yet played.

## 129. Iron is common: river iron stones and iron-nickel meteorites

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 21 Nov 2026: "there is covered in iron. It's commonly found as meteorites that are often a combination of iron and nickel so it's readily usable. Also, there are reddish brown rocks everywhere normally so iron should be a common thing to find a long river bed as well." Then: "lets have meteors about half as frequent as rocks ... they break into iron chunks that count as iron ingots ... basically iron chunk inherits from iron ingot"; "river iron rocks should be the same size as a rounded iron ingot and they are pickable so you gather them by hand"; "1 ingot sized iron rocks will be 50% of the stones out there, 30% of them should be double that size and 20% can be triple sized" (bigger ones broken "with a pick bronze or better"); "picking up the single gives 1 Iron ore".

**What was found:** iron came only from bog iron and two iron ore bodies, the nearest 16 km from the spawn, so iron was rare.

**Required outcome:** reddish-brown iron rocks along river beds, like copper and tin; meteorites about half as common, breaking into Iron chunk that serves as an Iron ingot.

**As built:**
- PR #1455 (reviewed head 391e702a, merged to dev at b5d39135). River iron stones (IR-1): 3% a try on dry land, 40% by the sea to 90% under the mountains by water. Half are loose ingot-sized stones you pick up by hand for 1 Iron ore. 30% and 20% are small all-ore rocks that give exactly 2 or 3 Iron ore and no stone, only to a bronze or better pick (any other tool is refused). Geology iron outcrops are unchanged. Iron ore is now drawn as a rounded red-brown stone the size of an Iron ingot; it still smelts. An ore look for an ore the tile has no body of now answers at once (the starter tile has no iron body; a Lane B join smoke had one iron look at 42 ms in the slow-cell line).
- PR #1457 (reviewed head 4fd3a5c7, merged to dev at c7ceb2fb). Iron-nickel meteorites (MT-1): 1.5% a try anywhere, 40 to 70 cm across, black-brown crust with thumbprint pits and rust. Any pick or the Stone Hammer breaks one into Iron chunk and stone; loose pieces are Iron chunk by hand. New item 1517 Iron chunk fills every need for an Iron ingot (recipes, blueprints, repairs); a cost spends ingots first and a refund gives Iron ingots.
- Design: docs/design/COPPER_ROCKS.md IR-1, MT-1.

**Evidence:**
- Independent review PASS on both heads, and on 4fd3a5c7 after the merge with the nails PR (#1460).
- Lane B on 391e702a (trial merge onto dev e10712cb): 342 pass / 0 fail, warnings 381, validate_items 0 errors, join smoke with 0 slow lines.
- Lane B on 4fd3a5c7 (trial merge onto dev b1b0ae86): 325 pass / 0 fail, test_meteorites, test_copper_rocks, test_cell_reads pass; warnings 381; validate_items 0 errors; looks 341. Iron ore body look 3.4 us against copper 86 us.
- Not yet: Lane A pictures (/mnt/project-files/iron-meteorite/LANE_A_PICTURES.md).

**Acceptance:** walk a river near the spawn. Red-brown Iron ore stones lie along it and pick up by hand. The larger ones break to 2 or 3 Iron ore with a bronze pick and refuse a stone one. Dark pitted meteorites lie here and there on open ground, about 3 within 100 m. One breaks with a Stone Hammer into Iron chunks, and a recipe that asks for an Iron ingot takes an Iron chunk.

Not yet played.

## 130. Animals move and behave like the real species

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 21 Nov 2026: "put someone to work trying to make the animals move more natural. they shouldn't be teleporting around or running without moving their feet or legs. Agressive animals should be aggressive and passive animals should be passive etc. list each animal and look up how they should naturally behave in situations like, relaxing, eating, being approached by a human, being attacked etc. then find a way to work those findings into the animals ai."

**What was found:** the teleporting was fixed earlier (#1433, #1454: animals drawn on the server's timeline). Dave's game log showed in-place clip speeds measured far too low, because bones that never move were counted (lynx walk 0.26 m/s against 1.3), so with the play rate capped at 2 those animals glided. Big cats and hyenas had the generic small-carnivore temperament mix, with 15% "friendly" walking up to the player. No predator chased a player running away. Resting animals were sent as grazing, so they stood all day. Rabbits were all singles.

**Required outcome:** legs keep pace with the ground; each species reacts to people as the real animal does; animals lie down to rest; rabbits feed in small groups.

**As built:**
- PR #1464 (reviewed head 1547b033, merged to dev at ac479b9c, client only). The eased speed picks walk or run with margins. A measured clip speed is trusted only within 3x of models.json's walk_mps and run_mps. The play rate runs from 0.4 to 2.5. If a model has only one moving clip, that clip stands in for the other. docs/design/ANIMAL_GAIT.md.
- PR #1467 (reviewed head 00bb06a9, merged at 81cf9b65, server only). A per-species research table with sources is in docs/design/ANIMAL_BEHAVIOUR.md.
  - HB-1: temperament shares by species.
  - HB-2: a hunter that may attack charges a player who runs from it inside chase_m, with no warning first.
  - HB-3: aggressive hunters stalk a player they have noticed, but not into fire or torch light. This covers the bears, puma, lion, leopard, tiger and hyena.
- PR #1471 (reviewed head b9b4026d, merged at 9c252970, protocol 148). docs/design/ANIMAL_RESTING.md.
  - A grazer is sent lying (state 19) when it is resting, or for its own share of the time by its active chance. A deer herd by day is about 60% bedded and all are up at dusk.
  - The client plays the model's lying clip (never a lie-down, get-up or death clip), or folds the legs of the code-built bodies.
  - HB-4: rabbits come in loose groups of 2 to 4, and a bolting rabbit sets the others off.
  - Herd members are never made inside never_within_m of a player.
  - A rabbit in its burrow is not alarmed by a mate bolting outside.
  - The spyglass reads "lying down".

**Evidence:**
- An independent review passed on each head. #1471 needed two fixes: deer and rabbits never reached the old rest threshold, and test_animals' 60 m check measured herd drift instead of where animals appear.
- Lane B ran one trial merge of all three onto dev 853ff67a: 454 pass, 0 fail.
  - Warnings were 381 (none new), validate_items reported 0 errors, and looks were 341.
  - Stress cap: 150 animals with a tick average of 1.934 ms.
  - Join smoke: 35 s to the ground with 0 retries.
- Not yet: Lane A pictures (a deer herd by day lying, a code-built quad lying, goblins at dusk, foot speed).

**Acceptance:**
- A deer, lynx or rabbit walking or running moves its legs at the pace it covers ground, with no gliding.
- By day some deer lie bedded down and some graze; at dusk they are all up.
- Rabbits feed in small groups and bolt together.
- A tiger or bear that is not aggressive leaves a standing player alone, but charges at once if the player runs.
- An aggressive tiger or bear walks in on the player, then warns and charges, and stops at firelight.

Not yet played. Left for later: an animal at the edge of the nearest 30 sent to a player can vanish and reappear (the client reads a body leaving the list as a possible kill).

## 131. The goblin camp brings its own dry cave, 0.7 km south of the spawn

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 21 Nov 2026: "couldn't we just make a new cave for the goblin camp like it would be part of the goblin camp only place it that way we can make it a lot closer or put it anywhere we want to." And: "It could be a dry cave with no water source shallow, and it would just have to be placed anywhere near a river, and it doesn't even have to be near the head."

**What was found:** after entry 119 the camp sat at spring cave 3,4#8006, about 1.6 km from the spawn, because no nearer hill had a cave. The nearer hills about 1.2 km away have no cave, and the hill about 0.7 km south does not either.

**Required outcome:** a camp can bring its own shallow dry cave, placed by its data anywhere near a river; the Ragtooth camp uses one much closer to the spawn; nothing is left at the old cave; existing worlds get the cave cut into the hill after a restart.

**As built (PR #1456, reviewed head 019477ba, merged to dev at f5738dd7):**
- src/worldgen/runtime/camp_caves.gd: a camp row in data/creatures/goblin_tribes.json with a "dig" gets its own cave, worked out when the tile loads (never baked), like the abandoned mines.
  - It is an open cut into the hill until 2 m of rock stands over the roof, then a 2.2 x 2.4 m passage rising 1 in 100 so it drains out, then a 4 m room at the end.
  - Its cave kind is camp_cave: no spring or stream, and never a wild goblin band or an animal den.
- The Ragtooth camp's cave is 3,4#camp_ragtooth: mouth x 58264 z 72084 on the north face of the hill about 0.7 km south of the spawn, running 26 m in, with a brook about 95 m away. The fire, Small chest, two Log benches, Drying rack, Tanning rack, the five goblins and their chore points stand on 3 to 10 degree ground in front of it.
- TileTerrainData.CAMP_CAVES is gone; 3,4#8006 is a plain spring cave again (its own goblin band and wolf den by its id, as before 21 Nov).
- TERRAIN_VERSION 80; the starter cache was rebuilt for stamp 80_f1a421bfb9. Ground edits are kept.
- Provisional: GOBLIN-20 in docs/design/GOBLIN_CAMP.md (replaces GOBLIN-19); CD-4 in docs/design/CAVE_DENS_AND_MINES.md. Camps made automatically wherever goblins spawn are a later step.

**Evidence:**
- Independent review PASS on 5bbc6241 (twice), fbe96e30 and 019477ba.
- Lane B on 019477ba, trial-merged onto dev cc5bd0f0: 318 pass / 0 fail (the selector's whole plan, test_worldgen and test_bake_from_record included), test_starter_cache_stamp PASS, warnings 381 (none new), looks 341, validate_items 0 errors, join smoke 33 s to ground with 0 retries.
- Tile 3,4's abandoned mines are identical on dev and on the PR (print_tile_mines_3_4.gd: MINES 2 on both).
- Not yet: Lane A pictures of the camp, the mouth and the hill over the room.

**Acceptance:** walk about 0.7 km south from the spawn to the hill. The Ragtooth camp stands in front of a cave cut into its north face, with the goblins at their chores. The passage goes about 26 m in to a small dry room, and the hill above it shows no hole. Strike a goblin and they all run into the cave, staying in while you wait at the camp. Nothing is left at 3,4#8006.

Not yet played.

## 132. Game trails, animal routines and a simple snare for early food

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 22 Nov 2026: "Im thinking we need to add trapping for players to gather food early before they are skilled at hunting. I also love when the grass mats down when I walk through it. so Im wondering if we could add the idea of Game trails to the our game where animals might travel occassionally and we could set traps or snares." Then: plan animal routines (sleep, travel, eat and drink near water at certain times) from how others do it, and "the first snare should be a simple snare that uses 2 sticks and 3 twine", with his model Basic_Rabbit_Snare_80k.glb, "sized appropriately for catching rabbits".

**Required outcome:** animals keep daily routines and travel set paths between where they rest and where they feed; those paths show as matted grass; a snare set on one catches rabbits, including while the player is away; Dave's snare model, sized for a rabbit, costs 2 sticks and 3 twine.

**As built:**
- PR #1484 (merged to dev at 6ddb9ee5, protocol 149). Rabbit warrens and deer beds and feeding grounds, placed from the world seed; trails between them sent to clients and drawn as matted grass (runs 0.8 m, deer trails 1.2 m); rabbits out at dusk and home after dawn, deer feeding at night; snares on a run work best and catch while the owner is away; goal "Snare a rabbit".
- PR #1497 (merged at 924afa57). The set snare is Dave's model, cut from 81,898 to 4,994 triangles with its texture rebaked (tools/items/prepare_item_model.py), 0.5 m high, the noose 11 cm across and about 9 cm above the ground, posts 3 cm into the ground. The recipe was already 2 sticks and 3 twine by hand. The carried item keeps its parcel look.
- PR #1504 (merged at 82d484db). Animals keep to each day's real sunrise and sunset; moose and elk get beds and feeding grounds (moose by water when it can).
- Design: docs/design/ANIMAL_ROUTINES_TRAILS_TRAPPING.md (TR-1 to TR-8).

**Evidence:**
- Independent review PASS on each head (#1484 c1179f7e and its dev merges; #1497 e9d08a15 and 9ddac19e; #1504 a2e5306f).
- Lane B: #1484 206 pass / 0 fail and a join smoke with 0 ground waits; #1497 29 / 0, test_look_table under its 5,000 cap; #1504 79 / 0. Warnings 381 (0 new) on each.
- Lane A: a trail shows as a curving line of flattened grass about 0.8 m wide (2 of 4 spots; the other 2 were under a bush and on bare sand). The snare is Dave's model, sharp, with a shadow, the right size for a rabbit; one front and side picture after the 3 cm sink is still to come.

**Acceptance:** walk out from the spawn at dusk. Matted lines run between rabbit warrens; set a Simple snare across one and come back next morning to a rabbit some of the time. Deer, moose and elk walk wider trails between bed and feeding ground, out around sunset and back after sunrise.

Not yet played.

## 133. The plant grid does not line up with tilled soil

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Aimed at a tilled bed, the Plant grid now takes that bed's turn as well as its centre, so a turned garden's beds and the seed grid line up (before, the grid kept the hoe's own turn). Not yet played. Tester DungeonMaster, build 9257, 24 Nov 2026, [QA #8](https://github.com/DSul3791/DynastyALWL-QA/issues/8) ("planting interface doesn't match tilled soil"). The hoe's Plant preview should sit on the tilled beds it will sow.

## 134. A blast of static while the game loads

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Tester DungeonMaster, build 9257, [QA #8](https://github.com/DSul3791/DynastyALWL-QA/issues/8) ("game loading, shrieking noise sound, ocean surf?"); Dave, 24 Nov 2026: "the sound glitch is real. when you first load it has a 1 second blast of what sounds like old tv static". Cause: the two wind loops began playing during sound setup at 0 dB, about 40 dB over their real level, until the first sound update set it; the long first frames of a join filled that gap. Now they start silent, and the world's sound buses (wind, surf, nature, weather, footsteps and tools) stay silent until the player has landed, then fade in over 2 s (sound_stage loading, LOAD_BUSES). Menus and the heartbeat are never hushed. Not yet played.

## 135. Mud footsteps sound strange and far too loud

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Mud steps 6 dB quieter (data/sound/step_levels.json mud -10 to -16 dB, provisional QA-1); the sound itself is unchanged. Not yet played. Tester DungeonMaster, build 9257, [QA #8](https://github.com/DSul3791/DynastyALWL-QA/issues/8) ("mud sounds strange, way too loud").

## 136. Odd gear sounds while running

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** The cloth rustle that fibre, grass and woollen clothes add to every step is 10 dB quieter (gear_sounds.gd cloth -30 to -40 dB, provisional QA-2); it is a generated placeholder sound. Not yet played. Tester DungeonMaster, build 9257, [QA #8](https://github.com/DSul3791/DynastyALWL-QA/issues/8) ("really weird gear sounds when running").

## 138. Prompts to pick fruit and drink water do not say which key

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Tester DungeonMaster, build 9257, [QA #8](https://github.com/DSul3791/DynastyALWL-QA/issues/8) ("game says pick fruit, no indication what button it is"; "game says drink water, where? can't drink at ocean"). Dave, 25 Nov 2026: "if you look at a fruit tree or bush or anything in the game that has the ability to be used by pressing e it should say Press E to ... if you have inspect mode on." (R-HUD-PROMPTS.) Every E action the client offers now carries a prompt that names its key; `tools/check_dave_rules.py` fails a merge if one does not (45 found). The one gap was the work station prompt ("Press F to use the ..."), which now says "Press E or F". Prompts still show only in inspect mode. The sea half is entry 141 (too salty, find fresh water). Not yet played.

## 139. The till and plant grid goes behind the player; Plant shows squares, not dots

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave's play test, 24 Nov 2026: "the actual grid that goes down when you try to till soil or plant plants should put the bottom left corner of the grid at your crosshairs. right now it does a weird thing where it goes behind the player and you cant see where you are placing it. also it shouldnt give big squares for a grid when planting plants it should show dots exactly where each plant or seed will go and it should make the dots green for the spots you have enough seeds for but red for the later dots if you dont have enough seeds to fill them."

Now the grid's bottom left point sits at the crosshair (on the bed or metre cell under it) and the grid runs forward and to the right as the player sees it, whatever its turn (FarmRules.grid_from_corner; test_farm_prompt). The server measures a grid's reach to its nearest point, not its middle. Plant shows a small dot at each spot: green where the seeds in reach will go, red past them and where nothing can go. Not yet played.

## 140. Alt + arrows grow the hoe grid from its corner, to the right and forward

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 24 Nov 2026: "with planting grids you can use alt+arrows to adjust the grid sizes but it should be 0,0 at the bottom left and pressing altright or altforward increases the grid size". The corner at the crosshair stays put; Alt + Right / Left grows or shrinks the grid to the right, Alt + Up / Down forward, whichever of the grid's sides points that way as the player looks (FarmRules.across_is_right; test_farm_prompt). Not yet played.

## 141. Drinking from the ocean should say it is too salty

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 24 Nov 2026: "when you try to drink water from the ocean it should tell you that is too salty. try to find some fresh water." Before, the sea showed no drink prompt and E did nothing; the server said its salt line only where the world record had salt water rows, and otherwise "No water within reach." Now the sea shows "Sea water — Press E to drink", and E says "This water is too salty to drink. Try to find some fresh water." Sea water is never drunk: the server refuses it standing in the sea, or with only the sea in reach, record row or not (server_items _drink_water; test_drinking_water). Not yet played.

## 142. A crafting tool should count from the pack, not only in the hand

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 24 Nov 2026, at the Fishing spear (the card showed Any knife 1 / 1 and then "Short: any knife in your hand."): "won't let me make a fishing spear", then "no its not a bug. it wanted the knife in my hand", then "though we should remove that requirement if you have a knife in you inventory or on your hotbar it should count". Now every recipe that keeps a tool (knife, saw, chisel, needle, scraper, mortar and pestle) crafts while one, unbroken, is anywhere in the pack or on the hotbar; the craft's wear goes to the hotbar's one first, else the pack's (CraftStock.has_tool, server_items _hand_tool_ok and _craft_tool_slot; test_server_items). The "in your hand" line is gone; a missing tool says "needs any knife in your pack". Not yet played.

## 143. The Fibre shoulder bag should be a Fibre backpack

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Status: Implemented - fixed in dev.** Dave, 24 Nov 2026: "a fiber handbag does not make any sense in a game like this. especially since its a backpack of somesort. remove it or call it a FiberBackpack". The item is now Fibre - Backpack (same item id, so saves and recipes keep it), with its description and the docs changed to match. It is still worn in the Shoulder position, so it goes with one of the four backpacks on the Back (coordinator ruling, 24 Nov 2026); its placeholder model is the pack shape on the back. On the I screen the Back well shows it while no backpack is worn there (click opens it, drag it out to take it off; test_you_column); with a backpack worn, it is on the Tab screen's worn list. Not yet played.

## 144. A bear could be run down on foot, and roared all the time

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** Dave, play test of build 10587, 25 Nov 2026: "the bear really should be able to out run me. also a threatened bear should turn and fight back. first it should stand its ground and standup on its hind legs. then it should attack with its claws or mouth." "the bear roaring constantly in the woods is unrealistic." (quotes as in PR #1906, which names the build.) **Status: Implemented - fixed in dev** (PRs #1906, #1908, #1913, #1920; R-ANIMAL-BEAR, R-ANIMAL-BEAR-FOOD). Guarded by `tools/check_dave_rules.py` and `test_bear_threat`.

## 145. A snared animal should lie in the snare

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** Dave, 25 Nov 2026: "they should lay in the snare and if you press E on the snare with an animal in it you collect the animal and reset the snare". **Status: Implemented - fixed in dev** (PR #1902; R-HUNT-SNARE-CATCH).

## 146. The hunt goal said a rabbit when a bear was killed

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** Dave, QA #9, build 10587, 25 Nov 2026 (issue title "[Bug] Killed a bear bad text"). **Status: Implemented - fixed in dev** (PR #1905; QA #9 closed).

## 147. New players are not told the E, F and inspect keys

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** tester, QA #8, build 9257, 24 Nov 2026 ("game says pick fruit, no indication what button it is"); Dave, 25 Nov 2026: "there should be a pop up for first time players or new characters that says the basics". **Status: Implemented - fixed in dev** (PRs #1901, #1903; R-HUD-PROMPTS).

## 148. Animal sign glowed from Tracking 10, the ruling says 25

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** rule check (`tools/check_dave_rules.py`, R-HUNT-GLOW), 25 Nov 2026. Dave, 23 Nov 2026: "you will start seeing some animal signs glowing at a close distance say 10 meters even further at higher levels." **Status: Implemented - fixed in dev** (PR #1923).

## 149. The inventory character should face you and turn with the mouse

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** tester list, Dave's pick, 25 Nov 2026: "the character int he inventory should face forward on opening inventory and you should be able to crab and rotate the doll with the mouse." **Status: Implemented - fixed in dev.** The figure on the I screen faces the player every time the screen opens; holding the left mouse button on it and dragging sideways turns it (you_column.gd; test_you_column). Not yet played; the facing has not been seen on screen.

## 150. A tree falling used a made-up crash sound

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** tester list, Dave's pick, 25 Nov 2026: "included a tree falling sound from Pixabay.com royalty free etc etc". **Status: Implemented - fixed in dev.** Dave's recording is now the crash when a felled tree hits the ground (recorded/trees/tree_crash_0.ogg; credits row in assets/audio/CREDITS.csv; notes in assets/audio/README.md). It plays from the tree (directional) like before. Not yet played.

## 151. The witness tree's whole canopy glows violet at night

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** Dave, his own play, 25 Nov 2026: "I have noticed these trees at night and its not just the veins its the entire canopy is glowing violet. which is not per the design." (R-FLORA-WITNESS-GLOW.) **Status: Implemented - fixed in dev.** Two causes: the leaf shader lit every leaf at 60 to 100% of the glow, not only the veins, and each grown witness tree hung a violet light in its crown (45% of its height, reaching 60% of it) that lit the whole canopy from inside. Now only the violet vein lines in the leaf texture glow (flora_view.gd FOLIAGE_SHADER vein_mask), and the tree sends no light (data/tables/flora.json). The everember was checked: its glow is already only in its bark veins, and its light stays at 2 m to light the ground. Guarded by `tools/check_dave_rules.py`. Merged in PR #1929; Lane A's night picture then showed the crown as a pale lavender fern mesh, not Dave's picture (`art/references/witness_tree_dave_2026-11-25.jpg`, 25 Nov 2026: "this is how I was envisioning the tree"). The follow-up repaints the leaf card with 48 big leaves instead of 170 small ones, each with one midrib and four pairs of bold side veins; the veins are barely seen by day, and a separate glow mask (`assets/trees/leaf_witness_veins.png`) makes only those lines glow violet at night, near white at their centres, on dark leaves. Merged in PR #1931; on its Lane A pictures the veins read near white, the leaves at night as thin frond skeletons and by day near black with purple lines. The tuning pass makes the lines saturated violet with only a thin paler core, gives each leaf a faint dark-violet blade inside a dark rim so it reads as a broad leaf at night, turns the vein glow down to almost nothing by day, and makes the leaves a normal dark green. PR #1932 (merged) got the day look right; at night the veins were still pale and the herringbone busy, and at 60 m the crown read as a purple speckled mass. The next pass: three pairs of bolder side veins, a stronger violet, a fainter blade fill (5), and the glow fading to a third where the lines are finer than a pixel, so a far crown stays dark with flecks. Its Lane A pictures still missed (thick lavender lines on small overlapping leaves), so the tuning is now done by numbers: `tools/score_witness_night.py` measures a night picture against Dave's (lit share of the crown 27.7% vs 15.6%, vein hue 254 vs 269 degrees, line centres 0.65 vs 0.93 bright, 67 leaves across the crown vs 35). Pass 4: four big leaves a card with thin veins. Pass 5 (four thin side vein pairs, a near-white core that reaches the screen, glow 0.6, 0.04, 1.0) scored lit 12.8% vs 15.6%, hue 263 vs 269, vein colour 0.33/0.52 vs 0.32/0.53; Dave, shown its night picture, 26 Nov 2026: "witness tree looks great". Not yet played.

## 152. A running animal's call stayed where it started

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** Dave, play test of build 10587 on the live server, 25 Nov 2026: "I was hunting down a bear on the current test server and I noticed his growl or sounds were coming from where he use to be when the sound started but not where the bear was as he was running." "I ran right past the growling while I could see the bear way out infront of me". **Status: Implemented - fixed in dev.** Every animal call (an alert, a bolt, a warning, a charge, the attacker's snarl, a camp goblin's chitter and hiss) was a sound left at the spot where the animal was when it started. Now it follows the animal's drawn body for the whole call (creature_sounds.gd call_at `follow`, _process), and stays where the body was last if the body goes. Not changed: a bird's wing burst and a crow's alarm as it takes off (a second or so, at the take-off spot), and idle calls round the player with no body. Not yet played.

## 153. Players see almost no animals

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** tester, QA #12, build 10587, 25 Nov 2026 ("last build had quite a few animals ... signs of rabbits but no rabbits"); Dave on the live server, 25 Nov 2026: "I don't see any animals but I did find two large ducks or geese waddling around and they are refusing to fly away." **Status: Implemented - fixed in dev.** Dave's game log shows bodies built for 14 kinds, so animals reached his game. The client now never holds a kind undrawn for its model files longer than 8 s, and logs every 30 s what it received and drew (animal_view.gd _waited_out, _report). Lane A's walking run (26 Nov 2026) found the cause: every row sent was drawn, at ground height, but only animals within 120 m were sent while the server keeps them out to 250 m and makes most new ones 150 to 250 m off; within 120 m the nearest was mostly a songbird, goose or pheasant (13 of 19), and by day about 60% of deer lie bedded (real behaviour, kept). Dave, 26 Nov 2026 (R-ANIMAL-SEEN-FAR): "Let's try 200 m." Big game (deer, elk, moose, bears, boar, pronghorn, horses) is now sent out to 200 m (animals.json big_game_send_m, server_animals rows_near); every other kind stays at 120 m. Geese fly since entry 161. Not yet played.

## 154. A killed animal's body is only called "Carcass"

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** Dave, his own play on the live server (build 10587), 25 Nov 2026: "I just ran something down and killed it but it just say Carcass it should say Dead WhateverAnimalItwas" (R-HUNT-DEAD-NAME). **Status: Implemented - fixed in dev.** The look name in inspection mode came from the item row ("Carcass") and was the same for every animal; the E prompts used the raw kind id ("Cut the black_bear with a knife"). Now the body is named for the animal everywhere the player sees it: the look name "Dead deer", "Dead black bear"; the knife prompt "Cut the dead deer with a knife"; a snare's "Press E to collect the dead rabbit and reset the snare" and a whole catch on the ground "Press E to pick up the dead rabbit" (`carcass_look.gd` dead_name, from each species' name in `data/animals/animals.json`; the duck row gains "one": "Duck"). A kind with no name in animals.json reads its id ("Dead hare"), and none at all is a "Dead animal"; never a bare "Carcass". Guarded by `test_carcass_look`, `test_trap_collect_prompt` and `tools/check_dave_rules.py`. Not yet played.

## 155. Passing out: the body keeps going, and loud footsteps play on waking

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** Dave, [QA #19](https://github.com/DSul3791/DynastyALWL-QA/issues/19), build 10587, 25 Nov 2026: "When a person has over exerted to the point the game starts the passing out process they must stop whatever activity they are doing right then because they no longer have control of their body. they cant keep running they must stop and fall down. if they are working or fighting they must stop the second the game determines its time to pass out. also when you wake up right now it seems to have a sound buffer full of loud footsteps. this shouldn't be. no strange sounds just waking up and you can stand up when the fainting is over." (R-CORE-PASS-OUT.) **Status: Implemented - fixed in dev.** Cause: past the faint line the blackout built over up to 14 s (server_items.gd, strain "black") while the player could still run, work and fight; control was only taken at full black. Now the moment strain crosses the line the server drops the player to lying, refuses a stance and counts no effort, and the black climbs to full in at most 2.5 s (exertion.json blackout.fall_s) whatever strain does; the client is told (strain stance bit 16) and takes away movement, jumping, tool swings (one under way never lands), a drawn bow, E and every key press until the faint is over (inventory_view body_out). Waking: no footsteps play while passing out, fainted or waking, and a faint wakes calm, strain 0.6 instead of 1.1 (no chest heaves, no over-exerted slow-down after) and the heart at 90 instead of 140; which sound Dave heard as footsteps is not certain (the racing heart and heaves are the likeliest). Walking off stands the player up, as before. Not yet played.

## 156. The first goals do not say where stones come from

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** tester, [QA #16](https://github.com/DSul3791/DynastyALWL-QA/issues/16), build 10587, 25 Nov 2026: "How to get stones? Mine pumpkin sized rock with an axe?" **Status: Implemented - fixed in dev.** The Stone - Axe goal now says "Stones lie loose on the ground (most on slopes) and sticks under the trees: press E to pick them up." Loose stones and sticks lie on the ground everywhere (more on slopes and round the spawn), and a Stone - Hammer breaks stones off boulders, but the Stone - Axe goal, the first that needs a stone, says neither. The same report's "quest guide says straw bed, only thatch bed in queue" is a naming point: the pack's craft list has the Thatch - Bed and the Straw - Bed is on the hammer's build list, which shows names item first (Bed - Straw, under Furniture); the bed goal and hint now say to hold the hammer, press R and type straw in the search box, and the goal gives the cost.

## 160. The animal sign sound is intrusive and always plays

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** Dave, [QA #20](https://github.com/DSul3791/DynastyALWL-QA/issues/20), build 10587, 25 Nov 2026: "I think the sounds to indicate animal signs is intrusive and needs to be much more subtle but also it shouldn't always sound. maybe only when we have a hunting weapon in our hand or a snare or trap maybe." (R-HUNT-SIGN-SOUND.) **Status: Implemented - fixed in dev.** The sign sound is 12 dB quieter (batch3_slots.json sign_spot play_db) and plays only with a spear, javelin, bow, crossbow, sling, club, snare or bird trap in either hand (trail_signs.json sound_with; not the fishing spear or fish trap). The glow and the Tracking XP are unchanged. Not yet played.

## 161. Geese waddle around and never fly away

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** Dave, his own play on the live server (build 10587), 25 Nov 2026: "I don't see any animals but I did find two large ducks or geese waddling around and they are refusing to fly away." **Status: Implemented - fixed in dev.** The goose was a walking herd kind with no flight row ("it does not fly in this version"). Now it has one (`data/animals/animals.json` goose "flight", the new wary kind in `src/stream/server_flight.gd`): a startled goose stares and honks first like any animal, then takes off and flies 150 to 400 m at 16 m/s, climbing 8 to 15 m, and glides the last third down. Where it comes down on water it lands on the surface, and no bird's flight dips under a lake's surface any more. Its wings are heard as it rises. The client plays the goose model's own FlyFlapping and FlyGliding clips (`data/animals/models.json`; `animal_view.gd` AIR_STATES gains gliding, 17). Guarded by `test_bird_flight` and `test_world_sound_gaps`. Not yet played.

## 162. A short freeze the first time a sleeved garment is worn

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** test, Lane A pictures of PR #1951 (QA #15 follow-up), 26 Nov 2026: "worn shell: padded made in 36 ms", up to 49 ms; tunic 36 to 37 ms, on the main thread the first time each garment's fitted cloth layer was made. **Status: Fixed in dev.** The layers (`src/client/worn_shell.gd`) are now made on a worker thread, for all three sleeved garments at once, started as soon as the first body is made (`dynasty_body.gd` setup) and again when a body first wears the shared shaped mesh of the width sliders; each garment's mesh is then built the first time it is worn. A garment worn before its worker is done hangs its layer at once without a mesh, and the body puts the mesh on a frame or a few later. Guarded by `test_dynasty_worn`. Not yet played.

## 163. The feet slide walking sideways or on a diagonal

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** offline measure of Dave's body (QA #15 follow-up, Dave's basics: smooth movement, no sliding), 26 Nov 2026. Dave's body has one forward gait and four crouched walks but no sideways or diagonal walk standing up, so walking sideways (A or D) at 3.2 m/s the forward clip's planted feet slid 62 cm along the ground at every step, 43 to 45 cm on a diagonal, and 23 to 24 cm crouch-walking on a diagonal (each foot over the quarter of the stride it is most still; walking forward or back it is 8 to 10 cm, the clip's own heel roll; numbers and script in project files foot-slide/). **Status: Implemented - fixed in dev** (the leg turn, in dev by #1961; the run below is fixed in dev). The legs and hips turn toward the travel (at most 80 degrees standing, 60 crouched) and the three spine bones turn back by a third each, so the chest, head, arms and held things stay on the look; the turn eases in and out at 5 radians a second (`src/client/character/dynasty_leg_turn.gd`, `avatar_driver.gd leg_turn`). Every client works it out from the body's own velocity, so other players see the same. Offline after: 16 to 18 cm sideways (the turn stops at 80 degrees), 8 to 12 cm on a diagonal, 3 to 6 cm crouched. The run (26 Nov, R-MOVE-RUN-FEET, Dave: "yes make it correct according to playtesting not according my old rules"): at 9 m/s the run clip had kept its 6 m/s stride and its feet slid 45 cm a step; it now plays 1.5 times as fast, about 5.3 steps a second of 1.7 m, so the planted foot slides 19 to 20 cm (the clip's own least, as at 6 m/s), and the footsteps and the camera bob follow those steps (Fixed in dev). Turning on the spot (in dev by #1961 follow-ups, decf961e): the body turned with the mouse and the feet swung round with it, 40 to 50 cm a quarter turn. Standing or crouching still, the feet now stay planted while the chest turns to the look (`dynasty_leg_turn.gd _plant`); once the shoulders are 40 degrees past the feet, the feet step round, the turned-side foot first and then the other, each lifted about 7 cm by the thigh and knee, until they are under the body again (40 degrees in about 0.4 s). A spin faster than the feet can step drags them past 75 degrees. Other players' footsteps take the run step from the pace the run clip starts at, 5 m/s (it was 6), and the player's own from the pace instead of the Shift key, so the steps follow the feet when a runner speeds up, slows or is held back. Not yet played.

## 164. A held spear lies across the forearm, not in the closed hand

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** Lane A stills of PR #1961 (move_jog_side_spear_y180.png in the project files), 26 Nov 2026, coordinator: "the spear at y180 looks short and the hand not closed round it"; on the retake "the spear lies across the forearm rather than in the fingers". **Status: Implemented - fixed in dev* (in dev by #1968)* The still tool was the odd one out: `tools/body_pose_shot.gd --hold=spear` placed the spear once, in setup, where `player_view.gd aim_spear` does nothing (the body is not in the tree yet), and never again, so the spear kept the mount's knife grip along the fingers and lay across the forearm. In the game another player's spear is aimed after the pose every frame (`player_view.gd` `_process`: aim_spear after `player.advance`), through the fist and pointing ahead along the facing; `test_remote_players` checks that on every body (the spear points ahead, its middle within reach of the hand, and still so after the hand swings). The tool now aims the spear every frame after the pose, as the game does. Pictures to confirm.

## 165. After an update the pack is empty and nothing says why

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** tester, [QA #13](https://github.com/DSul3791/DynastyALWL-QA/issues/13), build 10587, 25 Nov 2026: "no inventory or equipment upon loading / had many tools and supplies when logged out, logged in today, completely empty / because of update?" **Status: Implemented - fixed in dev.** Each new build is a clean install and a fresh world (R-RELEASE-CLEAN), but the character's look lives on the player's computer and carries over, so a returning tester lands in the new world with an empty pack, while the download page and the game's "install the new version" message still said the character was kept on the server. Those words now say a new build is a new world and everyone starts again with an empty pack, and on a release server a returning character gets a one-time card the first time it joins a new build: "Build N is a new world. Each new play-test build starts the world fresh: what you carried, built and stored before is gone, so everyone begins again." (welcome_card.gd; test_welcome_card.gd). Not yet played.

## 166. Donkey and cow float a little above the ground; white specks on the donkey

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** Lane A picture pr1959_donkey_cow.png (PR #1959 pictures), 26 Nov 2026: the donkey's hooves stood well above the ground, the cow's rear hooves a little, and the donkey's body showed white specks. **Status: Fixed in dev.** Every model was set on the ground by its rest-pose bone box grown by 6% of its longest side, which lifted most animals by about 5% of their length (the donkey 10 cm, the moose 18 cm, the mammoth 33 cm). Each look in `data/animals/models.json` now carries its own `ground_m`, measured by `tools/ground_check.gd` (the game's own model build, the hooves and paws posed on the CPU at rest and through the graze, alert and walk clips), and a standing clip that stands higher or lower than the rest carries a `ground_clips` lift that the rig eases to (`src/client/animal_view.gd`; never a walk, whose lowest point over the stride is one toe's dip: lifting for it floated the cow's walk, Lane A pr1967_walk_a). The calf (the cow's young model) is measured on its own and carries its own ground_m (-0.064). `tools/ground_offsets.py` writes both from a ground check report. The donkey's body texture is drawn opaque: its alpha is a gloss map, which the cut-out drew as holes. Guarded by `test_animal_model_load`. Not yet played.

## 167. A bear that calmed down after a warning was logged as stuck

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** robot run 7 near the starting camp (Lane B, dev 06dcea078), 26 Nov 2026: a black bear was logged "stuck, nothing ahead" twice, each time just after it had warned the robot. **Status: Fixed in dev.** When a warning or a charge ended (`server_big_game.gd` `_calm`), the animal went back to grazing but kept the charge's old target 6 to 10 m off, so the robot audit read a grazing animal as one stuck short of where it was going. It now grazes with its target where it stands, as after a stare. Nothing it does changes: it never walked to that old target. Guarded by `test_big_game`. Not yet played.

## 168. No rabbit near the starting camp by day

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** robot goals run near the starting camp (Lane B, dev 75e6b8b8a), 26 Nov 2026: by day no rabbit or deer came within 120 m; the rabbits stood 177 to 236 m off (study in project files, animal-gaps/START_CAMP_GAME_2026-11-26.md). **Status: Fixed in dev.** Rabbits come out of their own warrens (`data/animals/ranges.json`), and the out-of-sight rule skipped a warren nearer than spawn_min_m (150 m) 60% of the times, so a player's quota filled from the far ring first. A rabbit group at home in its warren now comes up there however near the player it is (still never within never_within_m, 60 m): one that near starts down its hole and comes up when its hide_s is over, as after any dash to its burrow, so nothing appears in the open as the player looks (`server_animals.gd` `_place_spawn`; coordinator 26 Nov 2026, option A of the study). Guarded by `test_animal_trips`. Not yet played.

## 169. A far player's spear sticks out of the body

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** Dave, play test on build 9257, 23 Nov 2026: "Im not sure why but Slayers spear looked like it was just floating in the air almost sticking out of his chest." The near case was fixed on 23 Nov (another player's spear is aimed along the facing every frame, `player_view.gd aim_spear`), and the bug 164 picture turned out to be the picture tool; the movement thread's reviewer found the gap that fits this note. **Status: Implemented - fixed in dev.** A body past `QUARTER_M` is not animated, so its spear was not aimed again when the hand went to the resting pose: a player walking off past that distance with a spear, a player first drawn far off (the spear was aimed on the bind pose), or one who lay down or sat far off kept the spear where it sat on the old hand, turned with the hand, through the body. Now the spear is aimed again each time a far body's pose is set. Other held items follow the hand and were not affected. Test: `test_remote_players.gd _check_far_spear`. Not yet played.

## 170. Tigers, lions, wildebeest and alligators near a temperate starting camp

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** robot goals runs near the starting camp (Lane B, dev 75e6b8b8a and 06dcea078), 26 Nov 2026: tiger, lion, wildebeest, guineafowl, pronghorn and alligator lines within reach of the camp on temperate ground (study in project files, animal-gaps/START_CAMP_GAME_2026-11-26.md, sections 2 and 3). **Status: Fixed in dev.** The batch 4 "add every animal we own" rows gave warm-climate kinds temperate, forest and marsh weights. Lion, tiger, leopard, wildebeest, hyena, warthog, elephant, camel, guineafowl, honey badger, kangaroo and alligator now live only in savanna, dry scrub, desert, tropical forest or mangrove; pronghorn keeps the prairie (temperate grassland, dry scrub, heath) and loses savanna. Every kind stays in the game (`data/animals/animals.json` biomes, each with a biomes_note; coordinator 26 Nov 2026, following Dave's "only explicit rules are rules" and "behave like the real animal"). Puma and brown bear are unchanged. Guarded by `test_animal_spawn_wiring` (no warm kind in a cold or temperate biome). Not yet played.

## 171. Animal rows sent over the network packet limit, so whole batches are lost more often

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** test, the lane servers' logs (Lane A and Lane B goals runs, coldplay, way-in), 26 Nov 2026: "WARNING: Sending 1507 bytes unreliably which is above the MTU (1392), this will result in higher packet loss", every time from the animal rows (terrain_server.gd _send_npcs). **Status: Implemented - fixed in dev.** Over the MTU ENet splits a packet into fragments, and an unreliable packet that misses any fragment is lost whole; a lost batch is an animal that stands and then jumps. A full batch of 30 animals is about 2.5 KB. Now a batch over 1200 bytes goes in parts that each fit one packet (src/shared/row_parts.gd, protocol 171), and the client takes away an animal missing from the rows only once every part of its batch came, so one lost part never makes animals vanish. The players rows (packed arrays, about 1.1 KB at 31 players) fit and are unchanged. Old clients cannot join a new server (protocol 171). Not yet played.

## 172. Drinking, crafting and building tests fail on a loaded test machine

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** test, Lane A (Dave's PC, 4 jobs at once), 26 Nov 2026, on two unrelated PR heads (#1968, #1970): test_first_hour "a drink at the water's edge fills the thirst bar", "fibre is twisted into twine", "a lean-to and a chest stand in camp"; test_server_items "with no drink for two days the body is parched", "no water within reach: no drink, refusal cue" and the other drink lines. Run alone, both passed. **Status: Implemented - fixed in dev.** Cause: the server takes a game it has not heard from for 15 s of real time out of the world (server_items.gd ABSENT_MS, a dropped line), and tick checked that in every test too. These tests report a position once and then drive the clock by hand; on a loaded machine more than 15 s of real time went by, the player was parked, and its drinks, crafts and builds were refused. Not a game fault: a playing game reports its spot several times a second. Now only the game's server checks it as it ticks (server_items.gd park_quiet_players, set by terrain_server.gd); the absence tests call the check themselves. test_server_items shows the failure with it on and none with it off. Test-only effect, nothing to play.

## 173. A bear surprised up close could bluff or run by its temperament; a cub had no rule to run

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** robot goals run near the starting camp (Lane B), 26 Nov 2026: a black bear hurt the robot at 2.2 m, and whether that was right was asked (study in project files, animal-gaps/START_CAMP_GAME_2026-11-26.md, section 3). Up close, a bear's answer depended on its temperament (a shy one might bluff or run) and a cub had no rule of its own. Dave, 26 Nov 2026: "that close it should turn rear on its hind legs growl and fight" and "if its a baby it should run". **Status: Fixed in dev.** An adult bear surprised within defend.close_fight_m (3 m), grazing, walking or bedded when it first knows the player is there, now turns, rears up (state 10's clip), growls and presses home whatever its temperament, with no bluff; not into a fire's light. One that saw the player coming (staring) or is already fleeing bolts as before; run down or hurt close by it still fights (trapped_fights). Lane A pictures at 96ec6be0 showed two look faults the warning hit: the darker brown bear look (bear_2) has no clip that stands on its hind legs (its warn clip is a low crouch), and the other brown bear look played its graze in the jaw-pop, because a look's clips replace the row's and it left role 16 out. The bear_2 look is no longer drawn and every bear look names its rear and jaw-pop (`models.json`; `test_animal_close_blows`). A cub, with its mother or orphaned, runs from a player within young.close_run_m (3 m) to run_till_m (20 m) (`server_animals.gd`; `animals.json` bear and black_bear; R-ANIMAL-BEAR, a suggestion; coordinator's reading of "surprised", 26 Nov 2026). Guarded by `test_bear_threat` checks 8, 13 and 14. Not yet played. Not visually checked.

## 174. Other players and animals jump, rush and stand still on uneven frames

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** test, test_remote_players on Lane A (Dave's PC, C:\DynastyLane), 26 Nov 2026: it failed on plain dev alone, 3 runs in 3 and 2 in 3: "no jump on a lossy, late link: the most drawn in one frame 0.200 m (0.135 m allowed at 60 fps)", "no rush ... 4.6 m/s over 50 ms for a 3 m/s walk"; with --fixed-fps 60 the jumps went but "walking plays a gait clip (idle)" failed every time; Lane B (Linux) passed 3 in 3. Dave's rule is no sliding or teleporting, and a slow machine's uneven frames are what a tester sees. **Status: Implemented - fixed in dev** (other players in dev by #1992, the animals by #1997). Cause: `player_view.gd` drew each other player on the ticks clock (where along its sent points it is now) but eased it, read its walking speed and counted its footsteps by the engine's frame delta; on uneven frames the two differ, so a body was eased on by more than its real frame allowed (a jump, then a rush), and when the delta was longer than the real frame its path speed read low and the walk played idle. The view now steps all of those by the ticks clock's own step (at most STALL_S). test_remote_players `_check_frame_clock` steps the view with a 60 fps delta on 2 ms real frames: the walk must read about 3 m/s, play a gait clip, walk its metres and step by them; the lossy-link check now prints the worst frame's own times and how many frames' delta was off the real frame. Animals (`animal_view.gd _process_body`) were drawn the same way and now step their feet (MotionBuffer.follow), easing, facing, speed, gait and leg lerps by the same clock step; test_animal_frame_clock steps the animal view the same way (a 0.05 s delta on uneven real frames of 2 to 30 ms, a deer walking 3 m/s, rows never late): it must walk its metres, its legs must read about 3 m/s, no frame may jump and its footsteps must follow. Not yet played.

## 176. The stone axe is drawn 1.6 times its real size

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** the picture checker's held-item sweep (held_stone_axe_*.png in the project files), 26 Nov 2026: "the head is stacked grey blocks as tall as the thigh, the handle nearly body-length". **Status: Fixed in dev.** Cause: `data/items/looks.json` gave `stone_axe` size 1.6 on 22 Oct 2026, when the axe was a small placeholder ("bigger axe head and axe"); on 25 Oct the axe was remodelled at real size (`basic_look.gd` "axe": a 50 cm haft, a wedge 15 cm out with an 11.5 cm edge), and the 1.6 stayed on top of it, so the axe on the ground, in the player's own hand and in other players' hands was an 88 cm haft with a 24 cm head. Size 1.1 now (in `tools/gen_looks.py` too): a 60 cm haft and a 16 cm head, inside the range of real hafted stone axes. The metal axes (iron, steel, battle and great axes) keep their sizes; they were not in the report. Not yet played.

## 175. Fish signs: the first pass after a new game day works out every school at once

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** test, Lane B serial lane, 26 Nov 2026: test_fish_signs failed once and passed on retry; the coordinator: "looks like a real slow spot". **Status: Implemented - fixed in dev.** Cause: the fish schools are kept per cell, game day and season, and working one out takes up to 18 water reads. A new game day comes every real hour, so on the first pass after it every cell round every player was worked out in one go, a long server frame each hour (server_fish_signs.gd _schools_near). Now a pass works out new cells only within a time budget (fish_schools.json signs "new_cells_usec": 4000), the players' own cells first and always at least one, and the rest on the following passes. A full day's cache first drops the other days' entries (server_fish.gd). test_fish_signs times the steady pass for 20 players and checks that a new day is spread over passes and still ends with every cell. Nothing to see in play, beyond no hitch on the hour.

## 178. Bedded-down deer, moose, bighorn and others lie like dead animals; a warthog that lies down walks on the spot

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** picture sweep (creature check strips, Lane A, dev bf18c7c0), 26 Nov 2026: the bighorn and young bighorn lie on their backs with legs in the air; the deer and moose lie flat on their sides with their heads on the ground; the warthog's lie draws it walking with its tail up (132% of its standing height). **Status: Fixed in dev.** The lie role (19) found its clip by name, and in this model pack (WalkSlowWounded2Lying) LyingBreathing, Lying_Breathing and Lying are where the wounded lie ends. Deer (its WildMesh look), moose, bighorn, mountain goat, buffalo, warthog, hyena and wildebeest now bed down in Sitting_Breathing, the bedded breathing loop (`data/animals/models.json`, a lie_note on each row). Guarded by `test_animal_model_load` (every look of that pack names a healthy lie). Not yet played.

## 179. The running mink hangs a body's height above the ground

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** picture sweep (creature check strip, Lane A, dev bf18c7c0), 26 Nov 2026: the run panel shows the whole mink about a body's height off the ground. **Status: Fixed in dev.** The file has no looping run; the run was looped from the start-sprint clip (startsprint_fwd_01, 0.183 to 0.483 s), which is a leap, so at 5 m/s it would glide in hops. The run is now the row's hand-made bound (gait run, built from its own bones); the walk stays the looped start-trot (`data/animals/models.json` mink). Not yet played.

## 180. The bow stands between the eye and the crosshair while aiming

**Closed 26 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again.

**Found by:** Dave in play, 26 Nov 2026: "the actual bow is being held directly between my eyeline and the crosshairs which is not how a bow is held. expected the bow should be slightly to the right of the crosshairs so the player can actually see the target they are aiming at." **Status: Fixed in dev.** Cause: the first-person bow pose (`ragdoll_body.gd` bow_draw, `held_item.gd _pose_bow`) was solved with the bow's plane through the eye, the left hand 2 cm left of it and 10 cm below, so the upper limb, canted 10 degrees to the right, crossed the crosshair's height right on it. Now, with the bow in hand (idle, drawing and drawn), the first-person arms sit `BOW_SIGHT_RIGHT_M` (6 cm) to the right of the eye (`held_item.gd _place_arms`); the bow, the string hand and the nocked arrow follow the hands, so the limb passes about 8.5 degrees right of the crosshair. The nocked arrow still lies parallel to the view, now about 5 cm right of the eye line, so on screen it runs in toward the crosshair rather than lying on it; to check on the pictures. Unchanged: a loosed arrow leaves from the eye along the crosshair (aim, sway and arrow flight). Other players' view of the bow (`player_view.gd`, `dynasty_body.gd`) is not touched. Guarded by `test_bow_hold` (the hands in the moved plane; the limb 6 to 12 degrees right of the crosshair). Not yet played. Not visually checked.

## 159. Lying down always looks like sleeping; there is no crawl

**Found by:** Dave, [QA #10](https://github.com/DSul3791/DynastyALWL-QA/issues/10), build 10587, 25 Nov 2026 (issue title "[Bug] crouching and crawling"): "right now when you lay down its always like you are sleeping. that should only be when you are lying on a bed or when you hold Z to go to sleep. otherwise you should first drop like you are being stealthy and crawling. Crouching and Crawling should drastically reduce your visibility and sound that you make." (R-PLAYER-CRAWL.) **Status: Fixed in dev** (PR #1939). Z off a bed now drops you flat on your belly on the ground (the rig's Dead, last frame, lowered 9.4 cm; Lane A's first picture of a held Crawl_Backward floated with the arms raised) and the movement keys crawl at 0.4 m/s on hands and knees (one stride of the rig's Crawl_and_Look_Back, retimed so the hands stay planted; Crawl_Backward itself slides, `tools/clip_slide.py`). The sleep pose is kept for lying on a bed, asleep (Z held 3 s) and fainted or collapsed, for you and for other players. Space, C, X or tapping Z gets you up from a crawl. Animals sense a crouching player as if 0.4 of the distance away (was 0.6) and a crawling or lying one 0.25 (was 0.5), look for a crawler 0.6 m off the ground so a small rise hides them, and hear a crawler in brush a quarter as much as a walker; loud work is still heard. Crawling is work like walking, not rest. Numbers are the coordinator's picks for Dave. Dave's files have no low or belly crawl; told so, Dave (26 Nov): "use those", so the hands-and-feet crawl stays (`tools/clip_slide.py` measures its planted feet moving 10 to 28 cm a stride). Not yet played.

## 182. Ten items show the grey hammer placeholder when held

**Found by:** the picture checker's held-item sweep, 26 Nov 2026: bone club, roasting spit, clay griddle, light and heavy crossbow, iron grill grate, sewing needle (drawn mallet-sized), sling, stone wedge, whetstone each held as "a grey box on a stick". **Status: Fixed by PR #2015.** Cause: each has a real look in `data/items/looks.json`, but the held drawing only used looks whose shape has a hand turn in `HELD_LOOK_TURN`, and fell back to the stick-and-box stand-in for the rest. Now a tool or weapon with a real look (not the grey placeholder chunk) and no turn of its own is held as that look, laid along the hand (`held_item.gd holds_plain_look`, `PLAIN_HELD_TURN`), in the player's own hand and in other players' (`player_view.gd`; not a spear-class item, whose mesh must point ahead). Containers keep their own models. The clay griddle and stone wedge are retired items, so only eight of the ten can be held in play. Guarded by `test_tool_looks` (nine of the items, not the retired wedge, each mesh longest along the axis laid along the hand, no longer than `HELD_LOOK_MAX_M`; a bucket and a pot are not laid along the hand). Not yet played. Not visually checked.

**Closed when PR #2015 merges in dev with its gate passed** (R-TEAM-CLOSE-FIXED); it reopens only if Dave or a tester reports it again.

## 183. Metal sickle blades show a row of white specks

**Found by:** the picture checker's held-item sweep, 26 Nov 2026 (bronze, copper and iron sickle): "regular white specks along the blade". **Status: Fixed by PR #2015.** Cause: `basic_look.gd` "sickle" drew the plain sickle's pale flint teeth on every tier, so a cast or forged blade carried a row of pale boxes. The teeth are now drawn on the plain sickle only. Guarded by `test_tool_looks` (each metal sickle has fewer vertices than the plain one). Not yet played. Not visually checked.

**Closed when PR #2015 merges in dev with its gate passed** (R-TEAM-CLOSE-FIXED); it reopens only if Dave or a tester reports it again.

## 184. Killed animals turn into a hand-built low-poly body

**Closed 27 Nov 2026** (R-TEAM-CLOSE-FIXED): the fix is merged in dev with its gate passed; it reopens only if Dave or a tester reports it again. Dave watched the Lane A test run: "I just saw the test of the dead animals they look good enough. Im happy".

**Found by:** Dave in play, 26 Nov 2026: "animals have nice models but when they die they fall over and become these strange low poly homemade models. I think each model should have a die or death action. check them and if they dont lets find a way to just make the model fall over and die. they currently look terrible". **Status: Fixed in dev (PR #2017), not yet played.** Cause: a kill puts a carcass row on the ground, drawn by `carcass_look.gd` (an ellipsoid with stick legs, 300-390 triangles); the real model played its death clip for at most 2 s and was then freed. Now the falling model itself becomes the dead body: the carcass row takes that very node where it lies (`animal_view.gd dead_body`, from `inventory_view.gd _make_carcass`), so nothing is swapped. A look with a death clip (bears, wolf, fox, elk, pronghorn, beaver, chamois, rat, cow, chickens, cat, leopard, tiger, rhino, elephant, camel, 4 of 7 deer looks) plays it and keeps its last pose; a look without one (moose, boar, rabbit, horse, lion and the rest) stops in the pose it died in and tips onto its side over 0.7 s about the edge of its box (`_tip_over`), never sliding. The server keeps the animal's look id, row number (young) and facing on the carcass and its save (`server_animals.dead_body_of`, `server_items.make_carcass`), so a body seen later or after a restart is the same animal, drawn already lying in that end pose. The hand-built body stays only where no model file is there. Name, knife, carry, trap catches and loot unchanged. Guarded by `test_animal_once` (the fall, the tip, the hand-over, the wait) and `test_hunting_loop` (look, row number, facing and save on the carcass). Not yet played.

## 181. One-handed tools and weapons are carried level at the hip, through the thigh

**Found by:** the picture checker's held-item sweep, 26 Nov 2026 (107 of 128 held items): "carried level at hip height, pointing forward, through the thigh and loincloth" (axes, hammers, picks, swords, maces, knives, chisels, sickles). **Status: Fixed by PR #2018.** Cause: the third-person carry (`held_item.gd third_hold`, `THIRD_LEAN_DEG` -17) turned every tool head forward and a little down, from Dave's words of 25 Oct 2026 ("all held items point only slightly down", a suggestion); only shovels, hoes, saws and rods had their own pitch. Now (coordinator's call, 26 Nov, after pictures; Dave is shown before and after): an axe, hammer, pick, adze or mace hangs head-down along the outside of the leg, 15 degrees forward and 10 out (`third_hang_turn`); a long one tips forward so its head stays within 50 cm below the hand, at most back to the old lean. A knife, chisel, sword or sickle keeps the forward and slightly down lean, turned 10 degrees out. Weapons without a tool class take their carry from their look (`third_carry`). The same code poses other players and `tools/shot_held.gd`. Guarded by `test_tool_looks` (head direction and drop for ten tools and weapons). Not yet played.

**Closed 27 Nov 2026** (R-TEAM-CLOSE-FIXED): merged in dev by #2018 with its gate passed; it reopens only if Dave or a tester reports it again.

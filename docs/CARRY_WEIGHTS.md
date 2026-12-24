# Carry weights (Sal, 1 Nov 2026)

**Problem (Dave's first play-test):** picking meadow grass put him over his full carry weight with only fiddleheads, thatch and plant fibre.

## Cause
One E on a thatch-grass plant gives `count 10` thatch times the plant size (1 to 3, `drops.json` `yield_scale`), so 10 to 30 thatch. Thatch weighed 0.3 kg each: **3 to 9 kg for one pick**. Capacity is 0.7 x body weight = 52.5 kg at 75 kg, with slowing from 80 percent of that (42 kg). Five or six grass picks reached the limit. The capacity is not the main problem; the thatch weight was.

## Capacity: what I found, and why I did not change it
Source figures (REI, "How Much Should Your Pack Weigh?", rei.com/learn/expert-advice/backpacking-weight: about 20 percent of body weight for a loaded multi-day pack, about 10 percent for a day pack). The higher figures below are general knowledge I did not verify in this session: a hard load is about 30 to 40 percent of body weight (22 to 30 kg at 75 kg), military approach loads run 30 to 45 kg for trained soldiers, and a strong person carries about their own body weight over a short distance only.

| Load | Real (75 kg adult) | Game today |
|---|---|---|
| Comfortable all day | about 15 kg (20 percent) | 42 kg before any slowing (56 percent) |
| Hard load | 22 to 30 kg | 42 to 52 kg is slowed |
| Real maximum, short distance | about 75 kg, strong people more | 52.5 kg refused |

The game is already **more generous than reality** for a normal adult, so raising `carry_kg_per_body_kg` (0.7) or `free_ratio` (0.8) is not needed and would let players carry impossible loads. Gameplay comes first: Dave should feel unburdened picking a meadow, and with the weights fixed below he does. Strength and fitness scaling is unchanged. (Catalog Phase 5, M001-T15, 12 Nov 2026, retired `carry_bonus_kg`; DESIGN-001 in BUGLIST-001, 13 Nov 2026, restores it for the two backpacks only: a worn Hide - Backpack lets you carry 12 kg more and a Leather - Backpack 18 kg more, so the limit and the comfortable load both rise, while the pack's slot count never changes. Dave, 15 Nov 2026: four backpack tiers replace every older back pack, worn in the Back slot beside the character: Simple 5 kg, Improved 15, Quality 30, Advanced 50 (middle two provisional; docs/design/BACKPACKS.md). Its load still counts in full.) Not changed: `carry_kg_per_body_kg`, `free_ratio`, `min_speed`, `load_effort`.

## Weight changes (kg of ONE item; `data/items/weights.json`)
| Item | Old | New | Reasoning (estimates unless stated) |
|---|---|---|---|
| thatch (a handful of dry grass stems) | 0.30 | 0.04 | A full thatching reed bundle is about 1.4 kg (Cape reed supplier listing), many handfuls; one handful of dry stems is 30 to 50 g. No source gave a handful weight. |
| fiddleheads | 0.03 | 0.015 | A 28 g (1 oz) food serving is two to three coils (USDA-style serving size); one coil is about 10 to 15 g. |
| stick | 0.40 | 0.20 | A fallen branch about 1 m long and 1 to 2 cm thick weighs 100 to 250 g. The old 0.4 was a 2 m stick. |
| bark (also suffix `bark`: tannin bark, thatch bark) | 0.30 | 0.15 | A hand-length strip of bark, 100 to 200 g. |
| cherries | 0.030 | 0.008 | A wild cherry is about 5 to 10 g. |
| any `*berries` (suffix) | 0.050 | 0.005 | A berry is 0.5 to 5 g; raspberries, blackberries and cloudberries are 2 g and blueberries 0.5 g (R-ITEM-BERRY-WEIGHTS, 24 Dec 2026). Sea buckthorn gave 200 per pick at 0.05 = 10 kg. |
| any `*nuts` (suffix) | 0.050 | 0.012 | A chestnut or walnut in shell is about 10 to 15 g. |
| any `*acorns` (suffix) | 0.030 | 0.005 | An acorn is 3 to 8 g. |

Unchanged on purpose: plant fibre 0.005, leaves 0.002 (by id; the `*leaves` suffix rule is 0.02), nettles 0.02, stone 0.5 (a hand stone; Dave 19 Nov 2026: "lets make stones 0.5kg", was 1.0), clay/soil/sand/gravel 0.1 (a handful, light on purpose), firewood 0.75, apples and pears (150 to 250 g is right), kits (they keep the weight of what made them).

Seeds (Dave 23 Nov 2026: "typical seeds weigh 5-7mg so you really need to fix that for all seeds"; QA #5, #6): every seed weighs ONE real seed from its thousand-seed weight (flax and linseed 6 mg, wheat 45 mg, carrot 1.2 mg, peas 250 mg); tree seeds, stones, cones and nuts their real larger weights (acorn 4 g, walnut 11 g, hazelnut 2.5 g, beechnut 0.25 g, mango stone 30 g); made-up plants 6 mg. The seed bundle stays a bundle (30 g). Weights show in kg, g or mg with a stack total (CarryRules.weight_text).

## What a normal meadow pick weighs now (free carry 42 kg at 75 kg)
| Load | kg |
|---|---|
| 36 sticks | 7.2 |
| 36 thatch (about 2 plants of size 2) | 1.4 |
| 36 fiddleheads | 0.5 |
| 36 plant fibre | 0.2 |
| 36 leaves | 0.1 |
| 36 nettles | 0.7 |
| 24 bark | 3.6 |
| 100 raspberries (2 g each) | 0.2 |
| 12 stones | 6.0 |
| **Total** | **19.9** |

That is 47 percent of the free load (19.9 of 42 kg), so a few dozen of each early gatherable does not slow the player. One thatch plant now weighs 0.4 to 1.2 kg instead of 3 to 9.

## Economy and kits
- `tools/economy_first_day.py` uses prices and assumed picks per minute, not weights: no change. Lighter picks only mean a player can carry a whole trip to Hob, which the model already assumes.
- The heavy-kit QA card `heavy-kits-carry` is about cut stone blocks (25 kg), bricks and mortar, and kit weights. None of those changed, so the card stands (stone wall kit still about 314 kg of ingredients). Kits are gone since then (no kits, #292, Dave 4 Nov), and a craft takes its ingredients from the ground and the player's own chests within 12 m (src/shared/craft_stock.gd), so a heavy recipe is made in trips; `tools/carry_audit.py` lists such recipes and no longer warns (23 Nov 2026).

## Tests
`validate_items`, `inventory`, `server_items`, `economy` checks and Steve's `test_carry_many_light` (merged from 76c78d5f). Also passed: `test_logs_carry`, `test_trade`, `test_economy_guard`, all eight `items_check` steps, and the fruit tests (`test_fruit_tree`, `test_fruit_share`, `test_season_fruit`).

## Left for Steve / Dave (not changed)
- If Dave wants a softer slowdown past the limit or capacity that grows with fitness, that is `speed_factor`/`cap_kg` in `src/shared/carry_rules.gd` (Steve).
- Real-world weights marked "estimate" should be weighed when someone can; I found no published weight for a handful of grass.

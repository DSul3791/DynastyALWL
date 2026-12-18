---
name: seeds-how-plants-reproduce
description: How each plant in the game makes more of itself, in life and in the game (QA #21 leftover)
---
# Seeds: how each plant reproduces

Written for Dave's idea QA #21 (HannibalSpecter, 25 Nov 2026): "review how long it takes for crops to grow, and how long they would take to turn to seed. Also build a document about how other plants accomplish this. some plants are self replicating some are not." This is a reference, not a rule. Nothing in the game changed with it. The game's own seed rules are Dave's rulings (`docs/RULINGS.md` R-ITEM-SEEDS, R-FARM-SEED-CHANCE, R-FARM-WILD-CARROT); the numbers come from `data/items/crops.json` and `data/items/drops.json`, and the real-life column is general botany, not individually sourced.

## The game's seed rules today
- **Wild plants:** a picked wild plant gives its seed 30 percent of the time, decided when it is picked and kept for the game year; near plants of the same kind mostly agree (`drops.json` seed_chance: chance 0.3, follow 0.85, a 16 m square).
- **Always seed** (no 30 percent roll): blackthorn, blueberry, bramble, cloudberry, cranberry, crowberry, drakethorn, elder, flax, hawthorn, juniper, lingonberry, prickly_pear, raspberry, sea_buckthorn, sleetberry, sunberry, tall_grass, wild_banana, wild_carrot, wild_rose, wild_strawberry, wild_turnip. Grains (the grain is the seed), fruit and berries (the fruit holds its seed), and wild carrot and turnip (seed plants by their year).
- **Wild carrot and turnip:** 30 percent of them grow as seed plants (drawn 20 percent bigger): 200 seed each and a woody root, not food. The rest are young roots to eat and give no seed.
- **Garden crops:** each harvest gives seed back (the "seed back" numbers below, `server_items.gd` crop harvest). A ripe garden carrot or turnip left in the bed through a winter day and grown on becomes a seed crop: 200 seed a plant, no food (the two-year life of the real plants).
- A game day is one real hour, so a real season is scaled down; the grow days below are game days.

## Real plants
| Plant | Life in reality | How it makes more of itself in reality | In the game |
|---|---|---|---|
| Wheat | annual grass | seed (the grain) the same summer | wild source: wild tall grass in grassland, late summer (plenty of seeds); a garden harvest gives sheaves that thresh into grain, one grain a plant, 60 to 375 grain a plant, more near bees (grain loop, R-FARM-GRAIN-LOOP); overwinters (its crop lives through winter in the bed) |
| Barley | annual grass | seed (the grain) the same summer | wild source: wild tall grass, late summer; a garden harvest gives sheaves that thresh into grain, one grain a plant, 60 to 375 grain a plant, more near bees (grain loop, R-FARM-GRAIN-LOOP) |
| Oats | annual grass | seed (the grain) the same summer | wild source: wild grass on heath and boreal edges; a garden harvest gives sheaves that thresh into grain, one grain a plant, 60 to 375 grain a plant, more near bees (grain loop, R-FARM-GRAIN-LOOP) |
| Rye | annual grass, sown in autumn | seed (the grain) the next summer | wild source: wild grass in dry grassland, autumn; a garden harvest gives sheaves that thresh into grain, one grain a plant, 60 to 375 grain a plant, more near bees (grain loop, R-FARM-GRAIN-LOOP); overwinters (its crop lives through winter in the bed) |
| Carrot | biennial | seed from a flower stalk in its second year; the root goes woody | wild source: wild carrot (seed heads, summer); a garden harvest gives 90 to 180 seed back; left a second year: 200 seed a plant, no food |
| Potato | perennial grown as an annual | tubers (seed potatoes); its berries hold true seed but are rarely used | wild source: dig a wild tuber with a shovel; a garden harvest gives 30 to 60 seed back |
| Turnip | biennial | seed in its second year | wild source: wild turnip or radish, spring; a garden harvest gives 90 to 180 seed back; left a second year: 200 seed a plant, no food |
| Cabbage | biennial | seed in its second year | wild source: wild sea cabbage on beaches, summer; a garden harvest gives 90 to 180 seed back |
| Onion | biennial | seed in its second year; also sets and offsets | wild source: wild garlic and wild leek bulbs, spring (nearest wild source); a garden harvest gives 90 to 180 seed back; overwinters (its crop lives through winter in the bed) |
| Peas | annual | seed in the pod the same summer (dried peas are the seed) | wild source: wild vetch pods, summer (stand-in); a garden harvest gives 60 to 120 seed back |
| Beet | biennial | seed in its second year | wild source: wild beet on coasts, summer; a garden harvest gives 60 to 120 seed back |
| Flax | annual | seed (linseed) the same summer | wild source: wild flax, summer (already a plant here); a garden harvest gives 300 to 600 seed back |
| Radish | annual | seed in pods the same summer, a few weeks after the root | wild source: wild radish on coasts and verges, summer; a garden harvest gives 60 to 120 seed back |
| Lettuce | annual | seed after it bolts in summer heat | wild source: wild prickly lettuce on dry verges, summer; a garden harvest gives 90 to 180 seed back |
| Parsnip | biennial | seed in its second year | wild source: wild carrot (seed heads, summer and autumn: drops.json seed_drops; coordinator 23 Nov 2026, it had no source); a garden harvest gives 90 to 180 seed back |
| Bracken | perennial fern | spores, not seed, and spreading underground stems | wild source: a wild bracken picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Heather | evergreen shrub | tiny seed in autumn, and layering | wild source: a wild heather picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Common reed | perennial grass | mostly creeping underground stems; some seed | wild source: a wild common reed picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Nettle | perennial | seed in late summer and creeping yellow roots | wild source: a wild nettle picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Hazel | shrub | nuts; also suckers | wild source: hazelnuts from a wild hazel (the nut is its seed); a garden harvest gives 3 to 6 seed back |
| Bramble | shrub | seed in the berries (spread by birds) and cane tips that root | wild source: a wild bramble picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Juniper | evergreen shrub | seed in the berry-like cones, slow to sprout | wild source: a wild juniper picked late in its season (plenty of seeds); a garden harvest gives 6 to 12 seed back |
| Gorse | shrub | seed flung from pods; sprouts after fire | wild source: a wild gorse picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Dwarf birch | shrub | winged seed in catkins | wild source: a wild dwarf birch picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Saltbush | shrub | seed | wild source: a wild saltbush picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Barrel cactus | perennial | seed from the fruit | wild source: a wild barrel cactus picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Raspberry | shrub | seed in the berries and suckers from the roots | wild source: a wild raspberry picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Elder | shrub | seed in the berries (spread by birds) | wild source: a wild elder picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Blackthorn | shrub | seed in the sloes and suckers | wild source: a wild blackthorn picked late in its season (plenty of seeds); a garden harvest gives 6 to 12 seed back |
| Hawthorn | shrub or small tree | seed in the haws, slow to sprout | wild source: a wild hawthorn picked late in its season (plenty of seeds); a garden harvest gives 6 to 12 seed back |
| Sea buckthorn | shrub | seed in the berries and suckers | wild source: a wild sea buckthorn picked late in its season (plenty of seeds); a garden harvest gives 6 to 12 seed back |
| Rosemary | evergreen shrub | seed, more often cuttings | wild source: a wild rosemary picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Wild banana | giant perennial herb | seed in wild fruit and side shoots | wild source: a wild banana picked late in its season (plenty of seeds); a garden harvest gives 6 to 12 seed back |
| Prickly pear | perennial | seed in the fruit and pads that root | wild source: a wild prickly pear picked late in its season (plenty of seeds); a garden harvest gives 6 to 12 seed back |
| Cotton grass | perennial sedge | seed on the cotton tufts | wild source: a wild cotton grass picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Mountain avens | evergreen dwarf shrub | feathery seed heads | wild source: a wild mountain avens picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Blueberry | shrub | seed in the berries and spreading stems | wild source: a wild blueberry picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Lingonberry | evergreen dwarf shrub | seed in the berries and creeping stems | wild source: a wild lingonberry picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Cranberry | evergreen creeper | seed in the berries and runners | wild source: a wild cranberry picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Cloudberry | perennial | seed in the berries and creeping roots | wild source: a wild cloudberry picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Wild strawberry | perennial | runners mostly; seed on the berry | wild source: a wild strawberry picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Crowberry | evergreen dwarf shrub | seed in the berries | wild source: a wild crowberry picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Wild garlic | perennial bulb | seed and bulbs that split | wild source: a wild garlic picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Wild thyme | evergreen dwarf shrub | seed and creeping stems | wild source: a wild thyme picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Water mint | perennial | creeping roots mostly; some seed | wild source: a wild water mint picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Sorrel | perennial | seed | wild source: a wild sorrel picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Dandelion | perennial | wind-blown seed, without needing pollination | wild source: a wild dandelion picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Watercress | perennial | seed and stems that root in water | wild source: a wild watercress picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Samphire | annual | seed the same year | wild source: a wild samphire picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Wild marjoram | perennial | seed and creeping roots | wild source: a wild marjoram picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Wild sage | perennial | seed | wild source: a wild sage picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Lavender | evergreen shrub | seed, more often cuttings | wild source: a wild lavender picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Yarrow | perennial | seed and creeping roots | wild source: a wild yarrow picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Ribwort plantain | perennial | lots of seed on the spikes | wild source: a wild ribwort plantain picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Chamomile | annual | seed the same summer, self-sows freely | wild source: a wild chamomile picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Comfrey | perennial | roots: any piece of root grows a new plant; seed too | wild source: a wild comfrey picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| St John's wort | perennial | seed and creeping stems | wild source: a wild St John's wort picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Valerian | perennial | seed and runners | wild source: a wild valerian picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Meadowsweet | perennial | seed and creeping roots | wild source: a wild meadowsweet picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Feverfew | short-lived perennial | seed, self-sows freely | wild source: a wild feverfew picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Burdock | biennial | seed in its second year, in the hooked burrs | wild source: a wild burdock picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Mugwort | perennial | seed and creeping roots | wild source: a wild mugwort picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Arnica | perennial | seed and creeping roots | wild source: a wild arnica picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Angelica | biennial or short-lived perennial | seed after flowering, then it dies | wild source: a wild angelica picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Aloe | perennial succulent | offsets (pups) mostly; seed | wild source: a wild aloe picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Foxglove | biennial | seed in its second year, a great deal of it | wild source: a wild foxglove picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Deadly nightshade | perennial | seed in the berries | wild source: a wild deadly nightshade picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Wolfsbane | perennial | seed and root division | wild source: a wild wolfsbane picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Henbane | annual or biennial | seed | wild source: a wild henbane picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Thatching grass | perennial grass | seed and spreading clumps | wild source: a wild thatching grass picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Dune grass | perennial grass | creeping underground stems mostly | wild source: a wild dune grass picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Cattail | perennial | fluffy wind-blown seed and creeping roots | wild source: a wild cattail picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Tussock sedge | perennial sedge | seed; the tussock grows outward | wild source: a wild tussock sedge picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Bog moss hummock | moss | spores and broken bits that grow on | wild source: a wild bog moss hummock picked in summer (plenty of spores); a garden harvest gives 15 to 30 seed back |
| Sea holly | perennial | seed | wild source: a wild sea holly picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Wild rose | shrub | seed in the hips and suckers | wild source: a wild rose's hips picked in autumn (plenty of seeds); a garden harvest gives 6 to 12 seed back |

## Invented plants
These have no real life to copy; their seed is a game rule only.

| Plant | In the game |
|---|---|
| Drakethorn | wild source: a wild drakethorn picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Sunberry | wild source: a wild sunberry picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Hag willow | wild source: a wild hag willow picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Honeyspindle | wild source: a wild honeyspindle picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Sleetberry | wild source: a wild sleetberry picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Sunsilver vine | wild source: a wild sunsilver vine picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Owlpetal | wild source: a wild owlpetal picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Staunchmoss | wild source: a wild staunchmoss picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Emberroot | wild source: a wild emberroot picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Wispbloom | wild source: a wild wispbloom picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Hushfern | wild source: a wild hushfern picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Heartroot | wild source: a wild heartroot picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Tideglass weed | wild source: a wild tideglass weed picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Gloomthistle | wild source: a wild gloomthistle picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Dewlantern | wild source: a wild dewlantern picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Marrowroot | wild source: a wild marrowroot picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Riverbraid | wild source: a wild riverbraid picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Brinebell | wild source: a wild brinebell picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Quenchbell | wild source: a wild quenchbell picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Whisperfern | wild source: a wild whisperfern picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Duskmallow | wild source: a wild duskmallow picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Tanglewort | wild source: a wild tanglewort picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Stormreed | wild source: a wild stormreed picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Truthsage | wild source: a wild truthsage picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Echo moss | wild source: a wild echo moss picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Nightcrown | wild source: a wild nightcrown picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Mournbloom | wild source: a wild mournbloom picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Pilgrim's cup | wild source: a wild Pilgrim's cup picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Frostglass orchid | wild source: a wild frostglass orchid picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Sevenyear lily | wild source: a wild sevenyear lily picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Stillwater lotus | wild source: a wild stillwater lotus picked late in its season (plenty of seeds); a garden harvest gives 6 to 12 seed back |
| Gloaming star | wild source: a wild gloaming star picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |
| Tidecrown | wild source: a wild tidecrown picked late in its season (plenty of seeds); a garden harvest gives 15 to 30 seed back |

## Where the game is simpler than life (for Dave to judge, nothing changed)
- **Seed back in the first year:** every garden crop gives seed back from its first harvest, biennials too (carrot, turnip, cabbage, onion, beet, parsnip, burdock, foxglove, angelica); in life a biennial makes seed only in its second year. Carrot and turnip also have the second-year seed crop; the others do not.
- **Plants that spread without seed in life** (potato tubers, mint and nettle roots, strawberry runners, comfrey root pieces, reeds, dune grass, aloe offsets) are sown from "seed" in the game. Potato seed stands for seed potatoes.
- **Bracken and moss** make spores, not seed; the game calls them seed.
- Grow days and seed counts are game numbers chosen for play (R-ITEM-SEEDS: "you should get plenty of seeds"; R-CORE-NO-GATEKEEPING), not real ones: one real carrot plant gives 1,000 to 10,000 seed; the game gives 200.


# Stealth gear

Status: approved by Dave 5 Dec 2026 ("yes make clothing", R-CLOTH-STEALTH-GEAR); he said yes to the new items' recipes at 2:17 PM Halifax the same day. Step 1 built (existing clothes: `data/items/clothing.json` stealth, `src/shared/gear_stealth.gd`, `server_animals._gear_factor`, a tooltip line, the stealth-label check in `validate_items.gd`); step 5, the new items in the table below, built in the second change (items 1647-1660, recipes 775-788; looks are recoloured placeholders until models are made). Numbers are the thread's picks, tuned in play. Dave's thoughts and decisions on it are kept in the category documents [Armor](categories/ARMOR.md) and [Clothing](categories/CLOTHING.md); this file holds the worked proposal. Builds on the Stealth skill ([Stealth](STEALTH.md)). Read on `origin/dev` dea23865.

## What the game does today (checked in code)
- **Animals and bandits** sense a player through `server_animals.gd` `_sense_factor` (Stealth skill, #2150, `docs/design/STEALTH.md`, numbers in `animals.json` `senses`): wind and scent; stance (crouch, crawl); the Stealth skill; eyes that need facing (view_deg) and a clear line (trunks, boulders, walls, ground, tree crowns, fog, crouched in undergrowth); ears (running, rustling undergrowth, loud work). Bandits use the same senses with a 180 degree view. Goblins do not read Stealth yet.
- **What you wear changes nothing for animals or bandits.** No noise, colour or shine from clothing reaches the senses.
- **Light changes nothing for animals or bandits.** The server knows the hour (`hour_now`, day/dusk/night periods) but eyes see the same at noon and midnight. Torches change nothing either.
- **Other players** see the real picture on their screen, so dark clothes at night already look dark. But every player has a **name tag over their head** (`player_view.gd`) that shows at any distance, day or night, which gives a sneaking player away.
- **Other players hear your gear** already: `gear_sounds.gd` adds cloth rustle, leather creak, chain jingle and plate clank to every footstep, by a word in the item id.
- **Clothing data**: 79 wearable items, each with a `fabric` (`plant, hide, leather, fur, wool, linen, padded, oilcloth, metal`), a colour (`worn.json`), warmth and `protect` per damage type. No dye items exist; nothing is black or dark grey except fur.

## The idea in one paragraph
Every fabric (and a few single items) gets a **noise** value for each way of moving (upright, crouched, crawling) and a **look** value (how easy to see) for animals and for people, by day and by night. What you are **heard** by is your loudest worn piece; what you are **seen** by is your outermost layer on body, legs and head. These multiply the distances the senses already use, so stance, cover and the Stealth skill still matter most and gear adds an edge on top. All numbers live in data, as with the Stealth skill.

## Two kinds of stealth
| | Hunting (from animals) | Roguish (from people) |
|---|---|---|
| Who | wild animals | bandits now; goblins later; other players |
| Eyes see | movement and outline more than colour (deer see red and orange poorly); pale white shows | colour against the light, shine of metal, the name tag |
| Ears | rustle, creak, jingle; animals hear far | footsteps and gear clank (already in game for players) |
| Gear that helps | grass/fibre and fur outer layers, crawling | dark, flat, quiet leather and wool; no metal |

## Proposed values for existing items (thread's picks, tuned in play)
1.0 = plain clothes today. Below 1 = heard or seen closer (better for stealth); above 1 = from farther.

| Fabric (items) | Noise upright | crouched | crawling | Look to animals | Look to people, day | Look to people, night |
|---|---|---|---|---|---|---|
| plant: grass cloak, grass skirt, fibre sandals | 1.3 | 1.0 | 0.7 | 0.6 | 0.9 | 0.9 |
| plant: straw hat (own row: bright) | 1.0 | 1.0 | 1.0 | 1.1 | 1.2 | 1.1 |
| fur: cloak, hat, boots, mittens | 0.85 | 0.85 | 0.85 | 0.9 | 1.0 | 0.8 |
| hide: tunic, trousers, leggings, cloak, hood, boots | 1.1 | 1.0 | 1.0 | 0.9 | 1.0 | 0.9 |
| leather: jerkin, cap, trousers, boots, gloves, apron, shoes | 1.1 | 1.05 | 1.0 | 1.0 | 1.0 | 0.9 |
| wool (undyed): tunic, trousers, cap, cloak, coat, socks | 0.9 | 0.9 | 0.9 | 1.0 | 1.0 | 1.1 |
| linen (off-white): shirt, trousers, dress, headwrap | 1.0 | 1.0 | 1.0 | 1.1 | 1.1 | 1.3 |
| padded: gambeson | 0.95 | 0.95 | 0.95 | 1.0 | 1.1 | 1.1 |
| oilcloth: cloak | 1.3 | 1.2 | 1.2 | 1.0 | 1.1 | 1.0 |
| tabard (red) | 1.0 | 1.0 | 1.0 | 1.0 | 1.4 | 1.1 |
| metal, mail and scale | 1.4 | 1.3 | 1.3 | 1.1 | 1.3 (shine) | 1.0 |
| metal, plate, greaves, gauntlets, helms | 1.6 | 1.5 | 1.5 | 1.2 | 1.5 (shine) | 1.0 |

Notes:
- The grass cloak is the nearest thing to a ghillie suit today: loud walking, quiet crawling, hard for animals to see.
- Wool is the classic quiet hunting cloth; undyed it is plain, so it is the "crowd" outfit (but pale, so it shows a little at night).
- Metal shine counts only by day (or near a light, step 2). A night raider in mail is still heard.
- Whole effect capped: gear never moves a sense distance below 0.6x or above 1.6x, so the skill and stance stay the main thing.
- Example, a deer that notices a crouched beginner at 24 m: in fur and hide about 21 m; crawling in a grass cloak in tall grass much closer than today; walking upright in mail it hears you at about 34 m.

## Rule: anything labelled "stealth"
A validator check (`tools/validate_items.gd`) would refuse any item with "stealth" in its name that has a noise or look value above 1.0, shine, metal fabric, or a bright colour. That keeps "plain and quiet" true for every future stealth item.

## Worked example: Stealthy vs Leather vs Studded leather
Kept in [Armor](categories/ARMOR.md) ("Worked example").

## How clothing noise and stealth work (for Dave's yes, 5 Dec 2026)
Dave, 5 Dec 2026, 2:04 PM Halifax: "lets figure out how clothing noise and stealth works first." This is that design in plain terms; Dave said yes ("2 yes", 2:17 PM) and the thread "Build clothing noise and stealth" is building it.

**1. What makes noise.** Every worn piece makes its own sound as you move: plant fibre rustles, hide and leather creak, mail jingles, plate clanks, studs click, wool and fur are nearly silent. Standing still, clothes make no noise at all. The **loudest piece you wear decides** how loud you are: one clanking plate gives you away however quiet the rest is.

**2. How you move changes it.** Walking is the base; running is louder (as today, run_x 1.5); crouching is quieter; crawling is quietest, except that loose vegetation (grass cloak, ghillie) is loud upright and very quiet crawling, Dave's ghillie example. The Stealth skill makes everything quieter, as it already does.

**3. Who hears it.** Animals and bandits (later goblins) hear you from farther or nearer by the noise value: 1.0 is plain clothes today, 1.3 is heard 30% farther, 0.8 at 80% of the distance. Other players already hear gear sounds on your footsteps (`gear_sounds.gd`); step 1 changes nothing for them.

**4. Who sees it.** What is seen is your **outer layer** (cloak over armour hides the armour's shine). Each material has a look value for animals (outline and movement: vegetation breaks the outline, bright white shows) and for people (colour against the light, and the shine of metal). By day dark clothes stand out and metal shines; at night dark clothes nearly vanish and light clothes show a little. A **torch or lantern in hand makes you very visible** (Dave: "using a torch makes you very visible"): built with day and night eyesight by the thread "Give animals day and night eyesight".

**5. Eyes or ears, whichever reaches farther.** While a watcher can see you, the look value counts; when you are hidden or behind it (trees, rocks, walls, facing away, as today), only the noise value counts. Gear never moves a distance below 0.6x or above 1.6x of today's, so stance, cover and the Stealth skill stay the main thing.

**Worked examples (rough, today's numbers for a deer: a standing player noticed at 60 m; a bandit on watch: 25 m):**
| Who, doing what | Plain clothes today | With gear |
|---|---|---|
| Beginner crouching toward a deer that faces them | noticed at 24 m | stealthy leather and fur boots: about 19 m; mail shirt: about 31 m |
| Beginner crawling in tall grass toward a deer | about 15 m seen | ghillie suit: about 6 m (eyes) and quiet; grass cloak: about 9 m |
| Walking upright past a deer | 60 m | ghillie: heard at about 84 m (rustle), so walk only when far |
| Rogue sneaking to a bandit at night | as by day today | stealthy leather: about 15 m; mail with shine covered by a cloak: about 25 m; holding a torch: seen far off |
| Same rogue at noon | 25 m | stealthy leather: about 33 m (dark shows), plain wool: about 25 m |

## New items (Dave 5 Dec 2026: yes to a ghillie suit and quiet boots, and "yes make clothing" to this write-up; built as below)
| Item (name proposed) | Worn | Proposed recipe (existing materials) | Values |
|---|---|---|---|
| Ghillie suit | body outer, covers legs too | Fibre - Cloak 1, Plant fibre 20, Leaves 10, Twine 4; by hand, like the Fibre - Cloak | noise upright 1.4, crouched 0.9, crawling 0.5; look to animals 0.4, to people 0.7 |
| Leather - Soft boots | feet | Leather 1, Wool cloth 1, Thread 1, keeps the Sewing needle; leatherworking table | noise 0.7 at every gait; look as leather; protection as Leather - Shoes |
| Stealthy leather set (Jerkin, Cap, Trousers, Boots, Gloves) | as leather | the leather piece's recipe plus Black dye 1 and Bronze buckles 2 | see the Armor page |
| Studded leather set | as leather | the leather piece's recipe plus Rivets (Jerkin 30, Trousers 20, Cap, Boots and Gloves 10) | see the Armor page |

**Black dye and bronze buckles (Dave: "black die and use bronze buckles instead of shiny steel"):** Dave said yes to these on 5 Dec 2026, 2:17 PM Halifax; built as:
- **Black dye**: Tannin bark 4, Bog iron ore 2, Water 2 at the tanning rack, gives 4 (the proposal doubled, so the goal hint's "2 bog iron ore" stays true). Iron and tannin is the real old way to dye leather black.
- **Bronze buckles**: Bronze ingot 1 at the forge, gives 20, like Bronze hinges.

## Smallest playable first step (step 1)
Data plus a small server change, existing items only:
- Add the table above as `stealth` values per fabric (and per item where different) in `data/items/clothing.json`.
- The server reads each player's worn pieces and multiplies the noise and seen values it already uses: animals use the "to animals" column, bandits the "to people, day" column.
- Item tooltip line: "Quiet" / "Noisy when moving" / "Easy to see" so players learn it (no new HUD).
- A goal line is optional and can wait.
Playable test: walk at deer in mail, then crawl at them in the grass cloak.

## Later steps
- Step 2, light (Dave yes, 5 Dec 2026: "using a torch makes you very visible"): day animals and bandits see less at dusk and night, night hunters keep their eyes, a lit torch or lantern shows you far off. Being built by the thread "Give animals day and night eyesight".
- Step 3, players (Dave yes, 5 Dec 2026): another player's name tag is hidden while they crouch or crawl (R-PLAYER-NAME-HIDE, merged to dev in PR #2280, 18606fc2).
- Step 4, goblins read Stealth and gear like bandits.
- Step 5, the new items in the table above (Dave said yes to their recipes, 5 Dec 2:17 PM); built with recoloured looks and icons until models are made.
- Crowd stealth needs crowds (towns with many people). There are none yet, so it is parked; wool and linen plain clothes are ready for it.

## Left out (QA #11, he did not speak about these 5 Dec)
Charms, enchantments, potions, night sight, masking body scent. Wind and scent stay as they are. Listed here only so they are not lost.

## Rulings respected
Animals behave like the real animal (outline and movement matter more than colour to them; night hunters see at night). No skill locked (gear helps anyone, no Stealth level needed to wear it). The game does not want you dead (gear only moves sense distances, capped). Night is meant to be interesting (step 2). GTX 1050: nothing new to draw in step 1; the server does the sums.

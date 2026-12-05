# Stealth gear (proposal)

Status: approved by Dave 5 Dec 2026 ("yes make clothing", R-CLOTH-STEALTH-GEAR). Step 1 built (existing clothes: `data/items/clothing.json` stealth, `src/shared/gear_stealth.gd`, `server_animals._gear_factor`, a tooltip line, the stealth-label check in `validate_items.gd`); the new items come in a second change. Numbers are the thread's picks, tuned in play. Dave's thoughts and decisions on it are kept in the category documents [Armor](categories/ARMOR.md) and [Clothing](categories/CLOTHING.md); this file holds the worked proposal. Builds on the Stealth skill ([Stealth](STEALTH.md)). Read on `origin/dev` dea23865.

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
A validator check (`tools/validate_items.gd`) refuses any item with "stealth" in its name that has a noise or look value above 1.0, shine, metal fabric, or a bright colour. That keeps "plain and quiet" true for every future stealth item.

## Worked example: Stealthy vs Leather vs Studded leather
Kept in [Armor](categories/ARMOR.md) ("Worked example").

## New items (none assumed: each is a question for Dave)
1. **Ghillie suit or cloak** (fibre/grass over netting; body outer). Values as the grass cloak but stronger: noise upright 1.4, crawl 0.5, look to animals 0.4.
2. **How stealthy leather is darkened**: blacken a leather piece with charcoal and fat at the workbench (charcoal already exists), or a dye (no dyes exist yet).
3. **Soft-soled boots** for quiet steps ("special boots ... designed for silence", QA #11): leather or fur, noise 0.7.
4. Names: "Stealthy leather - Jerkin" and "Studded leather - Jerkin" (and so on), following the game's "Material - Piece" names, unless he wants others.

## Smallest playable first step (step 1)
Data plus a small server change, existing items only:
- Add the table above as `stealth` values per fabric (and per item where different) in `data/items/clothing.json`.
- The server reads each player's worn pieces and multiplies the noise and seen values it already uses: animals use the "to animals" column, bandits the "to people, day" column.
- Item tooltip line: "Quiet" / "Noisy when moving" / "Easy to see" so players learn it (no new HUD).
- A goal line is optional and can wait.
Playable test: walk at deer in mail, then crawl at them in the grass cloak.

## Later steps
- Step 2, light: day animals and bandits see less at dusk and night (night hunters such as owls, wolves, lynx keep their eyes); a lit torch or lantern in hand, or standing by a fire, shows you far off. This makes the "night" column work and fits "night is meant to be interesting". It needs Dave's yes because it changes all night hunting.
- Step 3, players: name tags of other players hidden while that player crouches or crawls, or beyond a short distance at night. Players already see dark clothes and hear clank; the tag is the only giveaway left.
- Step 4, goblins read Stealth and gear like bandits.
- Step 5, the Stealthy and Studded leather sets (named by Dave), then any other new item after his yes. Each needs a model (Meshy) or a recoloured leather look.
- Crowd stealth needs crowds (towns with many people). There are none yet, so it is parked; wool and linen plain clothes are ready for it.

## Left out (QA #11, he did not speak about these 5 Dec)
Charms, enchantments, potions, night sight, masking body scent. Wind and scent stay as they are. Listed here only so they are not lost.

## Rulings respected
Animals behave like the real animal (outline and movement matter more than colour to them; night hunters see at night). No skill locked (gear helps anyone, no Stealth level needed to wear it). The game does not want you dead (gear only moves sense distances, capped). Night is meant to be interesting (step 2). GTX 1050: nothing new to draw in step 1; the server does the sums.

# Characters designs

The people of the world who are not players: who they are, their stories, sheets, looks, voices, homes and work.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
- 5 Dec 2026, 5:59 PM Halifax: "who should the other trainers be, Good Question and let me put that back on you. Create a new character background with a name and stats/attributes for each Trainer. For now lets pretend they are all in the same Caravan with Hobb and Edda. So you need to Make a wagon of some sort for each one. some of them have horses for their wagons and some use oxen. use Meshy to make a Wagon for each trainer. if you want you can double up a couple of Trainers by making them a Couple like the Weapons Trainer and the Hunting Trainer can be husband and Wife. The Fishing Trainer and the Cook Trainer can be a couple as well. Something like that. they are all also vendors. so they each sell stuff related to what they do. Make it up, make sure they all have original voices. use Meshy to create models for Their bodies as well. Have fun with it. Nobody trusts a skinny cook. They can be light skinned, Dark skinned, Dragon skinned, Ogre skinned however you like it. Dragon Kind, Elven, Dwarven would be good for the Mining Camp/Trainer and his wife."

## Decisions
- 5 Dec 2026 (Dave, R-SKILLS-TRAINERS): the trainers' caravan, below. The names, stories, sheets, looks, wagons, wares and voices are the thread's picks under his "Make it up"; he may change any of them.
- 5 Dec 2026 (coordinator's reading of "they are all also vendors"): Edda sells starter weapons (wood and stone, nothing that skips the smithing progression); Hob keeps buying anything.

## The trainers' caravan (built 5 Dec 2026, not yet played)
All camp round Hob's tree with Hob and Edda. Five wagons are parked in a ring, one per household with each couple sharing one. Each trainer works at a post beside their wagon from 6 AM to 10 PM and sleeps beside it. Each is Trainer rank (opens Advanced at 24) for their type (`data/npcs/trainers.json`) and sells their trade's goods (`data/npcs/shops.json`). Full stories and the look paragraphs for the body models are in the cast sheet `/mnt/project-files/trainers/CAST.md`.

| Who | Kind | Trainer of | Wagon (drawn by) | Sells |
|---|---|---|---|---|
| Cadoc Thornley, Edda's husband | human, dark-skinned | Hunter (Hunting, Tracking, Stealth, Mapping) | hunter's canvas wagon (2 horses), shared with Edda | bows, arrows, snares, stick traps, slings, sinew, hide, fur, jerky, hide cloak |
| Edda | human | Weapons | (shares Cadoc's) | starter spears, clubs, staff, shields, sling |
| Tobin Reedwater, Marga's husband | human, light-skinned | Fishing | kitchen wagon with a stove and chimney (2 oxen), shared with Marga | rods, hooks, bait, fish traps, net, fishing spear, fish |
| Marga Reedwater | half-ogre, the biggest in the caravan ("Nobody trusts a skinny cook") | Chef (Cooking) | (shares Tobin's) | flour, salt, breads, cheese, stews, roasts, skewers, pie |
| Durgrim Ashbellow, Kesska's husband | dwarf | Miner (Mining, Digging) | iron-banded ore wagon (2 oxen), shared with Kesska | stone and copper picks, shovel, candles, lantern, coal, charcoal, copper and tin ore and ingots |
| Kesska Ashbellow | dragon kind | Forager | (shares Durgrim's) | mushrooms, nuts, berries, teas, herb salve, carrot and turnip seeds |
| Ithren Vael | elf | Woodsman (Woodcutting) | timber wagon with a moss-roofed cabin (2 horses) | copper axe and saw, wedges, firewood, logs, planks, bark shingles |
| Wren Halloway, the beast master (R-TRADE-BEAST-MASTER, 20 Dec 2026) | human, light brown-skinned | Athletics (Jumping) | red pony cart (2 ponies, her work animals) | tame horse, donkey, cow (sheep, goats when players sell them) from her pen; live hens, roosters, rabbits; buys tame animals and live birds and rabbits. Her old runner's goods went to Hob (sandals, shoes), Cadoc (boots, snowshoes), Marga (nut cakes), Kesska (nettle tea) |
| Hob | human | Craftsman (Crafting) | his own wagon | (as before) |

- **Sheets:** `data/npcs/npcs.json` "sheet" holds each trainer's kind, attributes (0 to 100, 50 an ordinary person) and own skills. The game does not read them yet.
- **Voices:** each has a Kokoro voice no other NPC or inner voice uses (`data/npcs/voices.json`). Clips are rendered on Dave's PC by `tools/gen_npc_voice.py`.
- **Looks until the models come:** existing body models, hair and outfits (`npcs.json` body and hair, `outfits.json`). The wagons are stand-in shapes in each wagon's colours (`src/client/caravan_wagons.gd`, `camp.json` caravan). The Meshy models for the 5 wagons and 7 bodies come from the cast sheet (thread "Make new models with Meshy"). The draught animals are not drawn yet.

## Camp life (Dave 6 Dec 2026, R-NPC-CAMP-LIFE; NOT BUILT, plan only)

**What exists now** (src/stream/server_npcs.gd, data/npcs/npcs.json): each NPC follows 24 hourly packages (sleep, work, trade, sit, eat, wander, shelter) and walks between markers; states stand, walk, sit, sleep. Hob and Edda are held at their camp spots all day (test_hold). Only goblin tribe members have chores (WORK state: gather, feed the fire, chest, rack; ServerTribes.chore_plan) and a GUARD stance. Town NPCs have no health, no fighting and no hurt look.

**Per-NPC action lists** (the thread's pick; each is a short loop of walk-to-spot + clip, a few minutes each, mixed with standing at the post and sitting by their fire):
- Hob: sort goods at the wagon, tend his horses, mend a tool at the stall, feed the camp fire.
- Edda: walk the camp edge on watch, sharpen a blade, drill with a spear, sit at the fire.
- Cadoc: scrape a hide on a frame, fletch arrows, check snares at the camp edge, sit with Edda.
- Tobin: mend a net on the wagon tail, gut fish at a block, carry water.
- Marga: stir the pot at her fire, chop at the block, carry firewood, taste and season.
- Durgrim: sort ore into piles, sharpen picks on a stone, haul a sack to the wagon.
- Kesska: sort herbs on a cloth, hang bundles to dry, walk the camp edge picking.
- Ithren: split wood, stack logs, shape a handle with a knife.
- Wren: stretch, jog a lap of the camp, pack and unpack her satchel.

**Goblin attacks:** NPCs with a fighting skill (Edda, Cadoc; Hob and Durgrim with tools) take a weapon from their wagon, shout a bark ("Goblins!"), close and strike using the animal defend row style (strike, recover); the others back off toward the camp tree. The fighters move as a trained unit (Dave, same day): they close up back to back or side by side, facing out, against goblins or any enemy that threatens the camp, and keep that formation as they strike. NPCs get health; at 1 hp they stop taking damage (never killed, as R-CORE-NO-DEATH for players), sit and recover. Hurt (under half): walk speed x0.5, a limp clip, blood decals on the body until healed (a game hour).

**Build steps, in order:** 1. vendor move (R-WORLD-VENDOR-SHELTER: shelter tree, wagon near, own fire and seats). 2. action spots as markers per NPC (kind "task", clip name) and a "busy" package that cycles them; drop test_hold. 3. sit seats round each fire (chair markers). 4. clips for each task from body_1's set (borrowed by the trainers). 5. NPC health and never-dead floor, hurt limp and blood look. 6. goblin raid reaction: fighters arm and fight, others flee to the tree; barks. 7. tests (routines, raid, no death) and Lane A pictures.

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-SKILLS-TRAINERS

## Open questions
1. The draught animals (horses, oxen, a pony) standing by the wagons: wait for the oxen and pony models?
2. Skin and kind (dragon kind, ogre, elf, dwarf) show only once the Meshy bodies are in; until then they look like ordinary people.

## To pull in
- Edda and Hob's camp: [NPC_CAMP.md](../NPC_CAMP.md)
- The NPC system: `docs/mirror/items/NPC_DESIGN.md`

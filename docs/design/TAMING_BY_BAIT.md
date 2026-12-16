# Taming by bait, tame level and animal commands

Status: design, document only, not approved for building (the coordinator, 10 Dec 2026: "DOCUMENT ONLY for now"; Dave: "this is just a start and needs much more work"). It builds on the Food bowl taming already in the game (R-ANIMAL-TAME-FEEDING, #2142) and hitching (#2439). Part of the [Working life vision](WORKING_LIFE_VISION.md). Facts checked on `origin/dev`.

## Dave's words (10 Dec 2026)
"when you place bate in an area you see an animal you should be able to move away from it and the animal will come back eventually and investigate the bate. over time as they train they should get a colored number over them that indicates red low not tamed but taming, orange, low mid tame, yellow just above half tame, neon green 100% tamed. they will belong to individuals unless they join a clan or are in a clan then the animals belong to the clan. the number over them should be visible with a spyglass. as they become more tame they will tolerate the player getting closer as they are eating the bate. the player should have to come back to the bate regularly to replenish it. maybe it goes down like an object with an inventory and holds x amount of weight of food. then when the animal stops eating you know its out of food. the player must then approach and replace the food. the animal with then run away to a safe distance and watch. as it tames that distance will get shorter. once the animal has eaten enough for long enough to tame it should walk right up to the character the next time they come to fill the bait. this is how they know its tamed. the inner voice should say. I think it likes you. Then you can press E on the animal for the first time to name it. it should open a window telling you the animals type, sex, level and have a text box for name and a submit button. from now on if anyone looks at the animal with inspect on they will see its name, species, m/f , tamed and that it. not who its tamed by.
The animal will now respond only to commands from the tamer or the clan members of the tamer. we need a list of command like come, stay, attack, backup, anything that would be needed for moving them and hitching them to harnesses and wagons and logs and such. when they are on a wagon that has no seat for a rider they can be whistled to follow and then the player can walk and lead them at that time. this is just a start and needs much more work."

Then: "once tamed the number disappears and the animal become docile toward the player. if you tame something like a bear it can have different postures like, passive, defensive, aggressive. there should be controls to whistle attack my target or defend me or passive. it should have stay and defend where it will graze or just investigate its surroundings a little but it wont wander to far from the spot you said stay. etcc"

And: "the command should be vary similar to the ark and atlas animal controls but we will tweak them over time. I like the way they use a wheel for setting postures or settings on animals but I think we should stick with lists. wheels are too much of a copy. hold e on a tamed animal you control and a window pops up with a list of options you can scroll through with a mouse and pick. it can have categories etc."

And, answering what an unfed tame animal does: "it should start wandering back to the barn looking for food or to the owner if the barn is nowhere near. it should start become restless and not listening. if the owner has food they should come up to the owner and stand there annoyingly. if there is food in the wagon they can go there. if there is no food in the wagon or on the owner they can find their own source like horses, donkeys, ox etc might stop and eat grass and grains the nearest they can find. omnivores like bears might find the nearest bushes and eat berries or apples. or they might run off an d kill the nearest dear then return after a nap. carnivore will probably run off and get food but they might come back. should be like a 75% they return 25% chance they go wild again."

## What exists today
- **Food bowl** (Garden, 1 log, 6 slots). Food in it draws one wild animal of the right kind from within 100 m. It walks up and eats once every player is 15 m or more away. That gives one trust step a game day, and each kind needs a set number of days (`data/animals/taming.json`: chicken 1, deer 6, horse 8, moose 20, bear 30). A tamed animal stays within 30 m of its bowl. An animal that ate there and is not yet tame stays within 25 m of the bowl (still wild, it keeps its gap) and is never despawned; one lost to a restart is made again out of view and walks in. While the bowl holds its food, days with no player near cost no trust (Dave 16 Dec 2026: "I thought the animal taming would hang around the bowl"). Dogs and wolves follow as companions.
- **Hitching** (#2439). Taking the handle of a vehicle hitches the nearest horse or donkey you tamed within 30 m.
- **Spyglass** (3 times zoom). **Inner voice** lines. **Inspect** (looking at things). **Clans**, with elders and members.

**This design extends the Food bowl (`src/stream/server_taming.gd`, #2142). It isn't a new system.** The bowl is already a store holding food. A wild animal already comes to eat once every player is `gap_m` (15 m) away, gains one trust step a game day, and the food has to be put back. The bowl also already records who tamed it (`tame[kind].by`). What follows adds: food that runs down by weight, the flee distance shrinking, the coloured number, the walk-up and naming, clan ownership, and commands. A build on this basis has already started.

## 1. The bait spot
- **A container that holds a weight of food.** The Food bowl (or a bigger "bait pile" if Dave wants one) holds up to a set weight, for example 5 kg. Each visit, the animal eats a share of it. When the food is gone the animal stops eating, so you can see it needs refilling. Hovering over the bait shows how full it is: Full, Half, Low or Empty.
- **Leave and it comes.** Place the bait and walk away. Once nobody is near (the flee distance below), the animal comes in, sniffs around and starts eating. The first visit can take a while, because it is "investigating".
- **Refill.** You walk up to the bait and put more food in. The animal runs off to a safe distance and watches you. Once you leave, it comes back.

## 2. Flee distance shrinks as it tames
- Each kind starts at its own flee distance (deer far, rabbit near). Every trust step brings it closer. At 100% it doesn't flee at all.
- Rule: flee distance = start distance × (1 − tame share). This shows up both while it eats and while it watches you refill.

## 3. Tame level over the animal
- A number from 0 to 100 floats over the animal once taming has started (an animal you haven't baited shows nothing). The colour goes by the number:

| Tame | Colour | Meaning |
|---|---|---|
| 1 to 24 | red | taming started, still wild |
| 25 to 49 | orange | low to middling |
| 50 to 99 | yellow | past half |
| 100 | neon green | tame; the number shows briefly and then disappears for good (Dave: "once tamed the number disappears") |

- You can see it at its normal range, and through the spyglass from far off (zoom range). Only the tamer and their clan see the number. To everyone else it's just an animal.
- A trust step comes from the animal eating at the bait for a game day. It takes the kind's days from `taming.json` to reach 100, so a chicken is quick and a moose takes weeks.
- If the bait sits empty for days, the number goes down slowly (one step every 2 game days) and never below zero. Coming back keeps it going.

## 4. The moment it's tame
- At 100, the next time you come to fill the bait, the animal **walks right up to you** instead of running off. The inner voice says: "I think it likes you."
- **Naming.** The first E on it opens a small window. It shows the animal's type (species), sex (M or F), and level (tame level, or age and size if Dave means that), with a name box and a Submit button. Once named, E does the normal thing (the command menu below).
- **Inspect for everyone.** Anyone who looks at it sees its name, species, M or F, and "Tamed". It never shows who tamed it.

- **Docile.** Once it's tame the animal is calm toward its owner and their clan. It never flees from them or attacks them.

## 5. Who owns it
- The tamer owns it. If the tamer is in a clan, or later joins one, the clan owns it, and any member can command it. If the tamer leaves the clan, the animal stays with the clan (a question for Dave).
- Only the owner (the tamer, or the clan) can command it. Anyone else gets no response and sees only the inspect line.

## 6. Postures (fighting animals)
A tamed animal that can fight (a bear, wolf or dog, say) has one posture at a time. You set it from the command list or by whistle:
- **Passive**: it never fights, and it runs if it's hurt.
- **Defensive** ("defend me"): it fights only what attacks you or it.
- **Aggressive** ("attack my target"): it goes for the animal or bandit you point at, then goes back to Defensive.

Grazing and work animals (horse, donkey, cow, goat) are always passive.

## 7. Commands
**No wheel (Dave: "wheels are too much of a copy").** Hold E on a tame animal you control and a window opens with a list of commands. You scroll it with the mouse and click one. The commands work the way survival-game players expect and will be tweaked over time. The list is grouped in categories:
- **Move:** Come, Follow, Stay, Go home, Back up
- **Work:** Hitch, Unhitch
- **Posture** (fighting animals only): Passive, Defensive, Aggressive, Attack my target
- **Animal:** Rename, Let go

A quick tap of E the first time names it (section 4). After that, holding E opens the list. The whistles give the most-used commands from a distance. The list is short on purpose:

| Command | What it does | Whistle or key |
|---|---|---|
| Come | walks to you and stops at your side | whistle once |
| Follow | stays at your heel until told to stay; used to lead an animal on foot, also beside a wagon with no seat | whistle twice |
| Stay | stays near that spot: grazes or looks around a little, but never wanders more than a few metres; it defends that spot if its posture is Defensive (Dave: "stay and defend") | from the list |
| Go home | walks back to its barn, pen or Food bowl | from the list |
| Back up | steps backward a few metres (to line it up with a wagon, a log or a gate) | from the list |
| Hitch | hitches it to the vehicle, log or harness in front of you (#2439 does this when you take the handle) | from the list, or take the handle |
| Unhitch | frees it, and it stands still | from the list |
| Attack my target | Aggressive for one target: goes for what you point at (fighting animals only; a horse or donkey just shies) | whistle and point |
| Defend me | sets Defensive | whistle |
| Passive | sets Passive | whistle |
| Rename | changes its name | from the list |
| Let go | releases it to the wild; asks once before doing it | from the list |

- **Leading a wagon with no seat.** Whistle it to Follow, and the hitched animal walks behind you, pulling the wagon. Today's hitching already has the animal walk in front while you lead. Follow is the same idea when you want to walk ahead. When the wagon has a seat, you ride it instead (Working life vision, hauling step 2).
- **Logs.** Hitch to one or two logs works the same way as hitching to a vehicle (Working life vision, forestry).

Left out to keep it simple: tricks, sit and lie, patrol routes, and a separate command set for each kind.

## 8. Staying tame
This joins up with the vision doc. A tame animal stays tame while it eats at its barn trough or bait every couple of days, or is hand-fed on the trail, and drinks from a river, barrel or water trough. Young born to tame parents are tame (Dave, 10 Dec). Donkeys greet you at the pen and bray, and horses act like simple horses.

- **A hungry tame animal (Dave 10 Dec, answering what happens when it misses its food):**
  - It heads back to its barn for food, or to its owner if the barn is far off.
  - It gets restless and stops obeying commands.
  - If the owner is carrying food, it comes up and stands there annoyingly. If the wagon has food in it, it goes to the wagon.
  - If there's no food on the owner or in the wagon, it finds its own:
    - Grazers (horse, donkey, ox) eat the nearest grass or grain.
    - Omnivores (a bear) eat berries or apples from the nearest bushes, or kill a nearby deer and nap.
    - Carnivores go off and hunt.
  - An animal that goes off to feed comes back 75% of the time. The other 25% it goes wild again.
  - Once fed, it obeys again.
- Built 11 Dec 2026 (coordinator, kept simple): with nothing in its bowl, a tame animal first eats its food from a wagon within 30 m of the bowl or of itself; else a grazer (eats grain or roots, no meat) eats the grass about, and an omnivore (berries, fruit or nuts) the bushes in summer and autumn. Both are fed that day with no roll and listen again. Only the ones that go off to hunt (carnivores, seed birds, a bear in winter or spring) roll the 75/25 (server_taming.gd _fend).

## Steps if Dave wants it built
1. The Food bowl holds a weight of food that runs down as the animal eats; the flee distance shrinks with tame level; refill scares it off to watch.
2. The coloured tame number over the animal, also seen through the spyglass, seen only by the owner and their clan.
3. Walk-up at 100, the inner voice line, and the naming window. Inspect shows name, species, sex and "Tamed".
4. Clan ownership; the hold-E command list with Come, Follow, Stay, Go home, Hitch and Unhitch.
5. Back up, Rename and Let go; postures and the attack, defend and passive whistles for fighting animals.

## Open questions for Dave
1. Does "level" in the naming window mean how tame it is, or its age and size?
2. Is the bait the Food bowl we have, or a separate bait pile you can drop anywhere?
3. Should the tame number fall slowly when the bait sits empty, or just stop rising?
4. If the tamer leaves the clan, does the animal stay with the clan or go with the tamer?
5. Should other players see the tame number, or only the owner and clan (this doc says only them)?
6. Whistles: which keys for Come, Follow, Attack my target, Defend me and Passive (each its own key is this doc's pick; no wheel)?
7. How far may a staying animal wander from the spot: about 10 m?

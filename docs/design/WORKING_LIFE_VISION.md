# Working life: a vision for farms, hauling, forestry and trades

Status: a vision, document only, not approved for building (Dave, 10 Dec 2026: "this is just a grand vision, don't build it but please document the ideas"). Nothing here is a ruling. A new item or animal named here is a question for Dave ("no AI-invented items", R-ITEM-CATALOG). Facts checked on `origin/dev` 528c71e7.

## Dave's words (10 Dec 2026)
"what my player base is embracing is the work so my farmers are wanting to have barns, houses, sheds, fireplaces, sleds, wagons, carts, horses, donkeys. wagons you can ride on while the donkey pulls it. and the wagon carries goods. they want large gardens with many crops. a kitchen to process the crops into foods. stands to put their items for sale on for others to buy them. they want to raise chickens, turkeys, rabbit, goats, cows, ox, bulls, and have pet dogs around. its holistic vision. we were also talking about expanding the general idea into other areas like forestry. the guys that run the saw mill should be able to cut down tree and haul them out with horses. they could hitch them with cables and pull out one or two logs at a time. they should eventually have a yoke that can be put on two horses, two donkeys, two oxen to pull heavy loads like wagons with logs piled on them. then use a handsaw to cut them into 8 foot logs, then process them at the mill etc. this is just a grand vision, don't build it but please document the ideas. expand on them extrapolate the image. review it and remove obviously useless ideas. remember its for fun in a game so it has to work, it has to be simple and it has to be fun."

Then, the same afternoon: "you should be able to tame animals, then breed them and the babies are automatically tamed. as long as they get back to food regularly at their barns like every couple of days where they can eat from the trough and have comfort in the barns they will stay tamed. you can also carry food for them on the trail and hand feed them." "they can drink from barrels or rivers" "or water troughs" "donkeys should be playful and make the donkey sound when they are happy." "horses should act like simple horses." "it should start wandering back to the barn looking for food or to the owner if the barn is nowhere near. it should start become restless and not listening. if the owner has food they should come up to the owner and stand there annoyingly. if there is food in the wagon they can go there. if there is no food in the wagon or on the owner they can find their own source like horses, donkeys, ox etc might stop and eat grass and grains the nearest they can find. omnivores like bears might find the nearest bushes and eat berries or apples. or they might run off an d kill the nearest dear then return after a nap. carnivore will probably run off and get food but they might come back. should be like a 75% they return 25% chance they go wild again." "Donkeys should always be excited to see you if they are well fed and cared for. they should run to the edge of the pen to greet you then they can go play or sleep or whatever they do."

Later the same day: "in the future we will have npcs working on the farms with us to keep them all fed and such." "we could use the carnivors to help with hunting. the dogs to help track and point out game. the bears could help track fruit bushes and hunt game. or pull small carts made for bears."

## The three tests
Every idea below passed all three:
1. **It works.** It fits the systems we already have, and it doesn't need a new physics model or anything a server can't keep in step.
2. **It is simple.** The player can learn it in one go: one key, one menu, one rule. No upkeep chores that repeat without a choice.
3. **It is fun.** It makes a visible result, like a bigger farm, a full wagon or a sale, or it lets players work together.

## The picture
A player's day is work they can see growing. In the morning they feed the birds and goats, then hitch the donkey to the farm wagon. They ride it to the woodlot, where their friend has felled three pines. The horse drags two logs at a time to the landing. There they saw the logs into lengths and stack them on the timber wagon, and two oxen in a yoke pull it to the sawmill. On the way home they put their extra cheese, eggs and planks on their sale stand by the road. That evening the fireplace is lit in the farmhouse, the dog sleeps by the door, and tomorrow's crops are drying in the shed.

Each trade feeds another. The farmer feeds the forester. The forester supplies the builder. The builder makes the barns. The stand moves goods between players without anyone having to be online at the same time.

## What already exists (dev, 10 Dec 2026)
| Piece | State |
|---|---|
| Hitch one tame horse or donkey to a sleigh or wagon; it walks in front while you lead | In dev, #2439, not yet played |
| Horse log sleigh (12 logs), Log sleigh (4), Small sleigh with a box (R-HAUL-SLEIGHS) | Built |
| Handcart, Small wagon, Light cargo cart, Cargo sled, Farm wagon, Timber wagon, Covered wagon, Traveller's wagon, Passenger sleigh | Items in data; check each in play |
| Harness items: Rope - Halter, Light draft harness, Heavy collar harness, Double draft harness, Double ox yoke; saddles, saddlebags, horseshoes | Items in data; no team of two yet |
| Felling with aim (R-RES-FELL-AIM), dropped logs join an endless log run (Dave 10 Dec), log racks | Built |
| Iron, Steel, Copper and Bronze saws, Sawbuck, Sawmill, Carpenter's bench | Built |
| Chicken coops in 7 tiers with breeding, rabbit cages with breeding, bird cages (R-ANIMAL-CAGES) | In dev |
| Taming by feeding (R-ANIMAL-TAME-FEEDING); Hob's two horses (R-ANIMAL-HOB-HORSES) | Built |
| Animals in the world: horse, donkey, cow, goat, sheep, pig, dog, chicken, duck, goose, rabbit | Exist as animals; farm keeping is only for birds and rabbits |
| Gardens with a till grid (R-FARM-GRID), level gardens, seeds, planter boxes, troughs, fodder trough | Built |
| Kitchen stations: Clay hearth, Oven, Fireplace with cooking crane, Hand mill, Cheese press; Milk, Butter, Cheese, Egg | Built or in data |
| Fences in every tier, Sign, Storage sign | Built |
| Hob buys anything and restocks (R-TRADE-BUYS-ALL, R-TRADE-SHELF-MIN) | Built; there are no player-to-player stands |

There are no oxen, bulls or turkeys, and no barn, shed or sale stand pieces. Those are questions for Dave (see the end).

## 1. The farmstead
- **Buildings.** The farmhouse, barn and shed are built from the building pieces we already have, in the tiers we already have. A barn is a big building with a wide door and stalls inside. A shed is a small open-sided roof. Neither needs new rules; each is a set of pieces plus one or two new pieces (a wide barn door, a stall divider).
- **Why a barn matters.** A tame animal in a stall inside a barn is safe from wolves and weather, and it eats from the fodder trough in that stall. One rule: animals in a stall with food in the trough never wander and never get hungry.
- **Why a shed matters.** Crops and logs left under a roof dry and keep, using the drying rule we already have (R-SURV-DRYING is locked; reuse it, don't change it). A wagon parked under a roof is out of the rain.
- **Fireplace.** It already exists. In a house it warms, dries and cooks. Nothing new is needed.
- **Large gardens.** The till grid already grows. The fun is in scale. A hoe or a horse-drawn plough tills a bigger patch per stroke (a plough would be new, so it's a question). Harvest with a scythe takes a whole row at once.

## 2. Livestock and pets
- **Taming by bait, tame level and commands (Dave 10 Dec):** see [Taming by bait](TAMING_BY_BAIT.md).
- **Staying tame (Dave 10 Dec).** You tame an animal by feeding it. It stays tame as long as it gets back to its barn every couple of days to eat from the trough and rest in the barn's comfort. On the trail you can carry food and feed it by hand instead. It drinks from a river, a barrel or a water trough. One rule: fed and watered every couple of days, it stays tame.
  If it goes hungry (Dave 10 Dec) it heads for its barn, its owner or the wagon. It gets restless and won't obey, and if none of those has food it finds its own: grazers eat grass or grain, a bear eats berries or a deer, carnivores hunt. One that goes off to feed comes back 75% of the time and goes wild 25%. Details are in [Taming by bait](TAMING_BY_BAIT.md) section 8.
- **One simple keeping rule for every farm animal.** It is kept in a barn stall, pen, coop or cage and fed from a trough. It gives something without a minigame:
  - chicken, duck and goose: eggs and feathers
  - goat and cow: milk
  - sheep: wool when sheared with a knife (or shears, if Dave wants them)
  - pig: meat
  - rabbit: meat and hide
  - horse, donkey and ox: work
  The coop rules (fed means it produces, the limit set by the pen's size) become the rule for every farm animal.
- **Breeding (Dave 10 Dec).** Tame animals breed, and the babies are born tame. As with coops and rabbits, two of a kind that are fed and have room make young. The young grow up in two game weeks. There are no sex mechanics beyond what birds already have.
- **Bulls and oxen.** An ox is a draft animal (a tame bull, or a cow kept for work). The simplest way: one "Cattle" animal, where a tamed adult can be put to work in a yoke. A bull is only the male for breeding. Dave decides whether these become separate animals.
- **Turkeys.** They would fit into the coop rule as one more bird. That's a new animal, so it's a question for Dave.
- **Animal character (Dave 10 Dec).** Donkeys are playful. When they're well fed and cared for, they're always excited to see you: they run to the edge of the pen to greet you and bray, then go back to playing or sleeping. Horses act like simple horses: calm, they graze, and they walk at your side. This follows "animals behave like the real animal".
- **Working tame carnivores (Dave 10 Dec).** Each one does one simple job:
  - **Dog:** tracks game and points it out. Out hunting, it stops and points (stands still, nose toward it) at the nearest animal within range.
  - **Bear:** finds fruit bushes (it walks to the nearest one with ripe fruit), hunts game the way the Attack command works, or pulls a small bear cart (a new vehicle, so it's a question for Dave).
  - **Other carnivores** (wolf, say): help on the hunt with Attack my target.
- **Pet dogs.** A tamed dog follows you or stays at home (one key: "Stay" or "Follow"). At home it barks when a wolf or a stranger comes near your land, and it sleeps by the fire. On the hunt it walks at your heel and flushes birds. It never needs feeding beyond what a fed home already gives.

## 3. Kitchen
- A kitchen is a room with cooking stations: the hearth, oven, cooking crane, hand mill, cheese press and a table. Gardens become meals there, using the recipes we already have.
- **Kitchen bonus.** Stations within a few metres of each other share one store, so you don't have to run between chests while cooking. It's one rule and needs no new items.
- Food the kitchen makes stays fresh longer when it's kept in a cool storage piece (if Dave wants one, it's a question).

## 4. Sale stands (player to player)
- **One stand, one rule.** The owner places goods on the stand's shelf and sets a price for each. Any other player can buy from it at any time, even when the owner is offline. The coins go into the stand's own cash box, which only the owner (and their clan, if they choose) can empty.
- It's a structure in the building tiers, like a fence or a bench. A sign over it shows the owner's name.
- This is what makes a farm worth having: you can sell your surplus to the miner who has no time to farm.
- Not included: haggling, taxes, market days, and NPCs buying from player stands (Hob already buys anything).

## 5. Hauling and draft animals
Step by step, each step on its own:
1. **One animal, one vehicle** (built, #2439). You lead it on foot.
2. **Ride the wagon.** Press E on the driver's seat while the animal is hitched to sit and drive. Forward and back control the walk, and turning steers. The wagon goes at the animal's walking pace. Getting off leaves it standing hitched.
3. **Drag logs.** A horse, donkey or ox with a halter or harness can be hitched straight to one or two logs, with no vehicle (Dave: "pull out one or two logs at a time"). The logs slide along behind it. It's the same hitch code with a log in place of a wagon. Rope works as the "cable" or chain (rope exists; a chain would be new).
4. **Teams of two.** A double yoke or double harness puts two animals side by side. The rule is that a team pulls the heavy vehicles (Timber wagon and Farm wagon loaded full), and one animal pulls the light ones. Horse with horse, donkey with donkey, ox with ox: the same kind on both sides, so the rule stays simple.
5. **Weight decides.** A vehicle's load tells you whether one animal can pull it, it needs a team, or it's too heavy. The handle shows it in words: "Light", "Needs a team" or "Too heavy". No numbers to learn.

Left out on purpose: animal tiredness while pulling, wheels breaking, steering physics, mud stopping wagons. All of those are chores, not fun.

## 6. Forestry
The log's path, each step using what exists where it can:
1. **Fell** with an axe, aiming the fall (built).
2. **Limb and buck**: saw the felled trunk into 8 ft lengths with a hand saw. The trunk is marked off in lengths and each cut gives one log. You can carry a log alone, or two people can carry a long one. This would be new behaviour on the existing saws, so it's a question.
3. **Skid**: a horse drags one or two logs out to a landing (hauling step 3). Logs dropped together at the landing join a log run (built).
4. **Load**: put logs from the run onto a Timber wagon or Horse log sleigh (the sleigh is built, 12 logs).
5. **Haul**: a team of two pulls the loaded wagon to the mill (hauling step 4).
6. **Mill**: the sawmill turns logs into planks and boards (built).

This chain is good fun as group work. One player fells, one skids, one drives. Each one's job is plain, and the pile at the mill shows how the work is going.

## 7. Other trades, the same way
Each one is a chain from raw material to a useful thing, with hauling in the middle, and it reuses parts from above:
- **Carter.** Hauls other players' goods for coins. No new systems are needed beyond the wagon and the stand, and players set it up themselves.
- **Quarry and stonemason.** Break stone, load it on an ox sled, and haul it to the building site. Stone uses the cargo sled and the team rule.
- **Shepherd and weaver.** Keep sheep (the keeping rule), shear the wool, then spin and weave it with what exists. The wool goes on the stand.
- **Dairy.** Keep goats and cows, take the milk to the kitchen, make cheese and butter in the press, and sell them at the stand.
- **Charcoal and firewood seller.** Split logs from the log run into firewood, burn charcoal in the kiln, then cart it to the smiths.
- **Miller.** A grain farmer brings sacks by cart, and the miller grinds them at a larger mill (a water or animal-driven mill would be new, so it's a question).

## Future: NPC farmhands
Dave, 10 Dec: "in the future we will have npcs working on the farms with us to keep them all fed and such." Hired NPCs work a farm alongside its players. They fill troughs and water, collect eggs and milk, and keep the animals fed while the owner is away. This is for later, after NPC workers exist. It fits the hiring idea for building upkeep ("hiring NPC character in the future").

## Removed in review (and why)
- Cleaning stalls, grooming, hoof care, illness: they repeat without any choice to make.
- Feeding amounts per animal and per breed: one trough rule covers it.
- Wagon wheel wear, axle breaks, getting stuck in mud: they stop play rather than add to it.
- Separate harness pieces per animal size: one harness fits horse, donkey or ox.
- Mixed teams (a horse with an ox): they add a rule for no fun.
- Market fees, taxes, licences, haggling: they get in the way of the one thing the stand is for.
- Rope tension or cable physics for skidding: "pulled behind" is enough.
- Bull aggression and breeding fights: unsafe on a shared server and not fun for the farmer.
- Milking and shearing minigames: the action is one press.

## Questions for Dave
1. New animals: turkey, ox and bull (or one "Cattle" animal that can work in a yoke)?
2. New pieces: barn wide door, stall divider, shed, sale stand with cash box, cool store?
3. New items: plough, shears, chain?
4. Should a hand saw cut felled trunks into 8 ft lengths?
5. Should dogs stay home on guard and follow on command?
6. Which comes first after hitching: riding the wagon, dragging logs, or teams of two?
7. A small cart made for a bear to pull: yes?

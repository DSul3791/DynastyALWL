# Seafaring designs

Boats and ships, fishing at sea, pirates, sea battles, diving and the sea itself.

Category design document (Dave, 5 Dec 2026: "start a document for Seafaring"; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
- 24 Nov 2026 (R-WORLD-SEA-FLOOR): "I do plan on them diving on shipwrecks and exploring under sea caves and such."
- 5 Dec 2026, 2:08 PM Halifax: a primitive fish trap "might be ok for catching a couple of fish in the river but would suck for catching bigger fish or lobsters at sea."
- 5 Dec 2026, 2:09 PM: "this just opened up the idea of having fishing boats to go check fishing traps etc."
- 5 Dec 2026, 2:09 PM: "also fishing pirates that might steal your catches and or your traps."
- 5 Dec 2026, 2:10 PM: "sea battles between fishing boats or ships built for battle"
- 5 Dec 2026, 2:10 PM: "start a document for Seafaring"
- 13 Dec 2026: "We start small and build big. its all about being practical. so I was never a fan of the classic lashed together logs type raft but if you were desperate that should be the first boat." Full brief and his reference image: [Log raft](../LOG_RAFT.md).
- 13 Dec 2026, answers on the raft: "a square sail cannot go against the wind it can go across the wind upto 45deg from downwind. pressing x drops some sort of an invisible anchor which holds the raft in place." "make the raft exactly the same dimensions as the raft in the image. feel free to scale it until a couple of beds and a storage box and a campfire can fit." "recipe looks fine. creates a raft object that you have to place on the water. when you place it the anchor is down so it doesnt float off."

- 13 Dec 2026: "this will be our next boat called the Outrigged Canoe. It can sail up to 45 degrees upwind being much faster than the raft because of its long sleek hull. you can build this right on the water near the beach using a hammer to place the blueprint. then fill its materials." "it will actually have an inventory like a wagon and a deck you can build stuff on like a chair, a fire, a bed etc." Design: [Outrigged Canoe](../OutriggedCanoe.md), approved by him 13 Dec 2026.
- 13 Dec 2026, 2:53 PM Halifax: "canoes like these are traditionally made on the beach but bigger boats and ships would need some sort of a shipyard workstation that relates to the ships sizes so we could have a small, medium and large shipyard."

## Decisions
- 13 Dec 2026: the first boat is the log raft (answers open question 1). Design: [LOG_RAFT.md](../LOG_RAFT.md), approved by him 13 Dec 2026 ("I approve the document. start building it.").
- 13 Dec 2026: the second boat is the Outrigged Canoe. Design: [OutriggedCanoe.md](../OutriggedCanoe.md), approved by him 13 Dec 2026.
- 13 Dec 2026: rafts and canoes are built on the beach or on the water near the beach. Bigger boats and ships need a shipyard workstation sized to the ship: Small, Medium and Large shipyards. Not designed yet.
- Pirates and sea battles are ideas he is tracking, not go-aheads to build.
- 22 Dec 2026 (G12 boat trade slice 1, Claude's picks for Dave under his "you make all decisions", open to his change; docs/TODO.md G12): a port factor, Corwin, on the island north of the camp pays x1.3 for goods (capped under the cheapest shelf price); storm waves under way on the sea wash cargo overboard; at anchor nothing is lost.

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-WATER-SEA
- R-WORLD-SEA-FLOOR
- R-FISH-SHALLOWS
- R-BUILD-FISH-TRAP-WATER
- R-ANIMAL-ALLIGATOR
- R-CORE-NO-DEATH

## Open questions
1. Boats: which first? Answered 13 Dec 2026: the log raft (see Decisions).
2. Pirates: NPCs, other players, or both? (He has not said.)
3. Sea battles: between player boats only, or against NPC pirate ships too? Built-for-battle ships as their own tier?
4. Can a boat or its traps be stolen or sunk, and what is lost when it is (the game does not want you dead, R-CORE-NO-DEATH)?

## What the game has today
- **Boats:** the log raft and the Outrigged Canoe (Decisions); no oars. Players swim; Ctrl dives in water (R-COMBAT-DODGE line). Sea water is salty and not drinkable (R-WATER-SEA). The sea floor is real terrain, ready for diving and wrecks later (R-WORLD-SEA-FLOOR).
- **Fishing**: rods, spears and fish traps in the shallows (R-FISH-SHALLOWS, R-BUILD-FISH-TRAP-WATER); tiered rods and traps are being built by the thread "Add tiered fishing rods and fish traps".
- **At sea**: alligators fish out into the sea from river mouths (R-ANIMAL-ALLIGATOR); sea fog ([fog_pools_and_sea_fog.md](../fog_pools_and_sea_fog.md)).
- **Thieves on land**: bandits take tolls and rob ([Bandit camps](../BANDIT_CAMPS.md), R-BANDIT-TOLL-ON); goblins steal ([goblin_stealing_design.md](../goblin_stealing_design.md)). Pirates could follow these patterns.
- **Vehicles**: the sleighs are the only pulled vehicle (R-HAUL-SLEIGHS), the nearest pattern for a boat that carries a load.

## First boat
The log raft: [LOG_RAFT.md](../LOG_RAFT.md) (approved 13 Dec 2026, being built).

## Second boat
The Outrigged Canoe: [OutriggedCanoe.md](../OutriggedCanoe.md) (approved by him 13 Dec 2026, being built).

## To pull in
Material for this category that still lives elsewhere (Dave 5 Dec 2026: "anything spread out in other documents should eventually be pulled into the proper documents"). Move it here in later docs PRs and leave a pointer in the old place.
- Sea fog: [fog_pools_and_sea_fog.md](../fog_pools_and_sea_fog.md)
- Fishing pages: [Fishing](FISHING.md)
- Master items s3.11 lists "Boats/Ships" as deliberately excluded (12 Nov 2026), and s3.13 keeps the ship Captain's Table as future: Dave's 5 Dec ideas reopen this; nothing is approved yet. [DYNASTY_MASTER_ITEMS.md](../DYNASTY_MASTER_ITEMS.md)

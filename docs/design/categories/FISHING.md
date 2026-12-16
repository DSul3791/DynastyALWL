# Fishing designs

Fishing spots, rods, spears and fish traps.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
- 5 Dec 2026, 2:08 PM Halifax: "a better fishing rod. yes we can have one for each tier like a primative fishing rod, a good fishing rod, a quality fishing rod, the same for fishing traps, better traps catch bigger and more fish. a primative trap might be ok for catching a couple of fish in the river but would suck for catching bigger fish or lobsters at sea."
- 5 Dec 2026, 2:09 PM Halifax, after asking for tiered fish traps: "this just opened up the idea of having fishing boats to go check fishing traps etc."
- 15 Dec 2026 (TODO F3, lobster or crab pots): "F3 the latest fishing trap covers all of that. it should catch fish, lobster, crabs".

## Decisions
- 5 Dec 2026 (Dave): fishing rods and fish traps in tiers; better traps catch bigger and more fish (built by the thread "Add tiered fishing rods and fish traps", PR #2285).
- 5 Dec 2026, R-FISH-GEAR-TIERS (thread's picks open to Dave's change, FISH-GEAR-1). Numbers in `data/items/fishing.json` gear.

| Gear | Made | Bites or hourly catch | At sea | Fish weight | Big fish held | Trap slots |
|---|---|---|---|---|---|---|
| Primitive fishing rod | by hand: 2 stick, 2 twine, 1 hook | x1 | x0.5 | x1 | 35% | |
| Good fishing rod | by hand: 3 stick, 4 thread, 2 copper nails | x1.15 | x0.85 | x1.15 | 75% | |
| Quality fishing rod | by hand: 1 hardwood board, 6 thread, 2 bronze nails, knife kept | x1.3 | x1 | x1.3 | all | |
| Primitive fish trap | workbench: 10 stick, 4 twine | x1 (12% an hour, 20% baited) | x0.3 | x1 | 25% | 2 |
| Good fish trap | workbench: 8 plank, 2 rope, 4 stone, 20 copper nails | x1.5 | x0.75 | x1.15 | 70% | 4 |
| Quality fish trap | workbench: 6 hardwood board, 4 rope, 6 stone, 30 bronze nails | x2 | x1 | x1.3 | all | 6 |

  Big fish are salmon, pike, carp and cod. A rod too weak for one snaps its line (the fish stays in the water); a trap too weak lets it break out (no catch that hour, the bait stays). The sea catch is herring, mackerel, smelt and cod; the Quality trap also catches lobster and crab at sea (below). Every trap goes in water 0.3 m deep or more with no upper limit, so a later boat could tend traps set far out.

- 15 Dec 2026, R-FISH-TRAP-SHELLFISH (Claude's picks open to Dave's change): no separate pot. The Quality fish trap in sea water catches a lobster or a crab in place of a fish 35% of its catches (lobster 40%, crab 60% of those). Lobster (0.75 kg) and Crab (0.6 kg) are raw food that makes you sick uncooked; at a fire each cooks one for one into Cooked lobster or Cooked crab. Built looks until models come. Primitive and Good traps catch no shellfish.

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-FISH-SHALLOWS
- R-FISH-GOALS
- R-FISH-WEIGHT
- R-BUILD-FISH-TRAP-WATER
- R-FISH-GEAR-TIERS
- R-FISH-TRAP-ROPE
- R-FISH-TRAP-SHELLFISH

## Open questions
1. Boats to check fish traps: an idea he is tracking on the [Seafaring](SEAFARING.md) page. Not built; traps already go in any water 0.3 m deep or more.

## To pull in
Material for this category that still lives elsewhere (Dave 5 Dec 2026: "anything spread out in other documents should eventually be pulled into the proper documents"). Move it here in later docs PRs and leave a pointer in the old place.
- Fishing numbers: data/items/fishing.json, fish_schools.json

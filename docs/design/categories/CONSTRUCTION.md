# Construction designs

Building pieces, walls, roofs, doors, foundations, tents and mine shafts.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
- 5 Dec 2026, wear by tier: "the idea is the lower the tier the less HP and durability it has. each tier up gives more HP and better Durability. Hp is the damage it withstands from attacks, Durability is the damage over time from wear and tear by the elements. all things degrade over time but the top tier could take years to fall apart because of the quality and the materials used to make it. the lowest tier primative should be designed to probably be ok for a week. after a week it will need some upkeep. because the twine and leaves fall apart easy compared to concrete. so if you understand the idea you can build a layered tiered system that works for each tier. upkeep is done using a hammer in repair mode or by hiring NPC character in the future to do the hammer work for you."
- 5 Dec 2026, the same, more: "it should be a game week. thats when it starts to show wear. this is just an example of how it could work. I expect you to improve on this. all items degrade every day, after a week primative stuff has degraded to start showing signs of degradation maybe they are at 75% durability. they keep degrading and when they hit zero they collapse into a rubble that is 50% of the materials it took to make them. if building components like walls, windows, doors, foundations or any furniture or work stations etc are not under a roof they degrade faster. so putting stuff inside a building under some sort of a roof slows down their degradation significantly. things inside under a roof can last multiples of times longer than they can out in the weather and elements. Roofs are the exceptions they don't take any different degradation because they are made to be outside. a primative roof last for a week before showing any degradation and then it just needs a little upkeep."

## Decisions
- 5 Dec 2026 (R-BUILD-TIER-WEAR; the thread's picks, open to Dave's change). Numbers in `data/items/building_wear.json` tiers.
  - Every hammer-built piece wears by its tier: Crude, Rustic, Refined, Sturdy, Superior, Engineered, Fortified. Pieces named by another word take a tier from it (Primitive, Wicker, Straw and Hide are Crude; Log and Wooden Rustic; Stone Sturdy; Improved, Fine, Feather and Wool Refined; Ornate and Advanced Superior; Iron Engineered), and the rest from the hammer their blueprint needs. Vehicles, pipes and water works, mine shafts, braces, garden plots, cages and fire sites keep their own rules.
  - Out in the weather a Crude piece is at 75 percent after one game week (7 real hours) and collapses at four; each tier up lasts twice as long, so Fortified shows wear after 64 game weeks and stands about 5 game years. HP is 100 at Crude and doubles each tier to 6,400.
  - Under a built roof everything but a roof wears 4 times slower. Roofs (panels, corners, gables) always wear at the open rate.
  - At 0 a piece collapses into rubble: half its blueprint materials lie where it stood. A piece that holds things or birds, holds another piece up, frames a door, carries a load or burns fuel stays standing at 0 until that is cleared, so wear never drops what a player keeps.
  - The owner, when on, is told once when pieces show wear and again when they are failing (25 percent). Upkeep is the hammer in Repair mode, at half the blueprint cost times the wear (a Crude wall at 75 percent: about 1 twine, 3 thatch, 1 stick). A hired NPC doing it is left for later.
  - A piece wears only while its owner is on the server, so nobody loses a home to time away. Wear runs on the world clock, so nothing wears while the server is down.
  - A world kept from before this starts every piece's clock at the update. HP is shown when the hammer checks a piece; nothing attacks buildings yet.

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-BUILD-TENT
- R-BUILD-ROOF-65
- R-BUILD-ROOF-INSIDE-CORNER
- R-BUILD-WALL-COSTS
- R-BUILD-TIER-WEAR
- R-BUILD-TIER-LOOKS
- R-BUILD-HAMMER-MENU
- R-BUILD-FISH-TRAP-WATER
- R-CTRL-DOOR-EASY
- R-CRAFT-NAILS
- R-RES-MINE-SHAFTS

## Open questions
None open.

## To pull in
Material for this category that still lives elsewhere (Dave 5 Dec 2026: "anything spread out in other documents should eventually be pulled into the proper documents"). Move it here in later docs PRs and leave a pointer in the old place.
- Master items s3.0 Doors and doorways, Appendix A.structure: [DYNASTY_MASTER_ITEMS.md](../DYNASTY_MASTER_ITEMS.md)
- Buildables plan: [buildables_plan.md](../buildables_plan.md)
- Blueprint gathering: [blueprint_gather_design.md](../blueprint_gather_design.md)
- First foundation, placement and no-spawn: [NO_SPAWN_ZONES.md](../NO_SPAWN_ZONES.md)
- Mine shafts: [MINE_SHAFTS.md](../MINE_SHAFTS.md)
- Plumbing: [PLUMBING_DESIGN.md](../PLUMBING_DESIGN.md)

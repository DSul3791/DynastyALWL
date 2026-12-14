# Construction designs

Building pieces, walls, roofs, doors, foundations, tents, bridges and mine shafts.

Category design document (Dave, 5 Dec 2026; R-TEAM-CATEGORY-DOCS). Add each new thought of Dave's in his words with its date, and each decision with its date; newer lines win. A ruling also goes to `docs/RULINGS.md` by its procedure. Index: [Category design documents](INDEX.md).

## Dave's thoughts
- 5 Dec 2026 (playing 12155): "if your crosshairs are on a blueprint it should be the only thing targetable. you should not be able to target through the blueprint." "I expect the reticle to be looking at my exact target." "you should always be able to hammer on blueprint that are close and we can adjust the hammer to blueprint range over time." "when targeting a blue print it should show its name and what materials it still needs in a list format. I like the current green and red list. style. I don't like the sentence style when it needs one item." (R-BUILD-BLUEPRINT-AIM). 9 Dec 2026: hold E take-down is now a 5 s pie, then let go and E again within 2 s (R-CTRL-TEAR-PIE).
- 5 Dec 2026, 1:34 PM Halifax: "Unstuck is a strong tool incase you get stuck in something but it can't become a tool people use to get into other peoples buildings. so first it needs to check and see if you are actually stuck."
- 5 Dec 2026, 1:35 PM: "I don't know how to address the idea of someone griefing by walling in another character. do you have any suggestions" To the coordinator's three ways (refuse a piece that shuts another player in; unstuck as the safety net; fresh pieces breakable by the stranger beside them), 1:37 PM: "I agree lets use 1 and 2"
- 5 Dec 2026, 1:42 PM: "Wear for Refined, Crude, Engineered and Fortified pieces - the idea is the lower the tier the less HP and durability it has. each tier up gives more HP and better Durability. Hp is the damage it withstands from attacks, Durability is the damage over time from wear and tear by the elements. all things degrade over time but the top tier could take years to fall apart because of the quality and the materials used to make it. the lowest tier primative should be designed to probably be ok for a week. after a week it will need some upkeep. because the twine and leaves fall apart easy compared to concrete. so if you understand the idea you can build a layered tiered system that works for each tier. upkeep is done using a hammer in repair mode or by hiring NPC character in the future to do the hammer work for you."
- 5 Dec 2026, the same, more: "it should be a game week. thats when it starts to show wear. this is just an example of how it could work. I expect you to improve on this. all items degrade every day, after a week primative stuff has degraded to start showing signs of degradation maybe they are at 75% durability. they keep degrading and when they hit zero they collapse into a rubble that is 50% of the materials it took to make them. if building components like walls, windows, doors, foundations or any furniture or work stations etc are not under a roof they degrade faster. so putting stuff inside a building under some sort of a roof slows down their degradation significantly. things inside under a roof can last multiples of times longer than they can out in the weather and elements. Roofs are the exceptions they don't take any different degradation because they are made to be outside. a primative roof last for a week before showing any degradation and then it just needs a little upkeep."

- 5 Dec 2026 (play-testing): "in our design docs we have discussed how to make bridges we need to do that now" (R-BUILD-BRIDGES; the design: [Bridges](../BRIDGES.md)).
- 8 Dec 2026 (QA #84, build 12708): "Only crude building pieces on the hammer context menu should use twine because they are crude and makeshift. the next tier should use planks, copper nails and boards, and the next one should use planks, copper nails, boards and wooden shingles. then planks, copper nails, boards and stone shingles and clay. then some sort of a better version of planks, wooden pins and stone shingles with steel nails maybe. not sure for fortified."

## Decisions
- 22 and 24 Oct 2026 (Dave): bridges are hammer blueprints, each a whole bridge (deck, 1 in 6 ramps at both ends into the ground, supports), 2 m wide, cost by the metre; "make the poles 5 m long from the bottom of the bridge floor and make the ramps go down to whatever that same height is". Low wooden bridges wash out in floods, high stone ones with piers survive. Detail: [Bridges](../BRIDGES.md).
- 6 Dec 2026 (thread's pick, open to Dave's change): the plan's old tier rows read as today's tiers: Crude = Basic log and rope, Rustic = Log, Refined = Fine wood, Sturdy = Mason. The Crude - Log bridge (5 m) is built first, then the Rustic log, Refined board and Sturdy stone bridges at 5, 10 and 20 m with their cribs, trestles and piers.
- 5 Dec 2026 (Dave): unstuck first checks that the player is truly stuck, and never becomes a way into other people's buildings.
- 5 Dec 2026 (Dave, way 1): the server refuses a wall or door that would leave another player, not in the builder's clan, with no way to walk out.
- 5 Dec 2026 (Dave, way 2): a player shut in by someone else's pieces passes the stuck check, and unstuck sets them down outward on open ground, never into a building.
- 5 Dec 2026 (Dave, way 3 not chosen): nobody gets the right to take down another player's pieces.
- Being built by the thread "Make unstuck safe from misuse", which records the ruling line.
- 5 Dec 2026 (Dave): building pieces wear by tier. HP is what a piece withstands from attacks, durability is wear from the elements; both rise with each tier; (12 Dec 2026, replaced: all tiers now wear the same; the 12 Dec 2026 line below). Upkeep is a hammer in repair mode, or a hired NPC later. Being built by the thread "Build tiered wear and upkeep for buildings".
- 5 Dec 2026 (R-BUILD-TIER-WEAR; the thread's picks, open to Dave's change). Numbers in `data/items/building_wear.json` tiers.
  - Every hammer-built piece wears by its tier: Crude, Rustic, Refined, Sturdy, Superior, Engineered, Fortified. Pieces named by another word take a tier from it (Primitive, Wicker, Straw and Hide are Crude; Log and Wooden Rustic; Stone Sturdy; Improved, Fine, Feather and Wool Refined; Ornate and Advanced Superior; Iron Engineered), and the rest from the hammer their blueprint needs. Vehicles, pipes and water works, mine shafts, braces, garden plots, cages and fire sites keep their own rules.
  - Real time (Dave 12 Dec 2026): every tier wears the same ("they all last about the same. the higher tier makes the look nicer and gives them more hitpoints"). With no roof over it a piece collapses after about 3 real months untended (2187.5 game days); under a built roof after about a real year, first showing wear (92 percent) after about a real month. Hit points are 100 at Crude and double each tier to 6,400; they are for later damage (ships, enemies, collisions). The hammer in Repair mode shows the hit points left and the condition percent.
  - Under a built roof everything wears 4 times slower. Roofs (panels, corners, gables) never wear (Dave 8 Dec 2026, QA #88: "Rooves should never degrade. They are the thing that slows down degredation"); a wall holding a roof up never collapses while the roof is on it.
  - At 0 a piece collapses into rubble: half its blueprint materials lie where it stood. A piece that holds things or birds, holds another piece up, frames a door, carries a load or burns fuel stays standing at 0 until that is cleared, so wear never drops what a player keeps.
  - The owner, when on, is told once when pieces show wear and again when they are failing (25 percent). Upkeep is the hammer in Repair mode, at half the blueprint cost times the wear (a Crude wall at 75 percent: about 1 twine, 3 thatch, 1 stick). A hired NPC doing it is left for later.
  - A piece wears only while its owner is on the server, so nobody loses a home to time away. Wear runs on the world clock, so nothing wears while the server is down.
  - A world kept from before this starts every piece's clock at the update. HP is shown when the hammer checks a piece; nothing attacks buildings yet.
- 8 Dec 2026 (QA #84): Rustic and Refined pieces no longer take twine; each twine became 8 Copper nails. Their other materials are unchanged for now (Rustic still logs and bark shingles); the rest of his tier list (planks and boards for Rustic, stone shingles and clay for the tier above) is open.
- 8 Dec 2026 (QA #84, his full list): Rustic pieces are planks, Hardwood boards and Copper nails (logs split half planks, half boards; bark shingle roofs become boards); Refined pieces planks, boards, Copper nails and Wooden shingles on the roofs; Sturdy roofs add Copper nails and Clay to their Stone shingles; Superior roofs are Hardwood boards, Carved stone shingles, Wooden pins and Steel nails (the "better" planks and shingles). Walls, doorways and gables keep R-BUILD-WALL-COSTS; doors, Engineered and Fortified unchanged ("not sure for fortified").
- 14 Dec 2026 (coordinator's reading, open to Dave's change): every Refined piece takes Copper nails or better, as his 8 Dec list says. The walls, doorways and gables (48 bronze since 5 Dec) and the bridges (iron nails) follow it. The Refined chicken coop takes 2 Hardwood boards instead of thatch.

## Standing rulings
Each line is in [RULINGS.md](../../RULINGS.md); search it for the key.
- R-BUILD-TENT
- R-BUILD-BRIDGES
- R-BUILD-ROOF-65
- R-BUILD-ROOF-INSIDE-CORNER
- R-BUILD-WALL-COSTS
- R-BUILD-TIER-WEAR
- R-BUILD-TIER-LOOKS
- R-BUILD-HAMMER-MENU
- R-BUILD-BLUEPRINT-AIM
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

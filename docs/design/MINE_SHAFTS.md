# Mine shafts

**Status: stage 1 BUILT on its branch (4 Dec 2026), not yet played.** Dave's words are in `docs/RULINGS.md` R-RES-MINE-SHAFTS. Earlier plan: `ORE_VEIN_MINING.md` (its free pick tunnelling is replaced by this; its 17 Nov answers stand: players dig first, no mine carts or rails, Handcarts haul).

## How it plays
- **Finding ore.** Follow ore stones up a river to their source outcrop (already in the game). Every copper, tin and iron source has a vein running into the hill from its middle (uphill), its line starting 1 m under the ground there and falling 0.05 to 0.15 m a metre, ore within 1.5 m of it, 120 to 300 m long (`boulders.json` distribution `mine_veins`, `resource_context.gd` `_metal_veins`).
- **Placing.** Hammer blueprint "Mine shaft" (category Stairs, ladders and supports; a Beam's cost: 4 lumber, 1 twine, 1 stick). The ghost is the section's green box at the turn you face and the tilt you look (30 degrees each way at most: Dave 4 Dec 2026, "The maximum slope for any tunnel must be such that characters can still walk on it. It can never be so steep they fall or slide."; the player slides past 45 degrees, so 30 leaves a margin for the rough floor, and the 5 degree turns can never add past it). Within 2.5 m of an open end of a standing section it snaps there, turned and tilted from it by up to 5 degrees as you look round; the middle of each side wall is an open end too, for a side tunnel, which starts level. Tilt is front to back only; side to side is always level.
- **The guide.** A placed section is a green see-through box 2 m long, 2 m wide, 2.4 m tall. While you stand inside it, its walls act like a ruler (Dave 4 Dec 2026: "When inside the guide box the box translucent walls act like a ruler to stop you excavating material outside the box. But if you are outside the box you can still manipulate the terrain"): your shovel or pick dig is kept to it: at most 0.7 m across, never under its floor, at most 0.2 m past a wall, end or roof (so every corner can be reached). Each dig gives what it dug: ore inside a vein (copper and tin with a pick, iron with a bronze or better pick; a shovel or too soft a pick breaks it to stone with a word), stone in rock deeper than 1.5 m, else the ground's own shovel yield. Gold, silver and gem pockets open as from any dig. Standing outside every guide, digging is ordinary digging, into a guide's ground too, and that guide's number still falls. Once a section is done its green box is gone and the ground round it digs as normal. Dirt and rock dig faster than ore (Dave 4 Dec 2026, "say 20%"): a stroke that cuts into a vein with a pick that takes it waits 20% longer (boulders.json mine_veins ore_slower), and a shovel or too soft a pick digs only up to the vein, so the ore is left standing for a pick (`server_mines.spare_ore`). Ore left standing does not weaken a section: its supports hold from placing whatever is dug. The ground has no ore material yet, so a vein looks like the ground round it until a picture pass gives it a look.
- **The counter.** Standing in a guide, the status strip left of the hotbar shows a shovel with the share left to dig (counted on 150 points through the box, through every saved dig and fill).
- **Finished.** At 10% or less left, with its timbers in (the hammer fills it like any blueprint), the rest is cut to the shape (rough walls, a flat dug floor), its last ore and stone go to whoever finished it, and it is drawn with two timber sets.
- **Supports.** From the moment it is placed it holds the ground as a Beam does (`structures.json` mine_shaft `support` = timber_set's), wearing and repaired by the general wear rule (`DESIGN_IDEAS.md` 11.2). The tunnel watch's cave-in rules apply to anything dug outside the sections.

## Code
`src/shared/mine_shaft.gd` (frame, snap, clamp, share left, finish cut, vein test: shared by server, ghost and test), `src/stream/server_mines.gd` (placing, digs, yield, finish), hooks in `server_items.gd` (`_place`, `_dig`, `_mine`, `_gather_site`, `_struct_extra`, `_edit_blocker`), `src/client/mine_shaft_look.gd`, the ghost in `held_item.gd` (`_mine_ghost`), rows and the counter in `inventory_view.gd`, the strip row `data/ui/status_strip.json` "mine". Test: `src/worldgen/tools/test_mine_shaft.gd`. No protocol version change (PROTOCOL.md under 78).

## Thread's picks (PROVISIONAL, open to Dave's change)
| ID | Choice | Value |
|---|---|---|
| MS-1 | Section size | 2 m long, 2 m wide, 2.4 m tall; tilt up to 30 degrees (walkable, Dave's ruling) |
| MS-2 | Vein shape | from each copper, tin and iron source, uphill, 120-300 m, 1.5 m radius, dip 0.05-0.15 |
| MS-3 | Ore per dig in a vein | 6 to 10 (about one Handcart load a section) |
| MS-4 | Stone per dig in rock | 1 to 2 |
| MS-5 | Dig in a guide | radius 0.7 m, 0.2 m past the walls at most |
| MS-6 | Finished look | two timber sets a section; no floor boards (the dug floor) |

## Not in stage 1
Ground tint inside the box beyond the green box itself; floor boards; vertical shafts with ladders (left out: Dave's walkable-slope ruling is about tunnels; whether a ladder shaft is allowed is his question); a Handcart check in tunnels and up ramps (played); veins for coal and salt; the vein's outcrop line on the surface beyond its source rocks.

# New wall sizes, gables and Roof 65 (plan for Dave's review)

Status: PLAN ONLY. No code is changed until Dave approves this document.
Date: 14 Dec 2026. Thread "Add sloped gable wall pieces".

## 1. Dave's decisions (13-14 Dec 2026)

| # | Decision | Dave's words |
|---|---|---|
| D1 | Every tier has three walls: 2x1, 2x2 and 2x4 (width x height, metres). | "I want a 2x1, a 2x2 and a 2x4." |
| D2 | Every current wall becomes the 2x4 of its tier. | "all the current walls will change to a 2x4 of their tier." |
| D3 | One Gable 45 and one Gable 65 per tier. A gable is one wall wide (2 m). | "gable pieces should be one for 65 and one for 45"; "the gable is to be the same width as one wall." |
| D4 | Gable 45 rises 2.0 m and matches the 2x2 wall. | "the 45 gable will need a half wall sized"; "same size as the gable." |
| D4b | The gap filler is as tall as one gable. | "the filler is the same height as one gable." |
| D5 | Roof 65 and Gable 65 change to 26.6 deg from flat. Gable 65 rises 1.0 m and matches the 2x1 wall. | "then make it 26.6deg"; "if you use a 65deg gable or roof you need to match it with a quarter height wall." |
| D6 | The player stacks 2x2 and 2x1 walls to fill the gap under a gable. | "the player can use that piece stacked to fill holes." |
| D7 | Doorways exist only as 2x4. | "door frames can only be 2x4 walls" |
| D8 | Windows exist as 2x2 and 2x4. | "window frames can go in 2x2 and 2x4 format" |
| D9 | Every other building piece is reviewed and adjusted to the new wall sizes. | "all other building pieces must be reviewed and adjusted for the new wall sizes." |

Names stay "Roof 65" and "Gable 65" (R-BUILD-ROOF-65 keeps the name; the slope changes from 25 deg to 26.6 deg from flat).

## 2. Sizes now and after

All walls are 2 m wide. A player is about 1.8 m tall.

| Piece | Now | After |
|---|---|---|
| Wall | 2.4 m tall | Wall 2x4: 4.0 m tall |
| Wall 2x2 | none | 2.0 m tall (new) |
| Wall 2x1 | none | 1.0 m tall (new) |
| Doorway (single, double, arched, double arched) | 2.4 m tall | 4.0 m tall. The opening stays the same size; wall fills the space above it. |
| Window | 2.4 m tall | Window 2x4: 4.0 m tall, opening at the same height as now. |
| Window 2x2 | none | 2.0 m tall (new). Opening from 0.6 m to 1.6 m. |
| Door (56 pieces) | fits the opening | No change. The openings do not change. |
| Gable 45 | 2 shapes: triangle 2.0 m, second-row shape 4.0 m | One triangle, 2 m wide, 2.0 m tall. |
| Gable 65 | 2 shapes: triangle 0.93 m, second-row shape 1.87 m | One triangle, 2 m wide, 1.0 m tall. |
| Roof 45 panel, corner, inside corner | rise 2.0 m per 2 m row | No change. |
| Roof 65 panel, corner, inside corner | 25 deg, rise 0.93 m per row | 26.6 deg, rise 1.0 m per row. |
| Pillar | 2.4 m tall | 4.0 m tall (holds a ceiling at the wall top). |
| Stairs | rise 2.4 m in 10 steps, 2.4 m long | Rise 4.0 m in 16 steps of 0.25 m, 4.0 m long (45 deg). |
| Storey (floor to floor) | 2.4 m | 4.0 m. Clear height under a ceiling: about 3.8 m. |

## 3. Review of every building piece (D9)

| Piece | Change | Why |
|---|---|---|
| Foundations, tall foundations, floors | None | They are under the walls. |
| Ceilings | None to the piece. It sits on the wall top, so it is 1.6 m higher. | Follows the wall. |
| Walls 2x4 | Height 4.0 m | D2 |
| Walls 2x2, 2x1 | New, 7 tiers each | D1 |
| Doorways (35 pieces) | Height 4.0 m | D7 |
| Doors (56 pieces) | None | The opening does not change. |
| Windows 2x4 (7 pieces) | Height 4.0 m | D8 |
| Windows 2x2 | New, 7 tiers | D8 |
| Gables | One shape per slope, 26.6 deg for 65 | D3-D5 |
| Roof 65 panels, corners, inside corners | 26.6 deg | D5 |
| Roof 45 pieces | None | Rise 2.0 m already matches the 2x2 wall. |
| Pillars (7) | Height 4.0 m | They hold a ceiling at the wall top. |
| Stairs (6) | Rise 4.0 m, length 4.0 m | One storey is 4.0 m. |
| Ladder | Check that it reaches 4.0 m. | One storey is 4.0 m. |
| Battlement (Fortified wall top) | None. It sits on any wall top. | Follows the wall. |
| Fences, gates, railings | None | They do not join walls. |
| Wall lanterns, shelves, racks, hung items | None. They stay at the same height on the wall face. | A taller wall has more face. |
| Stations and furniture | None | They stand on floors. |
| Bridges, rafts, sleighs | None | Not walls. |

No NPC camp, goblin den or start shelter uses wall pieces (checked in data and server code). They do not change.

## 4. How the pieces fit together

1. A wall of any size stands on a foundation edge, a ceiling edge or the top of another wall. This is how walls stack now.
2. A gable stands on the top of any wall (2x4, 2x2 or 2x1). It is one triangle and rises toward the roof above it.
3. Under the first roof row the gable goes straight on the wall top.
4. Under a higher roof row the player first stacks walls up to that row, then puts the gable on top:
   - Roof 45: one Wall 2x2 for each row below. Example: under row 2, one Wall 2x2, then the Gable 45.
   - Roof 65: one Wall 2x1 for each row below. Example: under row 3, two Wall 2x1 (or one Wall 2x2), then the Gable 65.
5. The fit is exact: Gable 45 = 2.0 m = Wall 2x2. Gable 65 = 1.0 m = Wall 2x1.
6. The wheel turns through walls, doorways and windows of the held tier, as now (2x2 and 2x1 join that group).

Example: Dave's house, 4 walls wide, Roof 65, 2 rows a side. Each end wall needs 4 Gable 65 and 2 Wall 2x1.

## 5. Models

All Meshy wall, doorway and window models are 2.4 m tall. Stretching them makes the logs and bricks look wrong. Plan:

1. Wall 2x2 model: the lower 2.0 m of the tier's wall model, cut along a log or course line and closed on top.
2. Wall 2x1 model: the lower 1.0 m, cut the same way.
3. Wall 2x4 model: two Wall 2x2 models, one on the other. It looks the same as two stacked 2x2 walls.
4. Doorway and Window 2x4: the current 2.4 m model, with a 1.6 m cut wall piece on top.
5. Window 2x2: cut from the window model around its opening. If it looks wrong, a new Meshy model (about 30 credits each, 7 tiers).
6. Gable 45: the current first-row gable model (already 2.0 m). Gable 65: the current model, made 7% taller (0.93 m to 1.0 m).
7. Roof 65 panels, corners, inside corners: the current models, made 7% taller.
8. The cuts are made by a tool script in the repository. No Meshy credits are needed except item 5 if the cut fails.
9. Lane A takes pictures of every tier before merge.

Without the model files (Lane B, tests) the game draws its own built looks, as now, at the new sizes.

## 6. Costs

By wall area. Today's wall cost is the base.

| Piece | Cost |
|---|---|
| Wall 2x4 | today's wall x 1.67, rounded up |
| Wall 2x2 | today's wall x 0.83, rounded up |
| Wall 2x1 | today's wall x 0.42, rounded up |
| Doorway 2x4, Window 2x4 | today's piece x 1.67, rounded up |
| Window 2x2 | today's window x 0.83, rounded up |
| Gable 45 | half a Wall 2x2 (a triangle of the same box) |
| Gable 65 | half a Wall 2x1 |
| Pillar | today's x 1.67 |
| Stairs | today's x 1.67 |

Walls built from a kit recipe (for example Rustic wall from the log wall kit) keep the recipe; the kit amount changes by the same factor.

## 7. Saved worlds (live world and test worlds)

At the first load after the update, the world is changed once (a flag in the save header stops a second run). Nothing is removed.

1. Every wall, doorway and window keeps its place and grows to 4.0 m.
2. Every piece that stands on a wall top moves up 1.6 m for each old wall under it: ceilings, upper storey walls, roofs, gables, pillars on upper floors, and things on upper floors (stations, furniture, chests and what is in them).
3. The count is by the walls under the piece, not by plain height, so a high roof row moves with its wall top.
4. Roof 65 pieces move to the new 1.0 m row heights.
5. Old second-row gable shapes stay where they are and stay drawn. The hammer no longer offers them.
6. Old stairs stay where they are at their old size, so they no longer reach the next floor. The player replaces them. (Other choice: the load step swaps each old stair for the new one at the same base.)
7. Walls stacked to fill a gable end (Dave's present way) grow too, so they push through the roof. The player replaces them with gables and 2x2 or 2x1 walls.

Players and pieces inside a house at load stay on their floor; the floor moves with them.

## 8. Pull requests, in order

1. PR 1, gables and small walls: one triangle per slope; Roof 65 and Gable 65 at 26.6 deg; Wall 2x2 and Wall 2x1 for 7 tiers; models for these; Roof 65 saved pieces moved (item 7.4).
2. PR 2, the 4 m storey: walls, doorways, windows 2x4; Window 2x2 for 7 tiers; pillars and stairs; ladder check; costs; models.
3. PR 3, saved worlds: the one-time load step in section 7, with a test that loads a saved two-storey house.

PR 2 and PR 3 go to dev together, so no dev build has 4 m walls without the load step.
Each PR follows the dev gate (TEST_GATES.md): review, Lane B tests, Lane A pictures.

## 9. Numbers

New items, blueprints and structure states (reserved in NUMBER_RESERVATIONS.md when coding starts):
- PR 1: 14 (Wall 2x2 and Wall 2x1, 7 tiers).
- PR 2: 7 (Window 2x2, 7 tiers).
Existing walls, doorways, windows, pillars and stairs keep their numbers and ids.

## 10. Risks and points to check

1. Draw cost: a Wall 2x4 drawn as two 2x2 models doubles the triangles of each wall. The GTX 1050 tester must still run Low. Lane A measures a 20-wall house before merge.
2. A 4.0 m room is tall. Torches, lanterns and fires light a bigger space, so rooms may look darker. Check in Lane A pictures.
3. Shelter and warmth: the cover rule is "roof straight above", so taller walls do not change it. Tests that use 2.4 m are updated.
4. The live world changes at the first load after the release. The release and the world are Dave's decision, as always.
5. Pattern line-up: a Wall 2x2 on a Wall 2x4 shows the same log courses only if the cut follows a course line. The cut tool picks the nearest course line and scales the piece by at most 5% to reach exactly 2.0 m or 1.0 m.
6. Roof corners and inside corners at 26.6 deg: their models are made 7% taller, the same as the panels, so the edges still meet.
7. A gable with no roof above it rises toward the player's left. R turns it half round.
8. Ladders: the ladder look is a fixed length now. It must reach a 4.0 m floor, or a ladder piece stacks.
9. Builders who stacked walls to close a gable end (as in Dave's pictures) must rebuild that end after the update.

## 11. Questions for Dave

1. Section 7.6: old stairs. Leave them for the player to replace (plan), or swap them automatically?
2. Section 2: Window 2x2 opening from 0.6 m to 1.6 m. Is that right?
3. Names in the hammer list: "Rustic - Wall 2x4", "Rustic - Wall 2x2", "Rustic - Wall 2x1", "Rustic - Window 2x4", "Rustic - Window 2x2", "Rustic - Doorway". Is that right?
4. Pillars: only 4.0 m, or also 2.0 m pillars?

# New wall sizes, gables and Roof 65 (plan for Dave's review)

Status: APPROVED by Dave, 14 Dec 2026 ("yes to everything else"), except question 4 (pillar names, section 14), which is open. Build in the PR order of section 8.
Dave approved the outcomes: section 1 and his answers in section 14. The implementation steps (functions, tool steps, load-step rules, tests) are the thread's proposals. A coder may change a step if the outcome stays the same; record the change in this file.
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
| D10 | Foundations must be wide enough for the new walls. | "we also need to make sure foundations are wide enough for our new walls." |
| D11 | A gable attaches under a roof panel with no wall under it. The player then puts walls under the gable to fill the gap. | "its important to note you can attach a gable to a roof without a wall under the gable, so then you can put the wall under the gable to fill the gap." |
| D12 | Pillars come in 1 m, 2 m and 4 m. A pillar attaches under ceilings and walls, so the player builds pillars down to the ground. A pillar placed on the ground finds the snap point above it and snaps up under it. | "pillars need a 1,2,4m version and should be able to attach under things like ceilings and walls so you can build them down to the ground. if you place one on the ground and there is a snap point above it it should find the snap point and snap under it." |

The names "Roof 65" and "Gable 65" do not change (R-BUILD-ROOF-65 uses these names). The slope changes from 25 deg to 26.6 deg from flat, which is 63.4 deg from upright, not 65. The name is a label, not a measurement. In `structures.json` write `slope_deg` 26.565 (the angle whose rise is exactly 1.0 m over 2 m; `placement_rules.gd` `roof_panel_rise`). The value 26.6 gives 1.001 m, and the error adds up row by row.

## 2. Sizes now and after

All walls, single doorways and windows are 2 m wide. Double doorways (plain and arched) are 4 m wide. A player is about 1.8 m tall.

| Piece | Now | After |
|---|---|---|
| Wall | 2.4 m tall | Wall 2x4: 4.0 m tall |
| Wall 2x2 | none | 2.0 m tall (new) |
| Wall 2x1 | none | 1.0 m tall (new) |
| Doorway (single, double, arched, double arched) | 2.4 m tall | 4.0 m tall. The opening stays the same size; wall fills the space above it. |
| Window | 2.4 m tall, opening from 0.9 m to 1.7 m (1.8 m on log and thatch) | Window 2x4: 4.0 m tall, opening at the same height as now. |
| Window 2x2 | none | 2.0 m tall (new). Opening at the same height as Window 2x4 (see question 2). |
| Door (28 doors, 56 structure states with the open twins) | fits the opening | No change. The openings do not change. |
| Gable 45 | 2 shapes: triangle 2.0 m, second-row shape 4.0 m | One triangle, 2 m wide, 2.0 m tall. |
| Gable 65 | 2 shapes: triangle 0.93 m, second-row shape 1.87 m | One triangle, 2 m wide, 1.0 m tall. |
| Roof 45 panel, corner, inside corner | rise 2.0 m per 2 m row | No change. |
| Roof 65 panel, corner, inside corner | 25 deg, rise 0.93 m per row | 26.6 deg, rise 1.0 m per row. |
| Pillar | 2.4 m tall | Pillar 4 m: 4.0 m tall (the old pillar). New: Pillar 2 m and Pillar 1 m (D12). |
| Stairs | rise 2.4 m in 10 steps, 2.4 m long | Rise 4.0 m in 16 steps of 0.25 m, 4.0 m long (45 deg). |
| Storey (floor to floor) | 2.4 m | 4.0 m. Clear height under a ceiling (0.12 m thick): 3.88 m. |

## 3. Review of every building piece (D9)

| Piece | Change | Why |
|---|---|---|
| Foundations, stacked foundations, floors | None | Width does not depend on wall height (D10, section 11 item 4). |
| Ceilings (floor pieces laid on wall tops, `piece_kind` "floor") | None to the piece. It sits on the wall top, so it is 1.6 m higher. | Follows the wall. Width: section 11 item 4. |
| Walls 2x4 | Height 4.0 m | D2 |
| Walls 2x2, 2x1 | New, 7 tiers each | D1 |
| Doorways (28: single, double, arched, double arched, 7 tiers) | Height 4.0 m | D7 |
| Doors (28, 56 states) | None | The opening does not change. |
| Windows 2x4 (7 pieces) | Height 4.0 m | D8 |
| Windows 2x2 | New, 7 tiers | D8 |
| Gables | One shape per slope, 26.6 deg for 65. Fortified gables get `footprint_z` 0.3 (now 0.25), the same as the Fortified wall under them. | D3-D5; the gable face lines up with the wall face. |
| Roof 65 panels, corners, inside corners | 26.6 deg | D5 |
| Roof 45 pieces | None | Rise 2.0 m already matches the 2x2 wall. |
| Pillars (7) | Height 4.0 m; new 2 m and 1 m pillars (14) | D12. A ceiling still snaps to wall tops only, not to pillar tops. |
| Stairs (6) | Rise 4.0 m, length 4.0 m (`footprint_z` 2.4 to 4.0) | One storey is 4.0 m. |
| Ladder | Look grows from 2.4 m to 4.0 m. It has no climb code now (`piece_look.gd` `ladder()`). | One storey is 4.0 m. |
| Battlement (Fortified wall top) | None. It sits on any wall top. | Follows the wall. |
| Fences, gates, railings | None | They do not join walls. |
| Wall lanterns, shelves, racks, hung items | None. They stay at the same height on the wall face. | A taller wall has more face. |
| Stations and furniture | None | They stand on floors. |
| Fireplace | None in PR 2. Its own chimney rises to at least 9 m, clear of a 1-storey 45 degree roof, and grows in 1 m sections above a taller roof or ceiling (Dave 18-19 Dec 2026, R-BUILD-FIREPLACE-FIRE). | It stands against a wall. |
| Ruins (`server_ruins.gd`) | None. They use stone walls, windows and an arched doorway, so they become 4.0 m tall. Ruins are not saved, so no load step is needed. | Follows the wall. |
| Bridges, rafts, sleighs | None | Not walls. |

No NPC camp, goblin den or start shelter uses wall pieces (checked in data and server code). They do not change. Ruins are the only generated places that use wall pieces (row above).

## 4. How the pieces fit together

1. A wall of any size stands on a foundation's wall point at the foundation top, a ceiling top or the top of another wall (as now: `snap` with `storey_tops_at`). New (D11): it can also hang under a gable, with its top on the gable's foot (item 10).
2. A gable is one triangle. It goes in one of two places (D11):
   - on the top of any wall (2x4, 2x2 or 2x1), doorway or window (all `piece_kind` "wall", as now);
   - under the side of a roof panel of its own slope, with no wall under it. Its sloped top meets the panel's side; its foot is level with the panel's low edge.
3. Under the first roof row the two places are the same point: the gable is on the wall top and under the panel.
4. Under a higher roof row the player fills the gap under the gable with walls, before or after the gable is put up (D6, D11):
   - Roof 45: one Wall 2x2 for each row below. Example: under row 2, one Wall 2x2.
   - Roof 65: one Wall 2x1 for each row below. Example: under row 3, two Wall 2x1 (or one Wall 2x2).
5. The fit is exact: Gable 45 = 2.0 m = Wall 2x2. Gable 65 = 1.0 m = Wall 2x1. So a filler wall put on the wall top below also meets the gable's foot.
6. Wall 2x2, Wall 2x1 and Window 2x2 copy these fields of the tier's wall (or window) row in `structures.json`, and no others: `footprint_x` 2.0, `footprint_z` 0.25 m (Fortified 0.3 m), `piece`, `piece_kind`, `variant_group`, `blocks_walk`, `material`, `max_rise_m`, `sound`, `cap_per_chunk`, `clears_grass`. They get their own `kit`, `item`, `state`, `look`, `height_m`, `note` and `cost` (section 6), and no `recipe`. `kit` and `item` are the new piece's own id, as on the gable rows (`log_gable`): no `_kit` item and no recipe.
7. The wheel turns through walls, doorways and windows of the held tier, as now. The new pieces join it through the `"variant_group": "wall"` copied in item 6.
8. The gable pick (`placement_rules.gd` `roof_gable_pick`) always gives the one triangle shape. It no longer picks the second-row twin (`slope_twin`, the `_2` states). Remove `slope_twin` from the gable rows only. Roof corners use `slope_twin` for their 65 shape (`roof_hip_pick`) and keep it. Keep the `_2` structure rows (section 7 item 5). The `_65_2` rows also get `slope_deg` 26.565, so old second-row gables still meet the moved Roof 65.
   The pick looks at two kinds of candidate point (D11):
   - each 2 m wall cell top (as now). Its rising way comes from a panel over the cell at `k` = 1 or 2 (as now), else the player's left.
   - new: each side of each roof panel of the gable's slope (the existing `slope_deg` test). The point is the panel's middle moved `half_x` (1 m) across to that side, at the panel's middle height minus half its rise (`roof_panel_rise`). The rising way is the panel's (its -Z).
   The candidate nearest the cursor across the ground wins. Of points within `ANCHOR_TIE_M` across the ground, the one nearest the cursor's height wins (as now). So a wall top under a row 2 panel and the panel's side are both offered; the player aims high for the panel. Under a row 1 panel both candidates are the same point. It returns [] only when no wall cell and no panel side is within `ANCHOR_REACH_M`.
   The server's refusal text (`server_items.gd`, "A gable end stands on a wall top.") becomes "A gable end stands on a wall top or under a roof panel's side."
9. Each wall, doorway, window, pillar, stair and gable row in `structures.json` gets its own `height_m` (old `_2` gable rows: 4.0 for Gable 45, 2.0 for Gable 65). PR 1 adds it to the new walls and the gables; PR 2 adds it to all other rows in this list. Keep `WALL_HEIGHT_M` at 2.4 m: it is the default height for every other piece row without `height_m` (`placement_rules.gd` `_box`, wall tops, roof rests).
10. A wall hangs under a gable (D11). In `snap`, where a wall on a foundation's wall point gets its heights from `storey_tops_at`, add one height for each gable on that point's line: the gable's foot minus the wall's own `height_m`. Use a small new function beside `storey_tops_at` (gable rows only, the same "on this run" test as its wall branch). Offer only heights at or above the foundation point. The cursor's height picks, as now. A wall that would overlap the wall under it (a Wall 2x2 in a 1 m gap) is refused by the existing `keeps_off` "overlap" rule. Limit: as every wall now, a hung wall goes only on the line above a foundation's wall point. A gable over an overhang, or over a ceiling hung past the foundation (R-BUILD-CEILING-REACH), with no foundation wall point under it, gets no hung wall.
11. Support for hung pieces (D11). A gable under a panel rests on the panel above it. A wall under a gable rests on the gable above it. Three server checks skip pieces above, so each must keep them for these two cases:
   - `_holds_up`: it asks only pieces higher than `base`. Also ask gables and walls lower than `base` when `base` is a roof panel or a gable. Take-down of a panel or a gable that alone holds a hung piece is then refused, as for any held piece.
   - `_rests_on` ("nothing above it holds it up") and `_site_waits_on_base` (rows above it are left out): when the piece is a gable or a wall, keep the rows above it. One finished support is enough. A gable site waits only when no finished piece holds it alone (the existing test: snap with the built pieces only). So a gable site on a finished wall top does not wait for the panel site above it; a gable site under a panel site, with no finished wall under it, waits for the panel (R-BUILD-BLUEPRINT-ORDER).
   - No loop of support. A hung wall (a wall whose foot is not on a foundation point, a ceiling top or another wall's top) gives no top: no roof panel, ceiling, gable or wall rests on it. Only the wall row is tested, one level (the same rows `snap` has). Without this, a panel could rest on a wall that hangs from a gable that hangs from the same panel, with no path to the ground. With it, every support chain ends on a foundation or the ground.
   - Wear: a worn-out panel or wall that holds a hung piece stays standing at 0 (`_wear_fall` asks `_holds_up`, so the change above covers it). Gables never wear (section 6), so a hung wall never falls by wear of its gable.

Example: Dave's house, 4 walls wide, Roof 65, 2 rows a side. Each end wall needs 4 Gable 65 and 2 Wall 2x1. The player can put the 2 upper gables under the row 2 panels first, then the 2 Wall 2x1 under them.

### Pillars (D12, PR 2)

1. Pillar points are the same as now: the corner and edge points of foundations, floors and ceilings (`pillar_anchors`), on the 2 m grid.
2. A pillar stands on a pillar point at the top of a foundation, floor or ceiling, as now. New: it also stands on the top of another pillar (stack up).
3. New: a pillar hangs under things. Its top goes on a pillar point at the underside of a ceiling, at the bottom of a wall (a wall on a ceiling edge or on another wall), or at the bottom of another pillar (stack down).
4. New: a pillar placed on the ground looks straight up for a hang point (item 3) within 6 m above the cursor. If it finds one, it snaps up under it. If not, it stands on the ground as now. Which point wins: only points within `ANCHOR_REACH_M` across the ground; the nearest across the ground wins, and within `ANCHOR_TIE_M` the lowest. So the first floor above wins, never a point above it. A point with a pillar already under it is skipped. Then item 5 applies: if more than half the pillar is under the ground, the hammer refuses it.
5. The last pillar of a stack down can go into the ground. Up to half its length may be under the ground (as fence posts, `POST_FOOT_M`). If more than half would be under the ground, the hammer refuses it and the player uses a shorter pillar.
6. A hanging pillar holds only itself. It does not hold up the ceiling or wall above it.
7. Take-down: as gables and walls (section 4 item 11), the server refuses to take down a ceiling, wall or pillar that alone holds a hung pillar, so no pillar is left in the air. `_holds_up` also asks pillars lower than `base`. The player takes a hung stack down from its lowest pillar up.

## 5. Models

All Meshy wall, doorway and window models are 2.4 m tall. Stretching them makes the logs and bricks look wrong. Plan:

1. Wall 2x2 model: the lower 2.0 m of the tier's wall model, cut along a log or course line and closed on top.
2. Wall 2x1 model: the lower 1.0 m, cut the same way.
3. Top piece: a 1.6 m band of the tier's wall model, taken from the upper part under its top edge (not the lower part, so a base skirt or ground weathering does not show again at 2.4 m), cut the same way. A double doorway uses two top pieces side by side (4 m).
4. Wall 2x4, doorways (all four kinds, 4.0 m tall) and Window 2x4: the current 2.4 m model with the top piece on it. If the 2.4 m model has a top edge (a coping slab, a cap log), the tool cuts it off first, so no cap shows at the joint. A plain wall is then scaled to exactly 2.4 m. A doorway or window is never scaled: its opening keeps its size, so the doors still fit. Its top piece is cut to the height that ends at 4.0 m. The tool joins them into one GLB file, so each `model_files.json` row keeps one file. The joint is at 2.4 m, or a few cm lower on a doorway or window with a cut cap; Lane A checks a row of walls, doorways and windows.
   Cut rules for the tool (items 1 to 5): close each cut face with a flat cap, so no hollow inside shows; keep the UVs and normals of the faces it keeps; give the cap the texture of the cut course. Collision comes from the built look's solids (below), not from the model.
5. Window 2x2: the lower 2.0 m of the window model. The opening stays at its current height (top 1.7 m or 1.8 m), so the cut is above the opening. If it looks wrong, a new Meshy model (about 30 credits each, 7 tiers).
6. Gable 45: the current first-row gable model (already 2.0 m). Gable 65 and the old second-row `_65_2` gable: the current models, 1.0723 times taller (0.933 m to 1.0 m; 1.87 m to 2.0 m).
7. Roof 65 panels, corners, inside corners: the current models, 1.0723 times taller.
8. Items 6 and 7 need no new file: give each of these `model_files.json` rows `"scale_xyz": [1.0, 1.0723, 1.0]` (`model_files.gd` `_instance`; none of these rows has a `scale` now). A tool script in the repository makes the cuts (items 1 to 5). No Meshy credits are needed except item 5 if the cut fails.
9. Log pieces have `backing` boxes in `data/look/model_files.json`, sized for 2.4 m. Each new or cut log model gets its own `backing` rows at its own height.
10. Lane A takes pictures of every tier before merge, with a close view of each cut and joint.

The built looks in `piece_look.gd` use a fixed 2.4 m in many places. PR 1 and PR 2 change them to each piece's new height. This is needed also with model files: a model replaces only the drawn meshes and keeps the built look's solids (`_solid`, `model_files.gd`). Without new solids a 4.0 m wall blocks only up to 2.4 m. Without the model files (Lane B, tests) the game draws the built looks, as now.
Not every tier has a model file for every piece (for example the Refined arched doorways and Refined stairs). Those pieces use the built look.

Pillars: Pillar 4 m uses the current pillar model with a cut piece on top (as item 4). Pillar 2 m and Pillar 1 m are cuts of the current model.

## 6. Costs

By wall area. "Today's" cost is the cost before this plan (the value that goes into `cost_was`). Always compute from that value, never from a cost an earlier PR already changed. "Today's wall" means the cost of the same tier's current wall before this plan. Use the exact fractions in whole-number maths, not decimals: 42 x 5/3 is 70; 42 x 1.67 rounded up is 71.

| Piece | Cost |
|---|---|
| Wall 2x4 | today's wall x 5/3, rounded up |
| Wall 2x2 | today's wall x 5/6, rounded up |
| Wall 2x1 | today's wall x 5/12, rounded up |
| Doorway (all four kinds; "2x4" is only a size label, the names stay as now, question 3), Window 2x4 | today's piece x 5/3, rounded up |
| Window 2x2 | today's window x 5/6, rounded up |
| Gable 45 | today's wall x 5/12, rounded up (half the area of a Wall 2x2). This is about the same as today's Gable 45 (Rustic: the new cost is 18 nails and 5 lumber; today's cost is 20 nails and 5 lumber). |
| Gable 65 | today's wall x 5/24, rounded up (half the area of a Wall 2x1) |
| Pillar 4 m | today's pillar x 5/3, rounded up |
| Pillar 2 m | today's pillar x 5/6, rounded up |
| Pillar 1 m | today's pillar x 5/12, rounded up |
| Stairs | today's x 5/3, rounded up |

Every amount is at least 1. Four Wall 2x1 cost more than one Wall 2x4 after rounding up. This is accepted.

Each changed blueprint keeps its old cost in a new field `cost_was`. Old kits: wall kits are retired (`recipes.json` `"retired": true`), and `_strip_dead_kits` empties them from packs and chests at load. A dead kit that is still used turns back into its blueprint's cost (`server_items.gd` `is_dead_kit`, then `_refund_blueprint`). After the update this must give `cost_was`, not the new cost. Hob does not sell building pieces or kits (`data/npcs/shops.json`), so no shop price changes.

Refund on take-down. Now the server gives back the blueprint's CURRENT cost (`server_items.gd` `_refund_blueprint`, `row["cost"]`), not what the player paid. After the update an old wall (paid 1x) would give back 1.67x. That is a free-material exploit. Fix in PR 2: each piece keeps the cost that was paid (`struct["paid_cost"]`), written when the piece is finished (placed whole, or its blueprint site completed); take-down gives back that (it replaces the cost that `_bridges.cost_of` gives in the take-down call, except for bridges). Do not use `struct["paid"]`: it exists already as a count for pipes and `cost_each` pieces (`server_items.gd`). `paid_cost` has the same form as the blueprint's `cost`, so the `spent` and `kinds` rules in `_refund_blueprint` still apply. The area save row (`_world_item_row`) has fixed columns, so PR 2 adds `paid_cost` to the save and the load. A piece with no `paid_cost` (every piece finished before PR 2) gives back `cost_was` if the blueprint has it, else `cost`. So the load step writes no `paid_cost`.
`paid_cost` lifecycle: a piece placed whole: the blueprint's cost at that time. A finished site (also one placed from a building plan): what was put in (`site["have"]`, the existing `kinds` rule), so surplus goes back on take-down. A door that opens or shuts keeps it (the toggle changes only `kind`). Repair does not change it. A piece rebuilt after take-down is a new piece.
Unfinished sites at the update: the site keeps what was put in (`have`). Its needs are the new cost minus `have`, so the site view shows the new remaining amounts with no new UI. Take-down of a site gives back `have`, as now. If `have` is already more than the new cost (Gable 45: 20 nails to 18), the next hammer hit finishes it, and `paid_cost` is `have`. Rubble from a collapse (`rubble_share`) and repair use the new cost; rubble is half, so it is not an exploit.

Building wear and HP (R-BUILD-TIER-WEAR). HP now is per tier, the same for every piece (`data/items/building_wear.json` ladder). Plan: a piece's HP is the tier HP x its area share of a 2x4 wall (2x4 = 1, 2x2 = 0.5, 2x1 = 0.25; Window 2x2 = 0.5). Round up to a whole number. All other pieces, double doorways too, keep the tier HP. Rule in code (no new field): a `piece_kind` "wall" row with `height_m` below 4.0 gets tier HP x `height_m` / 4.0, rounded up; a row without `height_m` (current walls in PR 1) keeps the tier HP. Gables have no HP: they never wear (`building_wear.json` `skip_piece_kinds` "roof" matches `roof_gable`). Old walls keep their wear percent through the update. Costs and HP by area are the thread's picks (question 5).

## 7. Saved worlds (live world and test worlds)

At the first load after the update, the world is changed once. A flag in the world header (`world_items.json` "world", as the existing `roof_65_low`), `walls_4m`, stops a second run. Every save writes the flag as true, as `roof_65_low`. The header is written after the area files and `characters.json` (the existing save `gen` rule), so a save that stops part way leaves the old header without the flag, and the next load reads the old files and runs the step again. Nothing is removed. Each moved piece marks its area file for the next save, as `_reshape_old_roofs` does.

1. Every wall, doorway, window, pillar and stair that was 2.4 m keeps its place and grows to 4.0 m (a stair also moves, item 6). These are the "growing pieces". A Wall 2x2, Wall 2x1, Window 2x2, Pillar 2 m or Pillar 1 m does not grow (these rows have their own `height_m`).
2. Pieces above the top of a growing piece move up. The rule: a piece's lift = the lift of the piece it rests on, plus 1.6 m if that base is a growing piece and the piece's spot is at or above the base's old top (base spot height + 2.4 m - 0.05 m). A roof panel's spot is its middle, so it is above the top too. If a piece rests on more than one base, use the highest result. It then stays on the base that gave it; it can leave a gap at a lower base (for example a panel on a growing wall and on a short shed wall). Such a piece is listed as in item 7. Work from the ground up, but a piece is done only after all its bases: a hung gable, wall or pillar (section 4 item 11 and Pillars) has its base above it and takes that base's lift, with no extra 1.6 m. A piece on a foundation or the ground has lift 0. Repeat passes until a pass finishes no new piece. Each piece still not done (a loop of support in an old save) then takes the highest result of its done bases, else the fallback of item 3. So the step always ends.
   - A door in a doorway frame takes the doorway's lift, with no extra 1.6 m (the opening does not move).
   - A ceiling on a ground-storey wall top: 1.6 m. Things on that ceiling (stations, furniture, chests and what is in them, upper walls, pillars): 1.6 m. A roof on a second-storey wall top: 3.2 m.
   - A roof panel that rests on another roof panel takes that panel's lift.
   - Things hung on a wall face (lanterns, torches, shelves, racks) take the lift of the wall they hang on, with no extra 1.6 m.
3. The lift comes from what the piece rests on, not from its plain height, so a high roof row moves with its wall top. Find what each piece rests on with the OLD heights, before any piece grows. After the growth the snap points are different. PR 3 writes the rule once as a shared static function in `placement_rules.gd` (config and rows in, lifts out), as `reshaped_roof_shifts` does. It finds the bases with `PlacementRules.snap`, as `server_items.gd` `_rests_on` does (with the section 4 item 11 change: a gable or wall keeps the rows above it), and looks only at rows within `HOLDS_UP_SNAP_M` (12 m). That constant is in `server_items.gd`; move it to `placement_rules.gd` so the client can use it. The load step (item 2) and the plan converter (item 10) both call it. The loaded `structures.json` already has the 4.0 m `height_m`, so the caller passes a copy of the config in which the growing pieces' rows only (walls, doorways, windows, pillars and stairs) get back every field PR 2 changed: `height_m` removed (back to 2.4 m) and the stairs' `footprint_z` back to 2.4. Each such field gets a `_was` copy in `structures.json` in PR 2 (as `cost_was`), so the old values are in data, not in code. A stair counts as a growing piece for the 1.6 m rule in item 2. Wall 2x2, Wall 2x1, Window 2x2, Pillar 2 m and Pillar 1 m rows keep theirs.
   - Where the function finds no base (a thing that does not snap), a hung item takes the lift of its wall (item 2); any other piece takes the lift of the highest building piece under it, as in item 8. "The highest building piece under it": a building piece whose footprint box (`_box`, old heights) holds the spot across the ground and whose old top is at or below the spot + 0.05 m. The highest top wins. None: lift 0.
   - Blueprint sites (unbuilt pieces, `struct["site"]`) move by the same rule and count as bases, because a site can rest on a site (R-BUILD-BLUEPRINT-ORDER). `_rests_on` skips sites; the shared function must not. An old wall site keeps the materials already put in and is finished at the new cost.
4. Roof 65 pieces: PR 1 moves them to the new 1.0 m row height, once, with its own world flag `roof_65_1m`. Every save writes `roof_65_1m` as true. A world without `roof_65_low` (saved at 65 deg) needs only the existing `_reshape_old_roofs`: it already moves from `slope_was_deg` 65 to the new `slope_deg`. A world with `roof_65_low` but without `roof_65_1m` (saved at 25 deg) runs `reshaped_roof_shifts` with a copy of the config in which every 65 panel, corner and inside corner row (`slope_deg` 26.565, inside corners included although they have no `slope_was_deg` now) has `slope_was_deg` 25. This step runs before the PR 3 load step.
5. Old second-row gable shapes stay drawn and keep their place in PR 1. The hammer no longer offers them. In PR 3 they move by item 2, as every other piece. Example (PR 1, Roof 65): wall top at height h. The row 1 panel is not moved. The row 2 panel's low edge moves from h + 0.933 to h + 1.0, its high edge from h + 1.866 to h + 2.0. An old `_65_2` gable on the wall top keeps its foot at h; its model is 1.0723 times taller, so its top goes from h + 1.866 to h + 2.0 and still meets the row 2 panel's side. A first-row `_65` gable on stacked old walls under row 3 or higher did not meet the roof before (2.4 m is not a whole number of 0.933 m rows), and it still does not. A PR 1 test checks the `_65_2` example.
6. Old stairs keep their kind and id (section 9), so each one grows to the 4.0 m stair. Its spot is at its foot height and at its middle across the ground (`piece_look.gd` `stairs()`: steps rise from y 0 toward local -Z). So the height of the spot does not change, and without a move the stair grows 0.8 m across the ground at each end. The load step moves each old stair 0.8 m across the ground toward its top (local -Z), with no change in height, so its foot stays where it was (see question 1). The PR 2 stair models must keep this origin; Lane A checks. Where the new stair meets a wall or another piece, it stays and it is listed as in item 7.
7. Walls stacked to fill a gable end (Dave's present way) grow too, so they push the gable on them up through the roof. The player replaces them with gables and 2x2 or 2x1 walls. To find them: the load step lists each gable whose lift is more than the lift of a roof panel within 2 m of it across the ground, each piece of item 2 left with a gap, and each stair of item 6 that meets a piece. It writes one line for each to the server log (owner, place, kind) and a list per owner in the world header (`walls_4m_notes`). At each owner's next login the server says once "N of your buildings changed in the 4 m wall update: check gable ends and stairs." and the list is cleared. Other buildings converted correctly need no action.
8. Players (online or offline: all characters are in `characters.json`, read and saved in the same whole save as the areas, so each is lifted once): a saved player position takes the lift of the highest building piece under it (rule of item 3) within 3 m below the spot. On a stair, that is the stair's lift (0 on the ground floor); the safe-resume rule moves the player off a step that is now inside the stair. Without this they log in inside a floor. The safe-resume rule (a spot that is built over sends the player to a rest point) is the backup.
9. Dropped items, carts, pets, and animals in coops or cages take the lift of the piece under them, as in item 8.
10. Saved building plans (the hammer's "Save building plan", kept on each player's own computer in `user://building_plans.json`): the file already has `"version": 1` (`building_plans.gd` `save_file`); `load_file` keeps no other key per plan. Each step below runs once when the game reads a file of a lower version, then the file is saved at the new version. The plan's own pieces are the rows (`bp` numbers give the kinds).
   - Limit: version 1 does not tell when a plan was saved. Plans came on 3 Nov 2026 and Roof 65 became 25 deg on 5 Dec 2026 (R-BUILD-ROOF-65). The converter treats every version 1 plan as 25 deg. A plan with Roof 65 saved before 5 Dec 2026 can come back with its roof in the wrong place; the player places it, fixes the roof and saves the plan again.
   - PR 1, version 2: Roof 65 pieces move by `reshaped_roof_shifts` with the 25 deg config copy of item 4. Without it a falling (mode 1) panel above row 1 is more than 0.05 m from its exact middle and comes back rising (`roof_panel_spot`).
   - PR 3, version 3: each piece (`dy`) moves by the shared function in item 3. A stair piece also moves 0.8 m toward its top, as in item 6.
   A PR 1 test replays a saved Roof 65 plan with 2 rows a side and a falling row 2 panel.

## 8. Pull requests, in order

1. PR 1, gables and small walls: one triangle per slope; a gable under a panel's side and a wall under a gable, with their support checks (section 4 items 8, 10, 11); Roof 65 and Gable 65 at 26.6 deg; Wall 2x2 and Wall 2x1 for 7 tiers, with their costs and HP (section 6); models for these; Roof 65 saved pieces and saved building plans moved (section 7 items 4 and 10); the bed-room count (section 10 item 4). Fortified gables 0.3 m thick. The current walls keep the name "Wall" and 2.4 m until PR 2.
2. PR 2, the 4 m storey: walls, doorways, windows 2x4; Window 2x2 for 7 tiers; pillars 4 m, 2 m and 1 m with the hang and stack rules (section 4, Pillars); stairs (including the two-cell stair placement, section 10 item 5); ladder look; all other costs and HP (gable costs too), `cost_was` and `paid_cost` refunds; models. Gable costs change in PR 2, not PR 1, so no old gable is refunded at a new cost before `paid_cost` exists.
3. PR 3, saved worlds: the one-time load step in section 7, with a test that loads a saved two-storey house. Also tests (each loads a small saved world made with the old rows): a panel on bases with different lifts; an old `_65_2` gable under a row 2 panel; a gable on stacked old walls (listed, item 7); a partly built wall site and a site on a site; a save stopped after the area files and before the header (the next load runs the step again from the old files); a character saved offline is lifted once, and not again at the next load; a version 1 and a version 2 building plan file; a loop of support ends (item 2).

PR 2 does not merge into dev alone. It merges into the PR 3 branch after its review, and the PR 3 branch merges into dev in one merge. So no dev build has 4 m walls without the load step.
Each PR follows the dev gate (TEST_GATES.md): review, Lane B tests, Lane A pictures.

## 9. Numbers

New items, blueprints and structure states (reserved in NUMBER_RESERVATIONS.md when coding starts):
- PR 1: 14 of each (Wall 2x2 and Wall 2x1, 7 tiers).
- PR 2: 21 of each (Window 2x2, Pillar 2 m and Pillar 1 m, 7 tiers).
Each new blueprint copies `hammer`, `known` and `category` from its tier's wall (or window) blueprint. Pillar 2 m and Pillar 1 m copy the same fields, and the other fields of section 4 item 6, from the tier's current pillar. Each has no `recipe` (the old kits are retired).
Existing walls, doorways, windows, pillars and stairs keep their numbers and ids.

## 10. Rules for mixed heights

1. Ceiling: a ceiling snaps to the top of any wall (2x4, 2x2 or 2x1), as now. A short storey is allowed. Over walls of different heights the player picks the height with the cursor (as now between storeys). The lower walls then have a gap above them; the player fills it with 2x2 or 2x1 walls. Limit: the only stair is 4.0 m, and the ladder has no climb code. So stairs reach only 4.0 m storeys. A short storey (2.0 m or 1.0 m) has no way up in PR 2; a short stair or a climbing ladder is a later task.
2. Roof: a roof panel rests on any wall top, as now.
3. Gable with no roof (for example the end of a lean-to): allowed on the top of any wall. It rises toward the player's left; R turns it half round. It does not need a roof.
4. Closed room for a good bed (`_bed_room_closed`, counts `piece_kind` "wall" pieces near the bed): count only the wall pieces of the bed's storey, whose foot is from 0.05 m below the bed's height to less than 2.0 m above it (now it counts walls on every storey). Group them by their spot across the ground (stacked pieces share it), so stacked pieces do not count twice. A group counts once when the `height_m` of its pieces (2.4 m without one) adds up to 2.0 m or more. So one Wall 2x1 does not close a room; a Wall 2x2, or two stacked Wall 2x1, do.
5. Stairs: a 4.0 m stair is 4 m long, two 2 m ceiling cells. The player leaves out two ceiling cells (a 2 x 4 m opening) for it. On a 4 x 4 m foundation the stair fits end to end. On a 2 x 2 m ceiling cell, `floor_grid_spot` now puts the stair's middle on the cell's middle (no room to move), so a 4 m stair covers half of each next cell. PR 2 changes this: a stair longer than the cell puts its middle on the cell edge nearer the cursor, so it covers two whole cells. Only the two edges across the stair's run count (ahead of or behind the cell along its own length, from its turn); the stair never moves sideways. Each step rises 0.25 m, below the 0.5 m step-up (`data/movement.json`).
   Access: the stair needs a free floor cell (or a doorway) at its foot and a floor cell at its top. The 2 x 4 m opening over its whole length gives head room (3.88 m clear under a ceiling). On a 4 x 4 m foundation the stair fills the foundation's length, so its foot is at the foundation's edge; the player keeps that edge cell free of walls. `test_stairs_climb` climbs a 4.0 m stair from a floor cell, through the opening, to the ceiling cell at its top.

## 11. Checked: no change needed

1. Build height: no height limit in metres or storeys was found (`data/limits.json`, `placement_rules.gd`, `server_items.gd`). Nothing to scale.
2. Animals and NPCs: they read walls as 2D blocks on the ground (`blocks_walk`, footprint; `structure_grid.gd`). No code reads wall height for sight or sound. No change. Known limit, as now for upper-storey walls: a hung wall, or a wall on a ceiling with open ground under it, also blocks the ground under it. A 1 m wall blocks animals (they do not jump).
3. Warmth and shelter: cover is "roof straight above" (`src/shared/cover.gd`). No code uses room volume, so a 4 m room is as warm as a 2.4 m room.
4. Foundation, ceiling and floor widths (D10). This is the thread's reading of D10, approved with the plan: "wide enough" means the wall stands on the foundation's edge line, as now. A foundation is 4 x 4 m with two 2 m wall cells on each edge. A wall snaps with its middle line on the foundation's outer edge (`structures.json` `anchors.wall`, at 2 m from the middle). Half its thickness is past the edge: 0.125 m (`footprint_z` 0.25), Fortified 0.15 m (0.3). This is the same now. The new heights do not change `footprint_z`. Support is by snap points (`_holds_up`, `_rests_on`), not by weight or height. An upper wall snaps to the same line on a wall top or a ceiling edge (`storey_tops_at`; its 0.3 m reach covers the 0.15 m half-thickness). A ceiling cell is 2 x 2 m with its edges on the wall middle lines. A floor lies on the foundation's floor anchors; walls stand on the foundation, not on a floor. Result: no foundation, ceiling or floor piece changes. Lane A checks a Fortified 4.0 m corner on a foundation edge, from outside and inside (no gap, no float).

## 12. Documents and data to update (in the PR that makes each change)

1. `docs/RULINGS.md`: new line for the wall sizes, gables and pillars (D1-D12); note on R-BUILD-ROOF-65 (26.6 deg from flat). Then `check_rulings.py` and `check_dave_rules.py`.
2. Construction design text, controls text and the in-game wiki pages for walls, gables and roofs.
3. Icons for 35 new pieces (14 in PR 1, 21 in PR 2) (`tools/paint_look_icons.py`, `tools/paint_structure_icons.py`).
4. `cost_was` on each changed blueprint (section 6).
5. `docs/mirror/tech/NUMBER_RESERVATIONS.md`.
6. Tests: `test_blueprints`, `test_hammer_list`, `test_tier_pieces`, `test_wood_phase4`, `test_roof_panels`, `test_placement_rules`, `test_shelter_walk`, `test_doors`, `test_placement_on_floors`, `test_build_holds`, `test_building_plans`, `test_stairs_climb`, `test_buildable_looks`, `test_thatch_pieces`, `test_building_wear` (HP by area), `test_blueprint_order` (sites in the load step; a gable site under a panel site waits). PR 1 tests for D11 (`test_roof_panels`, `test_placement_rules`, `test_build_holds`): a Gable 45 under a row 2 Roof 45 panel with no wall under it, its foot 2.0 m above the wall top; a Wall 2x2 then snaps under it, its top on the gable's foot; a Wall 2x1 under a Gable 65 the same way; a Wall 2x2 in a 1 m gap is refused; a panel that alone holds a hung gable, and a gable that alone holds a hung wall, cannot be taken down. PR 2 tests for D12 (`test_placement_rules`, `test_build_holds`): a Pillar 2 m placed on the ground under a ceiling snaps up under it; a Pillar 1 m hangs under a wall; a pillar stacks up and down; a pillar with more than half its length in the ground is refused; taking down a ceiling that alone holds a hung pillar is refused. Also every other test that uses 2.4 m for a wall (`grep -lF 2.4 src/worldgen/tools/test_*.gd`).

## 13. Risks and points to check

1. Draw cost: a Wall 2x4 model (the 2.4 m model joined with the 1.6 m top piece) has more triangles than one wall now. The GTX 1050 tester must still run Low. Lane A measures a 20-wall house before merge, and the same house built only of Wall 2x1 (80 pieces, four times the nodes).
2. A 4.0 m room is tall. Torches, lanterns and fires light a bigger space, so rooms may look darker. Check in Lane A pictures.
3. The live world changes at the first load after the release. The release and the world are Dave's decision, as always.
4. Pattern line-up: the cut follows a course line. The cut tool picks the nearest course line and scales the piece by at most 5% to reach exactly 1.0 m, 1.6 m or 2.0 m. Log walls have 0.3 m courses, so 1.0 m and 1.6 m are more than 5% from a course line. For those, the tool cuts between courses and closes the top with a cap log; Lane A checks the look.
5. Roof corners and inside corners at 26.6 deg: their models are made 7% taller, the same as the panels, so the edges still meet.

## 14. Questions for Dave: 1, 2, 3, 5 answered 14 Dec 2026; 4 open

Dave said yes to picks 1, 2, 3 and 5 ("yes to everything else"). D12 sets the pillar sizes. Question 4 (pillar names) was added after his answer; it is open for his check.

1. Old stairs in saved worlds become 4.0 m stairs (same kind). At load, keep each stair's foot where it was (it then reaches 1.6 m farther toward its top), or keep its middle (it grows 0.8 m at each end)? Pick: keep the foot. The player may need to remove one more ceiling cell at the top.
2. Window 2x2: the opening at the same height as now (0.9 m to 1.7 m or 1.8 m above its base). Is that right? Pick: yes. It is a simple cut of the current model, and no new Meshy model is needed. Stacked on a Wall 2x2 it is a high window (2.9 m to 3.7 m, or 3.8 m on log and thatch).
3. Names in the hammer list: "Rustic - Wall 2x4", "Rustic - Wall 2x2", "Rustic - Wall 2x1", "Rustic - Window 2x4", "Rustic - Window 2x2". All doorway names stay as now ("Rustic - Doorway", "Rustic - Double doorway" and so on). Pick: yes, these names.
4. Pillar names: "Rustic - Pillar 4 m", "Rustic - Pillar 2 m", "Rustic - Pillar 1 m". Pick: yes.
5. Costs and HP by wall area (section 6): Wall 2x4 x 5/3, Wall 2x2 x 5/6, Wall 2x1 x 5/12 of today's wall. Pick: yes.

## 15. PR 1 as built (14 Dec 2026): where the code differs from the plan text

1. A wall is "hung" only when a gable foot is on its top, it stands over a foundation, and its own foot is on no foundation, ceiling or wall top. A wall on the ground with a gable on it is never hung, so free ground walls keep working. A hung wall gives no top (no roof edge, no wall-top crown) and carries one level only.
2. Gables never get the `_2` twin from a pick, and the saved-plan capture no longer has a twin for gables. The `_2` rows stay for old worlds (same kit, item and blueprint).
3. `_rests_on` is used only for roof pieces (`_base_owners_of`), so the hung rule is in `_holds_up` and `_site_waits_on_base` and in `_rests_on` for the roof rows only.
4. Bed room count (section 10 item 4): walls count by the bed's storey, from 0.2 m below the bed (a floor's thickness) up to 2.0 m, grouped by spot, and a spot counts when its walls add up to 2.0 m or more. Plan text said 0.05 m below; 0.2 m is the floor thickness.
5. Saved plans: a version 1 file is moved once from 25 degrees (`BuildingPlans.move_roof_65`) and written back as version 2.
6. Hit points: `BuildingWear.rule_for` takes the structure row; a "wall" piece under 4.0 m high gets the tier's hit points times height_m / 4.0, rounded up.
7. Not done in PR 1 (done later, item 34): icons for the 14 new pieces and weights for the new items. The 14 model files are cut (`tools/cut_wall_models.py`) and have `model_files.json` rows; the files go into the repo through Lane A (the cloud cannot push git-lfs). Until then the built look draws (a row whose file is missing changes nothing).

### PR 2 as built (14 Dec 2026)

8. A hung pillar (D12) takes a ceiling cell's middle and corners (the underside of the cell), the two ends of a wall's underside and another pillar's foot. The underside must be free: for a wall the point just inside its end (0.1 m) must not be inside a standing piece, because a wall end lies on the edge of the wall under it. A ground aim looks 6 m up (`PILLAR_LOOK_UP_M`) from 0.08 m under the cursor (`PILLAR_BELOW_M`, less than a ceiling's 0.12 m, so a cursor on a ceiling's top never hangs a pillar under it; Lane B fix of #2592). A pillar stacks up on another pillar's top only when the cursor is at least half way up it (`PILLAR_STACK_FROM`): aimed at a standing pillar's foot, the point at the foot is the one (red "close"), not the top 4 m over the cursor. Plan wording was "a wall on a ceiling edge or on another wall"; a wall on another wall has no free underside, so it gives no point.
9. Two-cell stairs (section 10 item 5): only the axis along the run moves to the cell edge nearer the cursor. Across the run the old half-metre grid stays, so the flight never moves sideways onto a neighbour.
10. Stairs are one storey: `footprint_z` 4.0 and `height_m` 4.0, 16 steps of 0.25 m. Rows keep `height_m_was` 1.6 (the old box, `STATION_HEIGHT_M`) and `footprint_z_was` 2.4 for the PR 3 load step. Walls, doorways, windows and pillars keep `height_m_was` 2.4.
11. `src/client/ladder_climb.gd` exists (the plan said no climb code existed): `HEIGHT_M` is now 4.0, and `PieceLook.ladder` is 4.0 m with 13 rungs. `robot_play.gd` aims the "up the stairs" target at the new top.
12. Built looks without model files: a wall, doorway or window look keeps its 2.4 m piece and adds one box from 2.4 to 4.0 m (`PieceLook.tall`, look table key `tall`, 12 triangles). The seven Pillar 4 m looks, the Window 2x2 and Pillar 2 m and 1 m looks are the existing pieces scaled in height (`PieceLook.stretched`, look table key `stretch`). The scaled Window 2x2 moves its opening with the scale (`# shortcut:` in `piece_look.gd`). Stairs are drawn again with 16 steps.
13. Models: `model_files.json` rows of the 52 grown pieces name `<piece>_2x4.glb` (stairs and pillars `<piece>_4m.glb`), and the log rows' backing boxes are 4.0 m. These joined models are not made: `tools/cut_wall_models.py` was not extended and no `.glb` is in the PR. A row whose file is missing changes nothing, so the built looks of item 12 are drawn until the files come through Lane A. The 21 new pieces have no model row. (Superseded by item 33.)
14. Names (open question 4): "<Tier> - Window 2x2", "<Tier> - Pillar 2 m" and "<Tier> - Pillar 1 m" as proposed; walls "<Tier> - Wall 2x4", windows "<Tier> - Window 2x4" and pillars "<Tier> - Pillar 4 m". Doorway and stairs names are unchanged. Old names are text inside the new names ("Crude - Wall" in "Crude - Wall 2x4"), so `retired_rules.json` has no phrase for them.
15. Refunds: a finished site writes `struct.paid_cost` (each need with what went in, never less than the need) and a save row has it in column 25 (JSON; column 24 is padded with an empty string when the piece has no `state_json`). A bridge keeps none (its cost is by length). Taking a piece down gives `paid_cost`, else the blueprint's `cost_was`, else its `cost`; a dead kit gives `cost_was`.
16. Hit points: no new rule. A 4.0 m wall keeps the tier's whole hit points, the Window 2x2 gets half by the PR 1 rule (`height_m` 2.0 of 4.0), a pillar of any length keeps them whole.
17. Not done in PR 2 (done later, item 34): icons and weights for the 21 new items (as in PR 1).

### PR 3 as built (14 Dec 2026)

18. The saved-world step is `PlacementRules.wall_lifts(walls_were(cfg), rows)`, called at load by `server_items.gd` `_lift_old_walls`. `walls_were` is a copy of the config in which each growing row has `height_m` and `footprint_z` back to the `_was` values (it keeps `height_m_was` as the mark of a growing piece). The step runs when the header has no `walls_4m`; every save writes `walls_4m: true`.
19. `HOLDS_UP_SNAP_M` moved to `placement_rules.gd` as planned, and `HOLDS_UP_NEAR_M` moved with it (the lift rule reads both). The server uses the shared values.
20. Finding the bases (shortcut): a piece standing on a foundation top (within 0.06 m, inside its box) takes lift 0 with no snap, as most walls do. Every other piece is snapped twice for each candidate base within 4.5 m. A piece that snap finds no single base for (a ceiling cell on two or more walls snaps without any one of them; a wall on a ceiling's rim with no other base) takes as bases the building pieces whose old top is at its foot and whose footprint touches its own (`_lift_seats`), before the `lift_under` fallback. A world of some thousand pieces takes minutes at the one load. The `shortcut:` comment in `wall_lifts` names this limit.
21. Lift rule: lift of the base, plus 1.6 m when the base is a growing piece and the piece's spot is at or above the base's old top minus 0.05 m (a door in its doorway is below it, so it stays). A piece with no base takes the lift of the highest building piece under it (`lift_under`: a 4 m grid, old top at most 3.0 m under the spot). A loop of support takes the highest result of the bases that are done, and is listed as "loop".
22. The roof reshape step (25 degrees to 26.565) now runs with `walls_were` when the world is not lifted yet, so the wall tops are still found. A roof is therefore moved first by the reshape, then by the lift.
23. Rows that are not buildings (drops, fires, rest points, a character's last position, bed and shelter) take `lift_under` of the OLD rows. Area files are marked to be written again (`_lifted_to`). Characters are lifted in the same whole save as the areas (`.prev` rule of `_read_json_version`), so one stopped save is not lifted twice.
24. Old stairs move 0.8 m toward their top (local -Z) and keep their height. A stair that meets another piece after the update is listed ("stairs"). The meet check uses the live config and the moved rows. A stair that crosses an area border keeps the old area key marked only for its start; the next save writes the new one.
25. Listed pieces: log line and `walls_4m_notes` (owner key to a list of `[kind, x, y, z, why]`) in the header. The owner's next login says "N of your buildings changed in the 4 m wall update: check gable ends and stairs." once, then the list is cleared. A piece with no owner is only in the log.
26. Not lifted: pipes, wires and other positional state that is not an item row, and a player online at the update (the world is lifted at load, before any login). A bed or rest point above a piece that is not a growing piece's top is lifted only by `lift_under`.
27. Saved building plans are version 3: a version 1 file is moved by the roof step and the lift, a version 2 file by the lift only. The plan's anchor does not move; the stairs shift 0.8 m like the world's.
28. Tests: `test_walls_4m_load.gd` (house, stair, sites, stopped save, function-level rows) and `test_building_plans.gd`. The case "a piece on bases that lift differently" ("gap") has no test: a consistent old world never has one, and no geometry was made up for it. NOT RUN: Godot is not available in the cloud (Lane B).
29. Gate review of #2592: a column of hung pillars does not hold itself up. When the server asks whether a piece holds up a pillar, the pillars under that pillar count only if the lowest of them still stands without the column above it (`_without_hung_column`). So the top holder of a hung column cannot come down, and the player takes the column down from the bottom. Test: `test_build_holds.gd`.
30. Gate review of #2592: a lit light that the load step moves stays lit. `lights.json` names a light by its saved position; the load keeps each moved item's old position (`_lifted_from`) for `_apply_lit_rows`. No test (it needs a saved world with a lit light on an upper storey).
31. Gate review of #2592: a thing hung on a wall face with no piece under it (a player spot, a drop, or a light row such as a torch sconce) takes that wall's lift (`PlacementRules._lift_wall_face`, 0.4 m from the face; the upper wall where two meet). Test: `test_walls_4m_load.gd` function checks.
32. Not lifted (also): animals in coops or cages and pets. A piece placed whole after the update (not through a site) gets no `paid_cost` and refunds `cost_was`.
33. Models (Dave 15 Dec 2026: "scale the walls to fit", "take copies of the models we have for a normal wall"): no new Meshy models. `model_files.json` rows of walls, windows, pillars and stairs name the original 2.4 m file with `scale_xyz` (height: 4.0 / the file's top, 2.4 m for most, 2.5 m thatch, 2.42 m log; pillars and stairs 4.0 / 2.4; stairs also z 4.0 / 2.4; the log rows' backing boxes are back at 2.4 m, they scale with the model). The 21 new pieces have rows on the same files (Window 2x2: 2.0 / the file's top; Pillar 2 m and 1 m: 2.0 / 2.4 and 1.0 / 2.4). The 26 doorways (four kinds a tier, two for wood) are not scaled, so doors still fit: `tools/join_doorway_models.py` joins each doorway model with the lower part of the tier's wall on its top, up to 4.0 m (two wall pieces for a double); the joined `<doorway>_2x4.glb` files go into the repo through Lane A (the cloud cannot push git-lfs). A coping on the doorway's top stays visible as a ledge at the joint. The scaled stairs draw steps 0.4 m high and deep over the built look's 0.25 m solids; the scaled pillar keeps its cap (2.6 m file) 0.33 m over its 4.0 m.
34. Icons and weights (15 Dec 2026): each of the 35 new items uses a copy of its tier piece's icon (`assets/ui/item_icons`; Wooden: `wall_section`, `window_section`). Weight (`weights.json` `by_id`) is by area: the tier kit's weight x 1/2 (Wall 2x2, Window 2x2, Pillar 2 m) or x 1/4 (Wall 2x1, Pillar 1 m), as the costs. Fortified has no window kit weight: its base is `fortified_wall_kit` x the Engineered window/wall weights (30.4 kg). The kit weights of the grown 4 m pieces do not change.

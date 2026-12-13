# Outrigged Canoe: design

Status: **DRAFT for Dave's review. Do not build before he approves.**
Category: [Seafaring](categories/SEAFARING.md). Written 13 Dec 2026 in ASD-STE100 Simplified Technical English (Dave, 11 Dec 2026).
The second boat. It uses the systems of the [Log raft](LOG_RAFT.md). This document gives only what is different or new.

Marks used in this document:
- **[DAVE]**: Dave's words or his direct requirement (13 Dec 2026).
- **[RAFT]**: the same as the log raft design. The section number in `LOG_RAFT.md` follows.
- **[C-n]**: an assumption by this thread. Each one is open to Dave's change. The list is in section 11.

## 1. Dave's brief (13 Dec 2026)

> "this will be our next boat called the Outrigged Canoe. It can sail up to 45 degrees upwind being much faster than the raft because of its long sleek hull. you can build this right on the water near the beach using a hammer to place the blueprint. then fill its materials."

> "it will actually have an inventory like a wagon and a deck you can build stuff on like a chair, a fire, a bed etc."

> "build a document for the OutriggedCanoe.md and do the same thing. analyze the image thouroughly and write a detailed description."

> "if the wind is coming straight on this sail can sail 45 deg off that wind . just like any normal triangle sail"

The reference image is Dave's own image. A copy is in the repository at `docs/design/images/outrigged_canoe_reference.jpg`.

![Outrigged Canoe reference](images/outrigged_canoe_reference.jpg)

## 2. Summary

- The name is "Outrigged Canoe". **[DAVE]**
- It is one long dugout hull with upturned ends, one outrigger float on 2 curved booms, a lashed plank deck, one mast and one crab-claw sail on 2 spars. A steering paddle at the stern steers it. **[DAVE]** (image)
- The sail drives it from straight downwind up to 45° off the wind (135° off downwind), like any normal triangle sail. **[DAVE]**
- It is much faster than the raft: top speed 6.4 m/s, 2 times the raft. **[DAVE]** Number: **[C-5]**.
- The player builds it with the hammer on water near the beach. The player places the blueprint, then fills its materials. **[DAVE]**
- It has its own inventory, like a wagon. **[DAVE]**
- Players build on the deck: a chair, a fire, a bed and other things that fit. **[DAVE]**
- Controls are the same as the raft: E on the steering paddle (captain), W and S (sail steps), A and D (steer), X (stop, furl, anchor). **[RAFT 5.2-5.5]**
- Rocks and attackers damage it. **[RAFT 5.10]**

## 3. Look: analysis of the reference image

### 3.0 View and orientation
- The view is from the port side, a little aft of the middle, at a low angle. Sea level is at about one third of the image height.
- The **bow is at the left**. The **stern is at the right**. Reason: the 2 sail spars meet at the left end (the tack is always at the bow on a crab-claw rig), and the steering paddle is at the right end. **[C-2]**
- The outrigger float is on the near side. With the bow at the left, the near side is **port**. The outrigger is on the port side.
- The sail is on the starboard side of the mast (the far side). The wind comes from the port side, about on the beam. The sail is full.
- The canoe moves slowly to the left. Small white wash shows at the float and at the hull waterline.
- All sizes below are read from the image and corrected for the perspective. They are approximate. **[C-3]** Section 4 gives the final sizes.

### 3.1 Hull (dugout)
- One hull, carved from one large log. It is long, narrow and deep. Length to beam is about 9 to 1.
- The hull sides curve smoothly in to a rounded bottom. There is no keel and no planking. There are no seams.
- **Both ends turn up** in a long horn shape:
  - The stern end rises highest. It curves up and slightly inward, to a sharp point about 1.6 m above the gunwale.
  - The bow end rises less, about 0.9 m above the gunwale. It also ends in a point.
  - The horns are part of the same log. They are not added pieces.
- A thick rope collar wraps the stern horn, about 0.6 m below its tip. It has 8 to 10 tight turns, about 0.35 m wide in total.
- The gunwale (the top edge of the hull) has a thin rounded rim along the full length.
- Surface: adze marks everywhere. Small shallow cuts, about 3 to 6 cm long, lie in rough rows along the length. Thin dark cracks run along the grain. Small dark spots (knots or holes) are scattered.
- Colour: warm red-brown to orange-brown, darker in the cut marks. The colour is darker near the waterline.
- At the waterline: a thin dark wet band and a faint green-brown algae tint.
- About 0.40 m of the hull side shows above the water at the middle. The deck sits on top of the gunwale.

### 3.2 Outrigger float (ama)
- One round log, on the port side, parallel to the hull.
- Length: about half the hull length. Its middle is a little forward of the hull middle.
- Diameter: about one third of the hull beam.
- Both ends are carved to a blunt point. The aft end is a longer, sharper cone. The forward end is shorter and more rounded.
- The float lies about half under the water.
- Surface: the same adze marks as the hull, but finer. Colour: the same red-brown, a little lighter on top.

### 3.3 Booms (iako) and connectors
- 2 booms join the float to the hull. They are round poles, a little thinner than the float.
- Each boom is **curved**: from the deck edge it goes out level, then arches down to the float. The arch is smooth, like a bent branch.
- The forward boom stands near the front of the deck. The aft boom stands near the middle of the deck. The distance between the 2 booms is about one quarter of the hull length.
- Hull end: each boom lies on the deck edge and the gunwale. Thick rope lashings hold it: 6 to 8 turns around the boom and the deck rail.
- Float end: each boom sits on top of the float. A very thick lashing holds it: 10 to 14 turns of rope, wrapped in 2 crossing groups (an X wrap), about 0.4 m wide in total.
- At the aft boom, one short upright peg (stanchion) stands beside the boom at the float. It is about 0.5 m high and as thick as the boom. Its top is cut flat. The forward boom has no peg.
- The forward boom end goes a little past the float, about 0.15 m.
- Surface: bark-like texture with small knots. Colour: the same as the hull, slightly greyer.

### 3.4 Deck
- A flat platform lies on top of the hull, across the gunwales. It is wider than the hull. It sticks out more on the outrigger side (port) than on the far side.
- Length: about half the hull length, from just aft of the bow horn to the stern frame.
- Construction: short, rough planks, laid mostly along the length, in rows. The plank ends are not in a line. Some planks are laid across. Gaps of 1 to 2 cm show.
- Edge rails: a round pole lies along each long edge, at deck height. Rope lashings hold the rail to the hull at about every 0.8 m.
- On the far (starboard) side, a longer pole runs from the bow area to the stern frame, above the deck edge.
- Plank colour: light tan to honey brown, lighter than the hull. The planks are worn smooth, with darker grain lines.

### 3.5 Mast
- One round pole on the centre line, at about 40% of the deck length from the forward end of the deck.
- It is a little tilted forward (about 3°). **[C-4]**
- Diameter: about 0.18 m at the deck. It tapers to about 0.12 m at the top.
- Surface: rough, bark-like, with knots and long cracks. Colour: mid brown.
- Base: 6 to 8 short angled chocks stand around the mast like roots, as on the raft. Rope binds them to the mast.
- Rope bands wrap the mast at 5 heights: just above the chocks, at about 25% of the height, at about 45%, at the upper spar, and at the top. Each band is 6 to 10 tight turns.
- The mast top has a rope collar. Stays leave from it.

### 3.6 Crab-claw sail and its 2 spars
- The sail is a **crab-claw sail**: a large triangle between 2 spars, with a deep curved cut-out at the outer edge.
- **Upper spar (yard)**: one long, straight-to-slightly-curved pole. It leans up and aft at about 30° above level. Its lower end is at the bow tack. Its upper end goes far aft and up, past the mast top. It is the longest spar. A rope lashing holds it to the mast at about 90% of the mast height.
- **Lower spar (boom)**: one curved pole. Its forward end is at the bow tack, next to the upper spar end. It runs aft, a little above the deck, and curves slightly upward. Its aft end is at about 80% of the deck length. A rope lashing holds it to the mast at about 1.2 m above the deck.
- The 2 spar ends at the tack are lashed together to the bow area of the deck.
- The upper spar end at the outer tip has a thick rope wrap, 6 turns.
- **Sail shape**: the leading edges follow both spars. The outer edge (between the 2 spar tips) curves in deeply, like a crescent. The deepest point of the curve is about 25% in from a straight line between the tips.
- **Sail material**: woven plant mat, not cloth. A fine diagonal weave texture shows across the full face.
- **Colour**: light cream to pale tan. It is lighter where the sun is on it and darker tan near the spars.
- **Seams**: stitched seams divide the sail into large panels. The seams run in 2 directions, at about 45° to the spars. Each seam is a line of large cross stitches in brown twine.
- **Patches**: 2 square patches. Patch 1 is near the lower forward corner, in darker tan weave (about 0.6 x 0.5 m). Patch 2 is in the upper middle, a lighter square with a stitched border (about 0.9 x 0.8 m).
- **Lashings to the spars**: short rope ties wrap the sail edge to each spar, about every 0.35 m. Each tie is 2 or 3 turns.
- The sail is full. It bellies out between the spars.

### 3.7 Rigging
All rigging is golden-tan rope, about 2 cm diameter. **[C-4]**
- 1 forestay: from the mast top to the bow tack.
- 1 backstay: from the mast top aft to the stern area.
- 2 shrouds: from the mast top down to each side of the deck, near the mast.
- 1 halyard: from the upper spar near the mast, over the mast top, down to the base.
- 1 sheet: from the aft end of the lower spar down to the deck rail near the aft boom. A small lashing knot holds it at the spar.
- 1 long vang: from the upper spar, about mid-length, down to the stern frame. It holds the upper spar in place.

### 3.8 Stern frame and steering paddle
- **Stern frame**: 2 upright posts stand on the hull, near the stern, just forward of the stern horn. Each post is about 0.12 m thick and about 1.2 m high above the gunwale.
- A short cross bar joins the 2 post tops. A second, lower bar joins them at about 0.5 m. Each joint has a rope lashing of 5 to 6 turns. The bar ends stick out past the posts by about 0.1 m.
- The deck rail poles run aft into the frame and are lashed to it.
- **Steering paddle**: one large paddle on the port side of the stern. Its shaft lies against the upper cross bar. A rope lashing of 5 turns holds it loosely, so it can turn.
- Shaft: round, about 0.10 m diameter, about 2.4 m long. It leans aft and down at about 60° from level.
- Blade: flat and wide, about 0.45 m wide and 1.1 m long. It is widest at its lower end. The lower end is cut square with rounded corners. The blade is about two thirds under the water.
- The shaft top sticks up about 0.4 m above the cross bar. This is where the captain holds it.
- Surface: the same carved brown wood, with fine cut marks.

### 3.9 Things on the deck in the image
- **Crate**: one wooden crate just aft of the mast. About 0.7 x 0.7 x 0.6 m. Dark brown boards, an X brace on each side, a plank lid with a small block handle.
- **Rolled mat**: one rolled woven mat beside the crate, on the deck centre line. About 0.8 m long and 0.3 m diameter. Golden tan weave with 3 darker bands.
- **Rope coil**: one large coil of rope on the deck, forward of the mast, at the port edge. About 0.8 m across and 0.2 m high.
- These 3 things are **part of the canoe model**. The crate is the canoe's inventory (section 5.3). **[C-11]**

### 3.10 Colours and wear
- Hull, float, booms: warm red-brown, adze marks, dark cracks, darker and slightly green at the waterline.
- Deck: light tan to honey, worn smooth.
- Mast and spars: mid brown, rough bark-like surface, knots.
- Rope: golden tan, frayed fibres, darker where wet.
- Sail: pale cream woven mat, brown seams, 2 patches.
- General: used and weathered, not broken. No metal parts.

### 3.11 Background (not part of the model)
- Green tropical island with high cliffs, 3 waterfalls, a white sand beach and grey rocks. Clear turquoise water. Blue sky with white clouds.

## 4. Size and deck room

Rule: keep the image proportions. **[C-3]** Dave gave no size rule for the canoe. This thread uses the raft rule (**[RAFT 4]**): the smallest scale that fits the things he named (a chair, a fire, a bed). **[C-6]**

| Part | Size | Source |
|---|---|---|
| Hull, overall length (horn tip to horn tip) | 11.0 m | image proportions, scaled |
| Hull beam at the middle | 1.2 m | image |
| Hull depth (bottom to gunwale) | 0.85 m | image |
| Draft (hull under water) | 0.45 m | image |
| Gunwale above water | 0.40 m | image |
| Bow horn / stern horn above gunwale | 0.9 m / 1.6 m | image |
| Deck (walkable) | 5.6 m long x 2.6 m wide | image, scaled to fit section 4 list |
| Deck overhang past hull side | port 0.9 m, starboard 0.5 m | image |
| Deck top above water | 0.48 m | image |
| Float | 5.4 m long, 0.38 m diameter | image |
| Float centre line from hull centre line | 3.0 m (port) | image |
| Booms | 2, each about 3.4 m along the curve, 0.14 m diameter, 2.6 m apart | image |
| Mast height above deck | 5.4 m | image |
| Upper spar | 8.2 m long, 0.12 m diameter | image |
| Lower spar | 5.6 m long, 0.11 m diameter | image |
| Sail area | about 16 m² | image |
| Steering paddle | 2.4 m shaft, blade 0.45 x 1.1 m | image |
| Whole canoe width (float side to starboard deck edge) | 4.5 m | sum |

Things that must fit **[DAVE]** (footprints from `data/items/structures.json`):

| Thing | Footprint (m) |
|---|---|
| Rough bed | 1.0 x 2.3 |
| Campfire | 1.0 x 1.0 |
| Chair | 0.6 x 0.6 |
| Mast base (fixed) | 0.8 x 0.8 |
| Crate, rolled mat, rope coil (fixed, model) | 0.7 x 1.6 strip |
| Captain's place at the stern | 2.6 x 1.0, kept clear |

Fit along the length (bow to stern): coil and mast 1.0 + crate strip 0.8 + bed 2.3 + gap 0.5 + captain 1.0 = 5.6 m.
Fit across the width: bed 1.0 + gap 0.3 + campfire 1.0 + gap 0.3 = 2.6 m. The chair fits beside the campfire.

Deck plan (bow at the left, outrigger at the bottom):

```
          starboard
 bow  +---------------------------------+  stern
      | MAST  crate  [   bed   ]  chair  |
      | coil   mat   [ campfire]   tiller|  [frame + paddle]
      +---------------------------------+
         |                  |
       boom               boom
   ======= float ==========
          port (outrigger)
```

- Two beds fit side by side (1.0 + 0.6 + 1.0 = 2.6 m) when the campfire is not there.
- A chest (0.76 x 0.5) fits in the gap between the bed and the captain's place.
- A smelter or a smithy does not fit. **[C-6]**
- The plan is a suggestion only. Players place things freely.

## 5. How it works

### 5.1 Speed (crab-claw sail, wind only)
The calculation has the same 3 steps as the raft (**[RAFT 5.1]**): wind speed, hull drag, heading loss. Only the numbers and the heading curve change.

1. **Wind speed**: `wind_mps` from `src/shared/weather.gd`, the mean wind. **[RAFT 5.1]**
2. **Hull drag**: `hull_factor = 0.80`. The long, sleek hull has much less drag than the logs (raft 0.35). **[DAVE]** "much faster". Number: **[C-5]**.
3. **Heading loss**: `heading_factor` from a table by `angle` off straight downwind. **[DAVE]** "if the wind is coming straight on this sail can sail 45 deg off that wind".

| Angle off downwind | Point of sail | `heading_factor` |
|---|---|---|
| 0° | downwind | 0.75 |
| 45° | broad reach | 0.90 |
| 90° | beam reach (wind across) | 1.00 |
| 120° | close reach | 0.85 |
| 135° | close-hauled (45° off the wind) | 0.60 |
| more than 135° | into the wind | 0 |

- The factor changes in a straight line between the table rows. **[C-7]**
- Reason for the shape: a crab-claw sail is fastest with the wind across. Downwind it is slower. Close to the wind it is slower again. **[C-7]**

`speed_mps = sail_share × min(wind_mps × hull_factor × heading_factor, top_mps)`

- `top_mps = 6.4` (2 times the raft cap). **[C-5]**
- Examples, wind across (90°): light wind 3 m/s gives 2.4 m/s. Normal wind 6 m/s gives 4.8 m/s. Strong wind 8 m/s or more gives 6.4 m/s (cap).
- Compare at normal wind 6 m/s: the raft straight downwind makes 2.1 m/s. The canoe makes 3.6 m/s downwind and 4.8 m/s across the wind.
- There is no sprint key and no paddling. **[RAFT 5.1]**
- The speed changes smoothly. The canoe takes about 6 s to reach a new speed (raft 10 s). It is lighter. **[C-8]**
- In the no-go zone (more than 135° off downwind) the canoe slows to a stop. It does not go backward.
- Going upwind: the captain sails a zig-zag (tacks). The canoe turns through the wind like a normal boat. It does not reverse ends (no shunting). The outrigger stays on the port side. **[C-9]**

### 5.2 Steering
- A and D turn the steering paddle. **[RAFT 5.2]**
- Turn rate: 3°/s at rest to 18°/s at top speed. It turns faster than the raft. **[C-8]**
- W and S: sail steps 0, 1/3, 2/3, full. **[RAFT 5.2]**
- The look of each step: at 0 the 2 spars close together and the sail is rolled tight between them, lashed. At each step up, the lower spar swings down and the sail opens one third more. **[C-10]**
- The spars turn about the mast by themselves to face the wind (look only). **[RAFT 5.2]**

### 5.3 Inventory (like a wagon) [DAVE]
- The canoe has its own inventory: 20 slots, 300 kg at most. These are the Small wagon numbers (`small_wagon` in `structures.json`). **[C-11]**
- The player looks at the crate on the deck and presses E. The canoe inventory opens. **[C-11]**
- The weight in the inventory does not change the speed. **[C-12]**
- The inventory stays with the canoe. It is saved with the canoe.
- If the canoe breaks up, the inventory contents float in a bundle at the spot. **[RAFT 5.10]**

### 5.4 Mount as captain, anchor, drift
- E on the steering paddle top: the player becomes the captain. E again: the player lets go. **[RAFT 5.3]**
- The canoe camera: third person, behind and above. It stands a little farther back than the raft camera, because the canoe is longer. **[C-13]**
- X: speed 0 at once, the sail furls, the invisible anchor drops. X again lifts it. **[RAFT 5.4]**
- With no captain and the anchor up, it drifts downwind at `wind_mps × 0.05`. **[RAFT 5.5]**

### 5.5 Players and building on the deck [DAVE]
- Players walk on the deck while the canoe moves. They do not slide. **[RAFT 5.6]**
- The deck acts as a floor for the hammer and for set-down things: a chair, a fire, a bed and any other thing that fits. **[DAVE]** **[RAFT 5.7]**
- Players can stand on the booms and on the float. They cannot place things there. **[C-14]**
- Nothing may stick out past the deck edge by more than 0.5 m. Nothing may stand higher than the mast top. **[RAFT 5.7]**
- A campfire on the deck does not burn the deck. **[RAFT 5.7]**

### 5.6 Waves, shallow water, damage
- Waves: the canoe rolls less than its narrow hull suggests, because the float holds it. It pitches more than the raft, because it is long. At most 4° roll and 5° pitch in a full storm. **[C-15]**
- Minimum water depth: 0.7 m (draft 0.45 m plus about 0.25 m). In shallower water it stops (aground). **[C-16]**
- Hit points: 400, the same as the raft. **[C-17]**
- Rock damage: 25 hit points for each 1 m/s above 1 m/s, the same rule as the raft. At top speed (6.4 m/s) one hit costs 135 hit points. A fast canoe on rocks breaks quickly. **[RAFT 5.10]**
- Attackers, wear, repair and break-up: the same as the raft. **[RAFT 5.10]**

### 5.7 How to build it [DAVE]
- The player picks "Outrigged Canoe" in the hammer menu, category Boats. **[DAVE]**
- The player places the blueprint on the water **near the beach**. Place rule: the ghost is green only when **all** of these are true: **[C-18]**
  1. The water under the middle and the 4 corners of the hull is at least 0.7 m deep.
  2. Dry land is within 20 m of the canoe middle.
  3. The canoe does not touch land, rock or another placed thing.
- The player hits the blueprint with the hammer to add the materials, as with other pieces. More than one player can fill it. **[DAVE]**
- When it is full, it becomes the canoe. It starts with its anchor down. **[RAFT 5.11]**
- The blueprint floats at the water surface while it is filled. It does not drift. **[C-18]**

Recipe proposal (blueprint cost) **[C-19]**:

| Material | Count | Used for |
|---|---|---|
| Log (`log`) | 8 | hull (dugout), float, booms, mast, spars |
| Plank (`lumber`) | 14 | deck, stern frame, steering paddle |
| Rope (`rope`) | 18 | lashings, rigging |
| Fibre cloth (`fibre_cloth`) | 8 | sail |
| Twine (`twine`) | 10 | sail seams and ties |
| Stick (`stick`) | 8 | deck rails, chocks, pegs |

- Hammer tier 1. No station. **[C-19]**
- The raft costs Log 10, Plank 24, Rope 12, Fibre cloth 6, Stick 10. The canoe costs fewer logs and planks and more rope and sail. **[C-19]**
- The canoe does not need the raft first. **[C-20]**

## 6. Network and server

The same as the raft (**[RAFT 6]**). The canoe is a second kind of the same raft system:
- A new `structures.json` row, `outrigged_canoe`, with the same `raft` block keys and the canoe numbers.
- One new key in the `raft` block: `polar`, the heading table of section 5.1 (pairs of angle and factor). A row without `polar` uses the raft rule (cos up to `max_off_wind_deg`). This is the only code change to the speed rule.
- Row keys for the inventory: `slots` 20, `max_kg` 300, as on the wagon.
- One new place rule key: `near_land_m` 20.
- No new protocol messages. `src/stream/server_rafts.gd` serves both kinds.

## 7. Existing systems to use

| Need | Existing system |
|---|---|
| Float, captain, sail steps, anchor, drift | `src/stream/server_rafts.gd` (log raft, PR #2553) |
| Wind speed and direction | `src/shared/weather.gd` |
| Waves | `weather.gd wave_size`, `src/client/raft_bob.gd` |
| Inventory on a placed thing | `structures.json` `slots` and `max_kg` (wagon) |
| Things on the deck move with it | `src/stream/server_carts.gd` (`on` and `spot`), raft build step 2 |
| Blueprint placed, then filled with the hammer | `data/items/blueprints.json`, the raft blueprint row |
| Hit points, wear, repair, rubble | `data/items/building_wear.json`, R-BUILD-TIER-WEAR |

## 8. Rulings that apply

The same as the raft (**[RAFT 8]**): R-CORE-NO-DEATH, R-CORE-NO-GATEKEEPING, R-CORE-GOOD-ENOUGH, R-BUILD-PLACE-FREE, R-BUILD-TIER-WEAR, R-ITEM-WEIGHTS (built in place, no pack item), R-ANIMAL-FEEL (no sliding), R-WATER-SEA.

## 9. Model notes (Blender script route)

- **Goal**: match the reference image (section 3) as closely as possible. **[DAVE]**
- **Route**: a Blender Python script builds the model from simple shapes. Meshy credits are 0, so no Meshy job. **[C-21]**
- **Style**: "photorealistic fantasy exaggerated" (the Meshy style ruling, used for the look).
- **Parts**: separate meshes in one `.glb`, so the game can move them:
  1. `hull`: dugout hull with both horns, stern rope collar, deck, deck rails, booms, float, mast, chocks, mast bands, stern frame, crate, rolled mat, rope coil.
  2. `paddle`: steering paddle. Pivot at the lashing on the upper cross bar.
  3. `spars`: upper and lower spars with their lashings. Pivot at the mast centre line.
  4. `sail`: the open sail, with about 12 x 8 vertices across its face, so a shader can make it fill and flap.
  5. `sail_furled`: the 2 spars closed with the sail rolled between them.
- **How to make the shapes in the script**:
  - Hull: a lofted shape along a curved spine. Cross sections: a U shape in the middle, getting narrower and higher to the 2 horn tips. 24 sections along the length, 16 points each.
  - Float: a tapered cylinder, 12 sides, with 2 cone ends.
  - Booms: a curve (Bézier) with a round bevel, 8 sides.
  - Mast and spars: tapered cylinders, 8 sides. The lower spar follows a curve.
  - Rope lashings and bands: rings of torus shapes, 6 sides. Or a normal-mapped band on a short cylinder, to save triangles.
  - Deck planks: thin boxes with small random length and width changes.
  - Adze marks and the sail weave: in the textures and the normal maps, not in the mesh.
- **Triangle budget** (the GTX 1050 Low tier must work):
  - hull: 16,000 at most. paddle: 800. spars: 1,500. sail: 1,000. sail_furled: 800.
  - Total under 20,000 for the closest level. Godot makes the distance levels on import.
- **Textures**: 1024 x 1024 maps, plain baseline JPEG, no ICC (`assets/tools_export/glbjpeg.py fix` then `check`). One set for wood and rope. One set for the sail mat. **[C-22]**
- The wood texture: red-brown with adze-mark normal map. Generate it in Blender from noise and a small cut-mark stamp, as for the building tiers (bake high to low, `lowbake.py`).
- The sail texture: diagonal weave, the stitched seams and the 2 patches painted in. Double-sided material.
- **Scale**: 1 unit = 1 m. Origin at the deck centre, at the waterline. +Z forward (the bow), +X right (starboard), as the raft local frame.
- **Collision**: the game builds simple boxes for the deck, the hull and the float, and a cylinder for the mast. The model needs no collision mesh.
- **Water**: the model has the full hull and float, not cut at the waterline.

## 10. Out of scope for the first build

- Paddling by players. A pole. Shunting (reversing the bow and the stern).
- A visible anchor.
- Sea creatures that attack boats, pirates, sea battles.
- Storm damage from waves.
- Capsizing. The float keeps it upright. **[C-15]**

## 11. Assumptions (open to Dave's change)

| Id | Assumption |
|---|---|
| C-1 | Decided by Dave, 13 Dec 2026: to within 45° of the wind (135° off downwind). |
| C-2 | Bow at the left of the image, stern at the right (tack and steering paddle). Outrigger on the port side. |
| C-3 | All sizes come from the image, corrected for the perspective by eye. |
| C-4 | The mast tilts forward about 3°. Rigging layout and rope size read from the image. |
| C-5 | Hull factor 0.80. Top speed 6.4 m/s (2 times the raft). |
| C-6 | Size rule: the raft rule (smallest scale that fits a bed, a campfire and a chair). A smelter or a smithy does not fit. |
| C-7 | Heading table: 0° 0.75, 45° 0.90, 90° 1.00, 120° 0.85, 135° 0.60, more 0. Straight lines between rows. |
| C-8 | 6 s to change speed. Turn rate 3°/s at rest to 18°/s at top speed. |
| C-9 | The canoe tacks like a normal boat. No shunting. The outrigger stays on the port side. |
| C-10 | Furled look: the 2 spars close together with the sail rolled between them. Each sail step opens the lower spar one third more. |
| C-11 | Inventory: 20 slots, 300 kg (the Small wagon numbers). E on the built-in crate opens it. The crate, mat and coil are part of the model. |
| C-12 | Load weight does not change the speed. |
| C-13 | The canoe camera stands a little farther back than the raft camera. |
| C-14 | Players can stand on the booms and the float. No placing there. |
| C-15 | Wave motion at most 4° roll and 5° pitch. It never capsizes. |
| C-16 | Minimum water depth 0.7 m. |
| C-17 | Hit points 400, as the raft. |
| C-18 | "Near the beach" = dry land within 20 m of the canoe middle. Water at least 0.7 m deep under the middle and 4 corners. The blueprint floats and does not drift while it is filled. |
| C-19 | Recipe: Log 8, Plank 14, Rope 18, Fibre cloth 8, Twine 10, Stick 8. Hammer tier 1, no station. |
| C-20 | The canoe does not need the raft to be built first. |
| C-21 | The model is made with a Blender script (no Meshy credits). |
| C-22 | 1024 textures, 2 texture sets. |

## 12. Open questions for Dave

1. Upwind: answered 13 Dec 2026. It sails to within 45° of the wind.
2. **Speed (C-5)**: is 2 times the raft (top 6.4 m/s, about 4.8 m/s in a normal wind across) the right "much faster"?
3. **Size (C-6)**: is the smallest size that fits a bed, a campfire and a chair right? Or must it also take 2 beds with a campfire?
4. **Inventory (C-11)**: is the Small wagon size (20 slots, 300 kg) right? Is E on the crate the right way to open it?
5. **Recipe (C-19)**: are the materials right?

## 13. After approval

1. Record the canoe ruling in `docs/RULINGS.md` by its procedure, with its check in `tools/check_dave_rules.py`.
2. Add the `polar` key and the `near_land_m` place rule to the raft system. Add the `outrigged_canoe` row and blueprint.
3. Make the model (section 9).
4. The canoe gets riders, deck building and damage with the raft build steps 2 and 3.

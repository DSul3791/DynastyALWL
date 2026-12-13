# Log raft: design

Status: **DRAFT for Dave's review. Do not build until Dave approves.**
Category: [Seafaring](categories/SEAFARING.md). Written 13 Dec 2026 in ASD-STE100 Simplified Technical English (Dave, 11 Dec 2026).

Marks used in this document:
- **[DAVE]**: Dave's words or his direct requirement (13 Dec 2026, unless a date is given).
- **[A-n]**: an assumption by this thread. Each one is open to Dave's change. The list is in section 11.

## 1. Dave's brief (13 Dec 2026)

> "We start small and build big. its all about being practical. so I was never a fan of the classic lashed together logs type raft but if you were desperate that should be the first boat. its fairly rudimentary and really slow on water. about the same as walking speed. It should have a simple square rigged sail and a rudder. you can build on anything you want that fits. It should work almost exactly the same as the raft in Ark Survival. However it does not get a sprint speed. its speed is completely controlled by the wind. whatever the wind speed is then reduced by the drag of the pour shapped hull since they are logs, then reduced by how far off straight down wind you are on your heading. this is how square rigged sails work. the raft should be large enough to accomodate a couple of people with a couple of beds, a campfire, a storage box or two maybe a smelter and smithy. when they press e on the tiller they mount the raft as the captain and get the camera view from the raft. pressing e again dismounts. the raft takes damage if it runs into rocks or gets attacked by something that can damage it."

> "we want it to look as close to that image as possible. that is our own created image."

The reference image is Dave's own image. A copy goes into the repository at `docs/design/images/log_raft_reference.jpg` with this document.

## 2. Summary

- The log raft is the first boat. It answers open question 1 in [SEAFARING.md](categories/SEAFARING.md). **[DAVE]**
- It is a flat platform of lashed logs with a plank deck, one mast, one square sail on a yard, and a stern rudder with a tiller. **[DAVE]**
- The wind alone moves it. Top speed is about walking speed (3.2 m/s). There is no sprint. **[DAVE]**
- Players walk on the deck while it moves. Players build on the deck. Built things move with the raft. **[DAVE]** (Ark raft behaviour, own code and art.)
- E on the tiller makes the player the captain. E again releases the tiller. **[DAVE]**
- Rocks and attackers damage it. **[DAVE]**

## 3. Look: analysis of the reference image

The image shows the raft from the port bow quarter, at a low angle. The stern and rudder are at the right. The bow is at the left. All sizes below are estimates from the image, scaled to the game sizes in section 4. **[A-1]**

### 3.1 Hull logs (bottom layer)
- 7 large round logs lie side by side, along the length of the raft. 7 cut ends show at the stern.
- Each log is about 0.75 m in diameter. The outer logs are a little larger than the inner logs.
- The log ends are cut flat with an axe or saw. The ends show growth rings and radial cracks. The end faces are lighter brown than the bark.
- The log ends are not in a line. Each log ends 5 to 20 cm before or after its neighbour.
- The bark is gone. The wood is brown with grey weathering. A dark wet band runs along the waterline. A thin green moss and algae tint covers the lower third of each log.
- The logs sit about half under the water. The top half shows.

### 3.2 Side rails and posts (second layer)
- A thinner log rail (about 0.35 m diameter) lies on top of the outer hull log on each side. It runs the full length.
- A second, thinner cross log runs across the bow end, at the same height.
- Short square posts stand up from the rail. Each post is about 0.25 x 0.25 m and 0.45 m high above the deck. The tops are cut flat.
- Posts stand at each corner and about every 1.6 m along each side. One tall post at the port bow corner holds a sail sheet.
- Small wooden pegs (treenails) go through the rails into the hull logs.

### 3.3 Lashings
- Thick three-strand rope, about 4 cm diameter, tan to golden brown.
- At each post, rope wraps 3 to 5 turns around the rail, the post and the hull log below. The turns are tight and parallel.
- Lashings are at each post position, so about 5 per side.
- The rope is frayed. Loose fibres stick out. Some lashings are darker where water reaches them.
- A coil of the same rope lies on the deck at the port bow, about 0.9 m across.

### 3.4 Deck
- Split half-logs and rough planks lie across the hull logs, from side to side.
- Each deck plank is about 0.25 to 0.35 m wide. Widths are not equal.
- The planks are grey-brown and weathered, lighter than the hull logs. Gaps of 1 to 3 cm show between planks.
- The deck top is about 0.45 m above the water.

### 3.5 Mast
- One straight round log, about 0.35 m diameter at the deck. It tapers to about 0.22 m at the top.
- It stands at about 40% of the length from the bow, on the centre line.
- Height: about 6.5 m above the deck. The top stands about 0.4 m above the yard.
- At the base, 6 to 8 short angled wooden chocks stand around the mast like roots. Each chock is about 0.5 m long. Rope binds them to the mast.
- Rope bands wrap the mast at 4 heights: above the chocks (about 0.4 m), at about 1.3 m, at about 3.4 m, and at the yard (about 6.1 m). Each band is 6 to 10 tight turns.
- The wood is darker brown than the deck, with long vertical cracks.

### 3.6 Yard
- One round spar, about 0.15 m diameter and about 6.0 m long. It is longer than the sail is wide by about 0.4 m at each end.
- It hangs across the mast near the top. A heavy rope collar (parrel) holds it to the mast.
- The yard ends are cut flat.

### 3.7 Sail
- One square sail. It hangs from the yard. It has no lower boom.
- Size: about 5.2 m wide at the head and 4.0 m high. The foot is a little narrower than the head (about 4.8 m).
- Material: rough cloth. Colour: cream to light beige, with brown stains and darker grime near the foot and the edges.
- Panels: stitched seams divide the sail into a grid of about 4 x 3 panels. Each seam shows as a line of large cross stitches.
- Patches: 2 large rectangular patches in darker tan cloth. Patch 1 is at the lower port corner (about 0.8 x 0.6 m). Patch 2 is at the right middle (about 0.8 x 0.6 m). Both have large stitches around the edge.
- About 18 short rope ties (robands) hold the head of the sail to the yard, about every 0.3 m.
- The sail fills with wind. It bellies forward. The foot edge curves.
- A heavy rope runs along the edges (bolt rope). Ropes from the 2 lower corners (sheets) run down to the deck posts.

### 3.8 Standing and running rigging
- 2 sheets: one from each lower sail corner to a post at the same side of the deck.
- 1 forestay: from the mast top to the bow cross log.
- 2 backstays: from the mast top to the 2 tall stern posts.
- 1 halyard: from the yard, up through the parrel, and down the mast to the base.
- All rigging is the same tan rope as the lashings, thinner (about 2.5 cm).

### 3.9 Stern, rudder and tiller
- 2 tall square posts stand at the stern, one at each side of the rudder. Each post is about 0.3 x 0.3 m and 2.0 m high above the deck.
- A horizontal cross beam joins the posts at about 1.2 m. Wooden pegs and heavy rope lashings hold it.
- The rudder hangs between the posts, at the centre of the stern. It is a flat blade of 5 vertical planks, held by 2 horizontal battens.
- The rudder blade is about 1.0 m wide and 2.6 m tall. Its lower aft edge slants. About 1.6 m of the blade is under the water.
- The rudder stock (the top of the rudder) has a rope lashing that lets it turn.
- The tiller is a round pole about 0.18 m diameter and about 3.0 m long. It goes forward from the rudder head over the deck, at about 1.2 m above the deck.
- Heavy rope lashings (6 to 10 turns) hold the tiller to the rudder head.
- A short brace plank goes out from the stern to the rudder post, at deck height.

### 3.10 Deck items in the image
- **Crate**: one wooden crate behind the mast. About 0.8 x 0.8 x 0.6 m. Dark brown boards. An X brace on each side. A plank lid. It matches the game's Wooden crate (`wooden_crate`, footprint 0.8 x 0.8).
- **Bedroll**: one rolled bedroll beside the crate. About 0.9 m long and 0.35 m diameter. Olive green cloth. 2 leather straps with buckles.
- These 2 items are **not** part of the raft model. They are game items that a player puts on the deck. **[A-2]**

### 3.11 Colours and wear
- Hull logs: mid brown, grey weathering, green tint below the waterline.
- Deck: lighter grey-brown, dry, worn.
- Posts, mast, tiller: dark brown, cracks.
- Rope: tan to golden brown, darker when wet.
- Sail: cream with brown stains, darker tan patches.
- General wear: weathered, used, not broken. No metal parts.

## 4. Size and deck room

| Part | Size | Source |
|---|---|---|
| Hull (7 logs) | 8.0 m long x 5.3 m wide | [A-1], to fit the list below |
| Deck (walkable) | 7.6 m x 5.0 m (38 m²) | [A-1] |
| Deck top above water | 0.45 m | image |
| Draft (logs under water) | 0.40 m | image |
| Mast height above deck | 6.5 m | image |
| Sail | 5.2 m x 4.0 m | image |
| Rudder under water | 1.6 m | image |

Dave's list must fit on the deck **[DAVE]**. Footprints come from `data/items/structures.json`:

| Thing | Footprint (m) | Count |
|---|---|---|
| Rough bed | 1.0 x 2.3 | 2 |
| Campfire | 1.0 x 1.0 | 1 |
| Chest | 0.76 x 0.5 | 1 |
| Wooden crate | 0.8 x 0.8 | 1 |
| Smelter | 1.2 x 1.2 | 1 |
| Stone forge (first smithy) | 2.35 x 3.0 | 1 |
| Mast base | 1.0 x 1.0 | fixed |
| Captain's place at the tiller | 5.0 x 1.2 | kept clear |

The total is about 23 m². The rest of the 38 m² is walkways. 2 players fit with all of these things. **[A-3]**

Suggested deck plan (bow at the top):

```
 bow  +-----------------------------+
      | campfire     crate   chest  |
      |   bed            bed        |
      |         [ MAST ]            |
      |   smelter       stone forge |
      |                             |
      |=========== tiller ==========|
 stern+------------[rudder]---------+
```

## 5. How it works

### 5.1 Speed (square sail, wind only) [DAVE]
The raft speed comes from the wind only. The calculation has 3 steps, in Dave's order:

1. **Wind speed**: the local wind speed at the raft, `wind_mps`, from `src/shared/weather.gd` (the wind where someone stands, with the sea breeze). Use the mean wind, not gusts. **[A-4]**
2. **Hull drag**: multiply by the log hull factor `hull_factor = 0.35`. **[A-5]**
3. **Heading loss**: multiply by `heading_factor = cos(angle)`. `angle` is the angle between the raft heading and straight downwind. At 0° the factor is 1. At 60° it is 0.5. At 90° or more it is 0. **[A-6]**

`speed_mps = min(wind_mps × hull_factor × heading_factor, top_mps)`

- `top_mps = 3.2` (the player walk speed in `data/movement.json`). **[DAVE]** "about the same as walking speed". **[A-7]** for the cap.
- There is no sprint key and no speed boost. **[DAVE]**
- Examples, straight downwind: light wind 3 m/s gives 1.05 m/s. Normal wind 6 m/s gives 2.1 m/s. Strong wind 10 m/s gives 3.2 m/s (cap).
- The speed changes smoothly. The raft takes about 10 s to reach a new speed. **[A-8]**
- With the wind more than 90° off the heading, the raft does not go forward. It does not go backward either. **[A-6]**
- Numbers go in a data file (`data/water/raft.json`), not in code.

### 5.2 Steering
- The captain turns the tiller with A and D. **[A-9]**
- The turn rate depends on speed, because a rudder needs water flow. At top speed it turns at 12°/s. At zero speed it turns at 2°/s (the captain sculls with the rudder). **[A-9]**
- W sets the sail. S furls the sail. A furled sail gives zero speed. **[A-10]**
- The yard turns by itself to face the wind (look only). **[A-11]**

### 5.3 Mount as captain [DAVE]
- The player looks at the tiller and presses E. The player becomes the captain.
- The captain stands at the tiller, one hand on it. The captain cannot use tools while at the tiller. **[A-12]**
- The camera changes to the raft camera: a third-person view behind and above the raft. The mouse turns the camera around the raft. **[A-13]**
- E again releases the tiller. The player stands at the tiller. The camera goes back to the player view.
- Only one captain at a time. A second player who presses E sees a short notice: "Someone has the tiller." **[A-14]**
- The captain leaves the tiller also on disconnect or at 1 health. **[A-14]**

### 5.4 Without a captain
- With no captain, the sail furls and the raft stops, as the Ark raft stops. **[A-15]**
- The raft stays where it stops. It does not drift. **[A-15]**

### 5.5 Players and things on the deck (Ark behaviour) [DAVE]
- Players walk on the deck while the raft moves. They move with the raft. They do not slide.
- Players jump on and off from the shore, from shallow water, or by swimming to it.
- A player swims up to the raft side and presses E or jumps to climb on. **[A-16]**
- Dropped items on the deck stay on the deck and move with it. **[A-17]**

### 5.6 Building on the raft [DAVE]
- The deck acts as a floor for the hammer and for set-down things. Any placeable thing that fits on the deck can go on it.
- The deck uses the floor grid (`FLOOR_GRID_M = 0.5` in `src/shared/placement_rules.gd`).
- Wall pieces snap to the deck edge at 2 m spacing, as on a foundation. **[A-18]**
- A thing on the raft stores the raft's id and its place on the deck. This follows the crate-on-cart pattern in `src/stream/server_carts.gd` (`on` and `spot`). The server moves all of them with the raft.
- Limit: nothing may stick out past the deck edge by more than 0.5 m. Nothing may stand higher than the mast top. **[A-19]**
- R-BUILD-PLACE-FREE applies: no count limit. The raft is a permanent thing for the 10 m clan rule. **[A-20]**
- A campfire on the deck burns normally. It does not set the deck on fire. **[A-21]**

### 5.7 Waves
- The raft floats on the water surface. It rocks with the waves from `weather.gd wave_size`: a slow roll and pitch, at most 4° in a full storm. **[A-22]**
- Players on deck do not fall off from waves. **[A-22]**

### 5.8 Shallow water and land
- The raft needs water at least 0.6 m deep (draft 0.4 m plus 0.2 m). In shallower water it stops (grounded). **[A-23]**
- A grounded raft takes no damage from the stop if its speed was under 1 m/s.
- A player in the water beside a grounded raft can push it, as a cart handle pulls a cart. **[A-23]**
- The raft never goes onto land.

### 5.9 Damage [DAVE]
- The raft has hit points like building pieces (R-BUILD-TIER-WEAR). Raft hit points: 400 (the "refined" ladder value in `building_wear.json`). **[A-24]**
- **Rocks**: the raft hits a rock, a boulder, a cliff or the shore at speed. Damage = 25 hit points for each 1 m/s of speed above 1 m/s. At top speed (3.2 m/s) one hit costs 55 hit points. The raft stops at the hit. **[A-25]**
- **Attackers**: anything that can damage a building can damage the raft. Today nothing in the game damages buildings. The raft gives the same hit hook for later attackers (alligators, sea creatures, pirates). **[A-26]**
- **Wear**: the raft wears like an unroofed building piece. **[A-27]**
- **Repair**: the hammer in Repair mode repairs the raft, as for building pieces.
- **At 0 hit points**: the raft breaks apart. The players fall into the water and swim (R-CORE-NO-DEATH: nobody dies from this). Half the raft materials float as rubble (`rubble_share 0.5`). Things on the deck keep their contents in a floating bundle at the spot. **[A-28]**

### 5.10 How to make it
- Hammer blueprint, not crafted in the pack (large thing, R-CRAFT-SMALL-BY-HAND). More than one player can finish it.
- The blueprint ghost goes on water at least 0.6 m deep, next to the shore. **[A-29]**
- Materials: Log ×10, Rough plank ×24, Rope ×12, Fiber cloth ×6, Stick ×10. **[A-30]**
- Any log kind counts as Log. **[A-30]**

## 6. Network and server

- The server owns the raft position, heading and speed. Clients send only the captain's keys (sail set or furled, tiller left or right). The server checks that the sender is the captain.
- The server moves the raft and everything on it each tick. It sends the raft state to clients in range, as for carts.
- Clients draw the raft and its riders smoothly between server states.
- All messages go through `src/stream/terrain_net.gd` (PONYTAIL_RULES 2.3).
- New protocol messages get added to `PROTOCOL.md`.

## 7. Existing systems to use

| Need | Existing system |
|---|---|
| Wind speed and direction | `src/shared/weather.gd` (`wind_mps`, local wind, `wind_dir`) |
| Waves | `weather.gd wave_size` |
| Moving world entity with things on it | `src/stream/server_carts.gd` (vehicle row, `on` and `spot`) |
| Placing on the deck | `src/shared/placement_rules.gd` floor grid and wall anchors |
| Hit points, wear, repair, rubble | `data/items/building_wear.json`, R-BUILD-TIER-WEAR |
| Swimming after a break-up | `src/shared/swim.gd` |
| Hammer blueprint | `data/items/blueprints.json`, `structures.json` |

## 8. Rulings that apply

- R-CORE-NO-DEATH: a break-up never kills. Players swim.
- R-CORE-NO-GATEKEEPING: the materials are common.
- R-CORE-GOOD-ENOUGH: first build is a simple version that works.
- R-BUILD-PLACE-FREE: no count limit on things on the deck.
- R-BUILD-TIER-WEAR: hit points, wear, repair, rubble.
- R-CRAFT-SMALL-BY-HAND and R-CRAFT-MAKING: hammer blueprint, no kit.
- R-ANIMAL-FEEL ("no teleporting or sliding"): riders stay on the deck without slipping.
- R-WATER-SEA: sea water stays salty on the raft.

## 9. Model notes (for a later Meshy or Blender job)

- **Goal**: match the reference image (section 3) as closely as possible. **[DAVE]**
- **Style**: "photorealistic fantasy exaggerated" (the Meshy style ruling).
- **Parts**: make 4 separate meshes in one `.glb`, so the game can move them:
  1. `hull`: hull logs, rails, posts, lashings, deck, mast, chocks, stern posts, cross beam, rope coil.
  2. `rudder_tiller`: rudder blade, rudder stock and tiller. Pivot at the rudder stock axis.
  3. `yard`: yard and parrel. Pivot at the mast centre line.
  4. `sail`: sail only, with about 10 x 8 vertices across its face so a shader can make it fill and flap. Plus a furled sail mesh (a rolled bundle along the yard).
- Rigging ropes: simple thin tubes or a game-drawn line, not baked into the hull, so they follow the yard. **[A-31]**
- **Triangle budget** (the GTX 1050 Low tier must work):
  - hull: 20,000 triangles at most.
  - rudder_tiller: 2,000. yard: 800. sail: 1,000. furled sail: 800.
  - Total under 25,000 for the closest level. Godot makes the distance levels on import, as for the station models.
- **Textures**: 1024 x 1024 maps (the Meshy export rule: 1k, plain baseline JPEG, no ICC; `assets/tools_export/glbjpeg.py`). One texture set for the wood and rope. One texture set for the sail cloth. **[A-32]**
- **Sail texture**: one-sided cloth drawn on both sides (double-sided material), with the 2 patches and the stitched seams painted in.
- **Scale**: 1 unit = 1 m. Hull 8.0 m long, 5.3 m wide. Origin at the deck centre, at the waterline.
- **Collision**: the game builds a simple box for the deck and a cylinder for the mast. The model needs no collision mesh.
- **Water**: the hull lower half sits under the water. The model has the full log, not a cut log.
- Do not make the crate or the bedroll in the raft model. They are separate game items.

## 10. Out of scope for the first build

- Paddles, oars or a pole for upwind travel. (See open question 2.)
- Anchors.
- Larger boats and sailing ships.
- Pirates and sea battles.
- Storm damage from waves.

## 11. Assumptions (open to Dave's change)

| Id | Assumption |
|---|---|
| A-1 | Hull 8.0 x 5.3 m, deck 7.6 x 5.0 m. The image shows a smaller raft. This size fits Dave's list. |
| A-2 | The crate and the bedroll in the image are placed game items, not part of the raft model. |
| A-3 | The deck plan in section 4 is a suggestion only. Players place things freely. |
| A-4 | Speed uses the mean wind, not gusts. |
| A-5 | Log hull drag factor 0.35 (35% of wind speed downwind). |
| A-6 | Heading factor = cos(angle off downwind); zero at 90° or more; no backward drift. |
| A-7 | Speed cap 3.2 m/s (walk speed) in very strong wind. |
| A-8 | About 10 s to change speed. |
| A-9 | A and D turn the tiller. Turn rate 2°/s at rest to 12°/s at top speed. |
| A-10 | W sets the sail, S furls it. |
| A-11 | The yard turns to the wind by itself, look only. |
| A-12 | The captain cannot use tools while at the tiller. |
| A-13 | Raft camera: third person, behind and above, mouse orbits. |
| A-14 | One captain at a time. Disconnect or 1 health releases the tiller. |
| A-15 | No captain: the sail furls, the raft stops and does not drift (Ark raft behaviour). |
| A-16 | A swimmer climbs on with E or a jump at the raft side. |
| A-17 | Dropped items stay on the deck and move with it. |
| A-18 | Wall pieces snap to the deck edge every 2 m. |
| A-19 | Nothing sticks out past the deck edge by more than 0.5 m. Nothing stands higher than the mast top. |
| A-20 | The raft is a permanent thing for the 10 m clan rule. |
| A-21 | A deck campfire does not burn the deck. |
| A-22 | Wave rock at most 4°. Players do not fall off from waves. |
| A-23 | Minimum water depth 0.6 m. A player in the water can push a grounded raft. |
| A-24 | Raft hit points 400. |
| A-25 | Rock damage 25 hit points for each 1 m/s above 1 m/s. |
| A-26 | Attackers use the same hit hook as buildings (none exist yet). |
| A-27 | The raft wears like an unroofed building piece. |
| A-28 | At 0 hit points: half the materials float as rubble; deck things keep their contents in a floating bundle. |
| A-29 | Blueprint ghost on water at least 0.6 m deep, next to the shore. |
| A-30 | Recipe: Log ×10, Rough plank ×24, Rope ×12, Fiber cloth ×6, Stick ×10. Any log kind. |
| A-31 | Rigging ropes are separate thin meshes or game-drawn lines. |
| A-32 | 1024 textures, two texture sets. |

## 12. Open questions for Dave

1. **Upwind travel.** A square sail cannot go against the wind. The wind turns slowly over game hours. Do you want a pole or paddle for slow travel against the wind (for example 1 m/s), or must players wait for the wind? Recommendation: a pole in water up to 3 m deep only.
2. **Drift.** With no captain, the raft stops (Ark). Do you prefer a slow drift with the wind?
3. **Size.** The image raft is smaller than 8.0 x 5.3 m. Is this size good?
4. **Recipe.** Are the materials in A-30 good?

## 13. After approval

1. Record the raft ruling in `docs/RULINGS.md` by its procedure, with its check in `tools/check_dave_rules.py`.
2. Make the model (section 9).
3. Build the raft in steps: (a) float, captain, wind speed and steering; (b) riders and building on the deck; (c) damage, repair and break-up.

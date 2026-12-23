# Log raft: design

Status: **APPROVED by Dave, 13 Dec 2026 ("I approve the document. start building it."). Assumptions stay open to his change after play.**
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
- The sail drives the raft up to 45° off downwind, never upwind. X drops or lifts an invisible anchor. **[DAVE]**
- Crafting makes a Log raft item. The player places it on the water with its anchor down. **[DAVE]**
- The raft has the image proportions, at the smallest scale that fits 2 beds, a storage box and a campfire: hull 5.8 x 4.2 m. **[DAVE]**
- Rocks and attackers damage it. **[DAVE]**

## 3. Look: analysis of the reference image

The image shows the raft from the port bow quarter, at a low angle. The stern and rudder are at the right. The bow is at the left. All sizes below keep the image proportions exactly. The scale is the smallest that fits 2 beds, a storage box and a campfire (section 4). **[DAVE]** (13 Dec 2026: "make the raft exactly the same dimensions as the raft in the image. feel free to scale it until a couple of beds and a storage box and a campfire can fit.") The proportions are read from the image. **[A-1]**

### 3.1 Hull logs (bottom layer)
- 7 large round logs lie side by side, along the length of the raft. 7 cut ends show at the stern.
- Each log is about 0.60 m in diameter. The outer logs are a little larger than the inner logs.
- The log ends are cut flat with an axe or saw. The ends show growth rings and radial cracks. The end faces are lighter brown than the bark.
- The log ends are not in a line. Each log ends 5 to 20 cm before or after its neighbour.
- The bark is gone. The wood is brown with grey weathering. A dark wet band runs along the waterline. A thin green moss and algae tint covers the lower third of each log.
- The logs sit about half under the water. The top half shows.

### 3.2 Side rails and posts (second layer)
- A thinner log rail (about 0.28 m diameter) lies on top of the outer hull log on each side. It runs the full length.
- A second, thinner cross log runs across the bow end, at the same height.
- Short square posts stand up from the rail. Each post is about 0.20 x 0.20 m and 0.36 m high above the deck. The tops are cut flat.
- Posts stand at each corner and about every 1.4 m along each side. One tall post at the port bow corner holds a sail sheet.
- Small wooden pegs (treenails) go through the rails into the hull logs.

### 3.3 Lashings
- Thick three-strand rope, about 3 cm diameter, tan to golden brown.
- At each post, rope wraps 3 to 5 turns around the rail, the post and the hull log below. The turns are tight and parallel.
- Lashings are at each post position, so 5 per side.
- The rope is frayed. Loose fibres stick out. Some lashings are darker where water reaches them.
- A coil of the same rope lies on the deck at the port bow, about 0.7 m across.

### 3.4 Deck
- Split half-logs and rough planks lie across the hull logs, from side to side.
- Each deck plank is about 0.20 to 0.28 m wide. Widths are not equal.
- The planks are grey-brown and weathered, lighter than the hull logs. Gaps of 1 to 3 cm show between planks.
- The deck top is about 0.36 m above the water.

### 3.5 Mast
- One straight round log, about 0.28 m diameter at the deck. It tapers to about 0.18 m at the top.
- It stands at about 40% of the length from the bow, on the centre line.
- Height: about 5.15 m above the deck. The top stands about 0.3 m above the yard.
- At the base, 6 to 8 short angled wooden chocks stand around the mast like roots. Each chock is about 0.4 m long. Rope binds them to the mast.
- Rope bands wrap the mast at 4 heights: above the chocks (about 0.3 m), at about 1.0 m, at about 2.7 m, and at the yard (about 4.8 m). Each band is 6 to 10 tight turns.
- The wood is darker brown than the deck, with long vertical cracks.

### 3.6 Yard
- One round spar, about 0.12 m diameter and about 4.75 m long. It is longer than the sail is wide by about 0.3 m at each end.
- It hangs across the mast near the top. A heavy rope collar (parrel) holds it to the mast.
- The yard ends are cut flat.

### 3.7 Sail
- One square sail. It hangs from the yard. It has no lower boom.
- Size: about 4.1 m wide at the head and 3.2 m high. The foot is a little narrower than the head (about 3.8 m).
- Material: rough cloth. Colour: cream to light beige, with brown stains and darker grime near the foot and the edges.
- Panels: stitched seams divide the sail into a grid of about 4 x 3 panels. Each seam shows as a line of large cross stitches.
- Patches: 2 large rectangular patches in darker tan cloth. Patch 1 is at the lower port corner (about 0.63 x 0.47 m). Patch 2 is at the right middle (about 0.63 x 0.47 m). Both have large stitches around the edge.
- About 15 short rope ties (robands) hold the head of the sail to the yard, about every 0.27 m.
- The sail fills with wind. It bellies forward. The foot edge curves.
- A heavy rope runs along the edges (bolt rope). Ropes from the 2 lower corners (sheets) run down to the deck posts.

### 3.8 Standing and running rigging
- 2 sheets: one from each lower sail corner to a post at the same side of the deck.
- 1 forestay: from the mast top to the bow cross log.
- 2 backstays: from the mast top to the 2 tall stern posts.
- 1 halyard: from the yard, up through the parrel, and down the mast to the base.
- All rigging is the same tan rope as the lashings, thinner (about 2 cm).

### 3.9 Stern, rudder and tiller
- 2 tall square posts stand at the stern, one at each side of the rudder. Each post is about 0.24 x 0.24 m and 1.6 m high above the deck.
- A horizontal cross beam joins the posts at about 0.95 m. Wooden pegs and heavy rope lashings hold it.
- The rudder hangs between the posts, at the centre of the stern. It is a flat blade of 5 vertical planks, held by 2 horizontal battens.
- The rudder blade is about 0.8 m wide and 2.05 m tall. Its lower aft edge slants. About 1.25 m of the blade is under the water.
- The rudder stock (the top of the rudder) rises to about 1.0 m above the deck. A rope lashing on it lets it turn.
- The tiller is a round pole about 0.14 m diameter and about 2.4 m long. It goes forward from the rudder head over the deck, at about 0.95 m above the deck.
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

Rule **[DAVE]**: the raft has the image proportions exactly. Scale it up only until 2 beds, a storage box and a campfire fit.

Image proportions **[A-1]**: deck length = 1.4 × deck width. Mast height above deck = 1.23 × hull width. Sail head width = 0.98 × hull width.

The smallest scale that fits the 4 things:

| Part | Size | Source |
|---|---|---|
| Hull (7 logs of 0.60 m) | 5.8 m long x 4.2 m wide | image proportions, scaled |
| Deck (walkable) | 5.6 m x 4.0 m (22 m²) | image proportions, scaled |
| Deck top above water | 0.36 m | image |
| Draft (logs under water) | 0.32 m | image |
| Mast height above deck | 5.15 m | image |
| Sail | 4.1 m x 3.2 m | image |
| Rudder under water | 1.25 m | image |

The things that must fit **[DAVE]** (footprints from `data/items/structures.json`):

| Thing | Footprint (m) | Count |
|---|---|---|
| Rough bed | 1.0 x 2.3 | 2 |
| Chest (storage box) | 0.76 x 0.5 | 1 |
| Campfire | 1.0 x 1.0 | 1 |
| Mast base | 1.0 x 1.0 | fixed |
| Captain's place at the tiller | 4.0 x 1.2 | kept clear |

Fit along the length (bow to stern): campfire 1.0 + gap 0.5 + beds 2.3 + gap 0.6 + tiller place 1.2 = 5.6 m.
Fit across the width: bed 1.0 + gap 0.5 + mast 1.0 + gap 0.5 + bed 1.0 = 4.0 m.

Deck plan (bow at the top):

```
 bow  +-------------------+
      | campfire   chest  |
      | bed  [MAST]  bed  |
      |                   |
      |===== tiller ======|
 stern+-----[rudder]------+
```

- A second storage box (crate 0.8 x 0.8) fits in the gap beside the campfire.
- A smelter (1.2 x 1.2) fits only if a bed or the campfire is not there. A smithy does not fit at this size. **[A-3]**
- Players can place things freely. This plan is a suggestion only.
- A bed on the deck follows the same shelter rule as on land (`shelter_needed`).

## 5. How it works

### 5.1 Speed (square sail, wind only) [DAVE]
The raft speed comes from the wind only. The calculation has 3 steps, in Dave's order:

1. **Wind speed**: the local wind speed at the raft, `wind_mps`, from `src/shared/weather.gd` (the wind where someone stands, with the sea breeze). Use the mean wind, not gusts. **[A-4]**
2. **Hull drag**: multiply by the log hull factor `hull_factor = 0.35`. **[A-5]**
3. **Heading loss**: multiply by `heading_factor`. `angle` is the angle between the raft heading and straight downwind. **[DAVE]** (13 Dec 2026: "a square sail cannot go against the wind it can go across the wind upto 45deg from downwind.")
   - From 0° to 45°: `heading_factor = cos(angle)`. At 0° it is 1.0. At 30° it is 0.87. At 45° it is 0.71. **[A-6]**
   - Past 45°: `heading_factor = 0`. The sail does not drive the raft. **[DAVE]**

`speed_mps = min(wind_mps × hull_factor × heading_factor, top_mps)`

- `top_mps = 3.2` (the player walk speed in `data/movement.json`). **[DAVE]** "about the same as walking speed". **[A-7]** for the cap.
- There is no sprint key and no speed boost. **[DAVE]**
- Examples, straight downwind: light wind 3 m/s gives 1.05 m/s. Normal wind 6 m/s gives 2.1 m/s. Strong wind 10 m/s gives 3.2 m/s (cap).
- The speed changes smoothly. The raft takes about 10 s to reach a new speed. **[A-8]**
- With the heading more than 45° off downwind, the raft slows to a stop. It does not go backward. There is no pole or paddle for upwind travel. **[DAVE]**
- Numbers go in data, not in code: the `raft` block of the `log_raft` row in `data/items/structures.json` (build step 1).

### 5.2 Steering
- The captain turns the tiller with A and D. **[A-9]**
- The captain can always turn the raft, also past 45° off downwind. Past 45° the raft only slows down. **[A-9]**
- The turn rate depends on speed, because a rudder needs water flow. At top speed it turns at 12°/s. At zero speed it turns at 2°/s (the captain sculls with the rudder). **[A-9]**
- Sail setting **[DAVE]** (13 Dec 2026: "you press w to increase the speed to this vessels maximum and this unfurals that sail. the sail is wrapped up tight when the speed is set to zero."):
  - The sail setting has 4 steps: 0, 1/3, 2/3 and full. **[A-10]**
  - Each press of W raises the setting one step, up to full (the vessel maximum). The sail unfurls more at each step. **[DAVE]**
  - Each press of S lowers the setting one step. **[A-10]**
  - At 0 the sail is wrapped up tight on the yard. The raft gets no drive from the wind. **[DAVE]**
  - Speed = setting × the wind speed result of section 5.1. **[A-10]**
  - The model shows each step: the sail drops from the yard by one third at each step. **[A-10]**
- The yard turns by itself to face the wind (look only). **[A-11]**

### 5.3 Mount as captain [DAVE]
- The player looks at the tiller and presses E. The player becomes the captain.
- The captain stands at the tiller, one hand on it. The captain cannot use tools while at the tiller. **[A-12]**
- The camera changes to the raft camera: a third-person view behind and above the raft. The mouse turns the camera around the raft. **[A-13]**
- E again releases the tiller. The player stands at the tiller. The camera goes back to the player view.
- Only one captain at a time. A second player who presses E sees a short notice: "Someone has the tiller." **[A-14]**
- The captain leaves the tiller also on disconnect or at 1 health. **[A-14]**

### 5.4 Anchor [DAVE]
- Dave, 13 Dec 2026: "pressing x drops some sort of an invisible anchor which holds the raft in place. it should still ride up and down with the waves. pressing x pulls up the anchor again."
- Dave, 13 Dec 2026: "pressing x instantly puts speed to zero, starts the animation of furling the sail and drops the anchor."
- X with the anchor up does 3 things at once **[DAVE]**:
  1. The sail setting goes to 0. The raft speed goes to 0 at once.
  2. The sail-furl animation starts. The sail rolls up tight on the yard.
  3. The anchor drops. The anchor has no model (invisible).
- With the anchor down, the raft holds its place and its heading. It still rides up and down and rocks with the waves.
- X again lifts the anchor. The sail setting stays at 0. The captain presses W to set the sail again. **[A-33]**
- A newly placed raft has its anchor down, so it does not float off. **[DAVE]**
- Any player on the deck can press X, not only the captain. **[A-33]** (Built in step 2.)
- With the anchor down, the sail drives nothing. Steering also does nothing. **[A-33]**
- A short notice shows: "Anchor down." or "Anchor up." **[A-33]**

### 5.5 Without a captain
- Dave, 13 Dec 2026: "if the anchor is up it will drift." **[DAVE]**
- With no captain and the anchor up, the sail furls. The raft drifts straight downwind. **[A-15]**
- A captain with the sail at 0 and the anchor up also drifts downwind. **[A-15]**
- Drift speed = `wind_mps × 0.05` (wind 6 m/s gives 0.3 m/s). Waves and rocks act on a drifting raft as on a sailed raft. **[A-15]**
- With the anchor down, the raft does not drift.

### 5.6 Players and things on the deck (Ark behaviour) [DAVE]
- Players walk on the deck while the raft moves. They move with the raft. They do not slide.
- Players jump on and off from the shore, from shallow water, or by swimming to it.
- A player swims up to the raft side and presses E or jumps to climb on. **[A-16]**
- Dropped items on the deck stay on the deck and move with it. **[A-17]**

### 5.7 Building on the raft [DAVE]
- The deck acts as a floor for the hammer and for set-down things. Any placeable thing that fits on the deck can go on it.
- The deck uses the floor grid (`FLOOR_GRID_M = 0.5` in `src/shared/placement_rules.gd`).
- Wall pieces snap to the deck edge at 2 m spacing, as on a foundation. **[A-18]**
- A thing on the raft stores the raft's id and its place on the deck. This follows the crate-on-cart pattern in `src/stream/server_carts.gd` (`on` and `spot`). The server moves all of them with the raft.
- Limit: nothing may stick out past the deck edge by more than 0.5 m. Nothing may stand higher than the mast top. **[A-19]**
- R-BUILD-PLACE-FREE applies: no count limit. The raft is a permanent thing for the 10 m clan rule. **[A-20]**
- A campfire on the deck burns normally. It does not set the deck on fire. **[A-21]**

Build step 2 notes (13 Dec 2026, thread's picks):
- The deck is a floor (structures.json `piece_kind` "floor", `top_m` 0.36). Stations, furniture and campfires snap to the deck top, as on a foundation. The ground under the deck does not count (no "too wet" refusal on a deck).
- Placed things and fires on the deck move and turn with the raft. Players on the deck are carried by their own client each frame.
- The raft cannot be taken down while something stands on its deck ("Take down what stands on it first.").
- Shortcut: loose items dropped on the deck do not ride yet.
- Wear: `building_wear.json` skips `piece_kind` "floor", so the raft leaves the plain wear ladder. Step 3 (#2562) reads its own HP (kind_tiers, 400) before that skip, so it still takes damage.
- Side effect, accepted: the deck edges are anchors like a ceiling's (railings, pillars and roof pieces can snap to them).
- New riders are looked for once a second while it moves; what rode last step rides on in between.

Fishing from a boat (TODO F1, 13 Dec 2026, thread's picks; the same for the Outrigged Canoe):
- Rod: a line cast from the deck goes with the boat, its float too. An angler on a sailing deck trolls and can land a fish.
- Shore net: it lies where it landed. It works from an anchored boat over water 0.3 to 3 m deep (fishing.json net depth_m). A boat that moves 2 m pulls it loose, and the player is told.
- Fish trap: it never stands on the deck. From the deck it goes down into the water beside the boat and stays there when the boat sails off. From a deck over it, it is opened by its rope: reach is measured level with the player when the trap lies up to 12 m below (`InteractRules.trap_reach_point`, server and client).
- Shortcut: the angler's own bite splash sound is heard in front of them, not at the trailing float, once the boat has gone 8 m.

### 5.8 Waves
- The raft floats on the water surface. It rocks with the waves from `weather.gd wave_size`: a slow roll and pitch, at most 4° in a full storm. **[A-22]**
- On the sea the drawn raft (and its blueprint) rides the same swell the sea is drawn with (`raft_bob.gd`, terrain_client `_sea_height_at`), so it is never awash (Dave 18 Dec 2026: "its half underwater"). The deck solids rise with it but do not tilt.
- Players on deck do not fall off from waves. **[A-22]**

### 5.9 Shallow water and land
- To sail, the raft needs water at least 0.5 m deep under its bow (draft 0.32 m plus about 0.2 m). In shallower water ahead it stops (grounded). A raft set down in the shallows sails out bow first. **[A-23]**
- A grounded raft takes no damage from the stop if its speed was under 1 m/s.
- A player in the water beside a grounded raft can push it, as a cart handle pulls a cart. **[A-23]**
- The raft never goes onto land.

### 5.10 Damage [DAVE]
- The raft has hit points like building pieces (R-BUILD-TIER-WEAR). Raft hit points: 400 (the "refined" ladder value in `building_wear.json`). **[A-24]**
- **Rocks**: the raft hits a rock, a boulder, a cliff or the shore at speed. Damage = 25 hit points for each 1 m/s of speed above 1 m/s. At top speed (3.2 m/s) one hit costs 55 hit points. The raft stops at the hit. **[A-25]**
- **Attackers**: anything that can damage a building can damage the raft. Today nothing in the game damages buildings. The raft gives the same hit hook for later attackers (alligators, sea creatures, pirates). **[A-26]**
- **Wear**: the raft wears like an unroofed building piece. **[A-27]**
- **Repair**: the hammer in Repair mode repairs the raft, as for building pieces.
- **At 0 hit points**: the raft breaks apart. The players fall into the water and swim (R-CORE-NO-DEATH: nobody dies from this). Half the raft materials float as rubble (`rubble_share 0.5`). Things on the deck keep their contents in a floating bundle at the spot. **[A-28]**
- Built (step 3): loose things do not float in this game, so the rubble washes up on the nearest dry shore (`server_rafts.gd` `break_up`). A raft worn to 0 breaks apart the same way. What stood on the deck is wrecked with it, and what it held (a chest, a fire's pot and wood, a building site's materials) washes up whole beside the rubble.

### 5.11 How to make it [DAVE]
- Dave, 13 Dec 2026: "recipe looks fine. creates a raft object that you have to place on the water. when you place it the anchor is down so it doesnt float off."
- **Coordinator decision, 13 Dec 2026:** the raft is a hammer blueprint (category Boats), not a crafted item. Reason: its materials weigh about 273 kg, and a player carries about 52 kg. Real weights stay (R-CORE-REAL-WEIGHTS). There is no pack item.
- The player picks Log raft in the hammer menu and places the blueprint on the water. The player hits the blueprint with the hammer to add the materials, as with other pieces. When it is full, it becomes the raft. **[A-30]**
- Materials (Dave approved): Log ×10, Rough plank ×24, Rope ×12, Fiber cloth ×6, Stick ×10. Build step 1: Rough plank is a retired item, so the blueprint uses Plank (`lumber`) ×24, the live plank item. **[A-30]**
- The placing ghost lies on the water surface. It is green on water of any depth under the middle and all 4 corners (Dave 15 Dec 2026: "it should just need to be in water"). The open sea counts as water. **[A-29]**
- A placed raft starts with its anchor down. **[DAVE]**

## 6. Network and server

- The server owns the raft position, heading, speed and anchor state. Clients send only keys: the captain's sail and tiller keys, and X from any player on the deck. The server checks the sender.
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
| Crafted item placed in the world | `data/items/recipes.json`, `structures.json` (item and placing rules) |

## 8. Rulings that apply

- R-CORE-NO-DEATH: a break-up never kills. Players swim.
- R-CORE-NO-GATEKEEPING: the materials are common.
- R-CORE-GOOD-ENOUGH: first build is a simple version that works.
- R-BUILD-PLACE-FREE: no count limit on things on the deck.
- R-BUILD-TIER-WEAR: hit points, wear, repair, rubble.
- R-CRAFT-MAKING: made at a station, no kit. Dave chose a crafted, placed item for the raft (13 Dec 2026).
- R-ANIMAL-FEEL ("no teleporting or sliding"): riders stay on the deck without slipping.
- R-WATER-SEA: sea water stays salty on the raft.

## 9. Model notes (for a later Meshy or Blender job)

- **Goal**: match the reference image (section 3) as closely as possible. **[DAVE]**
- **Style**: "photorealistic fantasy exaggerated" (the Meshy style ruling).
- **Parts**: make 4 separate meshes in one `.glb`, so the game can move them:
  1. `hull`: hull logs, rails, posts, lashings, deck, mast, chocks, stern posts, cross beam, rope coil.
  2. `rudder_tiller`: rudder blade, rudder stock and tiller. Pivot at the rudder stock axis.
  3. `yard`: yard and parrel. Pivot at the mast centre line.
  4. `sail`: sail only, with about 10 x 8 vertices across its face so a shader can make it fill and flap. Plus a furled sail mesh (a rolled bundle along the yard). The game shows the 1/3 and 2/3 steps by scaling the sail down from the yard and showing a partly rolled bundle. **[A-10]**
- Rigging ropes: simple thin tubes or a game-drawn line, not baked into the hull, so they follow the yard. **[A-31]**
- **Triangle budget** (the GTX 1050 Low tier must work):
  - hull: 18,000 triangles at most.
  - rudder_tiller: 2,000. yard: 800. sail: 1,000. furled sail: 800.
  - Total under 25,000 for the closest level. Godot makes the distance levels on import, as for the station models.
- **Textures**: 1024 x 1024 maps (the Meshy export rule: 1k, plain baseline JPEG, no ICC; `assets/tools_export/glbjpeg.py`). One texture set for the wood and rope. One texture set for the sail cloth. **[A-32]**
- **Sail texture**: one-sided cloth drawn on both sides (double-sided material), with the 2 patches and the stitched seams painted in.
- **Scale**: 1 unit = 1 m. Hull 5.8 m long, 4.2 m wide. Keep the image proportions exactly (section 4). Origin at the deck centre, at the waterline.
- **Collision**: the game builds a simple box for the deck and a cylinder for the mast. The model needs no collision mesh.
- **Water**: the hull lower half sits under the water. The model has the full log, not a cut log.
- Do not make the crate or the bedroll in the raft model. They are separate game items.

## 10. Out of scope for the first build

- Paddles, oars or a pole. Dave: no upwind travel.
- A visible anchor model.
- Larger boats and sailing ships.
- Pirates and sea battles.
- Storm damage from waves. Update 22 Dec 2026 (G12 boat trade slice 1, docs/TODO.md G12): the hull still takes no storm damage, but storm waves under way on the sea now wash cargo overboard (server_rafts.gd _rough, structures.json raft wash).

## 11. Assumptions (open to Dave's change)

| Id | Assumption |
|---|---|
| A-1 | Image proportions read as: deck length 1.4 × width; mast 1.23 × hull width; sail 0.98 × hull width. Result: hull 5.8 x 4.2 m, deck 5.6 x 4.0 m. |
| A-2 | The crate and the bedroll in the image are placed game items, not part of the raft model. |
| A-3 | The deck plan in section 4 is a suggestion only. A smelter replaces a bed or the campfire. A smithy does not fit. |
| A-4 | Speed uses the mean wind, not gusts. |
| A-5 | Log hull drag factor 0.35 (35% of wind speed downwind). |
| A-6 | Heading factor = cos(angle off downwind) from 0° to 45° (Dave set the 45° limit). Zero past 45°. No backward drift. |
| A-7 | Speed cap 3.2 m/s (walk speed) in very strong wind. |
| A-8 | About 10 s to change speed. |
| A-9 | A and D turn the tiller. Turn rate 2°/s at rest to 12°/s at top speed. Turning past 45° is allowed. |
| A-10 | Sail setting in 4 steps (0, 1/3, 2/3, full). W raises and S lowers one step. Speed = setting × wind result. The sail drops one third for each step. |
| A-11 | The yard turns to the wind by itself, look only. |
| A-12 | The captain cannot use tools while at the tiller. |
| A-13 | Raft camera: third person, behind and above, mouse orbits. |
| A-14 | One captain at a time. Disconnect or 1 health releases the tiller. |
| A-15 | No captain, anchor up: the sail furls and the raft drifts straight downwind at wind × 0.05 (Dave: it drifts; the speed is this thread's pick). |
| A-16 | A swimmer climbs on with E or a jump at the raft side. |
| A-17 | Dropped items stay on the deck and move with it. |
| A-18 | Wall pieces snap to the deck edge every 2 m. |
| A-19 | Nothing sticks out past the deck edge by more than 0.5 m. Nothing stands higher than the mast top. |
| A-20 | The raft is a permanent thing for the 10 m clan rule. |
| A-21 | A deck campfire does not burn the deck. |
| A-22 | Wave rock at most 4°. Players do not fall off from waves. |
| A-23 | Minimum water depth 0.5 m. A player in the water can push a grounded raft. |
| A-24 | Raft hit points 400. |
| A-25 | Rock damage 25 hit points for each 1 m/s above 1 m/s. |
| A-26 | Attackers use the same hit hook as buildings (none exist yet). |
| A-27 | The raft wears like an unroofed building piece. |
| A-28 | At 0 hit points: half the materials float as rubble; deck things keep their contents in a floating bundle. |
| A-29 | The placing ghost lies on the water surface; green on water of any depth under the middle and all 4 corners (Dave 15 Dec 2026). |
| A-30 | Coordinator decision 13 Dec 2026: a hammer blueprint placed on the water and filled with the materials. No pack item. (Dave approved the materials.) |
| A-31 | Rigging ropes are separate thin meshes or game-drawn lines. |
| A-32 | 1024 textures, two texture sets. |
| A-33 | After the anchor lifts, the sail setting stays 0 until W. Any player on the deck can use X. With the anchor down, sail and steering do nothing. A short notice shows the anchor state. |

## 12. Open questions for Dave

All questions answered 13 Dec 2026: upwind (no; the sail works to 45° off downwind), anchor (X), size (image proportions, smallest scale that fits), recipe (approved; a crafted item placed on the water, anchor down), drift (anchor up: it drifts).

## 13. After approval

1. Record the raft ruling in `docs/RULINGS.md` by its procedure, with its check in `tools/check_dave_rules.py`.
2. Make the model (section 9).
3. Build the raft in steps: (a) float, captain, wind speed and steering; (b) riders and building on the deck; (c) damage, repair and break-up.

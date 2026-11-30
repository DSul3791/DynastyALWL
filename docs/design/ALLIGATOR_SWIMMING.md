# Alligator: swimming so it can come in (MikeW, 8 Nov 2026)

The pack's American alligator is the last land-and-water animal not yet a species. It waits for swimming: an alligator lives in the water of a river mouth and ambushes from the surface (Dave 29 Nov 2026, below). Today a land animal stays out of water (the water edge rule in `_habitat_score`, the blocked check in movement), and only flocks sit on water (ducks: one record placed at the water level).

## What the model gives
Dave's own model, `assets/animals/alligator/Alligator_Al.glb` (27 Nov 2026; the WildMesh alligator was never in the pack). About 1.9 m in the file, drawn 3.8 m (`length_m`); its own baked material and textures; one skeleton whose rest pose lies belly and tail on the ground. Its nine clips are borrowed from other animals, so the row maps each role by name (`data/animals/models.json`):

| Role | Clip | Why |
|---|---|---|
| graze/stand 0, 12, alert 3, warn 10 (and jaw pop 16) | `fox_mon_xiaohuli_01_idle1` | a quiet idle; `cat_idle2` stands 3.04 times the flat rest height, over TALL_SHARE, so it is not used |
| walk | `cat_walk` | Dave: "ignore the dog walk its terrible", so the dog's `Walking` is never used |
| run, charge 11 | `Running` (dog) | the only run |
| lie 19 | its rest pose (`gait` 19 with `rest_all`: every bone held at rest, a slow breath in neck and chest) | belly and tail flat; the cat sleep curled it into a ball (Lane A 27 Nov) |
| bite | `leopard_skill_feipu` (pounce) | the lunge |
| strike | `leopard_skill_shuaiwei` (tail swipe) | an alligator's tail blow |
| die | `leopard_dead` | rolls onto its side |

No hit or drink clip. **Swim** (29 Nov 2026): the file has no swim clip, so the row's hand-made gait `swim` (`_gait_clip`, as its lie) holds every bone at rest (legs back flat along the body, belly level) and sweeps the 8 tail bones side to side about their up axis as a wave, 4 degrees at the base to 11 at the tip, each joint a little later, in 1.6 s; the trunk (`spine2`) and neck sway 2 and 1.5 degrees against it. The client plays it whenever the body is below the water level at its spot, at its swim pace (0.6 when still); the crawl is off in it and the tail lay keeps the tail level at the body's height. The server holds it surface_sink_m under the surface in deep water and lets it down only as deep as the water at the bank, so it walks out without a jump.

**Tail.** Every clip holds the tail up like a cat's. Dave: "all the actions need to let the tail drag on the ground". `src/client/tail_drag.gd` (a `SkeletonModifier3D`, like `bone_offsets.gd`) runs after the clip each frame: each tail bone keeps the clip's sideways heading, so the sway and the tail swipe stay, and is pitched so the next joint lies at its rest height above the floor, sloping down at most 70 degrees from a raised body (35 left it arched up behind the cat-arched hips in Lane A's pictures). The floor is the animal's own ground point (its node), so a `ground_clips` lift counts. It works from the bones' local poses: Lane A's first run read every `get_bone_global_pose` as 0 in the test. Row key `"tail_drag": [base ... tip bones]`.

**Legs and pace.** Dave, 27 Nov: "bend his legs more like a real alligator and slow down his walk so he crawls like a real alligator". The borrowed clips stand it tall, legs straight under it, hips high (Lane A at c817c7c3; turning the legs out alone did not read from the side). `src/client/crawl.gd` (row key `"crawl"`: hips, chest, one [upper, lower, foot] bone list per leg, and the clips it works in) runs after the clip and before the tail: the root bone pitches the back level (hips to chest as at rest, at most 25 degrees) and lets the body down until the hips are at their rest height, never up; each leg is then solved as two bones so the foot stays where the clip put it (stride unchanged, no sliding), pushed out to the rest width, with the elbow or knee bending out to the side and a little up. It works in the idle, idle variant, walk, bite and strike; the run stays a high walk, as a real alligator's does, and the body rises into it at once when it starts to run. Off when a death clip rolls the body onto its side. Checked off line on the file's skin: belly clearance over the rest pose's in the walk falls from 0.15 to 0.01 of the file's units (to under a tenth), in the idle and strike to about a third. The server walks it at 0.4 m/s (`animals.json` walk_mps, was 0.8); cat_walk's feet move 0.47 m/s (Lane A), so it plays at about 0.85 pace.

**Ground.** `tools/ground_check.gd` poses the raw clips, and their cat and fox tails dip through the ground, so its lowest points for this model are the tail's. `ground_m` (-0.07) and `ground_clips` (walk -0.06, run -0.06, the rest-pose lie -0.12) come from skinning the file off line with the tail laid down and the crawl applied (feet only).

## Smallest change that works
1. **Where it lives (server, `server_animals.gd`).** A row key `"water": {"swim": true, "surface_sink_m": 0.25, ...}`. A swimming species may stand on water cells: its height there is the water level minus `surface_sink_m` (the duck flock already reads `water_level`). The alligator's home is set by the river mouth rule below; the beaver's habitat accepts water and land within `bank_m` of it.
2. **How it moves.** The same state machine as every animal (graze, alert, flee, warn, charge). Fleeing keeps to the water; a charge from the water lunges `charge_m` onto the bank and stops at `bank_m`. No diving, no underwater; it rides the surface. Speed in water and on land come from `swim_mps` and `walk_mps`.
3. **How it is drawn (client, `animal_view.gd`).** One new role, `swim`, chosen when the record's height is at or below the water level at its spot (the client already has the water height for the duck flock). The row's clips name the swim clip; walk and run stay for land.
4. **Habitat keys.** It uses the guiding document's optional keys: `water_kind: ["fen", "bog", "river", "lake"]`, `lair: "den"` (a bank burrow), with the warm and mild biomes (never a cold one). The keys are already accepted by the loader (#552).
5. **Danger.** Defend values from the bear's row scaled to an ambush predator: short `threat_m` (3 m), long `corner_m` in water, a single hard bite (`damage` about 30), `recover_s` long. Fire keeps it off the bank like other animals.

## River mouths (Dave 29 Nov 2026, R-ANIMAL-ALLIGATOR)
Dave: "I would have alligators living near rivers where they meet the ocean. they might go out in the ocean for fishing and come back into the river. they never leave the water unless fighting with someone or something. they will attack other animals in their territory for food", and "they will probably have a spawn point in the river a little bit in from the ocean but not far and they won't go to far from there." In `server_animals.gd`, from the row's `water` keys:
- **Home** (`river_mouth`, the habitat score of a `stays_in_water` swimmer): river water (a water surface not on ocean ground) with the sea within `mouth_m` (250 m); never the sea itself, the bank or dry land. The spawn loop lets it be made on deep water; `tries` 24 spots, each refused at once on dry land. Its spawn spot is its home, as for every animal.
- **Not by the start** (`town_keep_m`, 1500 m): no home within that of the starter town's markers (`town`, never the spawn; the same point the wolves' `town_keep_m` uses), so a river mouth by the starter camp has none: the game does not want a new player dead.
- **Range** (`wander_m` 150): its wander from home is turned back into the water (`wet_goal`: the pick, else the same distance turned up to 180 degrees either way, else home), so it roams up the river and out to sea and back. A flight is turned the same way.
- **Only out to fight**: its warning and charge go out onto the bank (`charge_m` 8); when the fight ends (`server_big_game._calm`) it keeps its home and heads back to it, where every other animal takes the spot it stopped at as home.
- **Hunting** (`_hunt`): grazing in the water (lying in wait) with an animal of `prey` (deer, boar, rabbit, raccoon, beaver, mink, rat, frog, warthog, wildebeest, pronghorn) within `hunt_m` (8 m), never a player's companion, a bird in the air or one in a fire's light, it warns (the hiss: the low growl stands in until a recording, `creature_sounds.gd`) and charges it as big game takes on a dog (`foe_dog`); the bite on wild prey is `defend.prey_damage` (400: it kills), and the kill leaves a carcass. Deer come to drink at dusk and dawn. A player is met by the same defend rules as before.

## Tests
- `test_swimmers`: river-mouth home (not the sea, the bank, far up a river or by the town), made only in that water, roams and flees in the water, back to the water after a fight, the hunt (hiss first, the bite kills, a companion is never prey).
- `test_animal_spawn_wiring`: never in a cold biome.
- A swim test (new, small): a swimming record placed on a water cell sits at the water level minus `surface_sink_m`; it flees towards deeper water; a non-swimming species never enters water (unchanged behaviour for all others).

## What it reuses and what it adds
Reuses: species row recipe (`tools/add_species.py`), model checks, the flock's water-level lookup, the defend and temperament system. Adds: one row key (`water`), a water branch in the habitat score and the movement step, and one client role (`swim`). The same pieces would later let the beaver, goose and moose swim; the goose and beaver rows only need `"water": {"swim": true}` and their swim clips named.

## Decided (coordinator for Dave, 8 Nov 2026)
- The name stays "alligator" (realistic, light fantasy exaggeration).
- It attacks a swimming player and anyone at the water's edge: that is what makes a swamp dangerous. Its threat range applies in deep water as on the bank; a swimming player cannot outrun it.

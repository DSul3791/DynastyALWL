extends RefCounted

# Animals, step B (data/animals/animals.json; design items/ANIMALS_DESIGN.md, Steve's plan 2026-10-21): the rabbit only.
# Records live on the server only (nothing is saved): spawned out of sight around each player, dropped when nobody is near.
# A rabbit grazes, hops a few metres now and then, and bolts away from a player who comes within spook_m. Movement uses the
# shared Steering module with NPCs. Ticks by distance to the nearest player (10 / 3 / 0.5 Hz), so far animals cost almost nothing.

const Steering := preload("res://src/shared/steering.gd")
const RobotRules := preload("res://src/shared/robot_rules.gd")
const AnimalContact := preload("res://src/shared/animal_contact.gd")   # how near an animal comes to a player (keep_off_players)
const GearStealth := preload("res://src/shared/gear_stealth.gd")   # clothing noise and stealth (R-CLOTH-STEALTH-GEAR)
const WolvesScript := preload("res://src/stream/server_wolves.gd")
const BigGameScript := preload("res://src/stream/server_big_game.gd")
const ThievesScript := preload("res://src/stream/server_thieves.gd")
const FlocksScript := preload("res://src/stream/server_flocks.gd")
const GoblinsScript := preload("res://src/stream/server_goblins.gd")
const RaidersScript := preload("res://src/stream/server_raiders.gd")
const CompanionsScript := preload("res://src/stream/server_companions.gd")
const FlightScript := preload("res://src/stream/server_flight.gd")
const BeesScript := preload("res://src/stream/server_bees.gd")
const WeatherRules := preload("res://src/shared/weather.gd")
const FogShape := preload("res://src/shared/fog_shape.gd")
const FogGroundScript := preload("res://src/shared/fog_ground.gd")

const GRAZE := 0
const HOP := 1
const FLEE := 2
const ALERT := 3
const WARN := 10                # big game standing its ground (head down), then 11 charge, 12 recover (server_big_game.gd)
const PLAN_FRESH_MS := 1000     # a walk goal (plan) this recent goes in a moving animal's row (rows_near, protocol 168); an older one is not its way now
const STOP_PLAN_MS := 1000      # this long after its step stopped it, an animal's rows say it stops where it stands (row_plan): every player's next row, a lost one too
const PLAN_MIN_M := 0.5         # a goal nearer than this is where it stops: no bend (bend_plan)
const BEND_RAD := 0.6           # a step more than this off the line to its goal (about 35 degrees) is a detour: its plan is the way it goes (bend_plan)
const PLAN_AHEAD_S := 0.5       # a detour's plan is this far on at the step's pace
const AIR_DRAWN := [15, 17]     # server_flight FLY and GLIDE: drawn a delay behind (judged_ms); every other state at the present
const SNEAK := 13               # a thief creeping up on food, 14 running off with it (server_thieves.gd)
const HIDDEN := 5               # in its burrow: never sent, never hunted
const OVERSTEP_X := 1.25            # a step may run this much over its species' top speed (a lunge, a late tick) before _no_overstep cuts it
const OVERSTEP_M := 0.05            # and this far (a settle onto the ground)
const HIT_ZONES := ["body", "head", "chest", "hip", "leg"]   # animal_hit zone codes, the order of MikeW's animal_view HIT_ZONES (docs/design/hunt_feedback_server.md 3)
const HUNCH := 20               # wire only: a grazer standing out the rain, still, head low (animals_in_weather_design.md 6; GRAZE on the server)
const LIE := 19                 # wire only: a grazer bedded down outside its active hours, lying (the companions' LIE; protocol 148, docs/design/ANIMAL_RESTING.md)
const DRINK := 21               # wire only: a deer or stock animal at its drinking place, head down at the water (animals_at_water_server.md; GRAZE on the server)
const STAGGER := 4              # a quarter of the animals are looked at each tick

var cfg: Dictionary = {}
var _top_mps: Dictionary = {}     # species -> its top speed (RobotRules.top_speed), for _no_overstep
var _overstep_said: Dictionary = {}   # "species step_by" -> true: each cut kind of step printed once
var animals: Dictionary = {}       # id int -> {id, sp, num, pos Vector3, heading, state, target Vector3, timer, acc, home}
var watched: Dictionary = {}       # id int -> true: watched by an admin through the spyglass (set by the server scene each send pass), kept living
var ground_height: Callable        # (x, z) -> height
var ground_edited: Callable        # (x, z) -> bool: a dig or fill touches the ground there (edited_ground.gd); unset: none
var springs_near: Callable         # (Vector3, reach m) -> PackedVector3Array: the ground springs (heads) within reach, from the tiles (unset: none)
var blocked: Callable              # (x, z) -> bool (deep water)
var ice_cover_at: Callable         # (Vector3) -> Ice.cover there (0 open .. 1 a 20 cm sheet; 0.5, 10 cm, bears a person); set by the server scene
var _ice_cache: Dictionary = {}    # animals on ice: Vector2i(1 km band of z, 5 m of height) -> [Ice.cover, msec worked out]
var ice_moat_at: Callable          # (Vector3) -> true in a thaw's shore moat (frozen_water_look.md 4, #729): open water though the sheet bears; unset: none
var spring_ice_x: Callable         # (Vector3) -> the ice's share by springs (Jamie #739): 0 on the open brook below a spring, 0.5 within 10 to 30 m of a spring mouth or inflow, else 1; unset: 1 (wired with #719 step 2's spring rows)
var thunder_between: Callable      # (t0, t1 game seconds, centre, reach m) -> Thunder.strikes there (src/shared/thunder.gd); set by the server scene
var game_seconds: Callable         # () -> the game clock's seconds (thunder)
var _thunder_t: float = NAN        # game second the thunder was last looked at
var _claps: Array = []             # thunder on its way: [strike point, real msec of the flash, ids already flushed]
var walls: Callable                # (x0, z0, x1, z1, margin) -> bool, a wall or heavy station on that step (server_items.structure_blocks_step)
var in_cave_at: Callable           # (Vector3) -> bool, inside a cave with rock over it (terrain_server._in_cave, CAVE_ROOF_M of rock); unset: never (not the goblins' a["in_cave"] flag)
var crossing: Callable             # Steering's `cross`: every walker of this module stops at walls
var player_positions: Callable     # () -> Array of Vector3
var wall_ms: Callable              # () -> int, the wall clock in ms: the server sets Time.get_ticks_msec (a step is capped by it); unset, steps are not capped (tests tick faster than real time)
var player_stances: Callable       # () -> Array of stances in player_positions order (0 stand, 1 crouch, 2 sit, 3 lie)
var canopy: Callable               # (Vector3) -> bool, whether a spot is under a tree crown (forest for sight and habitat)
var canopy_ready: Callable         # (x, z) -> bool, whether the tree crowns round a spot are known yet (the flora chunks are made; a missing one is started on a worker)
var undergrowth: Callable          # (Vector3) -> bool, the spot is in bushes, ferns or tall grass (server_flora.in_undergrowth): moving through it rustles
var player_loud: Callable          # () -> Array of the loud thing each player did lately (server_action_cues.loud_kinds: "blow", "craft", "hurt", "dig" or ""), player_positions order
var player_stalk: Callable         # () -> Array of hunting skill factors (skills.json actions.stalk, 1.0 for a beginner) in player_positions order
var player_gear: Callable          # () -> Array of worn-gear stealth rows in player_positions order (server_items.peer_gear; GearStealth, clothing.json stealth)
var player_lit: Callable           # () -> Array of bools in player_positions order: carrying a burning torch or lantern (server_items.peer_lit; eyes_in_light)
var player_stealth: Callable       # () -> Array of Stealth levels 1..100 in player_positions order (server_items.peer_stealth_levels; docs/design/STEALTH.md)
var player_cover: Callable         # (Vector3) -> Array of [x, z, radius, top_y]: tree trunks and boulders near a player that can hide them from eyes
var sneak_xp: Callable             # (player index) -> void: Stealth practice, something near would have noticed that player but for the crouch or crawl
var fires: Callable                # () -> Array of Vector3, burning fires and torch bearers (server_items._lit_fires; wolves read the same list)
var fire_radius: Callable          # (Vector3) -> how far animals keep from that fire (server_items.fire_protect_m: a campfire's tier, 9 m for a torch or lantern burning in hand, a placed light's protect_m)
var wind: Callable                 # () -> the weather dictionary ("wind" 0..1 and "wind_dir" radians, the way it blows toward)
var weather_at: Callable          # (pos) -> the weather over that spot (terrain_server _weather_here: its tile row and 10 m height band, cached a second); unset: the one weather
var weather_ahead: Callable        # (hours) -> the weather dictionary that many game hours from now (WeatherScript.state; animals_in_weather_design.md 3); tests
var weather_ahead_at: Callable     # (hours, pos) -> the weather over that spot's row that many game hours from now; set, it is used instead
var row_of: Callable               # (pos) -> the tile row a spot is in (the storm look-ahead is kept per row)
var died: Callable                 # (species, position, source peer) when an animal is killed
var talkers = null                 # ServerTalkers (the dragons that talk, R-CREATURE-DRAGON-TALK); null: none
var last_dead: Dictionary = {}     # the body of the animal `died` is told of, set just before it: {"look": its id, "num": its row number (young: + YOUNG_NUM), "heading"} (dead_body_of)
var send_hit: Callable             # (peer, animal id, zone, at): a hit, for every player within hit_send_m (hunt_feedback_server.md 3)
var ticks_run: int = 0
var trails = null                  # game trails (server_trails.gd): every step into a new cell wears the grass a little
var snare_pass: Callable            # (id, species, from, to): a step by an animal near a player, for the set traps it comes up to (server_traps.gd on_pass)
var trap_freed: Callable            # (trap id, torn) when a held animal dies in its trap or tears out of it (server_traps.gd trap_freed); unset: none
var bait_draw: Callable             # (species, at) -> the baited pit trap it smells and goes to (server_traps.gd bait_draw), Vector3.INF for none; unset: none
var walk_cover: Callable            # (x, z) -> the top of a set pit trap's cover there (server_traps.gd cover_top), NAN for none: a walker crosses it on top; unset: none
var floor_top: Callable             # (at: Vector3) -> the top of a building floor (a foundation's, a floor piece's) under `at` and at most 5 cm above it, NAN for none (ServerItems._floor_top_below, floors only); unset: none
var ranges = null                  # animal places and their trails (server_ranges.gd): warrens, deer beds and feeding grounds; unset: no daily trips
var flocks = null                  # bird flocks on water (server_flocks.gd)
var bees = null                    # angry bee swarms out of a torn hive (server_bees.gd, Dave 18 Dec 2026)
var water_level: Callable          # (x, z) -> water surface height, NAN on dry land (flocks float on it)
var fresh_water_m: Callable        # (x, z) -> distance (m) to perennial fresh water from the baked tile (Stage E), NAN when the tile has none
var thieves = null                 # opportunists (fox; server_thieves.gd): smell loose food, creep up, take it and run
var drop_loot: Callable            # (item number, count, position) when a thief is killed carrying food
var drop_gear: Callable            # (item number, count, position, wear, inst): the same for gear a goblin took off remains (wear and quality kept)
var thief_stopped: Callable        # (peer, species, position) when a player hurts a goblin creeping to steal or carrying loot
var big_game = null                # defending big game (moose; server_big_game.gd): warn, dodgeable charge, recover
var biome_at: Callable             # (x, z) -> biome name of the ground there ("" unknown); species rows may list "biomes" weights (0 or missing = never)
var hour_now: Callable             # () -> hour of the game day 0..24 (the server's clock); species rows may list "active" {day, dusk, night} spawn chances 0..1
var sunrise_now: Callable          # (z) -> today's sunrise hour at that ground row (weather.gd sunrise_hour, the sun the sky there draws; NAN z: the
                                   # starter row's); unset keeps the fixed hours of period_of
var _sun: Dictionary = {}          # ground row (NO_ROW for NAN) -> [msec read, sunrise hour]: the sunrise moves a few minutes a game day, read again every 5 s
var sun_z: float = NAN             # the z of the animal (or player) being thought about now: its periods and trips go by the sun of its own row
                                   # (south of the equator the seasons are the other way round). Set by the tick before each step and the top-up per player.
const NO_ROW := -2147483648       # the _sun key for "no place given" (the starter row's sun)
var sun_row_m: float = 15360.0     # the tile rows the sun is read by (world.json tile_size_m, set by the server): one sunrise a row, as the sky draws a row's
var equator_row: int = 0            # the world's equator tile row (with row_of: a row's own day of the year, server_wolves.pup_season)
var season_at: Callable             # (position) -> the season there (Weather.season_at: half a year on across the equator); unset: season_now
var _here: Vector3 = Vector3.INF    # the animal (or player) whose step, spawn or hit is being worked out: its own row's season (_weather_for)
var air_at: Callable               # (Vector3) -> Weather.air_c at that point: its zone's air at that height, this hour (docs/design/one_temperature.md); unset: temp_c less the lapse
var no_spawn: Callable                # (x, z) -> bool: true within no_spawn_m of something a player put down (server_items.spawn_blocked; Dave 17 Nov 2026): no animal is made there
var lair_guarded: Callable            # (x, z, radius) -> bool: true when a burning placed fire lies within radius of a lair's mouth (lair.guard_m), so no new group comes (Dave 8 Nov 2026, decision 13)
var _lair_state: Dictionary = {}   # mouth "x,z" -> {"made": a group has been made here, "empty_since": seconds when it was found empty, -1 while a group is there}
var lair_path: Callable              # (mouth x, z) -> PackedVector3Array: the cave floor path from that den mouth to the den (tile goblin_den_paths), empty when none
var berry_bushes: Callable           # (Vector3, radius) -> PackedVector3Array: standing berry plants near a point, from flora chunks already made (goblins forage at them)
var bandit_camps = null              # server_bandits.gd: camp bandits and tethered horses take their own step (docs/design/BANDIT_CAMPS.md stage 2)
var raiders = null                  # roving goblin bands (server_raiders.gd, Dave 6 Dec 2026): night raids, moved by their band brain like pack wolves
var goblins = null                   # den life (server_goblins.gd): species with a "den_life" row sleep in the cave by day, watch fires and forage at night
var flight = null                    # single birds in flight (server_flight.gd, bird_flight_server_design.md): species with a "flight" row fly when they bolt
var taming = null                    # taming by feeding at a Food bowl (server_taming.gd, Dave 2 Dec 2026; terrain_server sets it): lure walks, tame ones
var companions = null                # companions (server_companions.gd): the stray a player befriends with food, then their dog (Dave 8 Nov 2026, decisions 5 and 6)
const CAVE_DEN_SPECIES := ["bear", "fox"]   # made at their cave dens by the top-up (TileTerrainData.ANIMAL_DEN_BY_SIZE); wolf packs take theirs in server_wolves
var cave_den_mouths: Callable         # (x, z, sp) -> PackedVector2Array: the mouths (world x, z) of the caves that species dens in, in the tile there (TileTerrainData.animal_den_mouths; bears, wolves, foxes, Dave 19 Nov 2026)
var cave_den_path: Callable           # (doorstep x, z, sp) -> PackedVector3Array: the walk from a cave den's doorstep into the cave to the den (TileTerrainData.animal_den_paths), empty when none
var lair_mouths: Callable             # (x, z) -> PackedVector2Array: the cave mouths (world x, z) of the tile there; species with a "lair" row spawn their groups at them (goblins, Dave 7 Nov 2026)
var season_now: Callable           # () -> "spring", "summer", "autumn" or "winter" (GameClock.season()); species rows may list "seasons" {name: {threat_x, spook_x}}
var traits: bool = true            # temperaments and young (Dave 6 Nov 2026); seeded tests that predate them turn this off, so every animal is born "defensive" with no young
var town: Vector2 = Vector2(INF, INF)   # the starter town (x, z): the middle of its NPC markers (server_npcs.gd town_point), the centre of the island level and of the stray dogs; never the spawn (Dave 9 Nov 2026)
var wolves = null                  # the pack brain (server_wolves.gd); wired by the server, tests may leave player_info unset
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var come_rng: RandomNumberGenerator = RandomNumberGenerator.new()   # the walk in's own draws (_come_in_spot), so it never shifts what rng decides (seeded tests)
var _come_seeded: bool = false     # come_rng takes its seed from rng's on first use, so a seeded test stays the same run to run
var come_in_on: bool = true        # new animals made out of sight walk in (_come_in_spot); off only in test_animal_open_refill's "before" run

var blood: Array = []              # drops [position Vector3, born msec] a wounded animal left, oldest first
var _next_id: int = 1
var _spawning_young: bool = false
const CarryRules := preload("res://src/shared/carry_rules.gd")
const TROPHIES_PATH := "res://data/items/trophies.json"
var _size_species = null           # G10 slice 5: trophies.json size.species, read once (size_species)
var _size_rng: RandomNumberGenerator = null   # G10 slice 5: the size rolls draw from their own generator, so the shared rng sequence (seeded tests, test_wolves) is unchanged
const YOUNG_NUM := 100             # a young animal is sent as its species number + 100 (a calf, cub, fawn, piglet or foal: the client draws it smaller)
const HIGH_NUM := 240              # species numbered 240 and up (bee_swarm, the big sea life) are never young: 100 to 239 is a young one (animal_view.gd is_young)
var _spawn_acc: float = 0.0
var _tick_no: int = 0
var _top_idx: int = 0
var _next_herd: int = 1
var _wind_s: float = 0.0
var _wind_dir: Vector2 = Vector2.ZERO
var _wx: Dictionary = {}           # this tick's weather (animals_in_weather_design.md 3): rain, snow, storm, wind, mist
# Where the valley fog lies (fog_ground.gd, the client's cold-air floor): one window per player, read from the world's tiles on a worker
# thread. fog_world {"tiles_dir", "tile_size_m"} is set by the host; empty (tests, no tiles) keeps the floor at sea level.
var fog_world: Dictionary = {}
var _fog_grounds: Array = []
const FOG_GROUNDS_MAX := 16        # windows kept (players together share one)
const CLEAR_SIGHT_M := 800.0      # in clear air with no fog the haze takes under FogShape's 53 % this near (about 900 m): sight needs no sums
var _water_spots: Dictionary = {}  # animals at water: Vector2i 50 m cell of the asker and reach -> [[stand spot, water point] or [], msec found]
var _storm_ahead: bool = false     # a storm (storm 0.5 or more) 12 to 24 game hours ahead: the falling pressure prey feel (lesson 4)
var _storm_rows: Dictionary = {}   # STORM_CELL_M cell -> its _storm_ahead (weather_ahead_at), looked at once a cell every weather.ahead_every_s real seconds
const STORM_CELL_M := 8000.0       # a quarter of a rain front cell (Weather.FRONT_CELL_M)
var _ahead_acc: float = INF        # real seconds since weather_ahead was last sampled
var _dogs: Array = []              # this tick's companion dogs as a presence for wild animals: [animal id, position, barking] (dog_companion_design.md 11)
var _herds: Dictionary = {}       # herd id -> Array of animal ids (3 to 6 deer)
var _fire_cache: Array = []       # [Vector3 fire, keep-off metres] this tick (fires, fire_radius)
var _noise_acc: float = 0.0       # time since the last undergrowth sample (_sample_noise)
var _noise_from: Array = []       # player positions at the last sample
var _player_vel: Array = []       # per player (the _noise_from order): ground velocity (x, z) over the last noise sample, m/s
var _noisy: Array = []            # per player (player_positions order): how much farther they are sensed for rustling undergrowth (1.0 none)
var _heard: Array = []            # per player (player_positions order): how far a loud action carries (senses.action_heard_x; 0.0 none), past stance and cover
var _stealth: Array = []          # per player (player_positions order): Stealth 0..1 ((level - 1) / 99), from the last noise sample
var _hides: Array = []            # per player: [x, z, radius, top_y] rows of what near them can hide them (player_cover), from the last noise sample
var _gear: Array = []             # per player: their worn gear's stealth row (player_gear), from the last noise sample
var _moving: Array = []           # per player: whether they moved at walking pace or more over the last noise sample (clothes are heard only then)
var _gear_cfg: Dictionary = {}    # clothing.json stealth, read once
var _lit: Array = []              # per player: whether they carry a burning torch or lantern (player_lit), from the last noise sample
var _in_brush: Array = []         # per player: whether they are in undergrowth (bushes, ferns, tall grass), from the last noise sample
var _sneak_paid_ms: Dictionary = {}   # player index -> when their last Stealth practice was (senses.sneak_xp_s apart)


# True when the step from (x0, z0) to (x1, z1) goes through a wall or heavy station, grown by the body margin.
func _init() -> void:
	crossing = Callable(self, "crosses_wall")


func crosses_wall(x0: float, z0: float, x1: float, z1: float) -> bool:
	return walls.is_valid() and bool(walls.call(x0, z0, x1, z1, float(cfg.get("wall_margin_m", 0.3))))


const DRY_LINE_STEP_M := 2.0   # dry_line looks for deep water this often along the way
const FED_NEAR_M := 4.0        # a meal counts when its graze ends this near the bush or fishing spot it went to (_ate)
const PICK_TRIES := 4          # fresh picks of a wander, a herd drift or a forage spot before the animal stays where it is
const BLOCKED_PAUSE_S := 1.5    # a walk blocked short of its target: this long a pause before the next pick (not a whole graze)
const FLEE_CHECK_M := 6.0       # a flight checked every this many metres run: one that got less than FLEE_GAIN of it from where it was is going round in circles
const FLEE_GAIN := 0.5          # (Dave 24 Nov 2026 play test: a deer at a marsh "just spins in circles not able to run away", its flight line across water)
const OPEN_MIN_M := 6.0         # a way out is this long a clear run at least (_open_way)
const OPEN_MAX_M := 15.0        # and looked along this far
const OPEN_PASS_M := 2.5        # never a way that passes nearer than this to what it flees
const BAY_S := 1.5              # cornered with no way out: it stands at bay this long, facing the threat, then tries again


# Whether a walker that keeps out of deep water (`blocked`) can go straight from `from` to `to`: no deep water every DRY_LINE_STEP_M along the
# line, nor at its end. A swimmer always can. A wander, a herd's drift or a bear's forage picked across a river or into a lake left the animal
# at the bank, its legs refused at every step (robots' hour-long roam 23 Nov 2026: frogs stood up to 11 minutes, bears up to a minute, facing
# water). Cost: one water read per 2 m of the pick, once a pick (seconds apart per animal).
func dry_line(def: Dictionary, from: Vector3, to: Vector3) -> bool:
	if swims(def) or not blocked.is_valid():
		return true

	var gap: Vector2 = Vector2(to.x - from.x, to.z - from.z)
	var n: int = maxi(ceili(gap.length() / DRY_LINE_STEP_M), 1)

	for i in range(1, n + 1):
		var p: Vector2 = Vector2(from.x, from.z) + gap * (float(i) / float(n))

		if bool(blocked.call(p.x, p.y)):
			return false

	return true


# True when a wall or heavy station stands on the straight line between two points (no body margin): a blow never lands through one,
# either way (an enemy's charge at a player behind a wall, a player's jab at an animal behind one; coordinator's fight walk, 23 Nov 2026).
func wall_between(from: Vector3, to: Vector3) -> bool:
	return walls.is_valid() and bool(walls.call(from.x, from.z, to.x, to.z, 0.0))


const CAVE_ROOF_GAP_M := 1.0   # one end this much higher than the other across a cave's roof line: the roof is between them (in_cave asks 2 m of rock over the feet)


# A blow between an animal and a player (either way): never through a wall, nor through a cave's roof. Animals off a cave path walk the hill over a cave, so one
# end inside a cave with rock over it and the other not is rock between them (physical world audit round 6, 23 Nov 2026: a wolf on the hill could
# bite a player in a shallow passage under it); at a mouth, level with each other, the two still meet. Asked last in each hit test: the walls first, the caves only for an animal already in reach.
func blow_blocked(from: Vector3, to: Vector3) -> bool:
	return wall_between(from, to) or (in_cave_at.is_valid() and absf(from.y - to.y) > CAVE_ROOF_GAP_M and bool(in_cave_at.call(from)) != bool(in_cave_at.call(to)))


func setup() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/animals.json"))
	cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {}

	# Every species' reaction distances live in one table (animals.json reactions, Dave 19 Nov 2026); the rows read them as alert_m, spook_m, safe_m.
	var reactions: Dictionary = cfg.get("reactions", {}).get("notice_flee_safe_m", {})

	for sp in reactions:
		var row: Variant = reactions[sp]

		if not (row is Array) or (row as Array).size() != 3:
			push_error("animals.json reactions.notice_flee_safe_m.%s: not [notice_m, flee_m, safe_m]" % sp)
		elif cfg.get("species", {}).has(sp):
			cfg["species"][sp]["alert_m"] = float(row[0])
			cfg["species"][sp]["spook_m"] = float(row[1])
			cfg["species"][sp]["safe_m"] = float(row[2])

	for sp in cfg.get("species", {}):
		if not reactions.has(sp):
			push_error("animals.json reactions.notice_flee_safe_m: no row for %s (it would never notice a player)" % sp)

	_gate_on_models()

	rng.randomize()   # luck-exempt: world wildlife placement, no player outcome
	wolves = WolvesScript.new()
	wolves.host = self
	big_game = BigGameScript.new()
	big_game.host = self
	thieves = ThievesScript.new()
	thieves.host = self
	flocks = FlocksScript.new()
	flocks.host = self
	bees = BeesScript.new()
	bees.host = self
	goblins = GoblinsScript.new()
	goblins.host = self
	raiders = RaidersScript.new()
	raiders.host = self
	goblins.trust.cfg = species_def("goblin").get("ally", {})
	flight = FlightScript.new()
	flight.host = self
	companions = CompanionsScript.new()
	companions.host = self


# A goal for seeing an animal (a row's sighting_goal, the tawny owl's "Spot a tawny owl at night"). terrain_server asks once a second:
# sighting_spots() walks the animals once ([pos, event, within_m, night_only] for each one whose species has a sighting goal, out of its
# burrow and not in a trap: usually none to a few owls), then sighted_in() checks each player against that short list, so the cost is the
# animals plus players x spots, never players x animals (gate review of #2093).
func sighting_spots() -> Array:
	var spots: Array = []

	for id in animals:
		var a: Dictionary = animals[id]
		var row: Dictionary = species_def(str(a["sp"])).get("sighting_goal", {})

		if not row.is_empty() and int(a["state"]) != HIDDEN and not a.has("held"):
			spots.append([a["pos"], str(row.get("event", "")), float(row.get("within_m", 25.0)), bool(row.get("night_only", false))])

	return spots


# [event, night_only] for the first spot within its within_m of `at`, [] when there is none.
static func sighted_in(spots: Array, at: Vector3) -> Array:
	for spot in spots:
		if (spot[0] as Vector3).distance_to(at) <= float(spot[2]):
			return [str(spot[1]), bool(spot[3])]

	return []


func species_def(sp: String) -> Dictionary:
	return cfg.get("species", {}).get(sp, {})


# A species row with needs_model (the fantasy creatures, Dave 6 Dec 2026: "get them in the game") is spawned in the wild only once its
# model file is in the build: its models.json scene must exist, else its row takes model false and _top_up skips it, so code can land
# in dev before every model does and no creature is ever drawn as a code-built stand-in. Admin and test spawns are not gated.
func _gate_on_models() -> void:
	var rows: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/models.json"))
	var models: Dictionary = (rows as Dictionary).get("species", {}) if rows is Dictionary else {}

	for sp in cfg.get("species", {}):
		var def: Dictionary = cfg["species"][sp]

		if bool(def.get("needs_model", false)):
			def["model"] = ResourceLoader.exists(str(models.get(sp, {}).get("scene", "")))


# A row number is a young animal's (species + YOUNG_NUM) only from 100 to 239; 240 and up are species of their own (HIGH_NUM).
static func is_young(num: int) -> bool:
	return num >= YOUNG_NUM and num < HIGH_NUM


# Admin and tests: put an animal down at once (x, z; the ground gives y). Returns its id or 0. over_cap: a player's own companion made
# beside them (server_companions._make_live) is never refused by server_cap; it still counts toward it, so the wild ones make room.
func spawn(sp: String, x: float, z: float, over_cap: bool = false) -> int:
	var def: Dictionary = species_def(sp)
	_here = Vector3(x, 0.0, z)   # young in its own row's season

	if def.is_empty() or (animals.size() >= int(cfg.get("server_cap", 150)) and not over_cap):
		return 0

	var y: float = float(ground_height.call(x, z)) if ground_height.is_valid() else 0.0

	if def.has("flock") and not bool(def["flock"].get("on_land", false)) and water_level.is_valid():
		y = float(water_level.call(x, z))   # a flock sits on the surface (a land flock, such as gulls on a beach, stands on the ground)
	elif swims(def):
		y = swim_height(def, x, z)   # a swimmer put down in water rides the surface

	if is_nan(y):
		return 0

	var id: int = _next_id
	_next_id += 1
	var pos: Vector3 = Vector3(x, y, z)
	animals[id] = {"id": id, "sp": sp, "num": int(def.get("number", 0)), "pos": pos, "heading": rng.randf() * TAU, "state": GRAZE,   # luck-exempt: which way a new animal faces
		"target": pos, "timer": _graze_time(def), "acc": 0.0, "home": pos, "hp": float(def.get("health", 5.0)), "herd": 0, "alarm": -1.0, "burst": 0.0, "alert": 0.0, "burrow": pos if float(def.get("burrow_m", 0.0)) > 0.0 else Vector3.INF, "to_burrow": false}

	if def.has("flock"):
		var span: Array = def["flock"].get("birds", [6, 14])
		animals[id]["birds"] = rng.randi_range(int(span[0]), int(span[1]))   # luck-exempt: how many birds in a flock

	if def.has("tame"):
		animals[id]["tame"] = rng.randf()   # luck-exempt: how tamable this horse is born (0 flighty, 1 friendly)

	if def.has("den"):
		animals[id]["den"] = pos   # where it spawned is its den (a bear's, near the river: habitat near_fresh_water_m); it ranges round it and defends it

	if traits:
		var span: Vector2i = level_span(x, z)
		animals[id]["level"] = rng.randi_range(span.x, span.y)   # luck-exempt: an animal's level, from where it lives on the island
		animals[id]["hp"] = float(animals[id]["hp"]) * level_x(animals[id], "hp")

	if traits and def.has("temperament") and not _spawning_young:
		animals[id]["temper"] = _draw_share(def["temperament"])   # its inherent temperament (passive, defensive, neutral, aggressive, friendly)

	if def.has("defend"):
		var share: float = float(def.get("protective_share", 0.3))

		if traits and def.has("young"):
			share = float(def["young"].get("share", 0.0)) if _young_season(def) else 0.0

		animals[id]["protective"] = share > 0.0 and not _spawning_young and rng.randf() < share and not (over_cap and def.has("young"))   # luck-exempt: whether this animal has young with it; one put down (a companion made again, Hob's horses, a trap's live catch) brings no wild young (animals audit 2-6); a kind with no young keeps its protective share
		animals[id]["cool"] = 0.0

		if traits and def.has("young") and bool(animals[id]["protective"]):
			_spawn_young(id)

	# Starving (ANIMAL_SCENARIOS gap 10): a bear or a big cat is born hungry at its season's chance where it spawns (hunger.seasons).
	if traits and def.has("hunger") and not _spawning_young and not bool(animals[id].get("protective", false)):   # a mother keeps to her young
		animals[id]["starving"] = _born_starving(def)

	return id


# G10 slice 5 (trophies.json "size"): a wild adult of a size species gets its own size, once, where the wild ones are made (the herd and
# single spawns, the places' groups, a wolf pack). Its health follows it. Young, pups, companions, tame and penned animals, named beasts and
# mine guardians are made elsewhere or marked after the spawn, and keep 1 (no "size" key).
func apply_size(id: int) -> void:
	if not animals.has(id):
		return

	var a: Dictionary = animals[id]

	if is_young(int(a["num"])) or a.has("mother") or not size_species().has(str(a["sp"])):
		return

	if _size_rng == null:
		_size_rng = RandomNumberGenerator.new()
		_size_rng.seed = rng.seed ^ 0x51ED   # from the server's seed (reading it does not move rng): a seeded run stays the same run

	var f: float = CarryRules.size_factor(_size_rng.randf(), _size_rng.randf())   # luck-exempt: how big a wild animal is born (two rolls averaged)
	a["size"] = f
	a["hp"] = float(a["hp"]) * f


func size_species() -> Array:
	if _size_species == null:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TROPHIES_PATH)) if FileAccess.file_exists(TROPHIES_PATH) else null
		_size_species = parsed.get("size", {}).get("species", []) if typeof(parsed) == TYPE_DICTIONARY else []

	return _size_species


# True where no animal may be made (no_spawn_m round anything a player put down). Asked for every member's own spot, not only a group's centre.
func no_spawn_at(x: float, z: float) -> bool:
	return no_spawn.is_valid() and bool(no_spawn.call(x, z))


# Young (Dave 6 Nov 2026): a mother with young runs from a player sooner, but a player who comes between her and them (near a young
# one) is attacked hard, unless the player is in a fire's or torch's light (Dave 25 Nov 2026). The young are animals of the same species that follow her at follow_m and run when she runs.
func _spawn_young(mother: int) -> void:
	var m: Dictionary = animals[mother]
	var y: Dictionary = species_def(m["sp"])["young"]
	var span: Array = y.get("count", [1, 2])
	var kids: Array = []
	_spawning_young = true

	for _kid_n in rng.randi_range(int(span[0]), int(span[1])):   # luck-exempt: how many young
		var ang: float = rng.randf() * TAU   # luck-exempt: where each young one keeps to
		var off: Vector3 = Vector3(cos(ang), 0.0, sin(ang)) * float(y.get("follow_m", 3.0))

		if no_spawn_at(m["pos"].x + off.x, m["pos"].z + off.z):
			continue

		var kid: int = spawn(m["sp"], m["pos"].x + off.x, m["pos"].z + off.z)

		if kid > 0 and animals.has(kid):
			animals[kid]["mother"] = mother
			animals[kid]["off"] = off
			animals[kid]["num"] = int(m["num"]) + YOUNG_NUM
			animals[kid]["hp"] = float(animals[kid]["hp"]) * float(y.get("hp_x", 0.3))
			animals[kid]["temper"] = "passive"
			animals[kid].erase("den")
			kids.append(kid)

	_spawning_young = false
	m["young"] = kids


# Whether young are about in the current season (young.seasons; every season without a clock).
func _young_season(def: Dictionary) -> bool:
	var season: String = _season_here()
	return season == "" or season in def["young"].get("seasons", ["spring", "summer"])


# The season where the animal being worked out is (_here: its row's own, across the equator half a year on), else the calendar's; "" with no clock.
func _season_here() -> String:
	if season_at.is_valid() and _here.is_finite():
		return str(season_at.call(_here))

	return str(season_now.call()) if season_now.is_valid() else ""   # starter-calendar: the fallback with no place or no season_at (tests)


# A mother's living young (ids still in the map), or [].
func _young_of(a: Dictionary) -> Array:
	return (a.get("young", []) as Array).filter(func(k): return animals.has(k))


# One key from {key: share} weighted by its share (keys in sorted order so a seed gives the same draw).
func _draw_share(shares: Dictionary) -> String:
	var keys: Array = shares.keys()
	keys.sort()
	var total: float = 0.0

	for k in keys:
		total += maxf(float(shares[k]), 0.0)

	var r: float = rng.randf() * total   # luck-exempt: an animal's inherent temperament

	for k in keys:
		r -= maxf(float(shares[k]), 0.0)

		if r < 0.0:
			return str(k)

	return str(keys.back()) if not keys.is_empty() else "defensive"


# Temperament (Dave 6 Nov 2026): every animal has one. Passive animals hide or run at all costs and never attack; defensive ones run
# but attack a player inside their threat range; neutral ones ignore a player until it is inside their threat range; aggressive ones
# do not run and attack from twice as far; friendly ones come up to a player and never attack. The kinds are in animals.json "temperament".
func temper_of(a: Dictionary) -> String:
	return str(a.get("temper", "defensive"))


func _temper_row(a: Dictionary) -> Dictionary:
	return cfg.get("temperament", {}).get("kinds", {}).get(temper_of(a), {})


# The species' change for this season ({threat_x, spook_x}), e.g. a bear hungry after its winter sleep is bolder in spring.
func _season_row(def: Dictionary) -> Dictionary:
	var season: String = _season_here()

	if not def.has("seasons") or season == "":
		return {}

	return def["seasons"].get(season, {})


# The food-stealing row an animal goes by (server_thieves.gd): its species' thief row, or the hunger one while it is starving (gap 10).
func thief_row(a: Dictionary) -> Dictionary:
	if bool(a.get("starving", false)) and species_def(a["sp"]).has("hunger"):
		return cfg.get("hunger", {}).get("thief", {})

	return species_def(a["sp"]).get("thief", {})


# Whether this animal may attack at all (server_big_game.warn asks). The young never do; passive and friendly animals only when
# forced (a mother whose young a player has come between).
func may_attack(a: Dictionary, forced: bool = false) -> bool:
	if a.has("mother"):
		return false

	if a.has("tamed_by") or a.has("penned"):
		return false   # tamed by feeding (server_taming.gd): it never charges (Dave: no violent taming; a bear "if you do it right")

	if bool(a.get("starving", false)):
		return true   # a starving animal fights whatever its temperament (gap 10)

	return forced or bool(_temper_row(a).get("attacks", true))


# A young animal keeps to its mother: walks where she walks (at its own spot beside her), runs when she runs.
func _step_young(a: Dictionary, dt: float, near_d: float = INF, near_p: Vector3 = Vector3.INF) -> void:
	var m: Dictionary = animals[a["mother"]]
	var def: Dictionary = species_def(a["sp"])
	a["target"] = m["pos"] + a["off"]
	var far: float = Vector2(a["pos"].x - a["target"].x, a["pos"].z - a["target"].z).length()
	var running: bool = int(m["state"]) == FLEE or int(m["state"]) == WARN + 1   # charging

	# A cub a player comes right up to runs (Dave 26 Nov 2026: "if its a baby it should run"), and so does one whose mother is warning or
	# fighting a player near it: away from the player, until they are young.run_till_m off; then it goes back to her.
	var close_m: float = float(def.get("young", {}).get("close_run_m", 0.0))

	if close_m > 0.0 and near_p != Vector3.INF:
		var fighting: bool = int(m["state"]) in [WARN, big_game.WARN_POP, WARN + 1, big_game.STRIKE]
		var till: float = float(def["young"].get("run_till_m", 20.0))

		if near_d <= close_m or (fighting and near_d <= till):
			a["cub_run"] = true
		elif near_d > till:
			a.erase("cub_run")

		if a.has("cub_run"):
			var away: Vector2 = Vector2(a["pos"].x - near_p.x, a["pos"].z - near_p.z)
			away = away.normalized() if away.length() > 0.01 else Vector2.RIGHT
			a["target"] = a["pos"] + Vector3(away.x, 0.0, away.y) * 8.0
			running = true
	else:
		a.erase("cub_run")

	# A hider's young (deer, elk, pronghorn: young.hides; ANIMAL_SCENARIOS gap 12) does not run with her: it drops where it is and lies
	# still (drawn lying) until she is calm again, then goes back to her. A follower's young (moose, horse, wildebeest) runs at her side.
	var warning: bool = int(m["state"]) == WARN or int(m["state"]) == big_game.WARN_POP

	if bool(def.get("young", {}).get("hides", false)) and (running or warning or a.has("hiding")) and not int(m["state"]) in [GRAZE, HOP]:
		a["hiding"] = true
		a["state"] = GRAZE
		a["target"] = a["pos"]
		return

	a.erase("hiding")
	a["state"] = FLEE if running else (HOP if far > 1.0 else GRAZE)

	if a["state"] == GRAZE:
		return

	var speed: float = float(def.get("flee_mps", 7.5)) if running else float(def.get("walk_mps", 1.5)) * (2.0 if far > 6.0 else 1.0)
	var moves: Array = _walk_moves(a, def)   # a young swimmer (a moose calf) follows its mother into the water
	var ground_for: Callable = moves[0]
	var blocked_for: Callable = moves[1]

	plan(a, a["target"])   # where it is going: sent with its row (protocol 168, rows_near)
	var r: Dictionary = walk_step(a["pos"], a["target"], speed, dt, ground_for, blocked_for, 0.4, a["heading"], crossing)

	if r["moved"]:
		a["pos"] = r["pos"]
		a["heading"] = r["heading"]
		a["step_by"] = str(a.get("step_by", "")) + " young"   # which branch moved it (_no_overstep)


# A tame horse or donkey pulling a Horse log sleigh (server_carts._lead sets hitch_at, the spot in front of the sleigh): it walks there, up
# to HITCH_MPS, so it trots over to the sleigh when first hitched and keeps up with it after.
const HITCH_MPS := 6.0


func _hitched_step(a: Dictionary, dt: float) -> void:
	a["acc"] = 0.0
	var was: Vector3 = a["pos"]
	var to: Vector3 = a.get("hitch_at", was)
	var flat: Vector2 = Vector2(to.x - was.x, to.z - was.z)

	if flat.length() < 0.05:
		if bool(a.get("moving", false)):
			a["stopped_ms"] = Time.get_ticks_msec()

		a["moving"] = false
		return

	var step: float = minf(flat.length(), HITCH_MPS * dt)
	var go: Vector2 = flat.normalized() * step
	a["heading"] = flat.angle()
	a["pos"] = Vector3(was.x + go.x, lerpf(was.y, to.y, step / flat.length()), was.z + go.y)
	a["moved_ms"] = Time.get_ticks_msec()
	a["moving"] = true
	plan(a, to)
	note_past(a, was, int(dt * 1000.0))


# One drop of blood where a wounded animal is (a trail: every_m apart, at most max_drops per animal, max_total on the map,
# gone after life_s seconds).
func _drop_blood(a: Dictionary) -> void:
	var sp: Dictionary = cfg.get("blood", {})

	if int(a["drops"]) >= int(sp.get("max_drops", 24)):
		return

	a["drops"] = int(a["drops"]) + 1
	a["last_drop"] = a["pos"]
	blood.append([a["pos"], Time.get_ticks_msec()])

	while blood.size() > int(sp.get("max_total", 200)):
		blood.pop_front()


# Burrow spots (protocol 87, MikeW 3 Nov): the burrows of living animals within send_radius_m of a point, nearest first, at most
# burrows_sent (default 40). The client draws a small mound at each so a new player can see where rabbits live.
func burrows_near(point: Vector3) -> PackedVector3Array:
	var radius: float = float(cfg.get("send_radius_m", 120.0))
	var found: Array = []
	var spots: Array = []

	if _in_pass:   # a send pass: the burrows filed by cell (begin_send_pass), in the cells round the point
		for cx in range(floori((point.x - radius) / PASS_CELL_M), floori((point.x + radius) / PASS_CELL_M) + 1):
			for cz in range(floori((point.z - radius) / PASS_CELL_M), floori((point.z + radius) / PASS_CELL_M) + 1):
				spots.append_array(_pass_burrows.get(Vector2i(cx, cz), []))
	else:
		for id in animals:
			spots.append(animals[id].get("burrow", Vector3.INF))

	for b in spots:
		if b == Vector3.INF:
			continue

		var d: float = Vector2(b.x - point.x, b.z - point.z).length()

		if d <= radius:
			found.append([d, b])

	found.sort_custom(func(l, r): return l[0] < r[0])
	var out: PackedVector3Array = PackedVector3Array()

	for f in found.slice(0, int(cfg.get("burrows_sent", 40))):
		out.append(f[1])

	return out


# Inland bird nests (MikeW, 3 Nov; items side: Sal, data/items/nests.json): fixed spots, one chance per nests.cell_m square, so a
# nest is in the same place every visit and its id (kind and cell) stays the same for the robbed-nest record. A grouse nest lies on
# open ground of a grouse biome (heath, boreal forest, tundra); a songbird nest sits under trees or bushes of a songbird biome. The
# chance per cell is nests.<kind>_chance x the species' biome weight; slopes over slope_max never hold one.
func nests_near(point: Vector3, reach: float) -> Array:
	var ncfg: Dictionary = cfg.get("nests", {})
	var cell: float = float(ncfg.get("cell_m", 48.0))
	var out: Array = []
	_nest_pending = false

	if cell <= 0.0 or not ground_height.is_valid():
		return out

	var x0: int = int(floor((point.x - reach) / cell))
	var x1: int = int(floor((point.x + reach) / cell))
	var z0: int = int(floor((point.z - reach) / cell))
	var z1: int = int(floor((point.z + reach) / cell))

	for cz in range(z0, z1 + 1):
		for cx in range(x0, x1 + 1):
			for kind in ["grouse", "songbird"]:
				var spot: Variant = _nest_in_cell(kind, cx, cz, cell, ncfg)

				if spot != null and Vector2(spot.x - point.x, spot.z - point.z).length() <= reach:
					out.append({"id": "%s:%d:%d" % [kind, cx, cz], "kind": kind, "pos": spot})

	return out


# The kept nest answers a ground edit at `centre` could change: each square's answer holds the nests within send_radius_m of its middle, and a
# nest reads its ground up to NEST_SLOPE_LOOK_M from its spot. Only those squares are worked out again; the others stay (a town crew edits the
# ground every few ticks, and clearing every square made each player's nests be worked out again 4 times a second).
const NEST_SLOPE_LOOK_M := 3.0   # _nest_in_cell's slope look
const NEST_KEEP_MS := 60000      # every kept answer is worked out again at least this often
var _nest_cleared_ms: int = 0

func _forget_nests_near(centre: Vector3, radius: float) -> void:
	var step: float = float(cfg.get("nests", {}).get("send_cell_m", 24.0))
	var reach: float = float(cfg.get("send_radius_m", 120.0)) + radius + NEST_SLOPE_LOOK_M + 0.5

	for key in _nest_send_cache.keys():
		if Vector2((float(key.x) + 0.5) * step - centre.x, (float(key.y) + 0.5) * step - centre.z).length() <= reach:
			_nest_send_cache.erase(key)


# Nest spots for the client (protocol 91, MikeW 4 Nov): every grouse and songbird nest within send_radius_m of a point, as
# [PackedVector3Array positions, PackedByteArray kinds (0 grouse, 1 songbird)]. The answer only depends on the point's
# nest_send_cell_m square, so it is worked out once per square and kept (the spots never move).
var _nest_send_cache: Dictionary = {}
const NEST_DRY_M := 0.05            # a nest's ground stands at least this far above any water there (river, pond or sea)
var _nest_pending: bool = false    # set by nests_near when some cell's tree crowns were not known yet: that answer is not kept


func nest_spots_near(point: Vector3) -> Array:
	var step: float = float(cfg.get("nests", {}).get("send_cell_m", 24.0))
	var key: Vector2i = Vector2i(int(floor(point.x / step)), int(floor(point.z / step)))

	if Time.get_ticks_msec() - _nest_cleared_ms > NEST_KEEP_MS:
		_nest_send_cache.clear()   # water that moved in after an edit (a dug channel filling) is seen within a minute
		_nest_cleared_ms = Time.get_ticks_msec()

	if _nest_send_cache.has(key):
		return _nest_send_cache[key]

	var centre: Vector3 = Vector3((float(key.x) + 0.5) * step, point.y, (float(key.y) + 0.5) * step)
	var spots: PackedVector3Array = PackedVector3Array()
	var kinds: PackedByteArray = PackedByteArray()

	for nest in nests_near(centre, float(cfg.get("send_radius_m", 120.0))):
		spots.append(nest["pos"])
		kinds.append(0 if str(nest["kind"]) == "grouse" else 1)

	if _nest_pending:   # the flora round some cell is still being made: answer now, ask again next time (songbird nests were never kept, 5 Nov PC look)
		return [spots, kinds]

	if _nest_send_cache.size() >= 256:
		_nest_send_cache.clear()

	_nest_send_cache[key] = [spots, kinds]
	return _nest_send_cache[key]


# The nest of `kind` in one cell, or null. Deterministic: a hash of the kind and the cell picks the roll and the spot.
func _nest_in_cell(kind: String, cx: int, cz: int, cell: float, ncfg: Dictionary) -> Variant:
	var sp: String = "grouse" if kind == "grouse" else "songbirds"
	var def: Dictionary = species_def(sp)

	if def.is_empty():
		return null

	var h: int = hash([kind, cx, cz, int(ncfg.get("seed", 7))])
	var roll: float = float(h & 0xFFFF) / 65535.0
	var fx: float = float((h >> 16) & 0xFF) / 255.0
	var fz: float = float((h >> 24) & 0xFF) / 255.0
	var x: float = (float(cx) + 0.1 + 0.8 * fx) * cell
	var z: float = (float(cz) + 0.1 + 0.8 * fz) * cell

	if roll >= float(ncfg.get(kind + "_chance", 0.0)) * biome_weight(def, x, z):
		return null

	var y: float = float(ground_height.call(x, z))

	if is_nan(y) or (blocked.is_valid() and bool(blocked.call(x, z))):
		return null

	# Only on dry ground (Dave 3 Dec 2026: a nest with eggs on a river bed under the water): no water drawn over it, a shallow edge or the sea included.
	var water: float = float(water_level.call(x, z)) if water_level.is_valid() else NAN

	if not is_nan(water) and water > y - NEST_DRY_M:
		return null

	var steep: float = 0.0

	for d in [Vector2(NEST_SLOPE_LOOK_M, 0.0), Vector2(0.0, NEST_SLOPE_LOOK_M)]:
		var other: float = float(ground_height.call(x + d.x, z + d.y))
		steep = maxf(steep, absf(other - y) / NEST_SLOPE_LOOK_M if not is_nan(other) else 9.0)

	if steep > float(ncfg.get("slope_max", 0.5)):
		return null

	if canopy.is_valid() and canopy_ready.is_valid() and not bool(canopy_ready.call(x, z)):
		_nest_pending = true   # the crowns here are not in the cover index yet, so "under trees" cannot be told: no nest for now, not kept
		return null

	var under_trees: bool = canopy.is_valid() and bool(canopy.call(Vector3(x, y, z)))

	if kind == "songbird" and canopy.is_valid() and not under_trees:
		return null   # a songbird nests in a bush or low tree

	if kind == "grouse" and under_trees:
		return null   # a grouse nests on open ground, in heather or long grass

	return Vector3(x, y, z)


# The blood trail within send_radius_m (or big_game_send_m, the wider) of a point (nearest first, at most max_sent), dropping what has dried.
func blood_near(point: Vector3) -> PackedVector3Array:
	var life_ms: int = int(float(cfg.get("blood", {}).get("life_s", 240.0)) * 1000.0)
	var now: int = Time.get_ticks_msec()

	while not blood.is_empty() and now - int(blood[0][1]) > life_ms:
		blood.pop_front()

	var radius: float = maxf(float(cfg.get("send_radius_m", 120.0)), float(cfg.get("big_game_send_m", 0.0)))   # as far as a wounded deer is sent (R-ANIMAL-SEEN-FAR)
	var found: Array = []

	for drop in blood:
		var d: float = Vector2(drop[0].x - point.x, drop[0].z - point.z).length()

		if d <= radius:
			found.append([d, drop[0]])

	found.sort_custom(func(l, r): return l[0] < r[0])
	var out: PackedVector3Array = PackedVector3Array()

	for f in found.slice(0, int(cfg.get("blood", {}).get("max_sent", 80))):
		out.append(f[1])

	return out


# The one damage hook for animals (spears now, traps and others later): returns true when it killed. A hurt animal bolts.
func damage(id: int, amount: float, source_peer: int = -1, _kind: String = "spear") -> bool:
	if not animals.has(id) or amount <= 0.0:
		return false

	var a: Dictionary = animals[id]
	_here = a["pos"]   # its seasons where it is (a hungry spring bear's threat)

	if companions != null and companions.owned_by(a, source_peer):
		return false   # its owner's blow does nothing to their own companion

	if species_def(a["sp"]).has("swarm"):
		return false   # a cloud of bees (server_bees.gd): a blow goes through it

	if a.has("penned"):
		return false   # shown in its cage (server_coops.gd): its live item is in the cage's store, so a blow does nothing to it

	if taming != null:
		taming.struck(a, source_peer)   # trust at a Food bowl near by is gone; its tamer's blow makes a tame one wild (unties it: on as a wild one)

	if species_def(a["sp"]).has("talker"):
		if talkers != null:
			talkers.struck(species_def(a["sp"])["talker"], source_peer)   # a dragon brings its head down and scolds; it never fights (Dave 11 Dec 2026)

		return false

	if a.has("hob"):
		_hob_hurt(a, source_peer)   # one of Hob's horses (server_hob_horses.gd): the blow hurts nothing, it bolts and comes back later
		return false

	# A flock is one record: a hit that lands kills one bird (its carcass lies where it floats), the rest take off.
	if species_def(a["sp"]).has("flock"):
		a["birds"] = int(a.get("birds", 8)) - 1

		if died.is_valid():
			last_dead = {}   # one bird of a flock record: no one look to keep (the client draws a bird of its kind)
			died.call(a["sp"], a["pos"], source_peer)

		if int(a["birds"]) <= 0:
			animals.erase(id)
		elif int(a["state"]) != flocks.TAKEOFF:
			flocks.take_off(a, a["pos"] + Vector3(1.0, 0.0, 0.0))

		return int(a.get("birds", 0)) <= 0

	if not a.has("hp_max"):
		a["hp_max"] = float(a["hp"])   # its full health, set aside at the first hit: the row's health share (hunt_feedback_server.md 2)

	a["hp"] -= amount

	if goblins != null and a.has("lair"):
		goblins.harm(a, source_peer)   # friendship: the band's trust in that player is gone, and it is wary of them

		if source_peer >= 0 and thief_stopped.is_valid() and (a.has("loot") or str(a.get("task", "")) == "steal") and not a.has("thief_stopped"):
			a["thief_stopped"] = true   # once a goblin: more blows on the same thief pay nothing more
			thief_stopped.call(source_peer, str(a["sp"]), a["pos"])   # caught in the act: Hob pays for it (server_trade.gd thief_stopped)

	if a["hp"] <= 0.0:
		_young_hurt(a, source_peer)   # a young one killed in one blow rouses its mother too (animals audit 3-9)
		animals.erase(id)

		if a.has("held") and trap_freed.is_valid():
			trap_freed.call(int(a["held"]["trap"]), false)   # a net hangs empty now (E lowers and sets it); a pit's cover was gone already

		if companions != null and companions.handles(a):
			companions.died(a)   # a companion's record keeps its death; a stray's player can win another

		if a.has("orphan") and wolves != null:
			wolves.orphan_gone(a)   # one orphan fewer at its den

		if a.has("pup_of") and wolves != null:
			wolves.pup_hurt(a, source_peer)   # a pup killed: its pack comes at once

		if a.has("loot"):
			_drop_carried(a)

		if a.has("raider") and raiders != null:
			raiders.on_death(id, a, source_peer)   # a couple killed and the band loses heart; the killer gets the kill (Defend the town)
		elif a.has("pack") and wolves != null:
			wolves.on_death(id, a["pack"])

		if died.is_valid():
			last_dead = dead_body_of(a)

			if _kind == "trap":
				last_dead["trap"] = true   # G10 slice 5: a spiked pit's kill (its owner the killer) sets no size record and no kill count

			died.call(a["sp"], a["pos"], source_peer)

		return true

	if a.has("loot"):
		_drop_carried(a)   # a hurt thief drops what it stole and runs
		a.erase("loot")

	if a.has("pup_of") and wolves != null:
		wolves.pup_hurt(a, source_peer)   # its pack comes at once

	a["wound"] = true
	# Each wound bleeds by how hard it was (ANIMAL_SCENARIOS gap 8): the hit's own damage again over blood.bleed_s, so a hit that took half
	# its health ends it within one blood trail and a graze takes long; never slower than its whole health over bleed_max_s (Dave 23 Nov
	# 2026: "if they bleed enough they die eventually"). Size counts through its health: the same blow is a smaller share of a moose's.
	a["bleed"] = float(a.get("bleed", 0.0)) + amount / maxf(float(cfg.get("blood", {}).get("bleed_s", 60.0)), 1.0)
	a["hurt_by"] = source_peer
	a["drops"] = 0
	a["last_drop"] = a["pos"]
	_drop_blood(a)

	if bandit_camps != null and a.has("camp") and bandit_camps.hurt(a, source_peer):
		return false   # a camp bandit beaten down gives up (BANDIT_CAMPS.md stage 5): he neither fights back nor runs

	_young_hurt(a, source_peer)

	if a.has("raider") and raiders != null:
		raiders.on_hit(a)   # a hurt band goblin flees into the night
		return false

	if a.has("pack"):
		wolves.on_hit(a)   # a wolf does not bolt: its pack decides
		return false

	if a.has("held"):
		return false   # held in a pit or net it cannot run: it keeps any blow wound up and strikes from the hold (_step_held); no provoke (animals audit 3-7)

	# Wounded big game with the hunter close stands and fights (after a short warning, or at once if it was already warning); a distant
	# hunter it runs from (server_big_game.provoke).
	var defend: Dictionary = species_def(a["sp"]).get("defend", {})

	if not defend.is_empty():
		for info in (big_game.player_info.call() if big_game.player_info.is_valid() else []):
			if int(info["peer"]) == source_peer and Vector2(info["pos"].x - a["pos"].x, info["pos"].z - a["pos"].z).length() <= float(defend.get("provoked_m", 10.0)):
				# trapped_fights (the bears, Dave 25 Nov 2026): even a shy one, chased down and hurt this close, turns and fights.
				if big_game.provoke(a, info["pos"], float(defend.get("provoked_warn_s", 0.8)), bool(defend.get("trapped_fights", false))):
					return false

	if a.has("break_away"):   # hurt during a break-away wind-up: it runs now, and the cool-down still holds
		a.erase("break_away")
		a.erase("attack")
		a.erase("foe_peer")
		a["cool"] = float(species_def(a["sp"]).get("defend", {}).get("cool_s", 30.0))

	a["state"] = FLEE
	a["target"] = a["pos"] + Vector3(cos(a["heading"] + PI), 0.0, sin(a["heading"] + PI)) * float(species_def(a["sp"]).get("flee_run_m", 25.0))
	a["flee_mark"] = a["pos"]   # its progress is checked from here (a line behind it across water is given a way out after FLEE_CHECK_M)
	a["flee_path"] = 0.0
	a.erase("bay")
	a.erase("cornered")   # hurt, it runs: no longer cornered, fire keeps it off again
	return false


# The animal a jab from `origin` along `dir` reaches: the nearest body (its middle less body_m) within reach and about 35 degrees of the aim; 0 for none.
# skip_peer: that player's own companions are passed over, so a blow past their dog reaches the wolf behind it (animals audit 2-4).
# skip_ids: animals already struck by this blow (a sword's sweep), passed over, so each ray can reach the next one in the arc (animals audit 4).
func target_along(origin: Vector3, dir: Vector3, reach: float, seen_ms: int = -1, present_ms: int = -1, skip_peer: int = -1, skip_ids: Dictionary = {}) -> int:
	var flat: Vector2 = Vector2(dir.x, dir.z).normalized()
	var best: int = 0
	var best_d: float = reach

	for id in animals:
		if animals[id]["state"] == HIDDEN or _own_companion(animals[id], skip_peer) or skip_ids.has(id):
			continue

		var at: Vector3 = pos_at(animals[id], judged_ms(animals[id], seen_ms, present_ms))   # where the player saw it (protocol 155)
		var body: float = AnimalContact.body_m(str(animals[id]["sp"]))
		var cone: float = 0.82
		var spots: Array = [at]
		# A roving goblin darts and runs (Dave 12 Dec 2026: "only like every 4th hit or so hits them", then on the live server "I couldn't hit any
		# of them ... chase on across the field beating it repeatedly and nothing", the thud but no number): hit_slack_m more body, a wider cone,
		# and any place it stood in the kept past (rewind_max_ms and a little) or stands now counts, so a blow this screen drew landing is not
		# lost to the time or place the server's judging differs from the drawn body. Only ever more hits on raiders; other animals as before.
		var slack: float = 0.0

		if animals[id].has("raider") and raiders != null:
			slack = float(raiders.cfgr().get("hit_slack_m", 0.0))
			cone = float(raiders.cfgr().get("hit_cone_dot", cone))
			spots.append(animals[id]["pos"])

			var since_ms: int = Time.get_ticks_msec() - int(cfg.get("rewind_max_ms", 500)) - 250

			for e in animals[id].get("past", []):
				if int(e[0]) >= since_ms:   # a raider standing still keeps its old entries: only the last moment's places count
					spots.append(e[1])

		body += slack

		for spot in spots:
			var to: Vector2 = Vector2(spot.x - origin.x, spot.z - origin.z)
			var d: float = to.length() - body   # to its body, not its middle: an animal held off a player at body_m + player_m (keep_off_players)
			# stays within reach of the blows (an elephant's middle 2.55 m off, out of a knife's 2.5 m and a punch's 1.8 m: robots 23 Nov 2026)

			if d <= best_d and (to.length() < 0.6 + slack or to.normalized().dot(flat) > cone) and absf(spot.y - origin.y) < 3.5 and not blow_blocked(origin, spot):
				best_d = d
				best = id

	return best


# Where each animal was lately (protocol 155, docs/design/ANIMAL_NETCODE.md "Fair hits"): [server ms, position] at each move, the place it
# left first (held until `step_ms` before the move: the step's time), for a blow judged at the moment the player saw (pos_at). Kept for rewind_max_ms plus a little; a few entries an animal.
func note_past(a: Dictionary, was: Vector3, step_ms: int = 334) -> void:
	var now: int = int(a.get("moved_ms", Time.get_ticks_msec()))
	var past: Array = a.get("past", [])

	if past.is_empty() or (past[-1][1] as Vector3) != was or now - int(past[-1][0]) > step_ms:   # also after a stand: it was still there until this step began
		past.append([maxi(int(a.get("past_ms", now - 1)), now - step_ms), was])   # where it stood until this move began (`step_ms`, the step's own time)

	past.append([now, a["pos"]])
	a["past_ms"] = now
	var keep_ms: int = int(cfg.get("rewind_max_ms", 500)) + 250

	while past.size() > 2 and int(past[1][0]) < now - keep_ms:
		past.pop_front()

	a["past"] = past


# Where animal `a` was at server time `ms` (a blow from a player who saw it then; protocol 155): between the two moves either side, its
# place now when `ms` is after its last move or unknown (-1), its oldest kept place before that.
func pos_at(a: Dictionary, ms: int) -> Vector3:
	var past: Array = a.get("past", [])

	if ms < 0 or past.is_empty() or ms >= int(past[-1][0]):
		return a["pos"]

	if ms <= int(past[0][0]):
		return past[0][1]

	for i in range(past.size() - 1, 0, -1):
		if int(past[i - 1][0]) <= ms:
			var t0: int = int(past[i - 1][0])
			var t1: int = int(past[i][0])
			return (past[i - 1][1] as Vector3).lerp(past[i][1], float(ms - t0) / float(maxi(t1 - t0, 1)))

	return a["pos"]


# The server moment a blow from a player is judged at (protocol 155, Dave 23 Nov 2026: "battle was almost impossible"): the time the
# player's screen showed the animal (`seen_ms`, the client's row clock: a committed charge is drawn at `present_ms`), never more than
# rewind_max_ms ago, so a laggy or lying client cannot hit an animal that left long since. -1 when the client sent none (judged now).
# Since protocol 168 every animal on the ground is drawn at the present (animal_view AIR_DRAWN: a bird in the air, FLY or GLIDE, is drawn a
# delay behind), so its blows are judged at present_ms.
func judged_ms(a: Dictionary, seen_ms: int, present_ms: int) -> int:
	if seen_ms <= 0:
		return -1

	var now: int = Time.get_ticks_msec()
	var ms: int = present_ms if not int(a.get("state", 0)) in AIR_DRAWN and present_ms > 0 else seen_ms
	return clampi(ms, now - int(cfg.get("rewind_max_ms", 500)), now)


# How far animal `id` has gone since the moment a blow from (`seen_ms`, `present_ms`) is judged at: a struck point found where the player
# saw it, plus this, is the same spot on the body now (its zone, the floating number and the hit report go there).
func moved_since(id: int, seen_ms: int, present_ms: int) -> Vector3:
	if not animals.has(id):
		return Vector3.ZERO

	return animals[id]["pos"] - pos_at(animals[id], judged_ms(animals[id], seen_ms, present_ms))


# The first animal whose chest sphere the segment from -> to passes through (a flying arrow): {"id", "at"} or {} when none. Hidden animals are skipped.
# `seen_ms` and `present_ms` (judged_ms): each animal is taken where the shooter's screen showed it then; "point" is moved onto the body now.
func target_on_segment(from: Vector3, to: Vector3, radius: float, chest_m: float, seen_ms: int = -1, present_ms: int = -1, skip_peer: int = -1) -> Dictionary:
	var best: Dictionary = {}
	var best_t: float = INF
	var seg: Vector3 = to - from
	var len2: float = maxf(seg.length_squared(), 0.000001)

	for id in animals:
		if int(animals[id]["state"]) == HIDDEN or _own_companion(animals[id], skip_peer):
			continue

		var body: Vector3 = pos_at(animals[id], judged_ms(animals[id], seen_ms, present_ms))
		var centre: Vector3 = body + Vector3(0.0, chest_m, 0.0)
		var t: float = clampf((centre - from).dot(seg) / len2, 0.0, 1.0)
		var r: float = float(species_def(str(animals[id]["sp"])).get("hit_radius_m", radius))

		if (from + seg * t).distance_to(centre) <= r and t < best_t:
			best_t = t
			best = {"id": int(id), "at": animals[id]["pos"], "point": from + seg * t + (animals[id]["pos"] - body)}
			best["zone"] = hit_zone(int(id), best["point"])

	return best


# True for a companion of player `peer` (-1: nobody's): their own blows and arrows pass it by.
func _own_companion(a: Dictionary, peer: int) -> bool:
	return peer >= 0 and companions != null and companions.owned_by(a, peer)


# Hurting (or killing) a young one brings its mother at the hunter, if the hunter is near enough for her to reach; a mother already bluffing
# at that moment presses home (ANIMAL_SCENARIOS S13: a black bear that bluffs attacks for real once her cub is hurt).
func _young_hurt(a: Dictionary, source_peer: int) -> void:
	if not a.has("mother") or not animals.has(a["mother"]):
		return

	var m: Dictionary = animals[a["mother"]]
	var reach: float = float(species_def(m["sp"]).get("young", {}).get("between_m", 8.0)) * 2.0

	for info in (big_game.player_info.call() if big_game.player_info.is_valid() else []):
		if int(info["peer"]) == source_peer and Vector2(info["pos"].x - m["pos"].x, info["pos"].z - m["pos"].z).length() <= reach:
			if big_game.handles(m):
				m["no_bluff"] = true
				m["bluff"] = false   # a bluff charge already on presses home
				m.erase("mother_bluff")
			else:
				big_game.warn(m, info["pos"], float(species_def(m["sp"])["young"].get("warn_s", 0.6)), true)


# Where on the body a hit at `p` landed (hunt_feedback_server.md 3, MikeW's client rule): 1 head, 2 chest, 3 hip, 4 leg, 0 unknown. The body
# is taken as twice the species' hit radius long.
func hit_zone(id: int, p: Vector3) -> int:
	if not animals.has(id):
		return 0

	var a: Dictionary = animals[id]
	var length: float = 2.0 * float(species_def(str(a["sp"])).get("hit_radius_m", 0.6))
	var fwd: Vector2 = Vector2.from_angle(float(a["heading"]))
	var along: float = clampf(Vector2(p.x - a["pos"].x, p.z - a["pos"].z).dot(fwd) / maxf(length * 0.5, 0.05), -1.0, 1.0)
	var up: float = (p.y - a["pos"].y) / maxf(length * 0.6, 0.05)

	if up < 0.3:
		return 4

	if along > 0.55 and up > 0.5:
		return 1

	return 3 if along < -0.45 else 2


# The point of a jab's aim line (from `origin` along `dir`, within `reach`) nearest the animal's chest centre.
func jab_point(id: int, origin: Vector3, dir: Vector3, reach: float, chest_m: float = 0.5, seen_ms: int = -1, present_ms: int = -1) -> Vector3:
	if not animals.has(id) or dir.length() < 0.001:
		return origin

	var centre: Vector3 = pos_at(animals[id], judged_ms(animals[id], seen_ms, present_ms)) + Vector3(0.0, chest_m, 0.0)
	var n: Vector3 = dir.normalized()
	return origin + n * clampf((centre - origin).dot(n), 0.0, reach)


# A hit landed on animal `id` (alive or just killed, at `at`): every player within hit_send_m of it is told which animal and where on the body.
func report_hit(id: int, zone: int, at: Vector3) -> void:
	if not send_hit.is_valid() or big_game == null or not big_game.player_info.is_valid():
		return

	var reach: float = float(cfg.get("hit_send_m", 60.0))

	for info in big_game.player_info.call():
		if (info["pos"] as Vector3).distance_to(at) <= reach:
			send_hit.call(int(info["peer"]), id, zone, at)


# A loud noise: every animal within `radius` of the point that is not already running bolts away from it.
func alarm_near(point: Vector3, radius: float) -> void:
	var kept: Array = [_wx, _wind_s, _wind_dir, _storm_ahead]   # called between ticks: each bolts by the sky over itself, then the one weather again

	for id in animals:
		var a: Dictionary = animals[id]

		if int(a["state"]) == HIDDEN or int(a["state"]) == FLEE or int(a["state"]) >= WARN or a["pos"].distance_to(point) > radius or a.has("pack"):
			continue

		_weather_for(a["pos"])   # a flushed bird flies by the wind and rain where it sits (server_flight)
		_bolt(a, point, species_def(str(a["sp"])))

	_wx = kept[0]
	_wind_s = kept[1]
	_wind_dir = kept[2]
	_storm_ahead = kept[3]


# Where animal `a` is walking to this step (every walk_step caller says, the pack brain, the companions, goblins, bandits and thieves too):
# a moving animal's row carries it (rows_near, protocol 168), so the client draws it at the present and never carries it past where it stops.
func plan(a: Dictionary, to: Vector3) -> void:
	a["plan_to"] = to
	a["plan_ms"] = Time.get_ticks_msec()
	a.erase("plan_near")


# The plan a row carries (protocol 168, docs/design/ANIMAL_NETCODE.md "Plans"), or null. A moving animal's: where it is going on the ground
# (its detour's way while it goes round an obstacle, bend_plan, else its goal), while that goal is fresh, so the client draws it at the present,
# carried on along its way but never past where it stops. One its own step stopped (`stopped_ms`, set by the tick) within STOP_PLAN_MS: where
# it stands, so every player's client holds it at its stop whichever of its rows they get first. Without it the row that first sent the stop
# had no plan and the client carried the body on past the stop at its last speed, then pulled it back (test_animal_draw_replay, 24 Nov
# 2026: measured 1.5 m past and 2.4 m back at 12 m/s). A move made elsewhere sets no stopped_ms and sends none, as before.
static func row_plan(a: Dictionary, now_ms: int) -> Variant:
	var moving: bool = bool(a.get("moving", false))

	if moving and a.has("plan_to") and now_ms - int(a.get("plan_ms", 0)) <= PLAN_FRESH_MS:
		var goal: Vector3 = a.get("plan_near", a["plan_to"])
		return Vector2(snappedf(goal.x, 0.1), snappedf(goal.z, 0.1))

	if not moving and now_ms - int(a.get("stopped_ms", -STOP_PLAN_MS - 1)) <= STOP_PLAN_MS:
		return Vector2(snappedf(float(a["pos"].x), 0.1), snappedf(float(a["pos"].z), 0.1))

	return null


# A step that went well off the line to its goal (Steering turning it aside from a tree, a rock, water or a wall): the row's plan is the way it
# is going now, PLAN_AHEAD_S on at this step's pace, not the goal behind the obstacle (protocol 168, docs/design/ANIMAL_NETCODE.md "Plans",
# step 2). The client carries a body on past its newest point only toward its plan, and held one detouring away from its goal still; now it
# carries it on along the next stretch of the way it is going. A step back on the line drops it. The pack brain calls it too (server_wolves). Cost: one angle a moving animal's step.
func bend_plan(a: Dictionary, was: Vector3, dt: float) -> void:
	if not a.has("plan_to"):
		return

	var went: Vector2 = Vector2(a["pos"].x - was.x, a["pos"].z - was.z)
	var to: Vector2 = Vector2(a["plan_to"].x - a["pos"].x, a["plan_to"].z - a["pos"].z)

	if went.length() < 0.01 or to.length() < PLAN_MIN_M or absf(went.angle_to(to)) <= BEND_RAD:
		a.erase("plan_near")
		return

	var on: Vector2 = went.normalized() * minf(went.length() / maxf(dt, 0.001) * PLAN_AHEAD_S, to.length())
	a["plan_near"] = Vector3(a["pos"].x + on.x, a["pos"].y, a["pos"].z + on.y)


# One walking step of any animal of this module (Steering.step, the same arguments). Where a dig or fill touches the walker's spot or the half metre ahead, a
# hole's steep rim is a jump down of at most ground_step.drop_m or a scramble up of at most climb_m (data/animals/animals.json, provisional GS-1;
# the drop never past the climb), so no animal walks into a hole it cannot leave; natural ground keeps Steering's slope rule.
func walk_step(pos: Vector3, target: Vector3, speed: float, dt: float, ground: Callable, blocked_at: Callable, arrive_m: float = 0.4, heading: float = 0.0, cross: Callable = Callable()) -> Dictionary:
	var ahead: Vector2 = Vector2(target.x - pos.x, target.z - pos.z).limit_length(0.5)   # the next half metre: the step itself, never the far goal

	if ground_edited.is_valid() and (bool(ground_edited.call(pos.x, pos.z)) or bool(ground_edited.call(pos.x + ahead.x, pos.z + ahead.y))):
		var gs: Dictionary = cfg.get("ground_step", {})
		var on: Callable = ground

		if walk_cover.is_valid():   # a set pit trap's cover bears a walker it did not take: it crosses on top, never drops into the pit under it and is stuck there (a 1.8 m wall is past climb_m)
			on = func(x: float, z: float) -> float:
				var top: float = float(walk_cover.call(x, z))
				var h: float = float(ground.call(x, z))
				return h if is_nan(top) or (not is_nan(h) and h >= top) else top

		var climb_m: float = float(gs.get("climb_m", 1.0))
		return Steering.step(pos, target, speed, dt, on, blocked_at, arrive_m, heading, cross, climb_m, minf(float(gs.get("drop_m", 1.0)), climb_m))   # never down further than it can climb back: no hole it cannot leave

	return Steering.step(pos, target, speed, dt, ground, blocked_at, arrive_m, heading, cross)


# After a step from `was`: an animal that came nearer a player than its contact distance (data/animals/contact.json) is put back on that
# circle round the player, on its own side, so it stops at the player or slides round them, never through (Dave 23 Nov 2026, the real
# server: animals were "jumping right through us"). A step that takes it away is left alone (one already too near walks out). `players`:
# their feet, or the wolves' player infos ({pos}). Cost: one distance per player. Returns whether it was moved.
func keep_off_players(a: Dictionary, was: Vector3, players: Array) -> bool:
	if a.has("fly") or bool(a.get("perched", false)) or bool(a.get("in_cave", false)) or int(a.get("state", 0)) == HIDDEN:
		return false

	var m: float = AnimalContact.contact_m(str(a["sp"]))
	var kept: bool = false

	for p in players:
		var at: Vector3 = Vector3.INF

		if p is Vector3:
			at = p
		else:
			at = (p as Dictionary)["pos"]

		var now_d: float = Vector2(a["pos"].x - at.x, a["pos"].z - at.z).length()

		if now_d < m and now_d < Vector2(was.x - at.x, was.z - at.z).length():
			# A long step (a charge, a server that stepped late) can carry it across the player's middle: put on the circle on the far side
			# it went through them. It stops where it came to them instead (gate review of #1716).
			if absf(a["pos"].y - at.y) <= 2.0 and Vector2(a["pos"].x - at.x, a["pos"].z - at.z).dot(Vector2(was.x - at.x, was.z - at.z)) < 0.0:      # not under one on a ledge (keep_off leaves those too)
				a["pos"] = AnimalContact.stop_at(at, was, a["pos"], m)
			else:
				a["pos"] = AnimalContact.keep_off(a["pos"], at, m, was)

			kept = true

	# One player at a time can push it out of one body into another standing beside them (robot bear hunt 23 Nov 2026: two hunters 1.4 m
	# apart, a charging bear put on the second one's circle, inside the first, 0.22 m from their middle): ending inside anyone and nearer them
	# than it was, it stays where it was.
	if kept and (_deeper_in(a["pos"], was, players, m) or wall_between(was, a["pos"])):
		a["pos"] = was   # nor put out through a wall or a shut door behind it

	if kept and Vector2(a["pos"].x - was.x, a["pos"].z - was.z).length() < 0.05:
		a["pos"] = was   # held at the player: it stands there, not a few centimetres to and fro

	return kept


# No step farther than the animal can run (Dave: no teleporting or sliding; robot run 4, 29 Nov 2026: a fleeing seal went 3.1 m in a
# 0.13 s step, twice its flee speed, cause not found by reading): a step over its species' top speed (every *_mps in its row, the same
# number the robot audit judges by) x dt x OVERSTEP_X is cut back to that along its line and printed once per kind and branch, with the
# branch that moved it (step_by), so the next robot run names the cause. Birds, flocks, companions, packs, bandit camps,
# goblins in their caves and a dive into a burrow move by their own rules and are left alone. Cost: one distance a step.
func _no_overstep(a: Dictionary, was: Vector3, dt: float) -> void:
	if a.has("fly") or bool(a.get("perched", false)) or bool(a.get("in_cave", false)) or int(a.get("state", 0)) == HIDDEN or a.has("companion_id") or a.has("camp") or a.has("pack"):
		return

	var def: Dictionary = species_def(str(a["sp"]))

	if def.has("flock") or def.has("soar") or (companions != null and companions.handles(a)):
		return

	var sp: String = str(a["sp"])

	if not _top_mps.has(sp):
		_top_mps[sp] = RobotRules.top_speed(def)

	var allowed: float = float(_top_mps[sp]) * dt * OVERSTEP_X + OVERSTEP_M
	var flat: Vector2 = Vector2(a["pos"].x - was.x, a["pos"].z - was.z)

	if flat.length() <= allowed:
		return

	var said: String = "%s %s" % [sp, str(a.get("step_by", "?"))]

	if not _overstep_said.has(said):
		_overstep_said[said] = true   # once per kind and branch: a step code that always runs over its row's speed does not print every tick
		print("ANIMAL overstep %d %s state %d by%s: %.2f m in %.3f s, top %.1f m/s, cut to %.2f m" % [int(a.get("id", -1)), sp, int(a.get("state", 0)),
			str(a.get("step_by", " ?")), flat.length(), dt, float(_top_mps[sp]), allowed])

	var t: float = allowed / flat.length()
	var to: Vector2 = Vector2(was.x, was.z) + flat * t
	a["pos"] = Vector3(to.x, lerpf(was.y, a["pos"].y, t), to.y)


# Whether `to` is inside one of `players` (closer than `m` on the ground, within 2 m up or down) and nearer them than `from` was.
static func _deeper_in(to: Vector3, from: Vector3, players: Array, m: float) -> bool:
	for p in players:
		var at: Vector3 = Vector3.INF

		if p is Vector3:
			at = p
		else:
			at = (p as Dictionary)["pos"]

		var d: float = Vector2(to.x - at.x, to.z - at.z).length()

		if d < m - 0.01 and d < Vector2(from.x - at.x, from.z - at.z).length() - 0.01 and absf(to.y - at.y) <= 2.0:
			return true

	return false


# How far `pos` is inside the players of `players` (feet or infos), summed: m less its distance from each one closer than m and level with it.
static func _inside_sum(pos: Vector3, players: Array, m: float) -> float:
	var sum: float = 0.0

	for p in players:
		var at: Vector3 = Vector3.INF

		if p is Vector3:
			at = p
		else:
			at = (p as Dictionary)["pos"]

		var d: float = Vector2(pos.x - at.x, pos.z - at.z).length()

		if d < m and absf(pos.y - at.y) <= 2.0:
			sum += m - d

	return sum


# Where `pos` goes when it is inside two or more of `players` at once: the step of `reach` metres, of 16 ways round, that leaves it least
# inside them all (sideways out from between two players, where each one's push alone goes into the other). Vector3.INF when it is inside
# fewer than two, or no way is better than standing. Cost: 16 x the players, only while inside two at once.
static func _out_of_all(pos: Vector3, players: Array, m: float, reach: float) -> Vector3:
	var inside: int = 0

	for p in players:
		var at: Vector3 = Vector3.INF

		if p is Vector3:
			at = p
		else:
			at = (p as Dictionary)["pos"]

		if Vector2(pos.x - at.x, pos.z - at.z).length() < m and absf(pos.y - at.y) <= 2.0:
			inside += 1

	if inside < 2:
		return Vector3.INF

	var best: Vector3 = Vector3.INF
	var best_sum: float = _inside_sum(pos, players, m) - 0.01

	for k in 16:
		var turn: float = TAU * float(k) / 16.0
		var to: Vector3 = pos + Vector3(cos(turn), 0.0, sin(turn)) * reach
		var sum: float = _inside_sum(to, players, m)

		if sum < best_sum:
			best = to
			best_sum = sum

	return best


# An animal a player at `at` has walked or run into steps out of their body at up to half its flee speed (its walking pace at least; a
# goblin or bandit, defend give_way "player", at the player's pace), `dt` s of it, away from them; not into ground it cannot walk on. Birds
# in the air or on a perch, animals in a burrow or cave, a bandit camp's tied horses and a bandit who gave up stay. True when it moved.
func make_way(a: Dictionary, at: Vector3, dt: float, others: Array = []) -> bool:
	if at == Vector3.INF or a.has("fly") or (a.has("camp") and (a.has("gave_up") or str(species_def(str(a["sp"])).get("defend", {}).get("give_way", "")) != "player")) or bool(a.get("perched", false)) or bool(a.get("in_cave", false)) or int(a.get("state", 0)) == HIDDEN:
		return false

	# Big game warning, charging or recovering is stepped out too (Lane B 23 Nov 2026: a deer that warned at a player it stood inside struck
	# from inside them and stayed there): it is then on the contact circle, where a charge's stop_at holds it, so it does not flap.

	var def: Dictionary = species_def(str(a["sp"]))

	# A swimmer in the water keeps its line (its height is the water's); on land it steps out like any other (robots 23 Nov 2026: every
	# moose, a swimmer, was refused here on dry ground and stood 0.2 to 0.6 m inside a player for seconds, striking from there).
	if swims(def) and in_water(def, a["pos"]):
		return false

	var m: float = AnimalContact.contact_m(str(a["sp"]))
	var out: Vector3 = AnimalContact.keep_off(a["pos"], at, m)
	# At up to half its flee speed (robots 23 Nov 2026: a dog a running player chased stayed 0.1 to 0.3 m inside them for 0.66 s at walking pace).
	var pace_mps: float = maxf(float(def.get("walk_mps", 1.5)), 0.5 * float(def.get("flee_mps", 0.0)))

	# A fighter (defend give_way "player": goblins and bandits) gives way as fast as the player pushes, a little more, and out of where the
	# player will be by its next step, not where they are (robots 23 Nov 2026: a goblin 0.21 to 0.25 m inside a player who walked into it
	# to strike, giving way at 2.75 m/s against the player's 5, one step every tenth of a second).
	if str(def.get("defend", {}).get("give_way", "")) == "player":
		var push: Vector2 = player_velocity_at(at)
		pace_mps = maxf(pace_mps, push.length() + 1.0)
		out = AnimalContact.keep_off(a["pos"], at + Vector3(push.x, 0.0, push.y) * dt, AnimalContact.contact_m(str(a["sp"])))
	elif AnimalContact.body_m(str(a["sp"])) >= AnimalContact.BLOCK_M and Vector2(out.x - a["pos"].x, out.z - a["pos"].z).length() <= AnimalContact.LEAN_M:
		if a.has("hob"):
			return false   # Hob's tame horses stand when leaned on: a player could push them about the camp (QA #26, build 11689)
		pace_mps = minf(pace_mps, AnimalContact.LEANED_MPS)   # a walker stopped at its body leans on it (animal_view walker_stop): it shifts, never shoved along
	var step: Vector3 = Vector3(out.x - a["pos"].x, 0.0, out.z - a["pos"].z).limit_length(pace_mps * dt)
	# Inside two players at once (robots 23 Nov 2026: a rhino between two hunters 2 to 4 m apart, pushed out of each straight into the other,
	# was refused both ways and stood inside one, the two screens drawing it 2.7 m apart): the way out of them all, sideways.
	var all_out: Vector3 = _out_of_all(a["pos"], others, m, pace_mps * dt)

	if all_out != Vector3.INF:
		step = Vector3(all_out.x - a["pos"].x, 0.0, all_out.z - a["pos"].z)

	if step.length() < 0.01 or (blocked.is_valid() and bool(blocked.call(a["pos"].x + step.x, a["pos"].z + step.z))):
		return false

	var to: Vector3 = a["pos"] + step

	if ground_height.is_valid():
		to.y = stand_height(a, to.x, to.z)   # a pen's animal pushed along its foundation stays on it

	if all_out == Vector3.INF and _deeper_in(to, a["pos"], others, m):
		return false   # not out of one player into another beside them (`others`: every player's feet or infos); the way out of them all is less inside them all

	if wall_between(a["pos"], to):
		return false   # not through a wall or a shut door: a player who pins it against one does not push it out the other side

	plan(a, to)   # where it steps out to (rows_near, protocol 168): no older walk goal clamps or carries it
	a["pos"] = to   # its sent heading stays; the client draws it facing the way it steps while it steps. Tick stamps it moving (moved_ms) as for any step
	return true


# A dig or fill changed the ground round `centre` (terrain_server _dig_ground / _fill_ground): every animal standing there comes to rest on
# the ground as it is now, so one dug out from under drops and one buried under a fill climbs onto it (Dave 19 Nov 2026 play test). Animals in
# the air, on a perch, in a burrow, in a cave or on water keep their height. Cost: one pass over the animals and a ground read for each one there.
func ground_changed(centre: Vector3, radius: float) -> void:
	if not ground_height.is_valid():
		return

	_forget_nests_near(centre, radius)   # the nests round it are placed again on the ground as it is now: one dug under or filled over moves with it, or goes (a hole, water, a steep side)

	for id in animals:
		var a: Dictionary = animals[id]
		var p: Vector3 = a["pos"]

		if Vector2(p.x - centre.x, p.z - centre.z).length() > radius + 1.0:
			continue

		if a["state"] == HIDDEN or a.has("fly") or a.has("soar_ang") or bool(a.get("perched", false)) or bool(a.get("in_cave", false)):
			continue

		if in_water(species_def(str(a["sp"])), p):
			continue   # on or in water (a swimmer, a flock resting on a lake, an animal on ice): the water holds it, not the bed

		var y: float = stand_height(a, p.x, p.z)   # a pen's animal on a foundation stays on it

		if not is_nan(y) and absf(y - p.y) > 0.05:
			a["pos"] = Vector3(p.x, y, p.z)


# The animals a snare can reach: [{id, sp, pos}] within radius of the point (flat distance), burrowed ones left out.
func list_near(point: Vector3, radius: float) -> Array:
	var out: Array = []

	for id in animals:
		var a: Dictionary = animals[id]

		if int(a["state"]) != HIDDEN and Vector2(a["pos"].x - point.x, a["pos"].z - point.z).length() <= radius:
			out.append({"id": id, "sp": str(a["sp"]), "pos": a["pos"]})

	return out


# A snare draws the animal (its run, or bait): a calm one moves its home to the point and hops there. Its burrow stays where it was.
func lure_to(id: int, point: Vector3) -> bool:
	if not animals.has(id):
		return false

	var a: Dictionary = animals[id]

	if int(a["state"]) != GRAZE and int(a["state"]) != HOP:
		return false

	a["home"] = point
	a["target"] = point
	a["state"] = HOP
	a.erase("trip")

	if a.has("place"):
		a["lured"] = wants_out(a)   # it stays at the snare until its clock turns (then it goes home or out as usual)

	return true


# A snare closes on the animal: it leaves the world without a death (the snare module lays the carcass). One bird of a flock goes.
func snare(id: int) -> bool:
	if not animals.has(id):
		return false

	var a: Dictionary = animals[id]

	if a.has("companion_id") or a.has("pup_of") or a.has("orphan") or a.has("hob") or a.has("penned"):
		return false   # a companion or a pup at a den steps over snares; so does one tied to a place (a tame one at its Food bowl, a coop's or cage's animal, Hob's horses): the bowl or pen makes it again at once, so a catch would be a free one every time

	if species_def(str(a["sp"])).has("flock"):
		a["birds"] = int(a.get("birds", 8)) - 1

		if int(a["birds"]) > 0:
			return true

	animals.erase(id)

	if trails != null:
		trails.forget(id)

	return true


# A pit trap closes on the animal (Dave 30 Nov 2026: big traps "to catch and kill, deer, moose, bears"): it drops into the hole at `at`
# and is held there alive (a["held"]), pacing within hold_m of the middle until it is killed; one held past held_max_s game seconds dies
# there. Its strikes reach only someone level with it (server_big_game.in_reach), so the rim is safe and the pit is not. `c`: the trap
# kind's numbers (traps.json); a spiked pit's kills it at once (its owner `killer` the hunter). False when this animal is not taken (a companion, a pup at a den, a bird).
func hold(id: int, at: Vector3, c: Dictionary) -> bool:
	if not animals.has(id):
		return false

	var a: Dictionary = animals[id]

	if a.has("companion_id") or a.has("pup_of") or a.has("orphan") or a.has("held") or a.has("hob") or a.has("penned") or species_def(str(a["sp"])).has("flock") or a.has("fly") or a.has("soar_ang"):
		return false   # hob: tied to a place (tame, coop, Hob's horses): no blow hurts it (damage), so held it could never die or leave the pit

	a["held"] = {"at": Vector2(at.x, at.z), "m": float(c.get("hold_m", 0.35)), "lift": float(c.get("lift_m", 0.0)), "level": float(c.get("level_m", 1.2)),
		"since": float(game_seconds.call()) if game_seconds.is_valid() else 0.0, "max": float(c.get("held_max_s", 86400.0)),
		"trap": int(c.get("trap_id", 0)), "tear": float((c.get("tear_s", {}) as Dictionary).get(str(a["sp"]), -1.0))}
	if big_game != null and big_game.handles(a):
		big_game._calm(a, species_def(str(a["sp"])).get("defend", {}))

	a["state"] = HOP
	a.erase("trip")
	a.erase("lured")
	a.erase("flee_mark")
	a.erase("bay")
	a["pos"] = _held_spot(a, Vector2(at.x, at.z))   # it falls in: the middle of the hole, on its floor
	a["target"] = a["pos"]
	a["home"] = a["pos"]
	a["timer"] = 1.0

	if bool(c.get("spiked", false)):   # Dave 3 Dec 2026: "a spiked pit trap that kills the animal for you": the stakes kill it, a kill by the trap's owner
		damage(id, float(a["hp"]) + 1.0, int(c.get("killer", -1)), "trap")

	return true


# A pit trap's cover broke under an animal too big for the hole (Dave 3 Dec 2026; the coordinator's call: a moose on a Small pit): it
# stumbles on through and out past the far edge, the way it was going, onto the ground there; it is not held. False when it is not here.
func stumble_out(id: int, at: Vector3, half: float) -> bool:
	if not animals.has(id):
		return false

	var a: Dictionary = animals[id]
	var way: Vector2 = Vector2(cos(float(a.get("heading", 0.0))), sin(float(a.get("heading", 0.0))))
	var out: Vector2 = Vector2(at.x, at.z) + way * (half * sqrt(2.0) + 0.6)
	var y: float = float(ground_height.call(out.x, out.y)) if ground_height.is_valid() else NAN
	a["pos"] = Vector3(out.x, float(a["pos"].y) if is_nan(y) else y, out.y)
	a["target"] = a["pos"]
	a["timer"] = 1.0
	return true


# Where a held animal stands at (x, z): kept within its hold's reach of the middle, on the ground there (the dug floor), lifted by lift_m.
func _held_spot(a: Dictionary, at: Vector2) -> Vector3:
	var h: Dictionary = a["held"]
	var mid: Vector2 = h["at"]
	var flat: Vector2 = mid + (at - mid).limit_length(float(h["m"]))
	var y: float = float(ground_height.call(flat.x, flat.y)) if ground_height.is_valid() else float(a["pos"].y)
	return Vector3(flat.x, (float(a["pos"].y) if is_nan(y) else y) + float(h["lift"]), flat.y)


# One step of a held animal: it paces and struggles in the hole, faces a player near, strikes at one level with it in reach (a bear, a
# moose's stomp: their defend rows), and dies once held past its max (its body lies in the trap).
func _step_held(a: Dictionary, def: Dictionary, dt: float, near_d: float) -> void:
	var h: Dictionary = a["held"]

	if game_seconds.is_valid() and float(game_seconds.call()) - float(h["since"]) > float(h["max"]):
		damage(int(a["id"]), float(a["hp"]) + 1.0, -1, "trap")   # left too long: it dies in the trap
		return

	if bleed(a, dt):
		return

	var defend: Dictionary = def.get("defend", {})

	if float(h["tear"]) > 0.0:
		h["tear"] = float(h["tear"]) - dt

		if float(h["tear"]) <= 0.0:   # it has torn its way out (a bear's claws and teeth through a rope net): down, and it fights
			a.erase("held")
			var y: float = float(ground_height.call(a["pos"].x, a["pos"].z)) if ground_height.is_valid() else NAN
			a["pos"] = Vector3(a["pos"].x, float(a["pos"].y) if is_nan(y) else y, a["pos"].z)
			a["target"] = a["pos"]
			a["home"] = a["pos"]

			if trap_freed.is_valid():
				trap_freed.call(int(h["trap"]), true)

			var foe: Dictionary = big_game._nearest(a["pos"])

			if not foe.is_empty() and not defend.is_empty():
				big_game.warn(a, foe["pos"], -1.0, bool(defend.get("trapped_fights", false)))

			return

	if big_game.handles(a):
		var st: int = int(a["state"])

		if st == big_game.STRIKE or st == big_game.KICK or st == big_game.RECOVER:
			a["cornered"] = true   # in a pit it has no way out: a torch does not stop its blow (Dave 22 Dec 2026); _calm clears it
			big_game.step(a, dt)   # a blow wound up lands or misses; its recovery ends calm
		else:
			big_game._calm(a, defend)   # no warning or charge from a hole: it cannot get at anyone

		a["pos"] = _held_spot(a, Vector2(a["pos"].x, a["pos"].z))
		return

	var near: Dictionary = big_game._nearest(a["pos"]) if not defend.is_empty() else {}

	if not near.is_empty() and float(a.get("cool", 0.0)) <= 0.0 and absf(float(near["pos"].y) - float(a["pos"].y)) < float(h["level"]) and big_game._close_attack(a, defend, near, Vector2(near["pos"].x - a["pos"].x, near["pos"].z - a["pos"].z).length()):
		return   # someone climbed down to it: it swipes, bites or stomps

	if near_d <= float(cfg.get("held_watch_m", 15.0)) and not near.is_empty():
		a["heading"] = atan2(near["pos"].z - a["pos"].z, near["pos"].x - a["pos"].x)   # it watches the hunter

	a["state"] = HOP
	a["timer"] = float(a.get("timer", 0.0)) - dt

	if float(a["timer"]) <= 0.0:
		var angle: float = rng.randf() * TAU   # luck-exempt: where it tries the wall next
		var mid: Vector2 = h["at"]
		a["target"] = _held_spot(a, mid + Vector2(cos(angle), sin(angle)) * float(h["m"]))
		a["timer"] = rng.randf_range(1.0, 3.0)   # luck-exempt: how long it tries one way

	var to: Vector3 = a["target"] - a["pos"]
	var step: float = minf(Vector2(to.x, to.z).length(), float(def.get("walk_mps", 1.5)) * 0.5 * dt)

	if step > 0.01:
		var flat: Vector2 = Vector2(to.x, to.z).normalized()
		a["pos"] = _held_spot(a, Vector2(a["pos"].x, a["pos"].z) + flat * step)

		if near_d > float(cfg.get("held_watch_m", 15.0)):
			a["heading"] = flat.angle()


# The starter island's level at a point, 0 to 1 (Dave 6 Nov 2026: low-level content near the starter town, rising as a gradient to
# medium on the far side; DESIGN_IDEAS 4.13). 0 within island_level.town_m of the town point (the middle of the town's NPC markers,
# docs/design/no_spawn_placement_design.md 3), 1 at far_m (about the far coast of tile 3,4) and beyond; 0 everywhere with no town. Off the
# starter island the world danger map is to take over (not built: one starter island for now).
func island_level(x: float, z: float) -> float:
	if town.x == INF:
		return 0.0

	var il: Dictionary = cfg.get("island_level", {})
	var centre: Vector2 = town
	var near_m: float = float(il.get("town_m", 800.0))
	var far_m: float = maxf(float(il.get("far_m", 8000.0)), near_m + 1.0)
	return clampf((Vector2(x, z).distance_to(centre) - near_m) / (far_m - near_m), 0.0, 1.0)


# An animal's level at a point (Dave 6 Nov 2026: every animal, creature and NPC has a level; near the starter town about 1 to 5, half way
# across 5 to 10, the far side 10 to 20). The span blends from island_level.levels.town through middle to far with the island level.
func level_span(x: float, z: float) -> Vector2i:
	var lv: Dictionary = cfg.get("island_level", {}).get("levels", {})
	var t: float = island_level(x, z)
	var lo: Array = lv.get("town", [1, 5]) if t < 0.5 else lv.get("middle", [5, 10])
	var hi: Array = lv.get("middle", [5, 10]) if t < 0.5 else lv.get("far", [10, 20])
	var u: float = t * 2.0 if t < 0.5 else (t - 0.5) * 2.0
	return Vector2i(roundi(lerpf(float(lo[0]), float(hi[0]), u)), roundi(lerpf(float(lo[1]), float(hi[1]), u)))


# How much stronger an animal is for its level: 1 at level 1, plus island_level.levels.<what>_per_level for each level above ("hp" or
# "damage"). Animals born without a level (traits off) are level 1.
func level_x(a: Dictionary, what: String) -> float:
	var per: float = float(cfg.get("island_level", {}).get("levels", {}).get("%s_per_level" % what, 0.0))
	return 1.0 + per * float(maxi(int(a.get("level", 1)) - 1, 0))


func _graze_time(def: Dictionary) -> float:
	var span: Array = def.get("graze_s", [3.0, 10.0])
	return rng.randf_range(float(span[0]), float(span[1]))   # luck-exempt: how long an animal grazes


func tick(delta: float) -> void:
	var players: Array = player_positions.call() if player_positions.is_valid() else []
	var active_r: float = float(cfg.get("active_radius_m", 200.0))
	var near_m: float = float(cfg.get("near_m", 60.0))
	var mid_m: float = float(cfg.get("mid_m", 120.0))
	var big_far: float = float(cfg.get("big_game_send_m", 0.0))   # big game in sight out to here ticks at least hz_mid (R-ANIMAL-SEEN-FAR)
	var big_kinds: Array = cfg.get("big_game", [])
	var despawn_m: float = float(cfg.get("despawn_m", 300.0))
	var budget_us: int = int(float(cfg.get("tick_budget_ms", 1.0)) * 1000.0)
	var started: int = Time.get_ticks_usec()
	var gone: Array = []
	_tick_no += 1
	var ids: Array = animals.keys()
	var count: int = ids.size()
	var stances: Array = player_stances.call() if player_stances.is_valid() else []
	var weather: Dictionary = wind.call() if wind.is_valid() else {}
	_wind_s = float(weather.get("wind", 0.0))
	_wind_dir = Vector2.from_angle(float(weather.get("wind_dir", 0.0)))
	_read_weather(weather, delta)
	var wx_all: Dictionary = _wx
	var wind_all: float = _wind_s
	var dir_all: Vector2 = _wind_dir
	var storm_all: bool = _storm_ahead
	_fog_ground_tick(players)
	_thunder_tick(players)
	_wx = wx_all   # the thunder's flushed birds took the sky over themselves (_weather_for): the one weather until the animals' steps
	_wind_s = wind_all
	_wind_dir = dir_all
	_storm_ahead = storm_all
	_dogs = _dog_presences()
	_sample_noise(players, delta)
	_fire_cache = []

	for at in (fires.call() if fires.is_valid() else []):
		_fire_cache.append([at, float(fire_radius.call(at)) if fire_radius.is_valid() else 10.0])

	# A quarter of the animals per tick (id mod 4), each one's elapsed time kept in acc so its step still gets the true dt; if the
	# tick's AI budget runs out the rest wait for the next one (the rotating start keeps that fair).
	for k in count:
		var id: int = int(ids[(k + _tick_no * 7) % count])

		if not animals.has(id):
			continue   # taken out this tick by another's step (a tame animal's bite, a charge at a dog, an alligator's prey): no "Invalid access to key" that ends the whole tick

		var a: Dictionary = animals[id]
		a["acc"] += delta
		sun_z = float(a["pos"].z)   # its periods by the sun of its own row

		if a.has("hitched"):
			_hitched_step(a, delta)   # pulling a Horse log sleigh: server_carts leads it, nothing else moves it
			continue

		if a.has("rider") and taming != null:
			taming.ridden_step(a)   # ridden (G1 riding): under its rider every tick, no AI step
			continue

		if (id + _tick_no) % STAGGER != 0:
			continue

		if k > 0 and Time.get_ticks_usec() - started > budget_us:
			continue   # out of budget: this one waits (its acc keeps growing, so its next step is longer, not lost)

		_weather_for(a["pos"])   # its own sky: what it senses and does by (rain, snow, wind, fog, cold) is the weather where it stands

		var def_s: Dictionary = species_def(a["sp"])
		var near_d: float = INF
		var near_p: Vector3 = Vector3.INF

		for p in players:
			var d: float = Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length()

			if d < near_d:
				near_d = d
				near_p = p

		if near_d > despawn_m and not a.has("named") and not a.has("held") and not a.has("hob") and not a.has("bowl_home") and not (bandit_camps != null and a.has("camp") and bandit_camps.is_held(a)):   # a captive waits for his parked captor; a trapped animal stays in its trap
			gone.append(id)
			continue

		# A companion stays with its owner (server_companions), and the animal an admin watches through the spyglass keeps living: never
		# frozen, never sent off for the hour.
		var kept: bool = a.has("companion_id") or watched.has(id) or a.has("camp") or a.has("hob") or a.has("raider")   # a roving goblin goes home to its den by its band brain, with its loot   # a bandit camp's people and horses keep the camp's hours, Hob's horses stay by him
		var trapped: bool = a.has("held")   # never sent off for its hours: it is in a trap

		# An animal whose hours are over (a songbird at night, a boar at noon: its activity chance is at most off_hours_chance) leaves once no player is close to it,
		# and only where no player can see it go (coordinator 3 Dec 2026: a horse or bear 50 m off in open ground no longer winks out at dusk; it beds down until out of view).
		if not kept and not trapped and not a.has("bowl_home") and not a.has("named") and near_d > float(cfg.get("off_hours_despawn_m", 80.0)) and hour_now.is_valid() and activity_chance(def_s) <= float(cfg.get("off_hours_chance", 0.05)) and not (bool(a.get("in_cave", false)) and winter_sleeper(def_s) and winter_x(def_s) <= 0.0) and _out_of_view_now(a, players):   # a bear asleep in its cave den for the winter stays there
			gone.append(id)
			continue

		if near_d > active_r and not kept and not a.has("come_in"):   # one walking in to a player (_come_in_spot) is not frozen on the way
			a["acc"] = 0.0
			a["moving"] = false   # standing while frozen: rows_near (the spyglass sends out to 300 m) stamps it with the send time
			a.erase("paced_moving")   # a pack wolf thawed is not "just stopped" (server_wolves pace)
			continue   # frozen: nothing runs until a player comes within active_radius_m

		if a.has("pack"):
			a["acc"] = 0.0
			continue   # the pack brain moves wolves (tick below)

		var hz: float = float(cfg.get("hz_near", 10.0)) if near_d <= near_m else (float(cfg.get("hz_mid", 3.0)) if near_d <= mid_m else float(cfg.get("hz_far", 0.5)))

		if watched.has(id):
			hz = maxf(hz, float(cfg.get("hz_mid", 3.0)))   # watched through the spyglass: smooth enough to follow
		elif near_d <= big_far and big_kinds.has(a["sp"]):
			hz = maxf(hz, float(cfg.get("hz_mid", 3.0)))   # big game is sent out to 200 m (R-ANIMAL-SEEN-FAR): no half-speed 2 s jumps in view

		if a.has("come_in"):
			hz = maxf(hz, float(cfg.get("hz_mid", 3.0)))   # walking in at full pace, not in half-speed 2 s steps

		if a["acc"] < 1.0 / hz:
			continue

		# The senses only for an animal that steps now: wind, stance, cover and sight cost ~0.3 ms a player, and most looked-at
		# animals wait for their hz (perf audit 23 Dec 2026: ~25 sense passes a step with 8 players by a town).
		var seen_d: float = INF   # the distance as the animal perceives it: wind, stance and cover stretch or shrink it
		var seen_p: Vector3 = Vector3.INF
		var reach_m: float = maxf(maxf(float(def_s.get("alert_m", 0.0)), float(def_s.get("spook_m", 14.0))), float(def_s.get("watch_m", 0.0))) * float(cfg.get("senses", {}).get("far_factor", 1.5))   # watch_m: a camp bandit's night watch

		for pi in players.size():
			var p: Vector3 = players[pi]
			var d: float = Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length()

			if d <= reach_m:
				var stance_p: int = int(stances[pi]) if pi < stances.size() else 0
				var noise_p: float = float(_noisy[pi]) if pi < _noisy.size() else 1.0
				var heard_p: float = float(_heard[pi]) if pi < _heard.size() else 0.0
				var sensed: float = d / _sense_factor(a, def_s, p, d, stance_p, noise_p, heard_p, pi)

				if stance_p == 1 or stance_p == 3:
					_sneak_check(a, def_s, p, d, sensed, noise_p, heard_p, pi)

				if sensed < seen_d:
					seen_d = sensed
					seen_p = p

		if seen_p == Vector3.INF:
			seen_d = near_d
			seen_p = near_p


		var dt: float = minf(a["acc"], 1.0)
		a["acc"] = 0.0
		# Never more running than the wall clock gave it since its last step (robot run 4, 29 Nov 2026: a fleeing seal went 3.1 m in 0.13 s,
		# twice its 12 m/s). After a server stall the frame deltas catch up faster than real time, while its rows carry wall-clock moved_ms,
		# so the client drew 0.26 s of running in 0.13 s: a jump. The catch-up's extra time is dropped, not run.
		var now_ms: int = int(wall_ms.call()) if wall_ms.is_valid() else Time.get_ticks_msec()

		if wall_ms.is_valid() and a.has("step_ms"):
			dt = minf(dt, maxf(float(now_ms - int(a["step_ms"])) / 1000.0, 0.0))

		a["step_ms"] = now_ms
		var was: Vector3 = a["pos"]
		a.erase("step_by")
		_step(a, dt, near_d, near_p, seen_d, seen_p)

		if animals.has(id):   # one that has just run is on its guard: it looks all round for senses.wary_s after (_seen_share)
			a["wary"] = float(cfg.get("senses", {}).get("wary_s", 30.0)) if int(a["state"]) == FLEE else maxf(float(a.get("wary", 0.0)) - dt, 0.0)

		if animals.has(id) and a["pos"] != was:
			_no_overstep(a, was, dt)   # the walking code's own step only: keep_off and make_way below are bounded by the contact circle and their pace
			a.erase("step_by")

		if animals.has(id) and a["pos"] != was:
			keep_off_players(a, was, players)   # never into a player's body (Dave 23 Nov 2026: "jumping right through us")

			if near_p != Vector3.INF and Vector2(a["pos"].x - near_p.x, a["pos"].z - near_p.z).length() < AnimalContact.contact_m(str(a["sp"])) - 0.01:
				make_way(a, near_p, dt, players)   # a grazer's small step a player ran into is kept by keep_off: it still steps out of them (gate review of #1670)
		elif animals.has(id) and near_d < AnimalContact.contact_m(str(a["sp"])):
			make_way(a, near_p, dt, players)   # a player walked into it standing: it steps aside (robot play-testers 23 Nov 2026: a dog 0.02 m from a player)

		if animals.has(id) and a.has("held"):
			a["pos"] = _held_spot(a, Vector2(a["pos"].x, a["pos"].z))   # a player in the pit pushed it: still in the pit

		if animals.has(id) and a["pos"] != was:
			a["moved_ms"] = now_ms   # when it got here, sent with its row (rows_near) so the client draws it on the server's timeline
			a["moving"] = true
			note_past(a, was, int(dt * 1000.0))
			bend_plan(a, was, dt)
		else:
			if bool(a.get("moving", false)):
				a["stopped_ms"] = Time.get_ticks_msec()   # this step stopped it: its rows say it stops here (row_plan)

			a["moving"] = false   # standing: rows_near stamps its row with the send time

		if trails != null and int(a.get("state", 0)) != HIDDEN and not bool(a.get("in_cave", false)) and not a.has("fly") and not bool(a.get("perched", false)) and not a.has("soar_ang"):
			trails.note(id, str(a["sp"]), a["pos"])

		# Last, as it may take the animal out of the world: a set trap it walked up to (Dave 22 Nov 2026: traps cost nothing until an animal comes by).
		if snare_pass.is_valid() and animals.has(id) and a["pos"] != was and not a.has("held") and not a.has("hob") and not a.has("penned") and int(a.get("state", 0)) != HIDDEN and not bool(a.get("in_cave", false)) and not a.has("fly") and not bool(a.get("perched", false)) and not a.has("soar_ang"):   # a circling flier or swimmer (soar) never walks into a trap
			snare_pass.call(id, str(a["sp"]), was, a["pos"])

	sun_z = NAN   # the steps are done: what follows goes by the starter row's sun unless it says its own
	_wx = wx_all   # the one weather again after the animals' own steps
	_wind_s = wind_all
	_wind_dir = dir_all
	_storm_ahead = storm_all

	for id in gone:
		if not animals.has(id):
			continue   # taken out after it was marked (as in the step loop above)

		if trails != null:
			trails.forget(id)

		if companions != null and companions.handles(animals[id]):
			companions.forget(animals[id])   # its record stays; a live one is made again beside its owner

		if animals[id].has("loot") and goblins != null and species_def(str(animals[id]["sp"])).has("den_life"):
			goblins.stash(animals[id])   # a goblin dropped with no player near is taken to have got home: its loot goes on the den pile

		if animals[id].has("pack") and wolves != null and wolves.packs.has(animals[id]["pack"]):
			wolves.packs[animals[id]["pack"]]["ids"].erase(id)

		animals.erase(id)

	if goblins != null:
		goblins.trust.tick(delta)

	if companions != null:
		companions.tick(delta)

	if wolves != null:   # wild packs are always on, so the wolves always tick (they place packs round the players)
		wolves.tick(delta)   # each pack by the weather at its centre (server_wolves._think)

	if raiders != null:
		raiders.tick(delta)   # roving goblin bands (server_raiders.gd): at night a band may come for a player

	_spawn_acc += delta

	# One player's share is looked at per pass, so with 20 players each is still topped up every spawn_every_s but never in one tick.
	if not players.is_empty() and _spawn_acc >= float(cfg.get("spawn_every_s", 2.0)) / float(players.size()):
		_spawn_acc = 0.0
		_top_idx = (_top_idx + 1) % players.size()
		_weather_for(players[_top_idx])   # who turns up round a player (wind, storm) by the sky over that player
		_top_up(players, _top_idx)
		sun_z = NAN

	_wx = wx_all   # the one weather again for what reads it between ticks (alarms, hits)
	_wind_s = wind_all
	_wind_dir = dir_all
	_storm_ahead = storm_all


# How close a player may come before this animal runs: the species' spook_m, scaled by a horse's own tame value (a flighty one
# runs from far off, a friendly one lets you close).
func _spook_m(a: Dictionary, def: Dictionary) -> float:
	var spook: float = float(def["flight"].get("flush_m", def.get("spook_m", 14.0))) if str(def.get("flight", {}).get("kind", "")) == "flush" else float(def.get("spook_m", 14.0))   # a flusher sits tight
	var base: float = spook * (float(cfg.get("rest", {}).get("spook_share", 0.6)) if resting(def) else 1.0)

	if def.has("tame") and a.has("tame"):
		var scale: Array = def["tame"].get("spook_scale", [1.0, 1.0])
		var run_at: float = base * lerpf(float(scale[0]), float(scale[1]), float(a["tame"]))

		if float(a["tame"]) >= float(def["tame"].get("curious_min", 0.7)):
			run_at = minf(run_at, float(def["tame"].get("stop_m", 9.0)) * 0.6)   # a curious horse only shies when you are right on it

		base = run_at

	# Temperament, season and young: a neutral or aggressive animal does not run (0), a mother with young runs sooner.
	base *= float(_temper_row(a).get("spook_x", 1.0)) * float(_season_row(def).get("spook_x", 1.0)) * weather_spook_x(def)

	if def.has("young") and not _young_of(a).is_empty():
		base *= float(def["young"].get("spook_x", 1.4))

	return base


# A friendly horse (tame value at curious_min or more) is not wary of a player within curious_m: it watches and ambles over.
# A friendly-tempered animal is curious the same way, within its temperament's curious_m.
func _curious(a: Dictionary, def: Dictionary, seen_d: float) -> bool:
	if temper_of(a) == "friendly":
		return seen_d <= float(_temper_row(a).get("curious_m", 25.0))

	return def.has("tame") and float(a.get("tame", 0.0)) >= float(def["tame"].get("curious_min", 0.7)) and seen_d <= float(def["tame"].get("curious_m", 45.0))


# Whether a hunter that may attack (its temperament; never a passive or friendly one) sees a player inside hunter.chase_m running away
# from it at senses.run_ms or faster (Dave 21 Nov 2026, docs/design/ANIMAL_BEHAVIOUR.md: a big cat or a bear chases what runs).
func _chases_runner(a: Dictionary, def: Dictionary, seen_p: Vector3, seen_d: float) -> bool:
	if seen_d > float(def["hunter"].get("chase_m", 0.0)) or not may_attack(a):
		return false

	var away: Vector2 = Vector2(seen_p.x - a["pos"].x, seen_p.z - a["pos"].z).normalized()
	return player_velocity_at(seen_p).dot(away) >= float(cfg.get("senses", {}).get("run_ms", 5.0))


# How far short of a player a curious animal stops.
func _stop_m(a: Dictionary, def: Dictionary) -> float:
	if temper_of(a) == "friendly":
		return float(_temper_row(a).get("stop_m", 5.0))

	return float(def.get("tame", {}).get("stop_m", 9.0))


# A creature that only ever flies (a "soar" row: the still-posed fantasy fliers, Dave 6 Dec 2026 "get them in the game"; the coordinator: "static
# flyers can glide on a simple circling path moved in code"): it circles its home radius_m out at mps, height_m over the ground or water
# below (climbing or sinking to it at CLIMB_MPS, so a hill under the circle lifts it smoothly), gliding (state 17), and never lands.
# It is made out of sight already up at its height. Reacting to players comes later.
const SOAR_CLIMB_MPS := 4.0


func _soar(a: Dictionary, def: Dictionary, dt: float) -> void:
	var row: Dictionary = def["soar"]
	var r: float = maxf(float(row.get("radius_m", 60.0)), 5.0)
	var first: bool = not a.has("soar_ang")

	if first and int(a.get("herd", 0)) != 0:
		a["soar_ang"] = fposmod(float(a["herd"]) * 2.4, TAU) + rng.randf() * 0.4   # luck-exempt: a flock circles together, a little apart
		a["soar_dir"] = 1.0 if int(a["herd"]) % 2 == 0 else -1.0
	elif first:
		a["soar_ang"] = rng.randf() * TAU   # luck-exempt: where on its circle a flier starts
		a["soar_dir"] = 1.0 if rng.randf() < 0.5 else -1.0   # luck-exempt: which way it circles

	var ang: float = fposmod(float(a["soar_ang"]) + float(a["soar_dir"]) * float(row.get("mps", 8.0)) / r * dt, TAU)
	var home: Vector3 = a["home"]
	var x: float = home.x + cos(ang) * r
	var z: float = home.z + sin(ang) * r

	if row.has("depth_m"):
		_swim_circle(a, row, ang, x, z, first, dt)
		return

	a["soar_ang"] = ang
	var below: float = float(ground_height.call(x, z)) if ground_height.is_valid() else home.y

	if water_level.is_valid():
		var level: float = float(water_level.call(x, z))

		if not is_nan(level):
			below = maxf(below, level) if not is_nan(below) else level

	if is_nan(below):
		below = home.y

	var want: float = below + float(row.get("height_m", 30.0))
	var y: float = want if first else move_toward(float(a["pos"].y), want, SOAR_CLIMB_MPS * dt)
	a["pos"] = Vector3(x, y, z)
	a["target"] = a["pos"]
	a["heading"] = atan2(cos(ang) * float(a["soar_dir"]), -sin(ang) * float(a["soar_dir"]))   # along the circle, the way it goes
	a["state"] = 17


# Sea life (a soar row with "depth_m"; coordinator 6 Dec 2026: the sea creatures and ocean fish are still models): it circles the same way,
# depth_m under the sea's surface, never closer than 0.3 m to the sea floor or the surface. Where its circle would take it into water too
# shallow for it (sea_deep), it turns back the way it came instead: never onto the beach, never under the ground.
func _swim_circle(a: Dictionary, row: Dictionary, ang: float, x: float, z: float, first: bool, dt: float) -> void:
	if not sea_deep(row, x, z):
		if not first:
			a["soar_dir"] = -float(a["soar_dir"])
			return

		x = float(a["home"].x)   # its first point on the circle is not deep sea: it starts over its home (sea, as it was made there)
		z = float(a["home"].z)

	a["soar_ang"] = ang
	var level: float = float(water_level.call(x, z)) if water_level.is_valid() else NAN
	var floor_y: float = float(ground_height.call(x, z)) if ground_height.is_valid() else NAN

	if is_nan(level) or is_nan(floor_y):
		return

	var want: float = clampf(level - float(row["depth_m"]), floor_y + 0.3, maxf(level - 0.3, floor_y + 0.3))
	var y: float = want if first else move_toward(float(a["pos"].y), want, SOAR_CLIMB_MPS * dt)
	a["pos"] = Vector3(x, y, z)
	a["target"] = a["pos"]
	a["heading"] = atan2(cos(ang) * float(a["soar_dir"]), -sin(ang) * float(a["soar_dir"]))
	a["state"] = 17


# Sea at least the row's depth_m plus 1 m deep here (and the sea, not a lake or river).
func sea_deep(row: Dictionary, x: float, z: float) -> bool:
	if not water_level.is_valid() or not ground_height.is_valid() or (biome_at.is_valid() and str(biome_at.call(x, z)) != "ocean"):
		return false

	var level: float = float(water_level.call(x, z))
	var floor_y: float = float(ground_height.call(x, z))
	return not is_nan(level) and not is_nan(floor_y) and level - floor_y >= float(row.get("depth_m", 1.0)) + 1.0


func _step(a: Dictionary, dt: float, near_d: float, near_p: Vector3, seen_d: float, seen_p: Vector3) -> void:
	ticks_run += 1
	var def: Dictionary = species_def(a["sp"])

	if a.has("penned"):
		_penned(a, dt)   # in its cage (server_coops.gd): it sits where it is, no flight, no fear
		return

	if def.has("swarm"):
		bees.step(a, dt)   # an angry swarm (server_bees.gd): it chases its one player, gives up, goes home or makes a new hive
		return

	# Out of its winter sleep (R-ANIMAL-WINTER): a bear that slept the winter in its den wakes in spring starving, so bolder (hunger.threat_x)
	# until it has eaten its meals (Dave 18 Dec 2026: "come out more aggressive in the spring").
	if winter_sleeper(def) and bool(a.get("in_cave", false)) and winter_x(def) <= 0.0:
		a["wintered"] = true
	elif a.has("wintered") and _season_here() != "winter":
		a.erase("wintered")

		if def.has("hunger") and not a.has("mother") and not bool(a.get("protective", false)):
			a["starving"] = true

	if a.has("tamed_by") and _tamer_seen(a, seen_p):
		seen_d = INF   # tamed by feeding (server_taming.gd): it never flees from or stands to its tamer
		seen_p = Vector3.INF
		near_d = INF
		near_p = Vector3.INF

	if def.has("talker"):   # intelligent and good (Dave 11 Dec 2026): never skittish of a player
		if _talker_step(a, def, near_d, near_p, dt):
			return

		seen_d = INF
		seen_p = Vector3.INF
		near_d = INF
		near_p = Vector3.INF

	if a.has("greet_peer") and taming != null and taming.step_greet(a, dt):
		return   # newly tame: it walks up to its owner (server_taming.gd, Dave 10 Dec 2026: "this is how they know its tamed")

	if a.has("tame_bowl") and not a.has("greet_peer") and not a.has("hitched") and taming != null and taming.step_tame(a, dt):
		return   # tame: following or coming to its owner, or off to drink (server_taming.gd commands)

	if def.has("flock"):
		flocks.step(a, dt, seen_d, seen_p)
		return

	if def.has("soar"):
		_soar(a, def, dt)
		return

	if flight != null and flight.handles(a):
		flight.step(a, dt, seen_d, seen_p)   # in the air, or sitting on a perch (bird_flight_server_design.md)
		return

	if thieves.handles(a) and not thief_row(a).is_empty():
		thieves.step(a, dt)
		return

	if a.has("pup_of") and wolves != null:
		wolves.step_pup(a, dt)   # a wolf pup at its pack's den: plays, hides from a standing player (wolf_packs_and_pups_design.md)
		return

	if companions != null and companions.handles(a):
		companions.step(a, dt)   # a stray near the town, an orphan pup, or a player's companion: its own step (no wild fear, defence or bleeding)
		return

	if a.has("bowl_lure") and taming != null and taming.step_lure(a, dt, seen_d):
		return   # walking up to a Food bowl to eat (server_taming.gd); a player near and it gives up, its wild step below takes over

	if a.has("bowl_home") and not a.has("bowl_lure") and taming != null and taming.step_home(a, dt, seen_d):
		return   # fed at a Food bowl, not yet tame: calm and far off, it walks back to it (server_taming.gd, Dave 16 Dec 2026)

	# Den life (goblins): in the cave it moves only along the cave path, warnings included; at night on the surface it may watch a fire or forage.
	if def.has("den_life") and goblins != null:
		if bool(a.get("in_cave", false)) and bleed(a, dt):
			return

		if goblins.step(a, dt, seen_d, seen_p):
			return

	# A den animal in its cave (Dave 15 Dec 2026): it moves only along the cave floor (server_goblins _step_cave); in its resting hours it goes home and in.
	if goblins != null and not def.has("den_life") and (bool(a.get("in_cave", false)) or (a.has("den_path") and not a.has("tamed_by"))):
		if bool(a.get("in_cave", false)):
			if not bleed(a, dt):
				goblins._step_cave(a, def, dt)

			return

		if _home_to_den(a, def, dt):
			return

	if a.has("held"):
		if def.has("defend"):
			big_game.cool_down(a, dt)

		_step_held(a, def, dt, near_d)   # in a pit trap: it cannot get out
		return

	if def.has("defend"):
		big_game.cool_down(a, dt)

		if big_game.handles(a):
			big_game.step(a, dt)
			return

	if bandit_camps != null and a.has("camp") and bandit_camps.step(a, dt, seen_d):
		return

	if a.has("hob") and a["state"] != FLEE:
		_hob_keep(a, dt)

	if bleed(a, dt):
		return

	if a["state"] == HIDDEN:
		a["timer"] -= dt

		if a["timer"] <= 0.0:
			if seen_d > _spook_m(a, def) * 1.5:
				a["state"] = GRAZE
				a["timer"] = _graze_time(def)
			else:
				a["timer"] = 3.0   # a player is still close to the burrow: stay down a little longer

		return

	if a.has("mother"):
		if animals.has(a["mother"]):
			_step_young(a, dt, near_d, near_p)
			return

		a.erase("mother")   # orphaned: from now on an ordinary (passive) animal
		a.erase("hiding")

	if a["alarm"] >= 0.0:
		a["alarm"] -= dt

		if a["alarm"] < 0.0 and a["state"] != FLEE:
			a["alarm"] = -1.0
			_bolt(a, near_p, def)

			if a.has("fly"):
				return   # alarmed into the air

			if big_game.handles(a):
				return   # cornered, it turned to fight (animals audit 3)

	# A player who has come between a mother and her young (near one of them) is attacked at once, unless the player is in a fire's or a
	# torch's light: fire keeps everything away from the players (Dave 25 Nov 2026; it was "torch or not").
	if def.has("defend") and def.has("young") and seen_p != Vector3.INF and _fire_guard(seen_p) == Vector3.INF:
		for kid in _young_of(a):
			if Vector2(seen_p.x - animals[kid]["pos"].x, seen_p.z - animals[kid]["pos"].z).length() <= float(def["young"].get("between_m", 8.0)):
				if big_game.warn(a, seen_p, float(def["young"].get("warn_s", 0.6)), true):
					# Species rules (ANIMAL_SCENARIOS gap 12): a deer or black bear mother mostly bluffs (young.bluff_share); moose, elk,
					# boar, cattle and brown bears press home (no bluff_share: the forced warning's no_bluff stands).
					if def["young"].has("bluff_share"):
						a["no_bluff"] = false
						a["mother_bluff"] = float(def["young"]["bluff_share"])

					return

				break

	# Fire (Dave 6 Nov 2026): wild animals keep away from a burning fire or a torch bearer, out of its keep-off radius (the wolves' rule),
	# unless trapped; at its den too (Dave 25 Nov 2026: "fire keeps everything away from the players"; a bear at its den used to hold).
	var fire_at: Vector3 = Vector3.INF if a.has("pack") else _fire_guard(a["pos"])

	if fire_at != Vector3.INF and a["state"] != FLEE and not a.has("hob"):   # Hob's horses are used to his fire: _hob_keep walks them off it
		_bolt(a, fire_at, def)
		return

	# A player's dog (dog_companion_design.md 11, MikeW's DOG_REACTIONS.md): prey flee it from farther than from a walking player, big game stands to it.
	if def.has("dog") and _dog_react(a, def, seen_d):   # at its den too: a bear stands to a dog there
		return

	if stays_wet(def) and _hunt(a, def):
		return

	# Right up close (defend.close_fight_m; Dave 26 Nov 2026, a black bear walked up on to 2 m: "that close it should turn rear on its hind
	# legs growl and fight"): a grown one fights whatever its temperament, and presses home (no bluff). The warning is the turn, the rear-up
	# (state 10's clip) and the growl (creature_sounds "warn"), then the charge and its blow. Only one surprised, grazing or walking (bedded and
	# drinking are grazing here) when the player is first that close: one already staring at them (ALERT, the startle stare _stares sets as
	# they come, then the bolt) or running from them (FLEE; a chase that runs it down is trapped_fights' corner rule) has seen them coming and
	# is not. Not into a fire's light. A cub, with its mother
	# or orphaned (its number stays species + YOUNG_NUM), runs instead ("if its a baby it should run"; _step_young, the passive flight below).
	if def.has("defend") and int(a["state"]) in [GRAZE, HOP] and seen_p != Vector3.INF and not is_young(int(a.get("num", 0))) and seen_d <= float(def["defend"].get("close_fight_m", 0.0)) and _fire_guard(seen_p) == Vector3.INF:
		if big_game.warn(a, seen_p, float(def["defend"].get("threat_warn_s", 0.8)), true):
			return

	# Threat range (Dave 6 Nov 2026, for most animals): a player inside spook_m makes an animal want to run; a player who gets inside its
	# threat_m (a surprise up close, a chase that catches it, a walk into its den) makes it feel threatened, and it attacks: a short warning,
	# then the dodgeable charge (server_big_game.gd). A player standing in a fire's or a torch's keep-off radius is left alone, at a
	# den too (Dave 25 Nov 2026). The distance is the one the animal perceives, so a hunter who sneaks up unnoticed is not charged until it notices.
	if def.has("defend") and seen_p != Vector3.INF and seen_d <= _threat_m(a, def) and _fire_guard(seen_p) == Vector3.INF:
		if big_game.warn(a, seen_p, float(def["defend"].get("threat_warn_s", 0.8))):
			return

	# Hunters (docs/design/ANIMAL_BEHAVIOUR.md; Dave 21 Nov 2026: "Agressive animals should be aggressive"): a predator that may attack
	# gives chase to a player running away from it inside hunter.chase_m (running "may trigger an instinct to chase", Panthera): a charge
	# at once, up to hunter.run_m. One born aggressive walks in on a player it has noticed until the threat range above warns and charges;
	# it breaks off while it cools down after a charge. Never into a fire's light, never out of its hours.
	var stalk_mps: float = -1.0

	if def.has("hunter") and def.has("defend") and seen_p != Vector3.INF and a["state"] != FLEE and not resting(def) and _fire_guard(seen_p) == Vector3.INF:
		if _chases_runner(a, def, seen_p, seen_d) and big_game.chase(a, seen_p, float(def["hunter"].get("run_m", 30.0))):
			return

		if bool(_temper_row(a).get("stalks", false)) and float(a.get("cool", 0.0)) <= 0.0 and seen_d <= float(def.get("alert_m", 40.0)) and seen_d > _threat_m(a, def):
			var gap: Vector3 = Vector3(seen_p.x - a["pos"].x, 0.0, seen_p.z - a["pos"].z)
			a["target"] = a["pos"] + gap.normalized() * maxf(gap.length() - _threat_m(a, def) * 0.5, 0.0)
			a["state"] = HOP
			stalk_mps = float(def["hunter"].get("stalk_mps", 1.0))

	# A protective animal (defending young) does not bolt: it warns a player who comes too close, and only then charges.
	# With its young modelled (traits on) it runs sooner instead, and fights only for them (above).
	# A starving one (gap 10; Dave: it runs "unless it was starving or trapped") stands its ground the same way.
	var starving: bool = def.has("defend") and bool(a.get("starving", false))
	var stands: bool = def.has("defend") and a["state"] != FLEE and (starving or (bool(a.get("protective", false)) and not (traits and def.has("young"))))

	if stands and seen_d <= float(def["defend"].get("warn_m", 20.0)) and _fire_guard(seen_p) == Vector3.INF:
		if big_game.warn(a, seen_p):
			return
	elif seen_d <= _spook_m(a, def) and a["state"] != FLEE and not stands:
		if _at_bay(a, seen_p, dt) or _stares(a, def, seen_p, seen_d, dt):
			return

		_bolt(a, seen_p, def)

		# The sentinel (the first to notice) alarms the herd: each mate follows after a short random moment.
		_alarm_herd(a, def)

		if big_game.handles(a):
			return   # cornered, it turned to fight (warn or break away): its wind-up must not be walked off below (animals audit 3-6)

		if bool(a.get("bay", false)):
			return   # cornered: at bay from now (_at_bay), not bolted again below

	if a.has("fly"):
		return   # it took off: the flight moves it from the next step (server_flight.gd)

	var alert_m: float = float(def.get("alert_m", 0.0)) * weather_spook_x(def)

	if a["state"] == ALERT:
		a["alert"] -= dt

		if seen_d <= _spook_m(a, def) and not starving:
			_bolt(a, seen_p, def)
		elif a["alert"] <= 0.0 or seen_d > alert_m * 1.3:
			a["state"] = GRAZE
			a["timer"] = _graze_time(def)
			a["target"] = a["pos"]   # the walk the watch broke off is over: it grazes here
			a.erase("startle")   # a stare the player walked out of: its next watch is an ordinary one
			a.erase("bay")

		return

	if a["state"] != FLEE and alert_m > 0.0 and seen_d <= alert_m and a["alert"] <= 0.0 and not _curious(a, def, seen_d) and seen_d > _spook_m(a, def) and bool(_temper_row(a).get("alert", true)):
		var span2: Array = def.get("alert_s", [1.0, 2.0])
		a["state"] = ALERT
		a["alert"] = rng.randf_range(float(span2[0]), float(span2[1]))   # luck-exempt: how long an animal watches
		a["heading"] = atan2(seen_p.z - a["pos"].z, seen_p.x - a["pos"].x)
		return

	if a["state"] == GRAZE and seen_d > alert_m:
		a["alert"] = 0.0   # it forgets once the player is well away

	if a["state"] == GRAZE:
		if not thief_row(a).is_empty() and thieves.try_sneak(a, dt):
			return

		a["timer"] -= dt
		_weather_graze(a, def, dt)

		if a["herd"] != 0 and float(def.get("herd_pull_m", 0.0)) > 0.0 and not a.has("place"):   # a herd with a place keeps together at its spots
			var centre: Vector3 = _herd_centre(a["herd"])

			if centre != Vector3.INF and not a.has("drink_home") and a["home"].distance_to(centre) > float(def.get("herd_pull_m", 12.0)) * fog_herd_x(def):
				a["home"] = a["home"].lerp(centre, 0.5)

		if a["timer"] <= 0.0 and a.has("bedded"):
			a.erase("bedded")   # it gets up where it lay; still bleeding, it grazes on (gap 8)

		if a["timer"] <= 0.0 and not a.has("hob") and routine_trip(a):
			return   # its clock says it is time to go home or out: it walks the trail

		if a["timer"] <= 0.0 and flight != null and bool(def.get("flight", {}).get("hunts", false)) and flight.hunt_up(a):
			return   # a hunting owl has eaten its catch on the ground (or it is day): it flies up to a tree to watch, or roost (server_flight); with no tree in reach it stays and grazes on

		if a["timer"] <= 0.0 and resting(def) and not (a.has("hob") and not _hob_ok(a, a["pos"])):   # one of Hob's horses left out by a bolt walks home before it beds down
			a["timer"] = _graze_time(def) * float(cfg.get("rest", {}).get("graze_x", 3.0))   # out of its hours it beds down: stays put, longer
			return

		if a["timer"] <= 0.0 and a.has("hob"):   # one of Hob's horses: a step or two to fresh grass, then head down again (_hob_graze_spot)
			a["target"] = _hob_graze_spot(a, def)
			a["home"] = a["target"]

			if a["target"].distance_to(a["pos"]) > 0.2:
				a["state"] = HOP
			else:
				a["timer"] = _hob_graze_s(a, def)

			return

		if a["timer"] <= 0.0 and not a.has("hob") and _wind_goes_down(a, def):
			return

		if a["timer"] <= 0.0 and not a.has("hob") and _weather_wander(a, def):
			return

		if a["timer"] <= 0.0 and not a.has("hob") and _drink_wander(a, def):
			return

		if a["timer"] <= 0.0:
			var wander: float = float(def.get("wander_m", 6.0)) * weather_wander_x(def, str(a["sp"]))
			var angle: float = rng.randf() * TAU   # luck-exempt: where a grazing animal hops next
			angle = _upwind_angle(def, angle)
			a["target"] = a["home"] + Vector3(cos(angle), 0.0, sin(angle)) * rng.randf_range(1.0, wander)   # luck-exempt: as above

			if fog_edge_wanted(def):
				for _try in int(_fog_cfg().get("edge_tries", 3)) - 1:
					if fog_edge_ok(a["target"]):
						break

					var again: float = _upwind_angle(def, rng.randf() * TAU)   # luck-exempt: another try along the wood edge in fog
					a["target"] = a["home"] + Vector3(cos(again), 0.0, sin(again)) * rng.randf_range(1.0, wander)   # luck-exempt: as above

			for _try in PICK_TRIES - 1:
				if dry_line(def, a["pos"], a["target"]):
					break

				var dry: float = rng.randf() * TAU   # luck-exempt: another way, not across deep water
				a["target"] = a["home"] + Vector3(cos(dry), 0.0, sin(dry)) * rng.randf_range(1.0, wander)   # luck-exempt: as above

			if not dry_line(def, a["pos"], a["target"]):
				a["home"] = a["pos"]   # its home is out in the water or over it: where it stands is home now, and it stays this graze
				a["target"] = a["pos"]

			a["target"] = wet_goal(a, def, a["target"])   # the alligator roams its water only: up the river, out to sea and back

			if a["herd"] != 0 and _groups_on():
				a["target"] = _group_target(a, def)   # herd groups: the leader drifts, the rest keep their place round it

			if a.has("come_in") and _come_in_leader(a):
				_come_in_leg(a, def)   # made out of sight, it walks in toward the player it was made for (leader of a herd only)
			elif a.has("come_in") and not animals.get(_group_leader(int(a["herd"])), {}).has("come_in"):
				a.erase("come_in")   # a follower stops walking in when its leader has

			if a.has("den") or def.has("feeds"):
				_ate(a, def)   # the meal it just had at its bush or fishing spot (a starving bear eats until it is fed)
				a["target"] = _den_target(a, def)

			if bait_draw.is_valid():
				var bait: Vector3 = bait_draw.call(str(a["sp"]), a["pos"])   # a bear smells the meat in a pit trap and goes to it

				if bait != Vector3.INF:
					a["target"] = bait

			if _fire_guard(a["target"]) != Vector3.INF:
				a["target"] = a["pos"]   # never wanders into a fire's light
				a.erase("come_in")   # nor walks in to a player by a fire
				a.erase("feed_at")   # nor eats there

			# A friendly horse is curious: it ambles toward a player it can see until it is stop_m away.
			if _curious(a, def, seen_d) and seen_d > _stop_m(a, def) and not a.has("hob"):   # Hob's horses keep to their circle, out of the camp fire's reach
				var toward: Vector3 = Vector3(seen_p.x - a["pos"].x, 0.0, seen_p.z - a["pos"].z).normalized()
				a["target"] = a["pos"] + toward * minf(wander, seen_d - _stop_m(a, def))
				a["home"] = a["target"]

			a["state"] = HOP

		return

	if a["state"] == FLEE and def.has("defend") and _run_down(a, def, near_d, near_p, dt):
		return

	var speed: float = float(def.get("walk_mps", 1.5))

	if stalk_mps > 0.0:
		speed = stalk_mps   # a hunter walking in on a player, low and steady

	if a["state"] == FLEE:
		# Sprint for burst_s seconds, then a lope: the trot (flee_mps x trot_share), or lope_mps where that is faster. Every large runner
		# lopes faster than a running player (9 m/s) until it is safe_m away (docs/design/ANIMAL_SCENARIOS.md gap 1, Dave 25 Nov 2026:
		# "the bear really should be able to out run me"); the small ones get away to a burrow, water or cover instead.
		a["burst"] += dt
		speed = float(def.get("flee_mps", 7.5))

		if a["burst"] > float(def.get("burst_s", 3.0)):
			speed = maxf(speed * float(def.get("trot_share", 0.5)), float(def.get("lope_mps", 0.0)))

			if a.get("wound", false):
				speed *= float(cfg.get("blood", {}).get("wounded_speed_x", 0.7))   # hurt, it sprints off and then cannot hold its lope (gap 8)

	var moves: Array = _walk_moves(a, def)
	var ground_for: Callable = moves[0]
	var blocked_for: Callable = moves[1]

	if swims(def) and in_water(def, a["pos"]):
		speed = float(def["water"].get("swim_mps", speed)) * (1.0 if a["state"] == FLEE else 0.4)      # in water a swimmer moves at swim_mps: cruising slowly, bolting at full speed

	if a["state"] == HOP and a.has("trip"):
		_trip_ahead(a)   # on a trail: the next point before this one is reached, so it never stops between points

	plan(a, a["target"])   # where it is going: sent with its row (protocol 168, rows_near)
	var r: Dictionary = walk_step(a["pos"], a["target"], speed, dt, ground_for, blocked_for, 0.4, a["heading"], crossing)

	if r["moved"]:
		var ran: float = a["pos"].distance_to(r["pos"])
		a["pos"] = r["pos"]
		a["step_by"] = str(a.get("step_by", "")) + " walk"   # which branch moved it (_no_overstep)
		a["heading"] = r["heading"]

		if a.get("wound", false) and a["pos"].distance_to(a.get("last_drop", a["pos"])) >= float(cfg.get("blood", {}).get("every_m", 2.5)):
			_drop_blood(a)

		if a.get("wound", false) and a["state"] == FLEE:
			a["wound_run"] = float(a.get("wound_run", 0.0)) + ran   # how far it has run hurt since it last lay down (_beds_down)

		if a["state"] == FLEE and not a["to_burrow"] and near_p != Vector3.INF:
			a["flee_path"] = float(a.get("flee_path", 0.0)) + ran

			if float(a["flee_path"]) >= FLEE_CHECK_M:
				if a["pos"].distance_to(a.get("flee_mark", a["pos"])) < FLEE_GAIN * float(a["flee_path"]):
					_flee_target(a, near_p, Vector2(a["pos"].x - near_p.x, a["pos"].z - near_p.z).normalized(), def, true)   # going round in circles: a real way out

					if a["state"] != FLEE:
						return   # cornered: at bay

				a["flee_mark"] = a["pos"]
				a["flee_path"] = 0.0

	if (a["state"] == FLEE or a["state"] == HOP) and a["to_burrow"] and (r["arrived"] or not r["moved"]):
		a["to_burrow"] = false

		if r["arrived"]:
			var hide: Array = def.get("hide_s", [20.0, 40.0])
			a["state"] = HIDDEN
			a["pos"] = a["burrow"]
			a["timer"] = rng.randf_range(float(hide[0]), float(hide[1]))   # luck-exempt: how long an animal stays in its burrow
			return

	var on_trip: bool = a["state"] == HOP and a.has("trip")

	if on_trip and _trip_step(a, r):
		return

	if r["arrived"] or not r["moved"]:
		if a["state"] == FLEE and near_d < float(def.get("safe_m", 35.0)):
			# Pinned: it could not step and is not at its leg's end. Steering reports the step after arriving as not moved too, so `arrived`
			# must be ruled out: a flight read every leg's end as a wall, broke off up to 69 degrees at random and, with the player within
			# corner_m, turned at bay (Dave 25 Nov 2026: he chased a bear down on foot; the test's black bear ran 10 m/s where it runs 13).
			var pinned: bool = not r["moved"] and not r["arrived"]

			# Big game cornered (it cannot get away and the player is right there) stands and fights: warn first, always. One blocked step
			# (a tree in open ground) is not a corner, so fire still stops this one; a real corner (no way out) is _flee_target's.
			if def.has("defend") and pinned and not a.has("hob") and near_d <= float(def["defend"].get("corner_m", 7.0)) and big_game.warn(a, near_p, float(def["defend"].get("corner_warn_s", 1.2)), bool(def["defend"].get("trapped_fights", false))):
				return

			# One that will not fight lashes out once to get free when the player is on it (gap 3), then runs.
			if def.has("defend") and pinned and not a.has("hob") and big_game.break_away(a, near_p):   # Hob's horses never kick
				return

			# Still too close: keep running away from the player, by a way it can go (_flee_target), or at bay when there is none.
			var away: Vector2 = Vector2(a["pos"].x - near_p.x, a["pos"].z - near_p.z).normalized()

			if pinned:
				away = away.rotated(rng.randf_range(-1.2, 1.2))   # luck-exempt: which way a pinned animal breaks (a wall or a fence the ground check cannot see)

			_flee_target(a, near_p, away, def)

			# At a leg's end the step that found it had not moved: it runs on along the new leg in this same step, not stand a whole
			# step at every leg's end (a puma sprinting at 13 m/s made 10 over 12 m legs; ANIMAL_SCENARIOS.md gap 1).
			if a["state"] == FLEE and r["arrived"]:
				plan(a, a["target"])   # the new leg is the plan the client draws toward
				var on: Dictionary = walk_step(a["pos"], a["target"], speed, dt, ground_for, blocked_for, 0.4, a["heading"], crossing)

				if on["moved"]:
					a["pos"] = on["pos"]
					a["step_by"] = str(a.get("step_by", "")) + " leg_end"   # which branch moved it (_no_overstep)
					a["heading"] = on["heading"]

			return

		if a["state"] == FLEE and a.get("wound", false) and _runs_on_hurt(a, def, speed, dt, ground_for, blocked_for, near_d):
			return

		if a["state"] == FLEE and not stays_wet(def):
			a["home"] = a["pos"]   # the alligator keeps the home it was made at ("they won't go to far from there")

		if a["state"] == FLEE or (not r["arrived"] and _come_in_leader(a)):
			a.erase("come_in")   # scared off, it does not walk back in; stopped short (a wall, a bank), it grazes where it is (a follower stopped by its mates walks on)

		a["state"] = GRAZE
		a["timer"] = _hob_graze_s(a, def) if a.has("hob") else _graze_time(def)

		if a.has("come_in"):
			a["timer"] = come_rng.randf_range(float(COME_IN_PAUSE_S[0]), float(COME_IN_PAUSE_S[1]))   # luck-exempt: a short graze while walking in

		if not r["arrived"] and not on_trip:
			# Blocked short of where it was going (a wall, a rock, another animal): it pauses a moment and picks another way, not stand
			# a whole graze nose to the block with the old way kept (Lane B's roam rerun at 109a0b6a, 23 Nov 2026: 9 stuck spells, each a
			# graze long, in state 0 with the target 2 to 45 m off). A trail walk stopped on the way keeps its whole graze: its route is
			# rebuilt at the next routine_trip, not every BLOCKED_PAUSE_S.
			a["target"] = a["pos"]
			a["timer"] = minf(float(a["timer"]), BLOCKED_PAUSE_S)


# Startled (Dave 23 Nov 2026: animals "should look up and stare at the player before running away"): one grazing or walking that a player
# comes within its flee distance of stops, lifts its head and stares at them (ALERT, the head turned to them; the client plays its alert look
# and call), then bolts. The stare is reactions.startle_s [short, long]: long for a player noticed at its flee distance, shrinking toward short
# as they are nearer, and short for one running at it (coordinator 23 Nov 2026: long enough to read, about 1.5 to 2 s at a distance). One
# that was already watching them (it stared as they came) bolts at once, as does one hurt, one whose temperament never watches, a flush or
# perch bird (a wary one, the goose, stares like the rest: server_flight.gd), a goblin or bandit (give_way player), or one a player comes within startle_close_m of. True while it stares (the caller does nothing more this step).
func _stares(a: Dictionary, def: Dictionary, seen_p: Vector3, seen_d: float, dt: float) -> bool:
	var r: Dictionary = cfg.get("reactions", {})
	var close: bool = seen_d <= float(r.get("startle_close_m", 3.0))

	if int(a["state"]) == ALERT and bool(a.get("startle", false)):
		a["alert"] -= dt

		if a["alert"] > 0.0 and not close:
			a["heading"] = atan2(seen_p.z - a["pos"].z, seen_p.x - a["pos"].x)
			return true

		a.erase("startle")
		return false

	var span: Array = def.get("startle_s", r.get("startle_s", [0.0, 0.0]))
	var near_x: float = clampf((seen_d - float(r.get("startle_close_m", 3.0))) / maxf(_spook_m(a, def) - float(r.get("startle_close_m", 3.0)), 0.1), 0.0, 1.0)
	var toward: Vector2 = Vector2(a["pos"].x - seen_p.x, a["pos"].z - seen_p.z).normalized()

	if player_velocity_at(seen_p).dot(toward) >= float(cfg.get("senses", {}).get("run_ms", 5.0)):
		near_x = 0.0   # a player running at it: the short stare

	var startle_s: float = lerpf(float(span[0]), float(span[1]), near_x)

	if startle_s <= 0.0 or close or not int(a["state"]) in [GRAZE, HOP] or a.get("wound", false) or not bool(_temper_row(a).get("alert", true)) or (def.has("flight") and str(def["flight"].get("kind", "flush")) != "wary") \
			or str(def.get("defend", {}).get("give_way", "")) == "player":   # goblins and bandits: people, who run or fight at once
		return false

	a["state"] = ALERT
	a["alert"] = startle_s
	a["startle"] = true
	a["heading"] = atan2(seen_p.z - a["pos"].z, seen_p.x - a["pos"].x)
	a["target"] = a["pos"]
	a.erase("trip")
	return true


# Cornered by a chase (docs/design/ANIMAL_SCENARIOS.md gap 11): a player who keeps within run_down.corner_m of a fleeing big animal for
# run_down.corner_s has run it down. One that may fight, or a bear (trapped_fights; Dave: it fights when "trapped"), turns and fights:
# warn first, always. One that will not fight lashes out once if the player is on it (break_away), else runs on. Never at a player in
# a fire's or a torch's light. True when it turned.
func _run_down(a: Dictionary, def: Dictionary, near_d: float, near_p: Vector3, dt: float) -> bool:
	var row: Dictionary = cfg.get("run_down", {})

	if near_p == Vector3.INF or near_d > float(row.get("corner_m", 10.0)):
		a.erase("chased_s")
		return false

	a["chased_s"] = float(a.get("chased_s", 0.0)) + dt

	if float(a["chased_s"]) < float(row.get("corner_s", 5.0)) or _fire_guard(near_p) != Vector3.INF:
		return false

	a.erase("chased_s")

	if a.has("hob"):
		return false   # Hob's horses never turn on anyone: they run on

	var fights: bool = bool(def["defend"].get("trapped_fights", false))

	if (fights or may_attack(a)) and big_game.warn(a, near_p, float(def["defend"].get("corner_warn_s", 1.2)), fights):
		return true

	return big_game.break_away(a, near_p)


# A hurt animal whose flight is over (no player within safe_m) does not stop at once (docs/design/ANIMAL_SCENARIOS.md gap 8; TPWD: a hit deer
# runs a short way and lies down, pushed it runs much farther): it runs on until it has run blood.bed_m[0] since it was hurt or last got up,
# and on to bed_m[1] while it is not under trees, then lies up there (bedded: drawn lying, LIE) for bed_s, bleeding. A player who comes
# within its flee distance pushes it on (_bolt), and it runs bed_m again before it lies down. True while it runs on.
func _runs_on_hurt(a: Dictionary, def: Dictionary, speed: float, dt: float, ground_for: Callable, blocked_for: Callable, near_d: float) -> bool:
	if def.has("flight") or def.has("flock") or a.get("to_burrow", false) or a.has("pack"):
		return false

	var b: Dictionary = cfg.get("blood", {})
	var bed: Array = b.get("bed_m", [100.0, 200.0])
	var run: float = float(a.get("wound_run", 0.0))
	var known: bool = canopy.is_valid() and (not canopy_ready.is_valid() or bool(canopy_ready.call(a["pos"].x, a["pos"].z)))
	var covered: bool = not known or bool(canopy.call(a["pos"]))   # crowns not made yet round it: no cover hunt, it lies up at bed_m[0]
	# It lies up before it runs out of the players' reach: past active_radius_m it would freeze, not bleed, and past despawn_m be lost.
	var far: bool = near_d >= float(cfg.get("active_radius_m", 200.0)) * 0.75

	if not far and (run < float(bed[0]) or (run < float(bed[1]) and not covered)):
		var away: Vector2 = Vector2.from_angle(float(a["heading"]))

		if bool(a.get("hurt_stuck", false)):
			away = away.rotated(rng.randf_range(-1.2, 1.2))   # luck-exempt: which way it breaks when its last step was blocked (as a pinned flight)

		var behind: float = float(species_def(a["sp"]).get("defend", {}).get("corner_m", 7.0)) + 1.0   # the run-on's "threat" past corner_m: no warn at nobody
		_flee_target(a, a["pos"] - Vector3(away.x, 0.0, away.y) * behind, away, def)

		if a["state"] == FLEE:
			plan(a, a["target"])
			var on: Dictionary = walk_step(a["pos"], a["target"], speed, dt, ground_for, blocked_for, 0.4, a["heading"], crossing)

			a["hurt_stuck"] = not on["moved"]

			if on["moved"]:
				a["wound_run"] = run + a["pos"].distance_to(on["pos"])
				a["pos"] = on["pos"]
				a["step_by"] = str(a.get("step_by", "")) + " hurt"   # which branch moved it (_no_overstep)
				a["heading"] = on["heading"]

			return true

		return false

	var lie: Array = b.get("bed_s", [300.0, 600.0])
	a["state"] = GRAZE
	a["home"] = a["pos"]
	a["target"] = a["pos"]
	a["bedded"] = true
	a["wound_run"] = 0.0
	a.erase("hurt_stuck")
	a["timer"] = rng.randf_range(float(lie[0]), float(lie[1]))   # luck-exempt: how long a hurt animal lies up
	return true


# Which body lay down where an animal died (Dave 26 Nov 2026: dead animals "become these strange low poly homemade models"): its id picks
# the same model look the client drew it with (animal_view _make_model), its row number says whether it was young, and its heading which
# way it lay. server_items.make_carcass keeps these on the dead body, so it is drawn as that animal every time it comes into view.
static func dead_body_of(a: Dictionary) -> Dictionary:
	var body: Dictionary = {"look": int(a.get("id", 0)), "num": int(a.get("num", 0)), "heading": float(a.get("heading", 0.0))}

	if a.has("named"):
		body["named"] = str(a["named"])   # a named beast (server_named_beasts.gd died); the server takes it off before the carcass

	if a.has("size"):
		body["size"] = float(a["size"])   # G10 slice 5: its carcass, meat and head follow its size (server_items make_carcass)

	return body


# A wounded animal bleeds: it runs, rests and finally dies where it stands, at the end of its trail. True when it died.
func bleed(a: Dictionary, dt: float) -> bool:
	if not a.get("wound", false):
		return false

	var slowest: float = float(a.get("hp_max", species_def(a["sp"]).get("health", a["hp"]))) / maxf(float(cfg.get("blood", {}).get("bleed_max_s", 900.0)), 1.0)
	a["hp"] -= maxf(float(a.get("bleed", 0.0)), slowest) * dt

	if a["hp"] > 0.0:
		return false

	animals.erase(a["id"])

	if a.has("held") and trap_freed.is_valid():
		trap_freed.call(int(a["held"]["trap"]), false)   # as a killing blow (damage): a net it bled to death in hangs empty, E lowers and sets it

	if a.has("loot"):
		_drop_carried(a)   # what it carried falls where it died

	if a.has("raider") and raiders != null:
		raiders.on_death(int(a["id"]), a)   # a band goblin that bled out: its band counts it, the one who hurt it gets the kill (as damage does)
	elif a.has("pack") and wolves != null:
		wolves.on_death(int(a["id"]), a["pack"])

	if died.is_valid():
		last_dead = dead_body_of(a)
		died.call(a["sp"], a["pos"], a.get("hurt_by", -1))

	return true


# Alarm groups (ANIMAL_SPEC.md, 8 Nov 2026): a bolting animal flushes every animal of its alarm_group within alarm_group_m, of any species or
# herd, each after its own alarm_s moment (a crow taking off sends the pheasants and grouse beside it up too).
func _alarm_group(a: Dictionary, def: Dictionary) -> void:
	var group: String = str(def["alarm_group"])
	var reach: float = float(def.get("alarm_group_m", 15.0))

	for id in animals:
		var o: Dictionary = animals[id]

		if id == a["id"] or int(o["state"]) == FLEE or int(o["state"]) == HIDDEN or float(o["alarm"]) >= 0.0:
			continue

		var odef: Dictionary = species_def(str(o["sp"]))

		if str(odef.get("alarm_group", "")) != group or Vector2(o["pos"].x - a["pos"].x, o["pos"].z - a["pos"].z).length() > reach:
			continue

		var span: Array = odef.get("alarm_s", [0.2, 0.9])
		o["alarm"] = rng.randf_range(float(span[0]), float(span[1]))   # luck-exempt: how fast a neighbouring bird reacts


# One of Hob's horses (server_hob_horses.gd; Dave 2 Dec 2026: "lets shrink that circle to 20m", "change their ai to graze and eat grass. very
# little movement. they should seem relaxed and tame"). Its next spot is picked by _hob_graze_spot; here only its time off after a bolt runs
# down, and when that is over it sets off home soon, not after a whole graze out there.
func _hob_keep(a: Dictionary, dt: float) -> void:
	if float(a.get("hob_away", 0.0)) <= 0.0:
		return

	a["hob_away"] = float(a["hob_away"]) - dt

	if float(a["hob_away"]) <= 0.0 and a["state"] == GRAZE:
		a["timer"] = minf(float(a["timer"]), 2.0)


# How long one of Hob's horses stands head down at one spot (camp.json horses graze_s; long: it is relaxed, not roaming).
func _hob_graze_s(a: Dictionary, def: Dictionary) -> float:
	var span: Array = a.get("hob_graze_s", def.get("graze_s", [6.0, 22.0]))
	return rng.randf_range(float(span[0]), float(span[1]))   # luck-exempt: how long Hob's horse grazes one spot


# Whether a point is where one of Hob's horses may stand: inside its circle (2 m short of the edge) and off the camp's no-go spots (the fire
# with Hob and Edda round it, the wagon; camp.json horses avoid). Used to his fire: its keep-off does not apply to them.
func _hob_ok(a: Dictionary, p: Vector3) -> bool:
	var c: Vector3 = a["hob"]

	if Vector2(p.x - c.x, p.z - c.z).length() > float(a.get("hob_m", 20.0)) - 2.0:
		return false

	for spot in a.get("hob_avoid", []):
		if Vector2(p.x, p.z).distance_to(spot[0]) < float(spot[1]):
			return false

	return true


# Where one of Hob's horses grazes next: a short step (hob_step_m) to a spot it may stand on, its way not through a no-go spot; none found, it
# stays and grazes on where it is. Kept off after a bolt (hob_away), it grazes where it stopped; back from it (or left by a bolt in a no-go
# spot), it walks home, into the circle on its own side.
func _hob_graze_spot(a: Dictionary, def: Dictionary) -> Vector3:
	var pos: Vector3 = a["pos"]

	if float(a.get("hob_away", 0.0)) > 0.0:
		return pos

	var c: Vector3 = a["hob"]
	var r: float = float(a.get("hob_m", 20.0)) - 2.0

	if not _hob_ok(a, pos):
		var side: float = atan2(pos.z - c.z, pos.x - c.x)

		for k in PICK_TRIES * 2:
			var ang: float = side + rng.randf_range(-0.6, 0.6) * (1.0 + float(k) * 0.3)   # luck-exempt: where in the circle it walks home to
			var to: Vector3 = Vector3(c.x + cos(ang) * r * rng.randf_range(0.55, 0.9), pos.y, c.z + sin(ang) * r * rng.randf_range(0.55, 0.9))   # luck-exempt: as above

			if _hob_ok(a, to) and dry_line(def, pos, to):
				return to

		return pos

	var span: Array = a.get("hob_step_m", [1.0, 3.0])

	for k in PICK_TRIES:
		var ang2: float = rng.randf() * TAU   # luck-exempt: which way Hob's horse steps to fresh grass
		var to2: Vector3 = pos + Vector3(cos(ang2), 0.0, sin(ang2)) * rng.randf_range(float(span[0]), float(span[1]))   # luck-exempt: as above

		if _hob_ok(a, to2) and _hob_ok(a, (pos + to2) * 0.5) and dry_line(def, pos, to2):
			return to2

	return pos


# An animal shown in its cage (server_coops.gd pen_in): it stays where it sits, head down to nibble or peck, now and then turning a little.
func _penned(a: Dictionary, dt: float) -> void:
	a["state"] = GRAZE
	a["timer"] = float(a.get("timer", 0.0)) - dt

	if float(a["timer"]) <= 0.0:
		a["heading"] = float(a["heading"]) + rng.randf_range(-0.8, 0.8)   # luck-exempt: which way a caged animal turns
		a["timer"] = rng.randf_range(3.0, 9.0)   # luck-exempt: how long before it turns again


# Whether the player seen at `p` is the one who tamed `a` by feeding, or one of their clan (server_taming.gd).
func _tamer_seen(a: Dictionary, p: Vector3) -> bool:
	if p == Vector3.INF or big_game == null or not big_game.player_info.is_valid() or companions == null or not companions.peer_key.is_valid():
		return false

	for info in big_game.player_info.call():
		var key: String = str(companions.peer_key.call(int(info["peer"])))

		if Vector2(info["pos"].x - p.x, info["pos"].z - p.z).length() < 1.0 and (key == str(a["tamed_by"]) or (taming != null and taming.is_owner(a, key))):   # its tamer's clan too (R-ANIMAL-TAME-BAIT)
			return true

	return false


# A blow on one of Hob's horses: no hurt, no blood; it bolts from whoever struck (or straight on) and stays off for a while.
func _hob_hurt(a: Dictionary, source_peer: int) -> void:
	var from: Vector3 = a["pos"] - Vector3(cos(float(a["heading"])), 0.0, sin(float(a["heading"])))   # no striker known: it runs on the way it faces

	for info in (big_game.player_info.call() if big_game != null and big_game.player_info.is_valid() else []):
		if int(info["peer"]) == source_peer:
			from = info["pos"]

	var span: Array = a.get("hob_back_s", [90.0, 180.0])
	a["hob_away"] = rng.randf_range(float(span[0]), float(span[1]))   # luck-exempt: how long Hob's horse keeps off after a scare
	_bolt(a, from, species_def(a["sp"]))


# The fire whose keep-off radius covers a point (a burning fire or a torch bearer this tick), or Vector3.INF.
func _fire_guard(p: Vector3) -> Vector3:
	for f in _fire_cache:
		var at: Vector3 = f[0]

		if Vector2(at.x - p.x, at.z - p.z).length() <= float(f[1]):
			return at

	return Vector3.INF


# Whether an animal (or a point, when given) is at its den: within den.den_m of where it spawned. Only species with a den block.
func _in_den(a: Dictionary, def: Dictionary, at: Vector3 = Vector3.INF) -> bool:
	if not a.has("den"):
		return false

	var p: Vector3 = a["pos"] if at == Vector3.INF else at
	var den_m: float = float(def["den"].get("den_m", 15.0))

	# The vertical check matters only where the den is far above or below (a goblin den inside a cave): a player on the hill over it is not in it.
	return Vector2(p.x - a["den"].x, p.z - a["den"].z).length() <= den_m and absf(p.y - a["den"].y) <= den_m


# How close a player may come before this animal feels threatened and attacks: defend.threat_m, den.threat_m at its den.
# Scaled by the season (a hungry spring bear is bolder) and, away from a den, by its temperament (0 for passive and friendly ones).
func _threat_m(a: Dictionary, def: Dictionary) -> float:
	var season_x: float = float(_season_row(def).get("threat_x", 1.0))

	if _in_den(a, def):
		return float(def["den"].get("threat_m", 15.0)) * season_x

	if bool(a.get("starving", false)):
		return float(def["defend"].get("threat_m", 0.0)) * season_x * float(cfg.get("hunger", {}).get("threat_x", 1.5))   # bolder, whatever its temperament

	return float(def["defend"].get("threat_m", 0.0)) * season_x * float(_temper_row(a).get("threat_x", 1.0))


# Where a den animal goes next (Dave 6 Nov 2026: a bear wanders round the river near its den and spends most of its time fishing,
# foraging berries or sleeping; Dave 25 Nov 2026: "this world is abundant with berries so that's what they spend most of their time
# doing is eating and they like to fish so they will go to the streams and rivers"): within range_m of its den (a "feeds" row without
# a den: of its home), fish_share of the time to the water's edge (a dry spot with water a few metres off), else berry_share of the
# rest to a berry bush in its range outside every fire's light, else somewhere in its range to forage. Sleeping is its rest hours.
func _den_target(a: Dictionary, def: Dictionary) -> Vector3:
	var den_cfg: Dictionary = def["den"] if def.has("den") else def.get("feeds", {})
	var den: Vector3 = a.get("den_out", a.get("den", a["home"]))   # a cave-den goblin out at night ranges round the mouth it came out of
	var range_m: float = float(den_cfg.get("range_m", 80.0))
	a.erase("feed_at")

	if water_level.is_valid() and rng.randf() < float(den_cfg.get("fish_share", 0.5)):   # luck-exempt: whether a bear goes fishing next
		# It walks out from its den along a few random bearings, 2 m at a time, and stops at the first dry spot with water 3 m ahead:
		# the near bank of the river (a random point in the range almost never lands on the thin strip along the bank).
		for _try in 8:
			var ang: float = rng.randf() * TAU   # luck-exempt: which way it looks for a fishing spot
			var dir: Vector3 = Vector3(cos(ang), 0.0, sin(ang))
			var dist: float = 2.0

			while dist <= range_m:
				var spot: Vector3 = den + dir * dist

				if not is_nan(float(water_level.call(spot.x, spot.z))):
					break   # already in water: this way has no dry bank before it

				var ahead: Vector3 = spot + dir * 3.0

				if not is_nan(float(water_level.call(ahead.x, ahead.z))):
					if not dry_line(def, a["pos"], spot):
						break   # the bank is the far side of the river from it: another way

					a["fishing"] = true
					a["feed_at"] = spot
					return spot

				dist += 2.0

	a["fishing"] = false

	if berry_bushes.is_valid() and rng.randf() < float(den_cfg.get("berry_share", 0.0)):   # luck-exempt: whether it goes to the berries next
		var near: PackedVector3Array = berry_bushes.call(den, range_m)

		for _try in (PICK_TRIES if not near.is_empty() else 0):   # a few random bushes, not every one in range: berries are everywhere
			var bush: Vector3 = near[rng.randi_range(0, near.size() - 1)]   # luck-exempt: which bush it eats at

			if _fire_guard(bush) != Vector3.INF or not dry_line(def, a["pos"], bush):
				continue

			var side: Vector3 = Vector3(a["pos"].x - bush.x, 0.0, a["pos"].z - bush.z)
			var spot: Vector3 = bush + (side.normalized() if side.length() > 0.01 else Vector3.RIGHT) * 1.2   # beside the bush, not in it
			a["feed_at"] = spot
			return spot

	for _try in PICK_TRIES:
		var angle: float = rng.randf() * TAU   # luck-exempt: where it forages next
		var forage: Vector3 = den + Vector3(cos(angle), 0.0, sin(angle)) * rng.randf_range(2.0, range_m)   # luck-exempt: as above

		if dry_line(def, a["pos"], forage):
			return forage

	return a["pos"]   # every way it looked was across deep water: it stays this graze


# A meal (Dave 25 Nov 2026: a bear "will eat berries until it's not starving anymore"): its graze is over at the berry bush or the
# fishing spot it went to (feed_at, within FED_NEAR_M), so a starving one counts it; after hunger.meals of them it is fed and starving
# no more: it runs from players again by its temperament and leaves food left out alone.
func _ate(a: Dictionary, def: Dictionary) -> void:
	if not a.has("feed_at") or Vector2(a["pos"].x - a["feed_at"].x, a["pos"].z - a["feed_at"].z).length() > FED_NEAR_M:   # flat: a fishing spot keeps its den's height
		return

	a.erase("feed_at")

	if not bool(a.get("starving", false)):
		return

	a["meals"] = int(a.get("meals", 0)) + 1

	if int(a["meals"]) >= int(def.get("hunger", {}).get("meals", 3)):
		a["starving"] = false
		a.erase("meals")


# Whether an animal spawned now at _here is born starving: its hunger row's season chance there, and, with hunger.days, only on
# those days of its row's own year (day 0 its spring equinox; bears: early spring, Dave 25 Nov 2026: "the only real dangerous time
# will be early in the spring"). Without a clock or a row the days are not known and the season alone decides (tests).
func _born_starving(def: Dictionary) -> bool:
	var row: Dictionary = def["hunger"]
	var chance: float = float((row.get("seasons", {}) as Dictionary).get(_season_here(), 0.0))

	if row.has("days") and game_seconds.is_valid() and row_of.is_valid() and _here.is_finite():
		var doy: int = WeatherRules.day_of_year_at(float(game_seconds.call()), int(row_of.call(_here)), equator_row)
		var days: Array = row["days"]

		if doy < int(days[0]) or doy > int(days[1]):
			chance = 0.0

	return rng.randf() < chance   # luck-exempt: whether it is starving


# Keep each player's share topped up: new animals out of sight (spawn_min_m..spawn_max_m away), never near any player.
func _top_up(players: Array, only: int) -> void:
	for hid in _herds.keys():
		var alive: Array = []

		for mate_id in _herds[hid]:
			if animals.has(mate_id):
				alive.append(mate_id)

		if alive.is_empty():
			_herds.erase(hid)
		else:
			_herds[hid] = alive

	var per_player: int = int(cfg.get("per_player_cap", 30))
	var never: float = float(cfg.get("never_within_m", 60.0))

	for p in [players[only]]:
		sun_z = p.z   # what turns up now goes by the sun of the player's row
		_here = p     # and by the season of the player's row (winter_x)
		# One pass over the animals counts them all near this player, by species (it was one pass per species: 22 species x 150
		# animals each top-up once species 17 to 22 came in, Tyler 7 Nov 2026: tick 1.89 -> 2.14 ms).
		var spawn_max_sq: float = pow(float(cfg.get("spawn_max_m", 250.0)), 2.0)
		var near_by_sp: Dictionary = {}
		var all_by_sp: Dictionary = {}   # on the whole server, for world_max (counted in this one pass, not a pass per one-of-a-kind species)
		var all_near: int = 0

		for id in animals:
			var at: Vector3 = animals[id]["pos"]
			all_by_sp[animals[id]["sp"]] = int(all_by_sp.get(animals[id]["sp"], 0)) + 1

			if (at.x - p.x) * (at.x - p.x) + (at.z - p.z) * (at.z - p.z) <= spawn_max_sq:
				all_near += 1
				near_by_sp[animals[id]["sp"]] = int(near_by_sp.get(animals[id]["sp"], 0)) + 1

		var counted: int = animals.size()

		for sp in cfg.get("species", {}):
			all_near += animals.size() - counted      # what the species before spawned this pass (all within spawn_max_m of this player)
			counted = animals.size()
			var def: Dictionary = species_def(sp)

			if not bool(def.get("model", true)):
				continue   # waiting for a model: never spawned, so nothing invisible (or a stand-in rabbit) appears

			if def.has("world_max") and int(all_by_sp.get(sp, 0)) >= int(def["world_max"]):
				continue   # one of a kind (the Gold and the Silver dragon, Dave 6 Dec 2026): never more than this many on the whole server

			if def.has("lair"):
				_top_up_lair(sp, def, p, players)
				continue

			var have: int = int(near_by_sp.get(sp, 0))

			if have >= int(def.get("target_per_player", 6)) or all_near >= per_player or animals.size() >= int(cfg.get("server_cap", 150)):
				continue

			if def.has("spawn_share") and rng.randf() > float(def["spawn_share"]):   # luck-exempt: rare species turn up on some top-ups only
				continue

			# Winter: a sleeper (the bear) is made only asleep in a cave den; a species that is away is not made (winter_x 0).
			var wintering: bool = winter_x(def) <= 0.0
			var den_sleeper: bool = wintering and winter_sleeper(def) and CAVE_DEN_SPECIES.has(sp)

			if have >= int(round(float(def.get("target_per_player", 6)) * winter_x(def))) and not den_sleeper:
				continue   # a species partly away in winter (geese, songbirds): only its winter share near a player

			if not den_sleeper and rng.randf() > activity_chance(def):   # luck-exempt: night animals rarely turn up by day and the other way round
				continue

			# A cave den near the player comes first (Dave 19 Nov 2026): the animal is made at the mouth, its den.
			var den_mouth: Vector2 = cave_den_spot(sp, def, p, players) if CAVE_DEN_SPECIES.has(sp) else Vector2(INF, INF)

			if den_mouth.x != INF and wintering and (not cave_den_path.is_valid() or (cave_den_path.call(den_mouth.x, den_mouth.y, sp) as PackedVector3Array).size() < 2):
				continue   # a winter sleeper only where it can lie in the den: a den not joined to its mouth stays empty till spring

			if den_mouth.x != INF:
				_give_den_path(spawn(sp, den_mouth.x, den_mouth.y), def)   # a species with a "den" row (the bear) takes its spawn spot, the mouth, as its den
				continue

			if wintering:
				continue

			# A species with a daily clock is made at its places (a warren, a deer range) once the ground round the player is worked out.
			if _place_spawn(sp, def, p, players, per_player - all_near):
				continue

			# A few candidate spots; the first the species can live on wins, a forest animal takes a spot under trees if one turns up.
			var x: float = 0.0
			var z: float = 0.0
			var best: float = -1.0

			for attempt in int(def.get("tries", cfg.get("habitat_tries", 6))):
				var angle: float = rng.randf() * TAU   # luck-exempt: where wildlife appears
				var dist: float = rng.randf_range(float(cfg.get("spawn_min_m", 150.0)), float(cfg.get("spawn_max_m", 250.0)))   # luck-exempt: as above

				if rng.randf() < float(cfg.get("near_share", 0.0)):   # luck-exempt: some wildlife turns up close, so a new player sees animals
					dist = rng.randf_range(float(cfg.get("near_min_m", 60.0)), float(cfg.get("near_max_m", 120.0)))   # luck-exempt: where wildlife appears near a player, no outcome for the player
				var cx: float = p.x + cos(angle) * dist
				var cz: float = p.z + sin(angle) * dist
				var too_near: bool = false

				too_near = _near_any(cx, cz, players, never if cfg.has("near_share") else maxf(never, float(cfg.get("spawn_min_m", 150.0)) * 0.9))

				too_near = too_near or no_spawn_at(cx, cz)
				too_near = too_near or (def.has("home_m") and town.x != INF and Vector2(cx - town.x, cz - town.y).length() > float(def["home_m"]))   # the dragons live on the starter island

				if too_near or ((not def.has("flock") or bool(def["flock"].get("on_land", false))) and not stays_wet(def) and not def.get("soar", {}).has("depth_m") and blocked.is_valid() and bool(blocked.call(cx, cz))) or crosses_wall(cx, cz, cx, cz):
					continue

				if in_any_view(_spawn_feet(cx, cz), sp, players, 9.0 if not (def.get("herd", []) as Array).is_empty() else 0.0):
					continue   # never made where a player sees it appear (coordinator 3 Dec 2026); asked after the cheap checks

				var weight: float = biome_weight(def, cx, cz)

				if weight <= 0.0 or (weight < 1.0 and rng.randf() > weight):   # luck-exempt: biome suits the species this much
					continue

				var score: float = _habitat_score(def, cx, cz, p.y)

				if score > best:
					best = score
					x = cx
					z = cz

					if score >= 2.0:
						break

			if best < 0.0:
				continue

			if def.has("flock") and not bool(def["flock"].get("on_land", false)) and ice_on():
				var edge: Vector2 = ice_edge_spot(x, z, sp)   # on a frozen pond the flock stands on the ice at the open water's edge, or is not there

				if edge.x == INF:
					continue

				x = edge.x
				z = edge.y

				if no_spawn_at(x, z) or _near_any(x, z, players, never) or in_any_view(_spawn_feet(x, z), sp, players):   # the edge can be nearer a player than the spot was
					continue

			var herd: Array = def.get("herd", [])
			var nearer: Vector2 = _made_nearer(sp, def, p, players, x, z, 0.0 if herd.is_empty() else 9.0)
			x = nearer.x
			z = nearer.y
			var come: Vector3 = _come_in_spot(def, p, x, z)

			if herd.is_empty():
				var single: int = spawn(sp, x, z)
				apply_size(single)   # G10 slice 5
				_come_in(single, come)
				continue

			var members: int = clampi(rng.randi_range(int(herd[0]), int(herd[1])), 1, maxi(per_player - all_near, 1))   # luck-exempt: how many deer in a herd

			if def.has("world_max"):
				members = mini(members, maxi(int(def["world_max"]) - int(all_by_sp.get(sp, 0)), 1))   # a one-of-a-kind herd (whales, the island turtle) stays within world_max
			var hid: int = _next_herd
			_next_herd += 1
			_herds[hid] = []

			for k in members:
				var hx: float = x + rng.randf_range(-6.0, 6.0)   # luck-exempt: herd spread
				var hz: float = z + rng.randf_range(-6.0, 6.0)   # luck-exempt: herd spread
				if _near_any(hx, hz, players, never) or no_spawn_at(hx, hz) or in_any_view(_spawn_feet(hx, hz), sp, players):   # a member spread toward a player is never made inside never_within_m, nor in sight, either
					continue

				var id: int = spawn(sp, hx, hz)

				if id != 0:
					apply_size(id)   # G10 slice 5
					animals[id]["herd"] = hid
					_herds[hid].append(id)
					_come_in(id, come)   # the leader walks the herd in; the rest keep their places round it (_group_target)


const COME_IN_NEAR_M := [50.0, 100.0]   # a new animal made out of sight walks in to ground this far from the player it was made for (it may graze inside never_within_m: that rule is for where animals are made, not where they walk)
const COME_IN_LEG_M := 20.0             # in legs this long
const COME_IN_HERD_M := 10.0            # a herd leader takes its next leg only with every mate this near
const COME_IN_WAITS := 8                # or after waiting this many short grazes for a mate that cannot close up
const COME_IN_PAUSE_S := [1.0, 3.0]     # with only a short graze between them, so the share near a player is back within a minute or two


# Where a new animal made out of sight for player `p` at (x, z) walks in to (Dave: a target count NEAR every player, replaced 150 to
# 250 m away out of sight; coordinator 3 Dec 2026: they arrive on foot, never appear): a spot COME_IN_NEAR_M from the player, roughly
# on the line from the player out to where it was made. Vector3.INF for none: made near enough already, or a water or air animal.
func _come_in_spot(def: Dictionary, p: Vector3, x: float, z: float) -> Vector3:
	var out: Vector2 = Vector2(x - p.x, z - p.z)

	_come_seed()

	if not come_in_on or out.length() <= float(COME_IN_NEAR_M[1]) or not _walks_in(def):
		return Vector3.INF

	var angle: float = out.angle() + come_rng.randf_range(-0.4, 0.4)   # luck-exempt: which way in it comes
	var d: float = come_rng.randf_range(float(COME_IN_NEAR_M[0]), float(COME_IN_NEAR_M[1]))   # luck-exempt: how near it grazes
	var spot: Vector3 = Vector3(p.x + cos(angle) * d, p.y, p.z + sin(angle) * d)

	if no_spawn_at(spot.x, spot.z) or (blocked.is_valid() and bool(blocked.call(spot.x, spot.z))) or crosses_wall(spot.x, spot.z, spot.x, spot.z) or in_water(def, _spawn_feet(spot.x, spot.z)):
		return Vector3.INF   # never to a spot in a player's base, a building or water (each leg also stops at deep water: dry_line)

	return spot


# Whether a species walks in to a player at all (_come_in_spot, _made_nearer).
func _walks_in(def: Dictionary) -> bool:
	if stays_wet(def) or (def.has("flock") and not bool(def["flock"].get("on_land", false))) or def.has("flight") or def.has("soar"):
		return false   # water and air animals keep to their water and sky

	if def.has("den") or def.has("feeds") or def.has("water") or (def.get("habitat", {}) as Dictionary).has("near_fresh_water_m"):
		return false   # a bear ranges round its den and its food, a frog or beaver keeps by its water

	return not (def.has("hunter") or float((def.get("temperament", {}) as Dictionary).get("aggressive", 0.0)) > 0.1)   # a predator or a quick-tempered beast keeps to its own range and rules


func _come_seed() -> void:
	if not _come_seeded:
		come_rng.seed = rng.seed + 1   # from rng's seed (a test's, or the server's random one), not its own random start
		_come_seeded = true


const MADE_NEAR_M := [125.0, 160.0]   # small game that walks in is made this far out on open ground, just past the 120 m it is drawn at


# Where a new animal that walks in is made (coordinator 3 Dec 2026: on open ground the first minute was thin): a spot chosen farther out
# than MADE_NEAR_M is brought in along the same line to MADE_NEAR_M, just out of sight, when that spot is out of every player's view and
# fit to stand on; else the spot as chosen. Big game (drawn to 200 m) keeps its spot. Draws only from come_rng.
func _made_nearer(sp: String, def: Dictionary, p: Vector3, players: Array, x: float, z: float, margin: float) -> Vector2:
	var out: Vector2 = Vector2(x - p.x, z - p.z)

	if not come_in_on or out.length() <= float(MADE_NEAR_M[1]) or (cfg.get("big_game", []) as Array).has(sp) or not _walks_in(def):
		return Vector2(x, z)

	_come_seed()
	var lo: float = maxf(float(MADE_NEAR_M[0]), float(cfg.get("send_radius_m", 120.0)) + margin + 5.0)

	if out.length() <= lo:
		return Vector2(x, z)   # never pushed out farther than it was chosen
	var d: float = come_rng.randf_range(lo, maxf(lo, float(MADE_NEAR_M[1])))   # luck-exempt: how far out a walker is made
	var at: Vector2 = Vector2(p.x, p.z) + out.normalized() * d

	if no_spawn_at(at.x, at.y) or (blocked.is_valid() and bool(blocked.call(at.x, at.y))) or crosses_wall(at.x, at.y, at.x, at.y) or biome_weight(def, at.x, at.y) <= 0.0 or _habitat_score(def, at.x, at.y, p.y) < 0.0:
		return Vector2(x, z)

	if _near_any(at.x, at.y, players, float(cfg.get("never_within_m", 60.0))) or in_any_view(_spawn_feet(at.x, at.y), sp, players, margin):
		return Vector2(x, z)

	return at


func _come_in(id: int, spot: Vector3) -> void:
	if id != 0 and spot != Vector3.INF and animals.has(id):
		animals[id]["come_in"] = spot
		animals[id]["timer"] = come_rng.randf_range(0.0, 1.0)   # luck-exempt: it sets off soon, not after a whole first graze


# Whether this animal leads its own walk in: alone, or its herd's leader.
func _come_in_leader(a: Dictionary) -> bool:
	return int(a["herd"]) == 0 or not _groups_on() or _group_leader(int(a["herd"])) == int(a["id"])


# One leg of a walk in (_come_in_spot): the next spot up to COME_IN_LEG_M along the way, set as its home and target. The walk ends there
# (the key is dropped) once it is within half a leg, or when the way is across deep water.
func _come_in_leg(a: Dictionary, def: Dictionary) -> void:
	var goal: Vector3 = a["come_in"]
	var flat: Vector2 = Vector2(goal.x - a["pos"].x, goal.z - a["pos"].z)

	if int(a["herd"]) != 0:
		for mate in _herds.get(int(a["herd"]), []):
			if animals.has(mate) and Vector2(animals[mate]["pos"].x - a["pos"].x, animals[mate]["pos"].z - a["pos"].z).length() > COME_IN_HERD_M:
				a["come_wait"] = int(a.get("come_wait", 0)) + 1

				if int(a["come_wait"]) <= COME_IN_WAITS:
					a["target"] = a["pos"]   # a herd leader waits for the rest to close up before the next leg: the herd walks in together
					a["home"] = a["pos"]
					return

				break   # waited enough: on with this leg (a mate that never closes up costs the wait again on the next leg)

	a.erase("come_wait")

	if flat.length() <= COME_IN_LEG_M * 0.5:
		a.erase("come_in")
		return

	var step: Vector2 = flat.normalized() * minf(COME_IN_LEG_M, flat.length())
	var next: Vector3 = a["pos"] + Vector3(step.x, 0.0, step.y)

	if not dry_line(def, a["pos"], next):
		a.erase("come_in")
		return

	a["target"] = next
	a["home"] = next


const VIEW_LOOK_TICKS := 40   # an off-hours animal in view asks again whether it is still seen after this many server ticks (the ground reads are not free)


# Whether any player could see an animal of kind `sp` standing at `pos` (Dave: animals are replaced 150 to 250 m away,
# out of sight; and R-ANIMAL-FEEL, no teleporting): a player within the distance the kind is drawn at (send_radius_m, big game big_game_send_m)
# with no ground between their eyes and its body. Trees do not count as cover here (the forest only thins sight); a hill, a bank or a ridge does.
func in_any_view(pos: Vector3, sp: String, players: Array, margin: float = 0.0) -> bool:
	var far: float = float(cfg.get("big_game_send_m", 200.0)) if (cfg.get("big_game", []) as Array).has(sp) else float(cfg.get("send_radius_m", 120.0))
	var body: Vector3 = pos + Vector3.UP * 0.5

	for q in players:
		var d: float = Vector2(q.x - pos.x, q.z - pos.z).length()

		if d <= far + margin and not _ground_between(body, q + Vector3.UP * STAND_EYE_M, d):
			return true

	return false


# The spot a new animal of kind `sp` would stand at (x, z), its feet on the ground or on the water where it floats, for in_any_view.
func _spawn_feet(x: float, z: float) -> Vector3:
	var y: float = float(ground_height.call(x, z)) if ground_height.is_valid() else 0.0
	var w: float = float(water_level.call(x, z)) if water_level.is_valid() else NAN
	return Vector3(x, maxf(0.0 if is_nan(y) else y, w) if not is_nan(w) else (0.0 if is_nan(y) else y), z)


# Whether the ground rises above the straight line between two points `d` metres apart on the ground plan (the senses' los_step_m reads).
func _ground_between(from: Vector3, to: Vector3, d: float) -> bool:
	if not ground_height.is_valid():
		return false

	var n: int = clampi(int(d / float(cfg.get("senses", {}).get("los_step_m", 4.0))), 1, 24)

	for i in range(1, n):
		var t: float = float(i) / float(n)
		var h: float = float(ground_height.call(lerpf(from.x, to.x, t), lerpf(from.z, to.z, t)))

		if not is_nan(h) and h > lerpf(from.y, to.y, t) + 0.15:
			return true

	return false


# For an off-hours animal: true when no player sees it, so it may leave. One that is seen asks again only every VIEW_LOOK_TICKS.
func _out_of_view_now(a: Dictionary, players: Array) -> bool:
	if _tick_no < int(a.get("view_tick", -1)):
		return false

	if in_any_view(a["pos"], str(a["sp"]), players):
		a["view_tick"] = _tick_no + VIEW_LOOK_TICKS
		return false

	return true


# Whether any player stands within `m` of (x, z) on the ground plan.
func _near_any(x: float, z: float, players: Array, m: float) -> bool:
	for q in players:
		if Vector2(q.x - x, q.z - z).length() < m:
			return true

	return false


# Animals go inside caves (Dave 15 Dec 2026, "Yes animals can go in caves"; docs/design/CAVE_DENS_AND_MINES.md): a bear or fox made at its
# cave den keeps the walk from the doorstep to the den (den_path). When it beds down (dens_now) it walks home to the doorstep and in along the
# cave floor, its young with it, and lies at the den; when it is up it walks out (server_goblins _step_cave, the goblins' own rules).
# Made while it beds down, it is made asleep in the den. A den not joined to its mouth gives no path: the animal stays outside, as before.
func _give_den_path(id: int, def: Dictionary) -> void:
	if id == 0 or not animals.has(id) or goblins == null or not cave_den_path.is_valid():
		return

	var a: Dictionary = animals[id]
	var walk: PackedVector3Array = cave_den_path.call(a["pos"].x, a["pos"].z, str(a["sp"]))

	if walk.size() < 2:
		return

	walk = walk.duplicate()
	walk[0] = a["pos"]   # the doorstep, on the ground where it was made
	a["den_path"] = walk

	if dens_now(a, def):
		_go_in_den(a, true)


# Whether an animal with a cave den is in it now: a goblin band by its resting hours (den life); a den animal while it beds down (lies_down: a
# bear at midday and at night, a fox most of the day), its young by their mother.
func dens_now(a: Dictionary, def: Dictionary) -> bool:
	if def.has("den_life"):
		return resting(def)

	return lies_down(animals[a["mother"]] if a.has("mother") and animals.has(a["mother"]) else a, def)


# Into the den: the animal and its young within 10 m, each from where it stands to the doorstep and on along the cave floor.
func _go_in_den(a: Dictionary, asleep: bool) -> void:
	var group: Array = [a]

	for kid in a.get("young", []):
		if animals.has(kid) and not bool(animals[kid].get("in_cave", false)) and Vector2(animals[kid]["pos"].x - a["pos"].x, animals[kid]["pos"].z - a["pos"].z).length() <= 10.0:
			group.append(animals[kid])

	for b in group:
		var walk: PackedVector3Array = PackedVector3Array([b["pos"]])
		walk.append_array(a["den_path"])
		b["cave_path"] = walk

		if asleep:
			goblins.place_in_den(b)
		else:
			goblins.enter_den(b)


# When it beds down, a calm den animal walks home to its doorstep (the ordinary HOP) and goes in there. True when it went in. A wounded one
# lying up (bedded) stays where it lies; one that cannot get there in DEN_TRY_S (a river, a cliff, a wall) beds down where it is, as before.
const DEN_TRY_S := 180.0


func _home_to_den(a: Dictionary, def: Dictionary, dt: float) -> bool:
	if not dens_now(a, def):
		a.erase("den_try")
		return false

	if a.has("held") or a.has("bedded") or not int(a["state"]) in [GRAZE, HOP] or (def.has("defend") and big_game.handles(a)) or float(a.get("den_try", 0.0)) > DEN_TRY_S:
		return false

	a["den_try"] = float(a.get("den_try", 0.0)) + dt

	var door: Vector3 = a["den_path"][0]

	if Vector2(door.x - a["pos"].x, door.z - a["pos"].z).length() <= 1.5:
		a.erase("den_try")
		_go_in_den(a, false)
		return true

	a["state"] = HOP
	a["target"] = door
	return false


# The mouth of a cave the species dens in where a new one may be made now (Vector2(INF, INF) for none): within spawn_max_m of the player and no
# nearer than never_within_m to any player, its den empty (no animal of the species within cave_den_claim_m of the mouth), and the mouth not
# blocked, walled off or in a no-spawn zone. The first such mouth in the tile's order wins, so the choice does not hang on the roll.
func cave_den_spot(sp: String, def: Dictionary, p: Vector3, players: Array) -> Vector2:
	if not cave_den_mouths.is_valid():
		return Vector2(INF, INF)

	var reach: float = float(cfg.get("spawn_max_m", 250.0))
	var never: float = float(cfg.get("never_within_m", 60.0))
	var claim: float = float(cfg.get("cave_den_claim_m", 40.0))

	for mouth in cave_den_mouths.call(p.x, p.z, sp):
		var m: Vector2 = mouth

		if Vector2(p.x - m.x, p.z - m.y).length() > reach:
			continue

		var taken: bool = false

		for q in players:
			taken = taken or Vector2(q.x - m.x, q.z - m.y).length() < never

		for id in animals:
			var other: Dictionary = animals[id]

			if other["sp"] != sp:
				continue

			var home: Vector3 = other["den_path"][0] if other.has("den_path") else other.get("den", other["pos"])   # a bear ranging out from its den, or a fox deep in its cave, still holds it
			taken = taken or Vector2(other["pos"].x - m.x, other["pos"].z - m.y).length() <= claim or Vector2(home.x - m.x, home.z - m.y).length() <= claim

		if taken or no_spawn_at(m.x, m.y) or (blocked.is_valid() and bool(blocked.call(m.x, m.y))) or crosses_wall(m.x, m.y, m.x, m.y):
			continue

		if biome_weight(def, m.x, m.y) <= 0.0 or _habitat_score(def, m.x, m.y, p.y) < 0.0:
			continue   # the mouth must be ground the species lives on (a bear's forest by fresh water), as any spawn spot

		return m

	return Vector2(INF, INF)


# The first mouth of a cave the species dens in inside a world rectangle (a wolf pack's 2 km cell), Vector2(INF, INF) for none. The cell may cross a
# tile edge, so the tiles under its middle and corners are asked.
func cave_den_in(cell: Rect2, sp: String) -> Vector2:
	if not cave_den_mouths.is_valid():
		return Vector2(INF, INF)

	for at in [cell.get_center(), cell.position, cell.position + Vector2(cell.size.x, 0.0), cell.position + Vector2(0.0, cell.size.y), cell.end]:
		for mouth in cave_den_mouths.call(at.x, at.y, sp):
			if cell.has_point(mouth):
				return mouth

	return Vector2(INF, INF)


# Lair species (goblins, Dave 7 Nov 2026): a group of lair.group[0]..group[1] lives at a cave mouth near a player, beside a river (caves are
# only at river starts), and never in a cave that already has a bear in or near it (lair.avoid within lair.avoid_m). They are made whatever the
# hour: by day they sleep in the den, at night they range round the mouth (den.range_m). Each mouth holds one group at a time: the group's
# goblins carry the mouth's key ("lair"), so a group 100 m inside still holds its cave. The group is a herd, so when one bolts the others follow.
# With a den_life row and a cave path (lair_path; docs/design/goblin_den_life_design.md) the den is the den node in the cave and a group made by
# day is made there; without a path (a tile baked before it, or a cave whose den is not joined to the mouth) the den is the mouth, as before.
func _top_up_lair(sp: String, def: Dictionary, p: Vector3, players: Array) -> void:
	if not lair_mouths.is_valid():
		return

	var lair: Dictionary = def["lair"]
	var group: Array = lair.get("group", [2, 5])
	var range_m: float = float(lair.get("range_m", 200.0))
	var never: float = float(cfg.get("never_within_m", 60.0))

	for mouth in lair_mouths.call(p.x, p.z):
		var m: Vector2 = mouth

		if Vector2(p.x - m.x, p.z - m.y).length() > range_m:
			continue

		var taken: bool = false
		var key: String = "%d,%d" % [int(m.x), int(m.y)]
		var state: Dictionary = _lair_state.get(key, {"made": false, "empty_since": -1.0})
		var now_s: float = float(Time.get_ticks_msec()) / 1000.0
		var has_group: bool = false

		for gid in animals:
			has_group = has_group or (animals[gid]["sp"] == sp and (str(animals[gid].get("lair", "")) == key or Vector2(animals[gid]["pos"].x - m.x, animals[gid]["pos"].z - m.y).length() <= float(lair.get("claim_m", 40.0))))

		taken = has_group

		# Respawn (Dave 7 Nov 2026: a killed group "eventually" comes back, depending on patrols or buildings): a mouth that had a group and found it
		# gone waits lair.respawn_s before it makes another, and not at all while lair_guarded says a patrol or buildings hold the area.
		if has_group:
			state["empty_since"] = -1.0
		elif bool(state["made"]):
			if float(state["empty_since"]) < 0.0:
				state["empty_since"] = now_s

			taken = now_s - float(state["empty_since"]) < float(lair.get("respawn_s", 1800.0)) or (lair_guarded.is_valid() and bool(lair_guarded.call(m.x, m.y, float(lair.get("guard_m", 100.0)))))

		taken = taken or (raiders != null and raiders.holds(key))   # a roving goblin band's den (server_raiders.gd)
		_lair_state[key] = state
		var path: PackedVector3Array = lair_path.call(m.x, m.y) if lair_path.is_valid() and def.has("den_life") and not taken else PackedVector3Array()

		for q in players:
			taken = taken or Vector2(q.x - m.x, q.z - m.y).length() < never

			# A group made by day is made asleep in the den: never in front of a player who has walked in that far.
			taken = taken or (path.size() >= 2 and resting(def) and (q as Vector3).distance_to(path[path.size() - 1]) < never)

		for id in animals:
			var other: Dictionary = animals[id]
			var d: float = Vector2(other["pos"].x - m.x, other["pos"].z - m.y).length()
			taken = taken or (other["sp"] == sp and d <= float(lair.get("claim_m", 40.0)))
			taken = taken or ((lair.get("avoid", []) as Array).has(other["sp"]) and d <= float(lair.get("avoid_m", 120.0)))

		if taken or (blocked.is_valid() and bool(blocked.call(m.x, m.y))) or crosses_wall(m.x, m.y, m.x, m.y) or no_spawn_at(m.x, m.y):
			continue

		if path.size() >= 2 and resting(def) and no_spawn_at(path[path.size() - 1].x, path[path.size() - 1].z):
			continue   # made by day they would wake up in a den a player has built beside

		var members: int = clampi(rng.randi_range(int(group[0]), int(group[1])), 1, maxi(int(cfg.get("per_player_cap", 30)) - animals.size(), 1))   # luck-exempt: how many goblins in a group
		var spots: Array = []

		for _k in members:
			var spot: Vector2 = m + Vector2(rng.randf_range(-3.0, 3.0), rng.randf_range(-3.0, 3.0))   # luck-exempt: group spread

			if not no_spawn_at(spot.x, spot.y):
				spots.append(spot)

		if spots.is_empty():
			continue   # every spot fell inside a no-spawn zone: the mouth is not counted as made

		state["made"] = true
		state["empty_since"] = -1.0
		_lair_state[key] = state
		var hid: int = _next_herd
		_next_herd += 1
		_herds[hid] = []
		var den_at: Vector3 = Vector3.INF

		for at in spots:
			var id: int = spawn(sp, at.x, at.y)

			if id != 0:
				animals[id]["herd"] = hid
				animals[id]["lair"] = key
				den_at = animals[id]["pos"] if den_at == Vector3.INF else den_at   # one shared den: the first goblin's spot
				animals[id]["den"] = den_at
				animals[id]["home"] = den_at
				_herds[hid].append(id)

				if path.size() >= 2:
					animals[id]["cave_path"] = path
					animals[id]["den"] = path[path.size() - 1]   # the den in the cave; at night they range round the mouth (den_out)
					animals[id]["den_out"] = den_at

					if resting(def):
						goblins.place_in_den(animals[id])   # made by day: asleep in the den

		return   # one new group per top-up


# The period of the game day for a clock hour: "dusk" for the hours around sunrise (5 to 8) and sunset (18 to 21), "day" between, "night" otherwise.
static func period_of(hour: float) -> String:
	if hour >= 8.0 and hour < 18.0:
		return "day"

	if (hour >= 5.0 and hour < 8.0) or (hour >= 18.0 and hour < 21.0):
		return "dusk"

	return "night"


# Today's sunrise hour (6 without a sun); sunset is as far after noon as sunrise is before it.
func sunrise_hour() -> float:
	if not sunrise_now.is_valid():
		return 6.0

	var row: int = NO_ROW if is_nan(sun_z) else floori(sun_z / sun_row_m)

	if not _sun.has(row) or Time.get_ticks_msec() - int(_sun[row][0]) > 5000:
		_sun[row] = [Time.get_ticks_msec(), float(sunrise_now.call(NAN if row == NO_ROW else (float(row) + 0.5) * sun_row_m))]

	return float(_sun[row][1])


# An animal's period on the real sun (stage 2a, D-TRAP-3; docs/design/ANIMAL_ROUTINES_TRAILS_TRAPPING.md): dawn from an hour before
# sunrise to two after, dusk from sunset to three after, day between, night the rest. At the equinox (sunrise 6) these are period_of's
# fixed hours, so the "active" rows keep their meaning; in winter the deer's dusk comes at 17:00, in summer after 19:00. Bandits and
# companions keep period_of. (Sunrise stays between about 4 and 8 at any row a player lives on, so the windows never cross midnight.)
func period_now(hour: float) -> String:
	if not sunrise_now.is_valid():
		return period_of(hour)

	var rise: float = sunrise_hour()
	var fall: float = 24.0 - rise

	if hour >= rise + 2.0 and hour < fall:
		return "day"

	if (hour >= rise - 1.0 and hour < rise + 2.0) or (hour >= fall and hour < fall + 3.0):
		return "dusk"

	return "night"


# The chance (0..1) that a top-up may spawn this species now: the row's "active" value for the current period, 1 without a clock or a row.
func activity_chance(def: Dictionary) -> float:
	if not def.has("active") or not hour_now.is_valid():
		return clampf(weather_activity_x(def), 0.0, 1.0)

	return clampf(_active_value(def, float(hour_now.call())) * weather_activity_x(def), 0.0, 1.0)


# The same at a given game hour (a snare's time away, server_traps.gd check_away) and ground z (NAN: the starter row): the row's "active"
# value for that hour's period on that row's sun.
func activity_at(def: Dictionary, hour: float, z: float = NAN) -> float:
	if not def.has("active"):
		return clampf(weather_activity_x(def), 0.0, 1.0)

	var was: float = sun_z
	sun_z = z
	var out: float = clampf(_active_value(def, hour) * weather_activity_x(def), 0.0, 1.0)
	sun_z = was
	return out


# The species' "active" value at a game hour: its period's (day, dusk, night), and in the middle of the day (rest.midday_hours) its
# "midday" value where the row has one (ANIMAL_SCENARIOS gap 15: bears and the cats nap through midday, elk and the mountain grazers
# lie up in shade or on ledges).
func _active_value(def: Dictionary, hour: float) -> float:
	var row: Dictionary = def["active"]
	var period: String = fog_period(def, hour)

	if period == "day" and row.has("midday"):
		var span: Array = cfg.get("rest", {}).get("midday_hours", [11.0, 15.0])

		if hour >= float(span[0]) and hour < float(span[1]):
			return float(row["midday"]) * winter_x(def)

	return float(row.get(period, 1.0)) * winter_x(def)


# Winter (R-ANIMAL-WINTER, Dave 18 Dec 2026: bears sleep in their dens all winter, some birds are gone): a species row's "winter"
# {"away": "sleeps" or "migrates", "x": share} in the season where the animal is (_season_here). x 0: none about (its activity is 0, so
# it rests, a bear goes into its cave den, and the others leave out of sight); between 0 and 1: only that share of the usual number.
# 1 outside winter, without a row or without a clock.
# shortcut: by the calendar season only, not the air: a goose in a warm biome also leaves; revisit if a tester sees it.
func winter_x(def: Dictionary) -> float:
	if not def.has("winter") or _season_here() != "winter":
		return 1.0

	return clampf(float(def["winter"].get("x", 0.0)), 0.0, 1.0)


# Asleep for the winter in a cave den: kept there (not sent off for its hours) until spring, then it wakes starving.
func winter_sleeper(def: Dictionary) -> bool:
	return def.has("winter") and str(def["winter"].get("away", "")) == "sleeps"


# Resting (MikeW 2026-11-02, Dave's behaviour list): outside its active hours (its "active" chance for the period at or under rest.below)
# an animal beds down where it is: it does not wander, and a player gets closer (rest.spook_share of spook_m) before it wakes and runs.
# Before a storm (animals_in_weather_design.md 8) feeding animals skip their daytime rest.
func resting(def: Dictionary) -> bool:
	if _feeding_before_storm(def):
		return false

	return def.has("active") and hour_now.is_valid() and activity_chance(def) <= float(cfg.get("rest", {}).get("below", 0.1))


func _feeding_before_storm(def: Dictionary) -> bool:
	return _storm_ahead and _wx_on() and str(def.get("weather", "")) in ["bird", "small", "deer"] and hour_now.is_valid() and period_now(float(hour_now.call())) == "day"


# Lying down (docs/design/ANIMAL_RESTING.md, protocol 148): a resting animal lies; otherwise a standing grazer lies when its own fixed
# draw (from its id) is at or over its active chance now, so a deer herd by day (0.4) is about 60% bedded and 40% feeding, and at dusk
# (1.0) all are up. No new number: the "active" rows say how much of the time a species is up.
func lies_down(a: Dictionary, def: Dictionary) -> bool:
	if not def.has("active") or not hour_now.is_valid() or _feeding_before_storm(def):
		return false

	return resting(def) or fposmod(float(a["id"]) * 0.6180339, 1.0) >= activity_chance(def)


# The weight (0..1+) of the biome at a spot for this species: 1 without a "biomes" row or a lookup, 0 for a biome the row does not list.
func biome_weight(def: Dictionary, x: float, z: float) -> float:
	if not def.has("biomes") or not biome_at.is_valid():
		return 1.0

	return float((def["biomes"] as Dictionary).get(str(biome_at.call(x, z)), 0.0))


# Swimmers (a row's "water": {"swim": true, ...}; docs/design/ALLIGATOR_SWIMMING.md, Dave 8 Nov 2026): they cross and stay in water
# no other animal enters, riding the surface surface_sink_m low, and live on the bank within bank_m of fresh water.
func swims(def: Dictionary) -> bool:
	return def.get("water", null) is Dictionary and bool(def["water"].get("swim", false))


# A swimmer that never leaves the water but to fight (water.stays_in_water: the alligator; Dave 29 Nov 2026, R-ANIMAL-ALLIGATOR: "they never
# leave the water unless fighting with someone or something").
func stays_wet(def: Dictionary) -> bool:
	return swims(def) and bool(def["water"].get("stays_in_water", false))


# Where such a swimmer has its home: river water (not the sea) with the sea within water.mouth_m ("a spawn point in the river a little bit in
# from the ocean but not far"), and never within water.town_keep_m of the starter town's markers (never the spawn): the game does not want
# a new player dead.
func river_mouth(def: Dictionary, x: float, z: float) -> bool:
	var w: Dictionary = def["water"]

	if not water_level.is_valid() or not biome_at.is_valid() or is_nan(float(water_level.call(x, z))) or str(biome_at.call(x, z)) == "ocean":
		return false

	if town.x != INF and Vector2(x - town.x, z - town.y).length() < float(w.get("town_keep_m", 0.0)):
		return false

	return _water_near(x, z, float(w.get("mouth_m", 250.0)), true)


# A goal for such a swimmer that is in the water: the goal itself, else the same distance turned a little at a time either way, else its home.
func wet_goal(a: Dictionary, def: Dictionary, goal: Vector3) -> Vector3:
	if not stays_wet(def) or in_water(def, goal):
		return goal

	var off: Vector2 = Vector2(goal.x - a["pos"].x, goal.z - a["pos"].z)

	for k in range(1, 7):
		for side in [1.0, -1.0]:
			var turned: Vector2 = off.rotated(side * float(k) * PI / 6.0)
			var p: Vector3 = Vector3(a["pos"].x + turned.x, goal.y, a["pos"].z + turned.y)

			if in_water(def, p):
				return p

	return a["home"]


# The nearest animal of the swimmer's water.prey within water.hunt_m (0 for none): what comes into its water or to the edge of it. Never a
# player's companion, a bird in the air, one in its burrow or one in a fire's light.
func _prey_in_reach(a: Dictionary, def: Dictionary) -> int:
	var prey: Array = def["water"].get("prey", [])
	var best: int = 0
	var best_d: float = float(def["water"].get("hunt_m", 8.0))

	for id in animals:
		var o: Dictionary = animals[id]

		if not str(o["sp"]) in prey or int(o["state"]) == HIDDEN or o.has("companion_id") or o.has("fly"):
			continue

		var d: float = Vector2(o["pos"].x - a["pos"].x, o["pos"].z - a["pos"].z).length()

		if d < best_d and _fire_guard(o["pos"]) == Vector3.INF:
			best_d = d
			best = int(id)

	return best


# A swimmer in its water hunts (Dave 29 Nov 2026: "they will attack other animals in their territory for food"): one grazing (lying in wait)
# with prey in reach hisses (big game's warning) and lunges out at it, as big game takes on a dog (foe_dog): the bite is defend.prey_damage.
# True when it took one on.
func _hunt(a: Dictionary, def: Dictionary) -> bool:
	if big_game == null or int(a["state"]) != GRAZE or float(a.get("cool", 0.0)) > 0.0 or not def["water"].has("prey") or not in_water(def, a["pos"]):
		return false

	var prey: int = _prey_in_reach(a, def)

	if prey == 0 or not big_game.warn(a, animals[prey]["pos"], float(def.get("defend", {}).get("warn_s", 0.4)), true):
		return false

	a["foe_dog"] = prey
	return true


# Whether a spot is water a swimmer is in (a water surface there).
func in_water(_def: Dictionary, pos: Vector3) -> bool:
	return water_level.is_valid() and not is_nan(float(water_level.call(pos.x, pos.z)))


# The height a swimmer stands at: on water its surface less surface_sink_m, on land the ground.
func swim_height(def: Dictionary, x: float, z: float) -> float:
	var level: float = float(water_level.call(x, z)) if water_level.is_valid() else NAN

	var ground: float = float(ground_height.call(x, z)) if ground_height.is_valid() else NAN

	if not is_nan(level):
		# It sinks to surface_sink_m only where the water is that deep, so wading in from the bank is a smooth slope.
		var depth: float = level - ground if not is_nan(ground) else 99.0
		return level - minf(float(def["water"].get("surface_sink_m", 0.25)), maxf(depth, 0.0))

	return ground if not is_nan(ground) else 0.0


# Optional habitat keys from the guiding document (docs/design/GUIDING_DOCUMENT.md section 5, 7 Nov 2026) are accepted in a
# row's "habitat" and not used yet, so data can be written ahead of the terrain that answers them (R6): altitude_m [min, max],
# slope_deg [min, max], rock, water_kind, cave, canopy, sea_depth_m [min, max], sky, lair, season. A row with them spawns and
# scores exactly as one without (test_habitat_keys.gd).
const HABITAT_KEYS_LATER := ["altitude_m", "slope_deg", "rock", "water_kind", "cave", "canopy", "sea_depth_m", "sky", "lair", "season"]


# How well a spot suits a species: -1 when it cannot live there (too steep, a summit far above the player, at the water's edge),
# 1 for open ground, 2 under trees for a species that likes forest ("forest": true in its habitat).
func _habitat_score(def: Dictionary, x: float, z: float, player_y: float) -> float:
	var hab: Dictionary = def.get("habitat", {})

	if def.get("soar", {}).has("depth_m"):
		return 2.0 if sea_deep(def["soar"], x, z) and sea_deep(def["soar"], x + float(def["soar"].get("radius_m", 10.0)), z) else -1.0   # sea life: deep sea under it and along its circle's start

	if def.has("flock") and not bool(def["flock"].get("on_land", false)):
		var level: float = float(water_level.call(x, z)) if water_level.is_valid() else NAN
		if bool(def["flock"].get("fresh_only", false)) and biome_at.is_valid() and str(biome_at.call(x, z)) == "ocean":
			return -1.0   # ducks keep to rivers and lakes, not the open sea

		return 2.0 if not is_nan(level) and blocked.is_valid() and bool(blocked.call(x, z)) else -1.0   # open deep water only

	if stays_wet(def):
		return 2.0 if river_mouth(def, x, z) else -1.0   # the alligator: only in a river just in from the sea (Dave 29 Nov 2026)

	if swims(def):
		# A swimmer lives in fresh water and on the bank within water.bank_m of it (the beaver).
		var level_here: float = float(water_level.call(x, z)) if water_level.is_valid() else NAN

		if biome_at.is_valid() and str(biome_at.call(x, z)) == "ocean":
			return -1.0

		if not is_nan(level_here):
			return 2.0 if not bool(def["water"].get("lives_on_land", false)) else 1.0

		# lives_on_land (moose, goose): water is open to it, but on land its own habitat rules apply as before.
		if not bool(def["water"].get("lives_on_land", false)):
			return 1.0 if _fresh_near(x, z, float(def["water"].get("bank_m", 6.0))) else -1.0

	if hab.is_empty() or not ground_height.is_valid():
		return 1.0

	var h: float = float(ground_height.call(x, z))

	if is_nan(h) or h > player_y + float(hab.get("above_player_m", 250.0)):
		return -1.0

	var run: float = float(hab.get("slope_run_m", 6.0))
	var steepest: float = 0.0

	for d in [Vector2(run, 0.0), Vector2(-run, 0.0), Vector2(0.0, run), Vector2(0.0, -run)]:
		var other: float = float(ground_height.call(x + d.x, z + d.y))
		steepest = maxf(steepest, absf(other - h) / run if not is_nan(other) else 9.0)

	if steepest > float(hab.get("slope_max", 0.6)):
		return -1.0

	var edge: float = float(hab.get("water_edge_m", 0.0))

	if edge > 0.0 and blocked.is_valid():
		for d in [Vector2(edge, 0.0), Vector2(-edge, 0.0), Vector2(0.0, edge), Vector2(0.0, -edge)]:
			if bool(blocked.call(x + d.x, z + d.y)):
				return -1.0

	var near: float = float(hab.get("near_fresh_water_m", 0.0))

	if near > 0.0 and not _fresh_near(x, z, near):
		return -1.0   # a frog lives by a stream, pond or lake, never deep in a dry wood or on a sea shore

	var sea: float = float(hab.get("near_ocean_m", 0.0))

	if sea > 0.0 and biome_at.is_valid() and not _water_near(x, z, sea, true):
		return -1.0   # gulls and seals keep to the coast: a salt marsh or rocks by the sea, not one inland

	if bool(hab.get("forest", false)) and canopy.is_valid() and bool(canopy.call(Vector3(x, h, z))):
		return 2.0

	return 1.0


# Whether water lies within radius of a spot: the spot itself, then eight directions at half and full radius. ocean false: fresh
# water (a water surface that is not on ocean ground). ocean true: ocean ground.
# Whether perennial fresh water (a river or lake) is within `radius`. The baked distance (the water as the bake made it, the same for every
# server run) when the tile has it; otherwise the live water probe, which also sees ditches and puddles and nothing before the sim settles.
func _fresh_near(x: float, z: float, radius: float) -> bool:
	if fresh_water_m.is_valid():
		var d: float = float(fresh_water_m.call(x, z))

		if not is_nan(d):
			return d <= radius

	return not water_level.is_valid() or _water_near(x, z, radius, false)   # no water source at all (a test without water): no rule, as before


func _water_near(x: float, z: float, radius: float, ocean: bool) -> bool:
	for ring in [0.0, radius * 0.5, radius]:
		for i in (1 if ring == 0.0 else 8):
			var a: float = TAU * float(i) / 8.0
			var px: float = x + cos(a) * ring
			var pz: float = z + sin(a) * ring

			var is_ocean: bool = biome_at.is_valid() and str(biome_at.call(px, pz)) == "ocean"

			if ocean:
				if is_ocean:
					return true

				continue

			if is_nan(float(water_level.call(px, pz))) or is_ocean:
				continue

			return true

	return false


# A send pass (terrain_server _send_npcs, 20 times a second): the animals are filed into a PASS_CELL_M grid once, and each animal's row is
# built once, for the first player near it, then reused for every other player near it in the same pass. Load test 23 Nov 2026
# (docs/design/SERVER_SCALE.md): every player looked at every animal and built its row again, 69 ms a second at 64 players. Nothing moves
# an animal inside a pass. Outside a pass (tests, the spyglass readout) rows_near looks at every animal as before.
const PASS_CELL_M := 64.0
var _in_pass: bool = false
var _pass_rows: Dictionary = {}   # animal id -> its row, this pass
var _pass_grid: Dictionary = {}   # Vector2i cell -> [animal ids], this pass
var _pass_burrows: Dictionary = {}   # Vector2i cell -> [burrow positions], this pass (burrows_near: no walk of every animal per player)


func begin_send_pass() -> void:
	_in_pass = true
	_pass_rows = {}
	_pass_grid = {}
	_pass_burrows = {}

	for id in animals:
		var pos: Vector3 = animals[id]["pos"]
		var cell: Vector2i = Vector2i(floori(pos.x / PASS_CELL_M), floori(pos.z / PASS_CELL_M))

		if not _pass_grid.has(cell):
			_pass_grid[cell] = []

		_pass_grid[cell].append(id)
		var b: Vector3 = animals[id].get("burrow", Vector3.INF)

		if b != Vector3.INF:
			var b_cell: Vector2i = Vector2i(floori(b.x / PASS_CELL_M), floori(b.z / PASS_CELL_M))

			if not _pass_burrows.has(b_cell):
				_pass_burrows[b_cell] = []

			_pass_burrows[b_cell].append(b)


func end_send_pass() -> void:
	_in_pass = false
	_pass_rows = {}
	_pass_grid = {}
	_pass_burrows = {}


# The ids in the grid cells that touch the square round `point` of half-side `radius` (rows_near still checks each distance).
func _pass_ids_near(point: Vector3, radius: float) -> Array:
	var out: Array = []

	for cx in range(floori((point.x - radius) / PASS_CELL_M), floori((point.x + radius) / PASS_CELL_M) + 1):
		for cz in range(floori((point.z - radius) / PASS_CELL_M), floori((point.z + radius) / PASS_CELL_M) + 1):
			var ids: Variant = _pass_grid.get(Vector2i(cx, cz))

			if ids != null:
				out.append_array(ids)

	return out


# Rows [id, species number, position, heading radians, state] within send_radius_m of a point, nearest first, at most per_player_cap.
# An animal warning at, charging or recovering from a dog (states 10 to 12 with foe_dog, dog_companion_design.md 11) adds a sixth field:
# the dog's position, so the client looks at the dog and not the player (MikeW, 8 Nov 2026). Rows without it are unchanged.
# radius_m and cap above 0 replace send_radius_m and per_player_cap (an admin looking through the spyglass: "spyglass" in animals.json).
# Big game is sent further (Dave 26 Nov 2026, R-ANIMAL-SEEN-FAR: "Let's try 200 m."): a kind in animals.json "big_game" is sent out to
# big_game_send_m, every other kind to send_radius_m (120 m), so a hunter sees a herd across a field. A spyglass radius replaces
# send_radius_m and, where it is wider, big_game_send_m too. far_too false leaves out the big game past `radius` that is standing still
# (no plan: not moving, not just stopped): the server sends those every other time (terrain_server), and the client keeps a far body a
# batch left out (animal_view FAR_KEEP_MS). One on the move, or that has just stopped, is in every batch: at a row each 0.5 s a bolting
# deer was drawn over 1 m off in a third of the frames (test_animal_draw_replay on Lane B, 26 Nov 2026). The Lane B load test the same
# day measured +25% traffic a player at 16 bots with every far row in every batch; most far big game is grazing or lying.
func rows_near(point: Vector3, radius_m: float = -1.0, cap: int = -1, far_too: bool = true) -> Array:
	var radius: float = radius_m if radius_m > 0.0 else float(cfg.get("send_radius_m", 120.0))
	var far: float = maxf(radius, float(cfg.get("big_game_send_m", radius)))   # never less through a spyglass (tier 1 looks to 150 m)
	var now_ms: int = Time.get_ticks_msec()
	var big: Array = cfg.get("big_game", [])   # eight kinds: a short list
	var found: Array = []

	for id in (_pass_ids_near(point, far) if _in_pass else animals.keys()):
		if not animals.has(id):
			continue   # gone since the pass filed it

		var a: Dictionary = animals[id]
		var d: float = Vector2(a["pos"].x - point.x, a["pos"].z - point.z).length()

		if d <= (far if big.has(a["sp"]) else radius) and a["state"] != HIDDEN:
			if not far_too and d > radius and row_plan(a, now_ms) == null:
				continue   # far and standing: in the next batch (terrain_server sends far big game every other time)

			if _in_pass and _pass_rows.has(id):
				found.append([d, _pass_rows[id]])   # built once this send pass, for the first player near it (the same row for all)
				continue

			# Field 5 (protocol 147): the server milliseconds it was at this position: its step's time (tick), or now for a move made
			# elsewhere (the pack brain, a companion). The client draws each animal on these times, not on when the rows came (Dave 21 Nov
			# 2026 play test: "animals are still teleporting and not actually running"). Protocol 154 (Dave 23 Nov 2026, the real server):
			# a standing animal's row carries the send time, every send, so the client knows it stood until just before it moved. It used to
			# guess a stand from a gap in arrivals, and over the internet a lost batch looks the same: the animal stood, then jumped.
			if a.get("row_pos") != a["pos"]:
				a["row_pos"] = a["pos"]
				a["row_ms"] = int(a["moved_ms"]) if int(a.get("moved_ms", -1)) > int(a.get("row_ms", -1)) else Time.get_ticks_msec()
			elif not bool(a.get("moving", false)):
				a["row_ms"] = Time.get_ticks_msec()

			var row: Array = [id, a["num"], a["pos"], snappedf(a["heading"], 0.01), _wire_state(a), int(a["row_ms"])]

			if a.has("foe_dog") and int(a["state"]) >= 10 and int(a["state"]) <= 12 and animals.has(int(a["foe_dog"])):
				row.append(animals[int(a["foe_dog"])]["pos"])

			var planned: Variant = row_plan(a, Time.get_ticks_msec())   # before the health share, after a dog foe

			if planned != null:
				row.append(planned)

			if a.has("rider"):
				row.append(Vector2i(int(a["rider"]), 0))   # protocol 199: its rider's peer id (a Vector2i, the row's only one), before the saddle flag

			if bool(a.get("saddled", false)):
				row.append(true)   # protocol 194: a tame horse wearing a riding saddle (server_taming _ride_act): a bool, the row's only one, before the health share

			if a.has("size"):
				row.append(CarryRules.size_byte(float(a["size"])))   # protocol 208 (G10 slice 5): its size, one int 0..255, the row's only int after the fixed six; before the health share

			if a.has("hp_max") and float(a["hp"]) < float(a["hp_max"]):
				row.append(maxf(snappedf(float(a["hp"]) / maxf(float(a["hp_max"]), 0.01), 0.1), 0.1))   # hurt: its health share, always the last field and a float

			if _in_pass:
				_pass_rows[id] = row

			found.append([d, row])

	found.sort_custom(func(l, r): return l[0] < r[0])
	var rows: Array = []

	for f in found.slice(0, cap if cap > 0 else int(cfg.get("per_player_cap", 30))):
		rows.append(f[1])

	return rows


const HAIL_S := 2.0   # how long a talking dragon holds its first look (ALERT) at a player walking up: the client roars once


# A talking dragon's step (R-CREATURE-DRAGON-TALK): its NPC follows it (server_talkers.seen), and on the ground and awake with a player within
# greet_m it stands and looks at them. True when that decided this step.
func _talker_step(a: Dictionary, def: Dictionary, near_d: float, near_p: Vector3, dt: float = 0.0) -> bool:
	var napping: bool = _wire_state_now(a) == LIE
	var greet_m: float = float(def["talker"].get("greet_m", 25.0))

	if near_d > greet_m * 1.5:
		a.erase("hailed")   # the player walked well away: the next walk-up is hailed again

	if a["state"] == ALERT and a.has("hail_s"):   # its hail (below): it holds its head up for a moment, then stands as before
		a["hail_s"] = float(a["hail_s"]) - dt

		if float(a["hail_s"]) <= 0.0:
			a.erase("hail_s")
			a["state"] = GRAZE

		return true

	if talkers != null:
		talkers.seen(def["talker"], a["pos"], napping, a.has("fly"))

	if napping and near_d <= float(def["talker"].get("greet_m", 25.0)):
		a["timer"] = maxf(float(a.get("timer", 0.0)), 1.0)   # a player beside it: it naps on where it lies (never flickers up and down while you talk)
		return true

	if napping or a.has("fly") or not (a["state"] == GRAZE or a["state"] == HOP) or near_d > float(def["talker"].get("greet_m", 25.0)):
		return false

	a["state"] = GRAZE   # it stops where it is
	a["heading"] = atan2(near_p.z - a["pos"].z, near_p.x - a["pos"].x)   # it turns to look at you

	if not a.has("hailed"):   # Dave 12 Dec 2026, "he should be using his voice": the first look at a player walking up is an ALERT, so the client roars (creature_sounds ALARM_KINDS)
		a["hailed"] = true
		a["state"] = ALERT
		a["hail_s"] = HAIL_S

	return true


# The state an animal is sent with: GRAZE shows as DRINK at its drinking place, HUNCH standing out the rain.
func _wire_state(a: Dictionary) -> int:
	var was: float = sun_z
	var here_was: Vector3 = _here
	sun_z = float(a["pos"].z)   # sent (rows_near, the spyglass) outside the tick: its lying goes by its own row's sun, as its step does
	_here = a["pos"]            # and by its own row's season (winter_x)
	var out: int = _wire_state_now(a)
	sun_z = was
	_here = here_was
	return out


func _wire_state_now(a: Dictionary) -> int:
	if a.has("rider"):
		return HUNCH if bool(a.get("blown", false)) and Time.get_ticks_msec() - int(a.get("moved_ms", 0)) > 500 else GRAZE   # under its rider: never lying down (G1 riding); blown and standing, head low (G1 riding 2)
	if a["state"] == GRAZE and bool(a.get("drinking", false)):
		return DRINK

	if a["state"] == GRAZE and (a.has("bedded") or a.has("hiding")):
		return LIE   # a hurt animal lying up (gap 8), a hider's young lying still while its mother is away (gap 12)

	if a["state"] == GRAZE and (bool(a.get("hunch", false)) or bool(a.get("sheltered", false))):
		return HUNCH

	# Bedded down (lies_down: out of its hours, or its share of the herd at rest), an animal is drawn lying, not grazing (Dave 21 Nov 2026: "relaxing" first among the
	# situations; protocol 148). Birds and flocks stay as they are: they perch or float.
	if a["state"] == GRAZE and not a.has("fly") and not bool(a.get("perched", false)) and not a.has("companion_id"):
		var def: Dictionary = species_def(str(a["sp"]))

		if not def.has("flock") and (not def.has("flight") or bool(def.get("lies", false))) and lies_down(a, def):   # lies: a flier that sleeps on the ground (the dragons)
			return LIE

	return int(a["state"])


# What the admin spyglass shows of one animal (Dave 9 Nov 2026, docs/design/spyglass_design.md): {} when it is gone or in its burrow.
func info_of(id: int) -> Dictionary:
	if not animals.has(id) or animals[id]["state"] == HIDDEN:
		return {}

	var a: Dictionary = animals[id]
	var def: Dictionary = species_def(str(a["sp"]))
	var out: Dictionary = {"name": str(def.get("name", a["sp"])), "young": is_young(int(a["num"])), "hp": snappedf(float(a["hp"]), 0.1),
		"hp_max": snappedf(float(a.get("hp_max", a["hp"])), 0.1), "state": _wire_state(a), "group": int(a.get("pack", a.get("herd", 0))), "pack": a.has("pack")}

	if a.has("level"):
		out["level"] = int(a["level"])

	if a.has("temper"):
		out["temper"] = str(a["temper"])

	return out


func _bolt(a: Dictionary, from: Vector3, def: Dictionary) -> void:
	a.erase("come_in")   # scared off, it does not walk back in to the player it ran from
	a.erase("startle")   # whatever sent it off (the stare's end, an alarm, a wound), the stare is over
	a.erase("bay")
	a.erase("cornered")   # running again: it has a way out
	a.erase("bedded")   # pushed from its bed it runs on (gap 8)

	if def.has("flight") and flight != null:
		flight.take_off(a, from)   # a bird with a flight row flies instead of running (bird_flight_server_design.md)
		return

	var away: Vector2 = Vector2(a["pos"].x - from.x, a["pos"].z - from.z).normalized()

	if away == Vector2.ZERO:
		away = Vector2.from_angle(a["heading"])

	# Herd groups (HERD_GROUPS.md): the herd scatters, each member breaking up to groups.scatter_deg either side of straight away.
	if a["herd"] != 0 and _groups_on():
		var slot: int = (_herds.get(a["herd"], []) as Array).find(a["id"])

		if slot > 0:
			var side: float = 1.0 if slot % 2 == 1 else -1.0
			away = away.rotated(side * deg_to_rad(float(cfg["groups"].get("scatter_deg", 25.0))) * minf(ceilf(float(slot) / 2.0) / 2.0, 1.0))

	a["state"] = FLEE
	a["burst"] = 0.0
	a["alert"] = 0.0
	a.erase("chased_s")   # a new flight: a chase that ran it down starts counting again (_run_down)
	a.erase("trip")
	a.erase("lured")
	a.erase("hunch")
	a.erase("sheltered")
	_flee_target(a, from, away, def)


# Where a fleeing animal runs next: on its zig-zag away from `from`, or, when that leg is blocked on the way (water, a cliff), the clear
# way nearest to away from it that does not pass the threat (_open_way): Steering only turns up to a right angle off a target, so a flight
# line across water had it step to and fro along the bank on the spot (Dave 24 Nov 2026: "this deer seems stuck he just spins in circles
# not able to run away ... until I hit him then he ran"). With no way at all it stands at bay (BAY_S), facing it; a goblin or bandit
# (give_way player, a person with its own step) keeps its line. `open`: straight to the clear way (a flight going round in circles).
func _flee_target(a: Dictionary, from: Vector3, away: Vector2, def: Dictionary, open: bool = false) -> void:
	var leg: Vector3 = _zig(away, def) * float(def.get("zig_leg_m", float(def.get("flee_run_m", 25.0))))
	var moves: Array = _walk_moves(a, def)
	a["flee_mark"] = a["pos"]
	a["flee_path"] = 0.0
	var person: bool = str(def.get("defend", {}).get("give_way", "")) == "player"
	# A dug hole or a fill: the walker climbs and drops more there (walk_step's ground_step), so it is not seen as walled in.
	var edited: bool = ground_edited.is_valid() and bool(ground_edited.call(a["pos"].x, a["pos"].z))
	var gs: Dictionary = cfg.get("ground_step", {})
	var climb_m: float = float(gs.get("climb_m", 1.0)) if edited else 0.0
	var drop_m: float = minf(float(gs.get("drop_m", 1.0)), climb_m) if edited else 0.0

	if person or (not open and _clear_m(a["pos"], Vector2(leg.x, leg.z).normalized(), leg.length(), moves[0], moves[1], crossing, climb_m, drop_m) >= leg.length() - 0.01):
		a["target"] = a["pos"] + leg
	else:
		var way: Vector3 = _open_way(a["pos"], from, away, moves[0], moves[1], crossing, climb_m, drop_m)

		if way == Vector3.INF:
			_to_burrow(a, away, def)

			if bool(a.get("to_burrow", false)):
				return   # a rabbit with its burrow at hand dives in

			# Trapped with the threat close, an animal that fights when trapped (trapped_fights: the bears) warns and comes at it instead
			# (Dave 25 Nov 2026: a bear "should have run away unless it was starving or trapped").
			var trap: Dictionary = def.get("defend", {})

			# Any animal that may fight does too (Dave 22 Dec 2026: backed into a corner it turns aggressive, a torch or not). The corner is
			# measured to the nearest player (`from` can be a fire). Hob's horses never turn on anyone.
			var fights: bool = bool(trap.get("trapped_fights", false))
			var foe: Dictionary = big_game._nearest(a["pos"]) if not trap.is_empty() and not a.has("hob") else {}

			if foe.is_empty() and fights and not a.has("hob"):
				foe = {"pos": from}   # no player list (tests, a tool): a bear still turns on what it fled, as before

			if not foe.is_empty() and (fights or may_attack(a)) and Vector2(foe["pos"].x - a["pos"].x, foe["pos"].z - a["pos"].z).length() <= float(trap.get("corner_m", 7.0)) and big_game.cornered(a, func(): return big_game.warn(a, foe["pos"], float(trap.get("corner_warn_s", 1.2)), fights)):
				return

			# Any other kind with nowhere to go and the player on it lashes out once to get free, then runs (gap 3: a cornered deer strikes
			# with its fore hooves, a kangaroo kicks); one that may fight warns first, as it always has. Cornered: a torch does not stop it.
			if not trap.is_empty() and not a.has("hob") and big_game.cornered(a, func(): return big_game.break_away(a, from)):
				return

			a["state"] = ALERT   # cornered: it stands at bay facing the threat, not spinning (_at_bay), then tries again
			a["alert"] = BAY_S
			a["bay"] = true
			a["target"] = a["pos"]
			a["heading"] = atan2(from.z - a["pos"].z, from.x - a["pos"].x)
			return

		a["target"] = way

	a["target"] = wet_goal(a, def, a["target"])   # the alligator flees through the water, never up the bank
	_to_burrow(a, away, def)


# How far a walker gets in a straight line from `pos` along `dir` (flat, unit), up to `max_m`, in metre steps: to just before ground it may
# not enter (`blocked`), a wall (`cross`, as Steering's), no ground, or a rise or a drop steeper than Steering's (or than climb_m and
# drop_m, on dug ground).
static func _clear_m(pos: Vector3, dir: Vector2, max_m: float, ground: Callable, blocked_at: Callable, cross: Callable = Callable(), climb_m: float = 0.0, drop_m: float = 0.0) -> float:
	var y: float = pos.y
	var got: float = 0.0

	while got < max_m - 0.001:
		var step: float = minf(1.0, max_m - got)
		var x: float = pos.x + dir.x * (got + step)
		var z: float = pos.z + dir.y * (got + step)

		if blocked_at.is_valid() and bool(blocked_at.call(x, z)):
			break

		if cross.is_valid() and bool(cross.call(pos.x + dir.x * got, pos.z + dir.y * got, x, z)):
			break

		var ny: float = float(ground.call(x, z)) if ground.is_valid() else y

		if is_nan(ny) or ny - y > maxf(Steering.MAX_SLOPE * step + 0.05, climb_m) or y - ny > maxf(Steering.MAX_SLOPE * step + 0.05, drop_m):
			break

		y = ny
		got += step

	return got


# The way out for an animal at `pos` fleeing `from` (`away`, flat, unit): of sixteen headings, the one nearest to away with a clear run of
# OPEN_MIN_M at least (looked along to OPEN_MAX_M) that does not take it toward `from` and within OPEN_PASS_M of it; its end (as far as
# it is clear). Vector3.INF when there is none.
static func _open_way(pos: Vector3, from: Vector3, away: Vector2, ground: Callable, blocked_at: Callable, cross: Callable = Callable(), climb_m: float = 0.0, drop_m: float = 0.0) -> Vector3:
	var rel: Vector2 = Vector2(from.x - pos.x, from.z - pos.z)

	for k in 16:   # straight away first, then a sixteenth of a turn more each side: the first clear one is the nearest to away
		var dir: Vector2 = away.rotated(TAU / 16.0 * floorf(float(k + 1) * 0.5) * (1.0 if k % 2 == 1 else -1.0))
		var run: float = _clear_m(pos, dir, OPEN_MAX_M, ground, blocked_at, cross, climb_m, drop_m)

		if run < OPEN_MIN_M:
			continue

		var along: float = clampf(rel.dot(dir), 0.0, run)

		if along > 0.0 and (rel - dir * along).length() < OPEN_PASS_M:
			continue   # toward the threat and past its reach: not a way out

		return Vector3(pos.x + dir.x * run, pos.y, pos.z + dir.y * run)

	return Vector3.INF


# A walker's ground and what blocks it, as its own step reads them: on ice (deer and boar keep off it), a swimmer on the water.
func _walk_moves(a: Dictionary, def: Dictionary) -> Array:
	var ground_for: Callable = ground_height
	var blocked_for: Callable = blocked

	if ice_on():   # animals on ice (animals_on_ice_server.md): deer and boar keep off it, wolves cross a sheet that bears
		var moves: Array = ice_moves(def, str(a["sp"]))
		ground_for = moves[0]
		blocked_for = moves[1]

	if swims(def):
		# A swimmer goes into deep water (nothing blocks it) and rides the surface there.
		ground_for = func(x: float, z: float) -> float: return swim_height(def, x, z)
		blocked_for = Callable()

	if a.has("coop") and floor_top.is_valid():   # a coop's or cage's animal walks on the floor it stands on (Dave 18 Dec 2026), not the ground under it
		ground_for = _on_floors(a, ground_for)

	return [ground_for, blocked_for]


const FLOOR_REACH_M := 2.0   # a building floor this far over an animal's feet is under it: a foundation's top (solid to the ground) is stood on, or met as a step too high


# `base` (x, z) -> height, with building floors (Dave 18 Dec 2026, playing: "the animals in the chicken coop are not respecting the physics of the
# foundation. they are walking on the ground below it"). Animals walk on the ground's height alone; a pen's animals (coop set) now take the
# highest floor top over (x, z) up to FLOOR_REACH_M above their feet: on a foundation they walk its top, step up on and down off its edge (0.3 m
# passes Steering's step check; a taller one does not), and never walk the ground under it. The storey above (4 m) is past the reach.
func _on_floors(a: Dictionary, base: Callable) -> Callable:
	return func(x: float, z: float) -> float:
		var h: float = float(base.call(x, z)) if base.is_valid() else NAN
		var feet: float = float(a["pos"].y) if is_nan(h) else maxf(float(a["pos"].y), h)
		var top: float = float(floor_top.call(Vector3(x, feet + FLOOR_REACH_M, z)))
		return top if not is_nan(top) and (is_nan(h) or top > h) else h


# The height an animal stands at (x, z): the ground, or for a pen's animal the building floor there (_on_floors).
func stand_height(a: Dictionary, x: float, z: float) -> float:
	var ground: Callable = _on_floors(a, ground_height) if a.has("coop") and floor_top.is_valid() else ground_height
	return float(ground.call(x, z)) if ground.is_valid() else NAN


# A cornered animal at bay (_flee_target): it stands facing `seen_p` for BAY_S, then may run again. True while it stands.
func _at_bay(a: Dictionary, seen_p: Vector3, dt: float) -> bool:
	if not bool(a.get("bay", false)):
		return false

	if int(a["state"]) != ALERT:
		a.erase("bay")
		return false

	a["alert"] -= dt

	if a["alert"] > 0.0:
		if seen_p != Vector3.INF:
			a["heading"] = atan2(seen_p.z - a["pos"].z, seen_p.x - a["pos"].x)

		return true

	a.erase("bay")
	return false


# A rabbit with its burrow in reach and away from the threat runs for it and goes to ground there.
func _to_burrow(a: Dictionary, away: Vector2, def: Dictionary) -> void:
	a["to_burrow"] = false

	if a["burrow"] == Vector3.INF:
		return

	var to_b: Vector2 = Vector2(a["burrow"].x - a["pos"].x, a["burrow"].z - a["pos"].z)

	if to_b.length() <= float(def.get("burrow_m", 0.0)) and (to_b.length() < 2.0 or to_b.normalized().dot(away) > 0.0):
		a["target"] = a["burrow"]
		a["to_burrow"] = true


# How much each player rustles the undergrowth, sampled every senses.noise_sample_s (player positions arrive at the network rate, so
# not per frame). Only a little (Dave 5 Nov 2026: legs brushing the bushes, not a lot, and it never means the animal hears you
# outright): a player moving through bushes, ferns or tall grass (undergrowth) is sensed 1 + brush_noise_per_ms x speed farther,
# so about 13 percent walking (3.2 m/s, the walk since 10 Nov 2026; 6 percent at the old 1.4) and 36 percent running flat out (9 m/s); crouched, brush_crouch_share of
# that. The hunting skill quietens it: the extra is divided by the square of the stalk factor (1.0 for a beginner, about 1.5 at
# hunting 100, so a master makes under half the noise). A change in the player count resets the sample (the order may have changed).
func _sample_noise(players: Array, delta: float) -> void:
	var sen: Dictionary = cfg.get("senses", {})
	_noise_acc += delta

	if _noise_acc < float(sen.get("noise_sample_s", 0.25)) and _noise_from.size() == players.size():
		return   # (a first sample, or a change in the player count, is taken at once: their Stealth and cover from the first tick)

	var stances: Array = player_stances.call() if player_stances.is_valid() else []
	var stalk: Array = player_stalk.call() if player_stalk.is_valid() else []
	var loud: Array = player_loud.call() if player_loud.is_valid() else []
	var levels: Array = player_stealth.call() if player_stealth.is_valid() else []
	var moving: Array = []
	_lit = player_lit.call() if player_lit.is_valid() else []
	var stealth_now: Array = []
	var hides: Array = []
	var brush: Array = []
	var fresh: Array = []
	var heard: Array = []
	var vel: Array = []

	for pi in players.size():
		var noise: float = 1.0
		var moved: Vector2 = Vector2.ZERO
		var sneak: float = clampf((float(levels[pi]) - 1.0) / 99.0, 0.0, 1.0) if pi < levels.size() else 0.0
		stealth_now.append(sneak)
		hides.append(player_cover.call(players[pi]) if player_cover.is_valid() else [])
		var in_brush: bool = undergrowth.is_valid() and bool(undergrowth.call(players[pi]))
		brush.append(in_brush)

		if players.size() == _noise_from.size():
			var was0: Vector3 = _noise_from[pi]
			moved = Vector2(players[pi].x - was0.x, players[pi].z - was0.z) / _noise_acc

		vel.append(moved)
		moving.append(moved.length() >= float(sen.get("brush_moving_ms", 0.5)))

		# A running player is seen and heard from farther off (run_ms, run_x; Dave 19 Nov 2026: animals did not react to him running past); walking is 3.2 m/s.
		# Two samples running, so two position updates landing in one sample never make a walk count as a run.
		var before: float = (_player_vel[pi] as Vector2).length() if pi < _player_vel.size() else 0.0

		if minf(moved.length(), before) >= float(sen.get("run_ms", 5.0)):
			noise *= float(sen.get("run_x", 1.5))

		if players.size() == _noise_from.size() and undergrowth.is_valid():
			var speed: float = moved.length()

			if speed >= float(sen.get("brush_moving_ms", 0.5)) and in_brush:
				var extra: float = float(sen.get("brush_noise_per_ms", 0.04)) * minf(speed, 12.0)
				var skill: float = maxf(float(stalk[pi]) if pi < stalk.size() else 1.0, 1.0)

				if pi < stances.size() and int(stances[pi]) == 1:
					extra *= float(sen.get("brush_crouch_share", 0.5))
				elif pi < stances.size() and int(stances[pi]) >= 3:
					extra *= float(sen.get("brush_crawl_share", 0.25))   # crawling (Dave, QA #10, 25 Nov 2026)

				noise *= 1.0 + extra / (skill * skill) * lerpf(1.0, float(sen.get("stealth_quiet", 0.5)), sneak)   # Stealth quietens it too

		fresh.append(noise)
		heard.append(heard_x(str(loud[pi])) if pi < loud.size() else 0.0)

	_noisy = fresh
	_heard = heard
	_stealth = stealth_now
	_gear = player_gear.call() if player_gear.is_valid() else []
	_moving = moving
	_hides = hides
	_in_brush = brush
	_player_vel = vel
	_noise_from = players.duplicate()
	_noise_acc = 0.0


# The ground velocity (x, z, m/s) of the player standing nearest a point, from the last noise sample (Vector2.ZERO when unknown): big game
# reads it during a warning, because a player who runs away is chased (docs/design/bear_threat_design.md).
func player_velocity_at(p: Vector3) -> Vector2:
	var best: Vector2 = Vector2.ZERO
	var best_d: float = INF

	for pi in mini(_noise_from.size(), _player_vel.size()):
		var d: float = Vector2(_noise_from[pi].x - p.x, _noise_from[pi].z - p.z).length()

		if d < best_d:
			best_d = d
			best = _player_vel[pi]

	return best if best_d <= float(cfg.get("senses", {}).get("velocity_match_m", 4.0)) else Vector2.ZERO


# The index (player_positions order) of the player standing at p as of the last noise sample, -1 when none is within velocity_match_m:
# the wolves' pack brain reads players by peer, not by index, and asks this for their Stealth and cover (_sense_factor).
func player_index_at(p: Vector3) -> int:
	var best: int = -1
	var best_d: float = float(cfg.get("senses", {}).get("velocity_match_m", 4.0))

	for pi in _noise_from.size():
		var d: float = Vector2(_noise_from[pi].x - p.x, _noise_from[pi].z - p.z).length()

		if d <= best_d:
			best_d = d
			best = pi

	return best


# How far a loud action named `name` carries to animals (senses.action_heard_x; server_action_cues LOUD_RANK names), 0.0 for "" or a quiet one.
func heard_x(name: String) -> float:
	return float(cfg.get("senses", {}).get("action_heard_x", {}).get(name, 0.0))


# How much farther or nearer a player seems to an animal: downwind of the player it smells them from farther off, upwind it does
# not; a crouching or lying player is harder to see; with the ground in the way only scent and sound are left. A player rustling
# through undergrowth (noise, _sample_noise: a little, more the faster they go, less the better a hunter) is sensed a little farther
# off. It is added last, so it also carries where the animal can't see the player. A loud action (heard: a blow, a cry, craft work;
# senses.action_heard_x, _sample_noise) carries that far whatever the stance and cover: a crouching woodcutter in the trees is still heard.
# Stealth (Dave 3 Dec 2026, docs/design/STEALTH.md; pi is the player's index, -1 for none): eyes need the animal looking that way and a
# clear view (_seen_share: facing, trunks, boulders, walls, brush); the player's Stealth makes crouching and crawling work better
# (stealth_crouch_factor, stealth_lie_factor at 100), makes them quieter by ear and nose (stealth_quiet) and lets a crouching or
# crawling one come closer before cover stops helping (stealth_close_share of always_notice_m).
func _sense_factor(a: Dictionary, def: Dictionary, p: Vector3, d: float, stance: int, noise: float = 1.0, heard: float = 0.0, pi: int = -1) -> float:
	var sen: Dictionary = cfg.get("senses", {})
	var f: float = 1.0
	var sneak: float = float(_stealth[pi]) if pi >= 0 and pi < _stealth.size() else 0.0

	# Stances 4 and 5 are lying on a covered rough bed and lying in a closed room (server_items.peer_stances, bed.json): lying, and harder to sense.
	if stance >= 4:
		f *= float(sen.get("bed_mult", 0.7)) if stance == 4 else float(sen.get("hidden_mult", 0.05))
		stance = 3

	if _wind_s > 0.0 and d > 0.01:
		var to_animal: Vector2 = Vector2(a["pos"].x - p.x, a["pos"].z - p.z) / d
		var along: float = _wind_s * to_animal.dot(_wind_dir)   # 1 straight downwind of the player in a full wind, -1 straight upwind
		# Downwind it smells the player from farther off; upwind it loses only the scent, not its eyes and ears, so it shrinks less (scent_loss, Dave 19 Nov 2026).
		f *= maxf(1.0 + float(sen.get("scent_gain", 0.5)) * along if along >= 0.0 else 1.0 + float(sen.get("scent_loss", 0.25)) * along, 0.5)   # times the bed's, never in place of it

	if stance == 1:
		f *= lerpf(float(sen.get("crouch_factor", 0.6)), float(sen.get("stealth_crouch_factor", sen.get("crouch_factor", 0.6))), sneak)
	elif stance == 3:
		f *= lerpf(float(sen.get("lie_factor", 0.5)), float(sen.get("stealth_lie_factor", sen.get("lie_factor", 0.5))), sneak)
	elif stance == 2:
		f *= float(sen.get("sit_factor", 0.8))

	var close_m: float = float(sen.get("always_notice_m", 8.0))
	var sight: float = 1.0   # close by it has the player whole

	if stance == 1 or stance == 3:
		close_m *= lerpf(1.0, float(sen.get("stealth_close_share", 1.0)), sneak)

	if d > close_m:
		var eye_m: float = float(sen.get("lie_eye_m", 0.6)) if stance == 3 else (float(sen.get("low_eye_m", 1.0)) if stance == 1 else STAND_EYE_M)
		sight = _seen_share(a, def, p, d, stance, eye_m, pi) if pi >= 0 else _sight(a, def, p, d, eye_m)   # a dog is barked, smelt and seen as before

		if sight != 1.0:   # over 1: a torch bearer at night is seen from farther than by day (eyes_in_light)
			f *= lerpf(float(sen.get("blind_factor", 0.35)) * lerpf(1.0, float(sen.get("stealth_quiet", 1.0)), sneak), 1.0, sight)

	return maxf(f * noise * _gear_factor(a, stance, sight, pi), heard)


# What the player's worn clothes do to how far off they are sensed (Dave 5 Dec 2026, R-CLOTH-STEALTH-GEAR; GearStealth.factor): hidden, the
# loudest piece's noise for their stance; seen, its look or its noise, whichever carries farther; people (stealth.people_kinds) read the look
# by day or night. 1.0 for a dog, an unknown player or no gear rows.
func _gear_factor(a: Dictionary, stance: int, sight: float, pi: int) -> float:
	if pi < 0 or pi >= _gear.size():
		return 1.0

	if _gear_cfg.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/clothing.json"))
		_gear_cfg = (parsed as Dictionary).get("stealth", {"cap": [1.0, 1.0]}) if typeof(parsed) == TYPE_DICTIONARY else {"cap": [1.0, 1.0]}

	var people: bool = str(a.get("sp", "")) in _gear_cfg.get("people_kinds", [])
	var period: String = period_of(float(hour_now.call())) if people and hour_now.is_valid() else "day"
	var moving: bool = pi < _moving.size() and bool(_moving[pi])
	return GearStealth.factor(_gear[pi], stance, moving, people, period, sight, _gear_cfg)


# How much of the player an animal's eyes have, 0 to 1 (Dave 3 Dec 2026: "they have to look toward you and you need to be visible ...
# if you are behind a big rock or a tree or anything that hides you there is no way they can see you. it has to use common sense"):
# 0 when a calm or staring animal faces away (outside its view_deg, the species row's or senses.view_deg), when a
# tree trunk, a boulder taller than the sight line or a wall stands between, or when it is ground in the way (_sight). A crouching
# player in undergrowth is brush_hide_crouch as visible, a crawling or lying one brush_hide_lie. Only for a calm or staring animal: one
# fleeing, warning or fighting keeps the eyes it had (ground and crowns), so a chase or a fight is not changed by it; for senses.wary_s
# after a flight it looks all round (a chased animal keeps an eye behind it). Only for players: a dog, a stalking pack or anything
# else passed with no player index is sensed as before (_sense_factor).
func _seen_share(a: Dictionary, def: Dictionary, p: Vector3, d: float, stance: int, eye_m: float, pi: int) -> float:
	var sen: Dictionary = cfg.get("senses", {})
	var to_p: Vector2 = Vector2(p.x - a["pos"].x, p.z - a["pos"].z)
	var state: int = int(a.get("state", GRAZE))

	if not (state in [GRAZE, HOP, ALERT]):
		return _sight(a, def, p, d, eye_m)   # fleeing, warning or fighting: it keeps the eyes it had (ground and crowns only)

	if d > 0.01 and not a.has("pack") and float(a.get("wary", 0.0)) <= 0.0:   # a staring animal turned to the player when it noticed them; a bandit on watch faces the road; a wolf pack watches all round as one
		var bird: bool = def.has("flock") or def.has("flight")   # eyes on the sides of the head: nearly all round
		var half: float = deg_to_rad(float(def.get("view_deg", sen.get("bird_view_deg" if bird else "view_deg", 360.0)))) * 0.5

		if half < PI and absf(angle_difference(float(a.get("heading", to_p.angle())), to_p.angle())) > half:
			return 0.0

	var eye_a: float = a["pos"].y + float(def.get("eye_m", 0.5))
	var eye_p: float = p.y + eye_m

	if pi >= 0 and pi < _hides.size() and d > 0.01:
		for row in _hides[pi]:
			var c: Vector2 = Vector2(float(row[0]) - a["pos"].x, float(row[1]) - a["pos"].z)
			var t: float = clampf(c.dot(to_p) / (d * d), 0.0, 1.0)

			if t <= 0.0 or t >= 1.0 or (c - to_p * t).length() > float(row[2]) or c.length() <= float(row[2]):
				continue   # beside the line, behind the player, or the animal itself stands by it

			if float(row[3]) > lerpf(eye_a, eye_p, t):
				return 0.0   # the trunk or the rock stands over the sight line where it crosses

	if walls.is_valid() and d > 1.0:
		var back: Vector2 = -to_p / d   # from the player toward the animal: a wall within hide_reach_m of the player hides them
		var reach: float = minf(float(sen.get("hide_reach_m", 6.0)), d - 0.5)
		var from: Vector2 = Vector2(p.x, p.z) + back * 0.8   # not the floor or the foundation they stand on

		if reach > 0.8 and bool(walls.call(from.x, from.y, p.x + back.x * reach, p.z + back.y * reach, 0.0)):
			return 0.0

	var sight: float = _sight(a, def, p, d, eye_m)

	if pi >= 0 and pi < _in_brush.size() and bool(_in_brush[pi]):
		if stance == 1:
			sight *= float(sen.get("brush_hide_crouch", 1.0))
		elif stance == 3:
			sight *= float(sen.get("brush_hide_lie", 1.0))

	return sight * eyes_in_light(str(a.get("sp", "")), pi)


# How well this kind of animal's eyes see the player at index pi in the light now, 0 and up (Dave 5 Dec 2026, R-ANIMAL-EYES-LIGHT: "animals
# are all different some see better in the day and some better at night"; "using a torch makes you very visible"):
# senses.eyes.kinds[the species' kind][day, dusk or night] on the sun of the animal's row (period_now; dusk covers dawn too), 1 without a
# clock or a table. A player carrying a burning torch or lantern (player_lit) is seen at least senses.eyes.carried_light[period] out of the
# day: over 1 at night, seen from farther than by day. Starting numbers, docs/design/ANIMAL_EYESIGHT.md.
func eyes_in_light(sp: String, pi: int = -1) -> float:
	var eyes: Dictionary = cfg.get("senses", {}).get("eyes", {})

	if eyes.is_empty() or not hour_now.is_valid():
		return 1.0

	var row: Dictionary = eyes.get("kinds", {}).get(str(eyes.get("species", {}).get(sp, eyes.get("default_kind", ""))), {})
	var period: String = period_now(float(hour_now.call()))
	var value: float = maxf(float(row.get(period, 1.0)), 0.0)

	if pi >= 0 and pi < _lit.size() and bool(_lit[pi]):
		value = maxf(value, float(eyes.get("carried_light", {}).get(period, 0.0)))

	return value


# Stealth practice (Dave 3 Dec 2026: "it gets xp anytime you are crawling or crouching in a range where something would normally notice
# you but it doesn't because of your crouching and crawling"): a calm, wild animal or a bandit that would have noticed this player
# standing (the same wind, cover, noise and Stealth) but has not because they crouch or crawl. At most once every senses.sneak_xp_s per player.
func _sneak_check(a: Dictionary, def: Dictionary, p: Vector3, d: float, sensed: float, noise: float, heard: float, pi: int) -> void:
	if not sneak_xp.is_valid() or not (int(a.get("state", GRAZE)) in [GRAZE, HOP]) or a.has("tamed_by") or a.has("companion_id") or a.has("held") or a.has("hob"):
		return

	var notice_m: float = maxf(maxf(float(def.get("alert_m", 0.0)), float(def.get("spook_m", 0.0))), float(def.get("watch_m", 0.0)))

	if notice_m <= 0.0 or sensed <= notice_m or d > notice_m:
		return   # it noticed them, or they are beyond where even a standing player is noticed

	var now: int = Time.get_ticks_msec()

	if now - int(_sneak_paid_ms.get(pi, -1000000)) < int(float(cfg.get("senses", {}).get("sneak_xp_s", 10.0)) * 1000.0):
		return

	if d / _sense_factor(a, def, p, d, 0, noise, heard, pi) > notice_m:
		return   # standing would not have been noticed either: the crouch did not do it

	_sneak_paid_ms[pi] = now
	sneak_xp.call(pi)


# How much of the player an animal can see, 0 to 1: 0 when the ground is in the way; otherwise less the more of the line runs under
# tree crowns (trunks and undergrowth: forest_block is the loss in a line wholly under trees). Fog cuts it by distance (animals_in_fog_server.md 4.1).
func _sight(a: Dictionary, def: Dictionary, p: Vector3, d: float, eye_m: float = STAND_EYE_M) -> float:
	if not fog_on():
		return _sight_clear(a, def, p, d, eye_m)

	var clear: float = _sight_clear(a, def, p, d, eye_m)
	var strength: float = fog_strength_between(a["pos"], p) if clear > 0.0 else 0.0
	var haze: float = WeatherRules.fog_haze_density(_wx)

	if clear <= 0.0 or (strength <= 0.0 and haze <= WeatherRules.VIS_HAZE_DENSITY and d < CLEAR_SIGHT_M):
		return clear     # the ground is in the way, or clear air well inside the haze's own reach (the common case, no sums)

	var fc: Dictionary = _fog_cfg()
	return clear * fog_sight_share(d, FogShape.depth(haze, strength), float(fc.get("sight_full_fog", 0.53)), float(fc.get("sight_gone_fog", 0.78)))


const STAND_EYE_M := 1.6   # how high above the ground an animal looks for a standing player (senses low_eye_m crouching, lie_eye_m lying or crawling)


func _sight_clear(a: Dictionary, def: Dictionary, p: Vector3, d: float, eye_m: float = STAND_EYE_M) -> float:
	if not ground_height.is_valid():
		return 1.0

	var sen: Dictionary = cfg.get("senses", {})
	var eye_a: float = a["pos"].y + float(def.get("eye_m", 0.5))
	var eye_p: float = p.y + eye_m
	var n: int = clampi(int(d / float(sen.get("los_step_m", 4.0))), 1, 24)
	var under: int = 0
	var looked: int = 0

	for i in range(1, n):
		var t: float = float(i) / float(n)
		var x: float = lerpf(a["pos"].x, p.x, t)
		var z: float = lerpf(a["pos"].z, p.z, t)
		var h: float = float(ground_height.call(x, z))

		if not is_nan(h) and h > lerpf(eye_a, eye_p, t) + 0.15:
			return 0.0

		if canopy.is_valid() and i % 2 == 0:
			looked += 1
			under += 1 if bool(canopy.call(Vector3(x, h, z))) else 0

	return 1.0 - float(sen.get("forest_block", 0.45)) * (float(under) / float(looked) if looked > 0 else 0.0)


# One leg of a zigzag away from the threat: the away direction turned by up to zig_deg either way.
func _zig(away: Vector2, def: Dictionary) -> Vector3:
	var turn: float = deg_to_rad(float(def.get("zig_deg", 0.0))) * rng.randf_range(-1.0, 1.0)   # luck-exempt: which way a fleeing animal jinks
	var dir: Vector2 = away.rotated(turn)
	return Vector3(dir.x, 0.0, dir.y)


# Herd groups (docs/design/HERD_GROUPS.md; animals.json "groups", on since Dave's 8 Nov ruling). A herd has one leader, its first living member that
# is on the ground (a bird flying or perched is passed over). The leader drifts groups.drift_m per graze step on a slow wander, turned
# by the weather's _upwind_angle (deer and hunters into a light wind, not in a gale, with weather.on); the leader alone keeps any
# weather cover its home has. Every other member keeps a place round the leader on a spiral (golden angle, spacing x sqrt of its
# place), so the herd grazes and moves as one. With weather.on, spacing shrinks in rain and wind (animals_in_weather_design.md: herds
# bunch): x (1 - rain_bunch x rain - wind_bunch x wind), not below min_bunch. On alarm the herd scatters (_bolt) and, once safe,
# each member's next graze step takes it back to its place: the herd regroups where it stopped.
func _groups_on() -> bool:
	return bool((cfg.get("groups", {}) as Dictionary).get("enabled", false))


# Whether a herd member (not the leader) is far from the herd with groups on: more than three times its spacing plus 4 m from the
# leader. A scattered herd regroups before it stands a rain spell out.
func _group_strayed(a: Dictionary, def: Dictionary) -> bool:
	if a["herd"] == 0 or not _groups_on():
		return false

	var lead_id: int = _group_leader(a["herd"])

	if lead_id == 0 or lead_id == int(a["id"]):
		return false

	var spacing: float = float(def.get("group_spacing_m", (cfg["groups"] as Dictionary).get("spacing_m", 3.0)))
	return Vector2(a["pos"].x - animals[lead_id]["pos"].x, a["pos"].z - animals[lead_id]["pos"].z).length() > spacing * 3.0 + 4.0


func _group_leader(hid: int) -> int:
	for id in _herds.get(hid, []):
		if animals.has(id) and not animals[id].has("fly") and not bool(animals[id].get("perched", false)):
			return int(id)

	return 0


func _group_target(a: Dictionary, def: Dictionary) -> Vector3:
	var g: Dictionary = cfg["groups"]
	var lead_id: int = _group_leader(a["herd"])

	if lead_id == 0:
		return a["target"]

	var bunch: float = 1.0

	if _wx_on():
		var wet: float = maxf(float(_wx.get("rain", 0.0)), float(_wx.get("snow", 0.0)))
		bunch = clampf(1.0 - float(g.get("rain_bunch", 0.35)) * wet - float(g.get("wind_bunch", 0.25)) * float(_wx.get("wind", 0.0)), float(g.get("min_bunch", 0.5)), 1.0)

	var spacing: float = float(def.get("group_spacing_m", g.get("spacing_m", 3.0))) * bunch

	if lead_id == int(a["id"]):
		var dir: float = float(a.get("drift_dir", rng.randf() * TAU)) + rng.randf_range(-0.6, 0.6)   # luck-exempt: a slow wander
		dir = _upwind_angle(def, dir)
		var drift: float = float(g.get("drift_m", 2.0))
		var next_home: Vector3 = a["home"] + Vector3(cos(dir), 0.0, sin(dir)) * drift

		# In fog the leader's drift keeps to the wood edge too (animals_in_fog_server.md 4.5), as a lone deer's grazing hop does.
		if fog_edge_wanted(def):
			for _try in int(_fog_cfg().get("edge_tries", 3)) - 1:
				if fog_edge_ok(next_home):
					break

				dir = _upwind_angle(def, rng.randf() * TAU)   # luck-exempt: another heading along the wood edge in fog
				next_home = a["home"] + Vector3(cos(dir), 0.0, sin(dir)) * drift

		# Never into deep water: the drift keeps its heading graze after graze, so one pointing at a river walked the herd's home out into it
		# and the herd stood at the bank (robots' roam 23 Nov 2026). It turns back the other way instead, from where the leader stands.
		for _try in PICK_TRIES:
			if dry_line(def, a["pos"], next_home):
				break

			dir += PI + rng.randf_range(-0.6, 0.6)   # luck-exempt: which way the herd turns from the water
			next_home = a["pos"] + Vector3(cos(dir), 0.0, sin(dir)) * drift

		if not dry_line(def, a["pos"], next_home):
			next_home = a["pos"]

		a["drift_dir"] = dir
		a["home"] = next_home
		return a["home"] + Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0))   # luck-exempt: where the leader stops

	var lead: Dictionary = animals[lead_id]
	var slot: int = maxi((_herds.get(a["herd"], []) as Array).find(a["id"]), 1)
	var angle: float = float(slot) * 2.39996 + float(lead.get("drift_dir", 0.0))
	a["home"] = lead["pos"] + Vector3(cos(angle), 0.0, sin(angle)) * spacing * sqrt(float(slot))
	var place: Vector3 = a["home"] + Vector3(rng.randf_range(-0.5, 0.5), 0.0, rng.randf_range(-0.5, 0.5))   # luck-exempt: a little either way

	if not dry_line(def, a["pos"], place):
		return a["pos"]   # its place round the leader is in the water or across it: it waits where it is for the leader to move on

	return place


func _herd_centre(hid: int) -> Vector3:
	var sum: Vector3 = Vector3.ZERO
	var n: int = 0

	for mate_id in _herds.get(hid, []):
		if animals.has(mate_id):
			sum += animals[mate_id]["pos"]
			n += 1

	return sum / float(n) if n > 0 else Vector3.INF


# --- animals in weather, step 1 (docs/design/animals_in_weather_design.md; research docs/knowledge/animals-in-weather.md, Jamie) ---
# Weather tilts what an animal does through multipliers on rows that already exist; a species row's "weather" role picks which. Calm, dry
# weather (or a row with no role, or weather.on false) is exactly the behaviour without this.

func _wx_rules() -> Dictionary:
	return cfg.get("weather", {})


func _wx_on() -> bool:
	return bool(_wx_rules().get("on", false))


# The weather over an animal's spot for its step (weather_at, Dave's rule that nothing is based on where the spawn is: not the starter row
# at sea level, weather and seasons walk 23 Nov 2026): Weather.state's own dictionary, read as _wx (the same keys), and its wind. Without
# weather_at (tests) the tick's one weather stays. Cost: one cached lookup an animal step.
func _weather_for(pos: Vector3) -> void:
	_here = pos   # its row's own season too (_season_here; its sun goes by sun_z)

	if not weather_at.is_valid():
		return

	var here: Dictionary = weather_at.call(pos)

	if not is_same(here, _wx):   # the same dictionary: the last animal's row and band, nothing to change
		_wx = here
		_wind_s = float(here.get("wind", 0.0))
		_wind_dir = Vector2.from_angle(float(here.get("wind_dir", 0.0)))

	if not weather_ahead_at.is_valid() or not row_of.is_valid() or not _wx_on():
		return

	var cell := Vector2i(floori(pos.x / STORM_CELL_M), floori(pos.z / STORM_CELL_M))   # local rain fronts (R-WORLD-CLIMATE-LATITUDE): a storm ahead per 8 km cell, not per row

	if not _storm_rows.has(cell):
		_storm_rows[cell] = _storm_in(func(hours): return weather_ahead_at.call(hours, pos))

	_storm_ahead = bool(_storm_rows[cell])


# True when a storm (weather.storm_from) is due on one of weather.ahead_hours (12 to 24 game hours) by `ahead` ((hours) -> weather).
func _storm_in(ahead: Callable) -> bool:
	for hours in _wx_rules().get("ahead_hours", [12, 15, 18, 21, 24]):
		if float((ahead.call(float(hours)) as Dictionary).get("storm", 0.0)) >= float(_wx_rules().get("storm_from", 0.5)):
			return true

	return false


# This tick's weather, and every weather.ahead_every_s real seconds a look 12 to 24 game hours ahead for a storm.
func _read_weather(weather: Dictionary, delta: float) -> void:
	_wx = {"rain": float(weather.get("rain", 0.0)), "snow": float(weather.get("snow", 0.0)), "storm": float(weather.get("storm", 0.0)),
		"wind": float(weather.get("wind", 0.0)), "mist": float(weather.get("mist", 0.0)), "temp_c": float(weather.get("temp_c", 10.0)),
		"mist_depth_m": float(weather.get("mist_depth_m", 0.0)), "sea_fog_land": float(weather.get("sea_fog_land", 0.0)),
		"sea_fog_top_m": float(weather.get("sea_fog_top_m", 0.0))}
	_ahead_acc += delta

	if not _wx_on() or not (weather_ahead.is_valid() or weather_ahead_at.is_valid()) or _ahead_acc < float(_wx_rules().get("ahead_every_s", 2.5)):
		return

	_ahead_acc = 0.0
	_storm_rows.clear()   # each row looks ahead again when an animal there steps next (_weather_for)
	_storm_ahead = _storm_in(weather_ahead) if weather_ahead.is_valid() else false


# True in a storm or a heavy snowfall: most animals bed down (lesson 5).
func _wx_stormy() -> bool:
	var r: Dictionary = _wx_rules()
	return float(_wx.get("storm", 0.0)) >= float(r.get("storm_from", 0.5)) or float(_wx.get("snow", 0.0)) >= float(r.get("snowfall_from", 0.5))


# Spook and alert distances: prey are jumpier in wind (lesson 3: vigilance about doubles), x1.2 at wind 0.3, x1.4 at 0.6; mist shortens them.
func weather_spook_x(def: Dictionary) -> float:
	if not _wx_on():
		return 1.0

	var r: Dictionary = _wx_rules()
	var x: float = 1.0

	if str(def.get("weather", "")) in r.get("jumpy_roles", ["deer", "stock", "small", "bird"]):
		x *= lerpf(1.0, float(r.get("wind_spook_max", 1.4)), clampf(float(_wx.get("wind", 0.0)) / float(r.get("wind_spook_at", 0.6)), 0.0, 1.0))

	return x   # in fog the sight share does it (animals_in_fog_server.md 4.2): an unseen player is sensed by hearing and smell only


# The activity chance (spawns, rest): small animals stay in in wind, hunters hunt more in wind, a storm beds most animals down, and
# feeding animals are busier before a storm.
func weather_activity_x(def: Dictionary) -> float:
	var role: String = str(def.get("weather", ""))

	if not _wx_on() or role == "":
		return 1.0

	var r: Dictionary = _wx_rules()
	var w: float = float(_wx.get("wind", 0.0))
	var x: float = 1.0

	if role == "small":
		x *= 1.0 - (float(r.get("small_wind_cut_high", 0.65)) if w > float(r.get("small_wind_high", 0.35)) else (float(r.get("small_wind_cut", 0.25)) if w > float(r.get("small_wind_from", 0.25)) else 0.0))
	elif role == "hunter" and w > float(r.get("small_wind_from", 0.25)):
		x *= float(r.get("hunter_wind_x", 1.25))

	if _wx_stormy():
		x *= float(def.get("storm_x", r.get("storm_activity_x", 0.3)))   # a row's own storm_x: the Silver dragon is out more in a storm, not less
	elif _storm_ahead and role in ["bird", "small", "deer"]:
		x *= float(r.get("ahead_feed_x", 1.4))

	return x


# How far an animal wanders: a storm or a heavy snowfall keeps them close (lesson 5).
func weather_wander_x(def: Dictionary, sp: String = "") -> float:
	var x: float = fog_wander_x(def, sp)

	if not _wx_on() or str(def.get("weather", "")) == "" or not _wx_stormy():
		return x

	return minf(x, float(_wx_rules().get("storm_wander_x", 0.3)))


# --- animals in fog (docs/design/animals_in_fog_server.md; Jamie docs/knowledge/fog-and-visibility.md; MikeW ANIMAL_FOG.md; Dave's fog
# instruction 14 Nov 2026: fog cuts their sight, never their hearing) ---
# The fog at a point is Weather.fog_shape: the depth fog the client draws (rain, snow, storm, and how deep the point is in the valley fog
# over the cold-air floor or in the sea fog over the land), so server and client see one fog. V is where it takes 95 %.

func _fog_cfg() -> Dictionary:
	return _wx_rules().get("fog", {})


func fog_on() -> bool:
	return _wx_on()


# Cold-air floor windows (fog_ground.gd) round the players: a player inside a window's rebuild reach shares it, so players together read
# the tiles once; a player outside every one moves a window nobody is using, or opens a new one (at most FOG_GROUNDS_MAX).
func _fog_ground_tick(players: Array) -> void:
	if fog_world.is_empty():
		return

	# First the windows some player is already inside, then a window for each player left outside them all.
	var used: Array = []
	used.resize(_fog_grounds.size())
	used.fill(false)
	var outside: Array = []

	for p in players:
		var here: Vector2 = Vector2(p.x, p.z)
		var inside: bool = false

		for i in range(_fog_grounds.size()):
			if here.distance_to(_fog_grounds[i].centre()) < FogGroundScript.REBUILD_M:
				used[i] = true
				inside = true

		if not inside:
			outside.append(p)

	for p in outside:
		var here: Vector2 = Vector2(p.x, p.z)
		var have: int = -1

		for i in range(_fog_grounds.size()):      # a window moved for an earlier player this tick may hold this one too
			if used[i] and here.distance_to(_fog_grounds[i].centre()) < FogGroundScript.REBUILD_M:
				have = i
				break

		if have == -1:
			for i in range(_fog_grounds.size()):
				if not used[i] and not _fog_grounds[i].busy():
					have = i
					break

		if have == -1 and _fog_grounds.size() < FOG_GROUNDS_MAX:
			var ground = FogGroundScript.new()
			ground.tiles_dir = str(fog_world.get("tiles_dir", ground.tiles_dir)).trim_suffix("/")
			ground.tile_size_m = float(fog_world.get("tile_size_m", ground.tile_size_m))
			ground.who = "server"
			_fog_grounds.append(ground)
			used.append(false)
			have = _fog_grounds.size() - 1

		if have != -1:
			used[have] = true
			_fog_grounds[have].update(p)     # starts a read centred on this player (a moved window keeps its old floor until it lands)

	for ground in _fog_grounds:
		ground.poll()


# The server is closing: wait for a read still running.
func fog_ground_finish() -> void:
	for ground in _fog_grounds:
		ground.finish()


# The cold-air floor under a point: from the window it lies deepest inside (a window's edge cells see only part of the low ground
# round them); sea level where no window holds it (the old single layer).
func fog_floor(pos: Vector3) -> float:
	var best: float = -1.0
	var floor_m: float = 0.0

	for ground in _fog_grounds:
		var margin: float = FogGroundScript.margin(ground.grid, pos.x, pos.z)

		if margin > best:
			best = margin
			floor_m = FogGroundScript.sample(ground.grid, "floor", pos.x, pos.z, 0.0)

	return floor_m


# Ground below sea level here cut off from the open sea (fog_ground.gd under_land, from the window the point lies deepest inside): not the
# sea (the fen flats, Lane A 22 Nov 2026). False where no window holds it: the old rule, all ground at or under 0 m is sea.
func sea_cut_off(x: float, z: float) -> bool:
	var best: float = -1.0
	var cut: bool = false

	for ground in _fog_grounds:
		var margin: float = FogGroundScript.margin(ground.grid, x, z)

		if margin > best:
			best = margin
			cut = ground.under_land(x, z)

	return cut


# The fog's shape at a point (fog_shape.gd).
func fog_shape_at(pos: Vector3) -> Vector3:
	return WeatherRules.fog_shape(_wx, pos.y, fog_floor(pos))


# The fog's strength along a line of sight (Weather.fog_strength_along: the share of the line under each layer's top; the floor is
# the animal's end, the nearer one): a deer in the valley fog looking up at a player on the clear slope sees through only the fog
# below the top.
func fog_strength_between(from_pos: Vector3, to_pos: Vector3) -> float:
	return WeatherRules.fog_strength_along(_wx, from_pos.y, to_pos.y, fog_floor(from_pos))


func fog_shape_between(from_pos: Vector3, to_pos: Vector3) -> Vector3:
	return FogShape.depth(WeatherRules.fog_haze_density(_wx), fog_strength_between(from_pos, to_pos))


# V at a point (rain and snow thicken it too). Vector3.INF: the fog's own V deep inside it, from the valley or sea fog alone, for the
# rules with no animal position (activity, wander), so heavy rain alone does not make deer keep fog hours.
func fog_v(pos: Vector3 = Vector3.INF) -> float:
	if pos == Vector3.INF:
		return WeatherRules.visibility_m({"mist": float(_wx.get("mist", 0.0)), "mist_depth_m": 0.0, "sea_fog_land": float(_wx.get("sea_fog_land", 0.0)), "sea_fog_top_m": 0.0}, -1.0e9)

	return FogShape.visibility(fog_shape_at(pos))


# How much of a player an animal can make out at distance d through fog of this shape (Jamie lesson 1, on Dave's fog): all of it while
# the fog takes under `full` of the view (detail), none once it takes `gone` (it can no longer tell a person from a stump), straight
# between. In full fog that is all to about 31 m and nothing past about 42 m, his "silhouettes at 20 to 40 m".
static func fog_sight_share(d: float, shape: Vector3, full: float = 0.53, gone: float = 0.78) -> float:
	return FogShape.sight_share(d, shape, full, gone)


# Wander in fog (4.4 and 4.6): birds sit it out under sit_below_m, herds stay close under deer_v_m.
func fog_wander_x(def: Dictionary, sp: String = "") -> float:
	if not fog_on():
		return 1.0

	var fc: Dictionary = _fog_cfg()
	var role: String = str(def.get("weather", ""))
	var v: float = fog_v()

	if (role == "bird" or sp in fc.get("sit_species", ["goose", "duck", "seabird"])) and v < float(fc.get("sit_below_m", 180.0)):
		return float(fc.get("bird_wander_x", 0.15))

	if role in ["stock", "deer"] and v < float(fc.get("deer_v_m", 1000.0)):
		return float(fc.get("herd_x", 0.5))

	return 1.0


# A herd's pull to its centre in fog (4.6): stock and deer keep half their clear-day distance.
func fog_herd_x(def: Dictionary) -> float:
	if not fog_on() or not str(def.get("weather", "")) in ["stock", "deer"] or fog_v() >= float(_fog_cfg().get("deer_v_m", 1000.0)):
		return 1.0

	return float(_fog_cfg().get("herd_x", 0.5))


# A perched bird sits out thick fog (4.4); server_flight asks this before it comes down.
func fog_grounded(pos: Vector3) -> bool:
	return fog_on() and fog_v(pos) < float(_fog_cfg().get("sit_below_m", 180.0))


# The ring a shadowing wolf pack keeps (4.3): min(stalk_m, max(V/2, wolf_min_m)) at the player.
func fog_stalk_m(stalk_m: float, at: Vector3) -> float:
	return fog_ring_m(stalk_m, fog_v(at), float(_fog_cfg().get("wolf_min_m", 10.0))) if fog_on() else stalk_m


static func fog_ring_m(stalk_m: float, v: float, min_m: float) -> float:
	return minf(stalk_m, maxf(v * 0.5, min_m))


# Deer keep their dawn hours longer on a foggy morning (4.5): 08:00 to 08:00 + deer_late_h count as dusk while the fog's V is under deer_v_m.
func fog_period(def: Dictionary, hour: float) -> String:
	var period: String = period_now(hour)

	if period != "day" or not fog_on() or str(def.get("weather", "")) != "deer" or fog_v() >= float(_fog_cfg().get("deer_v_m", 1000.0)):
		return period

	var day_from: float = sunrise_hour() + 2.0   # 08:00 at the equinox
	return "dusk" if hour >= day_from and hour < day_from + float(_fog_cfg().get("deer_late_h", 1.5)) else period


# A deer's grazing hop in fog keeps to the wood edge (4.5): open ground with tree crowns within edge_m in one of four directions.
func fog_edge_ok(target: Vector3) -> bool:
	if not canopy.is_valid() or bool(canopy.call(target)):
		return false

	var m: float = float(_fog_cfg().get("edge_m", 15.0))

	for off in [Vector3(m, 0.0, 0.0), Vector3(-m, 0.0, 0.0), Vector3(0.0, 0.0, m), Vector3(0.0, 0.0, -m)]:
		if bool(canopy.call(target + off)):
			return true

	return false


func fog_edge_wanted(def: Dictionary) -> bool:
	return fog_on() and canopy.is_valid() and str(def.get("weather", "")) == "deer" and fog_v() < float(_fog_cfg().get("deer_v_m", 1000.0))


# Deer and hunters graze and travel facing into a light or moderate wind (lesson 2): most wander targets lie within upwind_spread of upwind.
func _upwind_angle(def: Dictionary, angle: float) -> float:
	var r: Dictionary = _wx_rules()

	if not _wx_on() or not str(def.get("weather", "")) in ["deer", "hunter"] or _wind_s <= 0.0 or _wind_s >= float(r.get("gale_from", 0.6)):
		return angle

	if rng.randf() >= float(r.get("upwind_share", 0.7)):   # luck-exempt: whether this hop goes into the wind
		return angle

	var spread: float = deg_to_rad(float(r.get("upwind_spread_deg", 40.0)))
	return _wind_dir.angle() + PI + rng.randf_range(-spread, spread)   # luck-exempt: as above


# A small animal in wind goes down its burrow when its grazing spell ends, with the chance its activity was cut by (lesson 3).
func _wind_goes_down(a: Dictionary, def: Dictionary) -> bool:
	if not _wx_on() or str(def.get("weather", "")) != "small" or a.get("burrow", Vector3.INF) == Vector3.INF:
		return false

	var r: Dictionary = _wx_rules()
	var w: float = float(_wx.get("wind", 0.0))
	var cut: float = float(r.get("small_wind_cut_high", 0.65)) if w > float(r.get("small_wind_high", 0.35)) else (float(r.get("small_wind_cut", 0.25)) if w > float(r.get("small_wind_from", 0.25)) else 0.0)

	if cut <= 0.0 or rng.randf() >= cut:   # luck-exempt: whether a rabbit stays in out of the wind
		return false

	var to_b: Vector2 = Vector2(a["burrow"].x - a["pos"].x, a["burrow"].z - a["pos"].z)

	if to_b.length() > float(def.get("burrow_m", 0.0)) * 2.0:
		return false

	a["target"] = a["burrow"]
	a["to_burrow"] = true
	a["state"] = HOP
	return true



# The sentinel (the first to notice) alarms the herd: each mate follows after a short random moment; and its alarm group (ground birds).
func _alarm_herd(a: Dictionary, def: Dictionary) -> void:
	if a["herd"] != 0:
		var span: Array = def.get("alarm_s", [0.2, 0.9])

		for mate_id in _herds.get(a["herd"], []):
			if mate_id != a["id"] and animals.has(mate_id) and animals[mate_id]["state"] != FLEE and animals[mate_id]["state"] != HIDDEN and animals[mate_id]["alarm"] < 0.0:
				animals[mate_id]["alarm"] = rng.randf_range(float(span[0]), float(span[1]))   # luck-exempt: how fast a herd mate reacts

	if def.has("alarm_group"):
		_alarm_group(a, def)


# --- the player's dog as a presence (dog_companion_design.md 11; MikeW, docs/design/DOG_REACTIONS.md) ---

# The companion dogs out in the world this tick: [animal id, position, barking (it barked within dogs.bark_s)].
func _dog_presences() -> Array:
	var out: Array = []
	var bark_ms: int = int(float(cfg.get("dogs", {}).get("bark_s", 3.0)) * 1000.0)
	var now_ms: int = Time.get_ticks_msec()

	for id in animals:
		var d: Dictionary = animals[id]

		if d.has("companion_id") and str(d["sp"]) in cfg.get("dogs", {}).get("species", ["dog"]) and not bool(d.get("young", false)):
			out.append([int(id), d["pos"], now_ms - int(d.get("bark_ms", -1000000)) < bark_ms])

	return out


# The nearest dog as this animal senses it (the wind's scent and the ground as for a player, never crouched; a barking dog is heard
# dogs.bark_x farther): [sensed distance, position, dog id, barking], or [] for none within reach.
func _dog_sensed(a: Dictionary, def: Dictionary, reach: float) -> Array:
	var best: Array = []
	var bark_x: float = float(cfg.get("dogs", {}).get("bark_x", 2.0))

	for dog in _dogs:
		var p: Vector3 = dog[1]
		var d: float = Vector2(p.x - a["pos"].x, p.z - a["pos"].z).length()

		if d > reach * bark_x or d < 0.01:
			continue

		var sensed: float = d / (_sense_factor(a, def, p, d, 0) * (bark_x if bool(dog[2]) else 1.0))

		if best.is_empty() or sensed < float(best[0]):
			best = [sensed, p, int(dog[0]), bool(dog[2])]

	return best


# How a wild animal meets a dog, by its species' dog row: "flee" (within flee_m it bolts, alarming its herd; within notice_m it watches),
# "stand" (within notice_m it warns at the dog, and charges it once the dog comes within attack_m: big_game with the dog as the foe;
# young_only: only a mother with young stands, otherwise it flees). True when the dog decided this step.
func _dog_react(a: Dictionary, def: Dictionary, seen_d: float = INF) -> bool:
	if _dogs.is_empty() or a["state"] == FLEE or a["state"] == HIDDEN or seen_d <= _spook_m(a, def):
		return false   # a player close enough to spook it comes first

	var row: Dictionary = def["dog"]
	var notice: float = float(row.get("notice_m", 30.0))
	var near: Array = _dog_sensed(a, def, notice)

	if near.is_empty() or float(near[0]) > notice:
		return false

	var at: Vector3 = near[1]
	var reaction: String = str(row.get("reaction", "flee"))

	if reaction == "stand" and bool(row.get("young_only", false)) and _young_of(a).is_empty():
		reaction = "flee"

	if reaction == "stand" and big_game != null:
		if big_game.warn(a, at, float(row.get("warn_s", -1.0)), true):
			a["foe_dog"] = int(near[2])
			return true

		return false

	if float(near[0]) <= float(row.get("flee_m", notice * 0.66)):
		_bolt(a, at, def)
		_alarm_herd(a, def)
		return true

	if a["state"] == GRAZE or a["state"] == HOP or a["state"] == ALERT:
		a["state"] = ALERT   # it watches the dog while it is within notice_m (a player near is still handled by the ALERT rules next step)
		a["alert"] = maxf(float(a.get("alert", 0.0)), 1.0)
		a["heading"] = atan2(at.z - a["pos"].z, at.x - a["pos"].x)
		return true

	return false


# The barking dogs within `radius` of a point (goblins back off from them): [[position, dog id], ...].
func barking_dogs_near(point: Vector3, radius: float) -> Array:
	var out: Array = []

	for dog in _dogs:
		var p: Vector3 = dog[1]

		if bool(dog[2]) and Vector2(p.x - point.x, p.z - point.z).length() <= radius:
			out.append([p, int(dog[0])])

	return out


# --- animals in weather, step 2: rain cover, the hunch, gales (animals_in_weather_design.md 6 and 7) ---

func _raining() -> bool:
	return _wx_on() and float(_wx.get("rain", 0.0)) >= float(_wx_rules().get("rain_from", 0.4))


func _gale() -> bool:
	return _wx_on() and (float(_wx.get("wind", 0.0)) >= float(_wx_rules().get("gale_from", 0.6)) or float(_wx.get("storm", 0.0)) >= float(_wx_rules().get("storm_from", 0.5)))


# Whether this animal looks for cover now: deer always in rain or a gale, and in the cold (to conifers); stock in rain half of them (by id:
# the same half every time), and all of them in midday heat (to shade).
# With herd groups on (MikeW's HERD_GROUPS.md, #663), only the herd's leader (its first living member) picks the cover; the rest keep their
# places round it and so come along.
func _seeks_cover(a: Dictionary, def: Dictionary) -> bool:
	var role: String = str(def.get("weather", ""))

	if int(a.get("herd", 0)) != 0 and bool((cfg.get("groups", {}) as Dictionary).get("enabled", false)):
		for id in _herds.get(a["herd"], []):
			if animals.has(id):
				if int(id) != int(a["id"]):
					return false

				break

	if role == "deer":
		return _raining() or _gale() or _cold(a)

	return role == "stock" and ((_raining() and int(a["id"]) % 2 == 0) or _hot(a))


# The air at an animal (step 3): the weather's seasonal temperature less the lapse with its height (no day and night swing on the server
# side of animals yet).
func _air_c(a: Dictionary) -> float:
	if air_at.is_valid():   # the one temperature (#620): the zone's own air at the animal's height, less the rain's cooling as in Weather.state
		return float(air_at.call(a["pos"])) - WeatherRules.RAIN_COOL_C * float(_wx.get("rain", 0.0))

	if weather_at.is_valid():
		return float(_wx.get("temp_c", 10.0))   # weather_at's air is the air at the animal's own height band already

	return float(_wx.get("temp_c", 10.0)) - maxf(a["pos"].y, 0.0) * float(_wx_rules().get("lapse_c_per_m", 0.0065))


# Cold for deer (design 9, lesson 2): air below cold_c (-5 C), or snow falling at snow_cold_from or more (lying snow has no server model yet:
# Sonny's A4 baked snow window will give it).
func _cold(a: Dictionary) -> bool:
	return _wx_on() and (_air_c(a) < float(_wx_rules().get("cold_c", -5.0)) or float(_wx.get("snow", 0.0)) >= float(_wx_rules().get("snow_cold_from", 0.3)))


# Midday heat for stock (design 9, lesson 8): air above hot_c (22 C) between heat_hours (11 to 16).
func _hot(a: Dictionary) -> bool:
	if not _wx_on() or _air_c(a) <= float(_wx_rules().get("hot_c", 22.0)) or not hour_now.is_valid():
		return false

	var hours: Array = _wx_rules().get("heat_hours", [11.0, 16.0])
	var h: float = float(hour_now.call())
	return h >= float(hours[0]) and h < float(hours[1])


# Every grazing step: stock in a gale face downwind (rumps to the wind); one game hour (cover_return_s real seconds) after the weather that
# sent it to cover has passed, an animal walks back to its old home.
func _weather_graze(a: Dictionary, def: Dictionary, dt: float) -> void:
	if not _wx_on() or str(def.get("weather", "")) == "":
		return

	if str(def.get("weather", "")) == "stock" and _gale() and _wind_s > 0.0:
		a["heading"] = _wind_dir.angle()

	if a.has("dry_home"):
		if _seeks_cover(a, def):
			a["dry_s"] = 0.0
		else:
			a["dry_s"] = float(a.get("dry_s", 0.0)) + dt

			if float(a["dry_s"]) >= float(_wx_rules().get("cover_return_s", 150.0)):
				a["home"] = a["dry_home"]
				a.erase("dry_home")
				a.erase("dry_s")

	if a.has("hunch") and not _raining():
		a.erase("hunch")

	# HUNCH in cover (design 11, MikeW's ANIMAL_WEATHER_LOOKS.md): a deer or stock animal grazing in its cover stands hunched for as long as the
	# rain, a gale or the cold lasts: within cover_stand_m of the cover home it moved to, or under tree crowns (a herd follower round its
	# leader). Midday heat in the shade is not a hunch.
	var role: String = str(def.get("weather", ""))
	var foul: bool = role in ["deer", "stock"] and (_raining() or _gale() or _cold(a))
	var stand_m: float = float(_wx_rules().get("cover_stand_m", 8.0))
	var at_cover: bool = a.has("dry_home") and Vector2(a["pos"].x - a["home"].x, a["pos"].z - a["home"].z).length() <= stand_m

	if foul and (at_cover or (canopy.is_valid() and bool(canopy.call(a["pos"])))):
		a["sheltered"] = true
	else:
		a.erase("sheltered")


# When a grazing spell ends in bad weather. True when the weather chose what it does next:
#   rain: deer and stock spend hunch_share of their spells standing still (HUNCH on the wire) instead of moving on (lesson 1: -62% feeding);
#   rain or a gale: an animal that seeks cover moves its home to the nearest spot under tree crowns within cover_m (deer in a gale with no
#     trees: the lowest ground), once a spell of weather;
#   a gale: stock drift downwind at drift_mps, rumps to the wind (lesson 7).
func _weather_wander(a: Dictionary, def: Dictionary) -> bool:
	var role: String = str(def.get("weather", ""))

	if not _wx_on() or not role in ["deer", "stock"]:
		return false

	var r: Dictionary = _wx_rules()

	if _seeks_cover(a, def) and not a.has("dry_home"):
		var cold: bool = role == "deer" and _cold(a) and not _raining() and not _gale()
		var cover: Vector3 = _cover_near(a, role == "deer" and (_gale() or cold), cold)

		if cover != Vector3.INF:
			a["dry_home"] = a["home"]
			a["dry_s"] = 0.0
			a["home"] = cover
			a["target"] = cover
			a["state"] = HOP
			a.erase("hunch")
			return true

	if role == "stock" and _gale() and _wind_s > 0.0:
		a["timer"] = _graze_time(def)
		a["target"] = a["pos"] + Vector3(_wind_dir.x, 0.0, _wind_dir.y) * float(r.get("drift_mps", 0.05)) * float(a["timer"])
		a["home"] = a["target"]
		a["state"] = HOP
		a.erase("hunch")
		return true

	if _raining() and not _group_strayed(a, def):   # a herd member far from its place goes back to the herd first, rain or not (HERD_GROUPS.md)
		a["hunch"] = rng.randf() < float(r.get("hunch_share", 0.6))   # luck-exempt: whether a wet grazer stands this spell out

		if bool(a["hunch"]):
			a["timer"] = _graze_time(def)
			return true

	return false


# The nearest spot under tree crowns in 8 directions at 25, 50, 75 and 100 m (cover_m); with `conifer`, only crowns in a conifer biome
# (weather.conifer_biomes); with `or_low`, the lowest of those spots when none is under trees. Vector3.INF for none.
func _cover_near(a: Dictionary, or_low: bool, conifer: bool = false) -> Vector3:
	var conifers: Array = _wx_rules().get("conifer_biomes", ["boreal_forest", "mixed_forest"])
	var reach: float = float(_wx_rules().get("cover_m", 100.0))
	var low: Vector3 = Vector3.INF

	for ring in 4:
		var d: float = reach * float(ring + 1) / 4.0

		for k in 8:
			var dir: Vector2 = Vector2.from_angle(TAU * float(k) / 8.0)
			var p: Vector3 = Vector3(a["pos"].x + dir.x * d, 0.0, a["pos"].z + dir.y * d)
			p.y = float(ground_height.call(p.x, p.z)) if ground_height.is_valid() else a["pos"].y

			if blocked.is_valid() and bool(blocked.call(p.x, p.z)):
				continue

			if canopy.is_valid() and bool(canopy.call(p)) and (not conifer or (biome_at.is_valid() and str(biome_at.call(p.x, p.z)) in conifers)):
				return p

			if or_low and p.y < a["pos"].y - 1.0 and (low == Vector3.INF or p.y < low.y):
				low = p

	return low


# --- animals at water (docs/design/animals_at_water_server.md; MikeW ANIMAL_DRINK.md; Steve's drinking_water_design.md, #719) ---
# Behind animals.json drink.on. At dawn and dusk (the "dusk" period) a deer or stock animal walks, with the chance drink.chance once a
# twilight, to the nearest fresh water's edge within reach_m of its home, stands there stand_s drinking (DRINK on the wire, GRAZE here),
# then goes home. A wolf pack prowls at the water nearest its home at those hours, where the prey must come.

func _drink_cfg() -> Dictionary:
	return cfg.get("drink", {})


func drink_on() -> bool:
	return water_level.is_valid()


func _twilight() -> bool:
	return hour_now.is_valid() and period_now(float(hour_now.call())) == "dusk"


# Fresh open water at a spot: a water surface over ground above the sea (salt water is never a drink, #719).
func _fresh_wet(x: float, z: float) -> bool:
	var level: float = float(water_level.call(x, z))

	if is_nan(level) or not ground_height.is_valid():
		return false

	var ground: float = float(ground_height.call(x, z))
	return not is_nan(ground) and ground > 0.0 and level > ground + float(_drink_cfg().get("wet_m", 0.05))


# The nearest fresh water's edge from `from` within `reach` m: rings ring_m apart in `bearings` directions, the first wet sample on the
# nearest ring, then stepped back toward `from` 2 m at a time (up to a ring) to dry ground. [stand spot, water point], or [] for none. Kept per 50 m
# cell for cache_s real seconds (one search serves a herd).
func drink_spot(from: Vector3, reach: float) -> Array:
	var dc: Dictionary = _drink_cfg()
	var key: Vector3i = Vector3i(floori(from.x / 50.0), floori(from.z / 50.0), floori(reach))
	var now: int = Time.get_ticks_msec()

	if _water_spots.has(key) and now - int(_water_spots[key][1]) < int(float(dc.get("cache_s", 600.0)) * 1000.0):
		return _water_spots[key][0]

	var found: Array = _spring_spot(from, reach, dc)   # a spring first (spring_heads_lower_design.md 3): a runnel is too narrow for the rings
	var ring_m: float = maxf(float(dc.get("ring_m", 25.0)), 5.0)
	var bearings: int = maxi(int(dc.get("bearings", 8)), 4)

	for ring in (range(1, int(reach / ring_m) + 1) if found.is_empty() else []):
		for b in bearings:
			var ang: float = TAU * float(b) / float(bearings)
			var dir: Vector3 = Vector3(cos(ang), 0.0, sin(ang))
			var wet: Vector3 = from + dir * ring_m * float(ring)

			if not _fresh_wet(wet.x, wet.z):
				continue

			var stand: Vector3 = wet

			for _hop in int(ceil(ring_m / 2.0)) + 1:
				stand -= dir * 2.0

				if not _fresh_wet(stand.x, stand.z):
					stand.y = float(ground_height.call(stand.x, stand.z))
					found = [stand, wet]
					break

			if not found.is_empty():
				break

		if not found.is_empty():
			break

	_water_spots[key] = [found, now]
	return found


# The nearest ground spring within reach of `from` as [stand spot, the head]: the stand is spring_stand_m out from the head toward `from`,
# on the dry side. [] when there is none (or no springs are known).
func _spring_spot(from: Vector3, reach: float, dc: Dictionary) -> Array:
	if not springs_near.is_valid():
		return []

	var best: Vector3 = Vector3.INF
	var best_d: float = INF

	for head in springs_near.call(from, reach):
		var d: float = Vector2(head.x - from.x, head.z - from.z).length()

		if d <= reach and d < best_d:
			best_d = d
			best = head

	if best == Vector3.INF:
		return []

	var back: Vector3 = Vector3(from.x - best.x, 0.0, from.z - best.z)
	back = back.normalized() if back.length() > 0.01 else Vector3.RIGHT
	var stand: Vector3 = best + back * float(dc.get("spring_stand_m", 4.0))
	stand.y = float(ground_height.call(stand.x, stand.z)) if ground_height.is_valid() else best.y
	return [stand, best, true]


func _drink_done(a: Dictionary) -> void:
	a["home"] = a["drink_home"]

	for key in ["drink_home", "drink_at", "drink_to", "drinking", "drink_legs", "drink_spring"]:
		a.erase(key)


# Daily trips (docs/design/ANIMAL_ROUTINES_TRAILS_TRAPPING.md; data/animals/ranges.json clock): an animal made at a place (a warren, a
# deer range) has a home spot and an out spot and the trail between them. At its species' hours it walks the trail out (a rabbit to its
# grazing, a deer to its feeding ground) and back home, point by point with the normal step, so it never slides or jumps. The daily
# shares of lying and feeding at each spot stay the "active" rows'. In a herd group the leader's clock decides for all, so they go
# together, one after another as each one's grazing pause ends (single file along the trail).
func _clock(sp: String) -> Dictionary:
	if ranges == null or not ranges.on():
		return {}

	return (ranges.cfg.get("clock", {}) as Dictionary).get(sp, {})


# Whether the clock has this animal (or its herd group's leader) out now, on its own fixed share of jitter_h either side.
func wants_out(a: Dictionary) -> bool:
	var who: Dictionary = a

	if a["herd"] != 0 and _groups_on():
		var lead: int = _group_leader(a["herd"])

		if lead != 0:
			who = animals[lead]

	var ck: Dictionary = _clock(str(who["sp"]))

	if ck.is_empty() or not hour_now.is_valid():
		return false

	var hour: float = float(hour_now.call())
	var shift: float = (fposmod(float(who["id"]) * 0.7548776, 1.0) - 0.5) * 2.0 * float(ck.get("jitter_h", 0.0))
	var out_h: float = float(ck.get("out_hour", 18.0))
	var home_h: float = float(ck.get("home_hour", 8.0))

	if sunrise_now.is_valid() and ck.has("out_after_sunset_h") and ck.has("home_after_sunrise_h"):   # on the real sun (stage 2a)
		out_h = 24.0 - sunrise_hour() + float(ck["out_after_sunset_h"])
		home_h = sunrise_hour() + float(ck["home_after_sunrise_h"])

	out_h = fposmod(out_h + shift, 24.0)
	home_h = fposmod(home_h + shift, 24.0)

	if out_h > home_h:
		return hour >= out_h or hour < home_h

	return hour >= out_h and hour < home_h


# Starts the walk home or out when the clock asks and the animal is not already there: the trail from its point nearest the animal
# to the spot, then a few metres off the end (its own spot there, so a group does not stand in one place). True when it set off.
func routine_trip(a: Dictionary) -> bool:
	if not a.has("place") or not hour_now.is_valid() or a.has("drink_home"):
		return false   # a deer gone to the water finishes its drink first (its home comes back with it)

	var out: bool = wants_out(a)

	if a.has("lured"):
		if bool(a["lured"]) == out:
			return false   # still at the snare that drew it until its clock turns

		a.erase("lured")

	var pl: Dictionary = a["place"]

	if out and pl.has("rounds"):   # a fox: tonight's round, a different one from last night's (it keeps no fixed trail, stage 2b)
		var rounds: Array = pl["rounds"]
		pl["route"] = rounds[posmod(_night() + int(hash(str(pl["id"]))), rounds.size())]   # by the night, so midnight does not send it on a second round

	var route: PackedVector2Array = pl["route"]
	var goal: Vector2 = route[route.size() - 1] if out else route[0]
	var near_m: float = float((ranges.cfg.get("clock", {}) as Dictionary).get("near_m", 10.0))

	if Vector2(a["home"].x, a["home"].z).distance_to(goal) <= near_m:
		return false

	var at: Vector2 = Vector2(a["pos"].x, a["pos"].z)
	var nearest: int = 0
	var best: float = INF

	for i in route.size():
		var d: float = at.distance_squared_to(route[i])

		if d < best:
			best = d
			nearest = i

	var trip: PackedVector2Array = PackedVector2Array()

	if out:
		for i in range(nearest, route.size()):
			trip.append(route[i])
	else:
		for i in range(nearest, -1, -1):
			trip.append(route[i])

	var spread: float = float(species_def(str(a["sp"])).get("group_spacing_m", 2.0)) * 1.5
	var turn: float = fposmod(float(a["id"]) * 2.39996, TAU)
	trip.append(goal + Vector2(cos(turn), sin(turn)) * spread * fposmod(float(a["id"]) * 0.381966, 1.0))
	a["trip"] = trip
	a["trip_i"] = 0
	_trip_next(a)
	return true


func _trip_next(a: Dictionary) -> void:
	var p: Vector2 = a["trip"][int(a["trip_i"])]
	var y: float = float(ground_height.call(p.x, p.y)) if ground_height.is_valid() else a["pos"].y
	a["target"] = Vector3(p.x, a["pos"].y if is_nan(y) else y, p.y)
	a["trip_at"] = a["target"]
	a["state"] = HOP


# Within a metre of the trail point it is making for, it makes for the next one instead: the walk flows on along the trail without the
# stop an arrival would make (Steering stands still the step it arrives).
func _trip_ahead(a: Dictionary) -> void:
	if a.get("trip_at", Vector3.INF) != a["target"]:
		return

	var trip: PackedVector2Array = a["trip"]

	while int(a["trip_i"]) < trip.size() - 1 and Vector2(a["pos"].x - a["target"].x, a["pos"].z - a["target"].z).length() <= 1.0:
		a["trip_i"] = int(a["trip_i"]) + 1
		_trip_next(a)


# A step of a trip ended: on to the next trail point, or home at the end (or where it is, when something stopped it). True while
# the trip goes on. A target set by anything else (a lure, a stalk) ends the trip.
func _trip_step(a: Dictionary, r: Dictionary) -> bool:
	if a.get("trip_at", Vector3.INF) != a["target"]:
		a.erase("trip")
		return false

	if r["arrived"]:
		a["trip_i"] = int(a["trip_i"]) + 1

		if int(a["trip_i"]) < (a["trip"] as PackedVector2Array).size():
			_trip_next(a)
			return true

	elif r["moved"]:
		return true

	a.erase("trip")
	a["home"] = a["pos"]   # there (or stopped by a wall or water on the way: it grazes here and tries again later)
	return false


# The game day (0 without a clock): which run a warren's or a range's group takes.
func _day() -> int:
	return int(floor(float(game_seconds.call()) / 86400.0)) if game_seconds.is_valid() else 0


# The game night, turning at noon (0 without a clock): which round a fox walks, the same one from dusk to dawn across midnight.
func _night() -> int:
	return int(floor((float(game_seconds.call()) - 43200.0) / 86400.0)) if game_seconds.is_valid() else 0


# Makes a group of a species with a daily clock at a free place near the player: at its home spot or out spot as its clock has it,
# outside never_within_m of every player and off settled ground. True when the ground round the player is worked out (whether or not
# a place was free), so the species is then only ever made at its places; false to let the old random spot do (no ranges, not ready).
func _place_spawn(sp: String, def: Dictionary, p: Vector3, players: Array, room: int) -> bool:
	if _clock(sp).is_empty() or not ranges.is_ready(ranges.block_of(p.x, p.z)):
		return false

	var never: float = float(cfg.get("never_within_m", 60.0))
	var taken: Dictionary = {}

	for id in animals:
		if animals[id].has("place"):
			taken[str(animals[id]["place"]["id"])] = true

	var day: int = _day()

	for place in ranges.places_near(sp, p, float(cfg.get("spawn_max_m", 250.0))):
		var routes: Array = place["routes"]
		var run: int = posmod((day if bool(place.get("drawn", true)) else _night()) + int(hash(str(place["id"]))), routes.size())   # a warren's group takes a different run each day, a fox tonight's round

		if taken.has(str(place["id"])):
			continue   # one group a place

		var route: PackedVector2Array = routes[run]
		var probe: Dictionary = {"id": _next_id, "sp": sp, "herd": 0}
		var spot: Vector2 = route[route.size() - 1] if wants_out(probe) else route[0]
		var clear: bool = not no_spawn_at(spot.x, spot.y) and not (blocked.is_valid() and bool(blocked.call(spot.x, spot.y)))

		for q in players:
			clear = clear and Vector2(q.x - spot.x, q.z - spot.y).length() >= never

		# Out of sight as a rule (spawn_min_m), now and then nearer (near_share), as the random spots do. A rabbit group at home in its
		# warren (kind 0, its clock not out) comes up out of the ground there, so a warren near the player is used like any other (coordinator
		# 26 Nov 2026, option A of the starting camp study: rabbits were never within 150 m by day; still outside never_within_m).
		# One made this near starts down its hole (HIDDEN) and comes up when its hide_s is over, as after any dash to its burrow.
		var in_burrow: bool = int(place.get("kind", -1)) == 0 and spot == route[0] and route.size() > 1
		var near_spot: bool = Vector2(p.x - spot.x, p.z - spot.y).length() < float(cfg.get("spawn_min_m", 150.0))

		if clear and not in_burrow and near_spot and rng.randf() >= float(cfg.get("near_share", 0.0)):   # luck-exempt: where wildlife appears, no outcome for the player
			continue

		if clear and not (in_burrow and near_spot) and in_any_view(_spawn_feet(spot.x, spot.y), sp, players):
			continue   # never made where a player sees it appear (coordinator 3 Dec 2026); a warren group made down its hole (in_burrow and near_spot) comes up later

		if not clear:
			continue

		var herd: Array = def.get("herd", [])
		var members: int = clampi(rng.randi_range(int(herd[0]), int(herd[1])), 1, maxi(room, 1)) if not herd.is_empty() else 1   # luck-exempt: how many in a group
		var hid: int = 0

		if members > 1:
			hid = _next_herd
			_next_herd += 1
			_herds[hid] = []

		var warren: Vector2 = route[0]

		for k in members:
			var sx: float = spot.x + rng.randf_range(-3.0, 3.0)   # luck-exempt: where each of the group stands
			var sz: float = spot.y + rng.randf_range(-3.0, 3.0)   # luck-exempt: as above

			if no_spawn_at(sx, sz) or (not (in_burrow and near_spot) and in_any_view(_spawn_feet(sx, sz), sp, players)):
				continue

			var id: int = spawn(sp, sx, sz)

			if id == 0:
				continue

			apply_size(id)   # G10 slice 5
			animals[id]["place"] = {"id": str(place["id"]), "route": route}

			if not bool(place.get("drawn", true)):
				animals[id]["place"]["rounds"] = routes   # a fox: one of its rounds each night

			animals[id]["home"] = animals[id]["pos"]

			if animals[id]["burrow"] != Vector3.INF:
				var bx: float = warren.x + rng.randf_range(-2.0, 2.0)   # luck-exempt: which hole of the warren is its own
				var bz: float = warren.y + rng.randf_range(-2.0, 2.0)   # luck-exempt: as above
				var by: float = float(ground_height.call(bx, bz)) if ground_height.is_valid() else animals[id]["pos"].y
				animals[id]["burrow"] = Vector3(bx, animals[id]["pos"].y if is_nan(by) else by, bz)

				if in_burrow and near_spot:   # it comes up out of its hole after a while, not stand there in the open as the player looks
					var hide: Array = def.get("hide_s", [20.0, 40.0])
					animals[id]["state"] = HIDDEN
					animals[id]["pos"] = animals[id]["burrow"]
					animals[id]["timer"] = rng.randf_range(float(hide[0]), float(hide[1]))   # luck-exempt: how long it stays down

			if hid != 0:
				animals[id]["herd"] = hid
				_herds[hid].append(id)

		return true

	return true



# A grazing spell has ended: start, continue or end a walk to water (true when it set the next target or stand).
func _drink_wander(a: Dictionary, def: Dictionary) -> bool:
	var dc: Dictionary = _drink_cfg()

	if not drink_on() or not str(def.get("weather", "")) in dc.get("roles", ["deer", "stock"]) or a.has("companion_id"):
		return false

	if not _twilight():
		a.erase("drank")

		if a.has("drink_home"):
			_drink_done(a)

		return false

	if a.has("drink_home"):
		var spot: Vector3 = a["drink_at"]

		if bool(a.get("drinking", false)) or int(a.get("drink_legs", 0)) >= int(dc.get("max_legs", 12)):
			_drink_done(a)   # drunk its fill, or it cannot get there: home
			return false

		if Vector2(a["pos"].x - spot.x, a["pos"].z - spot.z).length() <= float(dc.get("near_m", 4.0)):
			var to: Vector3 = a["drink_to"]
			var stand: Array = dc.get("stand_s", [60.0, 180.0])
			a["drinking"] = true
			a["state"] = GRAZE
			a["target"] = a["pos"]
			a["heading"] = atan2(to.z - a["pos"].z, to.x - a["pos"].x)
			a["timer"] = rng.randf_range(float(stand[0]), float(stand[1]))   # luck-exempt: how long an animal stands at the water

			if bool(a.get("drink_spring", false)):
				var graze: Array = dc.get("spring_graze_s", [120.0, 300.0])
				a["timer"] += rng.randf_range(float(graze[0]), float(graze[1]))   # luck-exempt: the green round a spring holds it to graze a while
			return true

		a["drink_legs"] = int(a.get("drink_legs", 0)) + 1
		a["target"] = spot
		a["state"] = HOP
		return true

	if a.has("drank"):
		return false

	a["drank"] = true

	if rng.randf() >= float(dc.get("chance", 0.7)):   # luck-exempt: whether an animal goes to water this twilight
		return false

	var found: Array = drink_spot(a["home"], float(dc.get("reach_m", 300.0)))

	if found.is_empty():
		return false

	# Spread along the bank, across the line to the water, and never into it (a jitter toward the water stood some in it).
	var to_water: Vector3 = found[1] - found[0]
	to_water.y = 0.0
	var along: Vector3 = Vector3(-to_water.z, 0.0, to_water.x).normalized() if to_water.length() > 0.01 else Vector3.RIGHT
	var stand_at: Vector3 = found[0] + along * rng.randf_range(-2.0, 2.0)   # luck-exempt: where along the bank each one stands

	if _fresh_wet(stand_at.x, stand_at.z):
		stand_at = found[0]
	else:
		stand_at.y = float(ground_height.call(stand_at.x, stand_at.z))

	a["drink_home"] = a["home"]
	a["drink_at"] = stand_at
	a["drink_to"] = found[1]
	a["drink_spring"] = found.size() > 2
	a["home"] = a["drink_at"]
	a["target"] = a["drink_at"]
	a["state"] = HOP
	a.erase("hunch")
	return true


# Where a prowling wolf pack wanders: at dawn and dusk, wait_m back from the water nearest its home within wolf_water_m (the prey's drinking
# place); otherwise its home. Vector3.INF when there is no such water or the rule is off.
func wolf_wait_point(home: Vector3) -> Vector3:
	var was: float = sun_z
	sun_z = home.z   # the pack's dusk is its own row's, as the deer drinking there keep it (wolves think after the steps, outside the tick's window)
	var dusk: bool = _twilight()
	sun_z = was

	if not drink_on() or not dusk:
		return Vector3.INF

	var dc: Dictionary = _drink_cfg()
	var found: Array = drink_spot(home, float(dc.get("wolf_water_m", 500.0)))

	if found.is_empty():
		return Vector3.INF

	var stand: Vector3 = found[0]
	var back: Vector3 = Vector3(stand.x - found[1].x, 0.0, stand.z - found[1].z).normalized()
	var at: Vector3 = stand + back * float(dc.get("wolf_back_m", 15.0))
	at.y = float(ground_height.call(at.x, at.z)) if ground_height.is_valid() else stand.y
	return at

# --- animals on ice (docs/design/animals_on_ice_server.md; MikeW ANIMAL_WEATHER_LOOKS.md ice; Kathleen frozen_water_look.md #729) ---
# Behind animals.json ice.on. The ice is the server's Ice.cover (3 m pond depth, as server_items._on_ice), open in a thaw's shore moat.

func _ice_cfg() -> Dictionary:
	return cfg.get("ice", {})


func ice_on() -> bool:
	return ice_cover_at.is_valid() and water_level.is_valid()


# The ice cover on the water at (x, z): 0 on dry land, on open water and in a thaw moat.
func ice_at(x: float, z: float) -> float:
	var level: float = float(water_level.call(x, z))

	if is_nan(level):
		return 0.0

	var at: Vector3 = Vector3(x, level, z)

	if ice_moat_at.is_valid() and bool(ice_moat_at.call(at)):
		return 0.0

	# Ice.cover runs an hourly loop over weeks, so it is kept per 1 km band of z (the zone rows are tiles) and 5 m of height for cache_s.
	var key: Vector2i = Vector2i(floori(z / 1000.0), roundi(level / 5.0))
	var now: int = Time.get_ticks_msec()

	if not _ice_cache.has(key) or now - int(_ice_cache[key][1]) > int(float(_ice_cfg().get("cache_s", 60.0)) * 1000.0):
		_ice_cache[key] = [float(ice_cover_at.call(at)), now]

	# By a spring (Jamie #739): its brook stays open for its open length, and the ice is half as thick near a mouth or an inflow, so the
	# open water below springs is where animals and water birds gather in a freeze.
	return float(_ice_cache[key][0]) * (clampf(float(spring_ice_x.call(at)), 0.0, 1.0) if spring_ice_x.is_valid() else 1.0)


# Whether ice at (x, z) holds an animal of `mass` kg for sure (Jamie #736, from the Minnesota DNR table): mass <= sure_k (0.9) x h^2, with
# h the thickness in cm (cover x 20). Animals keep off doubtful ice (judged), so the chance band up to 3.5 h^2 is not used here.
func ice_holds(x: float, z: float, mass: float) -> bool:
	var h_cm: float = ice_at(x, z) * 20.0
	return h_cm > 0.0 and mass <= float(_ice_cfg().get("sure_k", 0.9)) * h_cm * h_cm


# An animal's mass for the ice (ice.mass_kg, Jamie #736's table), or NAN for a species the table leaves out (it keeps the plain rules).
func ice_mass(sp: String) -> float:
	var masses: Dictionary = _ice_cfg().get("mass_kg", {})
	return float(masses[sp]) if masses.has(sp) else NAN


# [ground, blocked] callables for a walker this tick: a skirting animal (deer role, skirt_species: deer fall on bare ice, Jamie #736) is
# also blocked by any ice it could see (skirt_cover, skim and up), even over shallows it would wade; any other animal with a mass in
# ice.mass_kg walks on ice that holds it for sure, at the water's surface, and only open deep water blocks it; the rest keep the plain rules.
func ice_moves(def: Dictionary, sp: String) -> Array:
	var ic: Dictionary = _ice_cfg()
	var base_blocked: Callable = blocked
	var base_ground: Callable = ground_height
	var me = self

	if str(def.get("weather", "")) == "deer" or sp in ic.get("skirt_species", ["boar", "warthog"]):
		var skirt: float = float(ic.get("skirt_cover", 0.1))
		return [base_ground, func(x: float, z: float) -> bool: return (base_blocked.is_valid() and bool(base_blocked.call(x, z))) or me.ice_at(x, z) >= skirt]

	var mass: float = ice_mass(sp)

	if not is_nan(mass):
		return [ice_ground(base_ground, mass), ice_blocked(base_blocked, mass)]

	return [base_ground, base_blocked]


# A walker's ground on ice: the water's surface where the ice holds `mass` for sure, else the ground.
func ice_ground(base_ground: Callable, mass: float) -> Callable:
	var me = self
	var ground: Callable = func(x: float, z: float) -> float:
		if me.ice_holds(x, z, mass):
			return float(me.water_level.call(x, z))

		return float(base_ground.call(x, z)) if base_ground.is_valid() else 0.0

	return ground


# A walker's block on ice: deep water only where the ice does not hold `mass` for sure.
func ice_blocked(base_blocked: Callable, mass: float) -> Callable:
	var me = self
	return func(x: float, z: float) -> bool: return base_blocked.is_valid() and bool(base_blocked.call(x, z)) and not me.ice_holds(x, z, mass)


# Where a water flock settles at (x, z) (Jamie #736: water birds stand at the ice edge by open water and leave a pond frozen over): there when
# the ice would not hold one of them for sure (open water or a skim it swims through); on ice that holds it, the nearest such water within
# edge_search_m (8 bearings, 4 m steps), the flock standing edge_back_m back from it on the ice; Vector2(INF, INF) when the pond is shut.
func ice_edge_spot(x: float, z: float, sp: String) -> Vector2:
	var ic: Dictionary = _ice_cfg()
	var mass: float = ice_mass(sp)

	if is_nan(mass):
		mass = float(ic.get("flock_mass_kg", 1.2))

	if not ice_holds(x, z, mass):
		return Vector2(x, z)

	var back: float = float(ic.get("edge_back_m", 2.0))

	for step in range(1, int(float(ic.get("edge_search_m", 40.0)) / 4.0) + 1):
		for b in 8:
			var dir: Vector2 = Vector2.from_angle(TAU * float(b) / 8.0)
			var p: Vector2 = Vector2(x, z) + dir * 4.0 * float(step)

			if not is_nan(float(water_level.call(p.x, p.y))) and not ice_holds(p.x, p.y, mass):
				return p - dir * back

	return Vector2(INF, INF)


# --- birds and thunder (docs/design/birds_and_thunder_server.md; MikeW's ask) ---
# Always on: no switch since 9 Nov, because the client plays the same strikes (#849). Strikes come from the shared Thunder schedule
# (seed, game time, storm), so the client hears the clap the birds flush at. When the sound reaches a bird within flush_m of the strike (sound_mps),
# a flying-kind bird (a flight row) or a water flock takes off away from it: state 15 on the wire.

func _thunder_cfg() -> Dictionary:
	return cfg.get("thunder", {})


const THUNDER_ASK_MS := 250
var _thunder_asked_ms: int = -THUNDER_ASK_MS


func _thunder_tick(players: Array) -> void:
	var tc: Dictionary = _thunder_cfg()

	if not thunder_between.is_valid() or not game_seconds.is_valid():
		return

	var now_g: float = float(game_seconds.call())
	var now_ms: int = Time.get_ticks_msec()
	var flush_m: float = float(tc.get("flush_m", 800.0))
	# The strikes are asked for THUNDER_ASK_MS apart, over the whole game time since the last ask (none is missed; a clap starts up to that much
	# later): asking for every player every frame took an eighth of the server's main thread at 16 players (load test 23 Nov 2026).
	var ask: bool = now_ms - _thunder_asked_ms >= THUNDER_ASK_MS

	if ask and not is_nan(_thunder_t) and now_g > _thunder_t:
		var seen: Dictionary = {}

		for p in players:
			for s in thunder_between.call(_thunder_t, now_g, p, flush_m + float(cfg.get("active_radius_m", 200.0))):
				var key: String = "%d,%d,%d" % [int(s[0].x), int(s[0].z), int(s[1])]

				if not seen.has(key):
					seen[key] = true
					_claps.append([s[0], now_ms, {}])

	if ask:
		_thunder_t = now_g
		_thunder_asked_ms = now_ms

	var kept: Array = []
	var sound_mps: float = float(tc.get("sound_mps", 343.0))

	for clap in _claps:
		var heard_m: float = sound_mps * float(now_ms - int(clap[1])) / 1000.0
		var at: Vector3 = clap[0]

		for id in animals:
			var a: Dictionary = animals[id]

			if clap[2].has(id) or int(a["state"]) == 15 or int(a["state"]) == 17:
				continue

			var d: float = Vector2(a["pos"].x - at.x, a["pos"].z - at.z).length()

			if d > flush_m or d > heard_m:
				continue

			clap[2][id] = true

			if flight != null and species_def(str(a["sp"])).has("flight"):
				if a.has("fly"):
					continue

				a.erase("perched")
				_weather_for(a["pos"])   # how far it flies in a gale: the wind where it sits
				flight.take_off(a, Vector3(at.x, a["pos"].y, at.z))
			elif flocks != null and flocks.handles(a):
				flocks.take_off(a, Vector3(at.x, a["pos"].y, at.z))

		if heard_m <= flush_m:
			kept.append(clap)

	_claps = kept


# What a thief carried falls where it is: gear taken off remains keeps its wear and quality ([number, count, {"wear", "inst"}]).
# On shutdown a thief's loot is in no save, so a restart never loses it (animals audit 2-5): a goblin's goes on its den pile
# (hoard life, as when it gets home), any other's falls where it stands.
func drop_all_loot() -> void:
	for id in animals:
		var a: Dictionary = animals[id]

		if not a.has("loot"):
			continue

		if goblins != null and species_def(str(a["sp"])).has("den_life"):
			goblins.stash(a)
		else:
			_drop_carried(a)
			a.erase("loot")


func _drop_carried(a: Dictionary) -> void:
	var loot: Array = a["loot"]

	if loot.size() > 2 and drop_gear.is_valid():
		drop_gear.call(int(loot[0]), int(loot[1]), a["pos"], int(loot[2].get("wear", 0)), loot[2].get("inst", {}))
	elif drop_loot.is_valid():
		drop_loot.call(int(loot[0]), int(loot[1]), a["pos"])

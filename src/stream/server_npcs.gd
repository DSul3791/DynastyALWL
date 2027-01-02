extends RefCounted

# Classic NPCs, step A (design: items/NPC_DESIGN.md, Steve-approved 2026-10-21): records, world markers, a schedule runner and
# the walk (the shared Steering module). Dormant NPCs far from every player cost nothing; near ones tick at 10, 3 or 0.5 Hz by
# distance. Dialogue (step B) and the unwell fallback (step C) come later; the rows already carry a state the client animates.

const Steering := preload("res://src/shared/steering.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")   # _write_file and restore_missing: whole-file saves (a hard stop never tears one)

const STAND := 0
const WALK := 1
const SIT := 2
const SLEEP := 3
const WORK := 4                 # protocol 146: a goblin tribe member at a chore (gathering, feeding the fire, at the chest or a rack)
const GUARD := 5                # protocol 146: a goblin tribe member standing its ground, spear forward, at a player with a weapon in hand
const POINT := 6                # a ruin's ghost pointing where its thing lies (server_ruins.gd; the client raises its arm along its heading)
const TRIBES_PATH := "res://data/creatures/goblin_tribes.json"   # goblin tribe members (server_tribes.gd): NPCs at their own camp spots
const OWN := "own"              # a tribe member's one package and marker kind: it stands at its own spot all day (data/creatures/goblin_tribes.json)
const OWN_PACKAGE := {"marker": OWN, "state": "stand"}
const TOWN := "town"            # a hired town NPC's one package (server_town.gd plan decides where it goes and what it does)
const TOWN_PACKAGE := {"marker": "", "state": "stand"}
const HURT_BIT := 16            # protocol 175: added to a row's state while the NPC is hurt (npc_view.gd: it limps, slower, with blood on it)
const BEDROLL_BIT := 32         # protocol 209: added while it sleeps in the open on a bedroll (a town camp or a far front; npc_view.gd shows the open bedroll under it)
const IN_BED_BIT := 64          # protocol 209: added while it sleeps in a real bed (an inn or house bed; npc_view.gd lies it on that bed, no bedroll)
const NpcCamp := preload("res://src/shared/npc_camp.gd")
const NpcWalkWorld := preload("res://src/stream/npc_walk_world.gd")   # body size and circles for people (S3)

var hour_now: Callable          # () -> hour of the game day, 0..24
var ground_height: Callable     # (x, z) -> height
var blocked: Callable           # (x, z) -> bool: water or anything an NPC may not enter (may be invalid)
var _crowd: Dictionary = {}     # Vector2i 2 m cell -> [[x, y, z, id]]: this tick's people (players id "", awake NPCs) for give-way (S3)
var walk = null                 # npc_walk_world.gd (terrain_server): the solid world every NPC walks in and its way finding; null: ground_height and blocked only (tests)
var player_positions: Callable  # () -> Array of Vector3
var rain_now: Callable          # () -> rain strength 0..1 over the world (may be invalid: no rain); tests
var rain_at: Callable           # (pos) -> rain strength 0..1 over that spot (terrain_server _weather_here); set, it is used instead
var wary: Callable              # (npc record) -> ServerTribes.avoid's answer for a tribe member: back off, hide, hold or watch (may be invalid)
var back_off_mps: float = 2.4   # how fast a tribe member backs away (goblin_tribes.json back_off_mps)
var chores: Callable            # (npc record, now seconds) -> ServerTribes.chore_plan's answer: where a tribe member goes or what it does (may be invalid)
var visiting: Callable          # (npc id) -> bool: a `visitor` NPC (npcs.json) is here now (server_world_events.visiting, G15 slice 2); not set: never here
var town_plan: Callable         # (npc record) -> ServerTown.plan's answer for a hired town NPC, in the same shape as chores (may be invalid)
var flee_mps: float = 4.0       # how fast a tribe member runs for the cave mouth from a character who struck one (goblin_tribes.json flee_mps)
var calm_s: float = 30.0        # how long members wait in the mouth after the angry character has gone before they come out (calm_s)
var accel_mps2: float = 1.5     # how quickly a tribe member speeds up and slows down (accel_mps2): no stop or start in one step
var turn_dps: float = 160.0     # the fastest a tribe member turns, degrees a second (turn_dps): no spin on the spot

var threats: Callable           # (point Vector3, radius m) -> Array of {id, sp, pos}: what is near the camp NPCs (terrain_server: animals.list_near). THE hook for
                                # anything that threatens them (R-NPC-CAMP-LIFE): a kind listed in npcs.json camp_defence.hostile is fought off or fled from.
var strike: Callable            # (id, damage) -> a camp fighter's blow lands on that threat (terrain_server: animals.damage)
var _alarm: Vector3 = Vector3.INF   # on_raid: where a raid was called, until _alarm_until (seconds of _t)
var _alarm_until: float = 0.0
var cfg: Dictionary = {}
static var test_hold_off: bool = false   # unit tests read the real day schedules
static var rest_off: bool = false   # tests: every NPC steps at its distance rate, also one that rests (tick)
var unwell: bool = false         # set by the dialogue router while the AI is down: everybody rests in a chair by day, in bed by night
var markers: Dictionary = {}    # id -> {kind, pos Vector3, slots, yaw, users Array of npc ids}
var _of_kind: Dictionary = {}   # kind -> the ids of that kind's markers, in the order of `markers` (so _claim reads only its kind)
var npcs: Dictionary = {}       # id -> runtime record
var _dir: String = ""
var _t: float = 0.0
var ticks_run: int = 0          # NPC steps taken (tests and the stress report read it)


func setup(store_dir: String = "") -> void:
	_dir = store_dir
	cfg = _read("res://data/npcs/npcs.json")

	# The shipped town stands where markers.json puts it: nothing moves with the spawn (Dave 9 Nov 2026, "nothing is ever based on where spawn is").
	for row in _read("res://data/npcs/markers.json").get("markers", []):
		_add_marker(row)

	if _dir != "":
		for row in _read(_dir + "/npc_admin.json").get("markers", []):
			_add_marker(row)

	for row in cfg.get("npcs", []):
		_add_npc(row, Vector3.INF)

	_add_tribes(_read(TRIBES_PATH))

	if _dir != "":
		for row in _read(_dir + "/npc_admin.json").get("npc_homes", []):
			if npcs.has(str(row.get("id", ""))):
				npcs[str(row["id"])]["home"] = Vector3(float(row.get("x", 0.0)), 0.0, float(row.get("z", 0.0)))


# The starter town's point: the middle of the shipped NPC markers (data/npcs/markers.json), the centre of the island level and of the stray
# dogs (docs/design/no_spawn_placement_design.md 3). Admin markers in a world save do not move it. Vector2(INF, INF) with no markers.
func town_point() -> Vector2:
	var rows: Array = _read("res://data/npcs/markers.json").get("markers", [])

	if rows.is_empty():
		return Vector2(INF, INF)

	var sum: Vector2 = Vector2.ZERO
	var counted: int = 0

	for row in rows:
		if row.has("npc"):
			continue   # an NPC's own spot (Edda and Hob's camp, data/npcs/camp.json) does not move the town's middle

		sum += Vector2(float(row.get("x", 0.0)), float(row.get("z", 0.0)))
		counted += 1

	return sum / float(counted) if counted > 0 else Vector2(INF, INF)


func _read(path: String) -> Dictionary:
	if not path.begins_with("res://"):
		ItemsScript.restore_missing(path)

	if not FileAccess.file_exists(path):
		return {}

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func _add_marker(row: Dictionary) -> void:
	var id: String = str(row.get("id", ""))

	if id == "":
		return

	markers[id] = {"kind": str(row.get("kind", "")), "x": float(row.get("x", 0.0)), "z": float(row.get("z", 0.0)), "slots": maxi(int(row.get("slots", 1)), 1), "yaw": float(row.get("yaw", 0.0)), "users": [], "npc": str(row.get("npc", ""))}
	_of_kind.clear()   # markers are only ever added (setup, admin): rebuilt whole, so a re-added id keeps its place in `markers`

	for mid in markers:
		var kind: String = markers[mid]["kind"]

		if not _of_kind.has(kind):
			_of_kind[kind] = []

		_of_kind[kind].append(mid)


func _add_npc(row: Dictionary, home: Vector3) -> void:
	var id: String = str(row.get("id", ""))

	if id == "" or npcs.has(id):
		return

	var jitter: float = float(posmod(hash(id), 2001) - 1000) / 1000.0 * float(cfg.get("jitter_min", 10))   # stable per NPC: -jitter..+jitter minutes
	npcs[id] = {"id": id, "name": str(row.get("name", id)), "role": str(row.get("role", "")), "voice": str(row.get("voice", id)), "outfit": str(row.get("outfit", "")),
		"schedule": row.get("schedule", []), "jitter_h": jitter / 60.0, "pos": Vector3.ZERO, "heading": 0.0, "state": STAND, "package": "", "claims": {},
		"dormant": true, "placed": false, "home": home, "acc": 0.0, "stuck": 0, "hp": float(cfg.get("camp_defence", {}).get("hp", 100.0))}

	if bool(row.get("visitor", false)):
		npcs[id]["visitor"] = true   # G15 slice 2: the travelling merchant, away but on his visit (_step)


# The goblin tribes' members (data/creatures/goblin_tribes.json, Dave 19 Nov 2026): each an NPC with its own spot (a marker of kind OWN only it
# takes) and the goblin look ("goblin:<variant>" as its outfit: npc_view.gd draws data/animals/models.json goblin variant <variant>).
func _add_tribes(data: Dictionary) -> void:
	back_off_mps = float(data.get("back_off_mps", back_off_mps))
	flee_mps = float(data.get("flee_mps", flee_mps))
	calm_s = float(data.get("calm_s", calm_s))
	accel_mps2 = float(data.get("accel_mps2", accel_mps2))
	turn_dps = float(data.get("turn_dps", turn_dps))

	for tribe in data.get("tribes", {}):
		for row in (data["tribes"][tribe] as Dictionary).get("members", []):
			var id: String = str(row.get("id", ""))
			var spot: Dictionary = row.get("spot", {})

			if id == "" or npcs.has(id):
				continue

			_add_marker({"id": id + "_spot", "kind": OWN, "npc": id, "x": float(spot.get("x", 0.0)), "z": float(spot.get("z", 0.0)), "yaw": float(spot.get("yaw", 0.0))})
			_add_npc({"id": id, "name": row.get("name", id), "role": row.get("role", "goblin"), "voice": row.get("voice", id), "outfit": "goblin:%d" % int(row.get("body", 0))}, Vector3.INF)   # no home: its own spot is all it has (and nothing goes in npc_admin.json)
			npcs[id]["tribe"] = str(tribe)


# Where feet stand at (x, z): with the walk world the dug ground or a floor, foundation or stair top within a step of `from_y` (NAN: of the
# ground); else ground_height; else `fallback` (tests with no ground).
func _feet_y(x: float, z: float, fallback: float, from_y: float = NAN) -> float:
	if walk != null:
		var base: float = float(walk.ground.call(x, z)) if walk.ground.is_valid() else fallback
		return walk.stand_y(walk.shapes_near(Vector3(x, 0.0, z)), x, z, base if is_nan(from_y) else from_y)

	return float(ground_height.call(x, z)) if ground_height.is_valid() else fallback


# --- Markers: slots so two NPCs never take one chair ---

func _marker_pos(marker: Dictionary) -> Vector3:
	var y: float = _feet_y(marker["x"], marker["z"], 0.0)
	return Vector3(marker["x"], 0.0 if is_nan(y) else y, marker["z"])


# The marker of this kind the NPC holds, else its own one (a marker row naming it in "npc": Edda's and Hob's camp spots), else the nearest free
# one to where it is (or its home) that is nobody's own; "" when none is free.
func _claim(npc: Dictionary, kind: String) -> String:
	var held: String = str(npc["claims"].get(kind, ""))

	if held != "" and markers.has(held):
		return held

	var from: Vector3 = npc["home"] if npc["home"] != Vector3.INF else npc["pos"]
	var best: String = ""
	var best_d: float = INF

	for id in _of_kind.get(kind, []):   # only this kind's markers, in the order of `markers` (the nearest-first tie-break is unchanged)
		var m: Dictionary = markers[id]

		if m["users"].size() >= int(m["slots"]) or (m["npc"] != "" and m["npc"] != npc["id"]):
			continue

		var d: float = -1.0 if m["npc"] == npc["id"] else Vector2(m["x"] - from.x, m["z"] - from.z).length()

		if d < best_d:
			best_d = d
			best = id

	if best != "":
		markers[best]["users"].append(npc["id"])
		npc["claims"][kind] = best

	return best


func _release_other(npc: Dictionary, keep_kind: String) -> void:
	for kind in npc["claims"].keys():
		if kind != keep_kind:
			var id: String = str(npc["claims"][kind])

			if markers.has(id):
				markers[id]["users"].erase(npc["id"])

			npc["claims"].erase(kind)


# --- The schedule ---

func package_of(npc: Dictionary, hour: float) -> String:
	var table: Array = npc["schedule"]
	var hold: Dictionary = {} if test_hold_off else cfg.get("test_hold", {})

	if str(npc.get("tribe", "")) != "":
		return OWN   # a tribe member keeps its camp spot, AI or not

	if npc.has("town"):
		return TOWN   # a hired town NPC follows its town's plan (server_town.gd), AI or not

	if npc.has("ghost") or npc.has("beast"):
		return ""   # a ruin's ghost stands in its ruin (server_ruins.gd moves it while it leads), AI or not; a dragon goes where server_animals moves it

	if unwell:
		return "sit" if hour >= 6.0 and hour < 21.0 else "sleep"

	if hold.has(str(npc["id"])):
		return str(hold[str(npc["id"])])

	if table.size() != 24:
		return ""

	var planned: String = str(table[int(floor(fposmod(hour + float(npc["jitter_h"]), 24.0))) % 24])

	# Rain sends outdoor packages to the nearest roofed marker; the day goes on when it stops.
	var at: Vector3 = npc["pos"] if bool(npc.get("placed", true)) else (npc["home"] if npc.get("home", Vector3.INF) != Vector3.INF else npc["pos"])   # not yet placed: its home, not the world's origin
	var rain: float = float(rain_at.call(at)) if rain_at.is_valid() else (float(rain_now.call()) if rain_now.is_valid() else 0.0)   # the rain where they are

	if rain >= float(cfg.get("shelter_rain", 0.35)) and cfg.get("shelter_from", []).has(planned):
		return "shelter"

	return planned


# A package by name (data/npcs/npcs.json packages); OWN is a tribe member's own spot.
func _package(name: String) -> Dictionary:
	if name == TOWN:
		return TOWN_PACKAGE

	return OWN_PACKAGE if name == OWN else cfg.get("packages", {}).get(name, {})


# Run the NPCs a little: dormant ones (no player within active_radius_m) are not touched; the rest tick at their rate.
func tick(delta: float) -> void:
	_t += delta

	if walk != null:
		walk.frame_start()   # this frame's way-finding time (npc_walk_world.gd path_budget_usec)
	var hour: float = float(hour_now.call()) if hour_now.is_valid() else 12.0
	var players: Array = player_positions.call() if player_positions.is_valid() else []

	if walk != null:
		_crowd_build(players)
	var active_r: float = float(cfg.get("active_radius_m", 200.0))
	var near_m: float = float(cfg.get("near_m", 60.0))
	var mid_m: float = float(cfg.get("mid_m", 120.0))
	var hz_near: float = float(cfg.get("hz_near", 10.0))
	var hz_mid: float = float(cfg.get("hz_mid", 3.0))
	var hz_far: float = float(cfg.get("hz_far", 0.5))
	# A camp NPC that rests (no move last step: on its fixed marker, no marker free, in its wagon, away, knocked out) steps at most hz_rest.
	# Nothing it does then needs 10 Hz: the next step sees a new package, a free marker or a foe within about 1 / hz_rest s (0.25 s; _due); heal and knock-out time run on dt. test_npcs cost (Lane A 7631744e: 1.195 of 1.2 ms): 56 of its 74 NPCs stood with no chair free and
	# each took a full step 10 times a second. A raid call (on_raid) wakes all at once.
	var hz_rest: float = 0.0 if rest_off or _t < _alarm_until else float(cfg.get("hz_rest", 4.0))

	for id in npcs:
		var npc: Dictionary = npcs[id]
		var at: Vector3 = npc["pos"] if npc["placed"] or players.is_empty() else _anchor(npc)   # once a tick, not once per player and axis
		var near_d: float = INF

		for p in players:
			near_d = minf(near_d, Vector2(p.x - at.x, p.z - at.z).length())

		if near_d > active_r and not bool(npc.get("town", false)):
			npc["dormant"] = true
			continue   # a hired town worker never sleeps here: it walks to its work and works with no player near (coordinator 19 Dec 2026, Lane A #2706)

		if npc["dormant"]:
			_activate(npc, hour)
			npc["dormant"] = false

		var hz: float = hz_near if near_d <= near_m else (hz_mid if near_d <= mid_m else hz_far)

		if hz_rest > 0.0 and bool(npc.get("rest", false)):
			hz = minf(hz, hz_rest)

		npc["acc"] += delta

		if not _due(npc, hz):
			continue

		var dt: float = npc["acc"]
		npc["acc"] = 0.0
		_step(npc, hour, dt)

		if npc.has("doors"):
			_town_doors(npc)   # a door it opened shuts behind it even when it stopped near it (review S4)


# True once in each 1 / hz s for this NPC, at its own offset in that time (perf thread 1 Jan 2027): every NPC's acc started at 0 and was reset
# together, so all town staff near a player planned on the same tick at 10 Hz (and all far ones on one tick every 2 s at 0.5 Hz): the whole
# town's plan cost in one tick. Offsets are given in turn by the golden ratio, so any number of NPCs spread evenly over the ticks whatever the hz
# (random offsets bunched: 40 NPCs at 0.5 Hz put 3 or more on one tick in most runs). The rate is now the hz as set: the old clock lost part of
# a tick each step (at 60 ticks a second its 10 Hz was about 8.6 Hz; at 0.1 s ticks hz_rest 4 was 3.3 Hz and hz_mid 3 was 2.5 Hz).
const STEP_PHASE_GAP := 0.6180339887
var _phases_given: int = 0


func _due(npc: Dictionary, hz: float) -> bool:
	if not npc.has("step_ph"):
		npc["step_ph"] = fmod(0.5 + float(_phases_given) * STEP_PHASE_GAP, 1.0)   # 0.5 + : no offset sits on a slot edge, where float error on exact test ticks could skip or double a slot
		_phases_given += 1

	var slot: int = floori(_t * hz + float(npc["step_ph"]))

	if slot == int(npc.get("step_slot", -1)):
		return false

	npc["step_slot"] = slot
	return true


# Where a dormant NPC counts as standing: the marker of its package now, else its home or the first marker.
func _anchor(npc: Dictionary) -> Vector3:
	if npc["placed"]:
		return npc["pos"]

	var hour: float = float(hour_now.call()) if hour_now.is_valid() else 12.0
	var pkg: Dictionary = _package(package_of(npc, hour))
	var id: String = _claim(npc, str(pkg.get("marker", ""))) if not pkg.is_empty() else ""

	if id != "":
		return Vector3(markers[id]["x"], 0.0, markers[id]["z"])

	return npc["home"] if npc["home"] != Vector3.INF else Vector3.ZERO


# A player came in range: put the NPC where its schedule says it is now (lazy resolution; nothing was simulated meanwhile).
func _activate(npc: Dictionary, hour: float) -> void:
	var pkg_name: String = package_of(npc, hour)
	var pkg: Dictionary = _package(pkg_name)
	npc["package"] = pkg_name
	var wagon: Dictionary = NpcCamp.wagon_of(str(npc["id"])) if pkg_name == "sleep" and str(npc.get("tribe", "")) == "" and not npc.has("ghost") else {}
	var id: String = _claim(npc, str(pkg.get("marker", ""))) if not pkg.is_empty() and wagon.is_empty() else ""
	_release_other(npc, str(pkg.get("marker", "")) if wagon.is_empty() else "")
	npc.erase("inside")

	if not wagon.is_empty():   # asleep in its wagon (R-NPC-CAMP-WAGONS): it is in, at its door
		var door: Vector2 = NpcCamp.wagon_door(wagon)
		npc["pos"] = Vector3(door.x, _feet_y(door.x, door.y, 0.0), door.y)
		npc["state"] = SLEEP
		npc["inside"] = true
	elif id != "":
		npc["pos"] = _marker_pos(markers[id])
		npc["heading"] = deg_to_rad(markers[id]["yaw"])
		npc["state"] = _state_code(str(pkg.get("state", "stand")))
	elif not npc["placed"]:
		var spot: Vector3 = npc["home"] if npc["home"] != Vector3.INF else Vector3.ZERO
		npc["pos"] = Vector3(spot.x, _feet_y(spot.x, spot.z, spot.y), spot.z)

	npc["placed"] = true
	npc.erase("way")   # routes are planned again from where it now stands (_way_walk)
	npc.erase("way_goal")
	npc.erase("way_held_until")
	npc.erase("chore")   # a tribe member woken by a player comes in at its own spot and starts its round afresh
	npc.erase("fleeing")
	npc.erase("flee_by")
	npc["away"] = bool(npc.get("visitor", false)) and not (visiting.is_valid() and bool(visiting.call(str(npc["id"]))))   # a travelling merchant off his day is away from his first moment (G15 slice 2)
	npc["speed"] = 0.0


func _state_code(name: String) -> int:
	return SLEEP if name == "sleep" else (SIT if name == "sit" else STAND)


func _step(npc: Dictionary, hour: float, dt: float) -> void:
	ticks_run += 1
	npc["rest"] = false   # set again below where this step left it standing still (tick: hz_rest)
	var pkg_name: String = package_of(npc, hour)
	var pkg: Dictionary = _package(pkg_name)

	if pkg_name != npc["package"]:
		npc["package"] = pkg_name
		npc.erase("task")   # a new package starts at its marker (_step_busy)
		_release_other(npc, str(pkg.get("marker", "")))

		if npc["state"] != WALK:
			npc["state"] = STAND

	if pkg.is_empty():
		npc["rest"] = true
		return

	if bool(npc.get("visitor", false)):   # G15 slice 2: off on his road (not drawn, no talk) but on his visit; he comes and goes at his post
		var here: bool = visiting.is_valid() and bool(visiting.call(str(npc["id"])))

		if not here:
			npc["away"] = true
			npc["speed"] = 0.0
			npc["state"] = STAND
			npc["rest"] = true
			return

		if bool(npc.get("away", false)):
			npc["away"] = false
			var post: String = _claim(npc, str(pkg.get("marker", "")))

			if post != "":
				npc["pos"] = _marker_pos(markers[post])   # his cart is at his post when he is seen: no walk in from the road
				npc["heading"] = deg_to_rad(markers[post]["yaw"])

	var defence: Dictionary = cfg.get("camp_defence", {})   # every NPC heals (a hit townsperson too, G7 slice 2), not only the camp's fighters
	npc["hp"] = minf(float(npc.get("hp", 100.0)) + float(defence.get("heal_per_s", 0.03)) * dt, float(defence.get("hp", 100.0)))

	if float(npc.get("out_s", 0.0)) > 0.0:   # knocked out (knock_out): it lies there, drawn lying as asleep, until it wakes
		npc["out_s"] = float(npc["out_s"]) - dt
		npc["state"] = SLEEP

		if float(npc["out_s"]) <= 0.0:
			npc.erase("out_s")
			npc["state"] = STAND
		else:
			npc["rest"] = true

		return
	var tribe: bool = str(npc.get("tribe", "")) != ""

	if npc.has("town"):   # its town's plan, never the starter camp's defence (that would send it running to Hob's tree)
		if str(npc.get("role", "")) == "guard" and not bool(npc.get("away", false)) and _guard_fight(npc, dt):
			return   # a town guard on duty meets a foe near him (thread pick, open to Dave)

		_step_chore(npc, town_plan.call(npc) if town_plan.is_valid() else {}, dt)
		return

	if not tribe and not npc.has("ghost") and _defend(npc, dt):
		npc.erase("inside")   # out of its wagon to fight or to the tree, and seen (R-NPC-CAMP-WAGONS); it goes back in after
		return

	if tribe and not bool(npc.get("away", false)) and wary.is_valid() and _step_wary(npc, wary.call(npc), dt):   # out hunting, it is not there to see anyone
		return

	if tribe and chores.is_valid():
		_step_chore(npc, chores.call(npc, _t), dt)
		return

	if not tribe and not npc.has("ghost") and _step_wagon_sleep(npc, pkg_name, dt):
		return

	var id: String = _claim(npc, str(pkg.get("marker", "")))

	if id == "":
		npc["state"] = STAND
		npc["rest"] = true   # no marker free: it tries again at hz_rest
		return

	var marker: Dictionary = markers[id]

	if float(pkg.get("roam_m", 0.0)) > 0.0:
		_step_busy(npc, id, pkg, dt)
		return

	var target: Vector3 = Vector3(marker["x"], 0.0, marker["z"])
	var r: Dictionary = _walk_step(npc, target, _walk_mps(npc), dt, float(cfg.get("arrive_m", 0.4)))

	if r["arrived"]:
		npc["pos"] = _marker_pos(marker)
		npc["heading"] = deg_to_rad(marker["yaw"])
		npc["state"] = _state_code(str(pkg.get("state", "stand")))
		npc["stuck"] = 0
		npc["rest"] = true
		_watch(npc, npc.get("look", Vector3.INF))
	elif r["moved"]:
		npc["pos"] = r["pos"]
		npc["heading"] = r["heading"]
		npc["state"] = WALK
		npc["stuck"] = 0
	else:
		npc["stuck"] += 1
		npc["state"] = STAND

		if npc["stuck"] >= 20:   # boxed in for a while: put it on its marker rather than leave it standing in a wall
			npc["pos"] = _marker_pos(marker)
			npc["stuck"] = 0


# Sleeping in the wagon (Dave 11 Dec 2026, R-NPC-CAMP-WAGONS: "they should be sleeping inside their wagons"): in its sleep package an NPC with
# a wagon (NpcCamp.wagon_of) walks to its door and goes in; inside it is not sent to anyone (rows_near), so no bed is drawn on the ground. When
# its sleep is over it steps out at the door. True when that decided this step.
func _step_wagon_sleep(npc: Dictionary, pkg_name: String, dt: float) -> bool:
	if pkg_name != "sleep":
		npc.erase("inside")   # awake: it comes out at its door
		return false

	if bool(npc.get("inside", false)):
		npc["state"] = SLEEP
		npc["rest"] = true
		return true

	var w: Dictionary = NpcCamp.wagon_of(str(npc["id"]))

	if w.is_empty():
		return false

	var door: Vector2 = NpcCamp.wagon_door(w)
	var r: Dictionary = _walk_step(npc, Vector3(door.x, 0.0, door.y), _walk_mps(npc), dt, float(cfg.get("arrive_m", 0.4)))

	if r["arrived"] or int(npc.get("stuck", 0)) >= 20:   # boxed in on the way: it is in all the same
		npc["inside"] = true
		npc["state"] = SLEEP
		npc["stuck"] = 0
	elif r["moved"]:
		npc["pos"] = r["pos"]
		npc["heading"] = r["heading"]
		npc["state"] = WALK
		npc["stuck"] = 0
	else:
		npc["stuck"] = int(npc.get("stuck", 0)) + 1
		npc["state"] = STAND

	return true


# --- Camp life (Dave 6 Dec 2026, R-NPC-CAMP-LIFE: "they should walk around their campsites mostly. Look like they are working on stuff.
# Have seats to sit on from time to time near the fire") ---
# A package with roam_m (npcs.json camp_life) keeps its NPC busy round its marker: at the marker itself as the package says, on a seat by the
# camp fire (SIT, facing it), or at a task spot near the marker (WORK: npc_view.gd plays one of the NPC's own busy clips). It picks again
# every busy_s; its first pick in a package is the marker. The seat ring is round the town camp fire nearest the marker (a caravan household
# sits at its own). shortcut: a task spot is any open ground near the marker.
func _step_busy(npc: Dictionary, marker_id: String, pkg: Dictionary, dt: float) -> void:
	var marker: Dictionary = markers[marker_id]
	var task: Dictionary = npc.get("task", {})

	if task.is_empty() or str(task.get("for", "")) != marker_id or _t >= float(task["until"]) or int(npc.get("stuck", 0)) >= 20:
		task = _pick_task(npc, marker_id, float(pkg.get("roam_m", 0.0)), task.is_empty() or str(task.get("for", "")) != marker_id or int(npc.get("stuck", 0)) >= 20)
		npc["task"] = task
		npc["stuck"] = 0

	var r: Dictionary = _walk_step(npc, task["pos"], _walk_mps(npc), dt, float(cfg.get("arrive_m", 0.4)))

	if r["arrived"]:
		var kind: String = str(task["kind"])
		npc["pos"] = _marker_pos(marker) if kind == "post" else (Vector3(task["pos"].x, _feet_y(task["pos"].x, task["pos"].z, r["pos"].y), task["pos"].z) if kind == "seat" else r["pos"])   # right on its fixed chair
		npc["heading"] = deg_to_rad(marker["yaw"]) if kind == "post" else float(task["heading"])
		npc["state"] = _state_code(str(pkg.get("state", "stand"))) if kind == "post" else (SIT if kind == "seat" else (WORK if kind == "task" else STAND))   # "stand": warming at the fire, stretching, watching the birds
		npc["stuck"] = 0
		npc["rest"] = true   # at its spot till the task's until: a new pick at most 1 / hz_rest s late

		if kind == "post":
			_watch(npc, npc.get("look", Vector3.INF))
	elif r["moved"]:
		npc["pos"] = r["pos"]
		npc["heading"] = r["heading"]
		npc["state"] = WALK
		npc["stuck"] = 0
	else:
		npc["stuck"] = int(npc.get("stuck", 0)) + 1   # boxed in: it picks again (the marker) after a while
		npc["state"] = STAND

		if int(npc["stuck"]) >= 20 and str(task["kind"]) == "post":   # boxed in on the way to its own marker: put it there rather than leave it in a wall
			npc["pos"] = _marker_pos(marker)


# Where a busy NPC goes next: {for, kind "post" | "seat" | "task" (WORK at its wagon or animals) | "stand", pos, heading, until}.
func _pick_task(npc: Dictionary, marker_id: String, roam: float, first: bool) -> Dictionary:
	var life: Dictionary = cfg.get("camp_life", {})
	var span: Array = life.get("busy_s", [40.0, 90.0])
	var marker: Dictionary = markers[marker_id]
	var home: Vector2 = Vector2(float(marker["x"]), float(marker["z"]))
	var task: Dictionary = {"for": marker_id, "kind": "post", "pos": Vector3(home.x, 0.0, home.y), "heading": deg_to_rad(marker["yaw"]), "until": _t + randf_range(float(span[0]), float(span[1]))}   # luck-exempt: camp NPC idle work, no player takes part
	var roll: float = randf()   # luck-exempt: camp NPC idle work, no player takes part
	var fire: Vector2 = Vector2(INF, INF)   # the nearest of the town's camp fires: Edda and Hob's, or the household's own (R-WORLD-VENDOR-SHELTER)
	var fires: Array = NpcCamp.fires()

	for k in mini(NpcCamp.town_fires(), fires.size()):
		var at: Vector2 = Vector2(float(fires[k]["x"]), float(fires[k]["z"]))

		if not fire.is_finite() or at.distance_to(home) < fire.distance_to(home):
			fire = at

	if first or roll < float(life.get("post_share", 0.35)):
		return task

	var seat: Dictionary = NpcCamp.seat_of(str(npc["id"]))   # its own chair by its fire, always where it stands (R-NPC-CAMP-WAGONS)

	if roll < float(life.get("post_share", 0.35)) + float(life.get("seat_share", 0.25)) and not seat.is_empty() and (seat["fire"] as Vector2).distance_to(home) <= float(life.get("seat_reach_m", 45.0)):
		task["kind"] = "seat"
		task["pos"] = Vector3(float(seat["x"]), 0.0, float(seat["z"]))
		task["heading"] = float(seat["heading"])
		return task

	# Real things to do, never work mimed at empty ground (Dave 11 Dec 2026, R-NPC-CAMP-WAGONS): at its wagon (adjusting things, the barrel, the
	# storage: WORK facing it), at its draught animals (brushing, tending: WORK facing them), warming its hands or back at the fire (STAND), or a
	# stretch and a look round, at the birds (STAND, a few steps from its post).
	var wagon: Dictionary = NpcCamp.wagon_of(str(npc["id"]))
	var pick: float = randf()   # luck-exempt: camp NPC idle work, no player takes part
	var wagon_share: float = float(life.get("wagon_share", 0.35))
	var draft_share: float = float(life.get("draft_share", 0.2))
	var warm_share: float = float(life.get("warm_share", 0.25))

	if not wagon.is_empty() and pick < wagon_share:
		var door: Vector2 = NpcCamp.wagon_door(wagon) + Vector2.from_angle(randf() * TAU) * 0.4   # luck-exempt: camp NPC idle work, no player takes part
		task["kind"] = "task"
		task["pos"] = Vector3(door.x, 0.0, door.y)
		task["heading"] = (Vector2(float(wagon["x"]), float(wagon["z"])) - door).angle()
		return task

	if not wagon.is_empty() and not (wagon["draft"] as Array).is_empty() and pick < wagon_share + draft_share:
		var flank: Vector2 = (wagon["draft"] as Array)[randi() % (wagon["draft"] as Array).size()]   # luck-exempt: camp NPC idle work, no player takes part
		task["kind"] = "task"
		task["pos"] = Vector3(flank.x, 0.0, flank.y)
		task["heading"] = _flank_heading(wagon, flank)
		return task

	var own_fire: Vector2 = fire   # the fire nearest its post: Edda warms at the town fire, not at her household wagon's

	if own_fire.is_finite() and own_fire.distance_to(home) <= float(life.get("seat_reach_m", 45.0)) and pick < wagon_share + draft_share + warm_share:
		var round_at: float = randf() * TAU   # luck-exempt: camp NPC idle work, no player takes part
		var spot_at: Vector2 = own_fire + Vector2.from_angle(round_at) * float(life.get("warm_m", 1.4))
		task["kind"] = "stand"
		task["pos"] = Vector3(spot_at.x, 0.0, spot_at.y)
		task["heading"] = (own_fire - spot_at).angle() + (PI if randf() < 0.4 else 0.0)   # hands to the fire, or its back   # luck-exempt: camp NPC idle work, no player takes part
		return task

	var spot: Vector2 = home + Vector2.from_angle(randf() * TAU) * randf_range(1.0, maxf(roam, 1.0))   # luck-exempt: camp NPC idle work, no player takes part
	task["kind"] = "stand"
	task["pos"] = Vector3(spot.x, 0.0, spot.y)
	task["heading"] = randf() * TAU   # luck-exempt: camp NPC idle work, no player takes part
	return task


# Facing a draught animal from its flank spot: toward the line the animals stand on (the wagon's axis past its tongue).
static func _flank_heading(wagon: Dictionary, flank: Vector2) -> float:
	var axis: Vector2 = Vector2.from_angle(-float(wagon["yaw"]))   # the wagon's +x on the ground (Basis(UP, yaw) turns +x to (cos, -sin))
	var centre: Vector2 = Vector2(float(wagon["x"]), float(wagon["z"]))
	var along: float = (flank - centre).dot(axis)
	var on_line: Vector2 = centre + axis * along
	return (on_line - flank).angle()


# --- Camp defence (Dave 6 Dec 2026, R-NPC-CAMP-LIFE: "those with fighting skills will grab weapons and fight off the Goblins", "like a militarily
# trained unit standing back to back or side by side", "can be hurt but they can never be killed", "If they get hurt they should limp, move slow") ---
# npcs.json camp_defence: a hostile kind within raid_m of an NPC starts the fight. The fighters line up side by side (gap_m apart, stand_m off the foe,
# facing it) and strike every strike_s; a foe within reach_m wounds them foe_dps a second, never below 1 hp. The others go to the camp tree. Health
# comes back heal_per_s; under hurt_share an NPC is hurt: hurt_speed of its walk and HURT_BIT on its row.
# shortcut: no shout sound yet (npc_view shows the shout as words); fighters strike the nearest foe only.

func _walk_mps(npc: Dictionary) -> float:
	return float(cfg.get("walk_mps", 1.4)) * (float(cfg.get("camp_defence", {}).get("hurt_speed", 0.5)) if hurt(npc) else 1.0)


func hurt(npc: Dictionary) -> bool:
	var d: Dictionary = cfg.get("camp_defence", {})
	return float(npc.get("hp", 100.0)) < float(d.get("hp", 100.0)) * float(d.get("hurt_share", 0.5))


# A blow on an NPC (the same hook for whatever hits one): health drops but never below 1.
func hit_npc(id: String, amount: float) -> void:
	if npcs.has(id):
		npcs[id]["hp"] = maxf(float(npcs[id].get("hp", 100.0)) - amount, 1.0)


# Knocked out (NPC same rules, Dave 23 Dec 2026: as a player's faint, then waking): the NPC lies where it is for `seconds` (the longer of a
# knock-out under way and this one); no plan runs and it does not move. Not killed: an NPC never dies (a limit; a crushed player can).
func knock_out(id: String, seconds: float) -> void:
	if npcs.has(id) and seconds > 0.0:
		npcs[id]["out_s"] = maxf(float(npcs[id].get("out_s", 0.0)), seconds)
		npcs[id]["rest"] = false


# The NPC a melee blow from `origin` along `dir` reaches first within `reach` (as ServerTribes.member_along), "" for none; only ids `accept`
# answers true for (G7 slice 2: a townsperson). Dormant, unplaced, hidden, away and inside (asleep in a wagon) NPCs are not there.
func npc_along(origin: Vector3, dir: Vector3, reach: float, accept: Callable) -> String:
	var flat: Vector2 = Vector2(dir.x, dir.z).normalized()
	var best: String = ""
	var best_d: float = reach

	for id in npcs:
		var npc: Dictionary = npcs[id]

		if bool(npc.get("dormant", false)) or not bool(npc.get("placed", true)) or bool(npc.get("hidden", false)) or bool(npc.get("away", false)) or bool(npc.get("inside", false)):
			continue

		var to: Vector2 = Vector2(npc["pos"].x - origin.x, npc["pos"].z - origin.z)
		var d: float = to.length()

		if d <= best_d and (d < 0.6 or to.normalized().dot(flat) > 0.82) and absf(npc["pos"].y - origin.y) < 3.5 and bool(accept.call(str(id))):
			best_d = d
			best = str(id)

	return best


# A blow on a townsperson at `at` (ServerItems.town_harm, G7 slice 3): for `seconds` every on-duty town guard within camp_defence raid_m
# of it comes and stands off it, facing it (_guard_fight; foe id -1: he never strikes a player). The newest spot in reach wins. A real foe
# within raid_m of the guard always comes first, so a guard called to an attack on a Friend (G7 slice 4) fights the animal once near it.
var _warns: Array = []   # [{pos, until}] of recent blows


func warn(at: Vector3, seconds: float = 30.0, reach: float = 0.0) -> void:
	_warns = _warns.filter(func(w): return float(w["until"]) > _t)
	_warns.append({"pos": at, "until": _t + seconds, "reach": reach})   # reach 0: camp_defence raid_m; G7 slice 4: a Friend of the town calls from defend_m

	for npc in npcs.values():
		if str(npc.get("role", "")) == "guard":
			npc["look_t"] = 0.0   # heard at once


func _warn_near(at: Vector3, reach: float) -> Dictionary:
	for i in range(_warns.size() - 1, -1, -1):
		if float(_warns[i]["until"]) > _t and _flat(_warns[i]["pos"], at) <= maxf(reach, float(_warns[i].get("reach", 0.0))):
			return _warns[i]

	return {}


# THE raid entry point (R-NPC-CAMP-LIFE): something that means harm to the camp is coming from `centre` (the roving goblin bands'
# raiders.on_raid passes its band's centre and the peer it hunts). For alarm_s every camp NPC within alarm_m of it takes up the defence:
# the fighters form their line alarm_out_m out from the camp tree toward it and the others go to the tree, until a real foe comes in reach
# (threats) or the alarm runs out.
func on_raid(centre: Vector3, _peer: int = -1) -> void:
	_alarm = centre
	_alarm_until = _t + float(cfg.get("camp_defence", {}).get("alarm_s", 60.0))

	for npc in npcs.values():
		npc["look_t"] = 0.0   # the call is heard at once: everyone looks up on its next step (a sleeper comes out of its wagon then)


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# True when the camp's fight decided this NPC's step.
func _defend(npc: Dictionary, dt: float) -> bool:
	var d: Dictionary = cfg.get("camp_defence", {})

	if d.is_empty():
		return false

	if not threats.is_valid() and _t >= _alarm_until:
		return false

	npc["look_t"] = float(npc.get("look_t", 0.0)) - dt

	if float(npc["look_t"]) <= 0.0:   # it looks about twice a second (the animal list is the whole wild near the players)
		npc["look_t"] = float(d.get("look_s", 0.5))
		npc["foe"] = {}

		for t in (threats.call(npc["pos"], float(d.get("raid_m", 25.0))) if threats.is_valid() else []):   # a raid called with no animal list (a test) still alarms
			if (d.get("hostile", []) as Array).has(str(t["sp"])) and (npc["foe"].is_empty() or _flat(t["pos"], npc["pos"]) < _flat(npc["foe"]["pos"], npc["pos"])):
				npc["foe"] = t

		if npc["foe"].is_empty() and _t < _alarm_until and _flat(_alarm, npc["pos"]) <= float(d.get("alarm_m", 80.0)):
			npc["foe"] = {"id": -1, "sp": "raid", "pos": _alarm}   # called, not yet seen

	var foe: Dictionary = npc.get("foe", {})
	var foe_d: float = _flat(foe["pos"], npc["pos"]) if not foe.is_empty() else INF

	if foe.is_empty():
		npc.erase("raid")
		return false

	npc["raid"] = true

	if not (d.get("fighters", []) as Array).has(str(npc["id"])):
		var tree: Vector2 = NpcCamp.tree_spot()
		var r: Dictionary = _walk_step(npc, Vector3(tree.x, 0.0, tree.y), _walk_mps(npc) * 1.5, dt, 2.0)
		npc["pos"] = r["pos"]
		npc["heading"] = r["heading"] if r["moved"] else _facing(npc["pos"], foe["pos"], npc["heading"])
		npc["state"] = WALK if r["moved"] else STAND
		return true

	# The fighters near this foe, in a fixed order, share one line across its path: side by side, facing it.
	var team: Array = []

	for other in npcs.values():
		if bool(other.get("raid", false)) and (d.get("fighters", []) as Array).has(str(other["id"])) and Vector2(other["pos"].x - foe["pos"].x, other["pos"].z - foe["pos"].z).length() <= float(d.get("raid_m", 25.0)):
			team.append(str(other["id"]))

	team.sort()
	var tree2: Vector2 = NpcCamp.tree_spot()
	var centre: Vector3 = foe["pos"]
	var back: Vector3 = Vector3(tree2.x - centre.x, 0.0, tree2.y - centre.z)
	back = back.normalized() if back.length() > 0.1 else Vector3(1.0, 0.0, 0.0)

	if int(foe["id"]) == -1:   # a called raid: the line stands out from the tree toward it, and waits there
		centre = Vector3(tree2.x, centre.y, tree2.y) - back * (float(d.get("alarm_out_m", 4.0)) + float(d.get("stand_m", 1.6)))

	var side: Vector3 = Vector3(-back.z, 0.0, back.x)
	var k: float = float(team.find(str(npc["id"]))) - float(team.size() - 1) * 0.5
	var spot: Vector3 = centre + back * float(d.get("stand_m", 1.6)) + side * k * float(d.get("gap_m", 1.2))
	var step: Dictionary = _walk_step(npc, spot, _walk_mps(npc) * 1.5, dt, 0.5)
	npc["pos"] = step["pos"]
	npc["heading"] = _facing(npc["pos"], foe["pos"], npc["heading"])
	npc["state"] = WALK if step["moved"] and not step["arrived"] else GUARD

	if int(foe["id"]) != -1 and foe_d <= float(d.get("reach_m", 3.0)):
		hit_npc(str(npc["id"]), float(d.get("foe_dps", 4.0)) * dt)
		npc["blow_t"] = float(npc.get("blow_t", 0.0)) + dt

		if float(npc["blow_t"]) >= float(d.get("strike_s", 1.6)):
			npc["blow_t"] = 0.0

			if strike.is_valid():
				strike.call(foe["id"], float(d.get("damage", 15.0)))

	return true


# A town guard on duty (town.json guards; Dave 20 Dec 2026: guards keep the peace): a hostile kind (camp_defence.hostile) within raid_m of
# him, or a called raid (on_raid) within alarm_m, and he goes to stand_m off it, facing it, and strikes as a camp fighter does (never below 1
# hp). True when that decided his step. No camp tree: he stands his ground, he does not fall back.
func _guard_fight(npc: Dictionary, dt: float) -> bool:
	var d: Dictionary = cfg.get("camp_defence", {})

	if d.is_empty():
		return false

	npc["look_t"] = float(npc.get("look_t", 0.0)) - dt

	if float(npc["look_t"]) <= 0.0:
		npc["look_t"] = float(d.get("look_s", 0.5))
		npc["foe"] = {}

		for th in (threats.call(npc["pos"], float(d.get("raid_m", 25.0))) if threats.is_valid() else []):
			if (d.get("hostile", []) as Array).has(str(th["sp"])) and (npc["foe"].is_empty() or _flat(th["pos"], npc["pos"]) < _flat(npc["foe"]["pos"], npc["pos"])):
				npc["foe"] = th

		if npc["foe"].is_empty() and _t < _alarm_until and _flat(_alarm, npc["pos"]) <= float(d.get("alarm_m", 80.0)):
			npc["foe"] = {"id": -1, "sp": "raid", "pos": _alarm}

		var w: Dictionary = _warn_near(npc["pos"], float(d.get("raid_m", 25.0))) if npc["foe"].is_empty() else {}

		if not w.is_empty():
			npc["foe"] = {"id": -1, "sp": "warn", "pos": w["pos"]}   # a blow on a townsperson: he comes and faces it, never strikes (G7 slice 3)

	var foe: Dictionary = npc.get("foe", {})

	if foe.is_empty():
		npc.erase("raid")
		return false

	npc["raid"] = true
	var away: Vector3 = npc["pos"] - foe["pos"]
	away.y = 0.0
	away = away.normalized() if away.length() > 0.1 else Vector3(1.0, 0.0, 0.0)
	var spot: Vector3 = foe["pos"] + away * float(d.get("stand_m", 1.6))
	var step: Dictionary = _walk_step(npc, spot, _walk_mps(npc) * 1.5, dt, 0.5)
	npc["pos"] = step["pos"]
	npc["heading"] = _facing(npc["pos"], foe["pos"], npc["heading"])
	npc["state"] = WALK if step["moved"] and not step["arrived"] else GUARD

	if int(foe["id"]) != -1 and _flat(foe["pos"], npc["pos"]) <= float(d.get("reach_m", 3.0)):
		hit_npc(str(npc["id"]), float(d.get("foe_dps", 4.0)) * dt)
		npc["blow_t"] = float(npc.get("blow_t", 0.0)) + dt

		if float(npc["blow_t"]) >= float(d.get("strike_s", 1.6)):
			npc["blow_t"] = 0.0

			if strike.is_valid():
				strike.call(foe["id"], float(d.get("damage", 15.0)))

	return true


# A tribe member near players (ServerTribes.avoid): true when that decided this step. From a character who struck one it runs into the cave
# mouth and out of sight, and comes out calm_s after that character has gone; from one too near it backs off, eyes on them; at a weapon in hand
# it stands its ground facing them (GUARD); just outside its keep distance it holds still watching. Otherwise its chores go on (false), and it
# watches anyone inside watch_m. Every move is eased (_move).
func _step_wary(npc: Dictionary, w: Dictionary, dt: float) -> bool:
	npc["look"] = w.get("look", Vector3.INF)
	var goal: Vector3 = w.get("hide", w.get("goal", Vector3.INF))

	if goal != Vector3.INF or bool(w.get("guard", false)) or bool(w.get("hold", false)):
		(npc.get("chore", {}) as Dictionary).erase("by")   # held up by a player: the chore walk's give-up clock starts again afterwards

	if goal == Vector3.INF:
		if bool(npc.get("hidden", false)):   # nobody angry near any more: after calm_s it comes out of the mouth where it went in, and walks back to its round
			if not npc.has("out_at"):
				npc["out_at"] = _t + calm_s

			if _t < float(npc["out_at"]):
				return true

			npc["hidden"] = false
			npc.erase("out_at")
			npc.erase("chore")
			npc["speed"] = 0.0

		if bool(w.get("guard", false)):
			_halt(npc, dt)
			npc["state"] = GUARD
			_turn_to(npc, npc["look"], dt)
			return true

		if bool(w.get("hold", false)):
			_halt(npc, dt)
			npc["state"] = STAND
			_turn_to(npc, npc["look"], dt)
			return true

		return false

	npc.erase("out_at")

	if bool(npc.get("hidden", false)):
		return true   # in the cave: it stays out of sight until the angry character goes

	(npc.get("chore", {}) as Dictionary).erase("here")   # pushed off its rest spot: it walks back to it when left alone

	if w.has("hide"):
		if not bool(npc.get("fleeing", false)):
			npc["fleeing"] = true   # ServerTribes.avoid keeps it running until it is in the mouth
			npc["flee_by"] = _t + 2.0 * Vector2(npc["pos"].x - goal.x, npc["pos"].z - goal.z).length() / maxf(flee_mps, 0.1) + 10.0
		elif _t > float(npc.get("flee_by", INF)):
			npc.erase("fleeing")   # it cannot get there: it stops running, and runs again only while a striker is near
			npc.erase("flee_by")

	var r: Dictionary = _move(npc, goal, flee_mps if w.has("hide") else back_off_mps, dt, Vector3.INF if w.has("hide") else npc["look"])   # backing off it keeps its eyes on the player

	if w.has("hide") and (r["arrived"] or Vector2(npc["pos"].x - goal.x, npc["pos"].z - goal.z).length() <= 1.0):
		npc["hidden"] = true
		npc["away"] = false
		npc.erase("fleeing")
		npc.erase("flee_by")

	return true


# S5 (NPC_PATHING_PLAN.md 3.1, upper floors): true when the walk world stands him within a step of the town's scripted floor height (a built
# floor, the upper storey, a stair run). His feet go to that stand. False (no walk world, the pieces not there or a plan that does not match
# them): the scripted floor_y walk as before.
func _walk_floor(npc: Dictionary, floor_y: float) -> bool:
	if walk == null:
		return false

	var at: Vector3 = npc["pos"]
	var stand: float = walk.stand_y(walk.shapes_near(at), at.x, at.z, at.y)   # from his own feet: one on the ground under the upper floor is not lifted onto it

	if absf(stand - floor_y) > NpcWalkWorld.STEP_UP_M:
		return false

	npc["pos"].y = stand
	return true


# A tribe member's round (ServerTribes.chore_plan): walk to a point, gather or tend there (WORK), rest at its spot, or be away hunting (not sent).
func _step_chore(npc: Dictionary, plan: Dictionary, dt: float) -> void:
	npc["away"] = bool(plan.get("away", false))
	npc["bed"] = str(plan.get("bed", "")) if bool(plan.get("sleep", false)) else ""   # "roll" (in the open) or "frame" (a real bed): how npc_view draws the sleeper (QA #214)

	if plan.has("floor_y") and _walk_floor(npc, float(plan["floor_y"])):
		npc.erase("floor_y")   # S5: the built floor or stairs are under him there: he walks the real pieces (walls, stairs sides) like a player
	elif plan.has("floor_y"):   # a town worker inside the inn: its floor, the stairs rising under him (server_town._floor_y); no piece there
		npc["floor_y"] = float(plan["floor_y"])

		if not npc.has("floor_gh"):
			npc["floor_gh"] = func(_x, _z): return float(npc.get("floor_y", 0.0))

		npc["pos"].y = float(plan["floor_y"])
	elif npc.has("floor_y"):
		npc.erase("floor_y")
		npc["pos"].y = _feet_y(npc["pos"].x, npc["pos"].z, npc["pos"].y, npc["pos"].y)   # out of the door: back on the ground (gate review #2799: a 0.6 m drop was refused, he stood stuck)

	if npc["away"]:
		npc["speed"] = 0.0
		npc["state"] = STAND
		return

	if plan.has("goal"):
		_chore_walk(npc, plan["goal"], float(plan.get("mps", 1.1)), dt)
		return

	npc.erase("detour")
	npc.erase("goal_was")
	_halt(npc, dt)

	if bool(plan.get("sit", false)) and plan.get("seat") is Vector3 and Vector2((plan["seat"] as Vector3).x - npc["pos"].x, (plan["seat"] as Vector3).z - npc["pos"].z).length() <= 1.6:
		npc["pos"] = Vector3((plan["seat"] as Vector3).x, npc["pos"].y, (plan["seat"] as Vector3).z)   # onto his seat spot, at his own (edited) ground height, as a player's E does (Dave 2 Jan 2027: two to a bench, the left side first; a player sees the spot taken)

	npc["state"] = SLEEP if bool(plan.get("sleep", false)) else (SIT if bool(plan.get("sit", false)) else (WORK if bool(plan.get("work", false)) else STAND))   # a town worker camping at night, or on a bench making tools (server_town.gd plan)
	var look: Vector3 = npc.get("look", Vector3.INF)
	_turn_to(npc, look if look != Vector3.INF else plan.get("face", Vector3.INF), dt)   # nervous: anyone inside watch_m is watched, even over a chore


# One eased step toward `goal` at up to `top` m/s: the speed rises and falls by accel_mps2 (and slows into the stop), the heading turns at
# most turn_dps toward the way it walks, or toward `look` (backing off, it keeps facing the player). Steering.step's answer.
# A chore walk (town workers): Steering tries only up to 90 degrees off the line, so a building or a bank round the walker boxes it in (Lane A
# #2738: the sawyer stood all night at the sawmill, 283 m from the camp). No step nearer the goal for detour_after_s: it walks to a point
# detour_m to one side and back (the other side the next time), then on to the goal. It walks round; it never jumps (Dave: no teleporting).
# Each pair of tries goes wider, up to detour_most_m, and each side leg has time to end; at the goal the count starts again.
func _chore_walk(npc: Dictionary, goal: Vector3, top: float, dt: float) -> void:
	if walk != null and not npc.has("floor_y") and _way_walk(npc, goal, top, dt):
		return

	if npc.has("round") and str(npc.get("round_for", "")) == str(goal):
		_round_walk(npc, goal, top, dt)
		return

	npc.erase("round")
	var detour: Vector3 = npc.get("detour", Vector3.INF)
	var r: Dictionary = _move(npc, detour if detour != Vector3.INF else goal, top, dt, Vector3.INF, goal)   # the real goal: a side point or a coarse cell inside a building opens no wall
	var d: float = Vector2(goal.x - npc["pos"].x, goal.z - npc["pos"].z).length()

	if d < 0.5:
		npc.erase("sides")   # there: the next blocked walk starts narrow again (Lane A d23e9ba4: the count grew all run)
		npc.erase("round_for")
		return   # there

	if detour != Vector3.INF:
		npc["detour_s"] = float(npc.get("detour_s", 0.0)) + dt

		if r["arrived"] or float(npc["detour_s"]) > float(npc.get("detour_most_s", cfg.get("detour_s", 20.0))):
			npc.erase("detour")   # at the side point (or long enough on the way): the goal again
			npc["best_d"] = d
			npc["slow_s"] = 0.0

		return

	if d < float(npc.get("best_d", INF)) - 0.5 or str(npc.get("goal_was", "")) != str(goal):
		npc["best_d"] = d   # nearer the goal (or a new goal): on its way
		npc["slow_s"] = 0.0
		npc["goal_was"] = str(goal)
		return

	npc["slow_s"] = float(npc.get("slow_s", 0.0)) + dt

	if float(npc["slow_s"]) < float(cfg.get("detour_after_s", 6.0)):
		return

	if str(npc.get("round_for", "")) != str(goal):   # once for each goal: a way round on the ground's own cells; none, the side tries
		if walk != null and not walk.has_budget():
			return   # this frame's route time is spent: next step (its many water reads, Lane A 8e8775c3 p99)

		npc["round_for"] = str(goal)
		var round_t: int = Time.get_ticks_usec()
		var way: Array = _round_path(npc["pos"], goal)

		if walk != null:
			walk.charge(Time.get_ticks_usec() - round_t)

		if not way.is_empty():
			npc["round"] = way
			npc["round_s"] = 0.0
			npc.erase("round_best")
			npc.erase("round_slow_s")
			var way_m: float = Vector2(way[0].x - npc["pos"].x, way[0].z - npc["pos"].z).length()

			for k in range(1, way.size()):
				way_m += Vector2(way[k].x - way[k - 1].x, way[k].z - way[k - 1].z).length()   # cells can be larger with the walk world on

			npc["round_most_s"] = maxf(30.0, 2.0 * way_m / maxf(top, 0.1))
			npc["slow_s"] = 0.0
			return

	npc["sides"] = int(npc.get("sides", 0)) + 1
	var m: float = minf(float(cfg.get("detour_m", 8.0)) * (1.0 + floorf((float(npc["sides"]) - 1.0) / 2.0)), float(cfg.get("detour_most_m", 96.0)))   # each pair of tries goes wider, up to detour_most_m
	npc["detour_most_s"] = maxf(float(cfg.get("detour_s", 20.0)), 1.7 * m / maxf(top, 0.1))   # time to walk the whole side leg (Lane A d23e9ba4: 20 s cut every leg near 26 m; Cedric stayed 12 days behind a pond)
	var line: Vector2 = Vector2(goal.x - npc["pos"].x, goal.z - npc["pos"].z).normalized()
	var side: Vector2 = line.orthogonal() * (m if int(npc["sides"]) % 2 == 1 else -m)
	var to: Vector2 = Vector2(npc["pos"].x, npc["pos"].z) + side - line * m * 0.5
	npc["detour"] = Vector3(to.x, npc["pos"].y, to.y)
	npc["detour_s"] = 0.0
	npc["slow_s"] = 0.0


# A town walk by a route round what stands in the way (npc_walk_world.way: walls, buildings, trees, log piles; plan 3.4, 3.7). A new goal (more
# than WAY_NEW_M from the last) gets a route; a corner not neared for WAY_STUCK_S gets a new route from where it stands. False when routes have
# failed WAY_FAILS times for this goal: the old side tries and coarse cells take over (_chore_walk), still on the solid world.
const WAY_NEW_M := 1.5
const WAY_STUCK_S := 3.0
const WAY_FAILS := 3
const WAY_REACH_M := 2.0   # a player's E reach: a goal inside something is worked from the nearest open spot this near (plan 3.4 item 5)
const WAY_HOLD_S := 10.0


func _way_walk(npc: Dictionary, goal: Vector3, top: float, dt: float) -> bool:
	var was: Vector3 = npc.get("way_goal", Vector3.INF)

	if was == Vector3.INF or Vector2(goal.x - was.x, goal.z - was.z).length() > WAY_NEW_M:
		npc["way_goal"] = goal
		npc["way_fails"] = 0
		npc.erase("way")
		npc.erase("way_held_until")

	if int(npc.get("way_fails", 0)) >= WAY_FAILS:
		return false

	if float(npc.get("way_held_until", -1.0)) > _t:   # at the open spot nearest a goal inside something (an E reach from it): the job decides
		_halt(npc, dt)
		npc["state"] = STAND
		return true

	if Vector2(goal.x - npc["pos"].x, goal.z - npc["pos"].z).length() < 0.5:
		npc.erase("way")
		_move(npc, goal, top, dt, Vector3.INF)
		return true

	if not npc.has("way"):
		var got: Variant = walk.way(npc["pos"], goal, goal, bool(npc.get("town", false)))

		if got == null:
			_move(npc, goal, top, dt, Vector3.INF)   # no way-finding time left this frame: the straight line, and a route next step
			return true

		if (got as Array).is_empty():
			npc["way_fails"] = int(npc.get("way_fails", 0)) + 1
			_walk_note(npc, goal, "no route")
			return false

		npc["way"] = got
		npc["way_short"] = walk.last_short
		npc["way_slow_s"] = 0.0
		npc.erase("way_best")

	var way: Array = npc["way"]
	var at: Vector3 = goal if way.size() == 1 and not bool(npc.get("way_short", false)) and Vector2((way[0] as Vector3).x - goal.x, (way[0] as Vector3).z - goal.z).length() < WAY_NEW_M else way[0]
	var r: Dictionary = _move(npc, at, top, dt, Vector3.INF, goal)
	var to_at: float = Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length()

	if r["arrived"] or to_at < 0.6:
		way.pop_front()
		npc.erase("way_best")
		npc["way_slow_s"] = 0.0

		if way.is_empty():
			npc.erase("way")   # the end of a leg short of the goal: the next leg from here

			if bool(npc.get("way_short", false)) and Vector2(goal.x - npc["pos"].x, goal.z - npc["pos"].z).length() <= WAY_REACH_M:
				npc["way_held_until"] = _t + WAY_HOLD_S   # no replanning every step into the same wall (Lane A 8e8775c3: 88 stuck lines, p99)
				npc["way_fails"] = int(npc.get("way_fails", 0)) + 1   # a job that wants it nearer gets the old walk after WAY_FAILS holds (review)
				_walk_note(npc, goal, "goal inside something, held at its nearest open spot")
			elif bool(npc.get("way_short", false)):
				npc["way_fails"] = int(npc.get("way_fails", 0)) + 1   # short and still out of reach (deep water round the goal): no endless replans
				_walk_note(npc, goal, "goal out of reach")

		return true

	if to_at < float(npc.get("way_best", INF)) - 0.1:
		npc["way_best"] = to_at
		npc["way_slow_s"] = 0.0
		return true

	npc["way_slow_s"] = float(npc.get("way_slow_s", 0.0)) + dt

	if float(npc["way_slow_s"]) > WAY_STUCK_S:
		npc.erase("way")
		npc["way_fails"] = int(npc.get("way_fails", 0)) + 1

		if int(npc["way_fails"]) >= WAY_FAILS:
			_walk_note(npc, goal, "route blocked %d times" % WAY_FAILS)

	return true


# One log line for each goal a walker gives up routing to (Lane A runs list them).
func _walk_note(npc: Dictionary, goal: Vector3, why: String) -> void:
	if int(npc.get("way_fails", 0)) < WAY_FAILS:
		return

	if bool(npc.get("town", false)) and str(npc.get("blocked_by", "")).begins_with("item "):
		npc["move_log"] = int(str(npc["blocked_by"]).substr(5))   # the town plan hook moves it onto a pile if it is a loose log (R-NPC-TOWN-CENTRE-LOGS)

	print("walk: %s stuck at %d,%d for goal %d,%d (%s; last refused by %s)" % [str(npc.get("name", npc.get("id", "?"))), int(npc["pos"].x), int(npc["pos"].z), int(goal.x), int(goal.z), why, str(npc.get("blocked_by", "?"))])


# A stuck chore walk follows its way round (_round_path) point by point; at its end, or after round_most_s, the goal again.
func _round_walk(npc: Dictionary, goal: Vector3, top: float, dt: float) -> void:
	var way: Array = npc["round"]
	var at: Vector3 = way[0]
	var r: Dictionary = _move(npc, at, top, dt, Vector3.INF, goal)

	var to_at: float = Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length()

	if r["arrived"] or to_at < 1.5:
		way.pop_front()
		npc.erase("round_best")
	elif to_at < float(npc.get("round_best", INF)) - 0.1:
		npc["round_best"] = to_at
		npc["round_slow_s"] = 0.0
	else:
		npc["round_slow_s"] = float(npc.get("round_slow_s", 0.0)) + dt   # a bank the cells cannot see (review 3153 #4)

	npc["round_s"] = float(npc.get("round_s", 0.0)) + dt

	if way.is_empty() or float(npc["round_s"]) > float(npc.get("round_most_s", 30.0)) or float(npc.get("round_slow_s", 0.0)) > float(cfg.get("detour_after_s", 6.0)):
		npc.erase("round")
		npc.erase("round_best")
		npc.erase("round_slow_s")
		npc["best_d"] = Vector2(goal.x - npc["pos"].x, goal.z - npc["pos"].z).length()
		npc["slow_s"] = 0.0


# A way round what blocks a walker (Lane A d23e9ba4: Cedric stood 12 days behind a pond by the sawmill; side tries never went round it):
# A* on round_cell_m cells over the box of the walker and the goal, round_pad_m more each side, at most round_cells cells.
# A cell is closed when blocked holds at its middle or a quarter cell from it. The walk starts and ends at the nearest open cell. With the walk
# world on, a box with no way round (the pad too small for a long pond) gets one more try at ROUND_PAD_FAR_M (after-deploy fix, 1 Jan 2027).
# Empty: no way, too big a box (a cap on the blocked reads: 5 a cell, once for each stuck goal), or no blocked to read.
const ROUND_CELLS_WALK := 800   # coarse cells at most with the walk world on: 4,000 water reads a try (two tries at most), not 20,000
const ROUND_PAD_WALK_M := 20.0
const ROUND_CELL_MOST_M := 16.0  # far goals get cells up to this size (about 400 m off on both axes)


const ROUND_PAD_FAR_M := 100.0   # the second try's pad when the first box holds no way round (a pond longer than the 20 m pad each side)


func _round_path(from: Vector3, goal: Vector3) -> Array:
	if not blocked.is_valid():
		return []

	var pad: float = float(cfg.get("round_pad_m", 60.0))

	if walk == null:
		return _round_try(from, goal, pad)

	var way: Array = _round_try(from, goal, minf(pad, ROUND_PAD_WALK_M))   # walk world on: a smaller box leaves cells for a longer way round
	return way if not way.is_empty() else _round_try(from, goal, ROUND_PAD_FAR_M)   # no way in it: one larger box, larger cells (at most ROUND_CELLS_WALK again)


func _round_try(from: Vector3, goal: Vector3, pad: float) -> Array:
	var cell: float = float(cfg.get("round_cell_m", 4.0))
	var lo: Vector2 = Vector2(minf(from.x, goal.x) - pad, minf(from.z, goal.z) - pad)
	var most: int = int(cfg.get("round_cells", 4000))

	if walk != null and most > 0:
		most = mini(most, ROUND_CELLS_WALK)
		var area: float = (absf(goal.x - from.x) + 2.0 * pad) * (absf(goal.z - from.z) + 2.0 * pad)
		cell = maxf(cell, minf(ROUND_CELL_MOST_M, ceilf(sqrt(area / float(most)))))   # a far goal: larger cells, the same read count (review 3215 #1)

	var size: Vector2i = Vector2i(ceili((absf(goal.x - from.x) + 2.0 * pad) / cell), ceili((absf(goal.z - from.z) + 2.0 * pad) / cell))

	while walk != null and size.x * size.y > most and cell < ROUND_CELL_MOST_M:   # a long thin box: rounding up each side adds cells
		cell = minf(ROUND_CELL_MOST_M, cell + 1.0)
		size = Vector2i(ceili((absf(goal.x - from.x) + 2.0 * pad) / cell), ceili((absf(goal.z - from.z) + 2.0 * pad) / cell))

	if size.x * size.y > most:
		return []   # walk world on: at most ROUND_CELLS_WALK cells, 4,000 water reads (Lane A 33b3f13c: 108 ms frames)

	var grid: AStarGrid2D = AStarGrid2D.new()
	grid.region = Rect2i(Vector2i.ZERO, size)
	grid.cell_size = Vector2(cell, cell)
	grid.offset = lo + Vector2(cell, cell) * 0.5   # a point's position is its cell's middle
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	var q: float = cell * 0.25

	for i in size.x:
		for j in size.y:
			var m: Vector2 = lo + (Vector2(i, j) + Vector2(0.5, 0.5)) * cell

			for o in [Vector2.ZERO, Vector2(q, q), Vector2(q, -q), Vector2(-q, q), Vector2(-q, -q)]:
				if bool(blocked.call(m.x + o.x, m.y + o.y)):
					grid.set_point_solid(Vector2i(i, j))
					break

	var a: Vector2i = _open_cell(grid, lo, cell, size, Vector2(from.x, from.z))
	var b: Vector2i = _open_cell(grid, lo, cell, size, Vector2(goal.x, goal.z))

	if a.x < 0 or b.x < 0:
		return []

	var out: Array = []

	for p in grid.get_point_path(a, b):
		out.append(Vector3(p.x, from.y, p.y))

	return out


# The open cell nearest `at`: its own, else the nearest of the 8 round it; (-1, -1) when all are closed.
static func _open_cell(grid: AStarGrid2D, lo: Vector2, cell: float, size: Vector2i, at: Vector2) -> Vector2i:
	var c: Vector2i = Vector2i(clampi(floori((at.x - lo.x) / cell), 0, size.x - 1), clampi(floori((at.y - lo.y) / cell), 0, size.y - 1))

	if not grid.is_point_solid(c):
		return c

	var best: Vector2i = Vector2i(-1, -1)
	var best_d: float = INF

	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			var n: Vector2i = c + Vector2i(dx, dz)

			if n.x < 0 or n.y < 0 or n.x >= size.x or n.y >= size.y or grid.is_point_solid(n):
				continue

			var d: float = (lo + (Vector2(n) + Vector2(0.5, 0.5)) * cell).distance_to(at)

			if d < best_d:
				best_d = d
				best = n

	return best

func _move(npc: Dictionary, goal: Vector3, top: float, dt: float, look: Vector3, walk_goal: Vector3 = Vector3.INF) -> Dictionary:
	var left: float = Vector2(goal.x - npc["pos"].x, goal.z - npc["pos"].z).length()
	var speed: float = move_toward(float(npc.get("speed", 0.0)), minf(top, left * 1.5 + 0.3), accel_mps2 * dt)
	npc["speed"] = speed
	var r: Dictionary = _walk_step(npc, goal, maxf(speed, 0.1), dt, float(cfg.get("arrive_m", 0.4)), walk_goal)

	if r["moved"]:
		npc["pos"] = r["pos"]
		npc["state"] = WALK
		_turn_to(npc, look, dt, r["heading"])
	else:
		npc["speed"] = 0.0
		npc["state"] = STAND

	return r


# One step of a walk toward `target` (Steering.step's answer). With the walk world (terrain_server): walls, stations, trunks, log piles, heaps
# and boulders block it, and it stands on the dug ground, foundations, floors and stairs (npc_walk_world.gd; Dave 31 Dec 2026, R-NPC-SAME-RULES).
# `walk_goal`: the walk's own end (default `target`): the thing it is going to (a chair, a tree, a station) never blocks it. Inside a town
# building on the town's scripted floor (floor_y, server_town._floor_y) and without a walk world (tests): the old Steering on ground_height.
func _walk_step(npc: Dictionary, target: Vector3, speed: float, dt: float, arrive_m: float, walk_goal: Vector3 = Vector3.INF) -> Dictionary:
	if walk == null or npc.has("floor_y"):
		return Steering.step(npc["pos"], target, speed, dt, npc["floor_gh"] if npc.has("floor_y") else ground_height, blocked, arrive_m, npc["heading"])

	var goal: Vector3 = target if walk_goal == Vector3.INF else walk_goal
	var town: bool = bool(npc.get("town", false))

	if npc.has("aside_until"):   # giving way: stand 1.5 m to the right of its line for a moment, then walk on
		if _t < float(npc["aside_until"]):
			var side: Dictionary = walk.step(npc["pos"], npc["aside_to"], speed, dt, 0.2, npc["heading"], Vector3.INF, town, _people_near(npc, Vector3.INF))

			if not bool(side["moved"]) and npc.has("aside_back") and Vector2(npc["aside_to"].x - npc["pos"].x, npc["aside_to"].z - npc["pos"].z).length() > 0.3:
				npc["aside_to"] = npc["aside_back"]   # no room to its right (a wall, a doorway): it steps back the way it came
				npc.erase("aside_back")

			side["arrived"] = false
			return side

		npc.erase("aside_until")
		npc.erase("aside_to")
		npc.erase("aside_back")

	var people: Array = _people_near(npc, goal)

	if town:
		_town_doors(npc)
	walk.blocked_by = ""
	var r: Dictionary = walk.step(npc["pos"], target, speed, dt, arrive_m, npc["heading"], goal, town, people)

	if not bool(r["moved"]) and walk.blocked_by != "":
		npc["blocked_by"] = walk.blocked_by   # this walker's own last refusal, for its stuck note
	_crowd_wait(npc, r, people, target, dt)
	return r


# --- Town doors (NPC_PATHING_PLAN.md 3.5, S4) ---
# A town NPC opens a town building's shut door it comes within DOOR_OPEN_M of, as a player's E does (ServerItems.crew_gate: the guards' gate
# call), and shuts it once DOOR_SHUT_M past. A player's door is never a "town_door" shape (npc_walk_world.gd _add_piece): never opened.

const DOOR_OPEN_M := 1.0
const DOOR_SHUT_M := 1.5


func _town_doors(npc: Dictionary) -> void:
	if walk.items == null or not walk.items.has_method("crew_gate"):
		return

	var at: Vector3 = npc["pos"]
	var mine: Dictionary = npc.get("doors", {})   # world id -> the door's middle, opened by this NPC

	for sh in walk.shapes_near(at):
		if sh.has("town_door") and int(sh["town_door"]) >= 0 and not mine.has(int(sh["town_door"])) and NpcWalkWorld.outside(sh, at.x, at.z) <= DOOR_OPEN_M:
			if int(walk.items.crew_gate(int(sh["town_door"]), -1)) == 1 and int(walk.items.crew_gate(int(sh["town_door"]), 0)) == 0:
				mine[int(sh["town_door"])] = Vector2(float(sh["x"]), float(sh["z"]))   # only a door it found shut: one a player left open stays open

	for id in mine.keys():
		if Vector2(at.x, at.z).distance_to(mine[id]) >= DOOR_SHUT_M + 0.6 and not _body_near(mine[id], 1.0):
			if int(walk.items.crew_gate(int(id), -1)) == 0:
				walk.items.crew_gate(int(id), 1)   # shut behind it: it opened this door itself; a door gone answers -1
			mine.erase(id)

	if mine.is_empty():
		npc.erase("doors")
	else:
		npc["doors"] = mine


# True when a player or awake NPC stands within `m` of `at` (this tick's list): a door is held open for it.
func _body_near(at: Vector2, m: float) -> bool:
	var c: Vector2i = Vector2i(floori(at.x / CROWD_CELL_M), floori(at.y / CROWD_CELL_M))

	for dx in range(-1, 2):
		for dz in range(-1, 2):
			for p in _crowd.get(c + Vector2i(dx, dz), []):
				var now: Vector3 = _crowd_at(p)

				if Vector2(now.x - at.x, now.z - at.y).length() <= m:
					return true

	return false


# --- People give way (NPC_PATHING_PLAN.md 3.3, S3) ---
# Every player and every awake NPC is a body of NpcWalkWorld.BODY_M: a stride is refused within two bodies of another's middle. Refused only
# by people for CROWD_WAIT_S, the NPC with the later id steps CROWD_ASIDE_M to its right and waits; an NPC always gives way to a player.

const CROWD_CELL_M := 2.0
const CROWD_NEAR_M := 2.5
const CROWD_WAIT_S := 1.5
const CROWD_ASIDE_M := 1.5
const CROWD_ASIDE_S := 2.0


func _crowd_build(players: Array) -> void:
	_crowd.clear()

	for p in players:
		_crowd_add(p, "")

	for id in npcs:
		var n: Dictionary = npcs[id]

		if not n["dormant"] and n["placed"] and not bool(n.get("hidden", false)) and not bool(n.get("away", false)) and not bool(n.get("inside", false)):
			_crowd_add(n["pos"], str(id), n)


# Filed by its start-of-tick cell (a 3 x 3 cell look covers a stride); read live (review S3: two walkers in one tick overlapped).
func _crowd_add(at: Vector3, id: String, n = null) -> void:
	var cell: Vector2i = Vector2i(floori(at.x / CROWD_CELL_M), floori(at.z / CROWD_CELL_M))

	if not _crowd.has(cell):
		_crowd[cell] = []

	_crowd[cell].append([at.x, at.y, at.z, id, n])   # n: the NPC's record (live position and walking); null: a player


# On its way or held by people this moment: a stopped NPC (asleep, seated, knocked out) is never waited for, whatever keys it kept.
func _walking(n: Dictionary) -> bool:
	return int(n.get("state", STAND)) == WALK or float(n.get("aside_until", -1.0)) > _t or float(n.get("crowd_t", -9.0)) > _t - 2.5   # 2.5 s: a far NPC steps every 2 s


# [x, y, z] of a crowd entry now.
static func _crowd_at(p: Array) -> Vector3:
	return p[4]["pos"] if p[4] != null else Vector3(float(p[0]), float(p[1]), float(p[2]))


# Bodies near this NPC as walk-world circles, minus itself, people on another storey, and the person it walks up to (a seller to a buyer).
func _people_near(npc: Dictionary, goal: Vector3) -> Array:
	var out: Array = []
	var at: Vector3 = npc["pos"]
	var me: String = str(npc.get("id", ""))
	var c: Vector2i = Vector2i(floori(at.x / CROWD_CELL_M), floori(at.z / CROWD_CELL_M))

	for dx in range(-1, 2):
		for dz in range(-1, 2):
			for p in _crowd.get(c + Vector2i(dx, dz), []):
				var now: Vector3 = _crowd_at(p)
				var px: float = now.x
				var pz: float = now.z
				var d: float = Vector2(px - at.x, pz - at.z).length()

				if d < 0.05 or d > CROWD_NEAR_M or str(p[3]) == me or absf(now.y - at.y) > 1.8:
					continue   # itself (same spot or id), out of reach, another floor

				if goal != Vector3.INF and Vector2(px - goal.x, pz - goal.z).length() <= NpcWalkWorld.BODY_M * 2.0:
					continue

				var body: Dictionary = NpcWalkWorld.circle(px, pz, NpcWalkWorld.BODY_M, now.y, now.y + 1.8)
				body["who"] = str(p[3])
				body["walking"] = p[4] == null or _walking(p[4])
				out.append(body)

	return out


# Counts the time a walk is held by people only; at CROWD_WAIT_S the NPC that must give way steps aside (a player never has to).
func _crowd_wait(npc: Dictionary, r: Dictionary, people: Array, target: Vector3, dt: float) -> void:
	if bool(r["moved"]) or bool(r["arrived"]) or people.is_empty():
		npc.erase("crowd_s")
		return

	var at: Vector3 = npc["pos"]
	var block: Dictionary = {}

	for b in people:
		if NpcWalkWorld.outside(b, at.x, at.z) <= NpcWalkWorld.BODY_M + 0.4 and (block.is_empty() or str(b["who"]) < str(block["who"])):
			block = b   # a player ("") first

	if block.is_empty():
		npc.erase("crowd_s")
		return

	npc["crowd_s"] = float(npc.get("crowd_s", 0.0)) + dt
	npc["crowd_t"] = _t

	if float(npc["crowd_s"]) < CROWD_WAIT_S or (str(block["who"]) != "" and bool(block["walking"]) and str(block["who"]) > str(npc.get("id", ""))):
		return   # wait; the other walker (a later id) gives way. One standing, sitting or asleep never does: this one steps aside (review S3)

	var line: Vector2 = Vector2(target.x - at.x, target.z - at.z).normalized()
	var right: Vector2 = Vector2(-line.y, line.x) * CROWD_ASIDE_M
	npc["aside_to"] = Vector3(at.x + right.x, at.y, at.z + right.y)
	npc["aside_back"] = Vector3(at.x - line.x * CROWD_ASIDE_M, at.y, at.z - line.y * CROWD_ASIDE_M)
	npc["aside_until"] = _t + CROWD_ASIDE_S + CROWD_ASIDE_M / maxf(_walk_mps(npc), 0.5)
	npc.erase("crowd_s")


func _halt(npc: Dictionary, dt: float) -> void:
	npc["speed"] = move_toward(float(npc.get("speed", 0.0)), 0.0, accel_mps2 * dt * 2.0)


# Turns the heading at most turn_dps toward `look` (or toward `fallback` when there is nothing to look at).
func _turn_to(npc: Dictionary, look: Vector3, dt: float, fallback: float = NAN) -> void:
	var want: float = _facing(npc["pos"], look, npc["heading"] if is_nan(fallback) else fallback)
	npc["heading"] = rotate_toward(float(npc["heading"]), want, deg_to_rad(turn_dps) * dt)


func _watch(npc: Dictionary, look: Vector3) -> void:
	if look != Vector3.INF:
		npc["heading"] = _facing(npc["pos"], look, npc["heading"])


static func _facing(from: Vector3, to: Vector3, fallback: float) -> float:
	var d: Vector2 = Vector2(to.x - from.x, to.z - from.z)
	return atan2(d.y, d.x) if to != Vector3.INF and d.length() > 0.05 else fallback


# --- What clients see ---

func roster() -> Array:
	var rows: Array = []

	for id in npcs:
		var hold: Array = npcs[id].get("hold", [])   # a town worker's tool in hand (server_town.gd _hold_for): item id, tool class
		rows.append([id, npcs[id]["name"], npcs[id]["role"], npcs[id]["outfit"], str(hold[0]) if hold.size() > 1 else "", str(hold[1]) if hold.size() > 1 else "",
			str(npcs[id].get("body", "")), str(npcs[id].get("hair", "")),   # body and hair: a town NPC's own (npcs.json NPCs: "", the client reads npcs.json)
			str(npcs[id].get("sick", ""))])   # "tag|cures" while sick, for Inspect (town_healer.gd sync_tags; client npc_inspect.gd)

	return rows


# The sleeper's bed on its row (QA #214): BEDROLL_BIT in the open (a town camp, a far front, a camp NPC's sleep marker), IN_BED_BIT in a
# real bed, 0 otherwise (knocked out, lying down at work).
static func _bed_bits(npc: Dictionary) -> int:
	if int(npc.get("state", 0)) != SLEEP:
		return 0

	var bed: String = str(npc.get("bed", ""))

	if bed == "" and str(npc.get("package", "")) == "sleep":
		bed = "roll"   # a camp NPC asleep on its camp bed marker (Corwin's bed_corwin: no bed in his cart)

	return {"roll": BEDROLL_BIT, "frame": IN_BED_BIT}.get(bed, 0)


# Rows [id, position, heading radians, state] for the placed, active NPCs within send_radius_m of a point, but those in `leave_out` (ids: the
# ghosts at rest for that player, server_ruins.gd rested).
func rows_near(point: Vector3, leave_out: Dictionary = {}) -> Array:
	var rows: Array = []
	var radius: float = float(cfg.get("send_radius_m", 120.0))

	for id in npcs:
		var npc: Dictionary = npcs[id]

		if npc["dormant"] or not npc["placed"] or bool(npc.get("hidden", false)) or bool(npc.get("away", false)) or bool(npc.get("inside", false)) or leave_out.has(id):
			continue

		if Vector2(npc["pos"].x - point.x, npc["pos"].z - point.z).length() <= radius:
			rows.append([id, npc["pos"], snappedf(npc["heading"], 0.01), int(npc["state"]) + (HURT_BIT if hurt(npc) else 0) + _bed_bits(npc)])

	return rows


# A ruin's ghost (server_ruins.gd, docs/design/RUIN_GHOSTS.md): an NPC with no schedule standing at `home`, drawn pale and see-through
# (outfit "ghost", npc_view.gd), hidden by day. Never saved here: the ruin adds it again each run when a player comes near.
func add_ghost(id: String, name: String, home: Vector3, look: int = -1) -> void:
	_add_npc({"id": id, "name": name, "role": "ghost", "voice": "", "outfit": "ghost" if look < 0 else "ghost:%d" % look}, home)
	npcs[id]["ghost"] = true


# A hired town NPC (server_town.gd, Dave 19 Dec 2026): no schedule of its own; its town's plan moves it. Saved by the town, not here.
func add_town_npc(id: String, name: String, role: String, outfit: String, home: Vector3, body: String = "", hair: String = "") -> void:
	_add_npc({"id": id, "name": name, "role": role, "voice": "", "outfit": outfit}, home)
	npcs[id]["town"] = true
	npcs[id]["body"] = body   # "" = Body A; a town woman's body and hair (server_town.gd _hire), sent in the roster (npc_view.gd on_roster)
	npcs[id]["hair"] = hair


# A beach vendor who moves into a town as its tradesperson (Town_Trades_Design.md 3.3, Dave 22 Dec 2026): it keeps its name, look, voice,
# talk, trainer role and shop; from now on its town's plan moves it, not its camp schedule. false: no such NPC.
func make_town_npc(id: String, home: Vector3) -> bool:
	if not npcs.has(id):
		return false

	npcs[id]["town"] = true
	npcs[id]["home"] = home   # where it comes in when no player has woken it yet (a beach NPC has none: it stood at its marker)
	return true


# The admin town reset: a vendor who had moved into a town goes back to the beach camp (its marker places it again, as at boot).
func release_town_npc(id: String) -> void:
	if not npcs.has(id):
		return

	npcs[id].erase("town")
	npcs[id]["home"] = Vector3.INF
	npcs[id]["placed"] = false


# A creature that talks (the dragons, Dave 11 Dec 2026, R-CREATURE-DRAGON-TALK; animals.json "talker"): an NPC with no schedule and no body of
# its own, never sent (hidden: server_animals draws it as the animal), so the talk window, its tree and its voice work as for a person.
# server_talkers.gd moves it with its animal (place_beast). Never saved: it is added again each run.
func add_beast(id: String, name: String, voice: String, talk_m: float) -> void:
	_add_npc({"id": id, "name": name, "role": "dragon", "voice": voice, "outfit": ""}, Vector3.INF)

	if npcs.has(id):
		npcs[id]["beast"] = true
		npcs[id]["hidden"] = true
		npcs[id]["talk_m"] = talk_m


func place_beast(id: String, pos: Vector3, napping: bool, flying: bool = false) -> void:
	if not npcs.has(id):
		return

	npcs[id]["pos"] = pos
	npcs[id]["placed"] = true
	npcs[id]["napping"] = napping
	npcs[id]["away"] = flying   # in the air it cannot be talked to (server_dialogue.talk)


# --- Admin additions (the server checks the admin key before calling these) ---

func add_marker(kind: String, x: float, z: float, yaw: float = 0.0) -> String:
	var n: int = 1

	while markers.has("%s_a%d" % [kind, n]):
		n += 1

	var id: String = "%s_a%d" % [kind, n]
	_add_marker({"id": id, "kind": kind, "x": x, "z": z, "slots": 1, "yaw": yaw})
	_save_admin()
	return id


func place_npc(id: String, x: float, z: float) -> bool:
	if not npcs.has(id):
		return false

	npcs[id]["home"] = Vector3(x, 0.0, z)
	npcs[id]["placed"] = false
	npcs[id]["dormant"] = true
	_save_admin()
	return true


func _save_admin() -> void:
	if _dir == "":
		return

	var rows: Array = []

	for id in markers:
		if id.contains("_a"):
			var m: Dictionary = markers[id]
			rows.append({"id": id, "kind": m["kind"], "x": m["x"], "z": m["z"], "slots": m["slots"], "yaw": m["yaw"]})

	var homes: Array = []

	for id in npcs:
		if npcs[id]["home"] != Vector3.INF and not npcs[id].has("ghost") and not npcs[id].has("town"):   # a ghost is laid again with its ruin; a town NPC with its town
			homes.append({"id": id, "x": npcs[id]["home"].x, "z": npcs[id]["home"].z})

	ItemsScript._write_file(_dir + "/npc_admin.json", JSON.stringify({"version": 1, "markers": rows, "npc_homes": homes}), false)   # whole to a .tmp, then moved over

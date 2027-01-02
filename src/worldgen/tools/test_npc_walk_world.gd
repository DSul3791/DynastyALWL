extends SceneTree

# NPCs walk in the solid world (Dave 31 Dec 2026; /mnt/project-files/design/NPC_PATHING_PLAN.md slices S1 and S2): walls, trunks, log piles,
# fires and high foundation sides block; foundations, single logs and stairs are stood on; a route goes round a wall and through a gap; a town
# NPC's chore walk reaches its goal round a wall without ever standing inside it.
#   godot --headless --path . --script res://src/worldgen/tools/test_npc_walk_world.gd

const WalkWorld := preload("res://src/stream/npc_walk_world.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")

const G := 10.0   # the flat ground's height
var failures: int = 0


# The parts of ServerItems the walk world reads, over a hand-made record list (H2: the shape builder runs on real structures.json rows).
class FakeItems extends RefCounted:
	const GOLDEN_ANGLE := 2.399963
	var _items: Dictionary = {}
	var _structures: Dictionary = {}
	@warning_ignore("unused_private_class_variable")
	var _carts = null   # read by the walk world as items._carts

	var gates: Array = []   # crew_gate calls: [id, shut]

	func _ids_near(_at: Vector3, _r: float) -> Array:
		return _items.keys()

	var gate_now: Dictionary = {}   # id -> 1 shut, 0 open (missing: shut)

	func crew_gate(id: int, shut: int) -> int:
		if shut < 0:
			return int(gate_now.get(id, 1))

		gates.append([id, shut])
		gate_now[id] = shut
		return shut

	static func town_key(key: String) -> bool:
		return key.begins_with("town_") or key.begins_with("town:")

	func _loose_log(it: Dictionary) -> bool:
		return bool(it.get("log", false))

	func _log_r(it: Dictionary) -> float:
		return 0.25 * float(it.get("girth", 1.0))

	func _cone_radius_of(_number: int, _count: int) -> float:
		return 0.0

	func _rock_share_of(row: Dictionary, _r: float) -> float:   # ServerItems._rock_share_of: a shaped rock's stamped top, else the plain rule
		return float(row.get("ts", 0.7))


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func world(shapes: Array) -> RefCounted:
	var w = WalkWorld.new()
	w.ground = func(_x, _z): return G
	w.extra_shapes = shapes
	w.cost_print_s = 0.0
	return w


# Steps whose body (BODY_M) overlaps one of `shapes` (the test's own, not the module's reads, so a broken rule cannot hide itself).
static func overlaps(shapes: Array, pos: Vector3) -> bool:
	for sh in shapes:
		if WalkWorld.outside(sh, pos.x, pos.z) < WalkWorld.BODY_M - 0.01:
			return true

	return false


# Walks `w` from `from` to `to` by its routes, as server_npcs._way_walk does; returns [end position, steps overlapping `solid` shapes].
func walk_route(w, from: Vector3, to: Vector3, town: bool = false, seconds: float = 120.0, dt: float = 0.1, solid: Array = []) -> Array:
	var pos: Vector3 = from
	var heading: float = 0.0
	var inside: int = 0
	var route: Array = []
	var t: float = 0.0

	while t < seconds and Vector2(to.x - pos.x, to.z - pos.z).length() > 0.5:
		w.frame_start()

		if route.is_empty():
			var got: Variant = w.way(pos, to, to, town)

			if got == null or (got as Array).is_empty():
				break

			route = got

		var r: Dictionary = w.step(pos, route[0], 1.1, dt, 0.4, heading, to, town)
		pos = r["pos"]
		heading = float(r["heading"])

		if r["arrived"] or Vector2((route[0] as Vector3).x - pos.x, (route[0] as Vector3).z - pos.z).length() < 0.6:
			route.pop_front()

		if overlaps(solid, pos):
			inside += 1

		t += dt

	return [pos, inside]


func _init() -> void:
	# Shape reads.
	var box: Dictionary = WalkWorld.rect(0.0, 0.0, 90.0, 2.0, 0.5, G, G + 3.0)
	check(WalkWorld.outside(box, 0.0, 1.9) == 0.0 and WalkWorld.outside(box, 0.0, 2.5) > 0.4, "a turned rectangle covers its own long side (turn 90: local x along world z)")
	check(WalkWorld.meets(box, -3.0, 0.0, 3.0, 0.0, 0.0) and not WalkWorld.meets(box, -3.0, 3.0, 3.0, 3.0, 0.3), "a segment across it meets it; one 3 m off does not")
	var stair: Dictionary = WalkWorld.rect(0.0, 0.0, 0.0, 0.5, 2.0, G, G + 4.0)
	stair["top_kind"] = WalkWorld.Top.RAMP
	stair["rise"] = 4.0
	check(absf(WalkWorld.top_at(stair, 0.0, 2.0) - G) < 0.01 and absf(WalkWorld.top_at(stair, 0.0, -2.0) - (G + 4.0)) < 0.01, "a stair rises from its foot end (+z) to its top end (-z)")

	# A wall: the straight walk stops at it, never inside; a route goes round it.
	var wall: Dictionary = WalkWorld.rect(5.0, 0.0, 0.0, 0.15, 6.0, G, G + 3.0)   # 0.3 m thick, 12 m long, across the line
	var w = world([wall])
	var pos: Vector3 = Vector3(0.0, G, 0.0)

	for i in 200:
		pos = w.step(pos, Vector3(10.0, G, 0.0), 1.1, 0.1, 0.4, 0.0)["pos"]
		check(WalkWorld.outside(wall, pos.x, pos.z) > 0.0, "the straight walk never enters the wall (step %d at %s)" % [i, str(pos)])

		if failures > 0:
			break

	var stride: Dictionary = w.step(Vector3(4.0, G, 0.0), Vector3(10.0, G, 0.0), 1.1, 2.0, 0.4, 0.0)
	check(stride["pos"].x < 5.0, "a 2.2 m stride at 0.5 Hz does not jump the wall (%s)" % str(stride["pos"]))
	var done: Array = walk_route(w, Vector3(0.0, G, 0.0), Vector3(10.0, G, 0.0), false, 120.0, 0.1, [wall])
	check(Vector2(done[0].x - 10.0, done[0].z).length() < 0.6 and int(done[1]) == 0, "a route goes round the wall to the goal, never inside (%s, %d steps inside)" % [str(done[0]), int(done[1])])

	# A wall with a 1.2 m gap: the route goes through the gap, not round the far end.
	var left: Dictionary = WalkWorld.rect(5.0, -10.6, 0.0, 0.15, 10.0, G, G + 3.0)
	var right: Dictionary = WalkWorld.rect(5.0, 10.6, 0.0, 0.15, 10.0, G, G + 3.0)
	var gap = world([left, right])
	var way: Array = gap.way(Vector3(0.0, G, 3.0), Vector3(10.0, G, 3.0))
	var far: float = 0.0

	for p in way:
		far = maxf(far, absf((p as Vector3).z))

	var through: bool = false

	for p in way:
		through = through or (absf((p as Vector3).x - 5.0) < 1.5 and absf((p as Vector3).z) < 0.6)

	check(way.size() >= 2 and through and far < 3.5, "the route takes the 1.2 m gap (a corner by it: %s, widest |z| %.1f, %d points)" % [str(through), far, way.size()])
	done = walk_route(gap, Vector3(0.0, G, 3.0), Vector3(10.0, G, 3.0), false, 120.0, 0.1, [left, right])
	check(Vector2(done[0].x - 10.0, done[0].z - 3.0).length() < 0.6 and int(done[1]) == 0, "and walks it (%s)" % str(done[0]))

	# A foundation 0.3 m high is stepped onto; a foundation side 1.4 m over the ground (on a slope) is a wall.
	var low = world([WalkWorld.rect(3.0, 0.0, 0.0, 2.0, 2.0, G, G + 0.3)])
	pos = Vector3(0.0, G, 0.0)

	for i in 40:
		pos = low.step(pos, Vector3(3.0, G, 0.0), 1.1, 0.1, 0.2, 0.0)["pos"]

	check(absf(pos.x - 3.0) < 0.3 and absf(pos.y - (G + 0.3)) < 0.01, "a walker steps up onto a 0.3 m foundation and stands on its top (%s)" % str(pos))
	var high_f: Dictionary = WalkWorld.rect(3.0, 0.0, 0.0, 2.0, 2.0, G - 0.5, G + 1.4)
	var high = world([high_f])
	pos = Vector3(0.0, G, 0.0)

	for i in 40:
		pos = high.step(pos, Vector3(3.0, G, 0.0), 1.1, 0.1, 0.2, 0.0)["pos"]

	check(WalkWorld.outside(high_f, pos.x, pos.z) > 0.0 and absf(pos.y - G) < 0.01, "a 1.4 m foundation side is not climbed (%s)" % str(pos))

	# Stairs: climbed from the foot end to the top; from the side the 4 m edge is a wall.
	var stairs = world([stair])
	pos = Vector3(0.0, G, 3.0)

	for i in 100:
		pos = stairs.step(pos, Vector3(0.0, G, -2.5), 1.1, 0.1, 0.2, 0.0)["pos"]

	check(pos.y > G + 3.5, "a walker climbs the stairs to the top (%s)" % str(pos))
	pos = Vector3(3.0, G, -1.5)

	for i in 60:
		pos = stairs.step(pos, Vector3(0.0, G, -1.5), 1.1, 0.1, 0.2, 0.0)["pos"]

	check(WalkWorld.outside(stair, pos.x, pos.z) > 0.0 and absf(pos.y - G) < 0.01, "the high side of the stairs is not climbed (%s)" % str(pos))

	# A single log is stepped over (a player steps over it); a log pile is gone round; a fire is never walked through.
	var log_one: Dictionary = WalkWorld.rect(3.0, 0.0, 90.0, 1.5, 0.25, G, G + 0.5)
	var logs = world([log_one])
	pos = Vector3(0.0, G, 0.0)

	for i in 80:
		pos = logs.step(pos, Vector3(6.0, G, 0.0), 1.1, 0.1, 0.2, 0.0)["pos"]

	check(pos.x > 5.5, "a walker steps over a single 0.5 m log (%s)" % str(pos))
	var pile: Dictionary = WalkWorld.rect(3.0, 0.0, 90.0, 1.5, 1.2, G, G + 1.6)
	var piles = world([pile])
	pos = Vector3(0.0, G, 0.0)

	for i in 80:
		pos = piles.step(pos, Vector3(6.0, G, 0.0), 1.1, 0.1, 0.2, 0.0)["pos"]
		check(WalkWorld.outside(pile, pos.x, pos.z) > 0.0, "never into a log pile (%s)" % str(pos))

		if failures > 0:
			break

	var fire: Dictionary = WalkWorld.circle(3.0, 0.0, WalkWorld.FIRE_R, G - 0.2, G + 0.4)
	fire["fire"] = true
	done = walk_route(world([fire]), Vector3(0.0, G, 0.0), Vector3(6.0, G, 0.0), false, 120.0, 0.1, [fire])
	check(Vector2(done[0].x - 6.0, done[0].z).length() < 0.6 and int(done[1]) == 0, "a walker goes round a camp fire (%s)" % str(done[0]))

	# A trunk blocks, but a walk to the tree itself (a feller) is not blocked by it.
	var trunk: Dictionary = WalkWorld.circle(3.0, 0.0, 0.4, G - 0.5, G + 15.0)
	var tree = world([trunk])
	check(tree.solid([trunk], 3.0, 0.5, G) and not tree.solid([trunk], 3.0, 0.5, G, Vector3(3.0, G, 0.0)), "a trunk is solid, except for a walk to that tree")
	pos = Vector3(0.0, G, 0.0)

	for i in 60:
		pos = tree.step(pos, Vector3(3.0, G, 0.0), 1.1, 0.1, 0.5, 0.0, Vector3(3.0, G, 0.0))["pos"]

	check(Vector2(pos.x - 3.0, pos.z).length() < 0.65, "a walk to the tree itself gets nearer than its trunk and a body (%s)" % str(pos))
	pos = Vector3(0.0, G, 0.0)

	for i in 60:
		pos = tree.step(pos, Vector3(3.0, G, 0.0), 1.1, 0.1, 0.5, 0.0, Vector3(6.0, G, 0.0))["pos"]

	check(Vector2(pos.x - 3.0, pos.z).length() >= 0.69, "a walk past the tree stops at its trunk (%s)" % str(pos))

	# A wall is never let through for a goal beside it (a stool against the wall), but the stool is.
	var wall2: Dictionary = WalkWorld.rect(3.0, 0.0, 0.0, 0.15, 3.0, G, G + 3.0)
	wall2["wall"] = true
	var stool: Dictionary = WalkWorld.rect(3.4, 0.0, 0.0, 0.2, 0.2, G, G + 0.7)
	check(not WalkWorld._passes(wall2, Vector3(3.4, G, 0.0), false) and WalkWorld._passes(stool, Vector3(3.4, G, 0.0), false), "a goal by a wall lets the stool through, never the wall")

	# Arrived beside a chair (inside its body margin), a walker can still leave.
	var chair: Dictionary = WalkWorld.rect(0.0, 0.0, 0.0, 0.25, 0.25, G, G + 1.0)
	var seat = world([chair])
	pos = Vector3(0.45, G, 0.0)
	var left_from: Vector3 = pos

	for i in 30:
		pos = seat.step(pos, Vector3(5.0, G, 0.0), 1.1, 0.1, 0.4, 0.0)["pos"]

	check(pos.x > left_from.x + 2.0, "a walker beside a chair walks away from it (%s)" % str(pos))
	pos = Vector3(0.45, G, 0.0)

	for i in 10:
		pos = seat.step(pos, Vector3(-5.0, G, 0.0), 1.1, 0.1, 0.4, 0.0)["pos"]

	check(WalkWorld.outside(chair, pos.x, pos.z) > 0.0, "but never through it (%s)" % str(pos))
	pos = Vector3(0.45, G, 0.5)   # off the chair's corner: inside the square growth, outside the rounded body (review 3 #3203)

	for i in 30:
		pos = seat.step(pos, Vector3(5.0, G, 5.0), 1.1, 0.1, 0.4, 0.0)["pos"]

	check(pos.x > 2.0 and pos.z > 2.0, "a walker off a chair's corner walks away (%s)" % str(pos))

	# A pile grew round a walker (or it walked to the pile's spot): it walks out, never deeper (review 2 #3203).
	var heap_box: Dictionary = WalkWorld.rect(0.0, 0.0, 0.0, 1.5, 0.6, G, G + 1.2)
	var boxed = world([heap_box])
	pos = Vector3(0.3, G, 0.1)

	for i in 40:
		pos = boxed.step(pos, Vector3(0.0, G, 6.0), 1.1, 0.1, 0.4, 0.0)["pos"]

	check(WalkWorld.outside(heap_box, pos.x, pos.z) > 0.0, "a walker inside a pile's footprint walks out (%s)" % str(pos))
	check(not boxed.crosses([heap_box], 0.3, 0.1, 0.5, 0.2, G), "inside, a step outward is allowed")
	check(boxed.crosses([heap_box], 1.0, 0.3, 0.5, 0.1, G), "inside, a step to the middle is refused")

	# A goal beside a fire never opens the fire.
	var hearth: Dictionary = WalkWorld.circle(0.0, 0.0, WalkWorld.FIRE_R, G - 0.2, G + 0.4)
	hearth["fire"] = true
	check(not WalkWorld._passes(hearth, Vector3(0.5, G, 0.0), false), "a goal by a fire never lets the fire through")

	# A town's shut door: a town walker passes, anyone else goes round.
	var door: Dictionary = WalkWorld.rect(5.0, 0.0, 0.0, 0.1, 0.6, G, G + 2.2)
	door["town_door"] = -1   # no world id: passes, nothing to open
	var doors = world([left, right, door])
	check(doors.solid([door], 5.0, 0.0, G) and not doors.solid([door], 5.0, 0.0, G, Vector3.INF, true), "a town door is shut to others, open to a town walker")
	done = walk_route(doors, Vector3(0.0, G, 0.0), Vector3(10.0, G, 0.0), true)
	check(Vector2(done[0].x - 10.0, done[0].z).length() < 0.6, "a town walker goes through the town door (%s)" % str(done[0]))
	var other: Array = doors.way(Vector3(0.0, G, 0.0), Vector3(10.0, G, 0.0))
	var round_end: float = 0.0

	for p in other:
		round_end = maxf(round_end, absf((p as Vector3).z))

	check(other.is_empty() or round_end > 15.0, "anyone else is refused the town door (route widest |z| %.1f)" % round_end)

	# The shape builder on real structures.json rows (review #3203): walls, stations and floors are shapes; doorway frames, open gates,
	# rugs and trenches are not; stairs rise to their local -z; a log run lies along its turn.
	var file: FileAccess = FileAccess.open("res://data/items/structures.json", FileAccess.READ)
	var fake: FakeItems = FakeItems.new()
	fake._structures = (JSON.parse_string(file.get_as_text()) as Dictionary).get("structures", {})
	var kinds: Array = ["wall_section", "workbench", "wood_foundation", "doorway_section", "thatch_gate_open", "hide_rug", "irrigation_trench", "stairs_wood"]

	for n in kinds.size():
		fake._items[n + 1] = {"pos": Vector3(float(n) * 20.0, G, 0.0), "count": 1, "struct": {"kind": kinds[n], "yaw": 0.0}}

	fake._items[100] = {"pos": Vector3(200.0, G, 0.0), "count": 15, "number": 1, "log": true, "rot_y": PI * 0.5}
	var built = world([])
	built.items = fake
	var got: Array = built.gather(Vector3(100.0, G, 0.0), 200.0)
	var at_x: Dictionary = {}

	for sh in got:
		at_x[int(round(float(sh["x"])))] = sh

	check(at_x.has(0) and bool(at_x[0].get("wall", false)) and at_x.has(20) and at_x.has(40), "a wall, a workbench and a foundation are shapes (%s)" % str(at_x.keys()))
	check(not at_x.has(60) and not at_x.has(80) and not at_x.has(100) and not at_x.has(120), "a doorway frame, an open gate, a rug and a trench are not (%s)" % str(at_x.keys()))
	check(at_x.has(140) and int(at_x[140]["top_kind"]) == WalkWorld.Top.RAMP and WalkWorld.top_at(at_x[140], 140.0, -1.9) > WalkWorld.top_at(at_x[140], 140.0, 1.9) + 3.0, "real stairs rise to their local -z")
	var run: Dictionary = {}

	for sh in got:
		if float(sh["x"]) > 199.0 and float(sh["x"]) < 210.0:
			run = sh

	check(not run.is_empty() and float(run["x"]) > 200.5 and absf(float(run["z"])) < 0.01 and float(run["top"]) > G + 1.0, "a 15-log run turned a quarter lies along +x and is too high to step onto (%s)" % str(run))

	# Every stair flight in structures.json (the placement stairs rule, floor_grid: 4 m, 2x2 and steps) is a ramp by its data, not its name,
	# and a walker climbs it from its foot to its top (Dave 1 Jan 2027: NPCs ignored the 2x2 stairs; live 16460).
	var flights: Dictionary = {}   # x -> kind
	var flight_items: FakeItems = FakeItems.new()
	flight_items._structures = fake._structures

	for kind in fake._structures:
		if bool((fake._structures[kind] as Dictionary).get("floor_grid", false)):
			var fx: float = 1000.0 + 20.0 * float(flights.size())
			flights[int(fx)] = str(kind)
			flight_items._items[flights.size()] = {"pos": Vector3(fx, G, 0.0), "count": 1, "struct": {"kind": kind, "yaw": 0.0}}

	var flight_world = world([])
	flight_world.items = flight_items
	var flight_shapes: Array = flight_world.gather(Vector3(1000.0 + 10.0 * float(flights.size()), G, 0.0), 20.0 * float(flights.size()) + 20.0)
	var climbed_all: Array = []

	for sh in flight_shapes:
		var kind_at: String = str(flights.get(int(round(float(sh["x"]))), ""))
		var def: Dictionary = fake._structures.get(kind_at, {})
		var rise: float = float(def.get("height_m", 0.0))
		var half_z: float = float(def.get("footprint_z", 1.0)) * 0.5

		if kind_at == "" or int(sh.get("top_kind", -1)) != WalkWorld.Top.RAMP or absf(float(sh.get("rise", 0.0)) - rise) > 0.01:
			continue

		var one = world([sh])
		var at: Vector3 = Vector3(float(sh["x"]), G, half_z + 1.0)

		for i in 200:
			at = one.step(at, Vector3(float(sh["x"]), G, -half_z + 0.05), 1.1, 0.1, 0.05, 0.0)["pos"]   # to the top end (log steps are 1.2 m deep)

		if at.y > G + rise * 0.7:
			climbed_all.append(kind_at)

	check(flights.size() >= 13 and climbed_all.size() == flights.size(), "every stair flight (%d, 2x2 and steps too) is a ramp by its data and is climbed; not climbed: %s"
		% [flights.size(), str(flights.values().filter(func(k): return not climbed_all.has(k)))])
	check(fake._structures.keys().filter(func(k): return (str(k).contains("stairs") or str(k).ends_with("_steps")) and not bool((fake._structures[k] as Dictionary).get("floor_grid", false))).is_empty(),
		"every stairs or steps piece carries the stairs rule's mark (floor_grid), so the walk finds it with no name check")

	# A piece's shapes are built once and built again when it moves (Lane A 8e8775c3 p99: list rebuilds made every shape anew).
	var again: Array = built.gather(Vector3(100.0, G, 0.0), 200.0)
	var same: bool = false

	for sh in again:
		same = same or is_same(sh, at_x[0])

	fake._items[1]["pos"] = Vector3(5.0, G, 3.0)
	var moved_wall: bool = false

	for sh in built.gather(Vector3(100.0, G, 0.0), 200.0):
		moved_wall = moved_wall or (absf(float(sh["x"]) - 5.0) < 0.01 and absf(float(sh["z"]) - 3.0) < 0.01 and bool(sh.get("wall", false)))

	check(same and moved_wall and str(at_x[0].get("what", "")) == "wall_section", "a piece's shapes are kept, built again when it moves, and named for the stuck notes")

	# Path time: none left this frame, no route now (null), one next frame.
	w.path_budget_usec = 0
	w.frame_start()
	check(w.way(Vector3(0.0, G, 0.0), Vector3(10.0, G, 0.0)) == null, "no path time left: the route waits for the next frame")
	w.path_budget_usec = 4000
	w.frame_start()
	check(w.way(Vector3(0.0, G, 0.0), Vector3(10.0, G, 0.0)) != null, "and comes the next frame")

	# Walk time cap: past REBUILD_USEC in a frame, a stale shared list serves on; a fresh frame rebuilds it (Lane A 33b3f13c: 108 ms walk frame).
	w.frame_start()
	var first_list: Array = w.shapes_near(Vector3(1.0, G, 1.0))

	for c in w._snaps:
		w._snaps[c]["ms"] = int(w._snaps[c]["ms"]) - 3000   # older than SNAP_LIFE_MS

	w._frame_usec = WalkWorld.REBUILD_USEC
	var capped: bool = is_same(w.shapes_near(Vector3(1.0, G, 1.0)), first_list)
	w.frame_start()
	check(capped and not is_same(w.shapes_near(Vector3(1.0, G, 1.0)), first_list), "past the frame's walk time a stale list serves; the next frame rebuilds it")
	w._frame_usec = WalkWorld.REBUILD_USEC
	var new_cell: Vector3 = Vector3(41.0, G, 41.0)
	var new_key: Vector2i = Vector2i(floori(new_cell.x / WalkWorld.SNAP_CELL_M), floori(new_cell.z / WalkWorld.SNAP_CELL_M))
	var no_list_before: bool = not w._snaps.has(new_key)
	w.shapes_near(new_cell)
	var built_new: bool = w._snaps.has(new_key)
	var kept_list: Array = w.shapes_near(Vector3(1.0, G, 1.0))

	for c in w._snaps:
		w._snaps[c]["ms"] = int(w._snaps[c]["ms"]) - WalkWorld.SNAP_MOST_MS - 100   # older than SNAP_MOST_MS

	w._frame_usec = WalkWorld.REBUILD_USEC
	check(no_list_before and built_new and not is_same(w.shapes_near(Vector3(1.0, G, 1.0)), kept_list), "over the time cap a first list still builds, and a list past SNAP_MOST_MS rebuilds")

	# A goal inside a solid block: the route ends at the open cell nearest it, not in the block (plan 3.4 item 5; Lane A stuck lines).
	var block = world([WalkWorld.rect(10.0, 0.0, 0.0, 1.0, 1.0, G, G + 2.0)])
	block.frame_start()
	var short: Variant = block.way(Vector3(0.0, G, 0.0), Vector3(10.0, G, 0.0))
	var short_end: Vector3 = (short as Array)[-1] if short != null and not (short as Array).is_empty() else Vector3.INF
	check(block.last_short and short_end != Vector3.INF and WalkWorld.outside(WalkWorld.rect(10.0, 0.0, 0.0, 1.0, 1.0, G, G + 2.0), short_end.x, short_end.z) >= WalkWorld.BODY_M - 0.01
		and Vector2(short_end.x - 10.0, short_end.z).length() <= 2.0, "a goal inside a block: the route stops beside it, within an E reach (%s)" % str(short))

	# A town NPC's chore walk (server_npcs) goes round a wall to its goal and never stands inside it.
	DirAccess.make_dir_recursive_absolute("user://test_npc_walk_world")
	var npcs = NpcsScript.new()
	NpcsScript.test_hold_off = true
	npcs.hour_now = func(): return 12.0
	npcs.ground_height = func(_x, _z): return G
	npcs.player_positions = func(): return []
	npcs.setup("user://test_npc_walk_world")
	npcs.walk = world([WalkWorld.rect(105.0, 100.0, 0.0, 0.15, 6.0, G, G + 3.0)])
	npcs.add_town_npc("walker", "Wynn Ashdown", "labourer", "", Vector3(100.0, G, 100.0))
	npcs.npcs["walker"]["pos"] = Vector3(100.0, G, 100.0)
	npcs.npcs["walker"]["placed"] = true
	var goal: Vector3 = Vector3(110.0, G, 100.0)
	npcs.town_plan = func(_npc): return {"goal": goal, "mps": 1.1}
	var in_wall: int = 0
	var was: Vector3 = npcs.npcs["walker"]["pos"]
	var still_ticks: int = 0

	for i in 600:
		npcs.tick(0.1)
		var at: Vector3 = npcs.npcs["walker"]["pos"]
		still_ticks += 1

		if (was.x - 105.0) * (at.x - 105.0) <= 0.0 and was != at and absf(lerpf(was.z, at.z, (105.0 - was.x) / maxf(absf(at.x - was.x), 0.001) * signf(at.x - was.x)) - 100.0) < 6.0:
			# This move's straight line crosses the wall (a 2.2 m stride hops a 0.3 m wall unseen by a spot check). A stride walked round the wall's
			# end in 0.5 m pieces also has a straight line through the wall's end: it is a hop only if going round the nearer end is longer than
			# the stride could be (1.1 m/s for the time since the last move, at most a 0.5 Hz step of 2.1 s).
			var stride_m: float = minf(1.1 * 0.1 * float(still_ticks), 1.1 * 2.1) + 0.05
			var round_m: float = minf(Vector2(was.x - 105.0, was.z - 106.0).length() + Vector2(at.x - 105.0, at.z - 106.0).length(),
				Vector2(was.x - 105.0, was.z - 94.0).length() + Vector2(at.x - 105.0, at.z - 94.0).length())

			var verdict: String = "HOP (through the wall)" if round_m > stride_m else "excused (round the wall end)"
			print("walker move across the wall line: %s from %s to %s at tick %d, %.1f s since the last move, round the end %.2f m, stride at most %.2f m"
				% [verdict, str(was), str(at), i, 0.1 * float(still_ticks), round_m, stride_m])

			if round_m > stride_m:
				in_wall += 1

		if was != at:
			still_ticks = 0

		was = at

	var end: Vector3 = npcs.npcs["walker"]["pos"]
	check(Vector2(end.x - goal.x, end.z - goal.z).length() < 0.6 and in_wall == 0, "the town walker reaches its goal round the wall (%s, %d moves across the wall, %d routes)" % [str(end), in_wall, npcs.walk.paths_made])

	# S3 people. A standing person in the line is walked round, never into.
	var person: Dictionary = WalkWorld.circle(3.0, 0.0, WalkWorld.BODY_M, G, G + 1.8)
	var open = world([])
	pos = Vector3(0.0, G, 0.0)
	var too_near: int = 0

	for i in 120:
		pos = open.step(pos, Vector3(6.0, G, 0.0), 1.1, 0.1, 0.4, 0.0, Vector3(6.0, G, 0.0), false, [person])["pos"]
		too_near += 1 if Vector2(pos.x - 3.0, pos.z).length() < 2.0 * WalkWorld.BODY_M - 0.01 else 0

	check(Vector2(pos.x - 6.0, pos.z).length() < 0.6 and too_near == 0, "a walker goes round a standing person (%s, %d steps too near)" % [str(pos), too_near])

	# Two town NPCs meet head on: both reach their goals and never walk into each other.
	npcs.walk = world([])
	npcs.add_town_npc("east", "Bran Tollow", "labourer", "", Vector3(200.0, G, 100.0))
	npcs.add_town_npc("west", "Edda Marsh", "labourer", "", Vector3(210.0, G, 100.0))

	for id in ["walker", "east", "west"]:
		npcs.npcs[id]["placed"] = true

	npcs.npcs["walker"]["pos"] = Vector3(150.0, G, 150.0)
	npcs.npcs["east"]["pos"] = Vector3(200.0, G, 100.0)
	npcs.npcs["west"]["pos"] = Vector3(210.0, G, 100.0)
	var goals: Dictionary = {"walker": Vector3(150.0, G, 150.0), "east": Vector3(210.0, G, 100.0), "west": Vector3(200.0, G, 100.0)}
	npcs.town_plan = func(n): return {"goal": goals[n["id"]], "mps": 1.1}
	var closest: float = INF

	for i in 400:
		npcs.tick(0.1)
		closest = minf(closest, Vector2(npcs.npcs["east"]["pos"].x - npcs.npcs["west"]["pos"].x, npcs.npcs["east"]["pos"].z - npcs.npcs["west"]["pos"].z).length())

	var e_end: Vector3 = npcs.npcs["east"]["pos"]
	var w_end: Vector3 = npcs.npcs["west"]["pos"]
	check(e_end.distance_to(goals["east"]) < 0.6 and w_end.distance_to(goals["west"]) < 0.6, "two walkers meeting head on both arrive (%s, %s)" % [str(e_end), str(w_end)])
	check(closest >= 2.0 * WalkWorld.BODY_M - 0.05, "and never walk into each other (closest %.2f m)" % closest)

	# QA #214 (protocol 209): a sleeper's row says its bed: a bedroll in the open, a real bed, or none (knocked out, lying down at work).
	var plan_was: Callable = npcs.town_plan
	var bed_bits: Array = []

	for bed in ["roll", "frame", ""]:
		npcs.town_plan = func(_n): return {"sleep": true, "bed": bed}
		npcs.tick(2.0)   # no player near: a far NPC steps every 2 s (hz_far)
		var st: int = -1

		for row in npcs.rows_near(npcs.npcs["walker"]["pos"]):
			if str(row[0]) == "walker":
				st = int(row[3])

		bed_bits.append(st)

	check((bed_bits[0] & NpcsScript.BEDROLL_BIT) != 0 and (bed_bits[1] & NpcsScript.IN_BED_BIT) != 0 and (bed_bits[1] & NpcsScript.BEDROLL_BIT) == 0
		and bed_bits[2] >= 0 and (bed_bits[2] & (NpcsScript.BEDROLL_BIT | NpcsScript.IN_BED_BIT)) == 0 and (bed_bits[0] & 15) == NpcsScript.SLEEP,
		"a sleeper's row carries its bed: bedroll, real bed, none (%s)" % str(bed_bits))
	npcs.town_plan = plan_was
	check(NpcsScript._bed_bits({"state": NpcsScript.SLEEP, "package": "sleep"}) == NpcsScript.BEDROLL_BIT, "a camp NPC asleep on its sleep marker gets the bedroll (Corwin)")

	# The coarse way round with the walk world on: at most ROUND_CELLS_WALK cells; a far goal gets larger cells (Lane A 33b3f13c: 108 ms frames).
	var old_blocked: Callable = npcs.blocked
	npcs.blocked = func(x, z): return x > 310.0 and x < 318.0 and z < 112.0   # a pond tongue between walker and goal
	var near_round: Array = npcs._round_path(Vector3(300.0, G, 100.0), Vector3(330.0, G, 100.0))
	var dry: bool = not near_round.is_empty()

	for p in near_round:
		dry = dry and not bool(npcs.blocked.call(p.x, p.z))

	check(dry and Vector2(near_round[-1].x - 330.0, near_round[-1].z - 100.0).length() < 4.0, "the coarse way round still finds a dry way round near water with the walk world on")
	var far_round: Array = npcs._round_path(Vector3(300.0, G, 100.0), Vector3(600.0, G, 400.0))
	var far_dry: bool = not far_round.is_empty()

	for p in far_round:
		far_dry = far_dry and not bool(npcs.blocked.call(p.x, p.z))

	var far_step: float = far_round[1].distance_to(far_round[0]) if far_round.size() > 1 else 0.0
	check(far_dry and far_step > 12.0 and Vector2(far_round[-1].x - 600.0, far_round[-1].z - 400.0).length() < 16.0, "a far goal still gets a dry way round, on larger cells (step %.1f m)" % far_step)
	npcs.blocked = func(x, z): return x > 310.0 and x < 318.0 and z > 40.0 and z < 135.0   # a long pond: past the 20 m pad on both sides
	var long_round: Array = npcs._round_path(Vector3(300.0, G, 100.0), Vector3(330.0, G, 100.0))
	var long_dry: bool = not long_round.is_empty()

	for p in long_round:
		long_dry = long_dry and not bool(npcs.blocked.call(p.x, p.z))

	check(long_dry and Vector2(long_round[-1].x - 330.0, long_round[-1].z - 100.0).length() < 16.0, "a pond longer than the pad: the second, larger box finds the way round (%d points)" % long_round.size())
	npcs.blocked = old_blocked

	# A player stands in a 1.2 m gap on the NPC's way: the NPC never walks into the player, and goes through once the player leaves.
	npcs.walk = world([WalkWorld.rect(255.0, 103.6, 0.0, 0.15, 3.0, G, G + 3.0), WalkWorld.rect(255.0, 96.4, 0.0, 0.15, 3.0, G, G + 3.0),
		WalkWorld.rect(255.0, 120.0, 0.0, 0.15, 14.0, G, G + 3.0), WalkWorld.rect(255.0, 80.0, 0.0, 0.15, 14.0, G, G + 3.0)])
	var player_at: Array = [Vector3(255.0, G, 100.0)]
	npcs.player_positions = func(): return player_at
	npcs.npcs["east"]["pos"] = Vector3(250.0, G, 100.0)
	goals["east"] = Vector3(260.0, G, 100.0)
	goals["west"] = npcs.npcs["west"]["pos"]
	var into_player: int = 0

	for i in 300:
		npcs.tick(0.1)
		into_player += 1 if Vector2(npcs.npcs["east"]["pos"].x - 255.0, npcs.npcs["east"]["pos"].z - 100.0).length() < 2.0 * WalkWorld.BODY_M - 0.05 else 0

	check(into_player == 0, "an NPC never walks into a player in a gap (%d steps)" % into_player)
	player_at.clear()

	for i in 400:
		npcs.tick(0.1)

	e_end = npcs.npcs["east"]["pos"]
	check(e_end.distance_to(goals["east"]) < 0.6, "and goes through once the player leaves (%s)" % str(e_end))

	# Two town NPCs meet in the same 1.2 m gap: one gives way (steps aside or back), both get through, never into each other (review S3).
	npcs.npcs["east"]["pos"] = Vector3(250.0, G, 100.0)
	npcs.npcs["west"]["pos"] = Vector3(260.0, G, 100.0)
	goals["east"] = Vector3(260.0, G, 100.0)
	goals["west"] = Vector3(250.0, G, 100.0)
	closest = INF

	for i in 900:
		npcs.tick(0.1)
		closest = minf(closest, Vector2(npcs.npcs["east"]["pos"].x - npcs.npcs["west"]["pos"].x, npcs.npcs["east"]["pos"].z - npcs.npcs["west"]["pos"].z).length())

	e_end = npcs.npcs["east"]["pos"]
	w_end = npcs.npcs["west"]["pos"]
	check(e_end.distance_to(goals["east"]) < 0.6 and w_end.distance_to(goals["west"]) < 0.6, "two walkers in one gap both get through (%s, %s)" % [str(e_end), str(w_end)])
	check(closest >= 2.0 * WalkWorld.BODY_M - 0.05, "and never walk into each other in the gap (closest %.2f m)" % closest)
	goals["west"] = npcs.npcs["west"]["pos"]

	# S4: a town NPC opens a town door on its way as a player does, and shuts it behind it.
	var gate_door: Dictionary = WalkWorld.rect(305.0, 100.0, 0.0, 0.1, 0.6, G, G + 2.2)
	gate_door["town_door"] = 9
	npcs.walk = world([WalkWorld.rect(305.0, 103.6, 0.0, 0.15, 3.0, G, G + 3.0), WalkWorld.rect(305.0, 96.4, 0.0, 0.15, 3.0, G, G + 3.0), gate_door])
	var gate_items: FakeItems = FakeItems.new()
	npcs.walk.items = gate_items
	npcs.npcs["east"]["pos"] = Vector3(300.0, G, 100.0)
	goals["east"] = Vector3(310.0, G, 100.0)

	for i in 300:
		npcs.tick(0.1)

	e_end = npcs.npcs["east"]["pos"]
	check(e_end.distance_to(goals["east"]) < 0.6 and gate_items.gates.has([9, 0]) and gate_items.gates.has([9, 1]), "a town NPC opens the town door, walks through and shuts it (%s, %s)" % [str(e_end), str(gate_items.gates)])

	# A door a player left open: walked through, never shut by the NPC.
	gate_items.gates.clear()
	gate_items.gate_now[9] = 0
	npcs.npcs["east"]["pos"] = Vector3(310.0, G, 100.0)
	goals["east"] = Vector3(300.0, G, 100.0)

	for i in 300:
		npcs.tick(0.1)

	check(gate_items.gates.is_empty() and npcs.npcs["east"]["pos"].distance_to(goals["east"]) < 0.6, "a door a player left open stays open (%s)" % str(gate_items.gates))

	# A job goal at a fire's middle (and one inside a wall): the walker stops at the open spot beside it and holds, never walks in
	# (Lane A 8e8775c3 stuck lines replanned into the same spot every step).
	for blocker in ["fire", "wall"]:
		var thing: Dictionary = WalkWorld.circle(500.0, 100.0, WalkWorld.FIRE_R, G - 0.2, G + 0.4) if blocker == "fire" else WalkWorld.rect(500.0, 100.0, 0.0, 0.15, 2.0, G, G + 3.0)
		thing[blocker] = true
		npcs.walk = world([thing])
		npcs.player_positions = func(): return []
		npcs.npcs["east"]["pos"] = Vector3(495.0, G, 100.0)
		npcs.npcs["east"].erase("way")
		npcs.npcs["east"].erase("way_goal")
		goals["east"] = Vector3(500.0, G, 100.0)
		var in_it: int = 0

		for i in 200:
			npcs.tick(0.1)
			in_it += 1 if WalkWorld.outside(thing, npcs.npcs["east"]["pos"].x, npcs.npcs["east"]["pos"].z) < WalkWorld.BODY_M - 0.05 else 0

		var held_at: Vector3 = npcs.npcs["east"]["pos"]
		check(in_it == 0 and Vector2(held_at.x - 500.0, held_at.z - 100.0).length() <= 2.0 and npcs.npcs["east"].has("way_held_until"),
			"a goal inside a %s: the walker holds beside it, never inside (%s, %d steps in it)" % [blocker, str(held_at), in_it])

	# S5: a town worker sent upstairs (the town's scripted floor_y) walks the real stairs and stands on the real upper floor.
	var inn_stair: Dictionary = WalkWorld.rect(400.0, 100.0, 0.0, 0.6, 2.0, G, G + 4.0)
	inn_stair["top_kind"] = WalkWorld.Top.RAMP
	inn_stair["rise"] = 4.0
	var upper: Dictionary = WalkWorld.rect(400.0, 94.0, 0.0, 3.0, 4.0, G + 3.8, G + 4.0)
	npcs.walk = world([inn_stair, upper])
	npcs.npcs["east"]["pos"] = Vector3(400.0, G, 103.0)
	goals["east"] = Vector3(400.0, G + 4.0, 93.0)
	var climb = func(n: Dictionary) -> Vector3:   # server_town._climb's goals in turn: the stairs' foot, their top, then the room
		var z: float = float(n["pos"].z)
		return Vector3(400.0, G, 102.5) if z > 102.95 else (Vector3(400.0, G + 4.0, 97.9) if z > 98.4 else Vector3(400.0, G + 4.0, 93.0))   # each switch over arrive_m from its goal
	npcs.town_plan = func(n): return {"goal": climb.call(n), "mps": 1.1, "floor_y": G + 4.0 * clampf((102.0 - float(n["pos"].z)) / 4.0, 0.0, 1.0)} if n["id"] == "east" else {"goal": goals[n["id"]], "mps": 1.1}
	var had_script: bool = false

	for i in 300:
		npcs.tick(0.1)
		had_script = had_script or npcs.npcs["east"].has("floor_y")

	e_end = npcs.npcs["east"]["pos"]
	check(Vector2(e_end.x - 400.0, e_end.z - 93.0).length() < 0.6 and absf(e_end.y - (G + 4.0)) < 0.05 and not had_script, "a town worker climbs the real stairs to the upper floor (%s, scripted floor used: %s)" % [str(e_end), str(had_script)])

	# No pieces where the town says a floor is (a plan that does not match the building): the old scripted floor.
	npcs.walk = world([])
	npcs.npcs["east"]["pos"] = Vector3(400.0, G + 4.0, 95.0)

	for i in 20:
		npcs.tick(0.1)

	check(npcs.npcs["east"].has("floor_y"), "with no floor pieces the scripted floor walk stays")

	# A town centre full of fallen logs (R-NPC-TOWN-CENTRE-LOGS; Dave 1 Jan 2027: "the npcs are getting stuck on the logs"): 80 logs of any
	# girth and heading in a 40 m circle; six walkers cross it by their routes; every one arrives and none walks into a log.
	var rng := RandomNumberGenerator.new()
	rng.seed = 16460
	var fallen: Array = []
	var ends: Array = []

	for i in 6:
		var a: float = TAU * float(i) / 6.0
		ends.append([Vector3(cos(a) * 46.0, G, sin(a) * 46.0), Vector3(-cos(a) * 46.0, G, -sin(a) * 46.0)])

	while fallen.size() < 80:
		var c: Vector2 = Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * 40.0
		var r_log: float = 0.15 * rng.randf_range(0.6, 2.4)
		fallen.append(WalkWorld.rect(c.x, c.y, rng.randf() * 360.0, rng.randf_range(1.0, 2.5), r_log, G, G + 2.0 * r_log))

	var tangle = world(fallen)
	var thick: Array = fallen.filter(func(sh): return float(sh["top"]) - G > WalkWorld.STEP_UP_M)
	var arrived: int = 0
	var into: int = 0

	for e in ends:
		var crossed: Array = walk_route(tangle, e[0], e[1], true, 240.0, 0.1, thick)
		arrived += 1 if Vector2((crossed[0] as Vector3).x - (e[1] as Vector3).x, (crossed[0] as Vector3).z - (e[1] as Vector3).z).length() <= 0.6 else 0
		into += int(crossed[1])

	check(arrived == 6 and into == 0, "six walkers cross a centre of 80 fallen logs: %d of 6 arrive, %d steps inside a thick log (%d thick)" % [arrived, into, thick.size()])

	print("npc walk world: %d failures" % failures)
	quit(1 if failures > 0 else 0)

extends SceneTree

# The 20 benches round the town camp fire (Dave 2 Jan 2027: "there needs to be 20 benches evenly spaced around the fire for now. Maximum two
# people per bench. when you sit on one you take either the left or the right side. start with the left side."). design/FIRE_BENCHES_PLAN.md.
#   1. A new camp: the fire and 20 Log - Bench sites on an even ring, a walking gap between them; the ring is marked (camp.ring).
#   2. NPC seats: staff k and k + 20 share bench k; k sits on the left (facing the fire), k + 20 on the right; the two seats 0.6 m apart.
#   3. Old worlds: ring_fix lays the ring once in camp days; the old benches stay the seats until the ring's order is done; none in hall days.
#   4. SeatPick: the left spot first, then the right; a full bench gives none; the Log - Bench has two spots.
#   5. Server: two players on one seat spot: the second stands up again; another spot is fine; a plain sit or a far spot holds no claim.
#   6. An NPC whose plan says sit lands on its seat spot (within 1.6 m), at his own ground height.
#   Not here: the client's _hold_seat (terrain_client.gd) taking the server's refusal after the ask window needs a running client: PC check.
#   godot --headless --path . --script res://src/worldgen/tools/test_fire_benches.gd

const TownCamp := preload("res://src/stream/town_camp.gd")
const SeatPick := preload("res://src/shared/seat_pick.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")
const DIR := "user://test_fire_benches"

var failures: int = 0


class FakeTable:
	func number_of(_id: String) -> int:
		return 7


class FakeItems:
	var next: int = 100
	var laid: Array = []   # [blueprint, at, yaw]

	var built: Dictionary = {}   # id -> [pos, owner]: built log benches (crew_find_kind, crew_take_down)
	var busy: Array = []         # ids a player stands by (crew_take_down says "not now")

	func crew_place_site(bp: String, at: Vector3, yaw: int, _town_id: String) -> Dictionary:
		laid.append([bp, at, yaw])
		next += 1
		return {"id": next, "y": 0.0}

	func crew_find_kind(at: Vector3, r: float, _kind: String) -> Array:
		return built.keys().filter(func(id): return Vector2(built[id][0].x - at.x, built[id][0].z - at.z).length() <= r)

	func crew_take_down(id: int, town_id: String) -> Array:
		if not built.has(id) or str(built[id][1]) != town_id:
			return [-1, []]

		if busy.has(id):
			return [0, []]

		built.erase(id)
		return [1, [["log", 1]]]

	var table: FakeTable = FakeTable.new()
	var fire_room: int = 2   # logs the camp fire still takes
	var fed: int = 0
	var piled: Array = []    # [at, number, count]

	func crew_fire_near(_at: Vector3, _r: float) -> int:
		return 99

	func crew_fire_tend(id: int, wood: String, count: int, _town_id: String) -> int:
		var put: int = mini(count, fire_room) if id == 99 and wood == "log" else 0
		fire_room -= put
		fed += put
		return put

	func crew_pile_logs(_pile: int, at: Vector3, number: int, count: int, _rot: float, _town_id: String) -> int:
		piled.append([at, number, count])
		return 1


class FakeTown:
	var cfg: Dictionary = {}
	var items = null
	var _dirty: bool = false
	var logged: Array = []

	func saved_soon() -> bool:   # the town save is marked (town._dirty, as server_town)
		return _dirty

	func _v3(p: Vector2) -> Vector3:
		return Vector3(p.x, 0.0, p.y)

	func _log(_t: Dictionary, line: String) -> void:
		logged.append(line)


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _town() -> FakeTown:
	var town: FakeTown = FakeTown.new()
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town.json"))
	town.cfg = {"camp": parsed["camp"]}
	town.items = FakeItems.new()
	return town


func _init() -> void:
	_new_camp()
	_seats()
	_old_world()
	_seat_pick()
	_server()
	_snap()
	print("test_fire_benches: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _new_camp() -> void:
	var town: FakeTown = _town()
	var t: Dictionary = {"id": "fb", "centre": {"stone": [10.0, -4.0]}, "jobs": [], "staff": []}
	TownCamp._plan_camp(town, t)
	var benches: Array = t["camp"]["benches"]
	var mid: Vector2 = Vector2(10.0, -4.0)
	check(int(town.cfg["camp"]["benches"]) == 20 and benches.size() == 20 and int(t["camp"].get("ring", 0)) == 20, "a new camp lays 20 benches and marks its ring (%d)" % benches.size())
	check((t["jobs"] as Array).size() == 1 and (t["jobs"][0]["sites"] as Array).size() == 20 and bool(t["jobs"][0]["camp"]), "one camp order: the fire and 20 bench sites")
	var r: float = float(town.cfg["camp"]["bench_m"])
	var on_ring: bool = benches.all(func(b): return absf(Vector2(float(b[0]), float(b[1])).distance_to(mid) - r) < 0.01)
	var steps: Array = []

	for k in benches.size():
		var a: Vector2 = Vector2(float(benches[k][0]), float(benches[k][1]))
		var b: Vector2 = Vector2(float(benches[(k + 1) % benches.size()][0]), float(benches[(k + 1) % benches.size()][1]))
		steps.append(a.distance_to(b))

	var even: bool = steps.all(func(d): return absf(float(d) - float(steps[0])) < 0.01)
	check(on_ring and even, "evenly spaced on a %.1f m ring (%.2f m apart)" % [r, float(steps[0])])
	check(float(steps[0]) - 1.2 >= 0.2 and r + 0.3 < 5.0, "a gap between two 1.2 m benches (%.2f m), every seat inside a log fire's 5 m heat" % (float(steps[0]) - 1.2))


func _seats() -> void:
	var town: FakeTown = _town()
	var t: Dictionary = {"id": "fb", "centre": {"stone": [0.0, 0.0]}, "jobs": [], "staff": []}

	for k in 40:
		t["staff"].append("w%d" % k)

	TownCamp._plan_camp(town, t)
	t["camp"]["state"] = "built"
	var ok_left: bool = true
	var ok_pair: bool = true

	for k in 20:
		var bench: Vector3 = Vector3(float(t["camp"]["benches"][k][0]), 0.0, float(t["camp"]["benches"][k][1]))
		var first: Vector3 = TownCamp._bench_seat(town, t, {"id": "w%d" % k})
		var second: Vector3 = TownCamp._bench_seat(town, t, {"id": "w%d" % (k + 20)})
		var face: Vector3 = -bench.normalized()
		var left: Vector3 = Vector3.UP.cross(face)
		ok_left = ok_left and (first - bench).dot(left) > 0.29 and (second - bench).dot(left) < -0.29
		ok_pair = ok_pair and is_equal_approx(first.distance_to(second), 0.6) and absf(first.distance_to(bench) - 0.3) < 0.001

	check(ok_left, "the first 20 staff sit on the left of their bench (facing the fire), the next 20 on the right")
	check(ok_pair, "two seats a bench, 0.3 m each side of its middle")
	check(TownCamp.camp_seats(t), "camp days with the ring built: the staff sit")


func _old_world() -> void:
	var town: FakeTown = _town()
	var old: Array = [[0.0, 3.5], [-3.5, 0.0], [0.0, -3.5], [3.5, 0.0]]
	var t: Dictionary = {"id": "ow", "centre": {"stone": [0.0, 0.0]}, "jobs": [], "staff": ["a"], "camp": {"state": "built", "benches": old.duplicate(true)}}
	TownCamp.ring_fix(town, t)
	check((t["jobs"] as Array).size() == 1 and str(t["jobs"][0]["id"]) == "ow_camp_ring" and (t["camp"]["next"] as Array).size() == 20 and int(t["camp"]["ring"]) == 20,
		"an old camp gets the 20 bench ring as one camp order (%s)" % str(t["jobs"].map(func(j): return j["id"])))
	check(town.saved_soon(), "the ring order is saved with the town")
	check(str(t["camp"]["state"]) == "built" and TownCamp.camp_seats(t) and (t["camp"]["benches"] as Array).size() == 4, "while it builds, the camp stays built and the old 4 benches are the seats")
	TownCamp.ring_fix(town, t)
	check((t["jobs"] as Array).size() == 1, "the ring is laid once")
	t["jobs"][0]["state"] = "done"
	var seat: Vector3 = TownCamp._bench_seat(town, t, {"id": "a"})
	check((t["camp"]["benches"] as Array).size() == 20 and not t["camp"].has("next") and absf(Vector2(seat.x, seat.z).length() - float(town.cfg["camp"]["bench_m"])) < 0.05, "the ring done: its benches are the seats (%s)" % str(seat))
	var fi: FakeItems = town.items
	fi.built = {1: [Vector3(0.0, 0.0, 3.5), "ow"], 2: [Vector3(-3.5, 0.0, 0.0), "ow"], 3: [Vector3(0.0, 0.0, -3.5), "ow"], 4: [Vector3(3.5, 0.0, 0.0), "ow"], 5: [Vector3(0.2, 0.0, 3.6), "player01"]}
	var ring_b: Array = t["camp"]["benches"][0]
	fi.built[6] = [Vector3(float(ring_b[0]), 0.0, float(ring_b[1])), "ow"]   # a ring bench; moved next to old bench 4 below
	var old4: Vector2 = Vector2(3.5, 0.0)
	t["camp"]["benches"][0] = [old4.x + 0.5, old4.y]   # stepped in round a tree: 0.5 m from the old bench
	fi.built[6][0] = Vector3(old4.x + 0.5, 0.0, old4.y)
	fi.busy = [2]
	TownCamp.old_benches_off(town, t)
	check(fi.built.keys().size() == 3 and fi.built.has(2) and fi.built.has(5) and fi.built.has(6) and (t["camp"]["old"] as Array).size() == 1,
		"the ring built: the town takes its old benches away, not a player's bench, not one a player is by, not a ring bench beside an old one (%s)" % str(fi.built.keys()))
	check(fi.fed == 2 and fi.piled.size() == 1 and int(fi.piled[0][2]) == 1 and int(fi.piled[0][1]) == 7 and (fi.piled[0][0] as Vector3).distance_to(Vector3(1.2, 0.0, 0.0)) < 0.01,
		"their logs go on the camp fire; the one it cannot take lies 1.2 m from it (fed %d, piled %s)" % [fi.fed, str(fi.piled)])
	fi.busy = []
	TownCamp.old_benches_off(town, t)
	check(fi.built.size() == 2 and fi.built.has(5) and fi.built.has(6) and not t["camp"].has("old"), "the next morning the last old bench goes; the player's and the ring's stay")
	var bare: Dictionary = {"id": "bw", "centre": {"stone": [0.0, 0.0]}, "jobs": [], "staff": ["a"], "camp": {"state": "built"}}
	check(TownCamp.camp_seats(bare), "a camp laid before 26 Dec 2026 (no bench list) sits where its benches were aimed")
	TownCamp.ring_fix(town, bare)
	check(not TownCamp.camp_seats(bare) and (bare["camp"]["next"] as Array).size() == 20, "its ring laid: no old list to keep, so its staff wait at the fire ring until the ring stands")
	var hall: Dictionary = {"id": "hw", "centre": {"stone": [0.0, 0.0]}, "jobs": [], "staff": [], "town_hall": {"state": "built"}, "camp": {"state": "built", "benches": old.duplicate(true)}}
	TownCamp.ring_fix(town, hall)
	check((hall["jobs"] as Array).is_empty() and not hall["camp"].has("ring"), "the hall stands (no camp days): no ring")


func _seat_pick() -> void:
	var def: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json")) as Dictionary)["structures"]["log_bench"]
	var spots: Array = def["sit_spots_x"]
	check(spots.size() == 2, "a Log - Bench seats two (%s)" % str(spots))
	check(SeatPick.left_first(spots, 1.0) == [0.3, -0.3] and SeatPick.left_first(spots, -1.0) == [-0.3, 0.3], "the spots from the sitter's left, whichever side he sits on")
	check(SeatPick.left_first([-0.6, 0.0, 0.6], -1.0) == [-0.6, 0.0, 0.6], "a three-seat bench: left, middle, right")
	var turn: Basis = Basis(Vector3.UP, deg_to_rad(30.0))
	var at: Vector3 = Vector3(4.0, 1.0, -2.0)
	var left_at: Vector3 = at + turn * Vector3(0.3, 0.0, 0.0)
	var right_at: Vector3 = at + turn * Vector3(-0.3, 0.0, 0.0)
	check(is_equal_approx(float(SeatPick.free_spot(at, turn, spots, 1.0, [])), 0.3), "an empty bench: the left side")
	check(is_equal_approx(float(SeatPick.free_spot(at, turn, spots, 1.0, [left_at])), -0.3), "the left side taken: the right side")
	check(SeatPick.free_spot(at, turn, spots, 1.0, [left_at, right_at]) == null, "both taken: the bench is full")
	check(is_equal_approx(float(SeatPick.free_spot(at, turn, spots, 1.0, [at + Vector3(0.0, 0.0, 2.0)])), 0.3), "someone standing 2 m off takes no seat")


func _server() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, _t): pass
	items.send_chest = func(_p, _id, _b): pass
	items.send_chest_info = func(_p, _id, _k, _m): pass
	items.ground_height = func(_x, _z): return 10.0
	items.game_seconds = func(): return 100.0 * 86400.0 + 12.0 * 3600.0
	items.setup(ItemTableScript.load_default(), DIR)
	items.admin_mode_on = func(_p): return false
	items.peer_connected_hello(1, "benchplayer01")
	items.peer_connected_hello(2, "benchplayer02")
	var spot: Vector3 = Vector3(3.0, 10.5, 4.0)
	items.report_position(1, spot)
	items.report_position(2, spot + Vector3(1.0, 0.0, 0.0))   # both at the bench (the server takes a seat spot only within 3 m of its sitter)
	items.action(1, Net.ACT_STANCE, 2, 0, 0, spot)
	items.action(2, Net.ACT_STANCE, 2, 0, 0, Vector3.ZERO)   # the client's plain sit first, then its seat spot
	items.action(2, Net.ACT_STANCE, 2, 0, 0, spot + Vector3(0.1, 0.0, 0.0))
	check(items.stance_of(1) == 2 and items.stance_of(2) == 0, "two players on one seat spot: the second stands up again (%d, %d)" % [items.stance_of(1), items.stance_of(2)])
	items.action(2, Net.ACT_STANCE, 2, 0, 0, spot + Vector3(0.6, 0.0, 0.0))
	check(items.stance_of(2) == 2, "the other spot of the bench is free")
	items.action(1, Net.ACT_STANCE, 0, 0, 0, Vector3.ZERO)
	items.action(2, Net.ACT_STANCE, 0, 0, 0, Vector3.ZERO)
	items.action(2, Net.ACT_STANCE, 2, 0, 0, spot)
	check(items.stance_of(2) == 2, "the first player stood up: his spot is free again")
	items.action(2, Net.ACT_STANCE, 0, 0, 0, Vector3.ZERO)
	items.action(1, Net.ACT_STANCE, 2, 0, 0, spot)
	items.action(1, Net.ACT_STANCE, 2, 0, 0, Vector3.ZERO)   # a plain sit after a seat: no claim left
	items.action(2, Net.ACT_STANCE, 2, 0, 0, spot)
	check(items.stance_of(1) == 2 and items.stance_of(2) == 2, "a plain sit holds no seat spot (no stale claim)")
	items.action(1, Net.ACT_STANCE, 0, 0, 0, Vector3.ZERO)
	items.action(2, Net.ACT_STANCE, 0, 0, 0, Vector3.ZERO)
	var far: Vector3 = spot + Vector3(0.0, 0.0, 10.0)
	items.action(1, Net.ACT_STANCE, 2, 0, 0, far)   # 10 m from where he stands: not a seat he is at
	items.action(2, Net.ACT_STANCE, 2, 0, 0, far)
	check(items.stance_of(2) == 2, "a seat spot more than 3 m from its sitter claims nothing")
	var town_b: Dictionary = items.crew_place_site("log_bench", Vector3(20.0, 10.0, 20.0), 0, "town_9")
	var own_b: Dictionary = items.crew_place_site("log_bench", Vector3(24.0, 10.0, 20.0), 0, "town_9")
	check(town_b.has("id") and own_b.has("id"), "two bench sites laid for the take-down checks (%s, %s)" % [str(town_b), str(own_b)])

	if town_b.has("id") and own_b.has("id"):
		for b in [town_b, own_b]:
			items._items[int(b["id"])]["struct"].erase("site")   # built (the hammer's filling is tested elsewhere)

		items._items[int(own_b["id"])]["struct"]["owner"] = "benchplayer01"
		check(int(items.crew_take_down(int(own_b["id"]), "town_9")[0]) == -1 and items._items.has(int(own_b["id"])), "the town never takes a player's bench")
		items.report_position(1, Vector3(20.5, 10.0, 20.0))
		check(int(items.crew_take_down(int(town_b["id"]), "town_9")[0]) == 0 and items._items.has(int(town_b["id"])), "a player by the town's bench: not now")
		items.report_position(1, Vector3(30.0, 10.0, 30.0))
		var got: Array = items.crew_take_down(int(town_b["id"]), "town_9")
		check(int(got[0]) == 1 and not items._items.has(int(town_b["id"])) and (got[1] as Array).size() == 1 and str(got[1][0][0]) == "log" and int(got[1][0][1]) == 1,
			"nobody by it: the town takes its bench down and gets its log back (%s)" % str(got))


func _snap() -> void:
	var npcs = NpcsScript.new()
	npcs.setup("")
	npcs.ground_height = func(_x, _z): return 0.0
	var seat: Vector3 = Vector3(4.6, 0.0, 0.3)
	var npc: Dictionary = {"pos": Vector3(4.6, 0.2, 0.8), "heading": 0.0, "speed": 0.0, "state": 0}
	npcs._step_chore(npc, {"sit": true, "seat": seat, "face": Vector3.ZERO}, 0.5)
	check(is_equal_approx(npc["pos"].x, seat.x) and is_equal_approx(npc["pos"].z, seat.z) and is_equal_approx(npc["pos"].y, 0.2), "a sitting NPC 0.5 m off lands on his seat spot, at his own height (%s)" % str(npc["pos"]))
	var far_npc: Dictionary = {"pos": Vector3(4.6, 0.0, 2.3), "heading": 0.0, "speed": 0.0, "state": 0}
	npcs._step_chore(far_npc, {"sit": true, "seat": seat, "face": Vector3.ZERO}, 0.5)
	check(absf(far_npc["pos"].z - 2.3) < 0.5, "2 m off: no jump onto the seat (%s)" % str(far_npc["pos"]))

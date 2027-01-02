extends SceneTree

# Centre logs first (town_centre_logs.gd; R-NPC-TOWN-CENTRE-LOGS, Dave 1 Jan 2027; plan design/CENTRE_LOGS_FIRST_PLAN.md): a felled centre
# tree's logs are piled before the next tree; before the yard on stacked piles at the circle's edge, clear of roads, works spots, the drop-off,
# the store and lots; an old save gets one sweep; once the yard exists the piles move there; a worker moves a log that blocks his way.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_centre_logs.gd

const CL := preload("res://src/stream/town_centre_logs.gd")

var failures: int = 0


class FakeItems:
	extends RefCounted
	var _items: Dictionary = {}   # id -> {pos, number, count, by}
	var _next_id: int = 100

	func loose(pos: Vector3, number: int, count: int = 1) -> int:   # as ServerItems: _next_id is the next free id
		_next_id += 1
		_items[_next_id - 1] = {"pos": pos, "number": number, "count": count, "rot_y": 0.0}
		return _next_id - 1

	func crew_take_logs(at: Vector3, r: float, most: int) -> Array:
		var out: Array = []
		var left: int = most

		for id in _items.keys():
			var it: Dictionary = _items[id]

			if left <= 0 or it.has("by") or Vector2(it["pos"].x - at.x, it["pos"].z - at.z).length() > r:
				continue

			var n: int = mini(int(it["count"]), left)
			out.append([int(it["number"]), n])
			left -= n
			it["count"] = int(it["count"]) - n

			if int(it["count"]) <= 0:
				_items.erase(id)

		return out

	func crew_pile_count(id: int, town_id: String) -> int:
		return int(_items[id]["count"]) if _items.has(id) and str(_items[id].get("by", "")) == town_id else 0

	func crew_pile_logs(id: int, at: Vector3, number: int, count: int, rot_y: float, town_id: String) -> int:
		if _items.has(id) and str(_items[id].get("by", "")) == town_id and int(_items[id]["number"]) == number:
			_items[id]["count"] = int(_items[id]["count"]) + count
			return id

		_next_id += 1
		_items[_next_id - 1] = {"pos": at, "number": number, "count": count, "by": town_id, "rot_y": rot_y}
		return _next_id - 1

	func crew_pile_take(id: int, town_id: String, most: int) -> Array:
		if crew_pile_count(id, town_id) <= 0:
			return [0, 0]

		var n: int = mini(int(_items[id]["count"]), most)
		_items[id]["count"] = int(_items[id]["count"]) - n
		var number: int = int(_items[id]["number"])

		if int(_items[id]["count"]) <= 0:
			_items.erase(id)

		return [number, n]


class FakeTown:
	extends RefCounted
	var cfg: Dictionary = {}
	var items := FakeItems.new()
	var staff: Dictionary = {}
	var towns: Array = []
	var yard_laid: Array = []   # [number, count]
	var done: Array = []
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false

	func _pile_spot(_y: Dictionary, k: int) -> Vector3:
		return Vector3(100.0 + 4.0 * float(k), 0.0, 0.0)

	func _at_work(_rec: Dictionary, _job: Dictionary) -> bool:
		return true

	func town_of(id: String) -> Dictionary:
		for t in towns:
			if str(t["id"]) == id:
				return t

		return {}

	func _yard_logs(_t: Dictionary, number: int, count: int) -> void:
		yard_laid.append([number, count])

	func _v3(p: Vector2) -> Vector3:
		return Vector3(p.x, 0.0, p.y)

	static func _order_ready(job: Dictionary) -> void:
		job["state"] = "open"
		job["workers"] = []

	func _log(_t: Dictionary, _what: String) -> void:
		pass

	func _day(_at: float) -> int:
		return 3

	func _now() -> float:
		return 0.0

	func _finish(_t: Dictionary, job: Dictionary, what: String) -> bool:
		job["state"] = "done"
		done.append(what)
		return true

	static func _lot_box(rect: Dictionary) -> Rect2:
		return Rect2(float(rect["x"]) - float(rect["half_l"]), float(rect["z"]) - float(rect["half_w"]), 2.0 * float(rect["half_l"]), 2.0 * float(rect["half_w"]))


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var town := FakeTown.new()
	town.cfg = {"centre_logs": {"on": true, "pick_m": 20.0, "logs_a_step": 4, "in_m": 8.0, "courtyard_in_m": 5.0, "step_deg": 15.0, "pile_most": 50, "road_clear_m": 4.0, "clear_m": 5.0},
		"startup": {"clear_m": 40.0}, "roads": {"haul_prio": 404}, "zones": {"on": true, "store_out_share": 0.45, "store_half_share": 0.25, "works_in_m": 8.0, "works_spots": 5,
		"works_step_deg": 30.0, "dropoff_half_m": 2.5, "dropoff_in_m": 1.0}}
	var t: Dictionary = {"id": "tc", "jobs": [], "centre": {"stone": [0.0, 0.0], "half_m": 30.0, "dir": 0.0, "well": [8.0, 0.0], "hall_site": [44.0, 0.0]},
		"zones": {"works": [[-22.0, 0.0]], "dropoff": {"x": 0.0, "z": 26.5, "half_m": 2.5}, "store": {"x": 0.0, "z": 13.5, "half_m": 7.5}}}
	town.towns.append(t)

	# Spots: ring 22 m out, from the side away from the mountains (-x); spot 0 is at the works spot (-22, 0): passed over.
	var s0: Array = CL.spot(town, t, 0)
	check((s0[0] as Vector2).distance_to(Vector2(-22.0, 0.0)) < 0.01, "spot 0 on the ring away from the mountains (%s)" % str(s0[0]))
	check(not CL.clear(town, t, s0[0]), "a spot by a works spot is not clear")
	t["jobs"].append({"id": "tc_path1", "kind": "path", "a": [0.0, 0.0], "b": [-24.0, -7.0]})
	var k: int = CL.next_spot(town, t, [])
	var at: Vector2 = CL.spot(town, t, k)[0]
	check(k > 0 and CL.clear(town, t, at) and at.distance_to(Vector2(-22.0, 0.0)) >= 5.0, "the first free spot is off the works spot and the path (k %d at %s)" % [k, str(at)])
	check(not CL.clear(town, t, Vector2(0.0, 24.0)) and not CL.clear(town, t, Vector2(0.0, 16.0)), "the drop-off and the store square are not clear")

	# Each centre layout with its real ring paths (ServerTown._centre_ring) has free spots.
	for lay_out in [["square", 40.0], ["roundabout", 30.0], ["courtyard", 30.0]]:
		var tl: Dictionary = {"id": "tl", "jobs": [], "centre": {"layout": lay_out[0], "stone": [0.0, 0.0], "half_m": lay_out[1], "dir": 0.0}}
		var corners: Array = preload("res://src/stream/server_town.gd")._centre_ring(Vector2.ZERO, Vector2.RIGHT, str(lay_out[0]), float(lay_out[1]))

		for n in corners.size():
			tl["jobs"].append({"id": "tl_path%d" % n, "kind": "path", "a": [corners[n].x, corners[n].y], "b": [corners[(n + 1) % corners.size()].x, corners[(n + 1) % corners.size()].y]})

		preload("res://src/stream/town_zones.gd").plan_centre(town, tl)   # its store square, works ring and drop-off
		check(CL.next_spot(town, tl, []) >= 0, "a %s centre with its ring paths and zones has a free pile spot" % str(lay_out[0]))

	# C1: a felled tree's logs are picked up before the next tree: stacked on a centre pile (no yard yet).
	var clear: Dictionary = {"id": "tc_clear0", "kind": "clear"}
	town.items.loose(Vector3(12.0, 0.0, 9.0), 7)   # an older loose log away from this tree: not this pick's
	check(not CL.before(town, t, clear) and int(clear["id0"]) == town.items._next_id, "before the step: the next world id is kept")
	for i in 6: town.items.loose(Vector3(40.0 + i * 1.5, 0.0, 5.0), 7)   # the felled tree's logs, 30 m and more from the row point
	CL.mark(town, t, clear, Vector3(10.0, 0.0, 5.0))
	check((clear.get("pick", []) as Array).size() == 6, "a clear order that felled a tree picks up each of its logs where it lies (%s)" % str(clear.get("pick", [])))
	var pick_steps: int = 0
	while CL.pick_step(town, t, clear) and pick_steps < 20: pick_steps += 1
	check(pick_steps >= 2 and pick_steps <= 6 and not clear.has("pick"), "at most 4 logs a step, then the pick ends: the next tree (%d steps)" % pick_steps)
	var piles: Array = t["centre_logs"]["piles"]
	check(piles.size() == 1 and town.items.crew_pile_count(int(piles[0][0]), "tc") == 6 and town.yard_laid.is_empty(), "6 logs on one centre pile, none to a yard (%s)" % str(piles))
	check(town.items._items.values().filter(func(it): return not it.has("by")).size() == 1, "the older log away from the tree stays for the sweep")
	var c_end: Dictionary = {"id": "tc_clear0", "kind": "clear", "pick": [[90.0, 0.0, 90.0, 3.0]]}
	check(not CL.before(town, t, c_end) and not c_end.has("pick") and int(c_end.get("id0", -1)) == town.items._next_id, "a pick that ends keeps this step's id for its tree")
	var c_old: Dictionary = {"id": "tc_clear0", "kind": "clear"}
	CL.mark(town, t, c_old, Vector3(12.0, 0.0, 5.0))
	check((c_old["pick"] as Array).size() == 1 and float(c_old["pick"][0][3]) == 20.0, "no id kept (an old step): round the row point, pick_m")
	var road: Dictionary = {"id": "tc_road1", "kind": "road"}
	CL.mark(town, t, road, Vector3.ZERO)
	check(not road.has("pick"), "a road order keeps its own haul")

	# A full pile starts the next free spot; another log kind gets its own pile.
	CL.lay(town, t, 7, 46)
	CL.lay(town, t, 7, 4)
	CL.lay(town, t, 9, 3)
	piles = t["centre_logs"]["piles"]
	check(piles.size() == 3 and int(piles[1][1]) == 7 and int(piles[2][1]) == 9 and int(piles[1][2]) != int(piles[0][2]), "pile_most 50 fills a pile; the next logs start the next spot, a new kind its own (%s)" % str(piles))

	# The camp's benches before the yard: a log off a centre pile when none lies loose.
	var one: Array = CL.take_one(town, t, Vector3(0.0, 0.0, 0.0))
	check(one.size() == 1 and int(one[0][1]) == 1, "a bench takes a log: the loose one first (%s)" % str(one))
	one = CL.take_one(town, t, Vector3(0.0, 0.0, 0.0))
	check(one == [[7, 1]], "then one off a centre pile (%s)" % str(one))
	CL.lay(town, t, 7, 1)

	# No free spot and no open pile: nothing is picked (the logs stay; the old way).
	var t_full: Dictionary = {"id": "tf", "jobs": [{"id": "tf_road", "kind": "road", "a": [-60.0, -60.0], "b": [60.0, 60.0]}, {"id": "tf_road2", "kind": "road", "a": [-60.0, 60.0], "b": [60.0, -60.0]},
		{"id": "tf_road3", "kind": "road", "a": [-60.0, 0.0], "b": [60.0, 0.0]}, {"id": "tf_road4", "kind": "road", "a": [0.0, -60.0], "b": [0.0, 60.0]}], "centre": {"stone": [0.0, 0.0], "half_m": 12.0, "dir": 0.0}}
	check(CL.next_spot(town, t_full, []) == -1 and not CL.can_lay(town, t_full), "a small centre crossed by roads has no free spot: can_lay false")
	var sw_full: Dictionary = {"id": "tf_centre_sweep", "kind": "haul", "centre_logs": "sweep", "stops": [[0.0, 0.0]], "i": 0}
	check(not CL.carry_step(town, t_full, sw_full) and str(sw_full.get("state", "")) != "done" and int(sw_full.get("blocked_day", -1)) == 3, "a sweep with no place stays open, held for the day")
	var c_full: Dictionary = {"kind": "clear"}
	CL.mark(town, t_full, c_full, Vector3.ZERO)
	check(not c_full.has("pick"), "no place to lay: no pick")

	# An old save: one sweep (the centre's logs lying there), allowed before the yard; once only.
	t["centre_logs"].erase("swept")
	t["jobs"] = (t["jobs"] as Array).filter(func(j): return str(j.get("id", "")) != "tc_clear0")
	CL.tick(town, t)
	check(t["jobs"].filter(func(j): return str(j["id"]) == "tc_centre_sweep").is_empty(), "a town without the startup clearing felled no centre trees: no sweep (Lane B 36ba70f6: the sweep took the road crew in test_town)")
	t["centre_logs"].erase("swept")
	t["jobs"].append({"id": "tc_clear0", "kind": "clear", "state": "done"})
	CL.tick(town, t)
	var sweep: Array = t["jobs"].filter(func(j): return str(j["id"]) == "tc_centre_sweep")
	check(sweep.size() == 1 and str(sweep[0]["centre_logs"]) == "sweep" and (sweep[0]["stops"] as Array).size() == 81, "an old save whose centre was cleared gets one centre sweep over the 80 m square")
	CL.tick(town, t)
	check(t["jobs"].filter(func(j): return str(j["id"]) == "tc_centre_sweep").size() == 1, "no second sweep")
	var t2: Dictionary = {"id": "td", "jobs": [{"id": "td_haul0", "kind": "haul", "state": "open"}], "centre": t["centre"]}
	CL.tick(town, t2)
	check(str(t2["jobs"][0].get("centre_logs", "")) == "sweep" and t2["jobs"].size() == 1, "an open centre haul becomes the sweep")
	check(t["jobs"].filter(func(j): return str(j["id"]) == "tc_centre_piles").is_empty(), "no move order before the yard")

	# Once the yard exists: one order moves the centre piles there.
	t["yard"] = {"x": 100.0, "z": 0.0, "dir": 0.0, "half_l": 10.0, "half_w": 10.0}
	CL.tick(town, t)
	var move: Array = t["jobs"].filter(func(j): return str(j["id"]) == "tc_centre_piles")
	check(move.size() == 1 and str(move[0]["centre_logs"]) == "piles" and int(move[0]["prio"]) == 404, "the yard exists: one haul order moves the centre piles")
	var nan_job: Dictionary = {"workers": []}
	preload("res://src/stream/town_log_carry.gd").step(town, t, nan_job, func(_n): return [[7, 2, NAN]])
	check(nan_job.get("carry", []) == [[7, 2]], "carried logs are kept as [number, count]: no NAN girth in the saved job (%s)" % str(nan_job.get("carry", [])))
	var steps: int = 0
	town.staff["cw"] = {"id": "cw"}
	move[0]["workers"] = ["cw"]   # one hand: a player's load of 2 logs (42 kg, 18 kg a log) a walk (town_log_carry.gd)
	CL.carry_step(town, t, move[0])
	check(town.yard_laid.is_empty() and move[0].has("go") and int(move[0]["go"]["n"]) == 2 and (move[0]["go"]["at"] as Array)[0] >= 100.0, "he picks up 2 logs and walks them to the yard's pile; none laid yet (%s)" % str(move[0].get("go", {})))
	CL.carry_step(town, t, move[0])
	check(town.yard_laid.size() == 1 and int(town.yard_laid[0][1]) == 2 and not move[0].has("go"), "at the pile he lays his 2 logs (%s)" % str(town.yard_laid))

	while str(move[0].get("state", "")) != "done" and steps < 200:
		CL.carry_step(town, t, move[0])
		steps += 1

	var to_yard: int = 0
	for row in town.yard_laid: to_yard += int(row[1])
	check(to_yard == 59 and (t["centre_logs"]["piles"] as Array).is_empty(), "all 59 centre logs moved to the yard (%d)" % to_yard)
	CL.lay(town, t, 7, 2)
	check(int(town.yard_laid.back()[1]) == 2 and (t["centre_logs"]["piles"] as Array).is_empty(), "with a yard, new logs go straight to its piles")

	# A worker boxed in by a loose log moves it; a town pile is never moved.
	var log_id: int = town.items.loose(Vector3(3.0, 0.0, 3.0), 7)
	var pile_id: int = town.items.crew_pile_logs(-1, Vector3(5.0, 0.0, 5.0), 7, 5, 0.0, "tc")
	town.staff["w1"] = {"id": "w1", "town": "tc"}
	var walker: Dictionary = {"id": "w1", "move_log": log_id, "way_fails": 3, "way_goal": Vector3.ONE}
	var out: Dictionary = CL.moved(town, walker, {"go": 1})
	check(out == {"go": 1} and not town.items._items.has(log_id) and int(town.yard_laid.back()[1]) == 1 and int(walker["way_fails"]) == 0 and not walker.has("way_goal"), "the log in his way goes onto a pile; he routes again")
	var walker2: Dictionary = {"id": "w1", "move_log": pile_id, "way_fails": 3}
	CL.moved(town, walker2, {})
	check(town.items.crew_pile_count(pile_id, "tc") == 5 and int(walker2["way_fails"]) == 3, "a town pile in his way is not moved; his route fails stay (the old walk)")

	# Off: nothing changes.
	town.cfg["centre_logs"]["on"] = false
	var c2: Dictionary = {"kind": "clear"}
	CL.mark(town, t, c2, Vector3.ZERO)
	check(not c2.has("pick"), "centre_logs off: no pick")

	print("town centre logs: %d failures" % failures)
	quit(1 if failures > 0 else 0)

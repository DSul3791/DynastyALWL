extends SceneTree

# The town wall (TODO.md G4 slice 2, 22 Dec 2026; src/stream/town_walls.gd) on a real item server:
#   1. a poor town gets no wall; a rich hamlet with its centre works laid out does;
#   2. Pax lays a ring of Palisade pieces round the founding stone a few a tick, with snap off (every piece on the circle), a Palisade gate
#      where the road crosses it, nothing in another building's lot; then one build order;
#   3. the guards open the built gate by day and shut it at night;
#   4. goblin blows force a shut gate open after gate_blows; the raid info and the "held" end;
#   5. the build order's end: built, or its site taken down (laid again later).
#   godot --headless --path . --script res://src/worldgen/tools/test_town_walls.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TownScript := preload("res://src/stream/server_town.gd")
const TownWalls := preload("res://src/stream/town_walls.gd")

const DIR := "user://test_town_walls"
const DAY := 86400.0

var failures: int = 0
var clock: Array = [100.0 * DAY + 9.0 * 3600.0]


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp", "items.json"]:
		DirAccess.remove_absolute(DIR + "/" + f)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return 10.0
	items.game_seconds = func(): return clock[0]
	items.setup(ItemTableScript.load_default(), DIR)

	var town = TownScript.new()
	town.game_seconds = func(): return clock[0]
	town.ground_height = func(_x, _z): return 10.0
	town.setup(DIR)
	town.items = items
	var walls = TownWalls.new(town)
	var wc: Dictionary = walls.cfg()
	check(not wc.is_empty() and str(wc.get("wall_bp", "")) == "log_palisade" and str(wc.get("gate_bp", "")) == "log_palisade_gate", "the wall's numbers load; it is the Palisade with the Palisade gate")

	# 1. When: the funds at the raid floor, the centre works laid out.
	var t: Dictionary = {"id": "town_9", "x": 0.0, "z": 0.0, "radius_m": 100.0, "log": [], "staff": [], "works": [], "stage": 1, "funds_copper": 100,
		"centre": {"stone": [0.0, 0.0]}, "hall": {"x": 8.0, "z": 0.0}, "pavilion": {"state": "built"}, "job_board": {"state": "built"}, "temple": {"state": "build"},
		"jobs": [{"id": "town_9_road_1", "kind": "road", "a": [0.0, 0.0], "b": [100.0, 0.0]},
			{"id": "town_9_inn_lot", "kind": "lot", "rect": {"x": 0.0, "z": 18.0, "dir": 0.0, "half_l": 6.0, "half_w": 5.0}},
			{"id": "town_9_house_1_lot", "kind": "lot", "rect": {"x": 0.0, "z": -27.0, "dir": 0.0, "half_l": 3.0, "half_w": 3.0}}]}
	town.towns.append(t)   # raid_info's Callables find the town by its id
	walls.tick(t)
	check(not walls.due(t) and not t.has("wall_ring"), "a poor town: no wall")
	t["funds_copper"] = 1000
	t["temple"] = {"state": "site"}
	check(not walls.due(t), "the temple is due and not laid out yet: no wall (the ring goes round it)")
	t["temple"] = {"state": "build"}
	check(walls.due(t), "a rich hamlet with its centre laid out: the wall is due")

	# 2. The ring.
	var want_r: float = clampf(18.0 + Vector2(6.0, 5.0).length() + float(wc["clear_m"]), float(wc["min_m"]), float(wc["max_m"]))
	check(is_equal_approx(walls.radius(t), want_r), "the ring's radius: the inn lot's far corner plus clear_m (%.1f, %.1f)" % [walls.radius(t), want_r])
	walls.tick(t)
	var ring: Dictionary = t.get("wall_ring", {})
	check(str(ring.get("state", "")) == "laying" and (ring["sites"] as Array).size() <= int(wc["lay_a_tick"]) and (ring["sites"] as Array).size() > 0, "Pax lays a few pieces a tick (%d)" % (ring.get("sites", []) as Array).size())
	var n: int = int(ring.get("n", 0))
	var r_mid: float = float(ring.get("r_mid", 0.0))
	check(absf(2.0 * r_mid * tan(PI / float(n)) - 2.0) < 0.001, "the pieces meet end to end round the ring (%d pieces, %.2f m out)" % [n, r_mid])

	for _k in 100:
		if str(t["wall_ring"].get("state", "")) == "laying":
			walls.tick(t)

	check(str(ring.get("state", "")) == "build" and str(t.get("town_wall", {}).get("state", "")) == "build", "then one build order (%s)" % str(t.get("log", []).slice(-2)))
	var job: Dictionary = {}

	for j in t["jobs"]:
		if str(j["id"]) == "town_9_town_wall_build":
			job = j

	var ids: Array = [int(t.get("town_wall", {}).get("id", 0))] + (job.get("sites", []) as Array).map(func(s): return int(s[0]))
	check(not job.is_empty() and str(job.get("works", "")) == "town_wall" and int(job.get("prio", 0)) == int(wc["prio"]), "the order: the town wall, prio %d" % int(wc["prio"]))
	var on_ring: bool = true
	var in_lot: bool = false
	var gates: Array = []

	for id in ids:
		var it: Dictionary = items._items.get(id, {})

		if it.is_empty():
			on_ring = false
			continue

		var p: Vector3 = it["pos"]
		on_ring = on_ring and absf(Vector2(p.x, p.z).length() - r_mid) < 0.05
		in_lot = in_lot or (absf(p.x) <= 3.5 and absf(p.z + 27.0) <= 3.5)

		if str(it["struct"]["kind"]) == "log_palisade_gate":
			gates.append(id)

	check(on_ring, "every piece stands on the circle (snap off: the ring keeps its shape)")
	check(not in_lot and ids.size() < n and ids.size() >= n - 4, "the house lot's spots are left out (%d of %d)" % [ids.size(), n])
	var g_rec: Array = ring.get("gates", [])
	check(gates.size() == 1 and g_rec.size() == 1 and float(g_rec[0][1]) > r_mid - 0.1 and absf(float(g_rec[0][2])) < 2.1, "one Palisade gate, where the road crosses the ring (%s)" % str(g_rec))

	# 3. The gates by day and by night (built: its site turned into the piece).
	check(walls.gates(t).is_empty() and walls.raid_info(t).is_empty(), "a gate still a blueprint site: no gate yet, no wall for a band")
	var gid: int = int(gates[0]) if not gates.is_empty() else 0

	if gid != 0:
		items._items[gid]["struct"].erase("site")

	walls.tick(t)
	var gs: Array = walls.gates(t)
	check(gs.size() == 1 and not bool(gs[0]["shut"]), "by day the guards open the built gate")
	clock[0] = 100.0 * DAY + 23.0 * 3600.0
	walls.tick(t)
	gs = walls.gates(t)
	check(gs.size() == 1 and bool(gs[0]["shut"]), "at night they shut it")
	items.crew_gate(gid, 0)
	walls.tick(t)
	check(items.crew_gate(gid, -1) == 0, "a player opened it at night: the guards leave it so")
	clock[0] = 101.0 * DAY + 9.0 * 3600.0
	walls.tick(t)
	clock[0] = 101.0 * DAY + 23.0 * 3600.0
	walls.tick(t)
	check(items.crew_gate(gid, -1) == 1, "the next night it is shut again")

	# 4. A raid on the wall (review #2896: a ring still building is no wall, though its gate stands).
	check(str(t["wall_ring"]["state"]) != "built" and walls.raid_info(t).is_empty(), "the ring not built yet: no wall for a band")
	check(walls.gate_post(t, 1).is_empty(), "the ring not built yet: no gate post for a night guard")
	t["wall_ring"]["state"] = "built"   # its build order done
	var info: Dictionary = walls.raid_info(t)
	check(not info.is_empty() and absf(float(info["r"]) - (r_mid - 0.7)) < 0.01 and (info["gates"] as Callable).call().size() == 1, "the raid info: the ring and its gate")
	var forced: bool = false

	for k in int(wc["gate_blows"]) - 1:
		forced = forced or bool((info["hit"] as Callable).call(gid))

	check(not forced and items.crew_gate(gid, -1) == 1, "%d blows: the gate holds" % (int(wc["gate_blows"]) - 1))
	forced = bool((info["hit"] as Callable).call(gid))
	check(forced and items.crew_gate(gid, -1) == 0 and str(t["log"].back()).contains("forced"), "one more: the gate is forced open")
	t.erase("defence")
	(info["credit"] as Callable).call(1, true)
	check(int(t.get("defence", {}).get("hits", 0)) == 1, "a goblin of the band hurt or killed by a player: it counts for the thanks (%s)" % str(t.get("defence", {})))
	check(walls.held(t, 6) == 0 and str(t["log"].back()).contains("held"), "a held raid: no loss, and the town log says so")

	# 5. The build order's end.
	t["town_wall"]["state"] = "built"
	walls.tick(t)
	check(str(t["wall_ring"]["state"]) == "built", "the order done: the wall stands")
	# 5b. Gate guards at night (design/GATE_GUARDS_PLAN.md): 2 m inside, 1.5 m beside the cart path, facing out.
	var gate0: Dictionary = walls.gates(t)[0]
	var out0: Vector2 = (gate0["out"] as Vector2).normalized()
	var gp: Vector2 = Vector2(gate0["pos"].x, gate0["pos"].z)
	var post1: Dictionary = walls.gate_post(t, 1)
	var p1: Vector2 = Vector2(post1["pos"].x, post1["pos"].z)
	check(is_equal_approx((gp - p1).dot(out0), 2.0) and is_equal_approx(absf((p1 - gp).dot(out0.orthogonal())), 1.5), "the night guard stands 2 m inside the gate, 1.5 m to the side (%s, gate %s)" % [str(p1), str(gp)])
	check((Vector2(post1["face"].x, post1["face"].z) - p1).normalized().dot(out0) > 0.99, "and faces out through it")
	var p3: Vector2 = Vector2(walls.gate_post(t, 3)["pos"].x, walls.gate_post(t, 3)["pos"].z)
	check(is_equal_approx(p3.distance_to(p1), 3.0) and is_equal_approx((gp - p3).dot(out0), 2.0), "one gate: the second night guard stands on the other side of the cart path")
	var p5: Vector2 = Vector2(walls.gate_post(t, 5)["pos"].x, walls.gate_post(t, 5)["pos"].z)
	check(is_equal_approx((p5 - gp).dot(out0.orthogonal()), 2.0 * (p1 - gp).dot(out0.orthogonal())), "the third: on the first side, 3 m out")
	var gate_rows: Array = t["wall_ring"]["gates"]
	var rc: Vector2 = Vector2(float(t["wall_ring"]["c"][0]), float(t["wall_ring"]["c"][1]))
	var gp2: Vector2 = rc * 2.0 - gp   # a second gate across the ring (the same gate piece stands in for it)
	gate_rows.append([gate_rows[0][0], gp2.x, gp2.y, -float(gate_rows[0][3]), -float(gate_rows[0][4])])
	var q3: Vector2 = Vector2(walls.gate_post(t, 3)["pos"].x, walls.gate_post(t, 3)["pos"].z)
	check(walls.gates(t).size() == 2 and q3.distance_to(gp2) < 3.0 and Vector2(walls.gate_post(t, 1)["pos"].x, walls.gate_post(t, 1)["pos"].z).distance_to(gp) < 3.0, "two gates: night guards 1 and 3 take one gate each (%s)" % str(q3))
	gate_rows.pop_back()

	# 6. Ladders by the gates (Defend the town slice 2).
	walls.tick(t)
	check(not t["wall_ring"].has("ladders"), "no sawmill yet (the Ladder costs lumber): no ladders")
	t["works"] = ["sawmill"]
	walls.tick(t)
	walls.tick(t)
	check(str(t["wall_ring"].get("ladders", {}).get("state", "")) == "laying", "with a sawmill: Pax lays the ladders a few a tick")
	t["wall_ring"] = JSON.parse_string(JSON.stringify(t["wall_ring"]))   # a save and reload while laying: ints come back as floats

	for _k in 20:
		walls.tick(t)

	var lj: Dictionary = {}

	for j in t["jobs"]:
		if str(j["id"]) == "town_9_town_ladders_build":
			lj = j

	var lids: Array = ([int(t.get("town_ladders", {}).get("id", 0))] + (lj.get("sites", []) as Array).map(func(s): return int(s[0]))) if not lj.is_empty() else []
	check(str(t["wall_ring"].get("ladders", {}).get("state", "")) == "build" and str(lj.get("works", "")) == "town_ladders" and int(lj.get("prio", 0)) > int(wc["prio"]), "with a sawmill: one build order for the ladders, after the wall (%s)" % str(t["log"].slice(-2)))
	var by_gate: bool = lids.size() == 2
	var g0: Vector2 = Vector2(float(g_rec[0][1]), float(g_rec[0][2])) if not g_rec.is_empty() else Vector2.ZERO

	for id in lids:
		var it: Dictionary = items._items.get(id, {})
		by_gate = by_gate and not it.is_empty() and str(it["struct"]["kind"]) == "ladder"

		if not it.is_empty():
			var p: Vector3 = it["pos"]
			by_gate = by_gate and Vector2(p.x, p.z).length() < r_mid - 0.2 and Vector2(p.x, p.z).distance_to(g0) < 3.0

	check(by_gate, "two Ladders inside the wall, one each side of the gate (%s)" % str(lids))
	t["town_ladders"]["state"] = "built"
	t["works"].append("town_ladders")   # as ServerTown._build_step does at the end of an order
	walls.tick(t)
	check(str(t["wall_ring"]["ladders"]["state"]) == "built" and not t["works"].has("town_ladders"), "the order done: the ladders stand, and they count as no building for the next stage")
	var lot_ring: Dictionary = t["wall_ring"].duplicate(true)
	var near: Array = walls.ladder_spots(t, lot_ring)
	t["jobs"].append({"id": "town_9_test_lot", "kind": "lot", "rect": {"x": float(near[0][0]), "z": float(near[0][1]), "dir": 0.0, "half_l": 1.5, "half_w": 1.5}})
	check(near.size() == 2 and walls.ladder_spots(t, lot_ring).size() == 1, "a wall spot inside a lot has no wall piece: no ladder there")
	t["jobs"].pop_back()
	t["wall_ring"]["ladders"]["state"] = "build"
	t["town_ladders"] = {"state": "site"}
	walls.tick(t)
	check(str(t["wall_ring"]["ladders"]["state"]) == "wait" and not t.has("town_ladders"), "their sites taken down: laid again later")
	t["wall_ring"]["state"] = "build"
	t["town_wall"] = {"state": "site"}
	walls.tick(t)
	check(str(t["wall_ring"]["state"]) == "wait" and not t.has("town_wall"), "its site taken down: laid again later")
	clock[0] += float(wc["retry_days"]) * DAY
	walls.tick(t)
	var again: Dictionary = t["wall_ring"]
	check(str(again["state"]) == "laying" and (again["gates"] as Array).size() == 1, "laid again, the old gate kept")

	for _k in 100:
		if str(t["wall_ring"].get("state", "")) == "laying":
			walls.tick(t)

	check((t["wall_ring"]["gates"] as Array).size() == 1, "no second gate beside the old one (%s)" % str(t["wall_ring"]["gates"]))
	print("test_town_walls: ", "PASS" if failures == 0 else "%d FAILURES" % failures)
	quit(1 if failures > 0 else 0)

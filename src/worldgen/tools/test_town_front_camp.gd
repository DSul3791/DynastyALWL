extends SceneTree

# Town logistics slice L1b (src/stream/town_front_camp.gd; plan /mnt/project-files/design/TOWN_LOGISTICS_PLAN.md 3.3.3a): camp workers at a
# far front belong to the nearest done drop-off site; one fire with a lean-to each side (open to it) for each 2 of them, past the loop's far
# side; a straw bed in each lean-to once both stand; off shift each sleeps in his bed, else his lean-to, else by his fire.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_front_camp.gd

const TownScript := preload("res://src/stream/server_town.gd")
const Camp := preload("res://src/stream/town_front_camp.gd")
const DIR := "user://test_town_front_camp"
const DAY := 86400.0
const H := 3600.0

var failures: int = 0
var clock: float = 0.0


class FakeItems:
	var calls: Array = []   # [bp, at, yaw]
	var next_id: int = 100
	var refuse: String = ""   # a blueprint id every spot refuses

	func crew_place_site(bp: String, at: Vector3, yaw: int, _town: String) -> Dictionary:
		calls.append([bp, at, yaw])

		if bp == refuse:
			return {"why": "refused"}

		next_id += 1
		return {"id": next_id, "y": 0.0}


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _near(a: Vector3, b: Vector2) -> bool:
	return Vector2(a.x, a.z).distance_to(b) < 0.11


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp"]:
		DirAccess.remove_absolute(DIR.path_join(f))

	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.setup(DIR)
	var fake := FakeItems.new()
	town.items = fake
	town.cfg["road_camp"] = {"drop_m": 300.0, "back_m": 9.0, "pair_gap_m": 16.0, "lean_to_m": 5.0, "bed_back_m": 0.8, "ground_m": 2.5, "most_pairs": 6, "prio": 300}
	clock = 200.0 * DAY + 19.0 * H
	var drop_job: Dictionary = {"id": "fc_drop1", "kind": "drop", "name": "the drop-off site 1", "drop": 1, "state": "done", "workers": [], "after": [], "prio": 421}
	var t: Dictionary = {"id": "fc", "name": "Ashby", "staff": ["fc_a", "fc_b", "fc_c", "fc_far", "fc_home"], "funds_copper": 1000, "log": [], "hall": null, "x": 0.0, "z": 0.0,
		"jobs": [drop_job], "drops": [{"id": 1, "area": 1, "x": 400.0, "z": 0.0, "far": 0.0, "r": 12.0, "spots": [], "held": {}, "piles": {}, "slots": [], "res": {}}]}
	town.towns = [t]
	town.staff = {}

	for id in t["staff"]:
		town.staff[id] = {"id": id, "town": "fc", "name": id, "role": "worker", "wage_copper": 20}

	town.staff["fc_a"]["camp_at"] = [410.0, 5.0]
	town.staff["fc_b"]["camp_at"] = [380.0, -20.0]
	town.staff["fc_c"]["camp_at"] = [450.0, 0.0]
	town.staff["fc_far"]["camp_at"] = [1000.0, 0.0]

	# 1. Who belongs to the camp.
	Camp.plan(town, t)
	check(int(town.staff["fc_a"].get("camp_drop", -1)) == 1 and int(town.staff["fc_b"].get("camp_drop", -1)) == 1 and int(town.staff["fc_c"].get("camp_drop", -1)) == 1, "the 3 workers with a front near drop-off site 1 belong to its camp")
	check(not town.staff["fc_far"].has("camp_drop"), "a front 600 m from the site: no road camp (the old ring off his front)")
	check(not town.staff["fc_home"].has("camp_drop"), "a worker with no far front: no road camp")

	# 2. The pairs: a fire and two lean-tos open to it, for each 2 workers.
	var pairs: Array = t.get("road_camps", {}).get("1", {}).get("pairs", [])
	check(pairs.size() == 2, "3 camp workers: 2 fires (%d)" % pairs.size())
	var fire0: Vector2 = Vector2(421.0, 0.0)
	check(pairs.size() == 2 and Vector2(float(pairs[0]["fire"][0]), float(pairs[0]["fire"][1])).distance_to(fire0) < 0.11, "the first fire past the loop's far side: r 12 + back 9 m (%s)" % str(pairs[0]["fire"] if not pairs.is_empty() else []))
	check(pairs.size() == 2 and absf(float(pairs[1]["fire"][0]) - 421.0) < 0.11 and absf(absf(float(pairs[1]["fire"][1])) - 16.0) < 0.11, "the second fire along the row, 16 m on")
	var lt: Array = Camp.lean_tos(town, t["drops"][0], fire0)
	var open_ok: bool = lt.size() == 2

	for l in lt:
		var to_fire: Vector2 = (fire0 - (l[0] as Vector2)).normalized()
		var open_dir: Vector2 = Vector2(sin(deg_to_rad(float(l[1]))), cos(deg_to_rad(float(l[1]))))   # a yaw turns +z (the open side) to (sin, cos)
		open_ok = open_ok and open_dir.dot(to_fire) > 0.99 and absf((l[0] as Vector2).distance_to(fire0) - 5.0) < 0.01

	check(open_ok, "a lean-to each side of the fire, 5 m off, its open side to the fire (%s)" % str(lt))
	check(absf((lt[0][0] as Vector2).y - (lt[1][0] as Vector2).y) > 9.9, "the two lean-tos on opposite sides")
	var laid: Array = fake.calls.map(func(c): return str(c[0]))
	check(laid.count("campfire") == 2 and laid.count("lean_to") == 4 and laid.count("straw_bed") == 0, "laid: 2 campfire and 4 lean_to blueprint sites, no beds yet (%s)" % str(laid))
	var job0: Dictionary = {}

	for j in t["jobs"]:
		if str(j["id"]) == "fc_rcamp1_1":
			job0 = j

	check(str(job0.get("kind", "")) == "build" and str(job0.get("works", "")) == "rcamp1_1" and (job0.get("sites", []) as Array).size() == 2 and job0.get("after", []) == ["fc_drop1"] and int(job0.get("prio", 0)) == 300, "one build order a pair: the fire first, then its 2 lean-tos, after the drop-off site (%s)" % str(job0))
	check(str(t.get("rcamp1_1", {}).get("state", "")) == "placing", "the pair's works record: placing")
	var jobs_n: int = (t["jobs"] as Array).size()
	var calls_n: int = fake.calls.size()
	Camp.plan(town, t)
	check((t["jobs"] as Array).size() == jobs_n and fake.calls.size() == calls_n, "the next shift end: nothing laid twice")

	# 3. Where each sleeps.
	var a: Array = Camp.camp_spot(town, t, town.staff["fc_a"])
	check(not a.is_empty() and _near(a[0], Vector2(421.0, -2.5)) and _near(a[1], fire0), "no lean-to yet: on the ground by his fire, facing it (%s)" % str(a))
	var b: Array = Camp.camp_spot(town, t, town.staff["fc_b"])
	check(not b.is_empty() and _near(b[0], Vector2(421.0, 2.5)), "his mate on the fire's other side (%s)" % str(b))
	var c3: Array = Camp.camp_spot(town, t, town.staff["fc_c"])
	check(not c3.is_empty() and _near(c3[1], Vector2(float(pairs[1]["fire"][0]), float(pairs[1]["fire"][1]))), "the third worker at the second fire")
	check(Camp.camp_spot(town, t, town.staff["fc_far"]).is_empty(), "no road camp: [] (the old ring)")
	t["rcamp1_1"]["state"] = "built"
	var tos: Array = pairs[0]["tos"]
	a = Camp.camp_spot(town, t, town.staff["fc_a"])
	check(_near(a[0], Vector2(float(tos[0][0]), float(tos[0][1]))), "the lean-tos stand: under his lean-to (%s)" % str(a))

	# 4. The beds, once the lean-tos stand.
	Camp.plan(town, t)
	var beds: Array = pairs[0].get("beds", [])
	laid = fake.calls.map(func(c): return str(c[0]))
	check(beds.size() == 2 and laid.count("straw_bed") == 2, "both lean-tos stand: a Straw - Bed laid in each (%s)" % str(beds))
	check(beds.size() == 2 and Vector2(float(beds[0][0]), float(beds[0][1])).distance_to(fire0) > 5.7, "the bed under the roof, behind the lean-to's middle (from the fire)")
	check((pairs[1].get("beds", []) as Array).is_empty(), "the second pair's lean-tos are not built: no beds there yet")
	var bed_job: bool = (t["jobs"] as Array).any(func(j): return str(j["id"]) == "fc_rcamp1_1_beds" and str(j.get("works", "")) == "rcamp1_1_beds")
	check(bed_job, "the beds' build order")
	a = Camp.camp_spot(town, t, town.staff["fc_a"])
	check(_near(a[0], Vector2(float(tos[0][0]), float(tos[0][1]))), "beds laid but not built: still under his lean-to")
	t["rcamp1_1_beds"]["state"] = "built"
	a = Camp.camp_spot(town, t, town.staff["fc_a"])
	check(_near(a[0], Vector2(float(beds[0][0]), float(beds[0][1]))), "the bed stands: he sleeps in it")
	calls_n = fake.calls.size()
	Camp.plan(town, t)
	check(fake.calls.size() == calls_n, "beds laid once")

	# 5. Guards.
	town.staff["fc_c"].erase("camp_at")
	Camp.plan(town, t)
	check(not town.staff["fc_c"].has("camp_drop"), "his front is near again (camp_at gone): out of the road camp")
	drop_job["state"] = "open"
	Camp.plan(town, t)
	check(not town.staff["fc_a"].has("camp_drop"), "the drop-off site not made yet: no road camp")
	drop_job["state"] = "done"
	var t2: Dictionary = {"id": "fd", "name": "Bly", "staff": ["fd_a"], "log": [], "jobs": [{"id": "fd_drop1", "kind": "drop", "state": "done", "workers": [], "after": []}],
		"drops": [{"id": 1, "x": 0.0, "z": 0.0, "far": 0.0, "r": 12.0}]}
	town.towns.append(t2)
	town.staff["fd_a"] = {"id": "fd_a", "town": "fd", "name": "Cal", "role": "worker", "camp_at": [5.0, 0.0]}
	fake.refuse = "campfire"
	Camp.plan(town, t2)
	check((t2.get("road_camps", {}).get("1", {}).get("pairs", []) as Array).is_empty() and (t2["jobs"] as Array).size() == 1, "the fire cannot be laid: no pair, no order")
	check(fake.calls.slice(fake.calls.size() - 5).all(func(c): return str(c[0]) == "campfire"), "no lean-to sites laid without their fire")
	check(Camp.camp_spot(town, t2, town.staff["fd_a"]).is_empty(), "no pair for him: the old ring")
	fake.refuse = ""
	town.cfg.erase("road_camp")
	t2.erase("road_camps")
	Camp.plan(town, t2)
	check(not t2.has("road_camps") and (t2["jobs"] as Array).size() == 1 and fake.calls.size() == calls_n + 5, "no road_camp block in town.json: nothing laid")

	print("test_town_front_camp: %s (%d failed)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)

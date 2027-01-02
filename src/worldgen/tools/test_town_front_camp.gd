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

	var piles: Dictionary = {}   # id -> {"n", "pos", "num"}

	func crew_pile_goods(pile_id: int, at: Vector3, number: int, count: int, _town: String) -> int:
		if piles.has(pile_id):
			piles[pile_id]["n"] = int(piles[pile_id]["n"]) + count
			return pile_id

		next_id += 1
		piles[next_id] = {"n": count, "pos": at, "num": number}
		return next_id

	func crew_pile_count(pile_id: int, _town: String) -> int:
		return int(piles.get(pile_id, {}).get("n", 0))

	func crew_pile_take(pile_id: int, _town: String, most: int) -> Array:
		if not piles.has(pile_id) or most <= 0:
			return [0, 0]

		var n: int = mini(int(piles[pile_id]["n"]), most)
		piles[pile_id]["n"] = int(piles[pile_id]["n"]) - n
		return [int(piles[pile_id]["num"]), n]

	func crew_item_pos(id: int) -> Vector3:
		return piles.get(id, {}).get("pos", Vector3.INF)

	func crew_item_kg(_item: String) -> float:
		return 0.5

	func town_item_number(item: String) -> int:
		return 7 if item == "carrot" else 8

	func town_item_id(number: int) -> String:
		return "carrot" if number == 7 else "stone"


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _near(a: Vector3, b: Vector2) -> bool:
	return Vector2(a.x, a.z).distance_to(b) < 0.11


func _init() -> void:
	preload("res://src/stream/town_food.gd")._vitals = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()   # food plan N2: town logic runs on pinned food kcal (town_food_pin.gd)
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

	# 2b. Off shift the tick stops orders each frame; the road camps are planned at most once each FRONT_PLAN_EVERY_S game seconds a town (perf).
	var at_clock: float = clock
	town.staff["fc_a"].erase("camp_drop")
	town._stop_orders(t)
	check(int(town.staff["fc_a"].get("camp_drop", -1)) == 1, "the first off-shift stop plans the road camps at once")
	town.staff["fc_a"].erase("camp_drop")
	town._stop_orders(t)
	check(not town.staff["fc_a"].has("camp_drop"), "the next frame, same game second: no plan again")
	clock = at_clock + TownScript.FRONT_PLAN_EVERY_S
	town._stop_orders(t)
	check(int(town.staff["fc_a"].get("camp_drop", -1)) == 1, "%d game seconds later: planned again" % int(TownScript.FRONT_PLAN_EVERY_S))
	town.staff["fc_a"].erase("camp_drop")
	clock = at_clock - 1000.0
	town._stop_orders(t)
	check(int(town.staff["fc_a"].get("camp_drop", -1)) == 1, "a clock set back: planned at once")
	clock = at_clock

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
	var tries_n: int = fake.calls.size()
	var clock_was: float = clock
	Camp.plan(town, t2)
	check(fake.calls.size() == tries_n, "a refused fire spot is not tried again the same day (live 16460: 29,107 tries in 3 days)")
	clock += DAY
	Camp.plan(town, t2)
	var next_fire: Vector3 = fake.calls[tries_n][1]
	check(fake.calls.size() == tries_n + 5 and absf(absf(next_fire.z) - 16.0) < 0.11, "the next day Pax tries the next spot along the row (%s)" % str(next_fire))
	fake.refuse = ""
	clock += DAY
	Camp.plan(town, t2)
	var fd_pairs: Array = t2.get("road_camps", {}).get("1", {}).get("pairs", [])
	check(fd_pairs.size() == 1 and str(fd_pairs[0]["works"]) == "rcamp1_3", "once a spot takes it, the pair is laid there, with its own works id (%s)" % str(fd_pairs))
	clock = clock_was
	fake.refuse = ""
	town.cfg.erase("road_camp")
	t2.erase("road_camps")
	calls_n = fake.calls.size()
	var jobs_fd: int = (t2["jobs"] as Array).size()
	Camp.plan(town, t2)
	check(not t2.has("road_camps") and (t2["jobs"] as Array).size() == jobs_fd and fake.calls.size() == calls_n, "no road_camp block in town.json: nothing laid")

	# 6. L1c: camp food (fetched by a camp worker on his own time, eaten with one meal charge).
	town.cfg["road_camp"] = {"drop_m": 300.0, "back_m": 9.0, "pair_gap_m": 16.0, "lean_to_m": 5.0, "bed_back_m": 0.8, "ground_m": 2.5, "most_pairs": 6, "prio": 300,
		"order_days": 2, "carry_kg": 20.0, "take_m": 2.0, "food_m": 3.0}
	town.cfg["forage"]["meal_items"] = 4
	var t3: Dictionary = {"id": "fe", "name": "Cray", "staff": ["fe_a", "fe_b"], "log": [], "jobs": [{"id": "fe_drop1", "kind": "drop", "state": "done", "workers": [], "after": []}],
		"drops": [{"id": 1, "x": 0.0, "z": 0.0, "far": 0.0, "r": 12.0}]}
	town.towns.append(t3)
	town.staff["fe_a"] = {"id": "fe_a", "town": "fe", "name": "Ada", "role": "worker", "camp_at": [5.0, 0.0]}
	town.staff["fe_b"] = {"id": "fe_b", "town": "fe", "name": "Bo", "role": "worker", "camp_at": [6.0, 0.0]}
	Camp.plan(town, t3)
	var fa: Dictionary = town.staff["fe_a"]
	check(str(fa.get("camp_fetch", {}).get("stage", "")) == "out" and not town.staff["fe_b"].has("camp_fetch"), "no food at the camp (under 2 days x 2 workers x 4): one worker is sent to fetch")
	check(not Camp.camp_eat(town, t3, fa), "no camp food: the meal charge uses the town larder, as before")
	var carrots: int = fake.crew_pile_goods(-1, Vector3(-200, 0, 0), 7, 50, "fe")
	t3["camp_piles"] = {"carrot": carrots}
	var fn: Dictionary = {"id": "fe_a", "pos": Vector3(21, 0, 0)}
	var go: Dictionary = Camp.fetch_plan(town, t3, fa, fn)
	check(go.has("goal") and _near(go["goal"], Vector2(-200, 0)), "he walks to the town's food pile (%s)" % str(go))
	fn["pos"] = Vector3(-200, 0, 0)
	Camp.fetch_plan(town, t3, fa, fn)
	check(str(fa.get("camp_fetch", {}).get("stage", "")) == "back" and int(fa["camp_fetch"].get("n", 0)) == 40 and fake.crew_pile_count(carrots, "fe") == 10, "at the pile he takes 20 kg: 40 carrots of 0.5 kg (%s)" % str(fa.get("camp_fetch", {})))
	go = Camp.fetch_plan(town, t3, fa, fn)
	var fs: Vector3 = Camp.food_spot(town, t3, 1, "carrot")
	check(go.has("goal") and _near(go["goal"], Vector2(fs.x, fs.z)) and _near(fs, Vector2(24, 0)), "back to the camp's food spot, 3 m past the first fire (%s)" % str(fs))
	fn["pos"] = fs
	Camp.fetch_plan(town, t3, fa, fn)
	var camp3: Dictionary = t3["road_camps"]["1"]
	check(not fa.has("camp_fetch") and Camp.food_held(town, t3, camp3) == 40, "he piles the 40 carrots by the fire; the fetch is over")
	check(not Camp.camp_eat(town, t3, fa) and Camp.food_held(town, t3, camp3) == 40, "40 carrots are 1,200 kcal, under a day of meals (2,400 kcal, food plan F1b): none eaten, the town larder")
	var cpile: int = int((camp3["food"] as Dictionary).values()[0])
	fake.crew_pile_goods(cpile, Vector3.ZERO, 7, 60, "fe")   # 100 carrots
	check(Camp.camp_eat(town, t3, fa) and Camp.food_held(town, t3, camp3) == 20 and int(t3.get("camp_meals", 0)) == 1, "the day's meals off the camp's pile by kcal: 80 carrots")
	Camp.plan(town, t3)
	check(str(fa.get("camp_fetch", {}).get("stage", "")) == "out", "20 carrots (600 kcal), under 2 days x 2 workers (9,600 kcal): a fetch")
	fa.erase("camp_fetch")
	fake.crew_pile_goods(cpile, Vector3.ZERO, 7, 300, "fe")   # 320 carrots, 9,600 kcal
	Camp.plan(town, t3)
	check(not fa.has("camp_fetch") and not town.staff["fe_b"].has("camp_fetch"), "320 carrots, 2 days of meals in kcal: no fetch")
	t3["road_camps"]["9"] = {"pairs": [], "food": {"carrot": fake.crew_pile_goods(-1, Vector3(-50, 0, 0), 7, 12, "fe")}}
	fa["camp_fetch"] = {"stage": "out"}
	go = Camp.fetch_plan(town, t3, fa, {"id": "fe_a", "pos": Vector3(21, 0, 0)})
	check(go.has("goal") and _near(go["goal"], Vector2(-50, 0)), "an old camp with no crew: its food is fetched forward first (%s)" % str(go))
	t3["road_camps"].erase("9")
	fake.piles[carrots]["n"] = 0
	fa["camp_fetch"] = {"stage": "out"}
	Camp.fetch_plan(town, t3, fa, {"id": "fe_a", "pos": Vector3(21, 0, 0)})
	check(not fa.has("camp_fetch"), "no food anywhere: the fetch ends")
	fa["camp_fetch"] = {"stage": "out"}
	fa.erase("camp_drop")
	check(Camp.fetch_plan(town, t3, fa, fn).is_empty() and not fa.has("camp_fetch"), "out of the camp before setting off: no fetch")
	fa["camp_drop"] = 1

	# 7. L1c: Pax lays a drop-off site for a camp with none near.
	var t4: Dictionary = {"id": "fg", "name": "Dun", "staff": ["fg_a"], "log": [], "drops": [], "roads": [{"name": "Mountain Rd", "to": "mountain", "points": [[0.0, 0.0], [100.0, 0.0], [200.0, 0.0]]}],
		"jobs": [{"id": "fg_mountain_1", "kind": "road", "state": "done", "workers": [], "after": []}, {"id": "fg_mountain_2", "kind": "road", "state": "open", "workers": [], "after": []}]}
	town.towns.append(t4)
	town.staff["fg_a"] = {"id": "fg_a", "town": "fg", "name": "Edd", "role": "worker", "camp_at": [190.0, 0.0]}
	Camp.plan(town, t4)
	check((t4["drops"] as Array).size() == 1 and int(t4["drops"][0].get("area", 0)) == 201 and t4.get("camp_drop_tries", {}).has("mountain:0"), "no site near: Pax lays one on the done road piece nearest the front (%s)" % str(t4.get("camp_drop_tries", {})))
	check((t4["jobs"] as Array).any(func(j): return str(j.get("kind", "")) == "drop"), "its build order")
	check(not town.staff["fg_a"].has("camp_drop"), "not made yet: he camps off his front (the old ring)")
	Camp.plan(town, t4)
	check((t4["drops"] as Array).size() == 1, "laid once a road piece")
	town.staff["fg_a"]["camp_at"] = [700.0, 0.0]
	t4["camp_drop_tries"] = {}
	t4["drops"] = []
	Camp.plan(town, t4)
	check((t4["drops"] as Array).is_empty(), "no done road piece within 300 m of the front: no site")

	# 8. L1d: the map mark.
	var marks: Array = Camp.marks_near(town, Vector3(30, 0, 0), 50.0)
	check(marks.any(func(m): return str(m[0]) == "campfire:road_camp" and str(m[3]) == "Road camp" and absf(float(m[1]) - 21.0) < 0.11), "a player 9 m from a road camp in use: a Road camp mark at its first fire (%s)" % str(marks))
	check(Camp.marks_near(town, Vector3(300, 0, 0), 50.0).filter(func(m): return absf(float(m[1]) - 21.0) < 0.11 and absf(float(m[2])) < 0.11).is_empty(), "279 m away: no mark")
	town.staff["fe_a"].erase("camp_drop")
	town.staff["fe_b"].erase("camp_drop")
	check(Camp.marks_near(town, Vector3(30, 0, 0), 50.0).filter(func(m): return absf(float(m[2])) < 0.11 and absf(float(m[1]) - 21.0) < 0.11).is_empty(), "the crew moved on: the old camp is not marked")

	print("test_town_front_camp: %s (%d failed)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)

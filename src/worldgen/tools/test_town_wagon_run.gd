extends SceneTree

# Town logistics slice L2a (src/stream/town_wagon_run.gd; plan /mnt/project-files/design/TOWN_LOGISTICS_PLAN.md 3.4.1-3.4.2): the town wagon
# at the player vehicle pace (speed x load x climb x ground, server_carts rules), the follow step from the pace, and the leg rule (a leg starts
# from a halt only if it ends before the shift does).
#   godot --headless --path . --script res://src/worldgen/tools/test_town_wagon_run.gd

const TownScript := preload("res://src/stream/server_town.gd")
const Run := preload("res://src/stream/town_wagon_run.gd")
const DIR := "user://test_town_wagon_run"
const DAY := 86400.0
const H := 3600.0

var failures: int = 0
var clock: float = 0.0


class FakeItems:
	func crew_item_kg(_item: String) -> float:
		return 1.5

	func town_item_id(_number: int) -> String:
		return "copper_ore"

	func town_item_number(_item: String) -> int:
		return 12

	var piles: Dictionary = {}

	func crew_pile_count(pile: int, _town: String) -> int:
		return int(piles.get(pile, 0))

	func crew_pile_take(pile: int, _town: String, want: int) -> Array:
		var n: int = mini(int(piles.get(pile, 0)), want)
		piles[pile] = int(piles.get(pile, 0)) - n
		return [pile, n]


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp"]:
		DirAccess.remove_absolute(DIR.path_join(f))

	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.setup(DIR)
	town.items = FakeItems.new()
	town.cfg["work_hours"] = [7, 18]
	town.cfg.erase("work_sun_margin_h")
	town.cfg["wagon_run"] = {"road_x": 1.3, "step_s": 2.5, "halt_m": 10.0}
	var t: Dictionary = {"id": "wr", "name": "Ashby", "staff": [], "log": [], "x": 0.0, "z": 0.0,
		"yard": {"x": 0.0, "z": 0.0, "dir": 0.0, "half_l": 25.0, "half_w": 25.0},
		"drops": [{"id": 1, "x": 500.0, "z": 0.0, "r": 12.0}, {"id": 2, "x": -500.0, "z": 0.0, "r": 12.0}],
		"jobs": [{"id": "wr_drop1", "kind": "drop", "state": "done", "workers": [], "after": []}, {"id": "wr_drop2", "kind": "drop", "state": "open", "workers": [], "after": []}]}
	town.towns = [t]
	var empty: Dictionary = {"cargo": {}}
	var full: Dictionary = {"cargo": {"12": 200}}   # 200 x 1.5 kg = 300 kg
	var half: Dictionary = {"cargo": {"12": 100}}

	# 1. Pace: the player's vehicle rule.
	check(is_equal_approx(float(Run.vehicle(town).get("speed_mps", 0.0)), 2.8) and is_equal_approx(Run.max_kg(town), 300.0), "the small wagon: 2.8 m/s, 300 kg (structures.json)")
	check(is_equal_approx(Run.load_kg(town, full), 300.0), "the order's cargo: 300 kg")
	check(is_equal_approx(Run.pace(town, empty), 2.8), "empty on the flat: 2.8 m/s (was 1.6, the carter's walk)")
	check(is_equal_approx(Run.pace(town, full), 1.68), "full (300 kg): 2.8 x (1 - 0.4) = 1.68 m/s (%.3f)" % Run.pace(town, full))
	check(is_equal_approx(Run.pace(town, half), 2.24), "half full: 2.24 m/s")
	check(is_equal_approx(Run.pace(town, full, 0.2), 1.26), "full, 1 in 5 up: climb 0.75 -> 1.26 m/s (%.3f)" % Run.pace(town, full, 0.2))
	check(is_equal_approx(Run.pace(town, empty, 0.0, "snow"), 1.68), "empty in snow (0.6): 1.68 m/s")
	check(is_equal_approx(Run.pace(town, full, 1.0), 0.3), "too steep: never stopped dead (0.3 m/s)")

	# 2. Halts.
	check(Run.at_halt(town, t, Vector2(30, 0)), "in the yard: a halt")
	check(not Run.at_halt(town, t, Vector2(100, 0)), "on the road: not a halt")
	check(Run.at_halt(town, t, Vector2(520, 0)), "by a done drop-off loop: a halt")
	check(not Run.at_halt(town, t, Vector2(-520, 0)), "by a drop-off site not made yet: not a halt")

	check(not Run.at_halt(town, t, Vector2(-300, 300)), "no sawmill yet: its spot is not a halt")
	t["sawmill"] = {"state": "built", "at": [-300.0, 300.0]}
	check(Run.at_halt(town, t, Vector2(-294, 300)), "by the built sawmill (the mill run's stand): a halt")
	t.erase("sawmill")

	# 3. Dave 29 Dec 2026: a carter never ends his shift before his last load is in town; on the road he keeps going home (no night halts).
	var home_spot: Vector2 = town._yard_unload_spot(t["yard"])
	clock = 200.0 * DAY + 17.0 * H
	var job: Dictionary = {"cargo": {}}
	var r: Dictionary = Run.drive(town, t, job, Vector3(0, 0, 0), Vector2(400, 0))
	check(not r.has("wait") and not r.has("to") and is_equal_approx(float(r.get("mps", 0.0)), 2.8), "an empty 400 m leg at 17 h: it starts, no night halt (%s)" % str(r))
	check(not Run.after_shift(town, t), "17 h: on shift")
	clock = 200.0 * DAY + 18.5 * H
	check(Run.after_shift(town, t), "18.5 h: the shift (7-18) is over")
	job = {"cargo": {"12": 100}}
	r = Run.drive(town, t, job, Vector3(300, 0, 0), Vector2(500, 0))
	check(bool(job.get("full", false)) and r.get("to", Vector2.INF) == home_spot, "after the shift with goods on board: home as a full load, to the yard (%s)" % str(r))
	job = {"cargo": {"12": 200}, "full": true}
	r = Run.drive(town, t, job, Vector3(500, 0, 0), home_spot)
	check(not r.has("wait") and not r.has("to") and is_equal_approx(float(r.get("mps", 0.0)), 1.68), "a full load home past the shift's end: it keeps going at 1.68 m/s")
	job = {"cargo": {}}
	r = Run.drive(town, t, job, Vector3(300, 0, 0), Vector2(500, 0))
	check(r.get("to", Vector2.INF) == home_spot and not job.has("full"), "empty on its way out after the shift: straight home")
	job = {"cargo": {}, "mill": "out"}
	r = Run.drive(town, t, job, Vector3(300, 0, 0), Vector2(500, 0))
	check(not job.has("mill") and r.get("to", Vector2.INF) == home_spot, "a mill trip out with no lumber yet: it turns back")
	job = {"cargo": {}, "supplies": {"job": "x", "item": "lumber", "n": 50}}
	check(not Run.drive(town, t, job, Vector3(100, 0, 0), Vector2(200, 0)).has("to"), "a supplies load for a build site: delivered first")
	var oj: Dictionary = {"id": "wr_ot", "kind": "wagon", "state": "working", "workers": ["wr_c"], "after": [], "cargo": {}}
	t["jobs"].append(oj)
	t["wagon"] = {"pos": [300.0, 0.0, 0.0]}
	check(Run.overtime(town, t, {"id": "wr_c", "role": "carter"}), "the carter's wagon on the road past the shift: he stays on (overtime)")
	t["wagon"]["pos"] = [5.0, 0.0, 0.0]
	check(not Run.overtime(town, t, {"id": "wr_c", "role": "carter"}), "the wagon home in the yard and empty: his shift ends")
	oj["cargo"] = {"12": 10}
	check(Run.overtime(town, t, {"id": "wr_c", "role": "carter"}), "in the yard with a load not unloaded yet: he stays on")
	check(not Run.overtime(town, t, {"id": "wr_x"}), "a worker who holds no wagon order: no overtime")
	check(not Run.overtime(town, t, {"id": "wr_c", "role": "miner"}), "a role that never drives: no overtime (checked first)")
	# _stop_orders at the shift end (review 5c1ef82e must 1): the order of a carter in overtime stays held; home and empty, it is put down.
	town.staff["wr_c"] = {"id": "wr_c", "role": "carter", "town": "wr"}
	t["wagon"]["pos"] = [300.0, 0.0, 0.0]
	oj["cargo"] = {"12": 10}
	town._stop_orders(t)
	check(str(oj["state"]) == "working" and (oj["workers"] as Array) == ["wr_c"], "_stop_orders past the shift: the wagon on the road with goods keeps its carter")
	check(Run.overtime(town, t, town.staff["wr_c"]), "so _plan_of keeps him on shift: he drives on home")
	clock = 200.0 * DAY + 18.0 * H + 9.0 * H
	check(not Run.overtime(town, t, town.staff["wr_c"]), "9 h past the shift end (overtime_h 8): a stuck wagon lets him go")
	clock = 200.0 * DAY + 18.5 * H
	t["wagon"]["pos"] = [5.0, 0.0, 0.0]
	oj["cargo"] = {}
	town._stop_orders(t)
	check(str(oj["state"]) == "stopped" and (oj["workers"] as Array).is_empty(), "home and empty: the next _stop_orders puts the order down")
	town.staff.erase("wr_c")
	t["jobs"].erase(oj)
	t.erase("wagon")
	clock = 200.0 * DAY + 8.0 * H
	job = {"cargo": {"12": 200}}
	Run.drive(town, t, job, Vector3(500, 0, 0), Vector2(0, 0))
	check(is_equal_approx(float(job.get("pace", 0.0)), 1.68), "the morning: the full 500 m leg home at 1.68 m/s")

	# 4. The follow step.
	check(is_equal_approx(Run.step_m(town, job), 4.2), "full: the wagon follows up to 1.68 x 2.5 = 4.2 m a step")
	check(is_equal_approx(Run.step_m(town, {"pace": 2.8}), 7.0), "empty: 7 m a step (a far wagon stepped every 2 s keeps up)")
	check(is_equal_approx(Run.step_m(town, {"pace": 0.3}), 4.0), "at least works.wagon.follow_step_m (4 m)")

	# 4b. The relief driver (L2c): the carter's own day off.
	town.cfg["stagger_days_off"] = true
	town.cfg["days_off"] = [5, 6]
	town.cfg["split_days_off"] = []
	town.cfg["buy_backup"] = []
	t["founded_s"] = 100.0 * DAY
	t["staff"] = ["wr_c", "wr_w1", "wr_w2", "wr_m"]
	town.staff = {"wr_c": {"id": "wr_c", "town": "wr", "role": "carter", "slot": 4, "hired_s": 100.0 * DAY},
		"wr_w1": {"id": "wr_w1", "town": "wr", "role": "worker", "slot": 2, "hired_s": 100.0 * DAY},
		"wr_w2": {"id": "wr_w2", "town": "wr", "role": "worker", "slot": 6, "hired_s": 100.0 * DAY},
		"wr_m": {"id": "wr_m", "town": "wr", "role": "miner", "slot": 5, "hired_s": 100.0 * DAY}}
	var off_day: int = -1
	var on_day: int = -1

	for dd in range(150, 170):
		var at_s: float = float(dd) * DAY + 9.0 * H
		var w1: bool = town._work_day(at_s, t, town.staff["wr_w1"])
		var w2: bool = town._work_day(at_s, t, town.staff["wr_w2"])

		if off_day < 0 and not town._work_day(at_s, t, town.staff["wr_c"]) and w1 and w2:
			off_day = dd

		if on_day < 0 and town._work_day(at_s, t, town.staff["wr_c"]):
			on_day = dd

	check(off_day >= 0 and on_day >= 0, "a day the carter is off and both workers work (%d), and a day he works (%d)" % [off_day, on_day])
	clock = float(off_day) * DAY + 9.0 * H
	check(Run.relief(town, t, town.staff["wr_w2"]) and not Run.relief(town, t, town.staff["wr_w1"]), "the carter's day off: the worker with the next hire slot after his (6 after 4) drives")
	check(not Run.relief(town, t, town.staff["wr_m"]), "a miner is not the relief driver")
	check(not Run.relief(town, t, town.staff["wr_c"]), "the carter himself: not by this rule")
	clock = float(on_day) * DAY + 9.0 * H
	check(not Run.relief(town, t, town.staff["wr_w2"]) and not Run.relief(town, t, town.staff["wr_w1"]), "the carter works today: no relief driver")
	clock = float(off_day) * DAY + 9.0 * H
	town.staff["wr_w2"]["role"] = "miner"
	check(Run.relief(town, t, town.staff["wr_w1"]), "the next worker off the list: the one after (2, round the week)")
	town.staff["wr_w2"]["role"] = "worker"
	town.cfg["stagger_days_off"] = false

	# 4c. Supplies by wagon (L2d): a big build order's goods ride the wagon, not the builders' backs.
	town.cfg["stagger_days_off"] = false
	clock = 202.0 * DAY + 9.0 * H
	t["works"] = ["wagon"]
	t["horses"] = 1
	var hall: Dictionary = {"id": "wr_hall", "kind": "build", "name": "the hall", "state": "working", "workers": [], "after": [], "at": [200.0, 0.0], "stock": {"lumber": 500}, "load": {}}
	var wjob: Dictionary = {"id": "wr_wagon", "kind": "wagon", "state": "working", "workers": ["wr_c"], "after": [], "cargo": {}}
	t["jobs"].append_array([hall, wjob])
	check(Run.supply_ask(town, t, hall, "lumber", 400), "a big order by wagon: the builders wait for the wagon")
	check((t.get("wagon_supplies", []) as Array).size() == 1 and int(t["wagon_supplies"][0]["n"]) == 200, "one trip at most 300 kg: 200 lumber of 1.5 kg (%s)" % str(t.get("wagon_supplies", [])))
	Run.supply_ask(town, t, hall, "lumber", 400)
	check((t["wagon_supplies"] as Array).size() == 1, "asked once")
	var cn: Dictionary = {"id": "wr_c", "pos": Vector3(0, 0, 0)}
	var step: Dictionary = Run.supply_step(town, t, cn, wjob, Vector3(0, 0, 0))
	check(int(wjob.get("supplies", {}).get("n", 0)) == 200 and int(hall["stock"]["lumber"]) == 300 and (t["wagon_supplies"] as Array).is_empty(), "the carter, empty at the yard, loads 200 lumber from the order's stock (%s)" % str(wjob.get("supplies", {})))
	check(step.has("goal") and is_equal_approx(float(step.get("mps", 0.0)), 1.68) and bool(step.get("lead", false)), "he drives it out at the full wagon's pace, 1.68 m/s (%s)" % str(step))
	check(wjob.get("cargo", {}).is_empty(), "the supplies ride apart from the cargo (the caravan and the yard unload do not see them)")
	check(Run.supply_ask(town, t, hall, "lumber", 200) and (t["wagon_supplies"] as Array).is_empty(), "asked again while it is on its way: it waits, no second ask")
	cn["pos"] = Vector3(198, 0, 0)
	step = Run.supply_step(town, t, cn, wjob, Vector3(196, 0, 0))
	check(int(hall["load"].get("lumber", 0)) == 200 and not wjob.has("supplies") and bool(step.get("work", false)), "at the site: the 200 lumber go into the order's load; the builders build from it")
	# Review #3145 must-fix 3: nothing to load: the builders carry it today (no new 3 h wait); should-fix: every store.
	hall["stock"] = {}
	hall["spare"] = {"lumber": 30}
	Run.supply_ask(town, t, hall, "lumber", 100)
	Run.supply_step(town, t, {"id": "wr_c", "pos": Vector3(0, 0, 0)}, wjob, Vector3(0, 0, 0))
	check(int(wjob.get("supplies", {}).get("n", 0)) == 30, "30 in the spare store: loaded (%s)" % str(wjob.get("supplies", {})))
	wjob.erase("supplies")
	Run.supply_ask(town, t, hall, "lumber", 100)
	check(Run.supply_step(town, t, {"id": "wr_c", "pos": Vector3(0, 0, 0)}, wjob, Vector3(0, 0, 0)).is_empty() and int(hall.get("supply_late_day", -1)) == town._day(clock), "nothing to load: the order's day is marked late")
	check(not Run.supply_ask(town, t, hall, "lumber", 100), "and the builders carry it today, no new wait")
	hall.erase("supply_late_day")
	hall["stock"] = {"lumber": 300}
	wjob["cargo"] = {"12": 10}
	Run.supply_ask(town, t, hall, "lumber", 200)
	check(Run.supply_step(town, t, {"id": "wr_c", "pos": Vector3(0, 0, 0)}, wjob, Vector3(0, 0, 0)).is_empty(), "a wagon with cargo on board does not start a supplies trip")
	wjob["cargo"] = {}
	t["wagon_supplies"][0]["since"] = clock - 4.0 * H
	check(not Run.supply_ask(town, t, hall, "lumber", 200) and (t["wagon_supplies"] as Array).is_empty(), "not loaded within 3 game hours: the builders carry it")
	check(not Run.supply_ask(town, t, hall, "lumber", 200), "and carry it for the rest of the day")
	hall.erase("supply_late_day")
	t["horses"] = 0
	check(not Run.supply_ask(town, t, hall, "lumber", 200), "no wagon run (no horse): the builders carry, as before")
	t["horses"] = 1
	t["jobs"].erase(hall)
	t["jobs"].erase(wjob)
	t.erase("wagon_supplies")

	# 4d. Stone top-up (L2e): on the way home with room, the wagon takes the roadside heaps it passes.
	town.items.piles = {41: 80, 42: 80}
	t["stone_piles"] = {"wr_road1": {"at": [100.0, 6.0], "12": 41}, "wr_road2": {"at": [300.0, 6.0], "12": 42}}
	var home_job: Dictionary = {"full": true, "cargo": {"12": 150}}   # 225 kg: room for 50 more
	Run.top_up(town, t, home_job, Vector3(100, 0, 0))
	check(int(home_job["cargo"]["12"]) == 200 and int(town.items.piles[41]) == 30, "passing a heap 6 m off with 75 kg of room: 50 stones go on (%s)" % str(home_job["cargo"]))
	Run.top_up(town, t, home_job, Vector3(100, 0, 0))
	check(int(home_job["cargo"]["12"]) == 200 and int(town.items.piles[41]) == 30, "full: no more")
	var out_job: Dictionary = {"cargo": {}}
	Run.top_up(town, t, out_job, Vector3(300, 0, 0))
	check((out_job["cargo"] as Dictionary).is_empty(), "on the way out (not full): it passes the heap")
	home_job = {"full": true, "cargo": {}}
	Run.top_up(town, t, home_job, Vector3(200, 0, 0))
	check((home_job["cargo"] as Dictionary).is_empty(), "no heap within 12 m: nothing")
	Run.top_up(town, t, home_job, Vector3(300, 0, 0))
	check(int(home_job["cargo"].get("12", 0)) == 80 and int(town.items.piles[42]) == 0, "an empty wagon home: the whole heap (80 x 1.5 = 120 kg)")
	check(is_equal_approx(Run.pace(town, home_job), 2.8 * (1.0 - 0.4 * 0.4)), "and the pace counts it: 120 of 300 kg")
	t.erase("stone_piles")

	# 4e. Rider runs, part 1 (L2f): 4 seats, 70 kg a rider in the pace, the rider stays by the wagon.
	t["works"] = ["wagon"]
	t["horses"] = 1
	var rjob: Dictionary = {"id": "wr_wagon", "kind": "wagon", "state": "working", "workers": ["wr_c"], "after": [], "cargo": {}}
	t["jobs"].append(rjob)
	t["wagon"] = {"pos": [50.0, 0.0, 0.0]}
	var rs: Array = []

	for i in 5:
		rs.append({"id": "wr_r%d" % i, "town": "wr", "role": "miner"})

	for i in 4:
		check(Run.board(town, t, rs[i]), "rider %d gets a seat" % (i + 1))

	check(not Run.board(town, t, rs[4]), "a fifth: no seat (4 on the small wagon)")
	check(Run.board(town, t, rs[0]) and (rjob["riders"] as Array).size() == 4, "on board already: still one seat")
	check(is_equal_approx(Run.load_kg(town, rjob), 280.0) and is_equal_approx(Run.pace(town, rjob), 2.8 * (1.0 - 0.4 * 280.0 / 300.0)), "4 riders = 280 kg: %.2f m/s" % Run.pace(town, rjob))
	var rstep: Dictionary = Run.ride_step(town, t, rs[1], {"pos": Vector3(0, 0, 0)})
	check(rstep.has("goal") and (rstep["goal"] as Vector3).distance_to(Vector3(50, 0, 1)) < 0.01 and is_equal_approx(float(rstep["mps"]), 3.2), "a rider left behind goes to his seat by the wagon (%s)" % str(rstep))
	check(not Run.ride_step(town, t, rs[1], {"pos": Vector3(50, 0, 1)}).has("goal"), "on his seat: he rides on")
	check(Run.ride_step(town, t, rs[4], {"pos": Vector3(0, 0, 0)}).is_empty(), "not a rider: no ride step")
	Run.alight(town, t, rs[1])
	check(not rs[1].has("ride") and (rjob["riders"] as Array).size() == 3 and Run.board(town, t, rs[4]), "one gets off: his seat is free")
	rjob["cargo"] = {"12": 100}   # 150 kg + 4 x 70 = 430 kg > 300
	Run.alight(town, t, rs[4])
	check(not Run.board(town, t, rs[4]), "a load of 150 kg + 3 riders: no room for a fourth (300 kg)")
	rjob["state"] = "done"
	check(Run.ride_step(town, t, rs[0], {"pos": Vector3(0, 0, 0)}).is_empty() and not rs[0].has("ride"), "the wagon order is gone: he gets off")
	t["jobs"].erase(rjob)

	# 4f. Rider runs, part 2 (L2f): who gets on, and off.
	var ojob: Dictionary = {"id": "wr_wagon2", "kind": "wagon", "state": "working", "workers": ["wr_c"], "after": [], "cargo": {}, "site": 1}
	t["jobs"].append(ojob)
	t["wagon"] = {"pos": [10.0, 0.0, 0.0]}
	var mr: Dictionary = {"id": "wr_m1", "town": "wr", "role": "miner", "name": "Bram"}
	var o: Dictionary = {"goal": Vector3(505, 0, 5), "mps": 1.6}
	Run.ride(town, t, mr, {"pos": Vector3(0, 0, 0)}, o)
	check(mr.has("ride") and o.has("goal") and (o["goal"] as Vector3).distance_to(Vector3(10, 0, 0)) < 1.01 and bool(o.get("lead", false)), "a miner off to work by drop-off site 1, the wagon 10 m from him going there: he gets on (%s)" % str(o))
	check(is_equal_approx(Run.load_kg(town, ojob), 70.0), "his 70 kg count in the wagon's load")
	t["wagon"]["pos"] = [300.0, 0.0, 0.0]
	o = {"goal": Vector3(505, 0, 5), "mps": 1.6}
	# his seat: 1 m beside the wagon (seat_m), the first seat on the +x side
	Run.ride(town, t, mr, {"pos": Vector3(301, 0, 0)}, o)
	check(mr.has("ride") and not o.has("goal"), "on his seat on the way: he rides on")
	t["wagon"]["pos"] = [490.0, 0.0, 0.0]
	o = {"goal": Vector3(505, 0, 5), "mps": 1.6}
	Run.ride(town, t, mr, {"pos": Vector3(489, 0, 0)}, o)
	check(not mr.has("ride") and is_equal_approx(float(o["mps"]), 1.6) and (ojob["riders"] as Array).is_empty(), "within 20 m of his work: he gets off and walks the rest")
	t["wagon"]["pos"] = [10.0, 0.0, 0.0]
	var near: Dictionary = {"id": "wr_m2", "town": "wr", "role": "miner"}
	o = {"goal": Vector3(100, 0, 0), "mps": 1.6}
	Run.ride(town, t, near, {"pos": Vector3(0, 0, 0)}, o)
	check(not near.has("ride"), "a 100 m walk: he walks")
	o = {"goal": Vector3(-505, 0, 0), "mps": 1.6}
	Run.ride(town, t, near, {"pos": Vector3(0, 0, 0)}, o)
	check(not near.has("ride"), "the wagon goes another way: he walks")
	o = {"goal": Vector3(505, 0, 5), "mps": 1.6}
	Run.ride(town, t, near, {"pos": Vector3(-30, 0, 0)}, o)
	check(not near.has("ride"), "the wagon 40 m off: he does not run after it")
	o = {"goal": Vector3(505, 0, 5), "mps": 1.6}
	Run.ride(town, t, {"id": "wr_c", "town": "wr", "role": "carter"}, {"pos": Vector3(0, 0, 0)}, o)
	check(not o.has("lead"), "the carter leads it; he does not ride")
	Run.ride(town, t, near, {"pos": Vector3(0, 0, 0)}, o)
	t["wagon"]["pos"] = [200.0, 0.0, 0.0]
	ojob["full"] = true   # it turned for home past him: he gets off once it pulls away
	o = {"goal": Vector3(505, 0, 5), "mps": 1.6}
	Run.ride(town, t, near, {"pos": Vector3(199, 0, 0)}, o)
	t["wagon"]["pos"] = [150.0, 0.0, 0.0]
	Run.ride(town, t, near, {"pos": Vector3(199, 0, 0)}, o)
	t["wagon"]["pos"] = [100.0, 0.0, 0.0]
	Run.ride(town, t, near, {"pos": Vector3(149, 0, 0)}, o)
	check(not near.has("ride"), "the wagon pulls away from his work (20 m past its nearest): he gets off")
	# Review #3145 must-fix 1: the relief driver (a worker holding the wagon order) never boards the wagon he drives.
	t["wagon"]["pos"] = [10.0, 0.0, 0.0]
	ojob.erase("full")
	ojob["riders"] = []
	ojob["workers"] = ["wr_w2"]
	o = {"goal": Vector3(505, 0, 5), "mps": 1.6, "lead": true}
	Run.ride(town, t, town.staff["wr_w2"], {"pos": Vector3(0, 0, 0)}, o)
	check(not town.staff["wr_w2"].has("ride") and o.has("goal"), "the relief driver leads the wagon; he does not ride it")
	# Must-fix 2: off when the wagon has no driver, or stands still for still_s.
	ojob["workers"] = ["wr_c"]
	var m3: Dictionary = {"id": "wr_m3", "town": "wr", "role": "miner"}
	o = {"goal": Vector3(505, 0, 5), "mps": 1.6}
	Run.ride(town, t, m3, {"pos": Vector3(0, 0, 0)}, o)
	check(m3.has("ride"), "he gets on")
	ojob["workers"] = []
	o = {"goal": Vector3(505, 0, 5), "mps": 1.6}
	Run.ride(town, t, m3, {"pos": Vector3(11, 0, 0)}, o)
	check(not m3.has("ride"), "the wagon has no driver (shift end): he gets off")
	ojob["workers"] = ["wr_c"]
	o = {"goal": Vector3(505, 0, 5), "mps": 1.6}
	Run.ride(town, t, m3, {"pos": Vector3(0, 0, 0)}, o)
	t["wagon"]["pos"] = [460.0, 0.0, 0.0]   # stops 45 m from his walk's end
	Run.ride(town, t, m3, {"pos": Vector3(461, 0, 0)}, o)
	clock += 600.0
	Run.ride(town, t, m3, {"pos": Vector3(461, 0, 0)}, o)
	check(m3.has("ride"), "the wagon stood 600 game s: he waits on his seat")
	clock += 400.0
	Run.ride(town, t, m3, {"pos": Vector3(461, 0, 0)}, o)
	check(not m3.has("ride") and not m3.has("ride_at"), "it stood 1,000 game s (over 900): he gets off and walks")
	# Should-fix: riders follow the first wagon only; their weight leaves room in the cargo.
	var w2job: Dictionary = {"id": "wr_wagon2", "kind": "wagon", "wkey": "wagon2", "state": "working", "workers": [], "after": [], "cargo": {}}
	t["jobs"].insert(0, w2job)
	check(Run.wagon_job(t) == ojob, "wagon 2's order is not the riders' wagon")
	t["jobs"].erase(w2job)
	ojob["riders"] = ["a", "b"]
	check(is_equal_approx(Run.rider_kg(town, ojob), 140.0), "2 riders: 140 kg less room for cargo")
	ojob["riders"] = []
	t["jobs"].erase(ojob)
	t.erase("wagon")

	# 4g. More wagons (L4a): 2 short days in 3.
	clock = 210.0 * DAY + 10.0 * H
	t["drops"][0]["held"] = {"12": 150}   # 225 kg at done drop 1: under one wagon load
	Run.note_short(town, t, "copper_ore")
	check(not t.has("wagon_short"), "under one wagon load at the sites: not the wagons' fault")
	t["drops"][1]["held"] = {"12": 500}   # drop 2 is not done: not counted
	Run.note_short(town, t, "copper_ore")
	check(not t.has("wagon_short"), "goods at a site not made yet: not counted")
	t["drops"][0]["held"] = {"12": 250}   # 375 kg: more than a wagon load
	Run.note_short(town, t, "copper_ore")
	Run.note_short(town, t, "copper_ore")
	check(t.get("wagon_short", []) == [210] and not Run.wants_wagon(town, t), "a short day, noted once; one is not enough")
	clock += DAY
	check(not Run.wants_wagon(town, t), "the next day, no short day yet: no")
	clock += DAY
	Run.note_short(town, t, "copper_ore")
	check(Run.wants_wagon(town, t), "2 short days in 3 (210, 212): one more wagon (%s)" % str(t.get("wagon_short", [])))
	clock += 2.0 * DAY
	check(not Run.wants_wagon(town, t), "2 days later: only 1 in the last 3")
	Run.note_short(town, t, "copper_ore")
	check((t["wagon_short"] as Array).size() == 2, "old days drop off the list (%s)" % str(t["wagon_short"]))
	t.erase("wagon_short")
	t["drops"][0].erase("held")
	t["drops"][1].erase("held")
	t["sawmill"] = {"state": "built", "at": [-300.0, 300.0], "lumber": 250}   # 375 kg of lumber at the far mill (FakeItems: 1.5 kg)
	Run.note_short(town, t, "lumber")
	check(t.get("wagon_short", []).size() == 1, "lumber piled at the far sawmill counts: a short day")
	t.erase("sawmill")
	t.erase("wagon_short")

	# 4h. More wagons (L4b): Pax plans one when wants_wagon, the funds hold, one at a time.
	clock = 220.0 * DAY + 10.0 * H
	t["wagon_short"] = [219, 220]
	t["wagon"] = {"state": "built"}
	t["horses"] = 1
	t["funds_copper"] = 100
	check(Run.more_wagon(town, t) == "" and not t.has("wagon2"), "short days but too little money: no wagon")
	t.erase("more_wagon_day")
	t["funds_copper"] = 5000
	check(Run.more_wagon(town, t) == "wagon2" and str(t["wagon2"]["state"]) == "site" and not t.has("wagon_short"), "2 short days in 3 and the money: Pax plans wagon2")
	t["wagon_short"] = [220]
	clock += DAY
	t["wagon_short"].append(221)
	check(Run.more_wagon(town, t) == "", "wagon2 not built yet: no third")
	check(Run.extra_keys(t) == ["wagon2"] and Run.extra_built(t) == 0, "the extra wagons: wagon2, not built")
	t["wagon2"]["state"] = "built"
	check(Run.carter_due(t) == "", "wagon2 built, no second horse: no carter yet")
	t["horses"] = 2
	check(Run.carter_due(t) == "wagon2", "its horse bought: wagon2 wants its carter")
	t["jobs"].append({"id": "wr_wagon2", "kind": "wagon", "wkey": "wagon2", "state": "open", "workers": [], "after": [], "cargo": {}})
	check(Run.carter_due(t) == "", "its order made: no more carters")
	t.erase("more_wagon_day")
	check(Run.more_wagon(town, t) == "wagon3", "short again with both driven: wagon3")
	t["jobs"].pop_back()
	for k in ["wagon", "wagon2", "wagon3", "wagon_short", "more_wagon_day", "funds_copper"]:
		t.erase(k)

	# 4i. An idle wagon parks (L4c): nothing to haul for 5 days, its carter takes a worker's orders.
	clock = 230.0 * DAY + 10.0 * H
	var ij: Dictionary = {"id": "wr_wagon", "kind": "wagon", "name": "the wagon", "state": "working", "workers": ["wr_c"], "after": [], "cargo": {}}
	t["jobs"].append(ij)
	var crec: Dictionary = town.staff["wr_c"]
	Run.note_idle(town, t, ij)
	check(int(ij.get("idle_since", -1)) == 230 and not ij.has("idle_parked"), "nothing to haul: idle from day 230")
	clock += 4.0 * DAY
	Run.note_idle(town, t, ij)
	check(not ij.has("idle_parked"), "4 days: not yet")
	clock += DAY
	Run.note_idle(town, t, ij)
	check(bool(ij.get("idle_parked", false)) and not ij.has("parked") and (ij["workers"] as Array).is_empty(), "5 days idle: it parks; the carter puts its order down")
	check((ij.get("parked_by", []) as Array).has("wr_c"), "the carter is on the parked list")
	var ij2: Dictionary = {"id": "wr_wagonR", "kind": "wagon", "name": "the wagon", "state": "working", "workers": ["wr_w2"], "after": [], "cargo": {}, "idle_since": town._day(clock) - 6}
	t["jobs"].append(ij2)
	Run.note_idle(town, t, ij2)
	check((ij2.get("parked_by", []) as Array).has("wr_c") and (ij2.get("parked_by", []) as Array).has("wr_w2"), "parked by the relief driver: the carter is on the list too (review #3145)")
	t["jobs"].erase(ij2)
	check(Run.parked_skip(town, t, ij) and Run.parked_carter(town, t, crec), "parked: the order is passed over; its carter may take a worker's orders")
	check(not Run.parked_carter(town, t, town.staff["wr_w1"]), "a worker: not by this rule")
	t["wagon_supplies"] = [{"job": "x", "item": "lumber", "n": 10, "since": clock}]
	check(not Run.parked_skip(town, t, ij) and not Run.parked_carter(town, t, crec), "supplies asked: the order is claimable again; he drives")
	t.erase("wagon_supplies")
	var road: Dictionary = {"id": "wr_road9", "kind": "build", "state": "working", "workers": ["wr_c"], "after": []}
	t["jobs"].append(road)
	check(not Run.back_to_wagon(town, t, crec, road), "parked: he stays on the worker's order")
	t["drops"][0]["held"] = {"12": 20}
	check(not Run.parked_skip(town, t, ij), "goods at a drop-off site: claimable again")
	check(Run.back_to_wagon(town, t, crec, road) and (road["workers"] as Array).is_empty(), "and he puts the worker's order down for his wagon")
	t["jobs"].erase(road)
	check(town.take_order(crec) == ij, "and the carter's take_order gives him the wagon order again (review #3147: Tom's parked key held it for good)")
	(ij["workers"] as Array).erase("wr_c")
	Run.busy(ij)
	check(not ij.has("idle_parked") and not ij.has("idle_since"), "it fetches: no longer idle")
	ij["cargo"] = {"12": 5}
	Run.note_idle(town, t, ij)
	check(not ij.has("idle_since"), "with cargo on board: not idle")
	t["drops"][0].erase("held")
	t["jobs"].erase(ij)

	# 5. No wagon_run block: as before.
	town.cfg.erase("wagon_run")
	clock = 200.0 * DAY + 17.0 * H
	job = {"cargo": {}}
	r = Run.drive(town, t, job, Vector3(0, 0, 0), Vector2(400, 0))
	check(not r.has("wait") and is_equal_approx(float(r.get("mps", 0.0)), 1.6), "no wagon_run block in town.json: the old 1.6 m/s, no leg rule")
	check(is_equal_approx(Run.step_m(town, {"pace": 2.8}), 4.0), "no wagon_run block: the old follow step")
	clock = float(off_day) * DAY + 9.0 * H
	town.cfg["stagger_days_off"] = true
	check(not Run.relief(town, t, town.staff["wr_w2"]), "no wagon_run block: no relief driver")
	check(not Run.supply_ask(town, t, {"id": "x", "name": "x"}, "lumber", 10), "no wagon_run block: no supplies by wagon")
	var nocfg_job: Dictionary = {"full": true, "cargo": {}}
	t["stone_piles"] = {"wr_road1": {"at": [100.0, 6.0], "12": 41}}
	town.items.piles = {41: 80}
	Run.top_up(town, t, nocfg_job, Vector3(100, 0, 0))
	check((nocfg_job["cargo"] as Dictionary).is_empty(), "no wagon_run block: no top-up")
	check(not Run.board(town, t, {"id": "wr_x", "town": "wr"}), "no wagon_run block: no riders")
	t["drops"][0]["held"] = {"12": 250}
	Run.note_short(town, t, "copper_ore")
	check(not t.has("wagon_short") and not Run.wants_wagon(town, t), "no wagon_run block: no short days")
	var nj: Dictionary = {"id": "wr_wagon", "kind": "wagon", "workers": [], "cargo": {}, "idle_since": 1}
	Run.note_idle(town, t, nj)
	check(not nj.has("parked"), "no wagon_run block: never parks")

	print("test_town_wagon_run: %s (%d failed)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)

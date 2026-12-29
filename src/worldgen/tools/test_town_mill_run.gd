extends SceneTree

# The far sawmill's lumber (town_mill_run.gd; coordinator 28 Dec 2026: the far sawmill's lumber must reach the hall): the mill's sawyer
# drags a sleigh load of logs (logs by sleigh only), lays the lumber at the mill; the carter drives there empty, loads the lumber up to
# load_kg and drives it home at the wagon run's pace (town_wagon_run.gd). A near mill or the run off: as before.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_mill_run.gd

const MillRun := preload("res://src/stream/town_mill_run.gd")

var failures: int = 0


class FakeItems:
	extends RefCounted

	func crew_item_kg(item: String) -> float:
		return 3.0 if item == "lumber" else 18.0

	func town_item_number(id: String) -> int:
		return 20 if id == "lumber" else 0

	func town_item_id(number: int) -> String:
		return "lumber" if number == 20 else "stone"


class FakeTrade:
	extends RefCounted
	var shelf: Dictionary = {"beast_horse": [["wren", "beast_horse", 200, 1]]}

	func town_item_offers(item: String) -> Array:
		return shelf.get(item, [])

	func town_buy(_v: String, _item: String, _price: int, _n: int) -> bool:
		return true


class FakeTown:
	extends RefCounted
	const DAY_S := 86400.0
	var items := FakeItems.new()
	var staff: Dictionary = {}
	var cfg: Dictionary = {"hauling": {"load": 7}, "works": {"wagon": {"load_kg": 300.0, "reach_m": 2.5, "drive_mps": 1.6},
		"sawmill": {"by_hand": {"mill_max_m": 100.0}, "mill_run": {"on": true, "min_lumber": 60, "stand_m": 6.0,
			"horse_sleigh": {"on": true, "load": 12, "horse": "beast_horse"}}}}}
	var drops_waiting: bool = false
	var unloaded: Dictionary = {}
	var now_s: float = 9.0 * 3600.0
	var _dirty: bool = false
	var trade := FakeTrade.new()
	var wagon_ok: bool = true
	var placed: Array = []

	func _wagon_runs(_t: Dictionary) -> bool:
		return wagon_ok

	func was_dirty() -> bool:   # MillRun sets town._dirty; read here so the fake's field counts as used (warnings check)
		return _dirty

	func _place_in_yard(_t: Dictionary, w: String) -> void:
		placed.append(w)

	func _day(s: float) -> int:
		return floori(s / DAY_S)

	func _outside_first(offers: Array) -> Array:
		return offers

	func _book(_t: Dictionary, _kind: String, _item: String, _n: int, _who: String, _copper: int) -> void:
		pass


	func _now() -> float:
		return now_s

	func shift_hours(_t: Dictionary = {}) -> Array:
		return [7, 18]

	func _goods_spot(y: Dictionary, _k: int) -> Vector3:
		return Vector3(float(y["x"]), 0.0, float(y["z"]))

	func _yard_unload_spot(y: Dictionary) -> Vector2:
		return Vector2(float(y["x"]), float(y["z"]))

	func _drop_to_fetch(_t: Dictionary) -> Dictionary:
		return {"id": 1} if drops_waiting else {}

	func _v3(p: Vector2) -> Vector3:
		return Vector3(p.x, 0.0, p.y)

	func _via_road(_rec: Dictionary, _npc: Dictionary, goal: Vector3) -> Vector3:
		return goal

	func _wagon_loops(_t: Dictionary) -> Array:
		return []

	func _loop_way(_loops: Array, _at: Vector2, dest: Vector2, _step: float) -> Vector2:
		return dest

	func _wagon_unload(_t: Dictionary, job: Dictionary) -> void:
		unloaded = job["cargo"].duplicate()
		job["cargo"] = {}

	func _log(_t: Dictionary, _line: String) -> void:
		pass

	func _done(_t: Dictionary, _id: String) -> bool:
		return true


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _town_rec(mill_x: float) -> Dictionary:
	return {"id": "t1", "works": ["sawmill", "wagon"], "sawmill": {"at": [mill_x, 0.0]}, "sleighs": 3,
		"yard": {"x": 0.0, "z": 0.0, "half_l": 25.0}}


func _init() -> void:
	var town := FakeTown.new()
	var t: Dictionary = _town_rec(300.0)
	var at_yard: Dictionary = {"id": "c", "pos": Vector3.ZERO}
	var at_mill: Dictionary = {"id": "c", "pos": Vector3(294.0, 0.0, 0.0)}

	# The sawyer's leg: a sleigh load of logs, the lumber laid at the mill.
	check(MillRun.far(town, t) and MillRun.sleighs_held(town, t) == 1 and MillRun.logs_a_trip(town, t, 2) == 7, "the mill 300 m off, 3 sleighs: the sawyer drags one, 7 logs a trip")
	t["sleighs"] = 1
	check(MillRun.sleighs_held(town, t) == 0 and MillRun.logs_a_trip(town, t, 2) == 2, "one sleigh: it stays for the hauls; two logs on the shoulder")
	t["sleighs"] = 3
	var saw: Dictionary = {"lumber": 42}
	check(MillRun.store(town, t, saw) and int(saw["lumber"]) == 0 and int(t["sawmill"]["lumber"]) == 42 and int(t["mill_sawn"]) == 42, "42 lumber laid at the mill, not walked to the yard")

	# The wagon's leg: empty out, lumber home.
	var job: Dictionary = {"cargo": {}}
	check(MillRun.drive(town, t, at_yard, job, Vector3.ZERO).is_empty() and not job.has("mill"), "42 lumber at the mill (fewer than min_lumber 60): no trip")
	t["sawmill"]["lumber"] = 130
	var go: Dictionary = MillRun.drive(town, t, at_yard, job, Vector3.ZERO)
	check(str(job.get("mill", "")) == "out" and (job["cargo"] as Dictionary).is_empty() and go.has("goal") and bool(go.get("lead", false))
		and go["goal"].distance_to(Vector3(294.0, 0.0, 0.0)) < 0.01, "130 lumber at the mill: the wagon drives there empty, to its stand 6 m on the yard side, at the wagon's pace (lead)")
	MillRun.drive(town, t, at_mill, job, Vector3.ZERO)
	check(int(job["cargo"].get("20", 0)) == 100 and int(t["sawmill"]["lumber"]) == 30 and str(job["mill"]) == "home", "at the mill: 100 lumber (300 kg) on the wagon, 30 left")
	go = MillRun.drive(town, t, at_mill, job, Vector3.ZERO)
	check(go.has("goal") and go["goal"].distance_to(Vector3.ZERO) < 0.01, "home with the lumber")
	MillRun.drive(town, t, at_yard, job, Vector3.ZERO)
	check(int(town.unloaded.get("20", 0)) == 100 and not job.has("mill"), "at the yard: 100 lumber on the goods piles, the trip ends")

	# Sharing with the ore, and the shift.
	t["sawmill"]["lumber"] = 130
	town.drops_waiting = true
	check(MillRun.drive(town, t, at_yard, job, Vector3.ZERO).is_empty() and not bool(job.get("mill_last", true)), "a drop-off site waits after a mill trip: this trip is the ore's")
	check(not MillRun.drive(town, t, at_yard, job, Vector3.ZERO).is_empty() and str(job.get("mill", "")) == "out", "the next trip is the mill's again")
	town.drops_waiting = false
	check(MillRun.drive(town, t, at_yard, {"cargo": {"5": 3}}, Vector3.ZERO).is_empty() and MillRun.drive(town, t, at_yard, {"cargo": {}, "site": 2}, Vector3.ZERO).is_empty(), "a loaded wagon or one bound for a drop-off site: no mill trip")

	# The horse log sleigh (coordinator pick): Tom buys its horse above the reserve; Pax lays its yard site; built, 12 logs a trip.
	t["funds_copper"] = 150
	check(MillRun.horse_due(town, t) and MillRun.buy(town, t, 0) == 0 and int(t.get("sleigh_horses", 0)) == 0, "a horse costs 200, the funds hold 150: no horse")
	check(not MillRun.make(town, t) and not t.has("horse_sleigh"), "no horse: no sleigh site")
	t["funds_copper"] = 300
	check(MillRun.buy(town, t, 50) == 1 and int(t["sleigh_horses"]) == 1 and int(t["funds_copper"]) == 100, "funds 300 above a reserve of 50: the horse (200); funds %d" % int(t["funds_copper"]))
	check(MillRun.buy(town, t, 0) == 0, "one horse only")
	check(MillRun.make(town, t) and town.placed == ["horse_sleigh"] and str(t["horse_sleigh"]["state"]) == "site", "Pax lays the Horse log sleigh site in the yard (built with a hammer, Same rules 6)")
	check(not MillRun.make(town, t), "one try a game hour")
	(t["works"] as Array).append("horse_sleigh")   # the builders built it (_build_step adds the works)
	check(MillRun.horse_sleigh(t) and MillRun.logs_a_trip(town, t, 2) == 12 and MillRun.sleighs_held(town, t) == 0 and not MillRun.horse_due(town, t),
		"the sawyer takes 12 logs a trip on it; the log sleighs go back to the hauls; no second one")

	# No wagon yet (review split32326a38): the far mill waits, the sawyer stays at his bench, no sleigh horse.
	var nowagon: Dictionary = _town_rec(300.0)
	nowagon["funds_copper"] = 900
	town.wagon_ok = false
	check(not MillRun.far(town, nowagon) and MillRun.logs_a_trip(town, nowagon, 2) == 2 and not MillRun.store(town, nowagon, {"lumber": 6})
		and MillRun.buy(town, nowagon, 0) == 0 and int(nowagon["funds_copper"]) == 900, "no wagon with its horse and carter: no far mill, no lumber left at the mill, no sleigh horse")
	town.wagon_ok = true

	# Dave 29 Dec 2026 (replaces the part legs): past the shift's end the carter brings the wagon home; no night halt, no new trip.
	town.cfg["wagon_run"] = {"road_x": 1.3, "step_s": 2.5, "halt_m": 10.0, "mill_halt_m": 20.0}
	var far_t: Dictionary = _town_rec(1000.0)
	far_t["sawmill"]["state"] = "built"
	far_t["drops"] = [{"id": 1, "x": 500.0, "z": 0.0, "r": 12.0}]
	town.now_s = 18.5 * 3600.0
	var lj: Dictionary = {"cargo": {"20": 100}, "mill": "home"}
	go = MillRun.drive(town, far_t, {"id": "c", "pos": Vector3(994.0, 0.0, 0.0)}, lj, Vector3(994.0, 0.0, 0.0))
	check(go.has("goal") and go["goal"].distance_to(Vector3.ZERO) < 0.01 and is_equal_approx(float(go.get("mps", 0.0)), 1.68), "past the shift's end the full trip home from the mill goes on to the yard at 1.68 m/s, no halt at the loop (%s)" % str(go))
	var oj: Dictionary = {"cargo": {}, "mill": "out"}
	go = MillRun.drive(town, far_t, {"id": "c", "pos": Vector3(400.0, 0.0, 0.0)}, oj, Vector3(400.0, 0.0, 0.0))
	check(not oj.has("mill") and go.has("goal") and go["goal"].distance_to(Vector3.ZERO) < 0.01, "out to the mill with no lumber yet when the shift ends: back to the yard (%s)" % str(go))
	far_t["sawmill"]["lumber"] = 200
	check(MillRun.drive(town, far_t, at_yard, {"cargo": {}}, Vector3.ZERO).is_empty(), "past the shift's end: no new mill trip")
	town.cfg.erase("wagon_run")
	town.now_s = 9.0 * 3600.0

	# A near mill or the run off: as before.
	var near: Dictionary = _town_rec(60.0)
	near["sawmill"]["lumber"] = 200
	check(not MillRun.far(town, near) and MillRun.logs_a_trip(town, near, 2) == 2 and not MillRun.store(town, near, {"lumber": 6})
		and MillRun.drive(town, near, at_yard, {"cargo": {}}, Vector3.ZERO).is_empty(), "the mill 60 m off: the sawyer walks it, no sleigh, no wagon trip")
	town.cfg["works"]["sawmill"]["mill_run"]["on"] = false
	check(not MillRun.far(town, t) and MillRun.sleighs_held(town, t) == 0, "the run off: none")

	print("test_town_mill_run: %d failures" % failures)
	quit(1 if failures > 0 else 0)

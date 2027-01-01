extends SceneTree

# The board index for take_order (town_board_index.gd; lane2/perf/NPC_SCALE_AND_LONG_RUN.md A1). Two towns with the same board: one makes
# the index each call (tests), one keeps it for the frame (live). Both must give each worker the same order. With the index kept, an order
# done later in the frame counts at once, and a job added to the board makes the index again.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_board_index.gd

const TownScript := preload("res://src/stream/server_town.gd")
const DAY := 86400.0
const WORKERS := 6

var failures: int = 0
var clock: float = 100.0 * DAY + 9.0 * 3600.0   # day 100, a work day, 9 AM


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _board() -> Array:
	var jobs: Array = []

	for k in 60:   # finished roads
		jobs.append({"id": "bi_road_%d" % k, "kind": "road", "a": [float(k) * 25.0, 0.0], "b": [float(k + 1) * 25.0, 0.0], "n": 36, "i": 36, "state": "done", "prio": 100 + k, "after": []})

	for k in 10:   # open logs, each after a finished road piece; two more after the open log bi_log_0
		jobs.append({"id": "bi_log_%d" % k, "kind": "log", "a": [float(k) * 25.0, 5.0], "b": [float(k + 1) * 25.0, 5.0], "state": "open", "prio": 700 + k, "after": ["bi_road_%d" % k]})

	jobs.append({"id": "bi_late_0", "kind": "log", "a": [0.0, 9.0], "b": [25.0, 9.0], "state": "open", "prio": 600, "after": ["bi_log_0"]})
	return jobs


func _town(live: bool) -> Object:
	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.ground_height = func(_x, _z): return 10.0
	town.setup("")
	town.cfg["week_from_founding"] = false
	town.board_index_on = live
	var ids: Array = []

	for n in WORKERS:
		ids.append("bi_w%d" % n)
		town.staff[ids[n]] = {"id": ids[n], "town": "bi", "role": "worker", "slot": n, "paid_day": 100}

	town.towns = [{"id": "bi", "name": "Index Town", "x": 0.0, "z": 0.0, "radius_m": 200.0, "hall": null, "staff": ids, "jobs": _board(), "log": [], "funds_copper": 0, "paid_day": 100}]
	return town


func _picks(town) -> Array:
	return (town.towns[0]["staff"] as Array).map(func(id): return str(town.take_order(town.staff[id]).get("id", "")))


func _init() -> void:
	var plain = _town(false)
	var live = _town(true)
	var a: Array = _picks(plain)
	var b: Array = _picks(live)
	check(a == b and a[0] == "bi_log_0", "the kept index gives the same orders as the plain board walk (%s / %s)" % [str(a), str(b)])
	check(live._board_index.has("bi") and plain._board_index.is_empty(), "only the live town keeps the index")
	check(live._board_memo.is_empty() and live._done_map.is_empty() and not live._in_take, "nothing kept in the call memos after take_order")
	check(not (live._board_index["bi"]["rows"] as Array).any(func(j): return str(j["id"]).begins_with("bi_road_")), "done orders with no worker are out of the live rows")

	for town in [plain, live]:   # bi_log_0 done: its worker moves on; bi_late_0 (after bi_log_0) is claimable in the same frame
		var j0: Dictionary = town.towns[0]["jobs"][60]
		j0["state"] = "done"
		j0["workers"] = []

	a = _picks(plain)
	b = _picks(live)
	check(a == b and a.has("bi_late_0"), "an order done in the same frame counts at once with the kept index (%s / %s)" % [str(a), str(b)])

	for town in [plain, live]:   # a new order on the board: the live index is made again (its size changed)
		(town.towns[0]["jobs"] as Array).append({"id": "bi_new", "kind": "log", "a": [0.0, 20.0], "b": [25.0, 20.0], "state": "open", "prio": 1, "after": []})

	var free_plain: Dictionary = plain.take_order({"id": "bi_x", "town": "bi", "role": "worker", "slot": 9, "paid_day": 100})
	var free_live: Dictionary = live.take_order({"id": "bi_x", "town": "bi", "role": "worker", "slot": 9, "paid_day": 100})
	check(str(free_plain.get("id", "")) == "bi_new" and str(free_live.get("id", "")) == "bi_new", "a job added in the same frame is offered at once (%s / %s)" % [str(free_plain.get("id", "")), str(free_live.get("id", ""))])

	var copy: Array = (live.towns[0]["jobs"] as Array).duplicate(true)   # a replaced list of the same size: made again (list identity)
	var copy_plain: Array = (plain.towns[0]["jobs"] as Array).duplicate(true)

	for jobs in [copy, copy_plain]:
		for j in jobs:
			if str(j["id"]) == "bi_new":
				j["state"] = "done"
				j["workers"] = []

	live.towns[0]["jobs"] = copy
	plain.towns[0]["jobs"] = copy_plain
	var y_plain: Dictionary = plain.take_order({"id": "bi_y", "town": "bi", "role": "worker", "slot": 10, "paid_day": 100})
	var y_live: Dictionary = live.take_order({"id": "bi_y", "town": "bi", "role": "worker", "slot": 10, "paid_day": 100})
	check(str(y_live.get("id", "")) == str(y_plain.get("id", "")) and str(y_live.get("id", "")) != "bi_new", "a replaced job list of the same size: the index is made again (%s / %s)" % [str(y_plain.get("id", "")), str(y_live.get("id", ""))])

	for town in [plain, live]:   # bi_new reopened in place; the next frame (frame key) offers it again
		for j in town.towns[0]["jobs"]:
			if str(j["id"]) == "bi_new":
				j["state"] = "open"

	live._board_index["bi"]["frame"] = -1   # as if a frame passed
	var z_plain: Dictionary = plain.take_order({"id": "bi_z", "town": "bi", "role": "worker", "slot": 11, "paid_day": 100})
	var z_live: Dictionary = live.take_order({"id": "bi_z", "town": "bi", "role": "worker", "slot": 11, "paid_day": 100})
	check(str(z_plain.get("id", "")) == "bi_new" and str(z_live.get("id", "")) == "bi_new", "an order reopened in place is offered on the next frame (%s / %s)" % [str(z_plain.get("id", "")), str(z_live.get("id", ""))])

	print("test_town_board_index: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)

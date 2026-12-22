extends SceneTree

# What a grown town's job board costs each NPC plan (thread "Cut NPC and town lag", 22 Dec 2026). Done orders stay on the board, so a town
# with its roads finished holds hundreds; take_order runs for each worker up to 10 times a second (server_npcs.gd hz_near). Each land order
# (roads_first) read the whole board again (_roads_done): about 120 x 300 reads a call here. Checks the orders taken and the cost a call (2.5 ms: reviewer's estimate 0.6 to 1.1 ms now, 6 ms or more before; set from the lane's figure).
#   godot --headless --path . --script res://src/worldgen/tools/test_town_board_cost.gd

const TimingScale := preload("res://src/worldgen/tools/timing_scale.gd")
const TownScript := preload("res://src/stream/server_town.gd")
const DAY := 86400.0
const WORKERS := 8
const ROUNDS := 50

var failures: int = 0
var clock: float = 100.0 * DAY + 9.0 * 3600.0   # day 100, a work day (100 % 7 = 2), 9 AM


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.ground_height = func(_x, _z): return 10.0
	town.setup("")
	town.cfg["week_from_founding"] = false
	var jobs: Array = []

	for k in 180:   # the main roads, finished
		jobs.append({"id": "bc_road_%d" % k, "kind": "road", "a": [float(k) * 25.0, 0.0], "b": [float(k + 1) * 25.0, 0.0], "n": 36, "i": 36, "state": "done", "prio": 100 + k, "after": []})

	for k in 100:   # logged out
		jobs.append({"id": "bc_log_%d" % k, "kind": "log", "a": [float(k) * 25.0, 0.0], "b": [float(k + 1) * 25.0, 0.0], "state": "done", "prio": 500 + k, "after": ["bc_road_%d" % k]})

	for k in 20:   # still open, after their finished road piece
		jobs.append({"id": "bc_open_%d" % k, "kind": "log", "a": [float(k) * 25.0, 5.0], "b": [float(k + 1) * 25.0, 5.0], "state": "open", "prio": 700 + k, "after": ["bc_road_%d" % k]})

	for job in jobs:
		TownScript._order_ready(job)

	var ids: Array = []

	for n in WORKERS:
		ids.append("bc_w%d" % n)
		town.staff[ids[n]] = {"id": ids[n], "town": "bc", "role": "worker", "slot": n, "paid_day": 100}

	town.towns = [{"id": "bc", "name": "Board Town", "x": 0.0, "z": 0.0, "radius_m": 200.0, "hall": null, "staff": ids, "jobs": jobs, "log": [], "funds_copper": 0, "paid_day": 100}]
	var first: Array = ids.map(func(id): return str(town.take_order(town.staff[id]).get("id", "")))
	check(first == ["bc_open_0", "bc_open_1", "bc_open_2", "bc_open_3", "bc_open_4", "bc_open_5", "bc_open_6", "bc_open_7"], "each worker takes the next open log order, lowest prio first (%s)" % str(first))
	check(town._roads_done(town.towns[0]) and town._board_memo.is_empty() and not town._in_take, "roads done; nothing kept after the call")
	var begun: int = Time.get_ticks_usec()

	for _r in ROUNDS:
		for id in ids:
			town.take_order(town.staff[id])

	var per: float = float(Time.get_ticks_usec() - begun) / 1000.0 / float(ROUNDS * WORKERS)
	var again: Array = ids.map(func(id): return str(town.take_order(town.staff[id]).get("id", "")))
	check(again == first, "each keeps his own order (%s)" % str(again))
	print("take_order on a %d-order board: %.3f ms a call" % [jobs.size(), per])
	check(per < 2.5 * TimingScale.scale(), "take_order under 2.5 ms a call on a 300-order board (%.3f; limit scaled by machine load %.2f)" % [per, TimingScale.scale()])

	town.items = RefCounted.new()   # _work runs only with items set; no order is "working", so no step calls it
	var hold_before: Array = ids.map(func(id): return town.order_of(town.staff[id]))
	town._work(clock)
	clock += 60.0
	town._work(clock)
	check(town._holders.is_empty() and ids.map(func(id): return town.order_of(town.staff[id])) == hold_before, "_work keeps no holder list after it; order_of reads the board again")

	print("test_town_board_cost: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)

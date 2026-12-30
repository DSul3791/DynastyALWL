extends SceneTree

# The smelter slow tick stays cheap with the gear melt jobs (scan thread, 30 Dec 2026). One town smelter cost ~220 ms a minute on the
# server: each slow tick built its job list again (every melt job, with a list.has() walk for each) and walked it all even with an empty input.
#   1. _station_jobs gives the same list, in the same order, as the old build, for every smelting station;
#   2. _pick gives the same job as the old walk for an empty input, fuel only, coal in the input, each ore, and a piece of old gear;
#   3. a cold, empty smelter's slow tick is far cheaper than the old job-list build alone (printed; fails only past a generous ceiling).
#   4. the Improved smelter and the Large forge: the same pick with coal, ore and other lanes' holds; coal in the large forge's input is cheap
#      (a slow tick within COAL_BUDGET_MS; the pick under half the old pick timed in the same run).
#   godot --headless --path . --script res://src/worldgen/tools/test_smelter_tick_cost.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const DIR := "user://test_smelter_tick_cost"
const TICKS := 2000
const COAL_BUDGET_MS := 0.3   # a cold large forge with coal in its input, two lanes (0.71 ms a slow tick on Lane A before this fix, 30 Dec 2026)
const TICK_BUDGET_MS := 0.15   # a cold, empty smelter's slow tick; the old one was ~0.9 ms on the lane (a fast test: room for a loaded PC)

var failures: int = 0
var items


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func make_server():
	var s = ItemsScript.new()
	s.send_full = func(_p, _b): pass
	s.send_slots = func(_p, _b): pass
	s.send_world_items = func(_p, _a, _r): pass
	s.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	s.send_reject = func(_p, _r): pass
	s.send_notice = func(_p, _t): pass
	s.send_carry = func(_p, _id): pass
	s.send_chest = func(_p, _id, _b): pass
	s.send_chest_info = func(_p, _id, _k, _m): pass
	s.send_chest_lock = func(_p, _id, _l, _m, _o, _w, _a): pass
	s.send_craft_stock = func(_p, _n, _c): pass
	s.send_bulk_done = func(_p, _k, _s, _c, _i): pass
	s.ground_height = func(_x, _z): return 10.0
	s.setup(ItemTableScript.load_default(), DIR)
	s.admin_mode_on = func(_p): return false
	s.game_seconds = func(): return 1000.0 * 86400.0
	s.skill_level = func(_p, _s): return 1.0
	return s


# The job list as it was built before the cache (server_smelter.gd before 30 Dec 2026).
func old_station_jobs(sm, def: Dictionary) -> Array:
	var list: Array = def["smelt"].get("jobs", []).duplicate()

	for job_id in def["smelt"].get("jobs", []):
		for melt_id in sm._melt.get(str(sm._job(str(job_id)).get("out", [""])[0]), []):
			if not list.has(melt_id):
				list.append(melt_id)

	return list


# The pick as it was (no empty-input answer; the input counted again for each job by _has_ore).
func old_pick(sm, def: Dictionary, box, air: bool, held: Dictionary = {}) -> String:
	for job_id in old_station_jobs(sm, def):
		var job: Dictionary = sm._job(str(job_id))

		if not job.is_empty() and (air or not bool(job.get("bellows", false))) and sm._has_ore(def, box, job, held):
			return str(job_id)

	return ""


func box_of(id: int):
	return items._chests[int(items._items[id]["struct"]["uid"])]


func clear(box) -> void:
	for i in box.slot_count:
		box.clear_slot(i)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	items = make_server()
	var sm = items._smelters
	var stations: int = 0

	# 1. The same list, in the same order, for every smelting station.
	for kind in items._structures:
		var sdef: Dictionary = items._structures[kind]

		if sm.is_smelter(sdef):
			stations += 1
			check(sm._station_jobs(sdef) == old_station_jobs(sm, sdef), "%s: the kept job list is the old list" % kind)
			check(sm._station_jobs(sdef) == old_station_jobs(sm, sdef), "%s: the kept job list is the same the second time" % kind)

	check(stations >= 2, "the smelting stations are found (%d)" % stations)

	# 2. The same pick for the cases a smelter's input can be in.
	var id: int = items.dev_place("smelter@7,0,0")
	check(id > 0, "a smelter is placed")

	if id <= 0:
		quit(1)
		return

	var def: Dictionary = items._structures[str(items._items[id]["struct"]["kind"])]
	var box = box_of(id)
	var hs: int = sm._hopper_slots(def)
	var melts: Array = sm._melt.get("copper_ingot", [])
	var gear: String = str(sm._job(str(melts[0]))["in"][0][0]) if not melts.is_empty() else ""
	check(gear != "", "copper gear has a melt job")
	print("smelter_cost: %d jobs at the smelter (%d copper melt jobs)" % [sm._station_jobs(def).size(), melts.size()])
	var cases: Array = [["empty", []], ["fuel only", [[0, "charcoal", 5]]], ["coal in the input", [[0, "charcoal", 5], [hs, "coal", 3]]],
		["copper ore", [[0, "charcoal", 5], [hs, "copper_ore", 2]]], ["tin ore", [[0, "charcoal", 5], [hs, "tin_ore", 2]]],
		["copper and tin ore", [[0, "charcoal", 5], [hs, "copper_ore", 2], [hs + 1, "tin_ore", 2]]], ["old copper gear", [[0, "charcoal", 5], [hs, gear, 1]]]]

	for case in cases:
		clear(box)

		for put in case[1]:
			if str(put[1]) != "":
				box.numbers[int(put[0])] = items.table.number_of(str(put[1]))
				box.counts[int(put[0])] = int(put[2])

		for air in [false, true]:
			var now: String = sm._pick(def, box, air, "", {})
			check(now == old_pick(sm, def, box, air), "%s (air %s): the pick is the old pick (%s)" % [case[0], air, now])

	# 3. A cold, empty smelter's slow tick, against the old list build alone.
	clear(box)
	var it: Dictionary = items._items[id]
	var t0: int = Time.get_ticks_usec()

	for _k in TICKS:
		sm.tick(id, it, def, 0.25)

	var tick_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0 / float(TICKS)
	t0 = Time.get_ticks_usec()

	for _k in TICKS:
		old_pick(sm, def, box, false)

	var old_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0 / float(TICKS)
	print("smelter_cost: cold empty smelter slow tick %.4f ms; the old pick alone %.4f ms (%.0fx)" % [tick_ms, old_ms, old_ms / maxf(tick_ms, 0.0001)])
	check(tick_ms <= TICK_BUDGET_MS, "a cold, empty smelter's slow tick %.4f ms is within %.2f ms" % [tick_ms, TICK_BUDGET_MS])
	check(not bool(it["struct"].get("lit", false)) and str(it["struct"].get("smelt_job", "")) == "", "the cold, empty smelter starts nothing")

	# 4. The bigger stations: coal, ore and the other lanes' holds.
	var x: int = 7

	for kind in ["improved_smelter", "large_forge"]:
		x += 9
		var sid: int = items.dev_place("%s@%d,0,0" % [kind, x])
		check(sid > 0, "a %s is placed" % kind)

		if sid <= 0:
			continue

		var bdef: Dictionary = items._structures[kind]
		var bbox = box_of(sid)
		var bhs: int = sm._hopper_slots(bdef)
		var coal: int = items.table.number_of("coal")
		var holds: Array = [{}, {coal: 2, -1: 2}, {items.table.number_of("iron_ore"): 3, -1: 1}, {items.table.number_of("copper_ore"): 1}]
		var bcases: Array = [["coal in the input", [[0, "charcoal", 5], [bhs, "coal", 3]]], ["iron ore and coal", [[0, "charcoal", 5], [bhs, "iron_ore", 4], [bhs + 1, "coal", 2]]],
			["copper and tin ore", [[0, "charcoal", 5], [bhs, "copper_ore", 2], [bhs + 1, "tin_ore", 2]]], ["ore no fuel", [[bhs, "copper_ore", 3]]], ["old copper gear and coal", [[bhs, gear, 1], [bhs + 1, "coal", 1]]]]

		for case in bcases:
			clear(bbox)

			for put in case[1]:
				if str(put[1]) != "":
					bbox.numbers[int(put[0])] = items.table.number_of(str(put[1]))
					bbox.counts[int(put[0])] = int(put[2])

			for held in holds:
				for air in [false, true]:
					var got: String = sm._pick(bdef, bbox, air, "", held)
					check(got == old_pick(sm, bdef, bbox, air, held), "%s, %s, held %s (air %s): the pick is the old pick (%s)" % [kind, case[0], str(held), air, got])

		if kind == "large_forge":
			clear(bbox)
			bbox.numbers[bhs] = coal
			bbox.counts[bhs] = 3
			var bit: Dictionary = items._items[sid]
			var u0: int = Time.get_ticks_usec()

			for _k in TICKS:
				sm.tick(sid, bit, bdef, 0.25)

			var coal_ms: float = float(Time.get_ticks_usec() - u0) / 1000.0 / float(TICKS)
			u0 = Time.get_ticks_usec()

			for _k in TICKS:
				old_pick(sm, bdef, bbox, false)

			var coal_old: float = float(Time.get_ticks_usec() - u0) / 1000.0 / float(TICKS)
			u0 = Time.get_ticks_usec()

			for _k in TICKS:
				sm._pick(bdef, bbox, false, "", {})

			var coal_pick: float = float(Time.get_ticks_usec() - u0) / 1000.0 / float(TICKS)
			print("smelter_cost: cold large forge with coal in the input %.4f ms a slow tick (%d lanes); the pick %.4f ms, the old pick %.4f ms (%d jobs)" % [coal_ms, int(bdef["smelt"].get("lanes", 1)), coal_pick, coal_old, sm._station_jobs(bdef).size()])
			check(coal_ms <= COAL_BUDGET_MS, "a cold large forge with coal in its input: %.4f ms a slow tick within %.2f ms" % [coal_ms, COAL_BUDGET_MS])
			check(coal_pick < coal_old * 0.5, "its pick %.4f ms is under half the old pick %.4f ms (timed in the same run)" % [coal_pick, coal_old])

	print("Test done: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)

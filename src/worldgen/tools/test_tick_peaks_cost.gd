extends SceneTree

# Two item-tick peaks on the live server (build 16460, 1 Jan 2027; /mnt/project-files/town-health/LIVE_16460_TOWN_REPORT.md):
#   1. roll-look: each awake log read the last sync's 100 m cells (_log_near_ids), four times a second, so in a town it walked most of the
#      town's records. It now reads the 20 m cells (_ids_near) and the long log piles (_long_log_piles). This test checks that every record
#      in reach is still in the answer, that a long pile whose far end is in reach is in it, that the answer is smaller, and the time.
#   2. crops-water: each game hour, in the rain, each bed asked _under_glass (an _ids_near walk per bed). The glass roofs are now gathered in
#      the same walk as the beds (_glass_over). This test checks that a bed under glass still gets no rain, a bed outside does, and the time.
#   godot --headless --path . --script res://src/worldgen/tools/test_tick_peaks_cost.gd      Prints "Test done: N pass, N fail".

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const LogPileScript := preload("res://src/shared/log_pile.gd")
const FarmRules := preload("res://src/shared/farm_rules.gd")

var passes: int = 0
var failures: int = 0


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func make(dir: String):
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items._dir = ""   # nothing is saved
	return items


func put(items, rec: Dictionary) -> int:
	var id: int = items._next_id
	items._items[id] = rec
	items._next_id += 1
	return id


func _init() -> void:
	roll_look()
	plots_glass()
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


func roll_look() -> void:
	var items = make("user://test_tick_peaks_roll")
	var stone: int = items.table.number_of("stone")
	var log_n: int = items.table.number_of("log_oak")
	var rng := RandomNumberGenerator.new()
	rng.seed = 1012027

	for gx in 120:   # a town: 14,400 loose records 1.5 m apart over 180 m (four 100 m cells)
		for gz in 120:
			put(items, {"number": stone, "count": 1, "pos": Vector3(1000.0 + gx * 1.5 + rng.randf() * 0.4, 10.0, 1000.0 + gz * 1.5 + rng.randf() * 0.4), "left": 1.0e9, "wear": 0})

	# A long log pile (600 logs, a run of about 60 m along +z): its first log lies far outside the 20 m cells round its far end.
	var pile_at := Vector3(1045.0, 10.0, 1010.0)
	var pile: int = put(items, {"number": log_n, "count": 600, "pos": pile_at, "rot_y": 0.0, "left": 1.0e9, "wear": 0})
	var short: int = put(items, {"number": log_n, "count": 8, "pos": Vector3(1020.0, 10.0, 1020.0), "rot_y": 0.0, "left": 1.0e9, "wear": 0})
	check(items._is_log_pile(items._items[pile]) and items._is_log_pile(items._items[short]), "both records are log piles")
	items._sync_world_items()
	check(items._long_log_piles.has(pile) and not items._long_log_piles.has(short), "the full sync lists the long pile only")

	var reach: float = 5.5   # rolling half_len_m 1.5 + look_m 4
	var bad: int = 0
	var new_total: int = 0
	var old_total: int = 0

	for _k in 60:
		var c := Vector3(1000.0 + rng.randf() * 180.0, 10.0, 1000.0 + rng.randf() * 180.0)
		var got: Dictionary = {}

		for id in items._log_near_ids(c, reach):
			got[id] = true

		for id in items._items:
			var p: Vector3 = items._items[id]["pos"]

			if Vector2(p.x - c.x, p.z - c.z).length() <= reach and not got.has(id):
				bad += 1

		new_total += got.size()
		old_total += items._cells_near(c, reach).size()

	check(bad == 0, "every record within reach of an awake log is in the answer (%d missed)" % bad)
	check(new_total * 2 < old_total, "the answer is far smaller than the 100 m cells' (%d vs %d ids over 60 looks)" % [new_total, old_total])

	var r: float = items._log_r(items._items[pile])
	var far_end: Vector3 = pile_at + Vector3(0.0, 0.0, LogPileScript.span(600, r).y - r)
	check(far_end.distance_to(pile_at) > reach + ItemsScript.NEAR_SLACK_M + ItemsScript.FINE_M, "the pile's far end is beyond the 20 m cells of its first log (%.1f m)" % far_end.distance_to(pile_at))
	check(items._log_near_ids(far_end + Vector3(2.0, 0.0, 0.0), reach).has(pile), "a log 2 m from the far end of a long pile sees the pile")

	var t0: int = Time.get_ticks_usec()

	for k in 400:
		items._log_near_ids(Vector3(1010.0 + float(k % 160), 10.0, 1090.0), reach)

	var new_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	t0 = Time.get_ticks_usec()

	for k in 400:
		var seen: Dictionary = {}   # the old lookup: the 100 m cells, made unique

		for sid in items._cells_near(Vector3(1010.0 + float(k % 160), 0.0, 1090.0), reach):
			seen[sid] = true

		seen.keys()

	var old_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	print("roll look: 400 looks %.1f ms on 20 m cells vs %.1f ms on 100 m cells" % [new_ms, old_ms])
	check(new_ms * 1.5 < old_ms, "400 looks take under two thirds of the old time (%.1f vs %.1f ms)" % [new_ms, old_ms])


func plots_glass() -> void:
	var items = make("user://test_tick_peaks_plots")
	var stone: int = items.table.number_of("stone")
	var rng := RandomNumberGenerator.new()
	rng.seed = 1012028

	for gx in 60:   # the town round the farm: 3,600 loose records
		for gz in 60:
			put(items, {"number": stone, "count": 1, "pos": Vector3(2000.0 + gx * 1.5 + rng.randf() * 0.4, 10.0, 2000.0 + gz * 1.5 + rng.randf() * 0.4), "left": 1.0e9, "wear": 0})

	var beds: Array = []

	for bx in 15:   # 150 beds, 2 m apart
		for bz in 10:
			beds.append(put(items, {"number": stone, "count": 1, "pos": Vector3(2030.0 + bx * 2.0, 10.0, 2030.0 + bz * 2.0), "left": 1.0e9, "wear": 0, "struct": {"kind": "tilled_bed", "yaw": 0.0}}))

	var covered: int = beds[0]   # a glass roof right over the first bed; a site of one over the last bed keeps no rain off
	put(items, {"number": stone, "count": 1, "pos": items._items[covered]["pos"] + Vector3(0.0, 2.5, 0.0), "left": 1.0e9, "wear": 0, "struct": {"kind": FarmRules.GLASS_KINDS[0], "yaw": 0.0}})
	var site_bed: int = beds[beds.size() - 1]
	put(items, {"number": stone, "count": 1, "pos": items._items[site_bed]["pos"] + Vector3(0.0, 2.5, 0.0), "left": 1.0e9, "wear": 0, "struct": {"kind": FarmRules.GLASS_KINDS[0], "yaw": 0.0, "site": {}}})
	var open_bed: int = beds[75]
	items._sync_world_items()

	var now: Array = [10.0 * 3600.0]
	items.game_seconds = func(): return now[0]
	items.weather_at = func(_pos: Vector3): return {"rain": 1.0, "temp_c": 15.0, "wind": 0.0}
	items._plots_at_s = -1.0e9
	items._plots_tick()   # first look: each bed gets its row
	now[0] += 6.0 * 3600.0
	var t0: int = Time.get_ticks_usec()
	items._plots_tick()   # six hours of rain
	var tick_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0

	var wet_open: float = items.plot_moisture(items._items[open_bed]["pos"])
	var wet_glass: float = items.plot_moisture(items._items[covered]["pos"])
	var wet_site: float = items.plot_moisture(items._items[site_bed]["pos"])
	check(wet_open > wet_glass, "a bed in the rain is wetter than a bed under glass (%.1f vs %.1f)" % [wet_open, wet_glass])
	check(is_equal_approx(wet_site, wet_open), "a glass roof still a site keeps no rain off (%.1f vs %.1f)" % [wet_site, wet_open])
	check(items._under_glass(items._items[covered]["pos"]) and not items._under_glass(items._items[open_bed]["pos"]), "_under_glass agrees on the two beds")

	var glass: Array = []

	for id in items._items:
		var it: Dictionary = items._items[id]

		if it.has("struct") and FarmRules.GLASS_KINDS.has(str(it["struct"]["kind"])) and not it["struct"].has("site"):
			glass.append(it["pos"])

	var differ: int = 0

	for id in beds:
		if items._glass_over(glass, items._items[id]["pos"]) != items._under_glass(items._items[id]["pos"]):
			differ += 1

	check(differ == 0, "_glass_over gives _under_glass's answer for all 150 beds (%d differ)" % differ)

	t0 = Time.get_ticks_usec()

	for id in beds:
		items._under_glass(items._items[id]["pos"])

	var old_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	t0 = Time.get_ticks_usec()

	for id in beds:
		items._glass_over(glass, items._items[id]["pos"])

	var new_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	print("plots glass: 150 beds %.2f ms gathered vs %.2f ms by _under_glass; the whole rainy plots tick %.1f ms" % [new_ms, old_ms, tick_ms])
	check(new_ms * 1.5 < old_ms, "the glass looks take under two thirds of the old time (%.2f vs %.2f ms)" % [new_ms, old_ms])

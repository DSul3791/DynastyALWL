extends SceneTree

# Station, bed and hearth-fire lookups on the near grid (scan audit 29 Dec 2026, /mnt/project-files/lane2/perf/SCAN_AUDIT.md items 1, 7
# and 9). serving_station walked every world record 4 times a second for each player with a station recipe queued (twice for a campfire
# recipe); _bed_of walked them every 1.5 s for each lying player; _comfort_lit_fire_near for each clay hearth in a sheltered player's comfort.
# They now read _ids_near. This test lays stations, fires, beds and many loose stacks, then for many spots compares each answer on the near
# grid with the answer from a walk over every record (no grid).
#   godot --headless --path . --script res://src/worldgen/tools/test_near_lookups.gd      Prints "Test done: N pass, N fail".

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

var passes: int = 0
var failures: int = 0


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var dir: String = "user://test_near_lookups"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _t): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items._dir = ""
	items.peer_connected_hello(1, "nearlookupskey1")
	var rng := RandomNumberGenerator.new()
	rng.seed = 2912261
	var stone: int = items.table.number_of("stone")

	for k in 1200:   # a busy town square of loose stacks
		items.drop_in_world(stone, 1 + k % 4, Vector3(600.0 + rng.randf() * 90.0, 10.0, 600.0 + rng.randf() * 90.0), 0, 1.0e9)

	var placed: int = 0

	for spec in ["campfire@610,610,0,lit", "campfire@640,612,0,lit", "campfire@672,650,0", "workbench@620,640,0", "stone_workbench@655,620,0",
			"master_forge@680,680,0", "clay_hearth@630,675,0", "oven@612,690,0", "rough_bed@625,625,0", "straw_bed@660,660,0", "feather_bed@605,670,0"]:
		placed += 1 if int(items.dev_place(spec)) != 0 else 0

	check(placed == 11, "stations, fires and beds laid (%d of 11)" % placed)
	items._sync_world_items()
	var station_bad: int = 0
	var bed_bad: int = 0
	var fire_bad: int = 0
	var found: int = 0
	var spots: int = 0

	for k in 400:
		var here := Vector3(598.0 + rng.randf() * 95.0, 10.0, 598.0 + rng.randf() * 95.0)

		if k % 3 == 0:   # some spots right by a station or a bed
			var anchors: Array = [Vector3(610, 10, 610), Vector3(620, 10, 640), Vector3(625, 10, 625), Vector3(680, 10, 680), Vector3(660, 10, 660), Vector3(630, 10, 675)]
			here = (anchors[k % anchors.size()] as Vector3) + Vector3(rng.randf_range(-3.0, 3.0), 0.0, rng.randf_range(-3.0, 3.0))

		items.report_position(1, here)
		items._stance[1] = 3   # lying down: the bed lookup runs
		spots += 1
		var grid_on: Array = []
		var grid_off: Array = []

		for pass_n in 2:
			var saved: Dictionary = items._sync_grid

			if pass_n == 1:
				items._sync_grid = {}   # no grid: every record is walked, as before

			items._bed_cache.clear()
			var row: Array = []

			for st in ["campfire", "workbench", "master_smithy", "clay_hearth", "oven"]:
				row.append(items.serving_station(1, st))
				row.append(items.serving_station(1, st, 1, 12.0))   # the crafting reach (_step_to_station)

			row.append(items._bed_of(1))
			row.append(items._comfort_lit_fire_near(here, 3.0))
			row.append(items._comfort_lit_fire_near(here, 9.0))
			items._sync_grid = saved

			if pass_n == 0:
				grid_on = row
			else:
				grid_off = row

		for n in 10:
			station_bad += 1 if grid_on[n] != grid_off[n] else 0
			found += 1 if int(grid_on[n]) >= 0 else 0

		bed_bad += 1 if grid_on[10] != grid_off[10] else 0
		fire_bad += 1 if grid_on[11] != grid_off[11] or grid_on[12] != grid_off[12] else 0

	check(found > 100, "the spots reach stations often enough to test (%d answers found a station)" % found)
	check(station_bad == 0, "serving_station on the near grid answers as the walk over every record (%d of %d differ)" % [station_bad, spots * 10])
	check(bed_bad == 0, "the bed under a lying player is the same on the near grid (%d of %d differ)" % [bed_bad, spots])
	check(fire_bad == 0, "a lit fire near a hearth is found the same on the near grid (%d of %d differ)" % [fire_bad, spots])
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)

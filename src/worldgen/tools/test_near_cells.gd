extends SceneTree

# Near lookups on 20 m cells (scan audit 29 Dec 2026, /mnt/project-files/lane2/perf/SCAN_AUDIT.md item 3). _ids_near read the last sync's
# 100 m cells, so in a town a 2 m look returned most of the town. It now reads the 20 m cells, widened by NEAR_SLACK_M. This test fills a
# dense town-size square, then checks for many points and reaches that every record within the reach is in the answer (the answer may hold
# more; callers check the distance), that the answer is far smaller than the old one, that a record moved since the sync (a cart, a rolling log)
# and a record made since are still found, and that a still record (scatter) is found where it is now.
#   godot --headless --path . --script res://src/worldgen/tools/test_near_cells.gd      Prints "Test done: N pass, N fail".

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


# Every id whose record lies within r (flat) of c.
func truth(items, c: Vector3, r: float) -> Dictionary:
	var out: Dictionary = {}

	for id in items._items:
		var p: Vector3 = items._items[id]["pos"]

		if Vector2(p.x - c.x, p.z - c.z).length() <= r:
			out[id] = true

	return out


func holds_all(answer: Array, want: Dictionary) -> bool:
	var got: Dictionary = {}

	for id in answer:
		got[id] = true

	for id in want:
		if not got.has(id):
			return false

	return true


func _init() -> void:
	var items = make("user://test_near_cells")
	var stone: int = items.table.number_of("stone")
	var rng := RandomNumberGenerator.new()
	rng.seed = 29122026

	for gx in 40:   # a town-size square: 1,600 drops 2 m apart over 80 m, and a few far off
		for gz in 40:
			items.drop_in_world(stone, 1, Vector3(1000.0 + gx * 2.0 + rng.randf() * 0.5, 10.0, 1000.0 + gz * 2.0 + rng.randf() * 0.5), 0, 1.0e9)

	for k in 20:
		items.drop_in_world(stone, 1, Vector3(1400.0 + k * 3.0, 10.0, 1400.0), 0, 1.0e9)

	var still_id: int = items._next_id   # a still record, as the world's scatter lays one
	items._items[still_id] = {"number": stone, "count": 1, "pos": Vector3(1030.5, 10.0, 1030.5), "left": 1.0e9, "scatter": 77, "wear": 0}
	items._next_id += 1
	items._sync_world_items()
	check(not items._sync_grid.is_empty() and not items._sync_fine.is_empty(), "the full sync filed both grids")
	check(items._still_at.has(still_id), "the scatter record is filed as still")

	var bad: int = 0
	var fine_total: int = 0
	var old_total: int = 0
	var small_fine: int = 0
	var small_old: int = 0
	var looks: int = 0

	for r in [0.5, 2.0, 5.0, 15.0, 39.0, 60.0]:
		for _k in 60:
			var c := Vector3(990.0 + rng.randf() * 100.0, 10.0, 990.0 + rng.randf() * 100.0)
			var want: Dictionary = truth(items, c, r)
			items.near_fine = true
			var fine: Array = items._ids_near(c, r)
			items.near_fine = false
			var old: Array = items._ids_near(c, r)
			items.near_fine = true
			looks += 1

			if not holds_all(fine, want) or not holds_all(old, want):
				bad += 1

			fine_total += fine.size()
			old_total += old.size()

			if r <= 2.0:
				small_fine += fine.size()
				small_old += old.size()

	check(bad == 0, "every record within the reach is in the answer (%d of %d looks missed one)" % [bad, looks])
	check(small_fine * 4 < small_old, "a 2 m look reads far fewer ids than on 100 m cells (%d vs %d over 120 looks)" % [small_fine, small_old])
	print("near cells: ids read %d on 20 m cells vs %d on 100 m cells (%d looks)" % [fine_total, old_total, looks])

	# A record moved since the sync (as a cart pulled or a log rolled; not refiled until the next sync) is found where it is now.
	var moved: int = -1

	for id in items._rest:
		moved = int(id)
		break

	var to: Vector3 = (items._items[moved]["pos"] as Vector3) + Vector3(8.0, 0.0, 6.0)   # 10 m: the slack
	items._items[moved]["pos"] = to
	check(items._ids_near(to, 1.0).has(moved), "a record moved 10 m since the sync is still found near where it is now")

	# A record made since the sync is in every answer (ids from the sync's _next_id on).
	# Laid clear of the square's stones: a drop within MERGE_M (1 m) of a stone joins that old record and makes no new one (Lane B 098175bb).
	var fresh: int = items._next_id
	items.drop_in_world(stone, 1, Vector3(1090.25, 10.0, 1090.25), 0, 1.0e9)
	check(items._next_id == fresh + 1 and items._items.has(fresh), "the drop made a new record (id %d)" % fresh)
	check(items._ids_near(Vector3(1090.25, 10.0, 1090.25), 1.0).has(fresh), "a record dropped since the sync is found")
	var near_stone: Vector3 = Vector3.ZERO

	for id in items._rest:   # a drop on an old stone joins it: the old record, in its cell, is what a near lookup finds
		if int(id) != moved and items._items.has(id) and int(items._items[id]["number"]) == stone:
			near_stone = items._items[id]["pos"]
			break

	items.drop_in_world(stone, 1, near_stone + Vector3(0.3, 0.0, 0.0), 0, 1.0e9)
	var found_join: bool = false

	for id in items._ids_near(near_stone, 1.0):
		found_join = found_join or (items._items.has(id) and int(items._items[id]["number"]) == stone and (items._items[id]["pos"] as Vector3).distance_to(near_stone) < 1.5)

	check(found_join, "a drop onto an old stack is found (joined to it, or as a new record)")

	# A still record moved by _refile is found at its new cell at once.
	items._items[still_id]["pos"] = Vector3(1075.0, 10.0, 1002.0)
	items._refile(still_id)
	check(items._ids_near(Vector3(1075.0, 10.0, 1002.0), 0.5).has(still_id), "a still record is found where it was refiled")

	# A world reset empties the grids: every id is read until the next sync.
	items._sync_grid = {}
	items._sync_fine = {}
	check(items._ids_near(Vector3(1000.0, 10.0, 1000.0), 1.0).size() == items._items.size(), "with no grid every id is read")

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)

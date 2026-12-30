extends SceneTree

# One grid filing a sync (scan audit 29 Dec 2026, /mnt/project-files/lane2/perf/SCAN_AUDIT.md items 4, 5 and 8). The full sync filed every
# record that is not still into two grids (100 m and 20 m), and the building sites' lists filed every record a third time into 16 m cells.
# Now each record is filed once (20 m cells), the 100 m grid is made from those cells, and the sites' lists read the 20 m cells (a quick road
# sync too, with the slack). This test checks the 100 m grid holds exactly what a filing of every record by its position gives, and that a
# player's site stock (containers and ground counts) read from the 20 m cells is the same as from the old 16 m cells and from a walk.
#   godot --headless --path . --script res://src/worldgen/tools/test_one_grid.gd      Prints "Test done: N pass, N fail".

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
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items._dir = ""
	return items


# cell -> sorted ids: every record by where it is now, as the sync filed them before.
func old_grid(items) -> Dictionary:
	var grid: Dictionary = {}

	for id in items._items:
		var at: Vector3 = items._items[id]["pos"]
		var cell: Vector2i = Vector2i(int(floor(at.x / ItemsScript.NEAR_M)), int(floor(at.z / ItemsScript.NEAR_M)))

		if not grid.has(cell):
			grid[cell] = []

		grid[cell].append(int(id))

	for cell in grid:
		grid[cell].sort()

	return grid


func sorted_grid(grid: Dictionary) -> Dictionary:
	var out: Dictionary = {}

	for cell in grid:
		var ids: Array = []

		for id in grid[cell]:
			ids.append(int(id))

		ids.sort()

		if not ids.is_empty():
			out[cell] = ids

	return out


# A memo's stock in a form that does not depend on the order records were looked at.
func stock_of(memo: Dictionary) -> Array:
	var boxes: Array = []

	for row in memo["boxes"]:
		boxes.append(int(row[0]))

	boxes.sort()
	var ground: Array = []

	for row in (memo["ground"] if memo["ground"] != null else []):
		ground.append("%d x%d" % [int(row[0]), int(row[1])])

	ground.sort()
	return [boxes, ground]


func _init() -> void:
	var items = make("user://test_one_grid")
	items.peer_connected_hello(1, "onegridkey1")
	var here: Vector3 = Vector3(498.0, 10.0, 503.0)   # by a corner of four 100 m cells and many 20 m cells
	items.report_position(1, here)
	var rng := RandomNumberGenerator.new()
	rng.seed = 291226
	var numbers: Array = [items.table.number_of("stone"), items.table.number_of("cut_stone_block"), items.table.number_of("mortar"), items.table.number_of("rough_plank")]

	for k in 900:   # loose stacks round the player and across the cells
		var at := Vector3(440.0 + rng.randf() * 120.0, 10.0, 440.0 + rng.randf() * 120.0)
		items.drop_in_world(int(numbers[k % numbers.size()]), 1 + k % 5, at, 0, 1.0e9)

	var chests: Array = []

	for k in 6:
		chests.append(items.dev_place("chest@%d,%d,0" % [495 + k * 2, 500 + (k % 2) * 4]))

	var still_id: int = items._next_id   # a still record (the world's scatter) near the player
	items._items[still_id] = {"number": int(numbers[0]), "count": 2, "pos": here + Vector3(1.5, 0.0, 0.5), "left": 1.0e9, "scatter": 91, "wear": 0}
	items._next_id += 1
	items._sync_world_items()
	check(sorted_grid(items._sync_grid) == old_grid(items), "the 100 m grid made from the 20 m cells holds every record in the cell of its position (%d cells)" % items._sync_grid.size())
	var cells_total: int = 0

	for fc in items._sync_fine:
		cells_total += (items._sync_fine[fc] as Array).size()

	check(cells_total == items._rest.size(), "each record that is not still is filed once in the 20 m cells (%d of %d)" % [cells_total, items._rest.size()])

	# The site stock three ways: the sync's 20 m cells, the old 16 m cells, a walk over every record.
	items._site_memo = {}
	items._in_full_sync = true
	items._file_site_cells(false)
	check(items._site_fine == 0.0 and items._site_cells.is_empty(), "inside a full sync no third filing is made")
	var fine: Array = stock_of(items._site_memo_of(1))
	items._in_full_sync = false
	items._file_site_cells(false)
	var celled: Array = stock_of(items._site_memo_of(1))
	items._site_cells = {}
	items._site_fine = -1.0
	var walked_memo: Dictionary = items._site_memo_of(1)
	items._site_memo = null
	check(not (fine[1] as Array).is_empty(), "the player has ground stock in reach (%d stacks)" % (fine[1] as Array).size())
	check(fine == celled, "the 20 m cells give the same site stock as the old 16 m cells")
	var walk_boxes: Array = []

	for row in walked_memo["boxes"]:
		walk_boxes.append(int(row[0]))

	walk_boxes.sort()
	check(fine[0] == walk_boxes, "and the same containers as a walk over every record (%d)" % walk_boxes.size())

	# A quick (road) sync reads the last full sync's cells, widened by the slack, and finds a stack dropped since.
	items.drop_in_world(int(numbers[1]), 3, here + Vector3(-1.0, 0.0, 1.0), 0, 1.0e9)
	items._in_full_sync = false
	items._file_site_cells(false)
	var celled_now: Array = stock_of(items._site_memo_of(1))
	items._site_cells = {}
	items._site_fine = ItemsScript.NEAR_SLACK_M
	var quick: Array = stock_of(items._site_memo_of(1))
	items._site_fine = -1.0
	check(quick == celled_now, "a quick sync's stock from the last cells, with the slack, is the same as a fresh filing (the new stack included)")

	# A still record gone without being taken out of its cell is skipped, not read (a fresh filing out of a sync no longer has it).
	items._items.erase(still_id)
	items._site_fine = 0.0
	var gone_fine: Array = stock_of(items._site_memo_of(1))
	items._site_fine = -1.0
	items._file_site_cells(false)
	var gone_celled: Array = stock_of(items._site_memo_of(1))
	items._site_cells = {}
	check(gone_fine == gone_celled, "a still record gone from the world but still in its cell is skipped")
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)

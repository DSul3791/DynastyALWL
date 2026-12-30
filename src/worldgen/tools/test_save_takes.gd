extends SceneTree

# World-item takes mark their area at once (scan thread, 30 Dec 2026, review of PR #3165): a take from a ground pile into a pack or a building
# site must be in the same save as the pack or site, or a hard stop before the rolling check reaches the pile gives the goods twice.
# _ground_take (repair, coop upgrade) is checked here for a part take and a whole take; the site pull, _stock_take and a log onto a pile
# call the same _save_now.
#   godot --headless --path . --script res://src/worldgen/tools/test_save_takes.gd      Prints "Test done: N pass, N fail".

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

var passes: int = 0
var failures: int = 0
var dir: String = "user://test_save_takes"


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	var stone: int = items.table.number_of("stone")
	var at := Vector3(300.0, 10.0, 300.0)
	var big: int = items._next_id
	items._items[big] = {"number": stone, "count": 10, "pos": at, "left": 1.0e9, "wear": 0}
	items._next_id += 1
	var small: int = items._next_id
	items._items[small] = {"number": stone, "count": 2, "pos": at + Vector3(1.0, 0.0, 0.0), "left": 1.0e9, "wear": 0}
	items._next_id += 1
	items.save_check_now()   # the rolling check has seen both piles
	var key: String = ItemsScript.area_key_of(at.x, at.z)
	check(items._area_ids.get(key, {}).has(big) and items._area_ids.get(key, {}).has(small), "both piles are in their area")

	items._area_dirty = {}
	var took: int = items._ground_take(stone, 11, at, 4.0)
	check(took == 11, "eleven stones taken (%d)" % took)
	check(items._area_dirty.has(key), "the take marks the area at once, before the rolling check comes round")
	var left_in: Array = []

	for id in [big, small]:
		if items._items.has(id):
			left_in.append(id)
			check(int(items._save_sig[id][0]) == items._save_sig_of(items._items[id]), "the pile left has its new save hash (id %d)" % id)
		else:
			check(not items._save_sig.has(id) and not items._area_ids.get(key, {}).has(id), "the pile taken whole is out of the area (id %d)" % id)

	check(left_in.size() == 1, "one pile taken whole, one in part (%d left)" % left_in.size())

	# A natural scatter heap taken whole is marked taken, so its cell never lays it again (the goods would come twice).
	var heap_at := Vector3(340.0, 10.0, 340.0)
	var heap: int = items._next_id
	items._items[heap] = {"number": stone, "count": 3, "pos": heap_at, "left": 1.0e9, "wear": 0, "scatter": 987654321}
	items._next_id += 1
	took = items._ground_take(stone, 3, heap_at, 1.0)
	check(took == 3 and not items._items.has(heap) and items._taken.has(987654321), "a scatter heap taken whole is marked taken (took %d)" % took)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)

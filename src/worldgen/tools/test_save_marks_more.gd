extends SceneTree

# More world-item takes and gives mark their area at once (scan thread, 30 Dec 2026, follow-up list of the #3167 review): a goblin's take
# (take_loose, take_one) and a town's pile of goods (crew_pile_goods, a new pile and one added to). Each must be in the same save as the
# pack, store or town stock on the other side, so a hard stop never gives the goods twice or loses them.
#   godot --headless --path . --script res://src/worldgen/tools/test_save_marks_more.gd      Prints "Test done: N pass, N fail".

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

var passes: int = 0
var failures: int = 0
var dir: String = "user://test_save_marks_more"


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func put(items, number: int, count: int, at: Vector3) -> int:
	var id: int = items._next_id
	items._items[id] = {"number": number, "count": count, "pos": at, "left": 1.0e9, "wear": 0}
	items._next_id += 1
	return id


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
	var at := Vector3(500.0, 10.0, 500.0)
	var key: String = ItemsScript.area_key_of(at.x, at.z)
	var whole: int = put(items, stone, 4, at)
	var some: int = put(items, stone, 3, at + Vector3(2.0, 0.0, 0.0))
	items.save_check_now()   # the rolling check has seen both

	items._area_dirty = {}
	var got: Array = items.take_loose(whole)
	check(got.size() == 2 and int(got[1]) == 4 and items._area_dirty.has(key) and not items._save_sig.has(whole), "take_loose marks the area and forgets the item at once")

	items._area_dirty = {}
	got = items.take_one(some)
	check(got.size() == 2 and int(items._items[some]["count"]) == 2 and items._area_dirty.has(key) and int(items._save_sig[some][0]) == items._save_sig_of(items._items[some]), "take_one marks the area with the new count at once")

	items._area_dirty = {}
	var pile: int = items.crew_pile_goods(-1, at + Vector3(10.0, 0.0, 0.0), stone, 5, "town_1")
	check(items._items.has(pile) and items._save_sig.has(pile) and items._area_dirty.has(key), "a new town pile is in its area at once")
	items._area_dirty = {}
	var again: int = items.crew_pile_goods(pile, at + Vector3(10.0, 0.0, 0.0), stone, 2, "town_1")
	check(again == pile and int(items._items[pile]["count"]) == 7 and items._area_dirty.has(key) and int(items._save_sig[pile][0]) == items._save_sig_of(items._items[pile]), "goods added to a town pile mark its area at once")

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)

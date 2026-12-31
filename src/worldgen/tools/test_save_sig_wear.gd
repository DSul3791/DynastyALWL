extends SceneTree

# Save hash of drying loose wood (perf thread, 31 Dec 2026; Lane A hirefix f724d704: drying logs changed their hash at every wet-wood pass,
# 1.5-5.3k new copies and 32-47 ms of hashing a save): the hash counts a loose wood piece's wet tenths in steps of WOOD_WEAR_STEP (10, a game
# hour); dry (0) is its own step. Other items' wear, and the record itself, are unchanged.
#   godot --headless --path . --script res://src/worldgen/tools/test_save_sig_wear.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")

const DIR := "user://test_save_sig_wear"

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func wipe() -> void:
	DirAccess.make_dir_recursive_absolute(DIR + "/" + ItemsScript.AREA_DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	for file in DirAccess.get_files_at(DIR + "/" + ItemsScript.AREA_DIR):
		DirAccess.remove_absolute(DIR + "/" + ItemsScript.AREA_DIR + "/" + file)


func _init() -> void:
	wipe()
	var f = ItemsScript.new()
	f.send_full = func(_p, _b): pass
	f.send_slots = func(_p, _b): pass
	f.send_world_items = func(_p, _a, _r): pass
	f.send_notice = func(_p, _t): pass
	f.setup(ItemTableScript.load_default(), DIR)
	f.ground_height = func(_x, _z): return 10.0
	var beech: int = f.table.number_of("log_beech")
	var axe: int = f.table.number_of("stone_axe")
	check(ItemsScript.WOOD_WEAR_STEP == 10.0 and f.table.wood_class(beech) == "log" and axe > 0 and f.table.wood_class(axe) == "", "a log is wood, a stone axe is not; the step is 10 tenths")

	# 1. One log's hash as it dries.
	var wood: Dictionary = {"number": beech, "count": 1, "pos": Vector3(10.0, 10.0, 10.0), "left": 1.0e9, "wear": 1680}
	var keys_before: Array = wood.keys()
	var s1680: int = f._save_sig_of(wood)
	check(int(wood["wear"]) == 1680 and wood.keys() == keys_before, "the hash puts the wear back, value and key order")
	wood["wear"] = 1671
	check(f._save_sig_of(wood) == s1680, "1671 tenths hash as 1680 (one step)")
	wood["wear"] = 1670
	check(f._save_sig_of(wood) != s1680, "1670 is the next step")
	wood["wear"] = 1
	var s1: int = f._save_sig_of(wood)
	wood["wear"] = 0
	check(f._save_sig_of(wood) != s1, "dry (0) hashes apart from 1 tenth wet")
	wood["count"] = 2
	wood["wear"] = 1
	check(f._save_sig_of(wood) != s1, "any other change still changes the hash")

	# 2. Other items keep their exact wear in the hash.
	var axe_rec: Dictionary = {"number": axe, "count": 1, "pos": Vector3(12.0, 10.0, 10.0), "left": 1.0e9, "wear": 51}
	var t51: int = f._save_sig_of(axe_rec)
	axe_rec["wear"] = 52
	check(f._save_sig_of(axe_rec) != t51, "a stone axe's wear changes the hash by one point (51 to 52, one wood step)")
	var fire_wood: Dictionary = {"number": beech, "count": 1, "pos": Vector3(14.0, 10.0, 10.0), "left": 1.0e9, "wear": 51, "fire": {"state": 9}}
	var f51: int = f._save_sig_of(fire_wood)
	fire_wood["wear"] = 52
	check(f._save_sig_of(fire_wood) != f51, "a record with a fire keeps its exact wear in the hash")
	var built: Dictionary = {"number": beech, "count": 1, "pos": Vector3(16.0, 10.0, 10.0), "left": 1.0e9, "wear": 51, "struct": {"kind": "log_wall"}}
	var b51: int = f._save_sig_of(built)
	built["wear"] = 52
	check(f._save_sig_of(built) != b51, "a structure keeps its exact wear in the hash")

	# 3. A pile of drying logs: one wet-wood pass (1 tenth dry) marks no area; ten passes do.
	for n in 500:
		f._items[970000 + n] = {"number": beech, "count": 1, "pos": Vector3(20.0 + float(n % 20), 10.0, 20.0 + floorf(float(n) / 20.0)), "left": 1.0e9, "wear": 1500}
		f._save_now(970000 + n)

	f._area_dirty = {}

	for n in 500:
		f._items[970000 + n]["wear"] = 1499
		f._save_now(970000 + n)

	check(f._area_dirty.is_empty(), "a pass of drying marks no area (%d marked)" % f._area_dirty.size())

	for n in 500:
		f._items[970000 + n]["wear"] = 1490
		f._save_now(970000 + n)

	check(f._area_dirty.size() == 1, "a game hour of drying marks the pile's area (%d marked)" % f._area_dirty.size())

	# 4. The shutdown save writes the exact wear.
	f._dirty = true
	f.save()
	f._finish_writer()
	var g = ItemsScript.new()
	g.send_full = func(_p, _b): pass
	g.send_slots = func(_p, _b): pass
	g.send_world_items = func(_p, _a, _r): pass
	g.send_notice = func(_p, _t): pass
	g.ground_height = func(_x, _z): return 10.0
	g.setup(ItemTableScript.load_default(), DIR)
	var logs: int = 0
	var exact: bool = true

	for id in g._items:   # loose records get new ids at a load
		if int(g._items[id].get("number", 0)) == beech and not g._items[id].has("struct"):
			logs += 1
			exact = exact and int(g._items[id].get("wear", -1)) == 1490

	check(logs == 500 and exact, "after a save and a load the 500 logs each have their exact wear, 1490 (%d logs)" % logs)
	print("test_save_sig_wear: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(1 if failures > 0 else 0)

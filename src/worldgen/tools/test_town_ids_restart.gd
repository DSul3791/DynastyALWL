extends SceneTree

# A town's world items keep their ids over a restart (town audit 22 Dec 2026). town.json names the town's yard piles, crates, building sites,
# stations, fire and traps by world id; the load gave every row a new id, so after each restart the town read its stock as 0 and its sites
# as gone. Now the area files save a town piece's or pile's id (id_rows) and the load gives it back. A player's item still takes a new id.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_ids_restart.gd      Prints "Test done: N pass, N fail".

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

var passes: int = 0
var failures: int = 0
var dir: String = "user://test_town_ids_restart"


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func make():
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	return items


func wipe() -> void:
	DirAccess.make_dir_recursive_absolute(dir + "/" + ItemsScript.AREA_DIR)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	for file in DirAccess.get_files_at(dir + "/" + ItemsScript.AREA_DIR):
		DirAccess.remove_absolute(dir + "/" + ItemsScript.AREA_DIR + "/" + file)


func id_of(items, number: int, by: String) -> int:
	for id in items._items:
		if int(items._items[id].get("number", 0)) == number and str(items._items[id].get("by", "")) == by and not items._items[id].has("struct"):
			return int(id)

	return -1


func _init() -> void:
	wipe()
	var a = make()
	var stone: int = a.table.number_of("stone")
	var stick: int = a.table.number_of("stick")
	a.drop_in_world(stick, 2, Vector3(12.0, 10.0, 10.0))   # a player's drop: saved first, so its row loads first
	var pile: int = a.crew_pile_goods(-1, Vector3(10.0, 10.0, 10.0), stone, 5, "town_1")
	var crate: int = a._next_id
	a._items[crate] = {"number": a.table.number_of("warehouse_crate"), "count": 1, "pos": Vector3(14.0, 10.0, 10.0), "left": 1.0e9, "struct": {"kind": "warehouse_crate", "yaw": 0.0, "owner": "town_1"}}
	a._next_id += 1
	var player: int = id_of(a, stick, "")
	a._dirty = true
	a.save()

	var b = make()
	check(b._items.has(pile) and int(b._items[pile]["count"]) == 5 and str(b._items[pile].get("by", "")) == "town_1", "the town's pile keeps its id %d over a restart" % pile)
	check(b.crew_pile_count(pile, "town_1") == 5, "the town reads its pile by its saved id")
	check(b._items.has(crate) and str(b._items[crate].get("struct", {}).get("owner", "")) == "town_1", "the town's crate keeps its id %d over a restart" % crate)
	check(id_of(b, stick, "") >= 0 and id_of(b, stick, "") != player, "a player's drop still takes a new id")
	check(b._next_id > crate and b._next_id > id_of(b, stick, ""), "new ids start above every loaded id")
	b.drop_in_world(stone, 1, Vector3(40.0, 10.0, 40.0))
	check(b._items.has(pile) and b._items.has(crate) and b._items.size() >= 4, "a new item after the load takes no kept id")

	# A save written before id_rows (an older area file): it loads with new ids, and its area is written again at the first save.
	b._dirty = true
	b.save()

	for file in DirAccess.get_files_at(dir + "/" + ItemsScript.AREA_DIR):
		var path: String = dir + "/" + ItemsScript.AREA_DIR + "/" + file
		var text: String = FileAccess.get_file_as_string(path)

		if text.contains("\"id_rows\""):
			var area: Dictionary = JSON.parse_string(text)
			area.erase("id_rows")
			var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
			f.store_string(JSON.stringify(area))
			f.close()

	var c = make()
	check(c._items.size() == b._items.size(), "an older area file still loads every row")
	check(not c._area_recovered.is_empty(), "an older area file is marked to be written again with its town ids")
	var c_pile: int = -1

	for id in c._items:
		if str(c._items[id].get("by", "")) == "town_1" and not c._items[id].has("struct"):
			c_pile = int(id)

	c._dirty = true
	c.save()
	var d = make()
	check(c_pile > 0 and d._items.has(c_pile) and str(d._items[c_pile].get("by", "")) == "town_1", "after that first save the next restart keeps the pile's id again (%d)" % c_pile)

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)

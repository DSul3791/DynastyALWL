extends SceneTree

# town.json is in the world save's file set (building audit finding 17, 22 Dec 2026): a hard stop never keeps the town from one save and the
# world piles from another. The town is written by the world save (set_extras), and read the way the set reads its files: a town.json from
# a save that never finished is read from its .prev.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_save_set.gd      Prints "Test done: N pass, N fail".

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TownScript := preload("res://src/stream/server_town.gd")

var passes: int = 0
var failures: int = 0
var dir: String = "user://test_town_save_set"


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func make() -> Array:
	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	var town = TownScript.new()
	town.items = items
	town.ground_height = func(_x, _z): return 10.0
	town.setup(dir)
	return [items, town]


func wipe() -> void:
	DirAccess.make_dir_recursive_absolute(dir + "/" + ItemsScript.AREA_DIR)

	for sub in [dir, dir + "/" + ItemsScript.AREA_DIR]:
		for file in DirAccess.get_files_at(sub):
			DirAccess.remove_absolute(sub + "/" + file)


func _init() -> void:
	wipe()
	# A town.json written on its own (a store from before): it still loads.
	var f: FileAccess = FileAccess.open(dir + "/" + TownScript.FILE, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 1, "towns": [{"id": "town_1", "name": "Old Town", "funds_copper": 300, "log": [], "jobs": [], "staff": []}], "staff": {}}))
	f.close()
	var a: Array = make()
	check(a[1].towns.size() == 1 and int(a[1].towns[0]["funds_copper"]) == 300 and a[1]._in_set and a[0].set_extras.has(TownScript.FILE), "a town.json from before loads, and the town joins the world's save set")

	# The town changes and saves: the world save writes it, in the set.
	a[1].towns[0]["funds_copper"] = 450
	a[0]._dirty = false
	a[1].save()
	check(a[0]._dirty, "a town save asks the world for its next save")
	a[0].save()
	a[0]._finish_writer()
	var on_disk: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/" + TownScript.FILE))
	check(typeof(on_disk) == TYPE_DICTIONARY and int(on_disk["towns"][0]["funds_copper"]) == 450 and on_disk.has("gen"), "the world save wrote town.json with its save number (%s)" % str(on_disk).left(120))

	var b: Array = make()
	check(b[1].towns.size() == 1 and int(b[1].towns[0]["funds_copper"]) == 450, "a restart reads the town from the set")

	# A later save that stopped before its header: town.json is newer than the last whole save, so the town is read from its .prev.
	b[1].towns[0]["funds_copper"] = 999
	b[1].save()
	b[0].save()
	b[0]._finish_writer()
	var head: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/world_items.json"))
	var newer: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/" + TownScript.FILE))
	newer["gen"] = int(head.get("gen", 0)) + 1   # as written by a save whose header never landed
	newer["towns"][0]["funds_copper"] = 12345
	DirAccess.copy_absolute(dir + "/" + TownScript.FILE, dir + "/" + TownScript.FILE + ".prev")
	var g: FileAccess = FileAccess.open(dir + "/" + TownScript.FILE, FileAccess.WRITE)
	g.store_string(JSON.stringify(newer))
	g.close()
	var c: Array = make()
	check(c[1].towns.size() == 1 and int(c[1].towns[0]["funds_copper"]) == 999, "town.json from a save that never finished: the town of the last whole save (%d)" % (int(c[1].towns[0]["funds_copper"]) if c[1].towns.size() > 0 else -1))
	c[0]._finish_writer()

	# A damaged town.json with no good .prev: kept aside as .bad before the set writes over it.
	var h: FileAccess = FileAccess.open(dir + "/" + TownScript.FILE, FileAccess.WRITE)
	h.store_string("{not json")
	h.close()
	DirAccess.remove_absolute(dir + "/" + TownScript.FILE + ".prev")
	var d: Array = make()
	check(d[1].towns.is_empty() and FileAccess.file_exists(dir + "/" + TownScript.FILE + ".bad"), "a damaged town.json is kept as .bad")
	d[0]._finish_writer()

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)

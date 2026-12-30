extends SceneTree

# A plain structure's sync record (scan thread, 29 Dec 2026): _sync_record works out a road patch, a wall or a floor from its own fields, not
# through the dozen lookups of _sync_record_full. Both must give the same values for every plain kind in structures.json, with the fields
# that change a record's signature set and not set (lit, a label, a pipe length, a crate set on something, a live catch, bait, a sawmill busy).
#   godot --headless --path . --script res://src/worldgen/tools/test_sync_record_plain.gd      Prints "Test done: N pass, N fail".

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

var passes: int = 0
var failures: int = 0
var dir: String = "user://test_sync_record_plain"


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
	var plain: Array = []
	var differ: Array = []
	var id: int = items._next_id + 1000

	for kind in items._structures:
		if not items._sync_plain_kind(str(kind)):
			continue

		plain.append(kind)
		var number: int = items.table.number_of(str((items._structures[kind] as Dictionary).get("item", kind)))
		var shapes: Array = [
			{"kind": kind, "yaw": 0.0},
			{"kind": kind, "yaw": 90.0, "lit": true, "label": "Shed", "len": 2.35, "on": 7, "live": "chicken", "bait": 1, "born": 1.0},
		]

		for shape in shapes:
			for busy in [false, true]:
				id += 1
				var it: Dictionary = {"number": number, "count": 1, "pos": Vector3(1234.37, 10.6, 4321.81), "left": 1.0e9, "struct": (shape as Dictionary).duplicate()}
				items._items[id] = it

				if busy:
					items._busy_ms[id] = 1
				else:
					items._busy_ms.erase(id)

				var fast: Array = items._sync_record(id, it)
				var full: Array = items._sync_record_full(id, it)

				if fast.size() != full.size() or str(fast) != str(full):
					differ.append([kind, shape.size(), busy, str(fast[1]), str(full[1])])

				items._items.erase(id)
				items._busy_ms.erase(id)

	print("sync record plain: %d plain kinds of %d" % [plain.size(), items._structures.size()])
	check(plain.has("path_patch") and plain.size() >= 20, "road patches and building pieces are plain (%d kinds)" % plain.size())
	check(differ.is_empty(), "the plain record equals the full record for every plain kind (%s)" % str(differ.slice(0, 5)))
	check(not items._sync_plain_kind("carcass") and not items._sync_plain_kind("tilled_bed"), "a carcass and a tilled bed are not plain")
	var fire_id: int = id + 1
	items._items[fire_id] = {"number": items.table.number_of("campfire_kit"), "count": 1, "pos": Vector3(10.0, 10.0, 10.0), "left": 1.0e9, "struct": {"kind": "path_patch", "yaw": 0.0}, "fire": {"state": 8}}
	check(str(items._sync_record(fire_id, items._items[fire_id])) == str(items._sync_record_full(fire_id, items._items[fire_id])), "a record with a fire takes the full record")
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)

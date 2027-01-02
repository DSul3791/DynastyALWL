extends SceneTree

# Town reset, slice 1 (design/TOWN_RESET_PLAN.md 4.1, 4.2): a town's new work carries its mark, so a reset can take out that town's work only.
# With the real ServerItems on flat ground (ground_ops.gd's maker byte is checked in test_ground_ops.gd):
# - town_number reads "town_<n>" and "town:town_<n>", and nothing else.
# - A road crew's digs and fills under with_town_maker carry the town's number, and ground_maker is 0 again after it; its path patches are the
#   town's (owner); the same road with no town (a player's rule, ground_maker 0) makes unowned patches and maker 0 edits.
# - The town's own road patch still keeps its fields off (crew_built_near), as before it had an owner.
# - The drop-off mark is the town's.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_reset.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const DIR := "user://test_town_reset"

var failures: int = 0
var edits: Array = []   # [centre, maker]
var items


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)
	else:
		print("ok ", what)


# A 1 m bump round x = 0, so a road digs and fills there.
func _ground(x: float, _z: float) -> float:
	return 11.0 if absf(x) < 1.0 else 10.0


func _road_patches(z: float) -> Array:
	var out: Array = []

	for id in items._items:
		var it: Dictionary = items._items[id]

		if it.has("struct") and str(it["struct"].get("kind", "")) == "path_patch" and absf((it["pos"] as Vector3).z - z) < 1.0:
			out.append(it)

	return out


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	check(ItemsScript.town_number("town_3") == 3 and ItemsScript.town_number("town:town_12") == 12, "town_number reads a town id and a snare's town owner")
	check(ItemsScript.town_number("player0001") == 0 and ItemsScript.town_number("town_") == 0 and ItemsScript.town_number("hire:town_2") == 0, "town_number is 0 for any other key")

	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = _ground
	items.dig_ground = func(at: Vector3, _r: float): edits.append([at, items.ground_maker])
	items.fill_ground = func(at: Vector3, _r: float, _soil: int): edits.append([at, items.ground_maker])
	items.setup(ItemTableScript.load_default(), DIR)

	# A town's road.
	var seg: Dictionary = {"a": Vector3(-20.0, 10.0, 0.0), "b": Vector3(20.0, 10.0, 0.0), "n": 41}

	for i in 41:
		for k in 6:
			if items.with_town_maker("town_2", func() -> bool: return items.crew_road_station(seg, i, 3)):
				break

	check(not edits.is_empty() and edits.all(func(e): return int(e[1]) == 2), "a town road's digs and fills carry its number (%d edits)" % edits.size())
	check(items.ground_maker == 0, "ground_maker is 0 again after the town's step")
	var town_patches: Array = _road_patches(0.0)
	check(not town_patches.is_empty() and town_patches.all(func(it): return str(it["struct"].get("owner", "")) == "town_2" and bool(it["struct"].get("road", false))), "a town road's patches are the town's (%d)" % town_patches.size())
	check(items.crew_built_near(Vector3(0.0, 10.0, 0.0), 3.0, "town_2"), "the town's own road still keeps its fields off")

	# The same road with no town: the player's rule, no maker, no owner.
	edits.clear()
	var free: Dictionary = {"a": Vector3(-20.0, 10.0, 40.0), "b": Vector3(20.0, 10.0, 40.0), "n": 41}

	for i in 41:
		for k in 6:
			if items.crew_road_station(free, i, 3):
				break

	check(not edits.is_empty() and edits.all(func(e): return int(e[1]) == 0), "a road with no town saves maker 0 (%d edits)" % edits.size())
	var free_patches: Array = _road_patches(40.0)
	check(not free_patches.is_empty() and free_patches.all(func(it): return not it["struct"].has("owner")), "and its patches have no owner (%d)" % free_patches.size())

	# The drop-off mark.
	if items.table.number_of("town_dropoff") > 0:
		var mark: int = items.crew_place_mark("town_dropoff", Vector3(60.0, 0.0, 60.0), 0.0, "town_2")
		check(mark >= 0 and str(items._items[mark]["struct"].get("owner", "")) == "town_2", "the drop-off mark is the town's")
	else:
		check(false, "setup: structures.json has town_dropoff")

	print("town reset: %d failures" % failures)
	quit(1 if failures > 0 else 0)

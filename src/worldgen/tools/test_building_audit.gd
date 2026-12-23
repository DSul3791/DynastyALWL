extends SceneTree

# Building and items audit fixes (22 Dec 2026): a split stack keeps its age (food, drying, maturing); a triangle foundation covers its own
# three sides, not its box (take-down and owners).
#   godot --headless --path . --script res://src/worldgen/tools/test_building_audit.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const PlacementRules := preload("res://src/shared/placement_rules.gd")
const Net := preload("res://src/stream/terrain_net.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var dir: String = "user://test_building_audit"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "buildaudit0001")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))

	# Split: the half split off keeps the stack's age.
	var meat: int = items.table.number_of("raw_meat")
	items.action(1, Net.ACT_ADMIN_GIVE, meat, 0, 10, Vector3.ZERO)
	var inv = items.inventory_of(1)
	var slot: int = inv.numbers.find(meat)
	inv.wear[slot] = 77
	items.action(1, Net.ACT_SPLIT, slot, 0, 4, Vector3.ZERO)
	var other: int = -1

	for s in inv.slot_count:
		if s != slot and inv.numbers[s] == meat:
			other = s

	check(other >= 0 and inv.counts[other] == 4 and inv.counts[slot] == 6, "the split made 6 + 4")
	check(other >= 0 and inv.wear[other] == 77, "the split-off half keeps its age (wear %d)" % (inv.wear[other] if other >= 0 else -1))

	# Triangles: a wall on this triangle's +z side is covered; the outer side of a slanted neighbour (inside the box) is not.
	var tri: Dictionary = items._structures.get("wood_triangle_foundation", {})
	check(PlacementRules.is_triangle(tri), "wood_triangle_foundation is a triangle")
	check(PlacementRules.covers(tri, Vector2(0.0, PlacementRules.inradius(tri)), 0.1), "its own +z side is covered")
	check(not PlacementRules.covers(tri, Vector2(2.0, -2.309), 0.1), "a neighbour's outer side is not covered (the box would)")

	# The caller: _stands_on reads the triangle's sides, not its box (review of #2887: test the server path, not only PlacementRules).
	var base: Dictionary = {"pos": Vector3(0.0, 10.0, 0.0), "struct": {"kind": "wood_triangle_foundation", "yaw": 0.0}}
	var wall: Dictionary = {"pos": Vector3(0.0, 10.5, PlacementRules.inradius(tri)), "struct": {"kind": "log_wall", "yaw": 0.0}}
	items._items[900001] = base
	items._items[900002] = wall
	check(items._stands_on(base, tri), "a wall on the triangle's own side stands on it")
	wall["pos"] = Vector3(2.0, 10.5, -2.309)
	check(not items._stands_on(base, tri), "a wall on a neighbour's outer side (inside the box) does not stand on it")
	items._items.erase(900001)
	items._items.erase(900002)

	# Multiplayer audit M5: a log taken onto the shoulder marks its ground area, so the ground saves with the pack (no copy on both after a crash).
	var log_n: int = items.table.number_of("log_oak")
	var log_id: int = items.drop_in_world(log_n, 2, Vector3(1.0, 10.0, 1.0))
	items._area_dirty.clear()
	items.action(1, Net.ACT_PICKUP, log_id, 0, 0, Vector3.ZERO)
	check(items.shoulder_count(1) >= 1 and not items._area_dirty.is_empty(), "a log onto the shoulder marks its area for the same save (%d on the shoulder)" % items.shoulder_count(1))

	print("building audit: %d failures" % failures)
	quit(1 if failures > 0 else 0)

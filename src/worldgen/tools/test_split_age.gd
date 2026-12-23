extends SceneTree

# Multiplayer audit (23 Dec 2026): splitting a stack keeps its age in both halves (food freshness, drying, maturing), so a split
# never makes old food fresh, and the halves join again.
#   godot --headless --path . --script res://src/worldgen/tools/test_split_age.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const DIR := "user://test_split_age"

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var s = ItemsScript.new()
	s.send_full = func(_p, _b): pass
	s.send_slots = func(_p, _b): pass
	s.send_world_items = func(_p, _a, _r): pass
	s.send_notice = func(_p, _t): pass
	s.ground_height = func(_x, _z): return 10.0
	s.setup(ItemTableScript.load_default(), DIR)
	s.peer_connected_hello(1, "splitage0001")
	s.report_position(1, Vector3(0.0, 10.0, 0.0))
	var inv = s.inventory_of(1)

	for i in inv.slot_count:
		inv.clear_slot(i)

	var meat: int = s.table.number_of("raw_meat")
	inv.numbers[0] = meat
	inv.counts[0] = 20
	inv.wear[0] = 5000
	s._split(inv, 0, 19, 1)
	var other: int = -1

	for i in range(1, inv.slot_count):
		if inv.numbers[i] == meat:
			other = i

	check(meat > 0 and other > 0 and inv.counts[other] == 19 and inv.counts[0] == 1, "19 of 20 split off")
	check(other > 0 and inv.wear[other] == 5000, "the split-off half keeps the stack's age (%d)" % (inv.wear[other] if other > 0 else -1))
	print("split age: %d failures" % failures)
	quit(1 if failures > 0 else 0)

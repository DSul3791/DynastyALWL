extends SceneTree

# A paid inn room (Dave 21 Dec 2026: "buy a room to sleep"; ServerItems rent_inn) is saved with the character: a server restart keeps it, it holds
# only at its own town, and it ends at its paid time. Before 22 Dec 2026 the rent lived only in memory and a restart lost the paid night.
#   godot --headless --path . --script res://src/worldgen/tools/test_inn_rent_kept.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const DIR := "user://test_inn_rent_kept"

var failures: int = 0
var now_s: float = 1000.0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func make_server():
	var s = ItemsScript.new()
	s.send_full = func(_p, _b): pass
	s.send_slots = func(_p, _b): pass
	s.send_world_items = func(_p, _a, _r): pass
	s.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	s.send_notice = func(_p, _t): pass
	s.ground_height = func(_x, _z): return 10.0
	s.game_seconds = func(): return now_s
	s.setup(ItemTableScript.load_default(), DIR)
	return s


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = make_server()
	items.peer_connected_hello(1, "innguest01")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	check(not items.inn_rented(1, "town_a"), "no room before paying")
	items.rent_inn(1, "town_a", now_s + 3600.0)
	check(items.inn_rented(1, "town_a") and not items.inn_rented(1, "town_b"), "a paid room holds at its own town only")
	items.save()

	items = make_server()
	items.peer_connected_hello(1, "innguest01")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	check(items.inn_rented(1, "town_a"), "the paid room is still there after a restart")
	now_s += 3601.0
	check(not items.inn_rented(1, "town_a"), "and ends at its paid time")

	print("inn rent kept: %d failures" % failures)
	quit(1 if failures > 0 else 0)

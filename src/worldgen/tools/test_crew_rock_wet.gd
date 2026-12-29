extends SceneTree

# A town worker takes no rock under more than ServerItems.CREW_ROCK_WET_M of water (Lane A 656d3011: a miner walked to a rock in the river
# and Tom called him back, again and again). A dry rock further off is taken instead.
#   godot --headless --path . --script res://src/worldgen/tools/test_crew_rock_wet.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var dir: String = "user://test_crew_rock_wet_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var m = ItemsScript.new()
	m.send_full = func(_p, _b): pass
	m.send_slots = func(_p, _b): pass
	m.send_world_items = func(_p, _a, _r): pass
	m.setup(ItemTableScript.load_default(), dir)
	m.ground_height = func(_x, _z): return 10.0
	m.game_seconds = func(): return 5000.0

	for id in m._items.keys():
		if m._items[id].has("boulder"):
			m._items.erase(id)

	for cx in range(-3, 3):
		for cz in range(-3, 3):
			m._cells_done[Vector2i(cx, cz)] = true

	var seg: Dictionary = {"a": Vector3(0.0, 10.0, 0.0), "b": Vector3(25.0, 10.0, 0.0)}
	var wet_id: int = m._next_id
	m._items[wet_id] = {"number": 0, "count": 3, "pos": Vector3(10.0, 10.0, 2.0), "left": 1.0e9, "scatter": 990101, "boulder": {"radius": 0.5, "total": 3}}
	m._items[wet_id + 1] = {"number": 0, "count": 3, "pos": Vector3(12.0, 10.0, 9.0), "left": 1.0e9, "scatter": 990102, "boulder": {"radius": 0.5, "total": 3}}
	m._next_id += 2
	check(int(m.crew_mine_find(seg, 30.0, "bronze_pickaxe").get("id", -1)) == wet_id, "no water check set: the nearest rock is taken")
	m.water_depth_at = func(p: Vector3): return 1.2 if p.z < 5.0 else 0.0
	check(int(m.crew_mine_find(seg, 30.0, "bronze_pickaxe").get("id", -1)) == wet_id + 1, "a rock under 1.2 m of water is passed over; the dry rock is taken")
	m.water_depth_at = func(p: Vector3): return 0.5 if p.z < 5.0 else 0.0
	check(int(m.crew_mine_find(seg, 30.0, "bronze_pickaxe").get("id", -1)) == wet_id, "a rock under 0.5 m of water (wading depth) is still taken")
	m.water_depth_at = func(_p: Vector3): return 1.2
	check(m.crew_mine_find(seg, 30.0, "bronze_pickaxe").is_empty(), "every rock too deep: none is found")
	print("test_crew_rock_wet: %d failures" % failures)
	quit(1 if failures > 0 else 0)

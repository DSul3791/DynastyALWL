extends SceneTree

# QA #197 (Dave 23 Dec 2026, build 13758): trees stood on the ground's first shape after the ground round them was levelled. A cut that leaves a
# standing tree's base more than dig_fell float_fall_m over the ground at its trunk now brings it down (no stump left in the air); a small gap,
# a fill and the switch at 0 leave it standing.
#   godot --headless --path . --script res://src/worldgen/tools/test_tree_float_fell.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func make(dir: String, ground: Array, standing: Dictionary):
	var w = ItemsScript.new()
	w.send_full = func(_p, _b): pass
	w.send_slots = func(_p, _b): pass
	w.send_world_items = func(_p, _a, _r): pass
	w.setup(ItemTableScript.load_default(), dir)
	# ground: [height, height within ground[2] m of the trunk at (10, 0) when ground[2] > 0]
	w.ground_height = func(x, z): return ground[1] if Vector2(x - 10.0, z).length() <= float(ground[2]) else ground[0]
	w.floor_below = func(_at): return ground[0]
	w.game_seconds = func(): return 5000.0
	w.trees_near = func(_p, _r): return [[Vector2i.ZERO, 7]] if standing.has(7) else []
	w.tree_info = func(_c, id): return {"name": "oak", "position": Vector3(10.0, 10.0, 0.0), "height": 18.0, "trunk": 0.3} if standing.has(id) else {}
	w.cut_tree = func(_c, id): standing.erase(id); return true
	return w


func _init() -> void:
	var dir: String = "user://test_tree_float_fell_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var ground: Array = [10.0, 10.0, 0.0]
	var standing: Dictionary = {7: true}
	var w = make(dir, ground, standing)
	var cut_at: Vector3 = Vector3(9.0, 10.0, 0.0)
	check(float(w._drops.get("dig_fell", {}).get("float_fall_m", 0.0)) > 0.0, "drops.json dig_fell float_fall_m is set")

	# 1. A shallow cut (the base 0.2 m over the ground) leaves the tree standing: the model sinks that far anyway.
	ground[0] = 9.8
	w.settle_loose_near(cut_at, 2.0, false)
	check(standing.has(7), "a tree 0.2 m over the cut ground stands")

	# 2. A fill never brings a tree down.
	ground[0] = 9.0
	w.settle_loose_near(cut_at, 2.0, true)
	check(standing.has(7), "a fill leaves the tree standing")

	# 3. With the switch at 0 a cut leaves it.
	var cfg: Dictionary = w._drops["dig_fell"]
	var keep: float = float(cfg["float_fall_m"])
	cfg["float_fall_m"] = 0.0
	w.settle_loose_near(cut_at, 2.0, false)
	check(standing.has(7), "float_fall_m 0 switches the check off")
	cfg["float_fall_m"] = keep

	# 3b. One shovel stroke by the trunk (only the ground within 0.5 m of it 1 m lower) leaves it standing: the ground round the roots holds it.
	ground[0] = 10.0
	ground[1] = 9.0
	ground[2] = 0.5
	w.settle_loose_near(cut_at, 2.0, false)
	check(standing.has(7), "a cut by the trunk only (the ground round it still there) leaves the tree standing")
	ground[0] = 9.0
	ground[2] = 0.0

	# 4. A sapling (under 2 m, no trunk) is not felled: the dig takes it as a plant.
	w.tree_info = func(_c, id): return {"name": "oak", "position": Vector3(10.0, 10.0, 0.0), "height": 1.5, "trunk": 0.3} if standing.has(id) else {}
	w.settle_loose_near(cut_at, 2.0, false)
	check(standing.has(7), "a sapling is never felled")
	w.tree_info = func(_c, id): return {"name": "oak", "position": Vector3(10.0, 10.0, 0.0), "height": 18.0, "trunk": 0.3} if standing.has(id) else {}

	# 5. A cut that leaves the base 1 m in the air brings it down, and no stump is left in the air once it lands.
	w.settle_loose_near(cut_at, 2.0, false)
	check(not standing.has(7), "a tree left 1 m over the cut ground falls")
	w._fall_tick(5.0)
	var stumps: int = 0

	for k in w._items:
		if w._items[k].has("tree") and int(w._items[k]["tree"]["state"]) == 4:
			stumps += 1

	check(stumps == 0, "the floating tree leaves no stump")
	print("tree float fell tests: %d failures" % failures)
	quit(1 if failures > 0 else 0)

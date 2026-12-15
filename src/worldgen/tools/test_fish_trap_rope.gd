extends SceneTree

# A fish trap on a rope (R-FISH-TRAP-ROPE, Dave 14 Dec 2026: "it has to go to deep where we cant swim so it should be lowered with a rope and
# have a float"; "make sure it keeps its rope and its float so we can pull it back up to check it"). The Quality fish trap (structures.json
# on_rope) is lowered from the surface to a bed 9 m down; it keeps its rope (struct rope_m, sent as the row's "rope" for the float) across a
# save; it is opened from the surface over it. A Good trap (no rope) is still refused that far down. Dave 14 Dec 2026: "The rope length for the
# fish trap should be Unlimited": a bed 40 m down takes it too, with 40 m of rope.
#   godot --headless --path . --script res://src/worldgen/tools/test_fish_trap_rope.gd      Prints "Test done: N pass, N fail".

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const Interact := preload("res://src/shared/interact_rules.gd")
const DIR := "user://test_fish_trap_rope"

var passes: int = 0
var failures: int = 0
var said: Array = []


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	_rules()
	_server()
	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


# Sea 9 m deep, 40 m deep from x 100.
static func _depth(x: float) -> float:
	return 40.0 if x >= 100.0 else 9.0


func _rules() -> void:
	var rope: Dictionary = {"on_rope": true}
	var body: Vector3 = Vector3(0.0, 0.4, 4.0)
	check(Interact.place_reach_point(rope, Vector3(2.0, -9.0, 4.0), body).is_equal_approx(Vector3(2.0, 0.4, 4.0)), "a trap on a rope is measured from straight over it")
	check(Interact.place_reach_point({}, Vector3(2.0, -9.0, 4.0), body).is_equal_approx(Vector3(2.0, -9.0, 4.0)), "any other piece is measured at its spot")
	check(Interact.place_reach_point(rope, Vector3(2.0, -40.0, 4.0), body).is_equal_approx(Vector3(2.0, 0.4, 4.0)), "its rope has no fixed length: 40 m down it is measured from straight over it")
	check(Interact.trap_reach_point(Vector3(2.0, -40.0, 4.0), body).is_equal_approx(Vector3(2.0, -40.0, 4.0)), "a fish trap with no rope of its own is still worked only within TRAP_ROPE_M")
	check(Interact.place_reach_m(rope, 6.0) <= 3.0 and Interact.place_reach_m({}, 6.0) == 6.0, "a trap on a rope goes out only as far as E reaches its float")


func _server() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, text): said.append(str(text))
	items.ground_height = func(x, _z): return -_depth(x)
	items.ground_now = func(x, _z): return -_depth(x)
	items.ground_material = func(_x, _z): return "sand"
	items.game_seconds = func(): return 12.0 * 3600.0
	items.rain_now = func(): return 0.0
	items.edits_near = func(_point, _radius): return []
	items.water_depth_at = func(pos: Vector3) -> float: return _depth(pos.x)
	items.water_level_at = func(_pos: Vector3) -> float: return 0.0
	items.water_near = func(_p, _r): return true
	items.setup(ItemTableScript.load_default(), DIR)
	items.free_build = true
	items.peer_connected_hello(1, "trap-rope-key-001")

	for key in ["quality_fish_trap", "good_fish_trap"]:
		items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of(key), 0, 2, Vector3.ZERO)

	var inv = items.inventory_of(1)
	var quality: int = items.table.number_of("quality_fish_trap")
	var good: int = items.table.number_of("good_fish_trap")
	items.report_position(1, Vector3(0.0, 0.4, 4.0))   # at the surface (on a deck or swimming)

	# The Good trap has no rope: the bed 9 m down is too far.
	said.clear()
	var before: int = items._next_id
	items.action(1, Net.ACT_PLACE, inv.numbers.find(good), 0, 0, Vector3(2.0, -9.0, 4.0))
	check(_made(items, before, "good_fish_trap_set") == 0, "a Good fish trap is refused 9 m down (%s)" % str(said))

	# The Quality trap goes down on its rope.
	said.clear()
	before = items._next_id
	items.action(1, Net.ACT_PLACE, inv.numbers.find(quality), 0, 0, Vector3(2.0, -9.0, 4.0))
	var trap: int = _made(items, before, "quality_fish_trap_set")
	check(trap != 0, "a Quality fish trap is lowered on its rope to the bed 9 m down (%s)" % str(said))

	if trap == 0:
		return

	check(absf(float(items._items[trap]["pos"].y) + 9.0) < 0.05, "it sits on the bed (%s)" % str(items._items[trap]["pos"]))
	check(absf(float(items._items[trap]["struct"].get("rope_m", 0.0)) - 9.0) < 0.05, "it keeps 9 m of rope up to its float (%s)" % str(items._items[trap]["struct"]))
	check(absf(float(items._struct_extra(items._items[trap]).get("rope", 0.0)) - 9.0) < 0.05, "its row tells the client where the float rides")
	check(items._chest_of(1, trap) != null, "from the surface over it, E at the float hauls it up to check")
	check(str(items._save_copy(trap)["struct"].get("state_json", "")).contains("rope_m"), "a save keeps its rope")

	# 4 m out from the bank: too far to haul up again from there, so refused.
	said.clear()
	before = items._next_id
	items.action(1, Net.ACT_PLACE, inv.numbers.find(quality), 0, 0, Vector3(4.0, -9.0, 4.0))
	check(_made(items, before, "quality_fish_trap_set") == 0 and said.has("Too far to place that."), "a trap on a rope goes no farther out than E reaches its float (%s)" % str(said))

	# 40 m down: the rope pays out as deep as the water is.
	said.clear()
	items.report_position(1, Vector3(103.0, 0.4, 4.0))
	before = items._next_id
	items.action(1, Net.ACT_PLACE, inv.numbers.find(quality), 0, 0, Vector3(105.0, -40.0, 4.0))
	var deep: int = _made(items, before, "quality_fish_trap_set")
	check(deep != 0, "a Quality fish trap goes down to a bed 40 m below (%s)" % str(said))

	if deep != 0:
		check(absf(float(items._items[deep]["struct"].get("rope_m", 0.0)) - 40.0) < 0.05, "with 40 m of rope up to its float")
		check(items._chest_of(1, deep) != null, "and E at its float 40 m over it hauls it up")


func _made(items, first: int, kind: String) -> int:
	for id in range(first, items._next_id):
		if items._items.has(id) and str(items._items[id].get("struct", {}).get("kind", "")) == kind:
			return id

	return 0

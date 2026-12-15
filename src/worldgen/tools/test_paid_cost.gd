extends SceneTree

# newWallPlan.md section 6 (PR 2, Dave 13 Dec 2026): a finished blueprint keeps what it was paid in (struct "paid_cost"), and a take-down gives that back, so a
# later change of a blueprint's cost (the Wall 2x4 costs 5/3 of the old wall) is neither a loss nor a gain.
# - a finished site writes paid_cost: each need of the blueprint with what went in;
# - taking the piece down gives exactly paid_cost back;
# - a piece with no paid_cost (built before the update) gives back the blueprint's cost_was, the old cost;
# - the column survives a save and a load (the 26th column of the structure row).
#   godot --headless --path . --script res://src/worldgen/tools/test_paid_cost.gd

const HeldTool := preload("res://src/worldgen/tools/held_tool.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")

var failures: int = 0
var items
var blueprints: Dictionary


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _server(dir: String):
	var made = ItemsScript.new()
	made.send_full = func(_p, _b): pass
	made.send_slots = func(_p, _b): pass
	made.send_world_items = func(_p, _a, _r): pass
	made.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	made.send_notice = func(_p, _t): pass
	made.ground_height = func(_x, _z): return 10.0
	made.setup(ItemTableScript.load_default(), dir)
	return made


func _have(id: String) -> int:
	return items.inventory_of(1).count_of(items.table.number_of(id))


func _give(cost: Array) -> void:
	for need in cost:
		items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of(str(need[0])), 0, int(need[1]), Vector3.ZERO)


# Sets down blueprint `bp` at `at`, pays its cost and builds it: the new piece's world id, -1 when it did not stand.
func _build(bp: String, at: Vector3) -> int:
	var next: int = items._next_id
	items.report_position(1, Vector3(at.x, 10.0, at.z + 2.0))
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(blueprints[bp]["number"]), 0, 0, at)

	if not items._items.has(next):
		return -1

	_give(blueprints[bp]["cost"])
	HeldTool.hit_site(items, next)
	return next if items._items.has(next) and not items._items[next]["struct"].has("site") else -1


# A cost as one string, "id:count" in order: the data's counts are floats and the piece's are ints.
func _key(cost: Array) -> String:
	return ",".join(cost.map(func(need): return "%s:%d" % [str(need[0]), int(need[1])]))


# The counts of the blueprint's cost materials in the pack: [[id, count], ...].
func _counts(cost: Array) -> Array:
	return cost.map(func(need): return [str(need[0]), _have(str(need[0]))])


func _gain(before: Array, cost: Array) -> bool:
	for k in cost.size():
		if _have(str(cost[k][0])) - int(before[k][1]) != int(cost[k][1]):
			return false

	return true


func _init() -> void:
	var dir: String = "user://test_paid_cost"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	blueprints = (JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json")) as Dictionary)["blueprints"]
	items = _server(dir)
	items.peer_connected_hello(1, "paidcostkey001")
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stone_hammer"), 0, 1, Vector3.ZERO)
	var row: Dictionary = blueprints["wall_section"]
	var cost: Array = row["cost"]
	var cost_was: Array = row["cost_was"]
	check(_key(cost) != _key(cost_was), "the Wall 2x4 costs more than the old wall did (%s now, %s was)" % [str(cost), str(cost_was)])

	var fresh: int = _build("wall_section", Vector3(400.0, 10.0, 400.0))
	check(fresh > 0, "a wall blueprint is paid and built")

	if fresh < 0:
		print("FAILED %d" % failures)
		quit(1)
		return

	check(_key(items._items[fresh]["struct"].get("paid_cost", [])) == _key(cost), "the finished wall keeps what was paid (%s)" % str(items._items[fresh]["struct"].get("paid_cost", "none")))

	# A save and a load keep it.
	items._dirty = true
	items.save()
	var again = _server(dir)
	var kept: Array = []

	for id in again._items:
		if again._items[id].has("struct") and str(again._items[id]["struct"]["kind"]) == "wall_section":
			kept = again._items[id]["struct"].get("paid_cost", [])

	check(_key(kept) == _key(cost), "saved and loaded again it keeps its paid cost (%s)" % str(kept))

	# Taking it down gives back what it was paid in.
	var before: Array = _counts(cost)
	items._take_down(1, items.inventory_of(1), fresh)
	check(not items._items.has(fresh) and _gain(before, cost), "taking it down gives back the paid cost")

	# A piece built before the update has no paid cost: it gives back the old cost.
	var old: int = _build("wall_section", Vector3(410.0, 10.0, 400.0))
	check(old > 0, "a second wall is built")

	if old > 0:
		items._items[old]["struct"].erase("paid_cost")
		var before_old: Array = _counts(cost_was)
		items._take_down(1, items.inventory_of(1), old)
		check(not items._items.has(old) and _gain(before_old, cost_was), "a wall with no paid cost gives back cost_was, the old wall's cost")

	# A blueprint set down and not yet built has no paid cost.
	var half: int = items._next_id
	items.report_position(1, Vector3(420.0, 10.0, 402.0))   # the last wall was 10 m back: stand by this spot
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(row["number"]), 0, 0, Vector3(420.0, 10.0, 400.0))
	check(items._items.has(half) and items._items[half]["struct"].has("site") and not items._items[half]["struct"].has("paid_cost"), "a blueprint not yet built has no paid cost")

	print("PASSED" if failures == 0 else "FAILED %d" % failures)
	quit(0 if failures == 0 else 1)

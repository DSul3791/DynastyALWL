extends SceneTree

# Blueprints build from the foundation up (Dave 12 Dec 2026, R-BUILD-BLUEPRINT-ORDER: "blue prints should be able to snap to other blueprints as if
# they were already built but they cannot be built until its base blueprint has been built"):
# - a wall blueprint snaps to a foundation blueprint's anchor, on its top, as on a built foundation;
# - a hammer hit on that wall says to build the blueprint under it first, takes nothing and leaves it a blueprint;
# - a foundation blueprint beside another foundation blueprint stands on the ground, so it builds at once;
# - once the foundation under it is built, the wall builds.
#   godot --headless --path . --script res://src/worldgen/tools/test_blueprint_order.gd

const HeldTool := preload("res://src/worldgen/tools/held_tool.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Rules := preload("res://src/shared/placement_rules.gd")
const Net := preload("res://src/stream/terrain_net.gd")

const WAIT_SAY := "Build the blueprint under it first."

var failures: int = 0
var items
var said: Array = []
var blueprints: Dictionary


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func give_cost(bp: String) -> void:
	for need in blueprints[bp]["cost"]:
		items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of(str(need[0])), 0, int(need[1]), Vector3.ZERO)


func have(id: String) -> int:
	return items.inventory_of(1).count_of(items.table.number_of(id))


# Sets down blueprint `bp` aimed at `at` (the player 2 m off it) and gives the new site's world id, -1 when none was set down.
func place(bp: String, at: Vector3, yaw: int = 0) -> int:
	said.clear()
	var next: int = items._next_id
	items.report_position(1, Vector3(at.x, 10.0, at.z + 2.0))
	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(blueprints[bp]["number"]), yaw, 0, at)
	return next if items._items.has(next) and items._items[next].has("struct") and items._items[next]["struct"].has("site") else -1


func hit(id: int) -> bool:
	said.clear()
	return HeldTool.hit_site(items, id)


func _init() -> void:
	var dir: String = "user://test_blueprint_order"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	blueprints = (JSON.parse_string(FileAccess.get_file_as_string("res://data/items/blueprints.json")) as Dictionary)["blueprints"]
	var cfg: Dictionary = Rules.load_config()
	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, t): said.append(str(t))
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "blueprintorder01")
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("stone_hammer"), 0, 1, Vector3.ZERO)

	var x: float = 400.0
	var z: float = 400.0
	var base: int = place("foundation_section", Vector3(x, 10.0, z))
	var base_def: Dictionary = cfg["structures"][str(blueprints["foundation_section"]["structure"])]
	var beside: int = place("foundation_section", Vector3(x + float(base_def.get("footprint_x", 4.0)), 10.0, z))
	check(base > 0 and beside > 0, "two foundation blueprints set down side by side (%s)" % str(said))

	var a: Array = base_def["anchors"]["wall"][0]

	for c in base_def["anchors"]["wall"]:   # the side away from the second foundation
		if float(c[0]) < float(a[0]):
			a = c

	var wall: int = place("wall_section", Vector3(x + float(a[0]) + 0.2 * signf(float(a[0])), 10.3, z + float(a[1]) + 0.2 * signf(float(a[1]))), int(a[2]))
	var top: float = 10.0 + Rules.anchor_top(base_def)
	check(wall > 0 and absf(float(items._items[wall]["pos"].y) - top) < 0.01, "a wall blueprint snaps onto the foundation blueprint's top as if it were built (%s)" % str(items._items[wall]["pos"] if wall > 0 else said))

	if base < 0 or beside < 0 or wall < 0:
		print("FAILED %d" % failures)
		quit(1)
		return

	give_cost("wall_section")
	var nails: int = have(str(blueprints["wall_section"]["cost"][0][0]))
	check(not hit(wall) and said.has(WAIT_SAY), "the wall blueprint is not built while the foundation under it is a blueprint (%s)" % str(said))
	check(have(str(blueprints["wall_section"]["cost"][0][0])) == nails and (items._site_of(items._items[wall])["have"] as Dictionary).is_empty(), "and nothing went into it")

	give_cost("foundation_section")
	give_cost("foundation_section")
	check(hit(beside), "a foundation blueprint beside a foundation blueprint stands on the ground and builds (%s)" % str(said))
	check(hit(base), "the foundation under the wall builds (%s)" % str(said))
	check(hit(wall) and not said.has(WAIT_SAY), "with its foundation built, the wall builds (%s)" % str(said))

	# A pillar blueprint hangs under a ceiling blueprint (newWallPlan.md D12) and is not built until the ceiling over it is.
	var wall_at: Vector3 = items._items[wall]["pos"]
	var inward: Vector3 = (Vector3(x, wall_at.y, z) - wall_at).normalized()
	var ceiling: int = place("floor_section", wall_at + Vector3(0.0, 4.0, 0.0) + inward * 1.0)
	var roof_at: Vector3 = (items._items[ceiling]["pos"] as Vector3) if ceiling > 0 else Vector3.ZERO
	check(ceiling > 0 and absf(roof_at.y - (wall_at.y + 4.0)) < 0.01, "a ceiling blueprint snaps onto the built wall's top, 4 m up (%s)" % str(roof_at) if ceiling > 0 else str(said))
	var post: int = place("wooden_pillar_2m", Vector3(roof_at.x + 0.1, 10.3, roof_at.z + 0.1))
	check(post > 0 and (items._items[post]["pos"] as Vector3).is_equal_approx(Vector3(roof_at.x, roof_at.y - 2.0, roof_at.z)), "a Pillar 2 m blueprint aimed at the floor hangs under the ceiling blueprint's middle (%s)" % str(items._items[post]["pos"] if post > 0 else said))
	give_cost("wooden_pillar_2m")
	check(post > 0 and not hit(post) and said.has(WAIT_SAY), "the pillar waits while the ceiling over it is a blueprint (%s)" % str(said))
	give_cost("floor_section")
	check(ceiling > 0 and hit(ceiling), "the ceiling builds on its wall")
	check(post > 0 and hit(post), "and then the pillar under it builds (%s)" % str(said))

	print("PASSED" if failures == 0 else "FAILED %d" % failures)
	quit(0 if failures == 0 else 1)

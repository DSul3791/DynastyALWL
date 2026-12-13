extends SceneTree

# Sap tapping (coordinator 13 Dec 2026, sap had no source): a Sap tap is built with the hammer against a standing birch or maple and fills its
# slot with Sap by the game hour, most in spring, up to sap_max, worked out when someone opens it (server_items.gd _sap_tap_catch_up).
#   godot --headless --path . --script res://src/worldgen/tools/test_sap_tap.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const InventoryScript := preload("res://src/shared/inventory.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var dir: String = "user://test_sap_tap"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _t): pass
	items.setup(ItemTableScript.load_default(), dir)
	var tree: Array = ["maple"]
	items.trees_near = func(_at, _r): return [[Vector2i.ZERO, 7]] if tree[0] != "" else []
	items.tree_info = func(_c, _id): return {"name": tree[0]}
	var season: Array = ["spring"]
	items.season_at = func(_p): return season[0]
	var clock: Array = [0.0]
	items.game_seconds = func(): return clock[0]
	var def: Dictionary = items._structures["sap_tap"]
	var blueprint: Dictionary = {}

	for row in items._blueprints.values():
		if str(row.get("id", "")) == "sap_tap":
			blueprint = row
	check(bool(def.get("sap_tap", false)) and def.get("on_tree", []) == ["birch", "maple"], "the Sap tap goes on a birch or maple")
	check(items.table.number_of("sap_tap") > 0 and items.table.number_of("sap") > 0, "the Sap tap and Sap are items")
	check(items._tree_beside(Vector3.ZERO, def), "a maple beside the spot takes a tap")
	tree[0] = "oak"
	check(not items._tree_beside(Vector3.ZERO, def), "an oak does not")
	tree[0] = "maple"

	var box = InventoryScript.new(items.table, 1)
	var it: Dictionary = {"pos": Vector3.ZERO, "struct": {"kind": "sap_tap", "rolled_s": 0.0}}
	var sap: int = items.table.number_of("sap")
	clock[0] = 10.0 * 3600.0
	items._sap_tap_catch_up(1, it, box)
	var spring_10h: int = box.count_of(sap)
	check(spring_10h == int(floor(10.0 * float(def["sap_per_hour"]["spring"]))), "ten spring hours drip their sap (%d)" % spring_10h)
	clock[0] = 1000.0 * 3600.0
	items._sap_tap_catch_up(1, it, box)
	check(box.count_of(sap) == int(def["sap_max"]), "a full bucket holds sap_max, no more (%d)" % box.count_of(sap))

	var box2 = InventoryScript.new(items.table, 1)
	var it2: Dictionary = {"pos": Vector3.ZERO, "struct": {"kind": "sap_tap", "rolled_s": clock[0]}}
	season[0] = "summer"
	clock[0] += 10.0 * 3600.0
	items._sap_tap_catch_up(2, it2, box2)
	check(box2.count_of(sap) < spring_10h, "summer drips less than spring (%d)" % box2.count_of(sap))
	tree[0] = ""
	season[0] = "spring"
	clock[0] += 10.0 * 3600.0
	var before: int = box2.count_of(sap)
	items._sap_tap_catch_up(2, it2, box2)
	check(box2.count_of(sap) == before, "a tap whose tree was felled drips no more")
	check(str(blueprint.get("tool", "")) == "" and str(blueprint.get("structure", "")) == "sap_tap", "it is built with the hammer, not the knife (R-BUILD-KNIFE-SMALL; %s)" % str(blueprint))

	print("test_sap_tap: ", "PASS" if failures == 0 else "%d FAILURES" % failures)
	quit(1 if failures > 0 else 0)

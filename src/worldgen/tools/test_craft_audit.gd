extends SceneTree

# Crafting audit (22 Dec 2026, /mnt/project-files/audit/crafting/FINDINGS.md) on real server state:
#   1. a smithy burns fuel that lies past its fuel slot (Charcoal put in after Coal), and counts as fuelled;
#   2. Deconstruct of a Master smithy +1 piece gives back the scaled needs it was made of;
#   3. a worn smithy taken down keeps back what its repair would cost (no free repair by rebuilding);
#   4. a sharpening job is credited when the player quits;
#   5. a craft never steps the player through a wall to a station, and loose stacks behind a wall are not craft stock.
#   godot --headless --path . --script res://src/worldgen/tools/test_craft_audit.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const SmithingRules := preload("res://src/shared/smithing_rules.gd")
const DIR := "user://test_craft_audit"
const HERE := Vector3(5.0, 10.0, 0.0)

var failures: int = 0
var items
var said: Array = []
var key: String = "craftaudit01"


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1
		print("     the server said: ", str(said.slice(maxi(said.size() - 3, 0))))


func make_server():
	var s = ItemsScript.new()
	s.send_full = func(_p, _b): pass
	s.send_slots = func(_p, _b): pass
	s.send_world_items = func(_p, _a, _r): pass
	s.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	s.send_reject = func(_p, _r): pass
	s.send_notice = func(_p, text): said.append(str(text))
	s.send_carry = func(_p, _id): pass
	s.send_chest = func(_p, _id, _b): pass
	s.send_chest_info = func(_p, _id, _k, _m): pass
	s.send_chest_lock = func(_p, _id, _l, _m, _o, _w, _a): pass
	s.send_craft_stock = func(_p, _n, _c): pass
	s.send_bulk_done = func(_p, _k, _s, _c, _i): pass
	s.ground_height = func(_x, _z): return 10.0
	s.setup(ItemTableScript.load_default(), DIR)
	s.admin_mode_on = func(_p): return false
	s.game_seconds = func(): return 1000.0 * 86400.0
	s.skill_level = func(_p, _s): return 1.0
	s.peer_connected_hello(1, key)
	s.report_position(1, HERE)
	s.vitals_of(1)["weight"] = 5000.0
	return s


func n(id: String) -> int:
	return items.table.number_of(id)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	items = make_server()
	var inv = items.inventory_of(1)

	# 1. Fuel past the fuel slot.
	var id: int = items.dev_place("blacksmithy@5.0,2.5,0,lit")
	items._items[id]["struct"]["owner"] = key
	var box = items._chests[int(items._items[id]["struct"]["uid"])]
	box.clear_slot(0)
	box.add(n("charcoal"), 3, 0, {}, 1)
	items._items[id]["struct"]["fuel_left"] = 0.5
	var def: Dictionary = items._structures[str(items._items[id]["struct"]["kind"])]
	check(items._smithy_fuelled(items._items[id], def), "Charcoal past the empty fuel slot counts as fuel")
	items._items[id]["struct"]["fuel_left"] = 0.5
	check(items._smithy_burn(id, 1.0) and box.count_of(n("charcoal")) == 2, "the smithy burns Charcoal from past its fuel slot (%d left)" % box.count_of(n("charcoal")))

	# 2. Deconstruct a +1 piece.
	for s in inv.slot_count:
		inv.clear_slot(s)

	var axe: int = n("copper_axe")
	var recipe: Dictionary = items.take_apart_recipe(axe)
	inv.add(axe, 1, 0, {"craft": 1, "temper": 0})
	var slot: int = -1

	for s in inv.slot_count:
		if inv.numbers[s] == axe:
			slot = s

	var want: Array = SmithingRules.take_apart(recipe.merged({"needs": SmithingRules.scaled_needs(recipe["needs"], SmithingRules.code(false, 1))}, true), func(num: int) -> String: return items.table.id_of(num))
	items._deconstruct(1, inv, slot)
	var all_back: bool = not want.is_empty()

	for part in want:
		all_back = all_back and inv.count_of(int(part[0])) == int(part[1])

	check(all_back and inv.count_of(axe) == 0, "a +1 Copper axe gives back its scaled needs %s" % str(want))

	# 3. A worn smithy taken down keeps back its repair.
	var cost: Array = [["iron_ingot", 10], ["stone", 20], ["log", 4]]
	var less: Array = items._less_repair(cost, [["iron_ingot", 3], ["log", 9]])
	check(str(less) == str([["iron_ingot", 7], ["stone", 20]]), "the repair owed comes off the refund, never below 0 (%s)" % str(less))

	# 5. Walls: no step through them, no stock through them.
	for wid in items._items.keys():
		if items._items[wid].has("struct"):
			items._chests.erase(int(items._items[wid]["struct"].get("uid", -1)))
		items._items.erase(wid)

	items._grid = items._grid.get_script().new()
	items.report_position(1, HERE)

	for x in [3.0, 5.0, 7.0]:
		var wall: int = items.dev_place("stone_wall@%f,4.0,0" % x)
		check(wall > 0 and items.structure_blocks(x, 4.0), "a stone wall stands at x %.0f" % x)

	var far_smithy: int = items.dev_place("blacksmithy@5.0,8.0,0,lit")
	var before_step: Vector3 = items._peer_pos[1]
	var stepped: Vector3 = items._step_to_station(1, far_smithy)
	check(stepped == Vector3.INF and items._peer_pos[1] == before_step, "no step to a smithy behind a wall (player at %s)" % str(items._peer_pos[1]))
	items.drop_in_world(n("stick"), 5, Vector3(5.0, 10.0, 7.0))
	items.drop_in_world(n("stone"), 5, Vector3(5.0, 10.0, -6.0))
	var stock: Dictionary = items._stock_of(1)
	var near_kinds: Array = []

	for row in stock.get("near", []):
		near_kinds.append(items.table.id_of(int(items._items[int(row[0])].get("number", 0))))

	check(near_kinds.has("stone") and not near_kinds.has("stick"), "loose stacks behind a wall are not stock; in the open they are (%s)" % str(near_kinds))

	# Review of #2937: a big station in the open is still stepped to, from a spot outside its footprint.
	for kind in ["saw_mill", "stone_forge"]:
		var big: int = items.dev_place("%s@-12.0,-12.0,0" % kind)
		items.report_position(1, Vector3(-12.0, 10.0, -20.0))
		var to: Vector3 = items._step_to_station(1, big) if big > 0 else Vector3.INF
		var big_def: Dictionary = items._structures.get(kind, {})
		var outside: bool = to != Vector3.INF and (absf(to.x + 12.0) > float(big_def.get("footprint_x", 0.0)) * 0.5 or absf(to.z + 12.0) > float(big_def.get("footprint_z", 0.0)) * 0.5)
		check(big > 0 and outside, "a %s in the open is stepped to, outside it (%s)" % [kind, str(to)])
		items._items.erase(big)
		items._grid = items._grid.get_script().new()

	# 4. Sharpening credited on quit.
	var job: Dictionary = {"slot": 0, "number": axe, "how": "whetstone", "applied": 5}
	items._sharpening[1] = job
	items.peer_left(1)
	check(bool(job.get("credited", false)), "a quit mid-sharpen pays the whetstone use and the practice")

	print("craft audit: %d failures" % failures)
	quit(1 if failures > 0 else 0)

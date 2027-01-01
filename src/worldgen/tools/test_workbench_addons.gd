extends SceneTree

# QA #236 (DungeonMaster: "what do vice and toolrack do? they seem to be decorative"): a Vice or Tool rack within 5 m raises a workbench a level,
# and now the game says so. The bench window shows "Level N of 3: <bench> + <add-ons>"; a recipe one level up is listed dim with the add-on that
# opens it; the aim prompt on an add-on names the bench it raises; the builder is told what a new add-on did. Plan:
# /mnt/project-files/design/WORKBENCH_ADDONS_PLAN.md.
#   godot --headless --path . --script res://src/worldgen/tools/test_workbench_addons.gd

const InventoryViewScript := preload("res://src/client/inventory_view.gd")
const InventoryScript := preload("res://src/shared/inventory.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const RecipeTableScript := preload("res://src/shared/recipe_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	_client()
	_server()
	print("workbench addons: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(1 if failures > 0 else 0)


func _client() -> void:
	var view = InventoryViewScript.new()
	view.table = ItemTableScript.load_default()
	view.inventory = InventoryScript.new(view.table)
	view.recipes = RecipeTableScript.load_default(view.table)
	view._player_position = func() -> Vector3: return Vector3.ZERO
	var kinds: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))["structures"]
	var bench_name: String = view.table.name_of(view.table.number_of(str(kinds["workbench"]["item"])))
	var vice_name: String = view.table.name_of(view.table.number_of(str(kinds["vice"]["item"])))
	var rack_name: String = view.table.name_of(view.table.number_of(str(kinds["tool_rack"]["item"])))
	view._world = {1: {"node": null, "number": 0, "count": 1, "pos": Vector3.ZERO, "state": int(kinds["workbench"]["state"]), "light": null}}
	view._station_screen = 1
	var level2: Dictionary = {"number": 2, "name": "Level two thing", "station": "workbench", "station_level": 2, "needs": [], "keeps": [], "gives": []}
	var level3: Dictionary = {"number": 3, "name": "Level three thing", "station": "workbench", "station_level": 3, "needs": [], "keeps": [], "gives": []}

	check(view.addon_kinds("workbench").size() == 2, "the workbench has two add-on kinds (Vice, Tool rack)")
	check(view.bench_level_line() == "Level 1 of 3: %s" % bench_name, "a bare bench: level 1 of 3 (%s)" % view.bench_level_line())
	check(view.station_makes(level2) and not view.station_makes(level3), "the next level's recipes show (dim); two levels up stay hidden")
	var hint: String = view.addon_hint(level2)
	check(hint.contains(vice_name) and hint.contains(rack_name) and hint.contains("5 m"), "a level 2 row names both add-ons and the reach (%s)" % hint)

	view._world[2] = {"node": null, "number": 0, "count": 1, "pos": Vector3(2.0, 0.0, 0.0), "state": int(kinds["vice"]["state"]), "light": null, "site": {}}
	view._forget_near()
	check(view.bench_level_line().begins_with("Level 1 of 3") and view.addon_hint(level2).contains(vice_name), "a Vice blueprint site raises nothing yet (the server counts no sites)")
	view._world[2].erase("site")
	view._forget_near()
	check(view.bench_level_line() == "Level 2 of 3: %s + %s" % [bench_name, vice_name], "with a Vice: level 2 (%s)" % view.bench_level_line())
	check(view.addon_hint(level2) == "", "level 2 rows are ready now: no hint")
	check(view.station_makes(level3) and view.addon_hint(level3).contains(rack_name) and not view.addon_hint(level3).contains(vice_name), "level 3 rows show now, naming only the Tool rack")
	check(view.addon_note(2).contains("level 2"), "the aim prompt on the Vice names the level it gives (%s)" % view.addon_note(2))

	view._world[3] = {"node": null, "number": 0, "count": 1, "pos": Vector3(0.0, 0.0, 3.0), "state": int(kinds["tool_rack"]["state"]), "light": null}
	view._forget_near()
	check(view.bench_level_line().begins_with("Level 3 of 3"), "with both: level 3 of 3 (%s)" % view.bench_level_line())
	view._world[3]["pos"] = Vector3(0.0, 0.0, 9.0)
	view._forget_near()
	check(view.bench_level_line().begins_with("Level 2 of 3"), "a Tool rack 9 m away adds nothing")
	check(view.addon_note(3).contains("within 5 m"), "the aim prompt on a far add-on says where to put it (%s)" % view.addon_note(3))

	view._world[4] = {"node": null, "number": 0, "count": 1, "pos": Vector3(50.0, 0.0, 0.0), "state": int(kinds["chest"]["state"]), "light": null}
	view._station_screen = 4
	check(view.bench_level_line() == "", "a chest has no level line")


func _server() -> void:
	var dir: String = "user://test_workbench_addons"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_craft_queue = func(_p, _e, _l): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	var vice_def: Dictionary = items._structures["vice"]
	var lone: int = items.dev_place("vice@40,0")
	check(lone != 0 and items.addon_placed_text(items._items[lone], vice_def).begins_with("Put the "), "an add-on with no bench in reach says where to put it (%s)" % (items.addon_placed_text(items._items[lone], vice_def) if lone != 0 else "not placed"))
	items.dev_place("workbench@0,0")
	var vice: int = items.dev_place("vice@2,0")
	var text: String = items.addon_placed_text(items._items[vice], vice_def) if vice != 0 else ""
	check(text.contains("is now level 2"), "a Vice beside the bench: it says the bench is now level 2 (%s)" % text)
	var second: int = items.dev_place("vice@0,2")
	var again: String = items.addon_placed_text(items._items[second], vice_def) if second != 0 else ""
	check(again.contains("a second one adds nothing"), "a second Vice adds nothing, and it says so (%s)" % again)

extends SceneTree

# Apples are food (Sal, 2026-10-31, Dave: crab apples must be edible): a crab apple, a wild apple and an orchard apple each raise the stomach when eaten, and the
# crab apple (small, sour) gives less than an eating apple.
#   godot --headless --path . --script res://src/worldgen/tools/test_apples_edible.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const VitalsRules := preload("res://src/shared/vitals_rules.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const CarryRules := preload("res://src/shared/carry_rules.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var dir: String = "user://test_apples_edible"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_notice = func(_p, _t): pass
	items.send_sick = func(_p, _h): pass
	items.send_thought = func(_p, _i, _t, _k): pass
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "apple-edible-01")
	items.report_position(1, Vector3(10.0, 0.0, 10.0))
	items._eat_cfg = {"none": true}
	var gains: Dictionary = {}

	for id in ["crab_apples", "wild_apples", "apple_early"]:
		items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of(id), 0, 2, Vector3.ZERO)
		check(VitalsRules.edible(id, items._vitals_cfg), "%s is food in vitals.json" % id)
		var v: Dictionary = items.vitals_of(1)
		v["fed"] = 1000.0
		v["sick"] = 0.0
		items.tried_of(1)[id] = "ok"   # known to the character: no first-hour grace, so the stomach pays
		items._last_eat.clear()
		items.action(1, Net.ACT_EAT, items.inventory_of(1).numbers.find(items.table.number_of(id)), 0, 0, Vector3.ZERO)
		gains[id] = float(v["fed"]) - 1000.0
		check(gains[id] > 0.0, "eating one %s raises the stomach (%d)" % [id, int(gains[id])])
		check(items.inventory_of(1).count_of(items.table.number_of(id)) == 1, "and uses up one %s" % id)
		check((float(v.get("sick", 0.0)) > 0.0) == (id == "crab_apples"), "raw crab apples make you sick, wild and orchard apples do not (Dave 21 Dec 2026; %s)" % id)

	# QA #30 (2 Dec 2026): wild cabbage (sea cabbage gives the Cabbage item) could not be eaten. Raw garden vegetables are food too.
	for id in ["cabbage", "carrot", "turnip", "peas", "beet"]:
		check(VitalsRules.edible(id, items._vitals_cfg), "%s can be eaten raw" % id)

	# QA #35 (2 Dec 2026, "fiddle heads and chestnuts became the same food"): every hearth roast gave Roasted forage. Each now gives its own
	# roasted food: one item per recipe, all different, each a food with a weight and a shelf life that does not make you sick, and eaten it feeds.
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/recipes.json"))
	var recipe_rows: Dictionary = {}

	if parsed is Dictionary:
		recipe_rows = (parsed as Dictionary).get("recipes", {})

	var roasts: Dictionary = {}

	for rid in ["roast_chestnuts", "roast_hazelnuts", "roast_walnuts", "roast_beechnuts", "roast_morels", "roast_bananas", "roast_fiddleheads", "roast_wild_pears"]:
		var row: Dictionary = recipe_rows.get(rid, {})
		var give_row: Array = row.get("gives", [""])
		var gives: String = str(give_row[0])
		roasts[gives] = rid
		check(gives != "roast_forage" and items.table.number_of(gives) > 0, "%s gives its own roasted food (%s)" % [rid, gives])
		check(VitalsRules.food_value(gives, items._vitals_cfg) > 0 and items._raw_hours(gives) == 0.0, "%s is food and safe to eat" % gives)
		check(items.table.shelf_units(items.table.number_of(gives)) > 0 and CarryRules.weight_of(gives, items._carry_cfg) != float(items._carry_cfg.get("default_kg", 0.1)), "%s has a shelf life and its own weight" % gives)

	check(roasts.size() == 8, "eight roasts, eight different foods (%d)" % roasts.size())
	# R-FOOD-FIRE-OR-POT (Dave 3 Dec 2026): "really very few things could be cooked straight on the fire like meat can. potatoes could"; nuts too. Fruit,
	# greens and mushrooms cook in a pan (the Griddle) or a pot (the Campfire pot), apples and pears as well ("they should be roasted in a pan of some sort").
	var fire_ok: Array = ["roast_chestnuts", "roast_hazelnuts", "roast_walnuts", "roast_beechnuts"]

	for rid in ["roast_chestnuts", "roast_hazelnuts", "roast_walnuts", "roast_beechnuts", "roast_morels", "roast_bananas", "roast_fiddleheads", "roast_wild_pears",
			"roast_wild_apples", "roast_apple_early", "roast_apple_summer", "roast_apple_autumn", "roast_apple_keeping", "roast_apple_cooking", "roast_pear_summer",
			"roast_pear_autumn", "roast_pear_winter", "cook_baked_apples", "cook_cactus_fry", "cook_crab_cakes", "cook_egg_nettle_fry", "cook_herb_omelette", "cook_banana_fritter"]:
		var cook_row: Dictionary = recipe_rows.get(rid, {})
		var station: String = str(cook_row.get("station", ""))
		var on_fire: bool = station in ["campfire", "clay_hearth"]
		check(not cook_row.is_empty() and on_fire == fire_ok.has(rid), "%s cooks at %s (nuts on the fire, the rest in a pan or pot)" % [rid, station])

	var apples: Dictionary = recipe_rows.get("roast_apple_autumn", {})
	var apple_gives: Array = apples.get("gives", [""])
	check(str(apple_gives[0]) == "wild_apples_roasted" and VitalsRules.food_value("wild_apples_roasted", items._vitals_cfg) > 0, "apples roast in a pan to Roasted apples")
	items.action(1, Net.ACT_ADMIN_GIVE, items.table.number_of("chestnuts_roasted"), 0, 2, Vector3.ZERO)
	var fed: Dictionary = items.vitals_of(1)
	fed["fed"] = 1000.0
	items._last_eat.clear()
	items.action(1, Net.ACT_EAT, items.inventory_of(1).numbers.find(items.table.number_of("chestnuts_roasted")), 0, 0, Vector3.ZERO)
	check(float(fed["fed"]) > 1000.0, "eating a roasted chestnut feeds (%d)" % int(float(fed["fed"]) - 1000.0))
	check(VitalsRules.food_value("roast_forage", items._vitals_cfg) > 0, "old Roasted forage stays edible")

	check(gains["crab_apples"] < gains["wild_apples"] and gains["wild_apples"] < gains["apple_early"], "a crab apple feeds less than a wild apple, and that less than an orchard apple (%s)" % str(gains))
	print("apples edible: %d failures" % failures)
	quit(1 if failures > 0 else 0)

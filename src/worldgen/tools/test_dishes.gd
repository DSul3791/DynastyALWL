extends SceneTree

# Campfire dishes (Radar, 2026-10-22): every dish in data/items/dishes.json is made at a lit campfire (the hearth and oven dishes at an oven) from its ingredients, not away from
# one, and feeds the stomach by its food points. Food plan N2 (31 Dec 2026): a dish feeds at most 125 % of what its ingredients fed
# (the old rule "more kinds of ingredient = more food points" went with real kcal; kinds now add nutrients, plan slice N3).
#   godot --headless --path . --script res://src/worldgen/tools/test_dishes.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const VitalsRules := preload("res://src/shared/vitals_rules.gd")
const CraftHand := preload("res://src/worldgen/tools/craft_hand.gd")   # the hand slot a craft holds its tool in (protocol 126)

var failures: int = 0
var items


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var dir: String = "user://test_dishes"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items.peer_connected_hello(1, "dishkey-0001")
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	var text: String = FileAccess.get_file_as_string("res://data/items/dishes.json")
	var dishes: Dictionary = JSON.parse_string(text)["dishes"]
	var recipes: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/recipes.json"))["recipes"]
	var vitals: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/vitals.json"))
	check(dishes.size() >= 15 and dishes.size() <= 80, "15 to 80 dishes (%d)" % dishes.size())   # was 15 to 20; the set grows with the crops and shore foods (Sal, 2026-10-31)

	# Away from a fire nothing can be cooked.
	var first: String = str(dishes.keys()[0])
	_stock(first, dishes[first])
	items._last_queue_act.clear()

	# Beside a fire that is out, the refusal says to light it (not "That needs a Campfire nearby" to a player standing at it).
	var said: Array = []
	items.send_notice = func(_p, t): said.append(str(t))
	items._next_id += 1
	var cold_id: int = items._next_id
	items._items[cold_id] = {"number": items.table.number_of("campfire"), "count": 1, "pos": Vector3(1.0, 10.0, 0.0), "left": 1.0e9, "fire": {"state": 0, "burn_left": 0.0, "covered": false, "recheck": 5.0}}
	var station: String = str(recipes["cook_" + first].get("station", ""))
	items._last_queue_act.clear()
	items.action(1, Net.ACT_CRAFT_QUEUE, int(recipes["cook_" + first]["number"]), 0, 1, CraftHand.at(items, 1, int(recipes["cook_" + first]["number"])))

	if station == "campfire_pot":
		check(said.has("That needs a campfire pot nearby") and not said.any(func(t): return str(t).begins_with("The fire is out")), "a cold fire with no pot: the pot is what is missing (%s)" % str(said))
		said.clear()
		items._next_id += 1
		var pot_id: int = items._next_id
		items._items[pot_id] = {"number": items.table.number_of("campfire_pot"), "count": 1, "pos": Vector3(1.0, 10.0, 0.0), "left": 1.0e9, "struct": {"kind": "campfire_pot", "yaw": 0.0}}
		items._refresh_pots()
		items._last_queue_act.clear()   # two presses inside the real-time gap: the second is one press
		items.action(1, Net.ACT_CRAFT_QUEUE, int(recipes["cook_" + first]["number"]), 0, 1, CraftHand.at(items, 1, int(recipes["cook_" + first]["number"])))   # a pot is all the queue asks: the dish waits on the fire
		items._station_said.clear()
		_pass(2.0)
		items._items.erase(pot_id)
		items._refresh_pots()

		if items._craft_queues.has("dishkey-0001"):
			items._craft_queues.erase("dishkey-0001")   # the waiting dish is dropped; its ingredients are given again for the cases below
			_stock(first, dishes[first])

	check(said.any(func(t): return str(t).begins_with("The fire is out")), "a pot over a cold fire: the craft says to light it (%s, station %s)" % [str(said), station])
	items._items.erase(cold_id)
	items.send_notice = func(_p, _t): pass
	items.action(1, Net.ACT_CRAFT_QUEUE, int(recipes["cook_" + first]["number"]), 0, 1, CraftHand.at(items, 1, int(recipes["cook_" + first]["number"])))
	_pass(20.0)
	check(items.count_for(1, first) == 0, "no dish without a fire")


	# A lit campfire at the origin.
	items._next_id += 1
	items._items[items._next_id] = {"number": items.table.number_of("campfire"), "count": 1, "pos": Vector3(1.0, 10.0, 0.0), "left": 1.0e9, "fire": {"state": 1, "burn_left": 5000.0, "covered": false, "recheck": 5.0}}

	# The stews and pastes are made in the campfire pot, which hangs over that fire.
	items._next_id += 1
	items._items[items._next_id] = {"number": items.table.number_of("campfire_pot"), "count": 1, "pos": Vector3(1.0, 10.0, 0.0), "left": 1.0e9, "struct": {"kind": "campfire_pot", "yaw": 0.0}}
	items._refresh_pots()

	# The bread and the roast are made at an oven (it cooks what a clay hearth and a campfire cook besides).
	items._next_id += 1
	items._items[items._next_id] = {"number": items.table.number_of("oven"), "count": 1, "pos": Vector3(0.0, 10.0, 1.0), "left": 1.0e9, "struct": {"kind": "oven", "yaw": 0.0}}

	# Smoked fish at a smoker, jerky and the dried fruit at a drying rack (item_system.md stations, the C2 batch).
	items._next_id += 1
	items._items[items._next_id] = {"number": items.table.number_of("smoker"), "count": 1, "pos": Vector3(-1.0, 10.0, 0.0), "left": 1.0e9, "struct": {"kind": "smoker", "yaw": 0.0}}
	items._next_id += 1
	items._items[items._next_id] = {"number": items.table.number_of("drying_rack"), "count": 1, "pos": Vector3(0.0, 10.0, -1.0), "left": 1.0e9, "struct": {"kind": "drying_rack", "yaw": 0.0}}
	# Jam, compote, sauerkraut, preserved damsons and apple sauce at a preserving jar (item_system.md line 239; Morgan 10 Nov).
	items._next_id += 1
	items._items[items._next_id] = {"number": items.table.number_of("preserving_jar"), "count": 1, "pos": Vector3(1.0, 10.0, 1.0), "left": 1.0e9, "struct": {"kind": "preserving_jar", "yaw": 0.0}}
	# Mission 001 phase 6 (master s3.12 [D12]): a dish with a "prepared" item is mixed or shaped at the Food preparation table first, then cooked from that.
	items._next_id += 1
	items._items[items._next_id] = {"number": items.table.number_of("food_preparation_table"), "count": 1, "pos": Vector3(-1.0, 10.0, -1.0), "left": 1.0e9, "struct": {"kind": "food_preparation_table", "yaw": 0.0}}

	# The Grill, Cooking pot and Griddle (Dave 17 Nov 2026: "We dont use things like pots pans and griddles we use cooking stations").
	for kind in ["grill", "cooking_pot", "griddle", "quern"]:   # the quern grinds Hazelnut butter (R-FOOD-REAL-DISHES)
		items._next_id += 1
		items._items[items._next_id] = {"number": items.table.number_of(kind), "count": 1, "pos": Vector3(-1.0, 10.0, 1.0), "left": 1.0e9, "struct": {"kind": kind, "yaw": 0.0}}

	for dish_id in dishes:
		var d: Dictionary = dishes[dish_id]
		_stock(dish_id, d)
		var prepared: String = str(d.get("prepared", ""))

		check(not d.has("keeps") and (recipes["cook_" + dish_id].get("keeps", []) as Array).is_empty(), "%s keeps no cookware, only its station" % dish_id)

		if prepared != "":
			var had: Array = (d["needs"] as Array).map(func(n): return items.count_for(1, str(n[0])))   # the first dish's stock from the no-fire check may still be there
			items._last_queue_act.clear()
			items.action(1, Net.ACT_CRAFT_QUEUE, int(recipes["prep_" + dish_id]["number"]), 0, 1, CraftHand.at(items, 1, int(recipes["prep_" + dish_id]["number"])))
			_pass(float(d.get("prep_s", 4)) + 4.0)
			var spent: bool = true

			for k in (d["needs"] as Array).size():
				spent = spent and items.count_for(1, str(d["needs"][k][0])) == int(had[k]) - int(d["needs"][k][1])

			check(items.count_for(1, prepared) == int(d["gives"]) and spent, "%s: the table makes %d %s from the ingredients" % [dish_id, items.count_for(1, prepared), prepared])

		items._last_queue_act.clear()
		items.action(1, Net.ACT_CRAFT_QUEUE, int(recipes["cook_" + dish_id]["number"]), 0, 1, CraftHand.at(items, 1, int(recipes["cook_" + dish_id]["number"])))
		_pass(float(d["craft_s"]) + 4.0)
		check(items.count_for(1, dish_id) == int(d["gives"]) and (prepared == "" or items.count_for(1, prepared) == 0), "%s is made at the lit fire (%d)" % [dish_id, items.count_for(1, dish_id)])

		# The other stations that cook it (also_cook): the Grill, Cooking pot or Griddle alone, `times` batches in one craft.
		for way in d.get("also_cook", []):
			var times: int = int(way.get("times", 1))
			var had: int = items.count_for(1, dish_id)

			if prepared != "":
				items.give_to(1, prepared, int(d["gives"]) * times)
			else:
				for need in d["needs"]:
					items.give_to(1, str(need[0]), int(need[1]) * times)

			items._last_queue_act.clear()
			var way_recipe: Dictionary = recipes["cook_%s_%s" % [dish_id, way["station"]]]
			items.action(1, Net.ACT_CRAFT_QUEUE, int(way_recipe["number"]), 0, 1, CraftHand.at(items, 1, int(way_recipe["number"])))
			_pass(float(way.get("craft_s", d["craft_s"])) + 4.0)
			check(items.count_for(1, dish_id) - had == int(d["gives"]) * times and (way_recipe.get("keeps", []) as Array).is_empty(), "%s is made at the %s, keeping nothing (%d)" % [dish_id, way["station"], items.count_for(1, dish_id) - had])
		var points: int = int(vitals["food"]["by_id"].get(dish_id, 0))
		check(points > 0, "%s gives food points (%d)" % [dish_id, points])
		var fed_in: int = 0
		var pieces: int = 0
		var all_known: bool = true   # every ingredient feeds, or is water or salt (flour and herbs are not eaten alone: no bound)

		for need in d["needs"]:
			var k: int = VitalsRules.food_value(str(need[0]), vitals)
			all_known = all_known and (k > 0 or ["water", "salt", "sea_salt"].has(str(need[0])))
			fed_in += k * int(need[1])
			pieces += int(need[1])

		if all_known:   # slack: 5 %, and half a kcal a piece and a serving for the whole-kcal rounding (a 1.3 kcal berry feeds 1)
			check(points * int(d["gives"]) <= ceili((float(fed_in) + 0.5 * float(pieces)) * 1.25 * 1.05) + int(d["gives"]), "%s feeds at most 125 %% of its ingredients (%d x %d from %d kcal)" % [dish_id, points, int(d["gives"]), fed_in])

		if int(d["shelf_h"]) <= 0:
			check(false, "%s has a shelf life" % dish_id)

		if dish_id != "hunters_stew":   # keep the pack from filling up as the dish set grows; the stew is eaten below
			items.inventory_of(1).remove(items.table.number_of(dish_id), items.count_for(1, dish_id))

	# Eating one fills the stomach.
	var stew: String = "hunters_stew"
	items.vitals_of(1)["fed"] = 600.0
	var before: float = float(items.vitals_of(1)["fed"])
	items._vitals_cfg["eat_pace_ms"] = 0
	items._last_eat.clear()
	items.action(1, Net.ACT_EAT, items.inventory_of(1).numbers.find(items.table.number_of(stew)), 0, 0, Vector3.ZERO)
	check(float(items.vitals_of(1)["fed"]) > before, "a stew fills the stomach")

	items._finish_writer()
	print("dishes: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _stock(dish_id: String, d: Dictionary) -> void:
	for need in d["needs"]:
		items.give_to(1, str(need[0]), int(need[1]))


func _pass(seconds: float) -> void:
	for s in range(int(seconds)):
		items.tick(1.0)

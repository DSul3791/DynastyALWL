extends SceneTree

# Mission 001 phase 6: cooking and preservation (master s3.12 [D12], s3.14 [D14, D17]; companion FOOD_PREPARATION_PRESERVATION_SERVING.md s1, s2, s5)
# through the real server, recipes and blueprints. Amounts are read from the live data, so tuning keeps the test valid.
#   1. the data: a log-and-twine Food preparation table, no food made in the pack alone, every prepared food cooks from itself only;
#   2. pre-iron Flatbread: prepared at the built table, baked at a built Clay hearth (the ingredients are spent once); cooked food starts fresh
#      (R-FOOD-COOKED-FRESH); a fish still roasts straight on the fire;
#   3. the cooking stations (Dave 17 Nov 2026: "We dont use things like pots pans and griddles we use cooking stations"): no recipe keeps cookware;
#      the built Griddle bakes the same dough and fries an omelette, the Grill grills skewers, the Cooking pot makes a big batch of stew;
#   4. the Fireplace cooking crane cooks a stew only while its fireplace burns;
#   5. Sauerkraut sealed as one batch at a built Preserving jar #830: Maturing (not eaten, not an ingredient), then Ready and eaten; stale
#      cabbage is refused; batches sealed at different times never merge until both are Ready; the age survives save and load;
#   6. batch room: a pack at its carry limit sends the batch to the player's nearby chest; a chest has no weight limit, so the batch is refused only when no slot is free, waits when the
#      room fills before it is done, and never lands on the ground; Maturing stacks in a chest or on the ground are no craft stock; Hob will not
#      buy one and an NPC order does not count or take one;
#   7. Smoked meat at a built Smoker, Dried mushrooms at a built Drying rack (outside the mushrooms group).
# Station materials, iron, charcoal, eggs and the like are given: they are gathered or made elsewhere (test_first_hour, test_iron_saw_route).
#   godot --headless --path . --script res://src/worldgen/tools/test_cooking_route.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const TradeScript := preload("res://src/stream/server_trade.gd")
const CraftHand := preload("res://src/worldgen/tools/craft_hand.gd")   # the hand slot a craft holds its tool in (protocol 126)
const HeldTool := preload("res://src/worldgen/tools/held_tool.gd")
const DryingHand := preload("res://src/worldgen/tools/drying_hand.gd")   # put food on a Drying rack, wait, take it off
const DryingRack := preload("res://src/shared/drying_rack.gd")

const HERE := Vector3(0.0, 10.0, 0.0)
const PRE_SAW := ["log", "stick", "twine", "stone", "clay"]   # master s3.12 reconciliation: the table needs no Planks or metal
const PREPARED := {"flatbread": "unbaked_flatbread", "rye_flatbread": "unbaked_rye_flatbread", "garlic_bread": "unbaked_garlic_flatbread",
	"honey_loaf": "unbaked_honey_loaf", "trail_bread": "unbaked_trail_bread", "oat_cakes": "unbaked_oatcakes", "chestnut_cakes": "unbaked_chestnut_cakes",
	"apple_pie": "unbaked_apple_pie", "fish_pie": "unbaked_fish_pie", "venison_pie": "unbaked_venison_pie", "meatballs": "uncooked_meatballs",
	"sausage": "uncooked_sausages", "meat_skewer": "uncooked_meat_skewers", "mushroom_skewer": "uncooked_mushroom_skewers",
	"crab_cakes": "uncooked_crab_cakes", "banana_fritter": "banana_fritter_batter"}

var failures: int = 0
var items
var said: Array = []


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1
		print("     the server said: ", str(said.slice(maxi(said.size() - 3, 0))) if not said.is_empty() else "nothing")


func num(id: String) -> int:
	return items.table.number_of(id)


func have(id: String) -> int:
	return items.inventory_of(1).count_of(num(id))


func recipe_number(id: String) -> int:
	for n in items.recipes.numbers():
		if str(items.recipes.recipe(int(n)).get("id", "")) == id:
			return int(n)

	return 0


func recipe(id: String) -> Dictionary:
	return items.recipes.recipe(recipe_number(id))


func give_needs(recipe_id: String, times: int = 1) -> void:
	for need in recipe(recipe_id).get("needs", []):
		items.give(1, int(need[0]), int(need[1]) * times)


func craft(id: String, times: int, seconds: int) -> void:
	items._last_queue_act.clear()
	items.action(1, Net.ACT_CRAFT_QUEUE, recipe_number(id), 0, times, CraftHand.at(items, 1, recipe_number(id)))

	for s in range(seconds):
		items.tick(1.0)

	collect()

	for k in range(items.craft_queue_of(1).size()):   # a craft still waiting would hold up every later one: cancel it (refunded), the check then fails alone
		items._last_queue_act.clear()   # the server drops a queue or cancel act within 100 ms of the last one
		items.action(1, Net.ACT_CRAFT_CANCEL, 0, 0, 0, Vector3.ZERO)


# Station products stay in the station (master s2.5, M001-T18): after a craft the player takes them out of their own station stores beside
# them through the real server path (open, Take all, close), as a player does.
func collect() -> void:
	for id in items._items.keys():
		var it: Dictionary = items._items.get(id, {})

		if it.has("struct") and items._is_station_store(it) and str(it["struct"].get("owner", "")) == items.key_of(1) and (it["pos"] as Vector3).distance_to(items.position_of(1)) <= 4.0:
			items.action(1, Net.ACT_CHEST_OPEN, id, 0, 0, Vector3.ZERO)
			items.action(1, Net.ACT_BULK, ItemsScript.BULK_TAKE_ALL, 0, 0, Vector3.ZERO)
			items.action(1, Net.ACT_CHEST_CLOSE, 0, 0, 0, Vector3.ZERO)


func blueprint_of(structure: String) -> Dictionary:
	for number in items._blueprints:
		if str(items._blueprints[number].get("structure", "")) == structure:
			return items._blueprints[number]

	return {}


func standing(structure: String) -> int:
	for id in items._items:
		if items._items[id].has("struct") and str(items._items[id]["struct"]["kind"]) == structure and not items._items[id]["struct"].has("site"):
			return int(id)

	return -1


# Builds a structure from its blueprint: the materials are put in the pack, and the pack must give exactly the cost.
func build(structure: String, at: Vector3) -> int:
	var bp: Dictionary = blueprint_of(structure)

	for need in bp.get("cost", []):
		items.give(1, num(str(need[0])), int(need[1]))

	items.action(1, Net.ACT_PLACE_BLUEPRINT, int(bp.get("number", 0)), 0, 0, at)
	HeldTool.hit_site(items, HeldTool.site_of(items, structure))   # placing only sets down a site; the hammer hit fills it from the pack (Dave 18 Nov 2026)
	var id: int = standing(structure)
	var spent: bool = bp.get("cost", []).all(func(c): return have(str(c[0])) == 0) if id >= 0 else false
	check(id >= 0 and spent, "the %s stands, built from %s" % [structure, str(bp.get("cost", []))])
	return id


func slots_of(id: String) -> Array:
	var out: Array = []
	var inv = items.inventory_of(1)

	for i in inv.slot_count:
		if inv.numbers[i] == num(id):
			out.append(i)

	return out


func eat(slot: int) -> void:
	items._last_eat.clear()
	items.vitals_of(1)["fed"] = 100.0
	items.action(1, Net.ACT_EAT, slot, 0, 0, Vector3.ZERO)


# Was `word` in one of the last few things the server said?
func told(word: String) -> bool:
	return said.slice(maxi(said.size() - 4, 0)).any(func(t): return str(t).contains(word))


func loose(id: String) -> int:
	var total: int = 0

	for wid in items._items:
		if not items._items[wid].has("struct") and int(items._items[wid].get("number", 0)) == num(id):
			total += int(items._items[wid]["count"])

	return total


func _init() -> void:
	var dir: String = "user://test_cooking_route"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_reject = func(_p, _r): pass
	items.send_notice = func(_p, text): said.append(str(text))
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), dir)
	items.admin_mode_on = func(_p): return false
	items._vitals_cfg["eat_pace_ms"] = 0
	items.peer_connected_hello(1, "cooking00001")
	items.report_position(1, HERE)
	items.vitals_of(1)["weight"] = 5000.0   # carrying is not under test until step 6

	# 1. The data.
	var table_cost: Array = blueprint_of("food_preparation_table").get("cost", []).map(func(c): return str(c[0]))
	check(not table_cost.is_empty() and table_cost.all(func(c): return c in PRE_SAW), "1a. the Food preparation table is built before the first saw and metal, of %s" % str(table_cost))

	for id in ["energy_bar", "fruit_juice"]:
		check(str(recipe(id).get("station", "")) == "food_preparation_table", "1b. %s is made at the Food preparation table, not in the pack" % id)

	for dish in PREPARED:
		var prep_id: String = "prep_" + dish
		var cook_id: String = "cook_" + dish if recipe_number("cook_" + dish) > 0 else dish
		var cook_needs: Array = recipe(cook_id).get("needs", [])
		check(str(recipe(prep_id).get("station", "")) == "food_preparation_table" and int(recipe(prep_id).get("gives", [0])[0]) == num(PREPARED[dish]), "1c. %s is prepared at the table" % PREPARED[dish])
		check(cook_needs.size() == 1 and int(cook_needs[0][0]) == num(PREPARED[dish]) and str(recipe(cook_id).get("station", "")) != "food_preparation_table", "1d. %s cooks from %s alone" % [dish, PREPARED[dish]])

	# 2. Pre-iron Flatbread.
	items.give(1, num("stone_hammer"), 1)
	items.give(1, num("stone_knife"), 1)   # the Food preparation table is a knife blueprint now (15 Nov 2026, W-9): a knife in the hand bar builds it
	give_needs("prep_flatbread")
	craft("prep_flatbread", 1, 20)
	check(have("unbaked_flatbread") == 0 and have("flour") > 0, "2a. no table: the dough is not made in the pack")
	var prep_table: int = build("food_preparation_table", HERE + Vector3(3.0, 0.0, 0.0))
	craft("prep_flatbread", 1, 20)
	var dough: int = int(recipe("prep_flatbread")["gives"][1])
	check(have("unbaked_flatbread") == dough and have("flour") == 0 and have("water") == 0, "2b. the table makes %d Unbaked flatbread from the flour and water" % have("unbaked_flatbread"))
	craft("cook_flatbread", 1, 30)
	check(have("flatbread") == 0 and have("unbaked_flatbread") == dough, "2c. no hearth, no fire: nothing bakes")
	var hearth: int = build("clay_hearth", HERE + Vector3(-3.0, 0.0, 0.0))
	craft("cook_flatbread", 1, 30)
	check(have("flatbread") == int(recipe("cook_flatbread")["gives"][1]) and have("unbaked_flatbread") == 0 and have("flour") == 0, "2d. the Clay hearth bakes %d Flatbread from the dough only (no flour charged again)" % have("flatbread"))

	# Cooked food starts fresh (R-FOOD-COOKED-FRESH, Dave 1 Dec 2026; cooking.json fresh_stations): half-spoiled dough bakes into fresh bread.
	var inv = items.inventory_of(1)
	inv.remove(num("flatbread"), have("flatbread"))
	inv.add(num("unbaked_flatbread"), dough, int(items.table.shelf_units(num("unbaked_flatbread")) * 0.5))
	craft("cook_flatbread", 1, 30)
	var bread_slot: int = slots_of("flatbread")[0] if not slots_of("flatbread").is_empty() else -1
	check(bread_slot >= 0 and items.table.freshness(num("flatbread"), inv.wear[bread_slot]) > 0.97, "2e. bread from half-fresh dough comes out fresh, aged only by the bake (%.3f)" % (items.table.freshness(num("flatbread"), inv.wear[bread_slot]) if bread_slot >= 0 else -1.0))
	inv.remove(num("flatbread"), have("flatbread"))

	items._items.erase(hearth)
	var fire_id: int = items._next_id   # _next_id is the next free world id
	items._items[fire_id] = {"number": num("campfire_kit"), "count": 1, "pos": HERE + Vector3(0.0, 0.0, -2.0), "left": 1.0e9, "fire": {"state": 1, "burn_left": 1.0e6, "covered": false, "recheck": 5.0}}
	items._next_id += 1
	give_needs("cook_herb_fish")
	craft("cook_herb_fish", 1, 30)
	check(have("herb_fish") == int(recipe("cook_herb_fish")["gives"][1]), "2i. a fish roasts straight on the campfire, no table step (companion s5 item 2)")
	inv.remove(num("herb_fish"), have("herb_fish"))

	# 3. The cooking stations: the station alone cooks; no recipe keeps a pot, pan, griddle, grate or spit (all retired).
	var keeping: Array = []

	for rn in items.recipes.numbers():   # the recipe table skips retired rows
		var row: Dictionary = items.recipes.recipe(int(rn))

		if str(row.get("category", "")) == "Food and drink" and not (row.get("keeps", []) as Array).is_empty():
			keeping.append(str(row.get("id", "")))

	check(keeping.is_empty(), "3a. no food recipe keeps cookware: %s" % str(keeping))
	check(["clay_griddle", "campfire_roasting_spit", "iron_grill_grate", "iron_frying_pan", "iron_cauldron"].all(func(id): return bool(items.table.entry(id).get("retired", false))), "3b. the five cookware items are retired")
	check(items.table.entry("copper_pot").get("capacity_ml", 0) == 0 and str(items.table.entry("copper_pot").get("kind", "")) == "material", "3b. the Copper - Pot is only the Campfire pot's part (R-FOOD-CAMPFIRE-POT-COPPER), not cookware or a water pot")
	items._items.erase(fire_id)
	var griddle: int = build("griddle", HERE + Vector3(-3.0, 0.0, 0.0))
	give_needs("prep_flatbread")
	craft("prep_flatbread", 1, 20)
	craft("cook_flatbread_griddle", 1, 30)
	check(griddle >= 0 and have("flatbread") == int(recipe("cook_flatbread_griddle")["gives"][1]) and have("unbaked_flatbread") == 0, "3c. the Griddle bakes the dough with no fire beside it and no griddle in the pack")
	inv.remove(num("flatbread"), have("flatbread"))
	give_needs("cook_herb_omelette")
	craft("cook_herb_omelette", 1, 30)
	check(have("herb_omelette") == int(recipe("cook_herb_omelette")["gives"][1]) and have("egg") == 0, "3d. an Herb omelette fries on the Griddle (fried food needs the pan, R-FOOD-FIRE-OR-POT)")
	items._items.erase(griddle)
	var grill: int = build("grill", HERE + Vector3(-3.0, 0.0, 0.0))
	give_needs("prep_meat_skewer")
	craft("prep_meat_skewer", 1, 20)
	give_needs("prep_meat_skewer")
	craft("prep_meat_skewer", 1, 20)
	craft("cook_meat_skewer_grill", 1, 30)
	check(grill >= 0 and have("meat_skewer") == int(recipe("cook_meat_skewer_grill")["gives"][1]), "3e. the Grill grills %d Meat skewers in one go" % have("meat_skewer"))
	items._items.erase(grill)
	var pot: int = build("cooking_pot", HERE + Vector3(-3.0, 0.0, 0.0))
	give_needs("cook_hunters_stew_cooking_pot")
	craft("cook_hunters_stew_cooking_pot", 1, 60)
	check(pot >= 0 and have("hunters_stew") == int(recipe("cook_hunters_stew_cooking_pot")["gives"][1]), "3f. the Cooking pot makes a big batch of %d Hunter's stew" % have("hunters_stew"))
	inv.remove(num("hunters_stew"), have("hunters_stew"))
	give_needs("cook_hunters_stew")
	craft("cook_hunters_stew", 1, 40)
	check(have("hunters_stew") == int(recipe("cook_hunters_stew")["gives"][1]), "3g. and cooks what a campfire pot cooks")
	inv.remove(num("hunters_stew"), have("hunters_stew"))
	items._items.erase(pot)
	items._items.erase(prep_table)

	# 4. The Fireplace cooking crane, away from every fire and pot: it cooks only while its fireplace burns.
	var hearth_at: Vector3 = Vector3(60.0, 10.0, 0.0)
	items.report_position(1, hearth_at)
	var fireplace: int = items._next_id   # set down as it stands (a fireplace needs a roof over it to be built; test_blueprints covers that)
	items._items[fireplace] = {"number": num("fireplace"), "count": 1, "pos": hearth_at + Vector3(0.0, 0.0, 3.0), "left": 1.0e9, "struct": {"kind": "fireplace", "yaw": 0.0}}
	items._next_id += 1
	var crane: int = build("fireplace_cooking_crane", hearth_at + Vector3(1.5, 0.0, 2.6))
	give_needs("cook_hunters_stew")
	craft("cook_hunters_stew", 1, 40)
	check(have("hunters_stew") == 0 and crane >= 0, "4a. a cold fireplace with its crane cooks nothing")
	var fp_hearth: int = items._hearth_ensure(fireplace)   # a Fireplace burns in its hearth fire, as a campfire (Dave 1 Jan 2027)
	items._fire_store(items._items[fp_hearth]["fire"]).add(num("firewood"), 20)
	items._sync_fire_from_box(1, fp_hearth)   # wood in: a laid fire (state 9), as after F
	items._light(1, inv, fp_hearth)
	items._lights_tick(0.25)
	check(ItemsScript.fire_is_lit(int(items._items[fp_hearth]["fire"]["state"])), "4b-0. the fireplace's hearth fire is lit")
	craft("cook_hunters_stew", 1, 40)
	check(have("hunters_stew") == int(recipe("cook_hunters_stew")["gives"][1]), "4b. with the fireplace burning the crane cooks the stew (campfire pot work)")
	items._put_out_fire(1, fp_hearth)
	items._lights_tick(0.25)
	check(not items.station_near(1, "campfire_pot"), "4c. the fire out, the crane stops")
	inv.remove(num("hunters_stew"), have("hunters_stew"))

	# 5. Sauerkraut sealed at a built Preserving jar #830.
	var jar_at: Vector3 = Vector3(-60.0, 10.0, 0.0)
	items.report_position(1, jar_at)
	build("preserving_jar", jar_at + Vector3(2.0, 0.0, 0.0))
	var per: int = int(recipe("cook_sauerkraut")["gives"][1])
	var batch: int = 5
	give_needs("cook_sauerkraut", batch)
	craft("cook_sauerkraut", batch, int(recipe("cook_sauerkraut")["craft_s"]) + 3)
	var kraut: Array = slots_of("sauerkraut")
	check(have("sauerkraut") == per * batch and kraut.size() == 1 and have("cabbage") == 0, "5a. one craft seals the whole batch: %d Sauerkraut in one stack (%d stacks)" % [have("sauerkraut"), kraut.size()])
	check(float(recipe("cook_sauerkraut").get("ready_age", 0.0)) > 0.0 and inv.maturing_at(kraut[0]) and inv.count_fill(num("sauerkraut"), false) == 0, "5b. the batch is Maturing and counts as no ingredient")
	eat(kraut[0])
	check(have("sauerkraut") == per * batch and told("maturing"), "5c. a Maturing stack is not eaten")
	var ready_s: float = float(recipe("cook_sauerkraut")["ready_age"]) * 3600.0 / items.GAME_RATE
	items._spoil_tick(ready_s * 0.25)
	give_needs("cook_sauerkraut", 1)
	craft("cook_sauerkraut", 1, int(recipe("cook_sauerkraut")["craft_s"]) + 3)
	kraut = slots_of("sauerkraut")
	check(kraut.size() == 2 and inv.wear[kraut[0]] != inv.wear[kraut[1]], "5d. a batch sealed later is its own stack (ages %d and %d)" % [inv.wear[kraut[0]], inv.wear[kraut[1]]] if kraut.size() == 2 else "5d. two stacks")
	var older: int = kraut[0] if inv.wear[kraut[0]] > inv.wear[kraut[1]] else kraut[1]
	var newer: int = kraut[1] if older == kraut[0] else kraut[0]
	items._spoil_tick(ready_s * 0.85)
	check(not inv.maturing_at(older) and inv.maturing_at(newer), "5e. the first batch is Ready, the second still Maturing")
	inv.move(newer, older)
	check(inv.counts[older] == per * batch or inv.counts[newer] == per * batch, "5f. a Maturing stack never joins a Ready one")
	kraut = slots_of("sauerkraut")
	older = kraut[0] if inv.wear[kraut[0]] > inv.wear[kraut[1]] else kraut[1]
	eat(older)
	check(have("sauerkraut") == per * batch + per - 1, "5g. a Ready stack is eaten")
	items._spoil_tick(ready_s * 0.3)
	kraut = slots_of("sauerkraut")
	inv.move(kraut[1], kraut[0])
	check(slots_of("sauerkraut").size() == 1 and have("sauerkraut") == per * batch + per - 1, "5h. once both are Ready they join as any food does (%d stacks)" % slots_of("sauerkraut").size())

	# Stale produce is refused, and given back as it was.
	var cabbage: int = num("cabbage")
	items.table._shelf_cache[cabbage] = 1000   # cabbage keeps for ever in the data; give it a shelf life for this check only
	inv.add(cabbage, int(recipe("cook_sauerkraut")["needs"].filter(func(c): return int(c[0]) == cabbage)[0][1]), 700)
	items.give(1, num("sea_salt"), 1)
	craft("cook_sauerkraut", 1, int(recipe("cook_sauerkraut")["craft_s"]) + 3)
	check(have("sauerkraut") == per * batch + per - 1 and have("cabbage") > 0 and told("fresh"), "5i. cabbage at 30 percent freshness is not sealed and comes back")
	items.table._shelf_cache.erase(cabbage)
	inv.remove(cabbage, have("cabbage"))
	inv.remove(num("sea_salt"), have("sea_salt"))

	# The age survives save and load.
	var age_now: int = inv.wear[slots_of("sauerkraut")[0]]
	items.save()
	items._finish_writer()
	var again = ItemsScript.new()
	again.send_full = func(_p, _b): pass
	again.send_slots = func(_p, _b): pass
	again.send_world_items = func(_p, _a, _r): pass
	again.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	again.send_reject = func(_p, _r): pass
	again.send_notice = func(_p, text): said.append(str(text))
	again.ground_height = func(_x, _z): return 10.0
	again.setup(ItemTableScript.load_default(), dir)
	again.admin_mode_on = func(_p): return false
	again.peer_connected_hello(1, "cooking00001")
	var inv2 = again.inventory_of(1)
	var at2: int = inv2.numbers.find(num("sauerkraut"))
	check(at2 >= 0 and inv2.wear[at2] == age_now and inv2.count_of(num("sauerkraut")) == per * batch + per - 1, "5j. the sealed food's age and count survive save and load")
	again._finish_writer()

	# 6. Batch room: a pack at its carry limit sends the batch to the player's chest within reach; the room caps it; never the ground.
	inv.remove(num("sauerkraut"), have("sauerkraut"))
	var chest: int = build("small_chest", jar_at + Vector3(-2.0, 0.0, 0.0))   # a Small chest: the Wicker - Chest is no longer built (Dave 21 Nov 2026)
	var box = items._chests[int(items._items[chest]["struct"]["uid"])]

	for k in range(2000):   # the pack grows (protocol 116), so only its carry limit leaves no room: pots until one Sauerkraut is too heavy
		if items._fit(1, inv, num("sauerkraut"), 1) <= 0:
			break

		inv.add(num("clay_pot"), 1)

	var cab_need: int = int(recipe("cook_sauerkraut")["needs"].filter(func(c): return int(c[0]) == cabbage)[0][1])
	var salt_need: int = int(recipe("cook_sauerkraut")["needs"].filter(func(c): return int(c[0]) == num("sea_salt"))[0][1])
	items.drop_in_world(cabbage, cab_need * batch, jar_at + Vector3(0.5, 0.0, 0.5))
	items.drop_in_world(num("sea_salt"), salt_need * batch, jar_at + Vector3(-0.5, 0.0, 0.5))
	craft("cook_sauerkraut", batch, int(recipe("cook_sauerkraut")["craft_s"]) + 3)
	check(have("sauerkraut") == 0 and box.count_of(num("sauerkraut")) == per * batch and loose("sauerkraut") == 0 and loose("cabbage") == 0, "6a. pack at its carry limit: all %d go into the chest beside the jar (chest %d, ground %d)" % [per * batch, box.count_of(num("sauerkraut")), loose("sauerkraut")])

	# Maturing stacks in the chest and on the ground are no ingredient; once the ground stack is Ready it is (the ground ages it faster than a chest).
	var kraut_n: int = num("sauerkraut")
	items.drop_in_world(kraut_n, 3, jar_at + Vector3(0.0, 0.0, 1.5))
	check(loose("sauerkraut") == 3 and items._stock_have(inv, kraut_n, items._stock_of(1)) == 0, "6b. Maturing Sauerkraut in the chest (%d) and on the ground (3) is no craft stock" % box.count_of(kraut_n))
	items._spoil_tick(ready_s * 1.1)
	check(items._stock_have(inv, kraut_n, items._stock_of(1)) == 3, "6c. the ground stack, Ready first, counts; the chest's, still Maturing, does not (%d)" % items._stock_have(inv, kraut_n, items._stock_of(1)))
	box.remove(kraut_n, box.count_of(kraut_n))

	for wid in items._items.keys():
		if not items._items[wid].has("struct") and int(items._items[wid].get("number", 0)) == kraut_n:
			items._items.erase(wid)

	# No room at all (every slot of the chest holds something else): refused, nothing taken.
	_fill_slots(box)
	items.drop_in_world(cabbage, cab_need, jar_at + Vector3(0.5, 0.0, 0.5))
	items.drop_in_world(num("sea_salt"), salt_need, jar_at + Vector3(-0.5, 0.0, 0.5))
	craft("cook_sauerkraut", 1, int(recipe("cook_sauerkraut")["craft_s"]) + 3)
	check(box.count_of(kraut_n) == 0 and loose("cabbage") == cab_need and loose("sauerkraut") == 0 and told("No room"), "6e. pack and chest full: the batch is refused and nothing is taken")

	# Room that fills while the batch is sealed: the finished batch waits, its ingredients held, until there is room again.
	_unfill_slots(box)
	items._last_queue_act.clear()
	items.action(1, Net.ACT_CRAFT_QUEUE, recipe_number("cook_sauerkraut"), 0, 1, CraftHand.at(items, 1, recipe_number("cook_sauerkraut")))
	var queued: bool = not items.craft_queue_of(1).is_empty()
	_fill_slots(box)
	items._station_said.clear()   # the wait is said at most every 8 s; this run is faster than that

	for s in range(int(recipe("cook_sauerkraut")["craft_s"]) + 3):
		items.tick(1.0)

	check(queued and not items.craft_queue_of(1).is_empty() and box.count_of(kraut_n) == 0 and loose("sauerkraut") == 0 and told("waits"), "6f. the room filled meanwhile: the batch waits, not on the ground")
	_unfill_slots(box)

	for s in range(3):
		items.tick(1.0)

	check(items.craft_queue_of(1).is_empty() and box.count_of(kraut_n) == per and loose("sauerkraut") == 0, "6g. room again: the waiting batch goes into the chest")
	inv.remove(num("clay_pot"), have("clay_pot"))

	# Hob does not buy a Maturing stack, and an NPC order neither counts nor takes one.
	inv.add(kraut_n, 2)
	var trade = TradeScript.new()
	trade.items = items
	trade.npcs = {"npcs": {"hob": {"dormant": false, "placed": true, "pos": jar_at + Vector3(0.0, 0.0, -1.0)}}}
	trade.setup(dir)
	trade.now = func(): return 1000.0
	trade.game_seconds = func(): return 0.0
	var kraut_slot: int = inv.numbers.find(kraut_n)
	check(trade.deal(1, "hob", 1, kraut_slot, 2) == "That is still maturing." and have("sauerkraut") == 2, "6h. Hob will not buy Maturing Sauerkraut")
	check(items.count_for(1, "sauerkraut", true) == 0 and not items.take_from(1, "sauerkraut", 1, true) and have("sauerkraut") == 2, "6i. an NPC order neither counts nor takes it")
	inv.remove(kraut_n, 2)

	# 7. Smoked meat and Dried mushrooms, one step each at their stations.
	var smoke_at: Vector3 = Vector3(0.0, 10.0, 60.0)
	items.report_position(1, smoke_at)
	give_needs("smoked_meat")
	craft("smoked_meat", 1, 40)
	check(have("smoked_meat") == 0, "7a. no Smoker: no smoked meat")
	var smoker: int = build("smoker", smoke_at + Vector3(2.0, 0.0, 0.0))
	craft("smoked_meat", 1, 40)
	check(have("smoked_meat") == int(recipe("smoked_meat")["gives"][1]) and have("raw_meat") == 0, "7b. the Smoker smokes raw meat and salt into Smoked meat")
	var vit: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/vitals.json"))["food"]["by_id"]
	var kg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/weights.json"))["by_id"]
	check(int(vit.get("smoked_meat", 0)) > int(vit.get("jerky", 0)) and float(kg.get("smoked_meat", 0.0)) > float(kg.get("jerky", 0.0)) and items.table.shelf_units(num("smoked_meat")) > 0, "7c. Smoked meat is a heavier joint with more food than Jerky, and it keeps")
	var rack: int = build("drying_rack", smoke_at + Vector3(-2.0, 0.0, 0.0))
	var dried_want: int = 0

	for id in ["porcini", "chanterelles", "morels", "puffball"]:   # drying rack plan (31 Dec 2026): put on the rack's store, it dries by itself
		items.give(1, num(id), DryingRack.need_of(id))
		dried_want += DryingRack.give_of(id)
		DryingHand.dry(items, 1, rack, id, DryingRack.need_of(id))

	check(have("dried_mushrooms") == dried_want and have("porcini") == 0 and have("puffball") == 0, "7d. each fresh mushroom dries on the Drying rack (%d Dried mushrooms)" % have("dried_mushrooms"))
	check(not inv.fills_of(num("mushrooms")).has(num("dried_mushrooms")) and items.table.shelf_units(num("mushrooms")) > 0 and items.table.shelf_units(num("puffball")) > 0, "7e. Dried mushrooms are outside the mushrooms group; Mushrooms and Puffball spoil")
	check(items.table.shelf_units(num("dried_mushrooms")) > items.table.shelf_units(num("porcini")), "7f. dried mushrooms keep longer than fresh")
	# The town butcher's put (server_items.crew_dry_put): the player's rules, no Scraper in hand, only on a rack.
	var fits: int = int(floor(DryingRack.max_kg() / float(kg.get("raw_meat", 0.5)) + 0.0001))
	check(items.crew_dry_put(rack, "raw_meat", fits + 6) == fits, "7g. a crew puts raw meat on the rack up to its %d kg: %d pieces" % [int(DryingRack.max_kg()), fits])
	var rack_box = items._chests[int(items._items[rack]["struct"]["uid"])]
	var clocked: bool = true

	for sl in rack_box.slot_count:
		if rack_box.numbers[sl] == num("raw_meat") and not rack_box.inst_of(sl).has("dry"):
			clocked = false

	check(clocked, "7h. the crew's raw meat gets its drying clock")
	check(items.crew_dry_put(rack, "raw_meat", 1) == 0, "7i. the full rack takes no more")
	rack_box.remove(num("raw_meat"), fits)
	check(items.crew_dry_put(rack, "hide", 1) == 0 and items.crew_dry_put(rack, "stick", 1) == 0 and items.crew_dry_put(smoker, "raw_meat", 1) == 0,
		"7j. no crew put for a hide (it wants a Scraper in hand), a stick (it does not dry), or a store that is not a rack")
	check(items.crew_dry_put(rack, "hide", 1, true) == 1 and rack_box.count_of(num("hide")) == 1, "7j2. a crew member who carries a Scraper (the town tanner) puts a hide on the rack")
	rack_box.remove(num("hide"), 1)

	# The rack on the server's spoil tick (review of #3213): rain, cover, heat, a player's put and take.
	var rack_pos: Vector3 = items._items[rack]["pos"]
	var hour_s: float = 3600.0 / items.GAME_RATE   # one game hour of real seconds
	var rate: float = float(DryingRack.data()["season_mult"].get(items._season(), 1.0))
	var clock_of := func() -> float:   # the raw meat's drying clock on the rack; -1 when none
		for sl in rack_box.slot_count:
			if rack_box.numbers[sl] == num("raw_meat") and rack_box.inst_of(sl).has("dry"):
				return float(rack_box.inst_of(sl)["dry"])
		return -1.0
	var rain_paused := func() -> bool:
		for sl in rack_box.slot_count:
			if rack_box.numbers[sl] == num("raw_meat") and rack_box.inst_of(sl).has("rain"):
				return true
		return false
	items.rain_now = func(): return 1.0
	items.cover_at = func(_p): return 0.0
	check(items.crew_dry_put(rack, "raw_meat", 2) == 2, "7k. two raw meat on the rack")
	var c0: float = clock_of.call()
	items._spoil_in = 0.0   # whole hours only: no step left over from earlier ticks
	items._spoil_tick(hour_s)
	check(is_equal_approx(clock_of.call(), c0) and rain_paused.call(), "7l. heavy rain on an open rack: the clock stops, the store shows Paused: rain (%.2f -> %.2f)" % [c0, clock_of.call()])
	items.cover_at = func(_p): return 2.0
	items._spoil_in = 0.0   # whole hours only: no step left over from earlier ticks
	items._spoil_tick(hour_s)
	var c1: float = clock_of.call()
	check(absf(c0 - c1 - rate) < 0.05 and not rain_paused.call(), "7m. under a roof the rack keeps drying in the rain (Dave 31 Dec 2026): %.2f h off" % (c0 - c1))
	var heat_id: int = items._next_id   # a lit campfire beside the rack (as in 2i)
	items._items[heat_id] = {"number": num("campfire_kit"), "count": 1, "pos": rack_pos + Vector3(1.5, 0.0, 0.0), "left": 1.0e9, "fire": {"state": 1, "burn_left": 1.0e6, "covered": false, "recheck": 5.0}}
	items._next_id += 1
	items._lit_valid = false
	items._spoil_in = 0.0   # whole hours only: no step left over from earlier ticks
	items._spoil_tick(hour_s)
	var c2: float = clock_of.call()
	check(absf(c1 - c2 - rate * float(DryingRack.data().get("heat_mult", 1.25))) < 0.05, "7n. a lit fire beside the rack speeds it up (Dave 31 Dec 2026): %.2f h off in an hour" % (c1 - c2))
	items._items.erase(heat_id)
	items._lit_valid = false
	items.rain_now = func(): return 0.0
	var meat_slot: int = -1
	for sl in rack_box.slot_count:
		if rack_box.numbers[sl] == num("raw_meat"):
			meat_slot = sl
	var had_meat: int = have("raw_meat")
	items.report_position(1, rack_pos + Vector3(1.0, 0.0, 0.0))
	items.action(1, Net.ACT_CHEST_OPEN, rack, 0, 0, Vector3.ZERO)
	items.action(1, Net.ACT_CHEST_TAKE, meat_slot, rack, 2, Vector3.ZERO)
	var stripped: bool = have("raw_meat") == had_meat + 2
	for sl in inv.slot_count:
		if inv.numbers[sl] == num("raw_meat") and (inv.inst_of(sl).has("dry") or inv.inst_of(sl).has("rain")):
			stripped = false
	check(stripped, "7o. raw meat taken off the rack loses its drying clock in the pack")
	var stone_slot: int = -1
	items.give(1, num("stone"), 1)
	for sl in inv.slot_count:
		if inv.numbers[sl] == num("stone"):
			stone_slot = sl
	items.action(1, Net.ACT_CHEST_PUT, stone_slot, rack, 1, Vector3.ZERO)
	var meat_slot2: int = -1
	items.give(1, num("raw_meat"), fits + 4)
	for sl in inv.slot_count:
		if inv.numbers[sl] == num("raw_meat"):
			meat_slot2 = sl
	items.action(1, Net.ACT_CHEST_PUT, meat_slot2, rack, inv.counts[meat_slot2], Vector3.ZERO)
	check(rack_box.count_of(num("stone")) == 0 and rack_box.count_of(num("raw_meat")) == fits and clock_of.call() > 0.0,
		"7p. a player's put: a stone is refused; raw meat goes on up to the %d kg, with its clock; the rest stays in the pack (%d on the rack)" % [int(DryingRack.max_kg()), rack_box.count_of(num("raw_meat"))])

	print("cooking route: %d failures" % failures)
	items._finish_writer()
	quit(1 if failures > 0 else 0)


# Every free slot of a store holds one of something else (item numbers from 1000, above every ingredient here), so no new stack fits.
func _fill_slots(box) -> void:
	var n: int = 1000

	for i in box.slot_count:
		if box.numbers[i] == 0:
			box.numbers[i] = n
			box.counts[i] = 1
			box.wear[i] = 0
			n += 1


func _unfill_slots(box) -> void:
	for i in box.slot_count:
		if box.numbers[i] >= 1000:
			box.clear_slot(i)

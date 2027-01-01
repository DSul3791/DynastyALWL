extends SceneTree

# The Drying rack (design/DRYING_RACK_PLAN.md v1.1; Dave 31 Dec 2026): a store by weight, no menu; what is put in dries by itself and stays.
# Rules in src/shared/drying_rack.gd (data/items/drying.json); the server hooks call them (put, take, the spoil tick).
#   godot --headless --path . --script res://src/worldgen/tools/test_drying_rack.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const InventoryScript := preload("res://src/shared/inventory.gd")
const Dry := preload("res://src/shared/drying_rack.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var table = ItemTableScript.load_default()
	var carry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/weights.json"))
	var structures: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/structures.json"))
	var vitals: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/vitals.json"))
	var n: Callable = func(id: String) -> int: return table.number_of(id)
	var data: Dictionary = Dry.data()

	# The data: every row's raw and dried items exist; the rack's takes list is the rows; no row makes kcal (food plan N2).
	var rack: Dictionary = structures["structures"]["drying_rack"] if structures.has("structures") else structures["drying_rack"]
	check(bool(rack.get("drying", false)) and bool(rack.get("one_store", false)) and (rack.get("takes", []) as Array) == (data["rows"] as Dictionary).keys(), "the rack is a drying store; it takes exactly the drying.json rows")
	var missing: Array = []

	for key in data["rows"]:
		if n.call(str(key)) == 0 or n.call(str(data["rows"][key]["into"])) == 0:
			missing.append(key)

	check(missing.is_empty(), "every row's raw item (or group) and dried item exist (missing: %s)" % str(missing))
	var food: Dictionary = vitals["food"]["by_id"]
	var gains: Array = []

	for key in data["rows"]:
		var members: Array = Array(table.group_members(n.call(str(key)))) if table.group_members(n.call(str(key))).size() > 0 else [n.call(str(key))]

		for m in members:
			var id: String = table.id_of(int(m))
			var into: String = str(data["rows"][key]["into"])

			if id != into and not Dry.row_of(table, int(m)).is_empty() and int(food.get(into, 0)) * Dry.give_of(id) > ceili(float(food.get(id, 0)) * Dry.need_of(id) * 1.05) + 1 and food.has(id):
				gains.append("%s x%d -> %s x%d" % [id, Dry.need_of(id), into, Dry.give_of(id)])

	check(gains.is_empty(), "no rack row makes kcal (%s)" % str(gains))
	check(Dry.row_of(table, n.call("mushrooms")).is_empty() and Dry.row_of(table, n.call("berries")).is_empty() and Dry.row_of(table, n.call("herbs")).is_empty() and not Dry.row_of(table, n.call("porcini")).is_empty() and not Dry.row_of(table, n.call("blueberries")).is_empty(),
		"a group's own item (the shop's Mushrooms, Berries) does not dry; its members do (no buy-dry-sell loop)")

	# Rain and cover (Dave 31 Dec 2026: under cover it keeps drying): a roof (2) or a tree's crown (1) keeps the clock going in rain.
	check(Dry.rain_blocks(0.8, 0.2, 0.0) and not Dry.rain_blocks(0.8, 0.2, 2.0) and not Dry.rain_blocks(0.8, 0.2, 1.0) and not Dry.rain_blocks(0.1, 0.2, 0.0), "rain stops an open rack; under a roof or a tree it keeps drying; light drizzle does not stop it")

	# Heat (Dave 31 Dec 2026: near a fireplace, campfire or any heat source a small speed boost).
	check(Dry.near_heat(Vector3(2.0, 0.0, 0.0), [[Vector3.ZERO, 4.0]]) and not Dry.near_heat(Vector3(6.0, 0.0, 0.0), [[Vector3.ZERO, 4.0]]) and not Dry.near_heat(Vector3.ZERO, []), "a heat source in reach counts; one out of reach does not")
	var hot = InventoryScript.new(table, 20)
	hot.add(n.call("raw_meat"), 1, 0, Dry.start_inst(table, n.call("raw_meat"), {}))
	Dry.step(hot, table, 8.0, "spring", false, 0, true)
	check(is_equal_approx(float(hot.inst_of(0)["dry"]), 24.0 - 8.0 * float(data.get("heat_mult", 1.25))) and float(data.get("heat_mult", 1.0)) > 1.0, "near heat the clock runs %.2f x" % float(data.get("heat_mult", 1.0)))

	# Put rules.
	check(Dry.refusal(table, n.call("stone"), 0) == "That does not dry." and Dry.refusal(table, n.call("raw_meat"), 0) == "", "stone does not dry; raw meat does")
	check(Dry.refusal(table, n.call("hide"), 0).contains("scraper") and Dry.refusal(table, n.call("hide"), 1) == "", "a hide needs a Scraper in the pack")
	check(not Dry.row_of(table, n.call("blueberries")).is_empty() and str(Dry.row_of(table, n.call("thyme"))["into"]) == "dried_herbs", "group rows: blueberries (berries) and thyme (herbs) dry")
	check(Dry.row_of(table, n.call("dried_herbs")).is_empty(), "dried herbs (in the herbs group) do not dry again")
	var box = InventoryScript.new(table, 20)
	box.grows = true
	var meat_kg: float = float(carry["by_id"]["raw_meat"])
	check(Dry.room(box, table, carry, n.call("raw_meat"), 100) == int(floor(Dry.max_kg() / meat_kg + 0.0001)), "an empty rack takes 12 kg of raw meat (%d)" % Dry.room(box, table, carry, n.call("raw_meat"), 100))
	var bneed: int = Dry.need_of("blueberries")
	check(bneed > 1 and Dry.room(box, table, carry, n.call("blueberries"), bneed - 1) == 0 and Dry.full_line(table, n.call("blueberries"), bneed - 1).begins_with("One batch takes"), "blueberries go on in whole batches of %d" % bneed)
	check(Dry.room(box, table, carry, n.call("blueberries"), bneed * 3 + 1) == bneed * 3, "a put of 3 batches and 1 more takes 3 batches")

	# Drying: 6 raw meat (fresh), 1 cod.
	box.add(n.call("raw_meat"), 6, 0, Dry.start_inst(table, n.call("raw_meat"), {}))
	box.add(n.call("cod"), 1, 0, Dry.start_inst(table, n.call("cod"), {}))
	check(Dry.status(box.inst_of(0)) == "Drying: 24 h left", "a put stack shows its clock (%s)" % Dry.status(box.inst_of(0)))
	var saved = InventoryScript.new(table, 20)
	saved.from_json_array(JSON.parse_string(JSON.stringify(box.to_json_array())))
	var wire = InventoryScript.new(table, 20)
	wire.from_bytes(box.to_bytes())
	check(float(saved.inst_of(0).get("dry", 0.0)) == 24.0 and float(wire.inst_of(0).get("dry", 0.0)) == 24.0, "the clock survives a save and the wire")
	check(Dry.room(box, table, carry, n.call("raw_meat"), 100) < int(floor(Dry.max_kg() / meat_kg)), "the meat on it takes room")
	Dry.step(box, table, 10.0, "spring", true, 0)
	check(float(box.inst_of(0)["dry"]) == 24.0 and Dry.status(box.inst_of(0)) == "Paused: rain", "rain on an open rack stops the clock")
	var wet = InventoryScript.new(table, 20)
	wet.from_json_array(JSON.parse_string(JSON.stringify(box.to_json_array())))
	check(Dry.status(wet.inst_of(0)) == "Paused: rain", "the rain pause survives a save")
	Dry.step(box, table, 12.0, "summer", false, 0)
	check(is_equal_approx(float(box.inst_of(0)["dry"]), 6.0) and Dry.status(box.inst_of(0)) == "Drying: 6 h left", "summer dries 1.5 x as fast (12 h -> 18 h)")
	Dry.step(box, table, 6.0, "spring", false, 0)
	check(box.count_of(n.call("jerky")) == 6 * Dry.give_of("raw_meat") and box.count_of(n.call("raw_meat")) == 0, "done: 6 raw meat are jerky, and stay on the rack")
	var j: int = -1

	for s in box.slot_count:
		if box.numbers[s] == n.call("jerky"):
			j = s

	check(j >= 0 and not box.inst_of(j).has("dry") and box.wear[j] == 0, "the jerky is plain and fresh (fresh meat in)")
	Dry.step(box, table, 12.0, "spring", false, 0)
	check(box.count_of(n.call("dried_fish")) == Dry.give_of("cod") and Dry.give_of("cod") >= 2, "the cod dries into %d dried fish (36 h)" % Dry.give_of("cod"))

	# A part batch (some taken off early) stays raw with no clock when the rest dries.
	var box3 = InventoryScript.new(table, 20)
	var bn: int = Dry.need_of("blueberries")
	box3.add(n.call("blueberries"), bn * 2 + 1, 0, Dry.start_inst(table, n.call("blueberries"), {}))
	Dry.step(box3, table, 30.0, "spring", false, 0)
	check(box3.count_of(n.call("dried_berries")) == 2 * Dry.give_of("blueberries") and box3.count_of(n.call("blueberries")) == 1, "2 batches dry; the 1 left over stays raw")

	# Freshness carries: meat at half its life gives jerky at half its life.
	var box2 = InventoryScript.new(table, 20)
	var half: int = int(table.shelf_units(n.call("raw_meat")) / 2.0)
	box2.add(n.call("raw_meat"), 1, half, Dry.start_inst(table, n.call("raw_meat"), {}))
	Dry.step(box2, table, 30.0, "spring", false, 0)
	var jw: int = box2.wear[0] if box2.numbers[0] == n.call("jerky") else -1
	check(absf(table.freshness(n.call("jerky"), jw) - 0.5) < 0.02, "half-spoilt meat gives half-fresh jerky (no fresh food from old)")

	# Damp: dried food on an open rack in rain ages faster.
	var w0: int = box.wear[j]
	Dry.step(box, table, 1.0, "spring", true, 7)
	check(box.wear[j] == w0 + 7, "dried food out in the rain gets damp (ages)")

	print("drying rack: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)

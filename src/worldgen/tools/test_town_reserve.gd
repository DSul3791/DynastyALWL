extends SceneTree

# The town's food reserve (food plan F3; src/stream/town_reserve.gd): reserve foods by shelf life and kcal, the target, the keeper's fill out
# of the larder's kcal over its keep, the crate limit and the over-full log, rotation at half the shelf life, the town's buy gap in
# buy_seasons, the notice lines. Real vitals.json and spoilage.json; a fake town and item server.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_reserve.gd

const R := preload("res://src/stream/town_reserve.gd")
const TownFood := preload("res://src/stream/town_food.gd")
const DAY := 86400.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeTable:
	const IDS := {1: "blueberries", 2: "potato", 3: "smoked_meat", 4: "turnip"}

	func number_of(id: String) -> int:
		for n in IDS:
			if IDS[n] == id:
				return n

		return 0


class FakeItems:
	@warning_ignore("unused_private_class_variable")
	var _vitals_cfg: Dictionary = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()
	var table := FakeTable.new()
	var stores: Dictionary = {}   # crate id -> {item: n}
	var season: String = "summer"

	func crew_store_count(id: int, item: String) -> int:
		return int(stores[id].get(item, 0)) if stores.has(id) else -1

	func crew_store_add(id: int, item: String, n: int) -> int:
		stores[id][item] = crew_store_count(id, item) + n
		return n

	func crew_store_take(id: int, item: String, n: int) -> int:
		var got: int = mini(crew_store_count(id, item), n)
		stores[id][item] = crew_store_count(id, item) - got
		return got

	func _season_of(_at: Vector3) -> String:
		return season


class FakeTown:
	var cfg: Dictionary = {}
	var items := FakeItems.new()
	var clock: float = 100.0 * 86400.0
	var crate_ids: Array = [11, 12, 13]
	var logs: Array = []
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false

	func _now() -> float:
		return clock

	func _larder_foods() -> Array:
		return (cfg["forage"]["foods"] as Array) + (cfg["reserve"]["foods"] as Array)   # as ServerTown: the reserve's foods are larder foods

	func _crate_ids(_t: Dictionary, _bp: int) -> Array:
		return crate_ids

	func _camp_has(_t: Dictionary, _item: String) -> int:
		return 0

	func _yard_count(t: Dictionary, item: String) -> int:
		return int(t["yard"].get(item, 0))

	func _yard_take(t: Dictionary, item: String, n: int) -> int:
		var got: int = mini(_yard_count(t, item), n)
		t["yard"][item] = _yard_count(t, item) - got
		return got

	func _yard_goods(t: Dictionary, kind: String, n: int) -> void:
		var item: String = str(FakeTable.IDS.get(int(kind), kind))
		t["yard"][item] = _yard_count(t, item) + n

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)


func _init() -> void:
	preload("res://src/stream/town_food.gd")._vitals = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()   # food plan N2: town logic runs on pinned food kcal (town_food_pin.gd)
	var town := FakeTown.new()
	town.cfg = {"forage": {"foods": ["blueberries"], "meal_items": 4, "full_days": 10}, "food": {"ration_kcal": 1200, "rations_day": 2},
		"reserve": {"crates": 2, "min_days": 60, "days": 30, "buy_seasons": ["summer", "autumn"], "list_most": 5, "foods": ["blueberries", "potato", "smoked_meat"]}, "works": {"warehouse": {"crate_bp": 234}}}
	for id in [11, 12, 13, 14]:
		town.items.stores[id] = {}
	var t: Dictionary = {"id": "t1", "staff": ["a"], "works": [], "yard": {"potato": 300, "smoked_meat": 50}, "crates": {"blueberries": 11.0}}   # a saved id loads as a float
	var moved: Array = []

	# 1. The foods: potato (no shelf: never spoils) and smoked meat (480 h x 4 = 80 days); blueberries keep 6 days.
	check(R.foods(town) == ["potato", "smoked_meat"], "reserve foods: potato and smoked meat, not blueberries (%s)" % str(R.foods(town)))
	check(R.target_kcal(town, t) == 72000, "target: 1 staff x 2,400 kcal x 30 days")

	# 2. No warehouse: nothing moves, no notice line.
	check(R.keep(town, t, 1000, moved) == 0 and R.lines(town, t).is_empty(), "no warehouse: no reserve")

	# 3. The warehouse: larder 84,500 kcal, keep 24,000 (4 x 1 x 10 x 600): 60,500 over it. Potato 300 (34,500), then 26 smoked meat.
	t["works"] = ["warehouse"]
	var used: int = R.keep(town, t, 1000, moved)
	check(used == 326 and int(t["reserve"]["crates"]["potato"]) == 12 and int(t["reserve"]["crates"]["smoked_meat"]) == 13, "300 potatoes in crate 12, 26 smoked meat in 13; crate 11 is the larder's (%s)" % str(t["reserve"]))
	check(R.kcal(town, t) == 60500 and int(t["yard"]["smoked_meat"]) == 24 and TownFood.larder_kcal(town, t) == 24000, "reserve 60,500 kcal; the larder keeps its 24,000")
	check(R.ids(t).size() == 2 and moved.size() == 2, "two reserve crates; the keeper's log lines (%s)" % str(moved))

	# 4. Crates: at most 2 at stage 0. A third food (turnip, 55 kcal) finds no crate: the over-full log, once.
	town.cfg["reserve"]["foods"] = ["blueberries", "potato", "smoked_meat", "turnip"]
	t["yard"]["turnip"] = 1000
	R.keep(town, t, 1000, moved)
	check(int(town.items.stores[13]["smoked_meat"]) == 37 and not (t["reserve"]["crates"] as Dictionary).has("turnip") and bool(t["reserve"].get("full", false)), "11 more smoked meat (gap 11,500); no crate for turnip")
	R.keep(town, t, 1000, moved)
	check(town.logs.size() == 1 and str(town.logs[0]).contains("another warehouse"), "the over-full log once (%s)" % str(town.logs))
	t["stage"] = 1
	town.crate_ids = [11, 12, 13, 14]
	R.keep(town, t, 1000, moved)
	check(int(t["reserve"]["crates"].get("turnip", -1)) == 14 and int(town.items.stores[14]["turnip"]) == 9 and not t["reserve"].has("full"), "stage 1: a third crate; 9 turnips fill the last 500 kcal")

	# 5. Rotation in the keeper's hour: smoked meat at half its shelf (960 h = 40 days) goes back to the larder and is not put back the same
	# hour; potatoes never spoil and stay. The emptied crate is freed.
	town.clock += 40.0 * DAY + 1.0
	t["yard"]["turnip"] = 0
	moved.clear()
	R.keep(town, t, 1000, moved)
	check(int(town.items.stores[13]["smoked_meat"]) == 0 and int(t["yard"]["smoked_meat"]) == 13 + 37 and int(town.items.stores[12]["potato"]) == 300, "40 days on: 37 smoked meat to the larder, not refilled; potatoes stay (%s)" % str(moved))
	check(not (t["reserve"]["lots"] as Dictionary).has("smoked_meat") and not (t["reserve"]["crates"] as Dictionary).has("smoked_meat"), "the smoked meat lots are gone; crate 13 is free")
	town.clock += 2.0 * DAY
	R.keep(town, t, 1000, moved)
	check(int(t["yard"]["smoked_meat"]) == 50, "2 days on: still held back (back_days 3)")
	var keep_t: Dictionary = t.duplicate(true)   # a copy: the steps below read the reserve as it is now
	town.clock += 1.0 * DAY + 1.0
	var store13: Dictionary = (town.items.stores[13] as Dictionary).duplicate()
	R.keep(town, keep_t, 1000, moved)
	check(int(keep_t["yard"]["smoked_meat"]) == 24 and not keep_t["reserve"].get("back", {}).has("smoked_meat"), "3 days on: the hold ends; 26 smoked meat (the surplus) go back in (%s)" % str(keep_t["yard"]))
	town.items.stores[13] = store13   # crate 13 back as it was for t

	# 6. The buy gap: the larder's 26,000 surplus waits for the reserve: 72,000 - 34,995 - 26,000 = 11,005 kcal: 12 smoked meat.
	# An empty yard: 37,005 kcal, 38 smoked meat; blueberries none. At stage 0 (2 crates, both used) only a food with a crate.
	check(R.buy_gap(town, t, "smoked_meat") == 12, "summer: the waiting surplus counts: 12 smoked meat (%d)" % R.buy_gap(town, t, "smoked_meat"))
	t["yard"] = {}
	check(R.buy_gap(town, t, "smoked_meat") == 38 and R.buy_gap(town, t, "blueberries") == 0, "summer, empty yard: 38 smoked meat, no blueberries")
	t["stage"] = 0
	check(R.buy_gap(town, t, "smoked_meat") == 0 and R.buy_gap(town, t, "potato") == 322, "no crate free: no smoked meat; potato has its crate: 322")
	t["stage"] = 1
	town.items.season = "winter"
	check(R.buy_gap(town, t, "smoked_meat") == 0, "winter: no reserve buy")

	# 7. The notice: 34,995 of 72,000 = 48%; the buy list only in buy_seasons.
	check(R.lines(town, t) == ["Reserve 48% full."], "winter notice: %s" % str(R.lines(town, t)))
	town.items.season = "autumn"
	var lines: Array = R.lines(town, t)
	check(lines.size() == 2 and str(lines[1]) == "The reserve wants: potato, smoked meat, turnip.", "autumn notice: %s" % str(lines))

	print("test_town_reserve: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)

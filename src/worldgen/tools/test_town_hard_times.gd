extends SceneTree

# Hard times (food plan F8a; src/stream/town_hard_times.gd): the food level by larder days; at yellow the reserve gives one eaters' day a
# day to the larder; at red it refills the larder to yellow_days and the temple pantry gives a day (the soup line); "Food is short." on the
# notice at red and black; black when the larder and the reserve are empty.
# Real town.json and vitals.json; a fake town, yard and reserve crate.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_hard_times.gd

const HT := preload("res://src/stream/town_hard_times.gd")
const TownReserve := preload("res://src/stream/town_reserve.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeTable:
	func number_of(item: String) -> String:
		return item


class FakeItems:
	@warning_ignore("unused_private_class_variable")
	var _vitals_cfg: Dictionary = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()
	var table := FakeTable.new()
	var stores: Dictionary = {}

	func crew_store_count(id: int, item: String) -> int:
		return int(stores[id].get(item, 0)) if stores.has(id) else -1

	func crew_store_take(id: int, item: String, n: int) -> int:
		var got: int = mini(crew_store_count(id, item), n)
		stores[id][item] = crew_store_count(id, item) - got
		return got


class FakeTown:
	var cfg: Dictionary = {}
	var items := FakeItems.new()
	var yard: Dictionary = {}
	var logs: Array = []
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false

	func _larder_foods() -> Array:
		return ["flatbread", "smoked_fish"]

	func _camp_has(_t: Dictionary, _item: String) -> int:
		return 0

	func _yard_count(_t: Dictionary, item: String) -> int:
		return int(yard.get(item, 0))

	func _yard_goods(_t: Dictionary, kind: String, n: int) -> void:
		yard[kind] = int(yard.get(kind, 0)) + n

	func _now() -> float:
		return 0.0

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)


func _init() -> void:
	preload("res://src/stream/town_food.gd")._vitals = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()   # food plan N2: town logic runs on pinned food kcal (town_food_pin.gd)
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town.json"))
	var town := FakeTown.new()
	town.cfg = cfg
	var t: Dictionary = {"id": "tt", "staff": ["a", "b"], "people": {"k1": {}}, "works": [],
		"reserve": {"crates": {"smoked_fish": 80}, "lots": {"smoked_fish": [[0.0, 100]]}}, "temple_pantry": {"lots": [["flatbread", 20, 100]]}}
	town.items.stores[80] = {"smoked_fish": 100}
	check(HT.eaters_kcal(town, t) == 6000, "the eaters' day: 2 staff days (2,400) and a child's ration (1,200) = 6,000 kcal")

	town.yard = {"flatbread": 150}
	check(HT.level(town, t) == "green", "150 flatbread (63,000 kcal) is 10.5 days: green")
	HT.day(town, t)
	check(int(town.items.stores[80]["smoked_fish"]) == 100 and town.logs.is_empty(), "green: the reserve stays shut, no log")

	town.yard = {"flatbread": 100}
	check(HT.level(town, t) == "yellow", "100 flatbread is 7 days: yellow")
	HT.day(town, t)
	check(int(town.yard.get("smoked_fish", 0)) == 9 and int(town.items.stores[80]["smoked_fish"]) == 91 and int(t["reserve"]["lots"]["smoked_fish"][0][1]) == 91,
		"yellow: the reserve gives one eaters' day: 9 smoked fish (6,300 kcal) to the larder, the oldest lot first")
	check(str(t.get("food_level", "")) == "yellow" and str(town.logs.back()).begins_with("Food level: yellow"), "the change goes in the log (%s)" % str(town.logs))

	town.yard = {"flatbread": 10}
	check(HT.level(town, t) == "red", "10 flatbread is 0.7 days: red")
	check(not TownReserve.lines(town, t).any(func(l): return str(l).begins_with("Food is short")), "a yellow day: no Food is short. on the notice")
	HT.day(town, t)
	check(int(town.yard.get("smoked_fish", 0)) == 80 and int(town.items.stores[80]["smoked_fish"]) == 11,
		"red: the reserve refills the larder to 10 days: 80 smoked fish (55,800 kcal lacked) (%s)" % str(town.yard))
	check(int(town.yard.get("flatbread", 0)) == 25 and (t["temple_pantry"]["lots"] as Array).size() == 1 and int(t["temple_pantry"]["lots"][0][1]) == 5,
		"the soup line: 15 flatbread (a day, 6,300 kcal) from the temple pantry to the larder")
	check(str(t["food_level"]) == "green" and str(TownReserve.lines(town, t)[0]).begins_with("Food is short"), "after the help: green again; the notice keeps Food is short. for the day")
	check(TownReserve.lines(town, t).has("Food is short today. With the town's help the larder holds %.1f days of food." % float(t["food_days"])) and float(t["food_days"]) >= 10.0 and not TownReserve.lines(town, t).has("Food is short."),
		"a helped short day: one line, the days after the help (%s)" % str(TownReserve.lines(town, t)))
	t["food_book"]["days"] = 3   # three pay days (TownGoodwill.roll_book, called by TownTrades.ledger_day, not by HT.day)
	var said_want: String = " Food green: larder %d kcal (%.1f days), reserve 7700 kcal (%d%%), pantry %d kcal. Last 3 days: alms in 0 copper, pantry in 0 kcal, out 6300 kcal; market sales (copper): none." % [HT.TownFood.larder_kcal(town, t), float(t["food_days"]),
		floori(770000.0 / float(TownReserve.target_kcal(town, t))), HT.TownGoodwill.pantry_kcal(town, t)]
	HT.TownGoodwill.book(t, "sold", 30, "Bran")
	HT.TownGoodwill.book(t, "sold", 12, "Bran")
	HT.TownGoodwill.book(t, "alms_in", 5)
	check(HT.said(town, t).ends_with("alms in 5 copper, pantry in 0 kcal, out 6300 kcal; market sales (copper): Bran 42."), "market sales add up by producer; alms in (%s)" % HT.said(town, t))
	t["food_book"].erase("sold")
	t["food_book"]["alms_in"] = 0
	check(HT.said(town, t) == said_want, "the admin report's food part: the reserve's 11 smoked fish are 7,700 kcal; 3 days counted; the soup line's 15 flatbread (6,300 kcal) out of the pantry (%s)" % HT.said(town, t))
	check(t["reserve"].get("back", {}).has("smoked_fish"), "the released food is held back_days: the keeper does not fill it again from the larder at once")

	town.yard = {}
	town.items.stores[80] = {"smoked_fish": 0}
	t["temple_pantry"]["lots"].append(["raw_meat", 10, 101])
	check(HT.level(town, t) == "black", "an empty larder and an empty reserve: black")
	HT.day(town, t)
	check(int(town.yard.get("flatbread", 0)) == 5 and (t["temple_pantry"]["lots"] as Array).size() == 1 and str(t["temple_pantry"]["lots"][0][0]) == "raw_meat",
		"black: the soup line gives the pantry's last 5 flatbread; the raw meat (not a larder food) stays (%s)" % str(t["temple_pantry"]["lots"]))
	check(str(t["food_level"]) == "red" and str(TownReserve.lines(town, t)[0]).begins_with("Food is short"), "then red (5 flatbread is 0.35 days): logged; Food is short.")
	town.yard = {}
	HT.day(town, t)
	check(TownReserve.lines(town, t) == ["Food is short.", "The larder holds 0.0 days of food (none left)."], "no help left: short, and the larder's days as they are (%s)" % str(TownReserve.lines(town, t)))
	print("test_town_hard_times: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)

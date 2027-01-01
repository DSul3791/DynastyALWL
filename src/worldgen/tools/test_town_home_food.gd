extends SceneTree

# Home cooking (food plan F5a; src/stream/town_home_food.gd): a household with a low pantry sends an adult on his day off to a producer
# stall in market hours; he buys stock_days of rations, the most kcal a copper first, and carries them home; in a meal window an adult
# roasts the raw food at the house Fireplace (one yard firewood a batch) and the residents eat there; the daily meal charge and a child's
# ration take from the pantry first.
# Real town.json, vitals.json, cooking.json; a fake town and stall.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_home_food.gd

const H := preload("res://src/stream/town_home_food.gd")
const TownFood := preload("res://src/stream/town_food.gd")
const DAY := 86400.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeTable:
	const ROWS := {"raw_meat": {"value": 3, "sell_lot": 1}, "flatbread": {"value": 4, "sell_lot": 1}, "turnip": {"value": 2, "sell_lot": 1}, "firewood": {"value": 2, "sell_lot": 1}}

	func entry(id: String) -> Dictionary:
		return ROWS.get(id, {})


class FakeItems:
	@warning_ignore("unused_private_class_variable")
	var _vitals_cfg: Dictionary = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()
	var table := FakeTable.new()
	var stores: Dictionary = {}
	@warning_ignore("unused_private_class_variable")
	var _items: Dictionary = {}

	func crew_store_count(id: int, item: String) -> int:
		return int(stores[id].get(item, 0)) if stores.has(id) else -1

	func crew_store_take(id: int, item: String, n: int) -> int:
		var got: int = mini(crew_store_count(id, item), n)
		stores[id][item] = crew_store_count(id, item) - got
		return got

	func crew_item_kg(item: String) -> float:
		return {"raw_meat": 0.5, "flatbread": 0.2, "turnip": 0.2}.get(item, 1.0)


class FakeFamily:
	func plan_path(_t: Dictionary, _w: String) -> String:
		return "house"


class FakeTown:
	var cfg: Dictionary = {}
	var items := FakeItems.new()
	var family := FakeFamily.new()
	var staff: Dictionary = {}
	var clock: float = 100.0 * DAY
	var logs: Array = []
	var books: Array = []
	var work: bool = false
	var yard: Dictionary = {}
	var evening_seats: Dictionary = {}
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false

	func _now() -> float:
		return clock

	func _day(s: float) -> int:
		return int(floor(s / DAY))

	func _work_day(_s: float, _t: Dictionary = {}, _rec: Dictionary = {}) -> bool:
		return work

	func _trade_stations() -> Array:
		return []

	func _buy_reserve(_t: Dictionary) -> int:
		return 950

	func _yard_count(_t: Dictionary, item: String) -> int:
		return int(yard.get(item, 0))

	func _yard_take(_t: Dictionary, item: String, n: int) -> int:
		var got: int = mini(int(yard.get(item, 0)), n)
		yard[item] = int(yard.get(item, 0)) - got
		return got

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)

	func _book(_t: Dictionary, kind: String, item: String, n: int, who: String, copper: int) -> void:
		books.append([kind, item, n, who, copper])

	func _v3(p: Vector2) -> Vector3:
		return Vector3(p.x, 0.0, p.y)

	func _via_road(_rec: Dictionary, _npc: Dictionary, goal: Vector3) -> Vector3:
		return goal

	func _plan_pieces(_path: String) -> Array:
		return [{"bp": 55, "dx": 0.0, "dz": 0.0}, {"bp": 23, "dx": -1.35, "dy": 0.3, "dz": -2.0, "yaw": 90.0}]

	func _spot_in(t: Dictionary, w: String, local: Array) -> Vector3:
		if str(t.get(w, {}).get("state", "")) != "built":
			return Vector3.INF
		return Vector3(float(t[w]["anchor"][0]) + float(local[0]), 0.0, float(t[w]["anchor"][2]) + float(local[1]))


func _init() -> void:
	preload("res://src/stream/town_food.gd")._vitals = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()   # food plan N2: town logic runs on pinned food kcal (town_food_pin.gd)
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town.json"))
	var town := FakeTown.new()
	town.cfg = cfg
	cfg.erase("home_wood")   # the woodpile (W2) has its own test; this fake has no log piles or fires
	var today: int = 101
	var a: Dictionary = {"id": "w1", "name": "Bryn", "role": "worker", "purse": 20, "account_copper": 300}
	var b: Dictionary = {"id": "w2", "name": "Ela", "role": "worker", "purse": 0}
	town.staff = {"w1": a, "w2": b}
	var t: Dictionary = {"id": "tt", "funds_copper": 1000, "staff": ["w1", "w2"], "works": ["market_stall_1"],
		"homes": {"house_1": {"ids": ["w1", "w2", "k1"], "owed": 0}}, "house_1": {"state": "built", "anchor": [100.0, 0.0, 100.0]},
		"people": {"k1": {"id": "k1"}},
		"market_stall_1": {"state": "built", "id": 50, "spot": [11.0, 5.0]},
		"jobs": [{"id": "tt_farm0", "kind": "farm", "workers": ["f1"], "market": {"stall": 50, "w": "market_stall_1", "stocked": {"raw_meat": 30, "flatbread": 10}, "day": today}}]}
	town.items.stores[50] = {"raw_meat": 30, "flatbread": 10}
	town.items._items[50] = {"struct": {"kind": "sales_stall", "stall": {"prices": {"raw_meat": 4, "flatbread": 5}, "till": 0}}}
	var need: int = H.day_need(town, t, "house_1")
	check(need == 2 * TownFood.day_kcal(town) + TownFood.ration_kcal(town), "the household's day: a staff day each adult, a ration the child (%d kcal)" % need)
	var npc: Dictionary = {"pos": Vector3(0.0, 0.0, 0.0)}

	town.clock = float(today) * DAY + 8.0 * 3600.0
	town.work = true
	check(H.plan(town, t, a, npc, "").is_empty(), "a work day: no market trip")
	town.work = false
	town.clock = float(today) * DAY + 6.5 * 3600.0
	check(H.plan(town, t, a, npc, "").is_empty(), "6:30 on his day off: the market is closed")
	town.clock = float(today) * DAY + 8.0 * 3600.0
	var p: Dictionary = H.plan(town, t, a, npc, "")
	check(p.get("goal", Vector3.ZERO) == Vector3(11.0, 0.0, 5.0) and int(t["homes"]["house_1"].get("buy_day", -1)) == today, "8:00 on his day off, an empty pantry: he walks to the stocked stall (%s)" % str(p))
	check(H.plan(town, t, b, {"pos": Vector3.ZERO}, "").is_empty(), "one trip a household a day: his wife stays")
	npc["pos"] = Vector3(11.0, 0.0, 5.5)
	p = H.plan(town, t, a, npc, "")
	var got: Dictionary = a.get("home_buy", {}).get("got", {})
	var till: int = int(town.items._items[50]["struct"]["stall"]["till"])
	check(bool(p.get("work", false)) and int(got.get("raw_meat", 0)) == 17 and not got.has("flatbread"),
		"at the stall: raw meat first (its roast: 175 kcal a copper against flatbread's 84), 17 pieces while his coin pays (%s)" % str(got))
	check(till == 68 and int(a["purse"]) == 0 and int(a["account_copper"]) == 252 and int(t["funds_copper"]) == 952,
		"he pays 68 copper into the till: his purse's 20, then 48 off his account, only what the funds hold above the buy reserve (950)")
	var kcal_got: int = 0
	for item in got:
		kcal_got += int(got[item]) * H.meal_kcal(town, str(item))
	check(kcal_got == 17 * 700 and int(town.items.stores[50]["raw_meat"]) == 13, "raw food counts as its roast (700 kcal a raw meat) (%d kcal)" % kcal_got)
	p = H.plan(town, t, a, npc, "")
	check(p.get("goal", Vector3.ZERO).distance_to(Vector3(98.65, 0.0, 98.0)) < 2.0, "then he carries it home, to the Fireplace (%s)" % str(p))
	npc["pos"] = p["goal"]
	H.plan(town, t, a, npc, "")
	check(not a.has("home_buy") and H.pantry_kcal(town, t, "house_1") == kcal_got, "at home: the food goes into the pantry")

	# The meal: roast the raw meat at the Fireplace, one firewood a batch.
	var raw0: int = int(t["homes"]["house_1"]["pantry"].get("raw_meat", 0))
	check(raw0 > 0, "the pantry holds raw meat to cook (%d)" % raw0)
	town.clock = float(today) * DAY + 18.5 * 3600.0
	check(H.plan(town, t, b, npc, "dinner").is_empty(), "dinner, raw meat only and no firewood: nothing to eat at home (the inn or the fire as before)")
	t["homes"]["house_1"]["pantry"]["flatbread"] = 5
	p = H.plan(town, t, b, npc, "dinner")
	check(bool(p.get("sit", false)) and not bool(p.get("work", false)) and town.logs.any(func(l): return str(l).contains("no firewood")),
		"no firewood on the yard: no roast; she eats the bread at home, seated (%s)" % str(p))
	town.yard = {"firewood": 2}
	town.logs.clear()
	t["homes"]["house_1"].erase("no_fuel_day")
	p = H.plan(town, t, b, npc, "dinner")
	check(not bool(p.get("work", false)) and int(town.yard["firewood"]) == 2 and town.logs.any(func(l): return str(l).contains("no coin")),
		"firewood on the yard but no coin for it (R 3 copper): no roast (%s)" % str(town.logs))
	var cold: Dictionary = t["homes"]["house_1"]["pantry"].duplicate()
	t["homes"]["house_1"]["pantry"] = {"raw_meat": int(cold.get("raw_meat", 0))}
	check(H.plan(town, t, b, npc, "dinner").is_empty(), "raw meat only, firewood on the yard, no coin: nothing at home (the inn or the fire as before), no seat at a cold Fireplace")
	t["homes"]["house_1"]["pantry"] = cold
	b["purse"] = 5
	var funds0: int = int(t["funds_copper"])
	t["homes"]["house_1"].erase("no_fuel_day")
	p = H.plan(town, t, b, npc, "dinner")
	check(bool(p.get("work", false)) and int(town.yard["firewood"]) == 1 and t["homes"]["house_1"].has("roast") and int(b["purse"]) == 2 and int(t["funds_copper"]) == funds0 + 3,
		"with 5 copper: she buys one firewood from the town at R (3 copper into the funds) and roasts a batch at the Fireplace")
	var c: Dictionary = {"id": "w3", "name": "Cal", "role": "worker", "purse": 1, "account_copper": 10}
	var nb: int = town.books.size()
	H._pay_town(town, t, c, 3, "firewood")
	check(int(c["purse"]) == 0 and int(c["account_copper"]) == 8 and int(c["account_out"]) == 2 and int(t["funds_copper"]) == funds0 + 4 and town.books.size() == nb + 1
		and int(town.books.back()[4]) == 1, "on account: 1 copper from his purse into the funds (booked), 2 off his account (account_out; the funds do not move)")
	var hunter: Dictionary = {"id": "h9", "name": "Ross", "role": "hunter", "purse": -46}
	check(H._can_pay(town, hunter, 3), "a tradesperson buys town stock on his overdraft")
	H._pay_town(town, t, hunter, 3, "firewood")
	check(int(hunter["purse"]) == -49 and int(t["funds_copper"]) == funds0 + 7 and not hunter.has("account_copper"), "his purse goes to -49; the 3 copper into the funds; no account key made")
	town.clock += 240.0 * 6.0 + 1.0
	p = H.plan(town, t, b, npc, "dinner")
	check(int(t["homes"]["house_1"]["pantry"].get("roast_meat", 0)) == mini(raw0, 6) and not t["homes"]["house_1"].has("roast"), "after roast_s a piece: roast meat in the pantry")
	check(bool(p.get("sit", false)) or bool(p.get("work", false)), "then the meal (or the next batch) at the Fireplace (%s)" % str(p))

	# The daily charge and the child.
	var before: int = H.pantry_kcal(town, t, "house_1", true)
	check(H.eat_day(town, t, a) and H.pantry_kcal(town, t, "house_1", true) <= before - TownFood.day_kcal(town), "the daily meal charge takes a staff day off the pantry")
	before = H.pantry_kcal(town, t, "house_1", true)
	check(H.eat_child(town, t, "k1") and H.pantry_kcal(town, t, "house_1", true) <= before - TownFood.ration_kcal(town), "a child eats a ration off it")
	# Food plan N2 (cooking.json cooks_need): 8 radishes make one Roast roots, so a radish counts as an eighth of it and 7 do not roast.
	@warning_ignore("integer_division")
	var radish_kcal: int = TownFood.kcal_of(town, "roast_roots") / 8
	check(H.meal_kcal(town, "radish") == radish_kcal and H._raw(town, {"homes": {"h": {"pantry": {"radish": 7}}}}, "h") == "" and H._raw(town, {"homes": {"h": {"pantry": {"radish": 8}}}}, "h") == "radish",
		"a radish counts as 1/8 of a Roast roots (%d kcal); 7 radishes are short of a roast, 8 roast" % radish_kcal)
	t["homes"]["house_1"]["pantry"] = {"raw_meat": 20}
	check(not H.eat_day(town, t, a) and int(t["homes"]["house_1"]["pantry"]["raw_meat"]) == 20, "raw food only: no meal off the pantry (the charge falls back), nothing taken")
	t["house_1"]["state"] = "build"
	t["homes"]["house_1"]["pantry"] = {"flatbread": 20}
	check(not H.eat_day(town, t, a) and H.plan(town, t, a, npc, "dinner").is_empty(), "a house not built: no home meals")

	_test_barter(cfg)
	print("test_town_home_food: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


# F5b: a producer at his stall with a low pantry trades with another producer's stall; the buys settle as one coin sum.
func _test_barter(cfg: Dictionary) -> void:
	var town := FakeTown.new()
	town.cfg = cfg
	cfg.erase("home_wood")   # the woodpile (W2) has its own test; this fake has no log piles or fires
	var today: int = 101
	town.clock = float(today) * DAY + 9.0 * 3600.0
	var hunter: Dictionary = {"id": "h1", "name": "Cadoc", "role": "hunter", "purse": 0, "market": {"stall": 60, "w": "market_stall_2", "stocked": {"raw_meat": 20}, "day": today}}
	var farmer: Dictionary = {"id": "f1", "name": "Wyn", "role": "farmer", "purse": 10}
	town.staff = {"h1": hunter, "f1": farmer}
	var t: Dictionary = {"id": "tt", "funds_copper": 1000, "staff": ["h1", "f1"], "works": [],
		"homes": {"house_2": {"ids": ["h1"]}, "house_3": {"ids": ["f1"]}}, "house_2": {"state": "built", "anchor": [0.0, 0.0, 0.0]}, "house_3": {"state": "built", "anchor": [50.0, 0.0, 0.0]},
		"jobs": [{"id": "tt_farm0", "kind": "farm", "workers": ["f1"], "market": {"stall": 50, "w": "market_stall_1", "stocked": {"flatbread": 20}, "day": today}}]}
	town.items.stores[50] = {"flatbread": 20}
	town.items.stores[60] = {"raw_meat": 20}
	town.items._items[50] = {"struct": {"kind": "sales_stall", "stall": {"prices": {"flatbread": 5}, "till": 0}}}
	town.items._items[60] = {"struct": {"kind": "sales_stall", "stall": {"prices": {"raw_meat": 4}, "till": 0}}}
	var job: Dictionary = t["jobs"][0]
	var farm_m: Dictionary = job["market"]
	job.erase("market")   # 9:00: the farmer is not at his stall yet
	H.barter(town, t, hunter, 60)
	check(not hunter.has("barter_day") and (t["homes"]["house_2"].get("pantry", {}) as Dictionary).is_empty(), "no other stall stocked yet: no barter, and the day is not used up")
	job["market"] = farm_m
	town.clock += 600.0
	H.barter(town, t, hunter, 60)
	check((t["homes"]["house_2"].get("pantry", {}) as Dictionary).is_empty(), "the farmer stocks 10 minutes later: the hunter looks again only after look_h")
	town.clock += 0.25 * 3600.0
	H.barter(town, t, hunter, 60)
	var hp: Dictionary = t["homes"]["house_2"].get("pantry", {})
	var fp: Dictionary = t["homes"]["house_3"].get("pantry", {})
	check(int(hp.get("flatbread", 0)) == 18 and int(fp.get("raw_meat", 0)) == 11, "the hunter takes 18 flatbread (3 days, 7,200 kcal) from the farmer's stall; the farmer 11 raw meat (as roast) from his (%s / %s)" % [str(hp), str(fp)])
	check(int(town.items._items[50]["struct"]["stall"]["till"]) == 46 and int(town.items._items[60]["struct"]["stall"]["till"]) == 0 and int(hunter["purse"]) == -46 and int(farmer["purse"]) == 10,
		"one coin sum: 90 for the bread less 44 for the meat, 46 from the hunter's purse (overdraft) into the farmer's till")
	check(int(town.items.stores[50]["flatbread"]) == 2 and int(town.items.stores[60]["raw_meat"]) == 9, "the goods leave both stalls")
	check(hunter["ledger_extra"]["barter"] == [today, "18 flatbread", "11 raw_meat", -46] and farmer["ledger_extra"]["barter"] == [today, "11 raw_meat", "18 flatbread", 46],
		"a ledger row each: what he got, gave and the coin (%s)" % str(hunter.get("ledger_extra", {})))
	t["trades_ledger"] = [[today, "Cadoc", "hunter", 0, 46, -46, -46, hunter["ledger_extra"].duplicate()]]
	var said: String = preload("res://src/stream/town_trades.gd").said(town, t)
	check(said.contains("Cadoc (hunter): income 0, costs 46, net -46, balance -46, last barter day %d: got 18 flatbread, gave 11 raw_meat, coin -46" % today), "the admin report shows the barter (%s)" % said)
	t["homes"]["house_2"]["pantry"] = {}
	town.clock += 0.25 * 3600.0
	H.barter(town, t, hunter, 60)
	check((t["homes"]["house_2"]["pantry"] as Dictionary).is_empty(), "one barter a day (his pantry empty again: still none)")
	var b2: Dictionary = {"id": "h2", "name": "Tobin", "role": "fisher", "purse": 0}
	town.staff["h2"] = b2
	H.barter(town, t, b2, 70)
	check(not b2.has("barter_day") or town.items.stores[50]["flatbread"] == 2, "a producer with no house: no barter")

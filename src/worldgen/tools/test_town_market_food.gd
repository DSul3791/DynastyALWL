extends SceneTree

# The morning market's producer stall (food plan F4b; src/stream/town_market_food.gd): the goods the farmer takes (over his winter keep,
# shortest shelf first, up to carry_kg), the price M a lot, the walk to a free built stall, stocking it, close at 13:00 (till to his purse,
# food that spoils within spoil_h to the town, the rest back to his store), one stall a producer, days off. Real vitals.json, spoilage.json
# and town.json market block; a fake town and item server. F4c: the day innkeeper buys his kitchen's lack at a stall in person, and the
# inn's want list skips a food a stall offered today.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_market_food.gd

const M := preload("res://src/stream/town_market_food.gd")
const DAY := 86400.0
const TownFood := preload("res://src/stream/town_food.gd")
const TownTrades := preload("res://src/stream/town_trades.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeTable:
	const ROWS := {"turnip": {"value": 2, "sell_lot": 1}, "lettuce": {"value": 1, "sell_lot": 1}, "raw_meat": {"value": 3, "sell_lot": 1}, "rabbit_hide": {"value": 6, "sell_lot": 1}, "potato": {"value": 6, "sell_lot": 2}}

	func entry(id: String) -> Dictionary:
		return ROWS.get(id, {})


class FakeItems:
	@warning_ignore("unused_private_class_variable")
	var _vitals_cfg: Dictionary = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()
	var table := FakeTable.new()
	var stores: Dictionary = {}   # store id -> {item: n}
	@warning_ignore("unused_private_class_variable")
	var _items: Dictionary = {}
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

	func crew_item_kg(item: String) -> float:
		return {"turnip": 0.2, "lettuce": 0.3, "raw_meat": 0.5}.get(item, 1.0)

	func town_item_number(item: String) -> int:
		return {"turnip": 1, "lettuce": 2, "raw_meat": 3, "rabbit_hide": 4}.get(item, 0)

	func _season_of(_at: Vector3) -> String:
		return season

	func town_fills(group: String) -> Array:
		return [group]


class FakeGrowth:
	func spend_floor(_t: Dictionary, _days: int) -> int:
		return 0


class FakeTown:
	var cfg: Dictionary = {}
	var items := FakeItems.new()
	var growth := FakeGrowth.new()
	var staff: Dictionary = {}
	var clock: float = 100.0 * 86400.0
	var at: bool = false
	var logs: Array = []
	var yard: Dictionary = {}
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false

	func _now() -> float:
		return clock

	func _day(s: float) -> int:
		return int(floor(s / 86400.0))

	var wages: int = 1000   # TownTrades.food_room: no food cap in most of these sales

	func _wages_a_day(_t: Dictionary) -> int:
		return wages

	func _at_work(_rec: Dictionary, _job: Dictionary) -> bool:
		return at

	func _trade_stations() -> Array:
		return (cfg["works"] as Dictionary).keys().filter(func(w): return (cfg["works"][w] as Dictionary).has("station"))

	var larder: Array = []
	var keep: int = 0

	func _larder_foods() -> Array:
		return larder   # TownMoney.wants: [] = not a larder food, so the town takes all of it at W

	func _keep_ore(_t: Dictionary, _item: String) -> int:
		return keep

	func _yard_count(_t: Dictionary, _item: String) -> int:
		return 0

	func _yard_goods(_t: Dictionary, num: String, n: int) -> void:
		yard[num] = int(yard.get(num, 0)) + n

	func _book(_t: Dictionary, _kind: String, _item: String, _n: int, _who: String, _copper: int) -> void:
		pass

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)

	func _role_count(_t: Dictionary, role: String) -> int:
		return 1 if role == "butcher" else 0

	func _camp_has(_t: Dictionary, _item: String) -> int:
		return 0

	func _buy_reserve(_t: Dictionary) -> int:
		return 0

	func _v3(p: Vector2) -> Vector3:
		return Vector3(p.x, 0.0, p.y)

	func _via_road(_rec: Dictionary, _npc: Dictionary, goal: Vector3) -> Vector3:
		return goal

	func _goods_spot(y: Dictionary, _k: int) -> Vector3:
		return Vector3(float(y["x"]), 0.0, float(y["z"]))


func _init() -> void:
	preload("res://src/stream/town_food.gd")._vitals = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()   # food plan N2: town logic runs on pinned food kcal (town_food_pin.gd)
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town.json"))
	cfg["stagger_days_off"] = false
	cfg["days_off"] = [5, 6]
	var town := FakeTown.new()
	town.cfg = cfg
	var mc: Dictionary = cfg["market"]
	check(float(mc["open_h"]) == 7.0 and float(mc["close_h"]) == 13.0 and float(mc["mult"]) == 1.1 and float(mc["spoil_h"]) == 72.0, "town.json market: 7:00 to 13:00, M = W x 1.1, spoils within 72 game hours")

	var goods: Dictionary = M.sale_goods(town, {"turnip": 100, "lettuce": 20, "raw_meat": 10}, 0, 0)
	check(goods == {"turnip": 100, "lettuce": 20, "raw_meat": 10}, "summer (no winter keep): all his own food goes, 31 kg under carry_kg (%s)" % str(goods))
	goods = M.sale_goods(town, {"turnip": 100, "lettuce": 20}, 3300, 0)
	check(goods == {"turnip": 40, "lettuce": 20}, "winter keep 3,300 kcal: 40 turnips over the keep go (55 kcal each); lettuce does not keep, all of it goes (%s)" % str(goods))
	goods = M.sale_goods(town, {"turnip": 100}, 3300, 2200)
	check(goods == {"turnip": 80}, "his root cellar counts toward the keep (%s)" % str(goods))
	goods = M.sale_goods(town, {"raw_meat": 30, "turnip": 500}, 0, 0)
	check(goods == {"raw_meat": 30, "turnip": 125}, "the shortest shelf first, then up to carry_kg 40 (15 + 25 kg) (%s)" % str(goods))
	check(M.lot_price(town, "turnip") == 3 and M.lot_price(town, "raw_meat") == 4, "M a lot: ceil(W x 1.1) (turnip 3, raw meat 4)")
	check(M.open_at(town, 100.0 * DAY + 7.0 * 3600.0) and not M.open_at(town, 100.0 * DAY + 6.9 * 3600.0) and not M.open_at(town, 100.0 * DAY + 13.0 * 3600.0), "open from 7:00, closed at 13:00")

	var rec: Dictionary = {"id": "farmer_1", "name": "Wyn", "role": "farmer", "purse": 5}
	var t: Dictionary = {"id": "tt", "x": 0.0, "z": 0.0, "founded_s": 0.0, "yard": {}, "funds_copper": 1000, "works": ["market_stall_1"],
		"market_stall_1": {"state": "build", "id": 50, "at": [40.0, -20.0], "spot": [11.0, 5.0]}, "jobs": []}
	town.items.stores[50] = {}
	town.items._items[50] = {"struct": {"kind": "sales_stall"}}
	var job: Dictionary = {"id": "tt_farm0", "kind": "farm", "own": {"turnip": 100, "raw_meat": 10}, "spot": [200.0, 50.0], "workers": ["farmer_1"]}
	t["jobs"].append(job)
	town.clock = 100.0 * DAY + 6.0 * 3600.0
	check(not M.farm_busy(town, t, job, rec, 0) and not job.has("market") and M.waits(town, t, job, rec, 0), "before 7:00: no stall yet; an idle field waits for the market, the day not blocked")
	town.clock = 100.0 * DAY + 7.5 * 3600.0
	var walking: bool = M.farm_busy(town, t, job, rec, 0)
	check(walking and job.get("spot", []) == [11.0, 5.0] and int(job.get("market", {}).get("stall", 0)) == 50 and town.items.stores[50].is_empty(), "7:30: he takes the free stall and walks to its stand spot; nothing stocked from afar (%s)" % str(job.get("market", {})))
	var other: Dictionary = {"id": "tt_farm1", "kind": "farm", "own": {"turnip": 100}, "workers": ["farmer_2"]}
	t["jobs"].append(other)
	check(M.free_stall(town, t).is_empty() and not M.farm_busy(town, t, other, {"id": "farmer_2", "role": "farmer"}, 0) and not other.has("market"), "one producer a stall: a second farmer finds none free")
	town.at = true
	check(M.farm_busy(town, t, job, rec, 0) and int(town.items.stores[50].get("turnip", 0)) == 100 and int(town.items.stores[50].get("raw_meat", 0)) == 10 and not job["own"].has("turnip")
		and int(town.items._items[50]["struct"]["stall"]["prices"].get("turnip", 0)) == 3 and int(t.get("market_offered", {}).get("turnip", -1)) == 100, "at the stall: his goods go in, priced at M, marked offered today (%s)" % str(town.items._items[50]["struct"].get("stall", {})))
	town.items.stores[50]["turnip"] = 70   # a player buys 30 turnips at 3 copper
	town.items._items[50]["struct"]["stall"]["till"] = 90
	town.clock = 100.0 * DAY + 10.0 * 3600.0
	check(M.farm_busy(town, t, job, rec, 0), "10:00: he stands at his stall")
	town.clock = 100.0 * DAY + 13.1 * 3600.0
	var closed: bool = not M.farm_busy(town, t, job, rec, 0)
	check(closed and int(rec["purse"]) == 5 + 90 + 30 and int(job["own"].get("turnip", 0)) == 70 and not job["own"].has("raw_meat") and int(town.yard.get("3", 0)) == 10
		and int(t["funds_copper"]) == 970 and job.get("spot", []) == [200.0, 50.0] and not job.has("market") and town.items._items[50]["struct"]["stall"]["prices"].is_empty()
		and int(town.items._items[50]["struct"]["stall"]["till"]) == 0, "13:00: the till (90) to his purse, the raw meat (spoils in 72 h) to the town at W (30), the turnips back to his store, back to his field (purse %d, own %s, yard %s)" % [int(rec["purse"]), str(job["own"]), str(town.yard)])
	town.clock = 100.0 * DAY + 13.5 * 3600.0
	check(not M.farm_busy(town, t, job, rec, 0) and not job.has("market"), "after close: no stall till tomorrow")
	town.clock = 101.0 * DAY + 7.5 * 3600.0
	check(M.farm_busy(town, t, job, rec, 0) and job.has("market"), "the next morning he opens again")
	job.erase("market")
	job.erase("market_day")
	town.items.stores[50] = {}
	town.clock = 103.0 * DAY + 7.5 * 3600.0   # week day 5 (103 % 7): his day off
	check(not M.farm_busy(town, t, job, rec, 0) and not job.has("market"), "his day off: no stall")
	town.clock = 102.0 * DAY + 7.5 * 3600.0
	job["own"] = {"lettuce": 3}
	check(not M.farm_busy(town, t, job, rec, 0) and not job.has("market"), "goods worth under min_w (3 copper): he stays at his field")
	town.items.season = "winter"   # F8c-1: his winter market stock goes to the stall; what he sells there is next autumn's stock
	t["people"] = {"p1": {}, "p2": {}, "p3": {}, "p4": {}, "p5": {}}   # a stock of 109,200 kcal: kept back at the market, nothing would sell
	job["own"] = {"turnip": 100, "carrot": 10}
	town.items.stores[50] = {}
	town.clock = 105.0 * DAY + 7.5 * 3600.0
	check(M.farm_busy(town, t, job, rec, 300000) and int(town.items.stores[50].get("turnip", 0)) == 100, "winter: his root cellar holds the household's winter (218,400 kcal); the 100 turnips of stock go to the stall")
	town.items.stores[50]["turnip"] = 60
	town.items.stores[50]["carrot"] = 0
	town.clock = 105.0 * DAY + 13.1 * 3600.0
	M.farm_busy(town, t, job, rec, 300000)
	var ck: int = 10 * TownFood.kcal_of(town, "carrot")
	check(int(rec.get("ledger_extra", {}).get("winter_sold", {}).get("0", 0)) == 2200 + ck, "at close his winter sales are counted: 40 turnips (2,200 kcal) and the 10 carrots sold out (%d kcal), year 0 (%s)" % [ck, str(rec.get("ledger_extra", {}))])
	t.erase("people")
	town.items.season = "summer"
	_test_inn(cfg)
	_test_own(cfg)
	_test_temple(cfg)
	print("test_town_market_food: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


# F4c: the innkeeper's market buy and the want list.
func _test_inn(cfg: Dictionary) -> void:
	var town := FakeTown.new()
	town.cfg = cfg
	town.clock = 101.0 * DAY + 8.0 * 3600.0
	var today: int = 101
	var t: Dictionary = {"id": "tt", "x": 0.0, "z": 0.0, "founded_s": 0.0, "funds_copper": 1000, "inn": {"state": "built"}, "works": ["market_stall_1"],
		"yard": {"x": 60.0, "z": 0.0, "dir": 0.0, "half_l": 10.0, "half_w": 6.0}, "market_stall_1": {"state": "build", "id": 50, "at": [40.0, -20.0], "spot": [11.0, 5.0]},
		"market_offered": {"raw_meat": today}, "jobs": [{"id": "tt_farm0", "kind": "farm", "market": {"stall": 50, "w": "market_stall_1", "stocked": {"raw_meat": 10}, "day": today}}]}
	var farm_job: Dictionary = t["jobs"][0]
	var stocked: Dictionary = farm_job["market"]
	farm_job["market"] = {"stall": 50, "w": "market_stall_1", "day": today}   # 7:00: the farmer has the stall but walks there yet
	town.items.stores[50] = {}
	town.items._items[50] = {"struct": {"kind": "sales_stall", "stall": {"prices": {"raw_meat": 4}, "till": 0}}}
	var keeper0: Dictionary = {"id": "inn_1", "name": "Bran", "role": "innkeeper"}
	town.clock = 101.0 * DAY + 7.0 * 3600.0
	check(M.inn_plan(town, t, keeper0, {"pos": Vector3(100.0, 0.0, 100.0)}).is_empty() and not keeper0.has("market_buy_day"), "7:00: no stall stocked yet: no trip, and the day is not used up")
	keeper0["restock"] = {"state": "back", "got": {"herbal_tea": 4}}
	farm_job["market"] = stocked
	town.items.stores[50] = {"raw_meat": 10}
	town.clock = 101.0 * DAY + 7.5 * 3600.0
	check(M.inn_plan(town, t, keeper0, {"pos": Vector3(100.0, 0.0, 100.0)}).is_empty(), "his hands hold a shelf load: no market trip (carry limit)")
	town.clock = 101.0 * DAY + 8.0 * 3600.0
	var lack: Dictionary = preload("res://src/stream/town_inn_wants.gd").short(town, t)
	check(int(lack.get("raw_meat", 0)) == 15 and int(lack.get("wild_carrot_roots", 0)) == 5, "the kitchen's lack: the butcher's rows (roast meat 10 batches, hunter's stew 5) want 15 raw meat, 5 wild carrots (%s)" % str(lack))
	var keeper: Dictionary = {"id": "inn_1", "name": "Bran", "role": "innkeeper"}
	var npc: Dictionary = {"pos": Vector3(100.0, 0.0, 100.0)}
	var p: Dictionary = M.inn_plan(town, t, keeper, npc)
	check(p.get("goal", Vector3.ZERO) == Vector3(11.0, 0.0, 5.0) and str(keeper.get("market_buy", {}).get("state", "")) == "go", "8:00: the innkeeper walks to the stall that holds raw meat (%s)" % str(p))
	npc["pos"] = Vector3(11.5, 0.0, 5.0)
	p = M.inn_plan(town, t, keeper, npc)
	check(bool(p.get("work", false)) and int(town.items.stores[50].get("raw_meat", -1)) == 0 and int(keeper["market_buy"]["got"].get("raw_meat", 0)) == 10
		and int(town.items._items[50]["struct"]["stall"]["till"]) == 40 and int(t["funds_copper"]) == 960 and int(t.get("inn_purse", 0)) == -40,
		"at the stall: he buys the 10 raw meat at M (4 a lot) into the till, from the funds out of the inn purse (till %d, funds %d)" % [int(town.items._items[50]["struct"]["stall"]["till"]), int(t["funds_copper"])])
	p = M.inn_plan(town, t, keeper, npc)
	check(p.get("goal", Vector3.ZERO) == Vector3(60.0, 0.0, 0.0), "then he carries it to the yard's goods end (%s)" % str(p))
	npc["pos"] = Vector3(60.0, 0.0, 0.5)
	p = M.inn_plan(town, t, keeper, npc)
	check(int(town.yard.get("3", 0)) == 10 and not keeper.has("market_buy"), "at the yard: the raw meat goes onto the piles (the larder)")
	check(M.inn_plan(town, t, keeper, npc).is_empty(), "one market trip a day")
	town.clock = 101.0 * DAY + 13.5 * 3600.0
	var rows: Array = preload("res://src/stream/town_inn_wants.gd").rows(town, t)
	var groups: Array = rows.map(func(r): return str(r["item"]))
	check(not groups.has("raw_meat") and groups.has("wild_carrot_roots"), "13:30 want list: no raw meat (a stall offered it today: no buy at M to sell at R), wild carrots listed (%s)" % str(groups))
	t["market_offered"] = {}
	t.erase("inn_wants")
	groups = preload("res://src/stream/town_inn_wants.gd").rows(town, t).map(func(r): return str(r["item"]))
	check(groups.has("raw_meat"), "no stall offered it: raw meat is on the list (%s)" % str(groups))


# Own account (plan 3.8): the hunter's wage goes, the town buys what it needs at the yard, his food waits for a stall, all unsold food to the town.
func _test_own(cfg: Dictionary) -> void:
	var town := FakeTown.new()
	town.cfg = cfg.duplicate(true)
	town.cfg["goodwill"] = {}   # the sales with no goodwill gift; the gift: test_town_goodwill (food plan F6a)
	check((cfg["market"]["own_roles"] as Array) == ["hunter", "fisher"] and not (cfg["pay"]["roles"] as Array).has("hunter") and float(cfg["hunt"]["catch_copper"]) == 0.0,
		"town.json: the hunter and the fisher on their own account, no hunter wage pay or piece pay")
	var hunter: Dictionary = {"id": "hunter_1", "name": "Cadoc", "role": "hunter", "wage_copper": 21, "earned": 3.0, "purse": 0}
	M.own_account(town, hunter)
	check(int(hunter["wage_copper"]) == 0 and not hunter.has("earned"), "an older save's hunter: his hire wage and piece pay go")
	var t: Dictionary = {"id": "tt", "x": 0.0, "z": 0.0, "founded_s": 0.0, "yard": {}, "funds_copper": 1000, "staff": ["a", "b"], "works": [], "jobs": []}
	town.larder = ["raw_meat"]
	town.keep = 5
	var paid: int = M.drop_catch(town, t, hunter, {"raw_meat": 10, "rabbit_hide": 2})
	check(paid == 30 and int(town.yard.get("4", 0)) == 2 and int(town.yard.get("3", 0)) == 10 and not hunter.has("own"),
		"no built stall: he sells the town all of it on its terms (raw meat: 5 needed at its buy price (3, by kcal) and 5 at the surplus share 0.25 = 18; hide 12) (paid %d)" % paid)
	t["works"] = ["market_stall_1"]
	t["market_stall_1"] = {"state": "build", "id": 50, "at": [40.0, -20.0], "spot": [11.0, 5.0]}
	town.items.stores[50] = {}
	town.items._items[50] = {"struct": {"kind": "sales_stall"}}
	town.yard = {}
	paid = M.drop_catch(town, t, hunter, {"raw_meat": 10, "rabbit_hide": 2})
	check(paid == 15 + 12 and int(town.yard.get("3", 0)) == 5 and int(hunter.get("own", {}).get("raw_meat", 0)) == 5,
		"a stall stands: the town buys the 5 raw meat it needs at its buy price and the hide; the other 5 wait for his stall (paid %d, own %s)" % [paid, str(hunter.get("own", {}))])
	var farmer_like: Dictionary = {"id": "x", "role": "worker", "wage_copper": 21}
	town.yard = {}
	M.drop_catch(town, t, farmer_like, {"raw_meat": 3})
	check(int(town.yard.get("3", 0)) == 3 and int(farmer_like["wage_copper"]) == 21, "not own account: onto the goods piles as before")
	town.wages = 10   # the day's food cap: full price only to a day's wages (food.buy_wage_days 1; 21-day run 98ef17af)
	town.keep = 100
	town.yard = {}
	t["food_buy"] = {}
	var capped: int = TownTrades.town_sell(town, t, hunter, "raw_meat", 10)
	var after: int = TownTrades.town_sell(town, t, hunter, "raw_meat", 4)
	check(capped == 14 and after == 3 and int(t["food_buy"]["spent"]) == 17, "the cap: 3 raw meat at 3 (9 of the 10 copper), 7 at the surplus share (5) = 14; then all 4 at the share = 3 (got %d, %d, %s)" % [capped, after, str(t["food_buy"])])
	town.clock += DAY
	check(is_equal_approx(TownTrades.food_room(town, t), 10.0) and int(t["food_buy"]["spent"]) == 0, "the next day: the full price again to a day's wages (%s)" % str(t["food_buy"]))
	town.clock -= DAY
	town.wages = 1000
	town.keep = 5
	town.larder = []   # the real larder list: raw meat is not on it (no larder need)
	town.yard = {}
	paid = M.drop_catch(town, t, hunter, {"raw_meat": 4})
	check(paid == 15 and int(town.yard.get("3", 0)) == 5 and int(hunter.get("own", {}).get("raw_meat", 0)) == 4,
		"the next catch: yesterday's unsold 5 go to the town first (W 15); raw meat, no larder need, all waits for the stall (paid %d, own %s)" % [paid, str(hunter.get("own", {}))])
	hunter["own"]["turnip"] = 20
	town.clock = 101.0 * DAY + 7.5 * 3600.0
	var npc: Dictionary = {"pos": Vector3(100.0, 0.0, 100.0)}
	check(M.stall_plan(town, t, hunter, npc, false).is_empty() and not hunter.has("market"), "mid-round: no stall")
	var p: Dictionary = M.stall_plan(town, t, hunter, npc, true)
	check(p.get("goal", Vector3.ZERO) == Vector3(11.0, 0.0, 5.0) and hunter.has("market"), "between rounds at 7:30: he takes the stall and walks there (%s)" % str(p))
	npc["pos"] = Vector3(11.0, 0.0, 5.5)
	p = M.stall_plan(town, t, hunter, npc, true)
	check(p.has("face") and int(town.items.stores[50].get("raw_meat", 0)) == 4 and int(town.items.stores[50].get("turnip", 0)) == 20 and (hunter.get("own", {}) as Dictionary).is_empty(),
		"at the stall: his food goes in at M (%s)" % str(town.items.stores[50]))
	town.staff = {"hunter_1": hunter}
	t["staff"] = ["hunter_1"]
	var held: Dictionary = hunter["market"].duplicate(true)
	hunter["market"]["day"] = 100   # his plan did not run since yesterday (sick): the stall is still his
	var free: Array = M.free_stall(town, t)
	check(not hunter.has("market") and free.size() == 2 and int(free[1]) == 50 and int(town.items.stores[50].get("turnip", 0)) == 0,
		"a stall held from an earlier day: the next stall search closes it (his food to the town) and the stall is free (%s)" % str(free))
	town.items.stores[50] = {"raw_meat": 4, "turnip": 20}
	hunter["market"] = held
	town.staff = {}
	t["staff"] = ["a", "b"]
	town.items.stores[50]["turnip"] = 15
	town.items._items[50]["struct"]["stall"]["till"] = 15
	town.yard = {}
	var purse: int = int(hunter.get("purse", 0))
	town.clock = 101.0 * DAY + 13.2 * 3600.0
	check(M.stall_plan(town, t, hunter, npc, true).is_empty() and not hunter.has("market") and int(town.yard.get("1", 0)) == 15 and int(town.yard.get("3", 0)) == 4
		and (hunter.get("own", {}) as Dictionary).values().all(func(n): return int(n) == 0) and int(hunter["purse"]) == purse + 15 + 12 + 30, "13:00: the till (15) to his purse; all unsold food (raw meat 12 at W, turnips 30) to the town: he keeps no stock (yard %s, purse %d)" % [str(town.yard), int(hunter["purse"])])


# F6b: the temple keeper buys pantry food at a stall with the alms, the most kcal a copper first, and carries it to the temple.
func _test_temple(cfg: Dictionary) -> void:
	var town := FakeTown.new()
	town.cfg = cfg.duplicate(true)
	var today: int = 101
	var t: Dictionary = {"id": "tt", "x": 0.0, "z": 0.0, "yard": {}, "funds_copper": 1000, "staff": [], "works": ["market_stall_1"], "temple_alms": 30,
		"market_stall_1": {"state": "build", "id": 50, "at": [40.0, -20.0], "spot": [11.0, 5.0]},
		"jobs": [{"id": "tt_farm0", "kind": "farm", "market": {"stall": 50, "w": "market_stall_1", "stocked": {"turnip": 100, "raw_meat": 4, "potato": 4}, "day": today}}]}
	town.items.stores[50] = {"turnip": 100, "raw_meat": 4, "potato": 4}
	town.items._items[50] = {"struct": {"kind": "sales_stall", "stall": {"prices": {"turnip": 3, "raw_meat": 4, "potato": 3}, "till": 0}}}   # potato: 3 a lot of 2
	var keeper: Dictionary = {"id": "tk", "name": "Ada", "role": "temple_keeper"}
	var home: Vector3 = Vector3(50.0, 0.0, 50.0)
	var npc: Dictionary = {"pos": Vector3(100.0, 0.0, 100.0)}
	town.clock = float(today) * DAY + 6.5 * 3600.0
	check(M.temple_plan(town, t, keeper, npc, home).is_empty() and not keeper.has("temple_buy_day"), "6:30: the market is closed: no trip")
	town.clock = float(today) * DAY + 8.0 * 3600.0
	var p: Dictionary = M.temple_plan(town, t, keeper, npc, home)
	check(p.get("goal", Vector3.ZERO) == Vector3(11.0, 0.0, 5.0) and int(keeper.get("temple_buy_day", -1)) == today, "8:00: the pantry is low, the alms hold 30 copper: she walks to the stocked stall (%s)" % str(p))
	npc["pos"] = Vector3(11.0, 0.0, 5.5)
	p = M.temple_plan(town, t, keeper, npc, home)
	check(p.get("work", false) and int(keeper["temple_buy"]["got"].get("potato", 0)) == 4 and int(keeper["temple_buy"]["got"].get("raw_meat", 0)) == 4 and int(keeper["temple_buy"]["got"].get("turnip", 0)) == 2
		and (keeper["temple_buy"]["got"] as Dictionary).keys()[0] == "potato"
		and int(t["temple_alms"]) == 2 and int(t["funds_copper"]) == 972 and int(town.items._items[50]["struct"]["stall"]["till"]) == 28,
		"at the stall: potatoes first (77 kcal a copper: 3 a lot of 2), raw meat (62), then turnips while the alms pay: 28 copper of alms into the till (%s, alms %d)" % [str(keeper["temple_buy"]["got"]), int(t["temple_alms"])])
	p = M.temple_plan(town, t, keeper, npc, home)
	check(p.get("goal", Vector3.ZERO) == home, "then she carries it to the temple")
	npc["pos"] = home
	p = M.temple_plan(town, t, keeper, npc, home)
	var lots: Array = t.get("temple_pantry", {}).get("lots", [])
	check(p.is_empty() and not keeper.has("temple_buy") and lots.size() == 3 and str(lots[0][0]) == "potato" and int(lots[2][1]) == 2, "at the temple: into the pantry (%s)" % str(lots))
	check(M.temple_plan(town, t, keeper, npc, home).is_empty(), "once a day")
	town.clock += DAY
	t["jobs"][0]["market"]["day"] = today + 1
	t["temple_alms"] = 4
	check(M.temple_plan(town, t, keeper, npc, home).is_empty() and int(keeper["temple_buy_day"]) == today, "under buy_min (5) copper of alms: no trip, the day not used up")

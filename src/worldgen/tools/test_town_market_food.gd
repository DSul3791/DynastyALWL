extends SceneTree

# The morning market's producer stall (food plan F4b; src/stream/town_market_food.gd): the goods the farmer takes (over his winter keep,
# shortest shelf first, up to carry_kg), the price M a lot, the walk to a free built stall, stocking it, close at 13:00 (till to his purse,
# food that spoils within spoil_h to the town, the rest back to his store), one stall a producer, days off. Real vitals.json, spoilage.json
# and town.json market block; a fake town and item server.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_market_food.gd

const M := preload("res://src/stream/town_market_food.gd")
const DAY := 86400.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeTable:
	const ROWS := {"turnip": {"value": 2, "sell_lot": 1}, "lettuce": {"value": 1, "sell_lot": 1}, "raw_meat": {"value": 3, "sell_lot": 1}}

	func entry(id: String) -> Dictionary:
		return ROWS.get(id, {})


class FakeItems:
	@warning_ignore("unused_private_class_variable")
	var _vitals_cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/vitals.json"))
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
		return {"turnip": 1, "lettuce": 2, "raw_meat": 3}.get(item, 0)

	func _season_of(_at: Vector3) -> String:
		return season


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

	func _at_work(_rec: Dictionary, _job: Dictionary) -> bool:
		return at

	func _trade_stations() -> Array:
		return (cfg["works"] as Dictionary).keys().filter(func(w): return (cfg["works"][w] as Dictionary).has("station"))

	func _larder_foods() -> Array:
		return []   # TownMoney.wants: not a larder food, so the town takes all of it at W

	func _yard_count(_t: Dictionary, _item: String) -> int:
		return 0

	func _yard_goods(_t: Dictionary, num: String, n: int) -> void:
		yard[num] = int(yard.get(num, 0)) + n

	func _book(_t: Dictionary, _kind: String, _item: String, _n: int, _who: String, _copper: int) -> void:
		pass

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)


func _init() -> void:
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
		and int(town.items._items[50]["struct"]["stall"]["prices"].get("turnip", 0)) == 3, "at the stall: his goods go in, priced at M (%s)" % str(town.items._items[50]["struct"].get("stall", {})))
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
	print("test_town_market_food: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)

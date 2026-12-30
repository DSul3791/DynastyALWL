extends SceneTree

# The inn's own cache (winter savings W3; src/stream/town_inn_cache.gd): off by default; the 7-day mean of the kitchen's use; the daily fill
# of keeping foods (kcal surplus, a food with no kcal leaves a day's use) and logs (past the logs Tom keeps) at R out of the inn purse; the
# take order (old cache lots, the larder, the rest); the fire's cache log only with no yard log; the want list line; none in hard times.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_inn_cache.gd

const C := preload("res://src/stream/town_inn_cache.gd")
const K := preload("res://src/stream/town_innkeeper.gd")
const DAY := 86400.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeTable:
	func entry(item: String) -> Dictionary:
		return {"wild_carrot_roots": {"value": 2, "sell_lot": 1}, "mint": {"value": 1, "sell_lot": 1}, "softwood_log": {"value": 3, "sell_lot": 1}}.get(item, {"value": 1, "sell_lot": 1})

	func spoilage() -> Dictionary:   # roots 360 h x 4 = 60 days (keep); raw meat 18 x 4 = 3 days (no); mint never spoils
		return {"by_id": {"raw_meat": 18, "mint": 0}, "by_suffix": {"roots": 360}, "gentle_mult": 4}


class FakeItems:
	var table := FakeTable.new()
	var _vitals_cfg: Dictionary = {"food": {"by_id": {"wild_carrot_roots": 100, "raw_meat": 500}}}
	var piles: Dictionary = {7: 12}

	func town_fills(group: String) -> Array:
		return {"roots": ["wild_carrot_roots"], "herbs": ["mint"]}.get(group, [group])

	func town_item_id(kind: int) -> String:
		return "softwood_log" if kind == 90 else ""

	func crew_pile_count(pile: int, _town_id: String) -> int:
		return int(piles.get(pile, 0))

	func crew_pile_take(pile: int, _town_id: String, n: int) -> Array:
		var k: int = mini(n, int(piles.get(pile, 0)))
		piles[pile] = int(piles.get(pile, 0)) - k
		return ["softwood_log", k]


class FakeTown:
	var cfg: Dictionary = {}
	var items := FakeItems.new()
	var clock: float = 10.0 * 3600.0
	var yard: Dictionary = {}
	var logs: Array = []
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false

	func _now() -> float:
		return clock

	func _day(s: float) -> int:
		return int(floor(s / 86400.0))

	func _larder_foods() -> Array:
		return ["wild_carrot_roots", "raw_meat"]

	func _yard_count(_t: Dictionary, id: String) -> int:
		return int(yard.get(id, 0))

	func _yard_take(_t: Dictionary, id: String, n: int) -> int:
		var k: int = mini(n, int(yard.get(id, 0)))
		yard[id] = int(yard.get(id, 0)) - k
		return k

	func _camp_has(_t: Dictionary, _id: String) -> int:
		return 0

	func _camp_take(_t: Dictionary, _id: String, _n: int) -> int:
		return 0

	func _sticks_kept(_t: Dictionary) -> int:
		return 0

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)


func _init() -> void:
	var town := FakeTown.new()
	town.cfg = {"trades": {"markup": 1.2}, "forage": {"meal_items": 4, "full_days": 10}, "inn_staff": {"kitchen": {"log_batches": 4}}}
	town.yard = {"wild_carrot_roots": 300, "mint": 50, "raw_meat": 20}
	var t: Dictionary = {"id": "t1", "staff": ["a"], "inn": {"state": "built"}, "inn_purse": 0,
		"yard": {"pile_order": ["90"], "piles": {"90": 7}}}

	# 1. Off by default: no roll, no fill, no line; the kitchen's use is not counted.
	C.used(town, t, "roots", 3)
	check(C.day(town, t) == 0 and C.line(town, t) == "" and not t["inn"].has("use"), "off by default: nothing")

	# 2. On: the first day only starts the count. A day of use: roots 3, herbs 2, raw meat 1, 8 fire batches.
	town.cfg["inn_cache"] = {"on": true, "days": 14, "min_days": 28, "yard_logs_left": 6}
	check(C.day(town, t) == 0 and int(t["inn"]["use"]["day"]) == 0, "day 0: the count starts, nothing bought")
	C.used(town, t, "roots", 3)
	C.used(town, t, "herbs", 2)
	C.used(town, t, "raw_meat", 1)

	for i in 8:
		C.burned(town, t)

	# 3. Day 1: the means are 3/7, 2/7, 1/7 and 8/7. Roots 14 x 3/7 = 6 (600 kcal of 16000 surplus: larder 40000 less 1 staff x 4 x 10 x 600),
	#    R ceil(6 x 2 x 1.2) = 15; mint 4 (no kcal: 50 less a day's use 1 may go), R ceil(4 x 1.2) = 5; raw meat keeps 3 days: none;
	#    logs ceil(14 x 8/7 / 4) = 4 of 12 less 6 kept, R ceil(4 x 3 x 1.2) = 15.
	town.clock += DAY
	var paid: int = C.day(town, t)
	check(paid == 35 and int(t["inn_purse"]) == -35, "day 1: the inn pays 15 + 5 + 15 out of its purse (%d, purse %d)" % [paid, int(t["inn_purse"])])
	check(C.count(t, "wild_carrot_roots") == 6 and int(town.yard["wild_carrot_roots"]) == 294 and C.count(t, "mint") == 4 and int(town.yard["mint"]) == 46,
		"6 roots and 4 mint out of the larder into the inn's stores")
	check(C.count(t, "raw_meat") == 0 and int(town.yard["raw_meat"]) == 20, "raw meat does not keep: not cached")
	check(int(t["inn"]["cache_logs"]) == 4 and int(town.items.piles[7]) == 8, "4 logs from the yard pile (12, 6 kept)")
	check(C.line(town, t) == "Our own stores: 14 days of food, 14 days of firewood.", "the line: %s" % C.line(town, t))
	check(C.day(town, t) == 0, "the same day: no second fill")

	# 4. The take order: a cache lot past half its shelf (roots 30 days) first; mint never ages: the larder first.
	town.clock += 31.0 * DAY
	K._inn_take(town, t, "roots", 3)
	check(C.count(t, "wild_carrot_roots") == 3 and int(town.yard["wild_carrot_roots"]) == 294, "31 days on: the old cache roots go first (%d cached)" % C.count(t, "wild_carrot_roots"))
	K._inn_take(town, t, "herbs", 2)
	check(C.count(t, "mint") == 4 and int(town.yard["mint"]) == 44, "mint never ages: the larder first")
	town.yard["mint"] = 1
	K._inn_take(town, t, "herbs", 3)
	check(int(town.yard["mint"]) == 0 and C.count(t, "mint") == 2, "the larder short: the rest from the inn's stores")
	check(int(t["inn"]["use"]["today"]["roots"]) == 3 and int(t["inn"]["use"]["today"]["herbs"]) == 5, "the takes count in the day's use")
	check(K._inn_batch_ok(town, t, [["herbs", 2]]) and not K._inn_batch_ok(town, t, [["herbs", 3]]), "the batch check counts the inn's stores (2 mint)")

	# 5. The fire: the yard's log first; with none, a cache log (4 batches), counted as burned.
	t["inn"]["fuel_batches"] = 0
	K._inn_fuel_take(town, t)
	check(int(town.items.piles[7]) == 7 and int(t["inn"]["cache_logs"]) == 4, "a yard log there: the yard's goes in")
	town.items.piles[7] = 0
	t["inn"]["fuel_batches"] = 0
	check(K._inn_fuel_ok(town, t) and K._inn_fuel_take(town, t) and int(t["inn"]["cache_logs"]) == 3 and int(t["inn"]["fuel_batches"]) == 3,
		"no yard log: one of the inn's logs, 3 batches left")
	check(int(t["inn"]["use"]["today"]["_fire"]) == 2, "both batches counted")

	# 6. Hard times black (no larder, no reserve): the roll goes on, no buying.
	town.yard = {}
	town.clock += DAY
	var purse: int = int(t["inn_purse"])
	check(C.day(town, t) == 0 and int(t["inn_purse"]) == purse and int(t["inn"]["use"]["day"]) == town._day(town.clock), "hard times: the day rolls, nothing bought")

	# 7. No kcal surplus: no keeping food with kcal; a food with no kcal still past a day's use.
	var t2: Dictionary = {"id": "t2", "staff": ["a", "b", "c", "d", "e", "f", "g"], "inn": {"state": "built", "use": {"day": 0, "today": {}, "mean": {"roots": 1.0, "herbs": 1.0}}},
		"inn_purse": 0, "yard": {"pile_order": [], "piles": {}}}
	town.yard = {"wild_carrot_roots": 1000, "mint": 20}
	town.clock = 50.0 * DAY + 10.0 * 3600.0
	C.day(town, t2)
	check(C.count(t2, "wild_carrot_roots") == 0 and C.count(t2, "mint") == 12, "larder 100000 under the keep 168000: no roots; mint 14 x 6/7 = 12 (no kcal, 20 less a day's use 1)")

	print("FAILURES: %d" % failures)
	print("test_town_inn_cache: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)

extends SceneTree

# The inn want list and purse (food plan F2; src/stream/town_inn_wants.gd): the list at write_h from the staffed kitchen rows less the
# larder, one row a need group, parts paid at the shop price from the funds above the buy reserve, rows dropped after keep_days, the
# regular supplier and his held row, the purse, the innkeeper's choices. A fake town: the helper takes any town with these members.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_inn_wants.gd

const W := preload("res://src/stream/town_inn_wants.gd")
const DAY := 86400.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeTable:
	const IDS := {1: "blueberries", 2: "raspberries", 3: "perch", 4: "mint", 5: "cloudberries"}

	func number_of(id: String) -> int:
		for n in IDS:
			if IDS[n] == id:
				return n

		return 0

	func entry(item: String) -> Dictionary:
		if item == "cloudberries":
			return {"value": 4, "sell_lot": 250}   # as gathered.json berries: R 0.0192 each

		return {"value": 5, "sell_lot": 1} if item == "perch" else {"value": 1, "sell_lot": 1}   # R: perch 6, a berry 1.2, mint 1.2


class FakeItems:
	var table := FakeTable.new()
	var pack: Dictionary = {}   # peer -> {id: n}
	var coins: Dictionary = {}
	var maker_name: Callable = func(peer: int) -> String: return "Mara" if peer == 1 else "Bo"

	func key_of(peer: int) -> String:
		return "char_%d" % peer

	func town_fills(group: String) -> Array:
		if group == "herbs":
			return ["mint"]

		return ["blueberries", "raspberries", "cloudberries"] if group == "fruit" else [group]

	func count_for(peer: int, id: String, _ready: bool = false) -> int:
		return int(pack.get(peer, {}).get(id, 0))

	func take_from(peer: int, id: String, n: int, _ready: bool = false) -> bool:
		if count_for(peer, id) < n:
			return false

		pack[peer][id] = count_for(peer, id) - n
		return true

	func add_coins(peer: int, n: int, _src: String = "") -> void:
		coins[peer] = int(coins.get(peer, 0)) + n


class FakeTown:
	var cfg: Dictionary = {}
	var items := FakeItems.new()
	var clock: float = 0.0
	var yard: Dictionary = {}   # id -> n
	var camp: Dictionary = {}
	var roles: Dictionary = {"gatherer": 1}
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false
	var logs: Array = []

	func _now() -> float:
		return clock

	func _day(s: float) -> int:
		return int(floor(s / 86400.0))

	func _role_count(_t: Dictionary, role: String) -> int:
		return int(roles.get(role, 0))

	func _yard_count(_t: Dictionary, id: String) -> int:
		return int(yard.get(id, 0))

	func _camp_has(_t: Dictionary, id: String) -> int:
		return int(camp.get(id, 0))

	func _yard_goods(_t: Dictionary, kind: String, n: int) -> void:
		var id: String = str(FakeTable.IDS.get(int(kind), kind))
		yard[id] = int(yard.get(id, 0)) + n

	func _buy_reserve(_t: Dictionary) -> int:
		return 100

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)


func _init() -> void:
	preload("res://src/stream/town_food.gd")._vitals = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()   # food plan N2: town logic runs on pinned food kcal (town_food_pin.gd)
	var town := FakeTown.new()
	town.cfg = {"inn_wants": {"write_h": 13.0, "keep_days": 2, "part_share": 0.25, "supplier_rows": 2, "hold_h": 1.0}, "trades": {"markup": 1.2},
		"inn_staff": {"shop": {"stock_rules": {"fruit_juice": [10, 6], "fish_stew": [10, 6]}},
			"rows": {"fruit_juice": {"trade": "gatherer", "needs": [["fruit", 3]], "gives": 1}, "fish_stew": {"trade": "fisher", "needs": [["perch", 1]], "gives": 2}}}}
	var t: Dictionary = {"id": "t1", "inn": {"state": "built"}, "funds_copper": 500, "yard": {}}

	# 1. No inn: no list. Before write_h: none yet.
	check(W.rows(town, {"inn": {}}).is_empty() and W.line(town, {"inn": {}}) == "Not now, friend.", "no inn: no list")
	town.clock = 10.0 * 3600.0
	check(W.rows(town, t).is_empty() and W.line(town, t).begins_with("I write the list at 13:00"), "10:00: the list is not written yet")

	# 2. 13:00: fruit juice 10 batches x 3 fruit = 30, less 5 on the camp piles; no fisher, so no perch row.
	town.camp["raspberries"] = 5
	town.clock = 13.5 * 3600.0
	var open: Array = W.rows(town, t)
	check(open.size() == 1 and str(open[0]["item"]) == "fruit" and int(open[0]["left"]) == 25, "13:30: one row, 25 fruit (%s)" % str(open))
	check(W.line(town, t).contains("Wanted: 25 fruit"), "the line names the row: %s" % W.line(town, t))

	# 3. A part: 4 blueberries + 3 raspberries at 1.2 = 8.4, paid 8 (rounded down once); 7 of 25 is a part (a quarter, 7). The yard gets them.
	town.items.pack[1] = {"blueberries": 4, "raspberries": 3, "mint": 9}
	var said: String = W.give(town, 1, t)
	check(int(town.items.coins.get(1, 0)) == 8 and int(t["funds_copper"]) == 492 and int(t["inn_purse"]) == -8, "7 fruit paid 8 from the funds and the purse (%s)" % said)
	check(int(town.yard["blueberries"]) == 4 and int(town.yard["raspberries"]) == 3 and int(town.items.pack[1]["mint"]) == 9, "the fruit is on the yard; mint (not listed) stays in the pack")
	check(int(W.rows(town, t)[0]["left"]) == 18 and int(t["inn_wants"]["parts"]["char_1"]) == 1, "18 fruit left; Mara has 1 part")

	# 4. A lot good worth under a copper is not taken. A 1-berry part pays 1 but is no part. The funds above the reserve limit the pay.
	town.items.pack[2] = {"cloudberries": 10}
	check(W.give(town, 2, t).begins_with("That is worth less than a copper") and int(town.items.pack[2]["cloudberries"]) == 10, "10 cloudberries (0.19 copper): refused, kept")
	town.items.pack[2] = {"blueberries": 1}
	W.give(town, 2, t)
	check(int(t["inn_wants"]["parts"].get("char_2", 0)) == 0 and int(W.rows(town, t)[0]["left"]) == 17 and int(town.items.coins[2]) == 1, "a 1-berry part pays 1 but is no part")
	t["funds_copper"] = 110
	town.items.pack[2] = {"blueberries": 20}
	W.give(town, 2, t)
	check(int(town.items.coins[2]) == 1 + 9 and int(town.items.pack[2]["blueberries"]) == 12, "funds 110 over a reserve of 100: 8 berries (9.6) paid 9")
	t["funds_copper"] = 100
	check(W.give(town, 2, t).begins_with("The town has no coin"), "no coin over the reserve: no hand-in")
	t["funds_copper"] = 1000

	# 5. Filled: the row goes. The same day no new list.
	town.items.pack[1] = {"blueberries": 50}
	W.give(town, 1, t)
	check(W.rows(town, t).is_empty() and int(town.items.pack[1]["blueberries"]) == 41 and W.line(town, t).begins_with("The kitchen has what it needs"), "9 fill the row; it goes")
	check(int(t["inn_wants"]["parts"]["char_1"]) == 2 and str(t["inn_wants"]["supplier"].get("name", "")) == "Mara", "2 parts: Mara is the regular supplier")

	# 6. Next day: a fisher now; the new list's first row (fruit) is held for Mara an hour; Bo fills perch.
	town.roles["fisher"] = 1
	town.yard.clear()
	town.camp.clear()
	town.clock = DAY + 13.0 * 3600.0
	open = W.rows(town, t)
	check(open.size() == 2 and str(t["inn_wants"]["held"]) == "fruit" and int(open[1]["left"]) == 5, "day 2: fruit 30 + perch 5 (10 / 2 gives); fruit held (%s)" % str(open))
	check(W.line(town, t).contains("Our supplier: Mara"), "the line names the supplier")
	check(W.give(town, 2, t).begins_with("I keep the first row for our supplier"), "Bo with only fruit: the held row is named")
	town.items.pack[2]["perch"] = 2
	W.give(town, 2, t)
	check(int(town.items.pack[2]["blueberries"]) == 12 and int(town.items.pack[2]["perch"]) == 0 and int(town.items.coins[2]) == 10 + 12, "Bo: the fruit stays held; 2 perch paid 12")
	town.clock += 3700.0
	W.give(town, 2, t)
	check(int(town.items.pack[2]["blueberries"]) == 0, "after hold_h the fruit row is open to all")

	# 7. keep_days from the writing: 47 h on the rows stay; 48 h on they go (write_h 24: no new list).
	town.cfg["inn_wants"]["write_h"] = 24.0
	town.clock = 3.0 * DAY + 12.0 * 3600.0
	check(W.rows(town, t).size() == 2, "day 3, 12:00 (47 h): day 2's rows stay")
	town.clock = 3.0 * DAY + 13.5 * 3600.0
	check(W.rows(town, t).is_empty(), "day 3, 13:30 (48.5 h): day 2's rows are gone")

	# 7b. One item in two groups (mint is "mint" and "herbs"): a stack is planned once. 3 mint: 2 to the first row, 1 to the next.
	t["inn_wants"]["rows"] = [{"item": "mint", "n": 2, "left": 2, "day": 3, "at": town.clock}, {"item": "herbs", "n": 4, "left": 4, "day": 3, "at": town.clock}]
	t["inn_wants"]["held"] = ""
	town.items.pack[3] = {"mint": 3}
	W.give(town, 3, t)
	check(int(town.items.pack[3]["mint"]) == 0 and int(town.items.coins.get(3, 0)) == 3 and W.rows(town, t).size() == 1 and int(W.rows(town, t)[0]["left"]) == 3,
		"3 mint: 2 fill mint, 1 goes to herbs (3.6 paid 3) (%s)" % str(t["inn_wants"]["rows"]))

	# 8. The purse: a larder meal while the inn stands; nothing without larder food.
	t["inn_purse"] = 0
	W.serve(town, t, 16, 5.5)
	W.serve(town, t, 16, 0.0)
	check(int(t["inn_purse"]) == 10, "a meal of 5.5 W: 16 in, 6 out")

	# 9. The innkeeper's tree: the choice after "Something to eat, please."; another role: none.
	var tree: Dictionary = {"nodes": {"post": {"choices": [{"text": "a", "goto": "x"}, {"text": "Something to eat, please.", "goto": "food"}, {"text": "Goodbye.", "goto": "bye"}]}}}
	W.add_choices("innkeeper", tree)
	check(str(tree["nodes"]["post"]["choices"][2]["goto"]) == "inn_wants" and tree["nodes"].has("inn_give"), "the innkeeper's choice sits after the food")
	var other: Dictionary = {"nodes": {"post": {"choices": [{"text": "Goodbye.", "goto": "bye"}]}}}
	W.add_choices("manager", other)
	check((other["nodes"]["post"]["choices"] as Array).size() == 1, "Tom gets no kitchen choice")

	print("test_town_inn_wants: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)

extends SceneTree

# The Store Master's deposit (town_deposit.gd; root-cause plan R6, Dave 30 Dec 2026): a player's drops in the drop-off square, taken up to the
# town's want, flagged first, paid second, at 0.6 of the value, from the till; the rest stays the player's; closed on his day off.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_deposit.gd

const Deposit := preload("res://src/stream/town_deposit.gd")

var failures: int = 0


class FakeTable:
	extends RefCounted

	func entry(id: String) -> Dictionary:
		return {"stone": {"value": 10, "sell_lot": 10}, "log": {"value": 25, "sell_lot": 10}, "copper_ore": {"value": 50, "sell_lot": 10}}.get(id, {})


class FakeItems:
	extends RefCounted
	var table := FakeTable.new()
	var piles: Dictionary = {}   # id -> {item, count, by, x, z}
	var coins: int = 0
	var next_id: int = 100

	func key_of(_peer: int) -> String:
		return "p1"

	func add_coins(_peer: int, copper: int, _why: String) -> void:
		coins += copper

	func crew_pad_goods(inside: Callable, _at: Vector3, _r: float, key: String) -> Array:
		var out: Array = []

		for id in piles:
			var p: Dictionary = piles[id]

			if str(p["by"]) == key and bool(inside.call(float(p["x"]), float(p["z"]))):
				out.append([int(id), str(p["item"]), int(p["count"])])

		return out

	func crew_flag(id: int, n: int, town_id: String) -> int:
		var p: Dictionary = piles[id]

		if n < int(p["count"]):
			p["count"] = int(p["count"]) - n
			var part: Dictionary = p.duplicate()
			part["count"] = n
			part["by"] = town_id
			piles[next_id] = part
			next_id += 1
		else:
			n = int(p["count"])
			p["by"] = town_id

		return n


class FakeGrowth:
	extends RefCounted

	func spend_floor(_t: Dictionary, _days: int, _paid: bool = false) -> int:
		return 100


class FakeTown:
	extends RefCounted
	var items := FakeItems.new()
	var growth := FakeGrowth.new()
	var cfg: Dictionary = {"deposit": {"on": true, "price_share": 0.6}, "works": {"warehouse": {"buys": ["stone", "log", "copper_ore"], "buy_keep": 100, "buy_reserve_days": 3}}}
	var staff: Dictionary = {"sm": {"town": "t1", "name": "Ada", "role": "keeper"}}
	var towns: Dictionary = {}
	var closed: String = ""
	var logs: Array = []
	var _dirty: bool = false

	func town_of(id: String) -> Dictionary:
		return towns.get(id, {})

	func trade_closed(_npc: String) -> String:
		return closed

	func _yard_count(_t: Dictionary, item: String) -> int:
		return 60 if item == "stone" else 0

	func _camp_has(_t: Dictionary, _item: String) -> int:
		return 0

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	var town := FakeTown.new()
	var t: Dictionary = {"id": "t1", "centre": {}, "funds_copper": 1100, "zones": {"dropoff": {"x": 0.0, "z": 0.0, "dir": 0.0, "half_m": 2.5}}}
	town.towns["t1"] = t
	var it: FakeItems = town.items
	it.piles[1] = {"item": "stone", "count": 70, "by": "p1", "x": 1.0, "z": 1.0}       # want 100 - 60 in store = 40
	it.piles[2] = {"item": "log", "count": 20, "by": "p1", "x": -2.0, "z": 2.0}        # want 100
	it.piles[3] = {"item": "log", "count": 30, "by": "p2", "x": 0.0, "z": 0.0}         # another player's: not his to sell
	it.piles[4] = {"item": "copper_ore", "count": 5, "by": "p1", "x": 4.0, "z": 0.0}   # outside the chalk line
	town.closed = "I am off today. Come back tomorrow."
	check(Deposit.deal(town, "sm", 7) == town.closed and it.coins == 0, "closed on his day off: nothing taken")
	town.closed = ""
	var said: String = Deposit.deal(town, "sm", 7)
	# 40 stone x 0.6 copper + 20 logs x 1.5 copper = 24 + 30 = 54.
	check(it.coins == 54 and int(t["funds_copper"]) == 1100 - 54, "paid 0.6 of the value for what the town wants (%d copper; %s)" % [it.coins, said])
	check(str(it.piles[1]["by"]) == "p1" and int(it.piles[1]["count"]) == 30, "stone past the want stays his, on the square")
	var town_stone: int = 0

	for id in it.piles:
		if str(it.piles[id]["by"]) == "t1" and str(it.piles[id]["item"]) == "stone":
			town_stone += int(it.piles[id]["count"])

	check(town_stone == 40 and str(it.piles[2]["by"]) == "t1", "the taken goods are flagged the town's in place")
	check(str(it.piles[3]["by"]) == "p2" and str(it.piles[4]["by"]) == "p1", "another player's drop and a drop outside the line are not taken")
	check(said.contains("still yours"), "he says the rest is still his")
	check(town._dirty and town.logs.size() == 1, "the deal is saved and logged")
	# Again: the goods already taken count against the want, so nothing is paid twice.
	var coins_was: int = it.coins
	Deposit.deal(town, "sm", 7)
	check(it.coins == coins_was and int(it.piles[1]["count"]) == 30, "a second ask takes no more stone: the taken goods still wait on the square")
	# The till: funds over the spend floor (100).
	t["funds_copper"] = 110
	it.piles[9] = {"item": "log", "count": 100, "by": "p1", "x": 0.5, "z": 0.5}
	Deposit.deal(town, "sm", 7)
	check(it.coins - coins_was <= 10 and int(t["funds_copper"]) >= 100, "only what the till pays (%d copper)" % (it.coins - coins_was))
	# One stone pays under a copper: nothing is taken for nothing (review 29a1e803 #6).
	t["funds_copper"] = 1100
	it.piles.clear()
	it.piles[20] = {"item": "stone", "count": 1, "by": "p1", "x": 0.0, "z": 0.0}
	var c0: int = it.coins
	var one: String = Deposit.deal(town, "sm", 7)
	check(str(it.piles[20]["by"]) == "p1" and it.coins == c0 and one.contains("less than a copper"), "a deal under one copper takes nothing (%s)" % one)
	print("test_town_deposit: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)

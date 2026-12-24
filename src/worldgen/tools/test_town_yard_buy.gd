extends SceneTree

# Tom buys logs and stone from players from day 1 (town founding review S4 / F4, 23 Dec 2026; src/stream/town_yard_buy.gd): Tom's two
# choices, the need line, logs onto the yard's piles at value x 0.85, stone onto the camp pile before the yard, the yard's stock as the
# limit, the funds above the buy reserve, reputation once a day, nothing taken for less than a copper. The board's manager hook
# (town_board.gd add_choices and effect) is a patch to that file's owner: /mnt/project-files/yard-buy/town_board_yard_buy.patch.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_yard_buy.gd

const TownScript := preload("res://src/stream/server_town.gd")
const TownYardBuy := preload("res://src/stream/town_yard_buy.gd")
const DIR := "user://test_town_yard_buy"
const DAY := 86400.0

var failures: int = 0
var clock: float = 0.0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class YardTable:
	const IDS := {4: "log", 5: "oak_log", 1: "stone", 900: "log_group"}

	func number_of(id: String) -> int:
		for n in IDS:
			if IDS[n] == id:
				return n

		return 0

	func id_of(number: int) -> String:
		return str(IDS.get(number, ""))

	func group_members(number: int) -> PackedInt32Array:
		return PackedInt32Array([4, 5]) if number == 900 else PackedInt32Array()

	func entry(item: String) -> Dictionary:
		return {"value": 1, "sell_lot": 60} if item == "stone" else {"value": 3, "sell_lot": 1}   # items.json: stone 1 a lot of 60, a log 3


# The player's pack and purse, and the town's piles by id (a log pile's id = its kind's number, a goods pile's = 1000 + number).
class YardItems:
	var pack: Dictionary = {}
	var coins: int = 0
	var rep: Dictionary = {}
	var piles: Dictionary = {}   # pile id -> count
	var table := YardTable.new()
	var refuse: bool = false   # take_from fails (the pack changed between the count and the take)

	func key_of(peer: int) -> String:
		return "char_%d" % peer

	func count_for(_peer: int, id: String, _ready_only: bool = false) -> int:
		return int(pack.get(id, 0))

	func take_from(_peer: int, id: String, n: int, _ready_only: bool = false) -> bool:
		if refuse or int(pack.get(id, 0)) < n:
			return false

		pack[id] = int(pack[id]) - n
		return true

	func add_coins(_peer: int, copper: int, _source: String = "") -> void:
		coins += copper

	func add_rep(_peer: int, id: String, points: int) -> void:
		rep[id] = int(rep.get(id, 0)) + points

	func town_item_id(number: int) -> String:
		return table.id_of(number)

	func town_item_number(id: String) -> int:
		return table.number_of(id)

	func crew_log_hardwood(number: int) -> bool:
		return number == 5

	func crew_pile_logs(_pile: int, _at: Vector3, number: int, count: int, _rot: float, _town: String) -> int:
		piles[number] = int(piles.get(number, 0)) + count
		return number

	func crew_pile_goods(_pile: int, _at: Vector3, number: int, count: int, _town: String) -> int:
		piles[1000 + number] = int(piles.get(1000 + number, 0)) + count
		return 1000 + number

	func crew_pile_count(pile: int, _town: String) -> int:
		return int(piles.get(pile, 0))


func _make() -> Array:
	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.ground_height = func(_x, _z): return 10.0
	town.setup(DIR)
	var fake := YardItems.new()
	town.items = fake
	town.cfg["board"]["crew"]["crews"]["log"]["group"] = "log_group"
	town.cfg["yard_buy"] = {"logs": 40, "stone": 200}
	var t: Dictionary = {"id": "yb", "name": "Ashby", "staff": ["yb_tom"], "funds_copper": 1000, "log": [], "jobs": [], "hall": null, "x": 0.0, "z": 0.0,
		"centre": {"stone": [0.0, 0.0]}, "goods_sold": true}
	town.towns = [t]
	town.staff = {"yb_tom": {"id": "yb_tom", "town": "yb", "name": "Tom", "role": "manager", "wage_copper": 27}}
	return [town, fake, t]


func _test_choices() -> void:
	var town = _make()[0]
	var tree: Dictionary = {"nodes": {"post": {"choices": [{"text": "What do you do here?", "goto": "about"}, {"text": "Goodbye.", "goto": "bye"}]}}}
	TownYardBuy.new(town.board).add_choices(tree)
	var texts: Array = tree["nodes"]["post"]["choices"].map(func(c): return str(c["text"]))
	check(texts.has(TownYardBuy.CHOICE_NEED) and texts.has(TownYardBuy.CHOICE_GIVE) and texts.back() == "Goodbye.", "Tom's talk: the need and the hand-in, before Goodbye (%s)" % str(texts))
	check(tree["nodes"]["yard_give"]["effects"][0]["board"] == "yard_give", "the hand-in node runs the board effect yard_give")


func _test_before_yard() -> void:
	var made: Array = _make()
	var town = made[0]
	var fake: YardItems = made[1]
	var t: Dictionary = made[2]
	var yb = TownYardBuy.new(town.board)
	var said: String = yb.effect(7, t, "yard_need")
	check(said.contains("200 stone") and not said.contains("copper for 10 logs") and said.contains("no yard"), "before the yard: stone only, the need named (%s)" % said)
	fake.pack = {"log": 5, "stone": 30}
	said = yb.effect(7, t, "yard_give")
	check(fake.coins == 0 and int(fake.pack["stone"]) == 30 and int(fake.pack["log"]) == 5 and said.contains("less than a copper"), "30 stone pay under a copper: nothing taken (%s)" % said)
	fake.pack = {"log": 5, "stone": 150}
	said = yb.effect(7, t, "yard_give")
	check(fake.coins == 2 and int(fake.pack["stone"]) == 0 and int(fake.pack["log"]) == 5 and int(fake.piles.get(1001, 0)) == 150 and int(t["funds_copper"]) == 998,
		"150 stone onto the camp pile by the fire for 2 copper; the logs stay (%s, %s)" % [said, str(fake.piles)])
	check(int(fake.rep.get("town:yb", 0)) == 1, "a paid hand-in of 5 or more: +1 town reputation")
	fake.pack = {"stone": 200}
	said = yb.effect(7, t, "yard_give")
	check(int(fake.pack["stone"]) == 200 and int(fake.piles[1001]) == 150 and said.contains("less than a copper"), "the camp pile holds 150: the 50 it lacks pay under a copper, none taken (%s)" % said)
	fake.piles[1001] = 50
	said = yb.effect(7, t, "yard_give")
	check(int(fake.pack["stone"]) == 50 and int(fake.piles[1001]) == 200 and fake.coins == 4, "150 more taken up to the stock of 200 (%s)" % said)
	check(int(fake.rep.get("town:yb", 0)) == 1, "reputation once a day")
	fake.pack = {"stone": 100}
	said = yb.effect(7, t, "yard_give")
	check(int(fake.pack["stone"]) == 100 and said.contains("full"), "a full stock: nothing taken (%s)" % said)


func _test_yard() -> void:
	var made: Array = _make()
	var town = made[0]
	var fake: YardItems = made[1]
	var t: Dictionary = made[2]
	t["yard"] = {"x": 0.0, "z": 0.0, "dir": 0.0, "half_w": 15.0, "half_l": 20.0, "piles": {}}
	var yb = TownYardBuy.new(town.board)
	var said: String = yb.effect(7, t, "yard_need")
	check(said.contains("40 logs") and said.contains("25 copper for 10 logs") and said.contains("200 stone"), "with the yard: logs and stone, the log price (%s)" % said)
	fake.pack = {"log": 30, "oak_log": 20}
	said = yb.effect(7, t, "yard_give")
	check(int(fake.piles.get(4, 0)) == 30 and int(fake.piles.get(5, 0)) == 10 and int(fake.pack["oak_log"]) == 10 and fake.coins == 102 and int(t["funds_copper"]) == 898,
		"40 logs onto their kinds' piles at 2.55 = 102 copper; 10 oak logs stay (%s, %s)" % [said, str(fake.piles)])
	fake.pack["log"] = 5
	said = yb.effect(7, t, "yard_give")
	check(int(fake.pack["log"]) == 5 and said.contains("nothing the yard needs") and said.contains("200 stone"), "the yard holds 40 logs: no more taken; Tom names what it still needs (%s)" % said)
	town.items.piles[4] = 20   # the crews built with 20 of them
	clock += DAY
	t["funds_copper"] = 10 + town._buy_reserve(t)
	said = yb.effect(7, t, "yard_give")
	check(fake.coins == 109 and int(fake.pack["log"]) == 2 and int(t["funds_copper"]) == town._buy_reserve(t) + 3, "10 copper above the reserve pay 3 logs: 7 copper (%s)" % said)
	t["funds_copper"] = town._buy_reserve(t)
	said = yb.effect(7, t, "yard_give")
	check(said.contains("no coin") and int(fake.pack["log"]) == 2, "no funds above the reserve: nothing taken (%s)" % said)
	t["funds_copper"] = 1000
	fake.refuse = true
	var before: int = fake.coins
	said = yb.effect(7, t, "yard_give")
	check(fake.coins == before, "a take that fails pays nothing (%s)" % said)
	fake.refuse = false
	said = yb.effect(7, t, "yard_other")
	check(said.begins_with("Not now"), "an unknown request gets nothing (%s)" % said)


func _test_no_profit() -> void:
	var coins: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/coins.json"))["trade"]
	var town = _make()[0]
	check(float(town.cfg["board"]["crew"]["pay_mult"]) < float(coins["min_sell"]) * float(coins["stock"]["supply_min"]), "Tom pays under every trader's lowest price (no buy-and-hand-in profit)")


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp"]:
		DirAccess.remove_absolute(DIR.path_join(f))

	clock = 300.0 * DAY + 9.0 * 3600.0
	_test_choices()
	_test_before_yard()
	_test_yard()
	_test_no_profit()
	print("test_town_yard_buy: %d failures" % failures)
	quit(1 if failures > 0 else 0)

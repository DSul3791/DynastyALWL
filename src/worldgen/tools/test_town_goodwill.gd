extends SceneTree

# Goodwill (food plan F6a; src/stream/town_goodwill.gd): each NPC's share, food gifts to the temple pantry with the part carried, coin gifts
# from the day's purse and account gain (none on an overdraft), the free bowl off the pantry, old lots and overflow to the yard larder.
# Real vitals.json (kcal), spoilage.json and town.json goodwill block; a fake town.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_goodwill.gd

const G := preload("res://src/stream/town_goodwill.gd")
const TownReserve := preload("res://src/stream/town_reserve.gd")
const DAY := 86400.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeItems:
	@warning_ignore("unused_private_class_variable")
	var _vitals_cfg: Dictionary = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()

	func town_item_number(item: String) -> int:
		return {"turnip": 1, "raw_meat": 3, "rabbit_hide": 4}.get(item, 0)


class FakeTown:
	var cfg: Dictionary = {}
	var items = FakeItems.new()   # untyped: the food gift test puts GiftItems here
	var staff: Dictionary = {}
	var clock: float = 100.0 * 86400.0
	var logs: Array = []
	var yard: Dictionary = {}
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false

	func _now() -> float:
		return clock

	func _day(s: float) -> int:
		return int(floor(s / 86400.0))

	func _yard_goods(_t: Dictionary, num: String, n: int) -> void:
		yard[num] = int(yard.get(num, 0)) + n

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)


func _init() -> void:
	preload("res://src/stream/town_food.gd")._vitals = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()   # food plan N2: town logic runs on pinned food kcal (town_food_pin.gd)
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town.json"))
	var town := FakeTown.new()
	town.cfg = cfg
	var gc: Dictionary = cfg["goodwill"]
	check(float(gc["share_lo"]) == 0.075 and float(gc["share_hi"]) == 0.125, "town.json: goodwill from 7.5% to 12.5% (Dave 29 Dec 2026: everyone gives when they can)")
	var hunter: Dictionary = {"id": "hunter_1", "name": "Cadoc", "role": "hunter", "purse": 0}
	var s: float = G.share(town, hunter)
	var lo: float = 1.0
	var hi: float = 0.0

	for i in 50:
		var x: float = G.share(town, {"id": "npc_%d" % i})
		lo = minf(lo, x)
		hi = maxf(hi, x)

	check(s >= 0.075 and s <= 0.125 and G.share(town, {"id": "hunter_1"}) == s and hi - lo > 0.02, "each NPC's share is his own, fixed by his id, within the range (%.3f; 50 NPCs %.3f to %.3f)" % [s, lo, hi])
	var t: Dictionary = {"id": "tt", "staff": ["hunter_1"], "funds_copper": 1000, "works": []}
	town.staff = {"hunter_1": hunter}
	var gave: int = G.give_kind(town, t, hunter, "raw_meat", 20)
	var due: float = 20.0 * s
	check(gave == floori(due + 0.0001) and int(t["temple_pantry"]["lots"][0][1]) == gave and str(t["temple_pantry"]["lots"][0][0]) == "raw_meat",
		"a catch of 20 raw meat: his share in whole items to the temple pantry, also before the temple stands (gave %d)" % gave)
	var gave2: int = G.give_kind(town, t, hunter, "raw_meat", 20)
	check(gave + gave2 == floori(2.0 * due + 0.0001) and (t["temple_pantry"]["lots"] as Array).size() == 1, "the part of an item carries to the next gift; the same day's lot grows (%d + %d)" % [gave, gave2])
	check(G.give_kind(town, t, hunter, "rabbit_hide", 10) == 0, "no gift of goods that are not food")
	var kcal: int = G.pantry_kcal(town, t)
	check(kcal == (gave + gave2) * 250, "the pantry holds %d kcal" % kcal)
	check(int(t.get("food_book", {}).get("pantry_in", 0)) == kcal, "the admin report's book counts the gifts into the pantry")
	# The bowl: 600 kcal of whole items, oldest first.
	t["temple_pantry"]["lots"] = [["raw_meat", 3, 100], ["turnip", 20, 100]]
	check(G.take_bowl(town, t) and str(t["temple_pantry"]["lots"][0][0]) == "turnip" and int(t["temple_pantry"]["lots"][0][1]) == 20, "a bowl: 3 raw meat (750 kcal) off the oldest lot (%s)" % str(t["temple_pantry"]["lots"]))
	check(G.take_bowl(town, t) and int(t["temple_pantry"]["lots"][0][1]) == 9, "the next bowl: 11 turnips of 55 kcal (%s)" % str(t["temple_pantry"]["lots"]))
	check(not G.take_bowl(town, t) and int(t["temple_pantry"]["lots"][0][1]) == 9, "9 turnips (495 kcal) are not a bowl: the larder's turn (town_temple.gd)")
	check(int(t.get("food_book", {}).get("pantry_out", 0)) == 750 + 605, "the admin report's book: the two bowls' 1,355 kcal out of the pantry (%s)" % str(t.get("food_book", {})))
	t["food_book"]["days"] = 7
	G.roll_book(town, t)
	G.book(t, "alms_in", 4)
	check(int(t["food_book"]["days"]) == 1 and int(t["food_book"].get("alms_in", 0)) == 4 and not t["food_book"].has("pantry_out"), "after 7 days a new book; the day's alms go in it")
	# Coin: the day's gain of his purse and his town account. The hunter gives in kind, not again in coin from his sales.
	hunter["purse"] = 200
	G.day(town, t)
	check(not t.has("temple_alms") and int(hunter["purse"]) == 200, "a producer (the hunter): no coin gift from his sales")
	var baker: Dictionary = {"id": "baker_1", "name": "Marga", "role": "baker", "purse": 0}
	town.staff["baker_1"] = baker
	t["staff"] = ["baker_1"]
	var sb: float = G.share(town, baker)
	t["temple_pantry"]["lots"] = []
	town.logs = []
	G.day(town, t)
	check(int(baker["gw_bal"]) == 0 and not t.has("temple_alms") and not t.has("goodwill_day"), "the first day: the mark only; the day's gift count is cleared")
	town.logs = []
	baker["purse"] = 200
	t["food_book"] = {"days": 7}
	G.day(town, t)
	var c: int = floori(200.0 * sb + 0.0001)
	check(int(t["food_book"]["days"]) == 1 and int(t["food_book"].get("alms_in", 0)) == c, "a new book on the 8th day, and that day's alms are in it (%s)" % str(t["food_book"]))
	check(int(t["temple_alms"]) == c and int(baker["purse"]) == 200 - c and int(t["funds_copper"]) == 1000 + c and int(baker["gw_bal"]) == 200 - c,
		"the baker's day gain of 200: his share (%d) from his purse into the funds as the temple's alms (purse %d)" % [c, int(baker["purse"])])
	check(town.logs.size() == 1 and str(town.logs[0]).contains("%d copper to the temple alms" % c), "the log says so (%s)" % str(town.logs))
	G.day(town, t)
	check(int(t["temple_alms"]) == c, "no gain: no gift")
	baker["purse"] = -50
	baker["gw_bal"] = -50
	baker["gw_coin"] = 0.0
	G.day(town, t)
	baker["purse"] = -10
	G.day(town, t)
	check(int(t["temple_alms"]) == c and int(baker["purse"]) == -10, "on the overdraft (-50 to -10): he cannot give, nothing goes")
	var worker: Dictionary = {"id": "w_1", "role": "worker", "account_copper": 10, "gw_bal": 10}
	town.staff["w_1"] = worker
	t["staff"] = ["baker_1", "w_1"]
	worker["account_copper"] = 110
	var funds: int = int(t["funds_copper"])
	G.day(town, t)
	var cw: int = floori(100.0 * G.share(town, worker) + 0.0001)
	check(int(worker["account_copper"]) == 110 - cw and int(worker["account_out"]) == cw and int(t["funds_copper"]) == funds and int(t["temple_alms"]) == c + cw,
		"a worker's account gain of 100: his share off his credit (account_out), the funds unchanged (alms %d)" % int(t["temple_alms"]))
	var gifts: int = 0
	worker["gw_coin"] = 0.0

	for i in 10:   # 3 copper a day left over: under 1 copper of share a day, but it adds up
		worker["account_copper"] = int(worker["account_copper"]) + 3
		var before: int = int(t["temple_alms"])
		G.day(town, t)
		gifts += int(t["temple_alms"]) - before

	check(gifts == floori(30.0 * G.share(town, worker) + 0.0001) and gifts >= 2, "small gains: the part of a copper carries, so he gives in time (%d copper in 10 days)" % gifts)
	# The pantry's old lots and its overflow go to the yard larder.
	var shelf: float = TownReserve.shelf_h(town, "raw_meat")
	var old_day: int = 100 - ceili(shelf * float(gc["rotate_share"]) / 24.0)
	t["temple_pantry"] = {"lots": [["raw_meat", 4, old_day], ["raw_meat", 2, 100], ["turnip", 10, 90]]}
	town.yard = {}
	G.day(town, t)
	check(int(town.yard.get("3", 0)) == 4 and (t["temple_pantry"]["lots"] as Array).size() == 2 and int(town.yard.get("1", 0)) == 0,
		"raw meat past half its shelf life (%.0f h) goes to the yard larder; turnips (no shelf life) stay (yard %s)" % [shelf, str(town.yard)])
	gc["pantry_days"] = 1
	gc["bowls_a_day"] = 1
	t["temple_pantry"] = {"lots": [["turnip", 100, 99], ["raw_meat", 2, 100]]}
	town.yard = {}
	G.day(town, t)
	check(G.pantry_kcal(town, t) == 555 and int(town.yard.get("1", 0)) == 99,
		"over 1 day of 1 bowl (600 kcal; 6,000 held): 99 of the oldest turnips go to the yard first (yard %s, pantry %s)" % [str(town.yard), str(t["temple_pantry"])])
	check(int(town.yard.get("3", 0)) == 0 and int(t["temple_pantry"]["lots"][-1][1]) == 2, "the newer raw meat stays")
	_test_food_gift(cfg)
	print("test_town_goodwill: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)


class GiftTable:
	const IDS := {1: "turnip", 3: "raw_meat", 7: "rabbit_hide", 9: "flatbread"}

	func id_of(number: int) -> String:
		return IDS.get(number, "")

	func number_of(id: String) -> int:
		for n in IDS:
			if IDS[n] == id:
				return n
		return 0

	func name_of(number: int) -> String:
		return id_of(number).capitalize()

	func freshness(number: int, age: int) -> float:
		return 1.0 - float(age) / 100.0 if number != 7 else 1.0


class GiftInv:
	var numbers: PackedInt32Array = PackedInt32Array([1, 3, 7, 9])
	var counts: PackedInt32Array = PackedInt32Array([30, 2, 1, 5])
	var wear: PackedInt32Array = PackedInt32Array([0, 0, 0, 80])   # the flatbread is stale: 20% fresh (420 kcal each: the biggest stack)

	var maturing: int = -1   # a slot whose batch is still maturing (a sealed crock)

	func maturing_at(i: int) -> bool:
		return i == maturing


class GiftItems:
	@warning_ignore("unused_private_class_variable")
	var _vitals_cfg: Dictionary = preload("res://src/worldgen/tools/town_food_pin.gd").vitals()
	var table := GiftTable.new()
	var inv := GiftInv.new()
	var rep: int = 0
	var group_rep: int = 0

	func town_item_number(item: String) -> int:
		return table.number_of(item)

	func inventory_of(_peer: int):
		return inv

	func take_from(_peer: int, id: String, count: int, _ready_only: bool = false) -> bool:
		var n: int = table.number_of(id)

		for i in inv.numbers.size():
			if inv.numbers[i] == n and inv.counts[i] >= count:
				inv.counts[i] -= count
				return true

		return false

	func add_rep(_peer: int, _npc: String, n: int) -> void:
		rep += n

	func add_group_rep(_peer: int, _group: String, n: int) -> void:
		group_rep += n


# F6b: a player's food gift at the temple: up to one ration of his fresh food (most kcal a stack first) into the pantry; stale food refused;
# a full ration raises his temple standing once a game day.
func _test_food_gift(cfg: Dictionary) -> void:
	var town := FakeTown.new()
	town.cfg = cfg
	var gi := GiftItems.new()
	town.items = gi
	var temple = preload("res://src/stream/town_temple.gd").new(town)
	var t: Dictionary = {"id": "tt", "staff": [], "works": ["temple"]}
	var row: Dictionary = {}
	var book: Dictionary = {}
	var ration: int = preload("res://src/stream/town_food.gd").ration_kcal(town)
	var said: String = temple._food_gift(1, "tk", t, row, book, "p1")
	var lots: Array = t.get("temple_pantry", {}).get("lots", [])
	var kcal: int = G.pantry_kcal(town, t)
	check(kcal >= ration and kcal < ration + 55 and str(lots[0][0]) == "turnip" and int(gi.inv.counts[3]) == 5 and int(gi.inv.counts[2]) == 1,
		"up to one ration (%d kcal): the turnips first (the most kcal a stack), the stale flatbread (the biggest stack) and the hide stay (%s; %s)" % [ration, str(lots), said])
	check(gi.group_rep == 1 and gi.rep == 1 and int(row.get("temple_day", -1)) == 100, "a full ration: his temple standing rises once a game day")
	gi.inv.counts = PackedInt32Array([30, 2, 1, 5])
	temple._food_gift(1, "tk", t, row, book, "p1")
	check(gi.group_rep == 1 and G.pantry_kcal(town, t) >= 2 * ration, "a second full ration the same day: into the pantry, no more standing")
	gi.inv.numbers = PackedInt32Array([1, 3, 7, 1])
	gi.inv.counts = PackedInt32Array([30, 0, 1, 5])
	gi.inv.wear = PackedInt32Array([0, 0, 0, 80])
	said = temple._food_gift(1, "tk", t, row, book, "p1")
	check(said.contains("only fresh food") and int(gi.inv.counts[0]) == 30, "a fresh stack of turnips beside a stale one: the item is refused (take_from could take the stale one) (%s)" % said)
	gi.inv.counts = PackedInt32Array([30, 0, 1, 0])
	gi.inv.maturing = 0
	said = temple._food_gift(1, "tk", t, row, book, "p1")
	check(said.contains("only fresh food") and int(gi.inv.counts[0]) == 30, "a maturing batch: refused (%s)" % said)
	gi.inv.maturing = -1
	gi.inv.numbers = PackedInt32Array([1, 3, 7, 9])
	gi.inv.counts = PackedInt32Array([0, 0, 1, 5])
	said = temple._food_gift(1, "tk", t, row, book, "p1")
	check(said.contains("only fresh food") and int(gi.inv.counts[3]) == 5, "only stale flatbread and a hide: refused (%s)" % said)

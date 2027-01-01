extends SceneTree

# Players as NPC friends (npc_player_friends.gd; plan TOWN_HALL_TO_DAY21_PLAN.md E5, E6, PR-C): company from a player seated beside a seated
# NPC (+1 a game hour, at most +5 a day); "Have some of my food." once a day for each NPC, 200+ kcal, never a food that harms (raw, rotten,
# stale), refused when he is full.
#   godot --headless --path . --script res://src/worldgen/tools/test_npc_player_friends.gd

const PF := preload("res://src/stream/npc_player_friends.gd")
const Inventory := preload("res://src/shared/inventory.gd")
const VitalsRules := preload("res://src/shared/vitals_rules.gd")
const DAY_S := 86400.0

var failures: int = 0


class FakeTable:
	extends RefCounted
	var ids: Dictionary = {1: "raw_meat", 2: "roast_meat", 3: "rotten_food", 4: "blueberries", 5: "salmon"}
	var fresh: Dictionary = {}   # number -> freshness (default 1)

	func id_of(n: int) -> String:
		return str(ids.get(n, ""))

	func number_of(id: String) -> int:
		for k in ids:
			if ids[k] == id:
				return int(k)

		return 0

	func entry(_id: String) -> Dictionary:
		return {"kind": "food"}

	func spoilage() -> Dictionary:
		return {"rotten_item": "rotten_food"}

	func freshness(n: int, _wear: int) -> float:
		return float(fresh.get(n, 1.0))

	func stack_of(_n: int) -> int:
		return 99


class FakeItems:
	extends RefCounted
	var table := FakeTable.new()
	var _vitals_cfg: Dictionary = VitalsRules.load_config()
	var _stance: Dictionary = {}
	var peers: Dictionary = {}   # peer -> position
	var inv = null
	var _dirty: bool = false
	var _raw: Dictionary = {}

	func _init() -> void:
		inv = Inventory.new(table, 20)
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/cooking.json"))
		_raw = parsed.get("raw_sick", {}).get("by_id", {})

	func _raw_hours(id: String) -> float:
		return float(_raw.get(id, 0.0))   # by_id only: the test foods need no suffix rows

	func peer_ids() -> Array:
		return peers.keys()

	func position_of(peer: int) -> Variant:
		return peers.get(peer)

	func key_of(peer: int) -> String:
		return "char_%d" % peer

	func _shown_name(_peer: int) -> String:
		return "Mara"

	func inventory_of(_peer: int):
		return inv

	func _snapshot(_inv) -> Array:
		return []

	func _send_changes(_peer: int, _inv, _before: Array) -> void:
		pass


class FakeNpcs:
	extends RefCounted
	var npcs: Dictionary = {"w1": {"pos": Vector3.ZERO}}


class FakeTown:
	extends RefCounted
	var items := FakeItems.new()
	var npcs := FakeNpcs.new()
	var staff: Dictionary = {"w1": {"id": "w1", "town": "t1", "name": "Bram", "needs": {"food": 50.0}}}
	var towns: Dictionary = {"t1": {"id": "t1"}}
	var now: float = 20.0 * 3600.0
	var _dirty: bool = false

	func _now() -> float:
		return now

	func _day(s: float) -> int:
		return int(floor(s / DAY_S))

	func town_of(id: String) -> Dictionary:
		return towns.get(id, {})


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func _initialize() -> void:
	_test_company()
	_test_gift()
	_test_unsafe()
	print("test_npc_player_friends: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)


func _test_company() -> void:
	var town := FakeTown.new()
	var rec: Dictionary = town.staff["w1"]
	town.items.peers = {1: Vector3(1.5, 0, 0), 2: Vector3(1.0, 0, 0), 3: Vector3(3.0, 0, 0)}
	town.items._stance = {1: 2, 2: 0, 3: 2}   # 1 sits beside him; 2 stands beside him; 3 sits too far
	PF.company(town, rec, 0.25)
	check(is_equal_approx(PF.liking(rec, "char_1"), 30.25), "a player seated within 2 m: +1 a game hour (%s)" % str(rec.get("players")))
	check(PF.liking(rec, "char_2") == 0.0 and PF.liking(rec, "char_3") == 0.0, "standing beside him or seated 3 m off: no company")

	for i in 40:
		PF.company(town, rec, 0.25)

	check(is_equal_approx(PF.liking(rec, "char_1"), 35.0), "at most +5 a day from company (%s)" % str(PF.liking(rec, "char_1")))
	town.now += 3.0 * DAY_S
	PF.company(town, rec, 0.25)
	check(is_equal_approx(PF.liking(rec, "char_1"), 32.25), "3 days apart: -3, then a new day's company (%s)" % str(PF.liking(rec, "char_1")))
	check(not rec.has("known"), "players stay out of rec.known (an NPC friend is never pushed out)")


func _test_gift() -> void:
	var town := FakeTown.new()
	var rec: Dictionary = town.staff["w1"]
	var inv = town.items.inv
	inv.add(1, 2, 0, {}, 10)   # raw meat: must be cooked
	inv.add(3, 1, 0, {}, 11)   # rotten food
	inv.add(4, 50, 0, {}, 12)  # 50 blueberries: 50 kcal, under 200
	inv.add(2, 3, 0, {}, 13)   # roast meat
	var said: String = PF.share(town, 1, "w1")
	check(said.contains("Mara"), "he thanks the giver by name: %s" % said)
	check(inv.count_of(2) == 2 and inv.count_of(1) == 2 and inv.count_of(3) == 1 and inv.count_of(4) == 50, "one roast meat taken; the raw, rotten and too-small foods stay")
	var kcal: float = float(VitalsRules.food_value("roast_meat", town.items._vitals_cfg))
	check(is_equal_approx(float(rec["needs"]["food"]), minf(50.0 + kcal / 20.0, 100.0)), "his food need fills by the kcal (%s)" % str(rec["needs"]))
	check(is_equal_approx(PF.liking(rec, "char_1"), 33.0), "a gift adds liking +3")
	check(int(town.towns["t1"].get("gifts_shared", 0)) == 1, "the town counts the gift")
	rec["needs"]["food"] = 10.0
	said = PF.share(town, 2, "w1")
	check(said.contains("today already") and inv.count_of(2) == 2, "one gift a day for each NPC, from any player: %s" % said)
	town.now += DAY_S
	rec["needs"]["food"] = 85.0
	said = PF.share(town, 1, "w1")
	check(said.contains("full") and inv.count_of(2) == 2 and is_equal_approx(PF.liking(rec, "char_1"), 33.0), "a full NPC says so and takes nothing: %s" % said)


func _test_unsafe() -> void:
	var town := FakeTown.new()
	var rec: Dictionary = town.staff["w1"]
	var inv = town.items.inv
	inv.add(1, 5, 0, {}, 10)   # raw meat
	inv.add(5, 5, 0, {}, 11)   # raw salmon
	inv.add(3, 5, 0, {}, 12)   # rotten food
	inv.add(2, 1, 0, {}, 13)   # roast meat, but stale
	town.items.table.fresh = {2: 0.1}
	var said: String = PF.share(town, 1, "w1")
	check(said.contains("safe to eat") and inv.count_of(1) == 5 and inv.count_of(5) == 5 and inv.count_of(2) == 1, "only raw, rotten or stale food: nothing taken: %s" % said)
	check(not rec.has("gift_day") and is_equal_approx(float(rec["needs"]["food"]), 50.0), "no gift is marked and the need stays")
	check(not PF.safe(town.items, 1, 0) and not PF.safe(town.items, 3, 0) and not PF.safe(town.items, 5, 0) and PF.safe(town.items, 4, 0), "safe: blueberries yes; raw meat, rotten food and raw fish no")

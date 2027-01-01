extends SceneTree

# Players as NPC friends (npc_player_friends.gd; plan TOWN_HALL_TO_DAY21_PLAN.md E5, E6, PR-C): company from a player seated beside a seated
# NPC (+1 a game hour, at most +5 a day); "Have some of my food." once a day for each NPC, 200+ kcal, never a food that harms (raw, rotten,
# stale), refused when he is full.
#   godot --headless --path . --script res://src/worldgen/tools/test_npc_player_friends.gd

const PF := preload("res://src/stream/npc_player_friends.gd")
const Inventory := preload("res://src/shared/inventory.gd")
const VitalsRules := preload("res://src/shared/vitals_rules.gd")
const DAY_S := 86400.0
const ItemTable := preload("res://src/shared/item_table.gd")
const Board := preload("res://src/stream/town_board.gd")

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

	# What Inventory asks the real ItemTable when stacks join or count (Lane B 7fd6be30: wood_class was missing).
	func wood_class(_n: int) -> String:
		return ""

	func wet_wood() -> Dictionary:
		return {}

	func shelf_units(_n: int) -> int:
		return 0

	func group_members(_n: int) -> PackedInt32Array:
		return PackedInt32Array()

	func container_cap(_n: int) -> int:
		return 0


class FakeItems:
	extends RefCounted
	var table = FakeTable.new()
	var _unfit: Dictionary = {}
	var _vitals_cfg: Dictionary = VitalsRules.load_config()
	var _stance: Dictionary = {}
	var peers: Dictionary = {}   # peer -> position
	var inv = null
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false
	var _raw: Dictionary = {}
	var _asleep: Dictionary = {}
	var _voice_at: Dictionary = {}   # peer -> guide clock s of the last thought
	var clock: float = 0.0

	func _guide_now() -> float:
		return clock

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

	var states: Dictionary = {}   # peer -> goal state ({"hints_seen": {...}})
	var thoughts: Array = []      # [peer, text, kind]

	func _goal_state_of(peer: int) -> Dictionary:
		return states.get(peer, {})

	func _send_thought(peer: int, text: String, kind: String) -> void:
		thoughts.append([peer, text, kind])


class FakeNpcs:
	extends RefCounted
	var npcs: Dictionary = {"w1": {"pos": Vector3.ZERO}}


class FakeTown:
	extends RefCounted
	var items := FakeItems.new()
	var npcs := FakeNpcs.new()
	var staff: Dictionary = {"w1": {"id": "w1", "town": "t1", "name": "Bram", "needs": {"food": 50.0}, "sat": [20.0 * 3600.0, "fire"]}}
	var towns: Dictionary = {"t1": {"id": "t1"}}
	var now: float = 20.0 * 3600.0
	@warning_ignore("unused_private_class_variable")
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
	_test_real_foods()
	_test_talk()
	_test_town_hint()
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
	check(is_equal_approx(PF.liking(rec, "char_1", town._day(town.now) + 10), 22.25), "read 10 days later, the liking shows the fade")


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
	rec["sat"] = [town.now, "fire"]
	rec["needs"]["food"] = 85.0
	said = PF.share(town, 1, "w1")
	check(said.contains("full") and inv.count_of(2) == 2 and is_equal_approx(PF.liking(rec, "char_1"), 33.0), "a full NPC says so and takes nothing: %s" % said)
	rec["needs"]["food"] = 10.0
	town.now += 3600.0   # an hour later: not seated now (at work)
	said = PF.share(town, 1, "w1")
	check(said.contains("evening") and inv.count_of(2) == 2, "he takes a gift only while seated at the fire or the inn: %s" % said)
	inv.add(2, 5, 0, {}, 0)   # more roast meat (it joins the stack), then marked favourite
	rec["sat"] = [town.now, "fire"]

	for i in inv.slot_count:
		if int(inv.numbers[i]) == 2:
			inv.set_fav(i, true)   # every roast stack a favourite

	said = PF.share(town, 1, "w1")
	check(said.contains("safe to eat") and inv.count_of(2) == 7, "a favourite stack is never given: %s" % said)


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


# The real item table and poisonous-plant list: berries and roots (kind material) can be given; wolfsbane roots (110 kcal) and raw meat never.
func _test_real_foods() -> void:
	var items := FakeItems.new()
	items.table = ItemTable.load_default()
	var unfit: Dictionary = {}
	var flora: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/flora.json"))

	for entry in flora["entries"]:
		if (entry.get("uses", []) as Array).has("poison"):
			for y in entry.get("yields", []):
				unfit[str(y)] = true

	items._unfit = unfit
	var n := func(id: String) -> int: return int(items.table.number_of(id))
	check(n.call("blueberries") > 0 and PF.safe(items, n.call("blueberries"), 0), "blueberries (kind material) are safe to give")
	check(n.call("wolfsbane_roots") > 0 and not PF.safe(items, n.call("wolfsbane_roots"), 0), "wolfsbane roots are never given")
	check(not PF.safe(items, n.call("raw_meat"), 0) and PF.safe(items, n.call("roast_meat"), 0), "raw meat never; roast meat yes")


# The talk: every player sees one "How are you today?" (the Friend's or its twin), and both go on to "Have some of my food."
func _test_talk() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town_talk.json"))
	var tree: Dictionary = (parsed["roles"]["manager"] as Dictionary).duplicate(true)
	var before: int = (tree["nodes"]["post"]["choices"] as Array).size()
	var host := RefCounted.new()
	var board = Board.new(host)
	var choices: Array = tree["nodes"]["post"]["choices"]
	board._add_share(tree, choices, [{"text": "Goodbye.", "goto": "bye"}])
	var hows: Array = choices.filter(func(c): return str(c["text"]).begins_with("How are you"))
	check(hows.size() == 2 and choices.size() == before + 1, "Tom's page: the Friend's choice and its twin (%s)" % str(hows))
	check(bool(hows[0]["if"]["friend_gift_ready"]) != bool(hows[1]["if"]["friend_gift_ready"]) and hows[1]["if"].get("amends_owed") == false, "the twin shows when the Friend's does not; Tom's amends rule stays")
	check(str(tree["nodes"]["how_needs"]["choices"][0]["goto"]) == "share_food" and str(tree["nodes"]["friend_gift"]["choices"][0]["goto"]) == "share_food" and not tree["nodes"]["friend_gift"].has("end"), "both answers go on to the food gift")
	check(tree["nodes"]["share_food"]["effects"][0]["board"] == "share", "the food choice runs the board effect share")


# First-hour cure 1: a new player near the town manager hears once that there is a town (after the hello); never far off, never twice.
func _test_town_hint() -> void:
	var town := FakeTown.new()
	town.staff["m1"] = {"id": "m1", "town": "t1", "name": "Tom", "role": "manager"}
	town.npcs.npcs["m1"] = {"pos": Vector3.ZERO}
	town.items.peers = {1: Vector3(10, 0, 0), 2: Vector3(50, 0, 0), 3: Vector3(5, 0, 0)}
	var now: float = Time.get_unix_time_from_system()
	town.items.states = {1: {"hints_seen": {"inner_voice_hello": 1}}, 2: {"hints_seen": {"inner_voice_hello": 1}}, 3: {"hints_seen": {}}, 4: {"hints_seen": {"inner_voice_hello": now}}, 5: {"hints_seen": {"inner_voice_hello": 1}}}
	town.items.peers[4] = Vector3(0, 0, 5)   # the hello's last line was just said: not over it
	town.items.peers[5] = Vector3(0, 0, 6)   # asleep: not now
	town.items._asleep = {5: {"rested": 0.0}}
	PF.town_hint(town, town.staff["w1"])
	check(town.items.thoughts.is_empty(), "only the manager gives the hint")
	PF.town_hint(town, town.staff["m1"])
	check(town.items.thoughts.size() == 1 and int(town.items.thoughts[0][0]) == 1 and str(town.items.thoughts[0][1]).contains("Tom") and str(town.items.thoughts[0][2]) == "hint_guide", "a player within 30 m after the hello hears it, naming Tom (%s)" % str(town.items.thoughts))
	check(not str(town.items.thoughts[0][1]).contains("pay"), "no promise of pay when the town does not buy today")
	PF.town_hint(town, town.staff["m1"])
	check(town.items.thoughts.size() == 1, "once per character; 50 m away, before the hello, just after the hello or asleep: not said")
	town.items._asleep = {}
	town.items._voice_at = {5: 100.0}
	town.items.clock = 105.0
	PF.town_hint(town, town.staff["m1"])
	check(town.items.thoughts.size() == 1, "awake, but a thought went out 5 s ago: not over it")
	town.items.clock = 120.0
	PF.town_hint(town, town.staff["m1"])
	check(town.items.thoughts.size() == 2 and int(town.items.thoughts[1][0]) == 5, "the sleeper hears it once awake (%s)" % str(town.items.thoughts))

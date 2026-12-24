extends SceneTree

# Defend the town (src/stream/town_defence.gd, held by TownWalls): players inside the ring brace a battered gate, mend it with a hammer and
# a log, hear the alarm, and are thanked by Tom when the raid held. A stand-in item server gives positions, hands, packs and skills.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_defence.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const TownScript := preload("res://src/stream/server_town.gd")
const TownWalls := preload("res://src/stream/town_walls.gd")

const DIR := "user://test_town_defence"
const DAY := 86400.0

var failures: int = 0
var clock: Array = [100.0 * DAY + 23.0 * 3600.0]


class Items:
	var table
	var pos: Dictionary = {}      # peer -> Vector3
	var hand: Dictionary = {}     # peer -> item number
	var logs: Dictionary = {}     # peer -> count
	var level: Dictionary = {}    # peer -> crafting level
	var said: Array = []          # [peer, text]
	var coins: Dictionary = {}    # peer -> copper
	var rep: Array = []           # [peer, id, points]
	var practised: Array = []
	var gate_state: int = 1

	func peer_ids() -> Array:
		return pos.keys()

	func position_of(peer: int) -> Variant:
		return pos.get(peer, null)

	func key_of(peer: int) -> String:
		return "p%d" % peer if pos.has(peer) else ""

	func held_number(peer: int) -> int:
		return int(hand.get(peer, 0))

	func count_for(peer: int, _id: String, _ready: bool = false) -> int:
		return int(logs.get(peer, 0))

	func take(peer: int, _number: int, count: int) -> bool:
		if int(logs.get(peer, 0)) < count:
			return false
		logs[peer] = int(logs[peer]) - count
		return true

	func working_level(peer: int, _skill: String) -> float:
		return float(level.get(peer, 1.0))

	func practice(peer: int, action: String, _d: float = 1.0, _o: bool = false) -> float:
		practised.append([peer, action])
		return 0.0

	func add_rep(peer: int, id: String, points: int, _always: bool = false) -> void:
		rep.append([peer, id, points])

	func add_coins(peer: int, copper: int, _source: String = "") -> void:
		coins[peer] = int(coins.get(peer, 0)) + copper

	func _say(peer: int, text: String) -> void:
		said.append([peer, text])

	func fainted_of(_peer: int) -> bool:
		return false

	func sleeping_of(peer: int) -> bool:
		return peer == 9

	func crew_gate(_id: int, shut: int) -> int:
		if shut >= 0:
			gate_state = shut
		return gate_state


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp"]:
		DirAccess.remove_absolute(DIR + "/" + f)

	var items := Items.new()
	items.table = ItemTableScript.load_default()
	var town = TownScript.new()
	town.game_seconds = func(): return clock[0]
	town.ground_height = func(_x, _z): return 10.0
	town.setup(DIR)
	town.items = items
	var walls = TownWalls.new(town)
	walls.defence.name_of = func(peer): return "Name%d" % int(peer)
	var dc: Dictionary = walls.cfg().get("defence", {})
	check(not dc.is_empty() and int(dc["brace_max"]) == 3, "the defence numbers load")
	var t: Dictionary = {"id": "town_7", "name": "Ashford", "x": 0.0, "z": 0.0, "log": [], "staff": [], "works": [], "funds_copper": 1000,
		"wall_ring": {"state": "built", "c": [0.0, 0.0], "r_mid": 30.0, "r_in": 29.3, "gates": [[101, 30.0, 0.0, 1.0, 0.0]], "blows": {}}}
	town.towns.append(t)
	var hammer: int = items.table.number_of("stone_hammer")

	# 1. Nobody there: a blow counts whole.
	walls.hit_gate(t, 101)
	check(is_equal_approx(float(t["wall_ring"]["blows"]["101"]), 1.0), "nobody at the gate: a blow counts 1")
	t.erase("defence")
	t["wall_ring"]["blows"] = {}

	# 1b. The town guards by the gate brace it (design/GATE_GUARDS_PLAN.md); one knocked out does not; with players, players count first.
	var guards_npcs: GuardNpcs = GuardNpcs.new()
	town.npcs = guards_npcs
	town.staff["gd_1"] = {"id": "gd_1", "role": "guard"}
	town.staff["gd_2"] = {"id": "gd_2", "role": "guard"}
	town.staff["gd_w"] = {"id": "gd_w", "role": "worker"}
	t["staff"] = ["gd_1", "gd_2", "gd_w"]
	guards_npcs.npcs["gd_1"] = {"pos": Vector3(27.0, 10.0, 0.0)}
	guards_npcs.npcs["gd_2"] = {"pos": Vector3(28.0, 10.0, 1.5), "out_s": 30.0}
	guards_npcs.npcs["gd_w"] = {"pos": Vector3(28.0, 10.0, 0.0)}
	guards_npcs.npcs["gd_3"] = {"pos": Vector3(31.0, 10.0, 0.0)}
	town.staff["gd_3"] = {"id": "gd_3", "role": "guard"}
	t["staff"].append("gd_3")
	walls.hit_gate(t, 101)
	check(is_equal_approx(float(t["wall_ring"]["blows"]["101"]), 0.5), "one guard by the gate (one knocked out, a worker is no guard, one outside the wall fights): a blow counts 0.5")
	t["staff"].erase("gd_3")
	guards_npcs.npcs["gd_2"].erase("out_s")
	walls.hit_gate(t, 101)
	check(is_equal_approx(float(t["wall_ring"]["blows"]["101"]), 0.5 + 1.0 / 3.0) and (t["defence"]["pts"] as Dictionary).is_empty(), "two guards: a blow counts 1/3; guards earn no thanks points")
	guards_npcs.npcs["gd_2"]["out_s"] = 30.0
	t["wall_ring"]["blows"] = {}
	items.pos[1] = Vector3(29.0, 10.0, 0.0)
	walls.hit_gate(t, 101)
	check(is_equal_approx(float(t["wall_ring"]["blows"]["101"]), 1.0 / 3.0) and is_equal_approx(float(t["defence"]["pts"]["p1"][0]), 1.0 / 3.0), "a player beside a guard: a blow counts 1/3, the player gets his per-head share (%s)" % str(t["defence"]["pts"]))
	guards_npcs.npcs["gd_2"].erase("out_s")
	for p in [4, 5]:
		items.pos[p] = Vector3(28.4, 10.0, 0.7 * float(p - 5))
	t["wall_ring"]["blows"] = {}
	t.erase("defence")
	walls.hit_gate(t, 101)
	check(is_equal_approx(float(t["wall_ring"]["blows"]["101"]), 0.25) and is_equal_approx(float(t["defence"]["pts"]["p1"][0]), 0.25), "three players and two guards: three count, the players first (%s)" % str(t["defence"]["pts"]))
	for p in [1, 4, 5]:
		items.pos.erase(p)
	items.said.clear()
	guards_npcs.npcs["gd_1"]["pos"] = Vector3(0.0, 10.0, 0.0)
	guards_npcs.npcs["gd_2"]["pos"] = Vector3(0.0, 10.0, 2.0)
	t["wall_ring"]["blows"] = {}
	walls.hit_gate(t, 101)
	check(is_equal_approx(float(t["wall_ring"]["blows"]["101"]), 1.0), "the guards away from the gate (by the stone): a blow counts 1")
	t["staff"] = []
	town.npcs = null
	t.erase("defence")
	t["wall_ring"]["blows"] = {}

	# 2. One bracer inside; one outside the ring is not one. The alarm.
	items.pos[1] = Vector3(29.0, 10.0, 0.0)
	items.pos[2] = Vector3(32.0, 10.0, 0.0)
	items.pos[3] = Vector3(0.0, 10.0, 50.0)
	walls.hit_gate(t, 101)
	check(is_equal_approx(float(t["wall_ring"]["blows"]["101"]), 0.5), "one bracer inside: a blow counts 0.5 (the one outside does not brace)")
	check(items.said.filter(func(s): return str(s[1]).contains("batter the east gate")).size() == 3, "the first blow: everyone near the town hears the alarm, with the side (%s)" % str(items.said))
	walls.hit_gate(t, 101)
	check(items.said.filter(func(s): return str(s[1]).contains("batter")).size() == 3, "the alarm once a gate a raid")

	# 3. Four inside by the gate: at most brace_max count.
	for p in [4, 5, 6]:
		items.pos[p] = Vector3(28.4, 10.0, 0.7 * float(p - 5))

	var before: float = float(t["wall_ring"]["blows"]["101"])
	walls.hit_gate(t, 101)
	check(is_equal_approx(float(t["wall_ring"]["blows"]["101"]) - before, 0.25), "four bracers: three count, a blow counts 0.25")

	# 4. A mend: hammer in hand and a log; none while there is under one blow to mend; then not again before mend_s; crafting 30 mends more.
	items.hand[1] = hammer
	items.logs[1] = 2
	t["wall_ring"]["blows"]["101"] = 0.25
	walls.hit_gate(t, 101)
	check(int(items.logs[1]) == 2 and items.practised.is_empty(), "under one blow on the gate: no log spent")
	t["wall_ring"]["blows"]["101"] = 3.0
	before = float(t["wall_ring"]["blows"]["101"])
	walls.hit_gate(t, 101)
	check(is_equal_approx(float(t["wall_ring"]["blows"]["101"]), before + 0.25 - 2.0) and int(items.logs[1]) == 1 and items.practised == [[1, "tool_care"]], "a mend takes 2 blows off and one log, and is crafting practice")
	before = float(t["wall_ring"]["blows"]["101"])
	walls.hit_gate(t, 101)
	check(is_equal_approx(float(t["wall_ring"]["blows"]["101"]) - before, 0.25) and int(items.logs[1]) == 1, "no second mend within mend_s")
	t["wall_ring"]["blows"]["101"] = 10.0
	clock[0] += float(dc["mend_s"]) * 24.0 + 1.0
	items.level[1] = 30.0
	walls.hit_gate(t, 101)
	check(is_equal_approx(float(t["wall_ring"]["blows"]["101"]), 10.0 + 0.25 - 3.0) and int(items.logs[1]) == 0, "crafting 30: a mend takes 3 blows off")
	clock[0] += float(dc["mend_s"]) * 24.0 + 1.0
	walls.hit_gate(t, 101)
	check(int(items.logs[1]) == 0 and is_equal_approx(float(t["wall_ring"]["blows"]["101"]), 7.25 + 0.25), "no log: no mend")

	check(items.said.any(func(s): return str(s[1]).begins_with("The gate holds")), "the bracers hear the count every %d blows" % int(dc["say_every"]))

	# 5. The raid held: Tom thanks the defenders inside and on line, by points, from the funds; one asleep or gone is not thanked.
	items.pos[9] = Vector3(5.0, 10.0, 5.0)
	t["defence"]["pts"]["p8"] = [4.0, 8]   # braced, then left the game
	items.pos[12] = Vector3(5.0, 10.0, -5.0)
	t["defence"]["pts"]["p12"] = [3.0, 7]   # braced as peer 7, then rejoined as peer 12 (p12 is his key now)
	var funds: int = int(t["funds_copper"])
	walls.held(t, 5)
	var pool: int = 5 * int(dc["thanks_per_goblin"])
	var paid: int = 0

	for p in items.coins:
		paid += int(items.coins[p])

	check(paid == pool and int(t["funds_copper"]) == funds - pool, "the pool, band x thanks_per_goblin, from the funds (%d of %d)" % [paid, pool])
	check(not items.coins.has(2) and not items.coins.has(3), "players outside the ring are not thanked")
	check(int(items.coins.get(12, 0)) > 0 and not items.coins.has(7), "one who rejoined is thanked on his new peer (%s)" % str(items.coins))
	check(not items.coins.has(9) and not items.coins.has(8), "one asleep inside, or gone from the game, is not thanked (%s)" % str(items.coins))
	check([1, 4, 5, 6].all(func(p): return int(items.coins.get(p, 0)) >= int(dc["thanks_min"])), "every defender gets at least thanks_min")
	check(int(items.coins[1]) > int(items.coins[6]), "the mender gets more than a late bracer (%s)" % str(items.coins))
	check(items.rep.any(func(r): return int(r[0]) == 1 and str(r[1]) == "town:town_7" and int(r[2]) == 2), "a star defender gets +2 town standing (%s)" % str(items.rep))
	check(str(t["log"].back()).contains("Name1") and not str(t["log"].back()).contains("p1") and str(t["log"].back()).contains("held the wall") and not t.has("defence"), "the news names them by shown name, never the key; the raid record ends")
	items.pos.erase(9)
	items.pos.erase(12)
	check(int(t["defenders"]["p1"]) == 1, "raids held are counted")

	# 6. A raid with no blow and no hit: thanks_min each only. A poor town: an even split.
	items.coins.clear()
	walls.held(t, 6)
	check(items.coins.values().all(func(c): return int(c) == int(dc["thanks_min"])), "no blow, no hit: thanks_min each (%s)" % str(items.coins))
	items.coins.clear()
	walls.hit_gate(t, 101)
	t["funds_copper"] = 5
	walls.held(t, 6)
	check(int(t["funds_copper"]) >= 0 and items.coins.values().all(func(c): return int(c) == 1), "a poor town: the purse split evenly (%s)" % str(items.coins))

	# 7. A title at 10 raids held.
	t["funds_copper"] = 1000
	t["defenders"]["p1"] = 9
	items.said.clear()
	walls.hit_gate(t, 101)
	walls.held(t, 4)
	check(items.said.any(func(s): return int(s[0]) == 1 and str(s[1]).contains("a wall warden of Ashford")), "10 raids held: Tom names him a wall warden")
	var board: Array = walls.defence.board_lines(t)
	check(board.size() == 1 and str(board[0]).begins_with("Defenders of the wall: Name1 (a wall warden), 10 raids;") and not str(board[0]).contains("p1"), "the job board lists the top defenders by shown name, most raids first, never the key (%s)" % str(board))
	check(str(board[0]).split(";").size() <= int(dc["board_top"]), "at most board_top of them")
	town.walls = walls
	check((town.board.notices(t, 1) as Array).has(board[0]), "the job board's Notices show them (town_board.gd notices)")

	# 8. Braced, the gate takes more blows: 24 blows with one bracer do not force it.
	for p in [4, 5, 6]:
		items.pos.erase(p)

	items.hand.erase(1)
	t["wall_ring"]["blows"] = {}
	t.erase("defence")
	var forced: bool = false

	for k in int(walls.cfg()["gate_blows"]):
		forced = forced or walls.hit_gate(t, 101)

	check(not forced, "one bracer: %d blows do not force the gate" % int(walls.cfg()["gate_blows"]))

	print("test_town_defence: ", "PASS" if failures == 0 else "%d FAILURES" % failures)
	quit(1 if failures > 0 else 0)


# The ServerNpcs part the guards' bracing reads: id -> {pos, out_s (knocked out)}.
class GuardNpcs extends RefCounted:
	var npcs: Dictionary = {}

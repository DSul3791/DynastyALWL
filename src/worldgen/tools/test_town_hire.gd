extends SceneTree

# G14 hire your own NPC workers, slice 1 (src/stream/town_hire.gd; plan /mnt/project-files/design/G14_HIRE_WORKERS_PLAN.md): price and
# orders, the lend limit, refusals, the strip, felling in person with his own axe, each tree's logs on a pile by it owned by the hirer, the
# stop at the order counted in felled logs (not the pile), the refund, the founder refusal, the hirer off line, and a save and reload.
# A stand-in item server gives coins, places, a felling strip and piles.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_hire.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const TownScript := preload("res://src/stream/server_town.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")

const DIR := "user://test_town_hire"
const DAY := 86400.0

var failures: int = 0
var clock: Array = [100.0 * DAY + 10.0 * 3600.0]


class Items:
	var table
	var _peer_pos: Dictionary = {}   # peer -> Vector3
	var _peer_key: Dictionary = {}   # peer -> key
	var coins: Dictionary = {}       # peer -> copper
	var said: Array = []
	var yaw_of: Callable = func(_peer): return 0.0   # facing -Z
	var built_near: bool = false
	var trees: Array = []            # Vector3 of the trees left in the strip
	var chop: float = 0.0
	var falling: bool = false
	var piles: Array = []            # [pile id, at, number, count, by]
	var logs_a_tree: int = 4

	func key_of(peer: int) -> String:
		return str(_peer_key.get(peer, ""))

	func take_coins(peer: int, copper: int) -> bool:
		if int(coins.get(peer, 0)) < copper:
			return false
		coins[peer] = int(coins[peer]) - copper
		return true

	func add_coins(peer: int, copper: int, _source: String = "") -> void:
		coins[peer] = int(coins.get(peer, 0)) + copper

	func _say(peer: int, text: String) -> void:
		said.append([peer, text])

	func crew_others_build_near(_at: Vector3, _r: float, _key: String) -> bool:
		return built_near

	func crew_log_fell(seg: Dictionary, _reach: float, _may: Callable, tool_id: String, blows: float = 1.0) -> Dictionary:
		if tool_id == "":
			return {"no_tool": true}
		if not seg.has("chunks"):
			seg["chunks"] = {"c": true}
			return {"listed": true}
		if trees.is_empty():
			return {}
		chop += blows
		if chop < 6.0:
			return {"chopping": true, "pos": trees[0], "work": chop}
		chop = 0.0
		falling = true
		return {"pos": trees.pop_front(), "height": 12.0}

	func crew_log_drop(_seg: Dictionary) -> bool:
		if falling:
			falling = false
			return true
		return false

	func crew_take_logs(_at: Vector3, _r: float, _most: int) -> Array:
		return [[4, logs_a_tree]]

	func crew_pile_logs(_pile_id: int, at: Vector3, number: int, count: int, _rot: float, by: String) -> int:
		piles.append([piles.size() + 500, at, number, count, by])
		return piles.size() + 499

	var released: Array = []

	func crew_pile_release(id: int, at: Vector3, number: int, by: String) -> bool:
		released.append([id, by, at, number])
		return true


class Npcs:
	var npcs: Dictionary = {}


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
	var npcs := Npcs.new()
	town.npcs = npcs
	var hc: Dictionary = town.cfg.get("hire", {})
	check(int(hc.get("log_copper", 0)) == 3 and (hc.get("orders", []) as Array).map(func(n): return int(n)) == [25, 50], "the hire numbers load (3 a log, orders 25 and 50)")

	var day: int = town._day(town._now())
	var t: Dictionary = {"id": "town_3", "name": "Ashford", "x": 0.0, "z": 0.0, "reserve_m": 1500.0, "log": [], "staff": [], "works": [], "jobs": [], "funds_copper": 500, "founded_by": "founder"}
	town.towns.append(t)

	for i in 4:
		var id: String = "hw_%d" % i
		town.staff[id] = {"id": id, "town": "town_3", "name": "Bram%d" % i, "role": "worker", "paid_day": day, "tools": [{"class": "axe", "id": "stone_axe", "uses": 900.0}]}
		t["staff"].append(id)
		npcs.npcs[id] = {"pos": Vector3(5.0, 10.0, 5.0)}

	items._peer_key = {1: "ola", 2: "finn", 3: "founder", 4: "mara"}
	items._peer_pos = {1: Vector3(4.0, 10.0, 4.0), 2: Vector3(6.0, 10.0, 6.0), 3: Vector3(7.0, 10.0, 7.0), 4: Vector3(8.0, 10.0, 8.0)}
	items.coins = {1: 200, 2: 200, 3: 200, 4: 10}

	# 1. Price, pay, refusals.
	check(town.hire.talk(1, "hw_0", "ask").contains("3 copper a log") and town.hire.talk(1, "hw_0", "ask").contains("25 logs for 75 copper"), "the worker says the price and the orders")
	check(town.hire.talk(4, "hw_0", "pay_25").contains("75 copper") and int(items.coins[4]) == 10 and not town.hire.hired(town.staff["hw_0"]), "too few coins: no hire")
	check(town.hire.talk(1, "hw_0", "pay_30") == "I can't." and int(items.coins[1]) == 200, "an order size not on the list: refused")
	check(town.hire.talk(3, "hw_0", "pay_25").contains("You founded this town") and int(items.coins[3]) == 200, "the founder cannot hire from the town whose funds he runs")
	check(town.hire.talk(1, "hw_0", "pay_25").begins_with("Done") and int(items.coins[1]) == 125 and int(t["funds_copper"]) == 575, "ola pays 75 for 25 logs into the town funds")
	check(town._take_order(town.staff["hw_0"]).is_empty(), "a hired worker takes no town order")
	check(town.hire.talk(1, "hw_1", "pay_25").contains("You already have a worker"), "one worker a player")
	check(town.hire.talk(2, "hw_0", "pay_25").contains("someone else"), "another player cannot hire him away")
	check(town.hire.talk(2, "hw_0", "follow") == "I work for the town today.", "orders from a player who did not hire him: refused")
	check(town.hire.talk(2, "hw_1", "pay_25").begins_with("Done") and town.hire.hired_count(t, "worker") == 2, "finn hires a second worker (4 workers, half may go)")
	check(town.hire.talk(4, "hw_2", "pay_25").contains("free hands are out") and int(items.coins[4]) == 10, "the lend limit: a third is refused (4 workers, half may go)")
	town.staff["hw_2"]["paid_day"] = day - 1
	items.coins[4] = 200
	town.hire.end(town.staff["hw_1"], "")
	check(town.hire.talk(4, "hw_2", "pay_25").contains("Tom did not pay me today"), "an unpaid worker refuses")

	# 2. Follow, then the strip.
	var plan: Dictionary = town.hire.plan(t, town.staff["hw_0"], npcs.npcs["hw_0"])
	check(plan.has("face") or plan.has("goal"), "following: he walks after ola or stands by her (%s)" % str(plan))
	items._peer_pos[1] = Vector3(100.0, 10.0, 100.0)
	npcs.npcs["hw_0"]["pos"] = Vector3(100.0, 10.0, 120.0)   # nearer than roads.walk_direct_m: no road way
	items.built_near = true
	check(town.hire.talk(1, "hw_0", "cut").contains("Someone else has built"), "a strip near another player's building: refused")
	items.built_near = false
	items._peer_pos[1] = Vector3(2000.0, 10.0, 0.0)
	check(town.hire.talk(1, "hw_0", "cut").contains("too far from the town"), "outside the town's reserve: refused")
	items._peer_pos[1] = Vector3(100.0, 10.0, 100.0)
	check(town.hire.talk(1, "hw_0", "cut").begins_with("I cut the trees") and town.staff["hw_0"]["hired"].get("mode", "") == "cut", "ola: cut trees here")
	var strip: Array = town.staff["hw_0"]["hired"]["strip"]
	check(is_equal_approx(float(strip[3]), 70.0) and is_equal_approx(float(strip[2]), 100.0), "the strip runs 30 m the way she faces (%s)" % str(strip))
	plan = town.hire.plan(t, town.staff["hw_0"], npcs.npcs["hw_0"])
	check(plan.has("goal"), "far from the strip: he walks there")

	# 3. In person: no work while he walks; then felling, piling by each tree, the stop at the order in felled logs.
	for k in 8:
		items.trees.append(Vector3(100.0 + float(k % 2) * 3.0, 10.0, 96.0 - 3.0 * float(k)))

	town.hire.work(1.0)
	check(not town.staff["hw_0"]["hired"].has("acc") or float(town.staff["hw_0"]["hired"].get("acc", 0.0)) == 0.0, "away from his spot: no felling step")
	var steps: int = 0

	while town.hire.hired(town.staff["hw_0"]) and steps < 200:
		var spot: Vector2 = town.hire._spot(town.staff["hw_0"]["hired"])
		npcs.npcs["hw_0"]["pos"] = Vector3(spot.x, 10.0, spot.y)   # he walks to his spot (the plan's goal)
		town.hire.work(0.5)
		steps += 1

		if steps == 20:
			items.piles[0][3] = 0   # ola takes the first pile away: he must not cut more for it

	var by_ola: Array = items.piles.filter(func(p): return str(p[4]) == "hire:ola")
	var total: int = by_ola.reduce(func(acc, p): return acc + int(p[3]), 0)
	check(not town.hire.hired(town.staff["hw_0"]) and by_ola.size() == 7 and by_ola.size() == items.piles.size(), "the order of 25 logs: 7 trees of 4 logs, each tree's logs on a pile by it, all hers (%d piles, %d steps)" % [by_ola.size(), steps])
	check(total == 24 and items.trees.size() == 1, "taking logs from a pile did not make him cut on: he stopped at 28 logs felled (a pile shows %d now)" % total)
	check(ItemsScript._keeper({"by": "hire:ola"}) == "ola" and ItemsScript._keeper({"by": "town_3"}) == "town_3" and ItemsScript._keeper({"by": "finn_key_1"}) == "", "a hire pile is kept for its hirer alone (review #3051: only she takes from it)")
	check(Vector2(by_ola[1][1].x, by_ola[1][1].z).distance_to(Vector2(103.0, 93.0)) < 2.0, "a tree's pile lies by that tree (%s)" % str(by_ola[1][1]))
	check(float(town.staff["hw_0"]["tools"][0]["uses"]) < 900.0, "his own axe wore")
	check(items.said.any(func(s): return int(s[0]) == 1 and str(s[1]).contains("logs are cut and piled")), "he tells her when the order is done")
	check(int(items.coins[1]) == 125, "the order filled: no refund")

	# 4. An early end: the logs not cut are paid back; a hirer off line is paid when next on line.
	items.trees.clear()
	items.coins[1] = 200
	check(town.hire.talk(1, "hw_0", "pay_50").begins_with("Done") and int(items.coins[1]) == 50, "50 logs: 150 copper")
	town.staff["hw_0"]["hired"]["cut"] = 8
	town.hire.talk(1, "hw_0", "home")
	check(int(items.coins[1]) == 50 + 150 - 24 and not town.hire.hired(town.staff["hw_0"]), "'Go back to town' after 8 logs: 126 copper back")
	check(town.hire.talk(1, "hw_0", "pay_25").begins_with("Done"), "ola hires him again for 25")
	items._peer_key.erase(1)
	var funds_before: int = int(t["funds_copper"])
	town.hire.end(town.staff["hw_0"], "")
	check(int(t["funds_copper"]) == funds_before - 75 and int(t.get("hire_credit", {}).get("ola", 0)) == 75, "ola off line: the refund waits for her")
	items._peer_key[1] = "ola"
	var coins_before: int = int(items.coins[1])
	town.hire.work(0.01)
	check(int(items.coins[1]) == coins_before + 75 and not t.get("hire_credit", {}).has("ola"), "back on line: she is paid")

	# 4b. Funds short: the refund is cut to what the town has, and she hears it.
	items.said.clear()
	check(town.hire.talk(1, "hw_0", "pay_25").begins_with("Done"), "ola hires him again")
	t["funds_copper"] = 30
	town.hire.talk(1, "hw_0", "home")
	check(int(t["funds_copper"]) == 0 and items.said.any(func(x): return str(x[1]).contains("only 30 copper of the 75")), "funds short: 30 of 75 back, and a line says so")
	t["funds_copper"] = 500

	# 4c. Her piles go public after hire.pile_days game days.
	check((t.get("hire_piles", []) as Array).size() == 7 and items.released.is_empty(), "her 7 piles are listed as kept")
	clock[0] += float(hc.get("pile_days", 3)) * DAY + 60.0
	town.hire.work(0.01)
	check(items.released.size() == 7 and str(items.released[0][1]) == "hire:ola" and int(items.released[0][3]) == 4 and Vector2(items.released[0][2].x, items.released[0][2].z).distance_to(Vector2(100.0, 96.0)) < 0.1 and (t.get("hire_piles", []) as Array).is_empty(), "after 3 game days her piles are common piles")
	town.staff["hw_0"]["paid_day"] = town._day(town._now())

	# 5. Following a hirer off line: after away_h game hours the contract ends; the time limit; save and reload.
	town.hire.talk(1, "hw_0", "pay_25")
	items._peer_key.erase(1)
	town.hire.work(0.01)
	clock[0] += float(hc.get("away_h", 2.0)) * 3600.0 + 60.0
	town.hire.work(0.01)
	check(not town.hire.hired(town.staff["hw_0"]) and int(t.get("hire_credit", {}).get("ola", 0)) == 75, "following a hirer off line: after 2 game hours he goes back, the refund waits")
	items._peer_key[1] = "ola"
	town.hire.work(0.01)
	town.staff["hw_0"]["paid_day"] = town._day(town._now())
	town.hire.talk(1, "hw_0", "pay_25")
	clock[0] += float(hc.get("days", 3)) * DAY + 60.0
	town.hire.work(0.01)
	check(not town.hire.hired(town.staff["hw_0"]), "after 3 game days the contract ends")
	town.staff["hw_0"]["paid_day"] = town._day(town._now())
	town.hire.talk(1, "hw_0", "pay_25")
	town._dirty = true
	town.save()
	var town2 = TownScript.new()
	town2.game_seconds = func(): return clock[0]
	town2.setup(DIR)
	var back: Dictionary = town2.staff.get("hw_0", {}).get("hired", {})
	check(str(back.get("key", "")) == "ola" and int(back.get("ordered", 0)) == 25 and int(back.get("paid", 0)) == 75, "the contract is saved with the staff (%s)" % str(back))

	print("test_town_hire: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)

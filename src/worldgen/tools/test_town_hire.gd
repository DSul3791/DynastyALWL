extends SceneTree

# G14 hire your own NPC workers, slice 1 (src/stream/town_hire.gd; plan /mnt/project-files/design/G14_HIRE_WORKERS_PLAN.md): price and
# orders, the lend limit, refusals, the strip, felling in person with his own axe, each tree's logs on a pile by it owned by the hirer, the
# stop at the order counted in felled logs (not the pile), the refund, the founder refusal, the hirer off line, and a save and reload.
# Slice 2 (G14_S2_FARM_HIRE_PLAN.md): Work my garden by the day: refusals, only his own ripe square metres picked with his own tools, sown
# again, carried to his chest, a full chest, the day refund, and leftovers on a pile kept for him.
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

	# Slice 2 stand-ins: beds [id, kind, owner, pos, cells [[crop, stage, Vector3]]], stores [id, kind, owner, pos, room, held {}].
	var beds: Array = []
	var stores: Array = []
	var sown: Array = []
	var season_ok: bool = true
	var goods: Array = []   # crew_pile_goods: [id, at, number, count, by]

	func _bed(id: int) -> Array:
		for b in beds:
			if int(b[0]) == id:
				return b
		return []

	func crew_find_kind(at: Vector3, r: float, kind: String) -> Array:
		var out: Array = []
		for b in beds + stores:
			if str(b[1]) == kind and Vector2(b[3].x - at.x, b[3].z - at.z).length() <= r:
				out.append(int(b[0]))
		return out

	func crew_cells(id: int, owner: String) -> Array:
		var b: Array = _bed(id)
		return [] if b.is_empty() or str(b[2]) != owner else b[4]

	func crew_item_pos(id: int) -> Vector3:
		for b in beds + stores:
			if int(b[0]) == id:
				return b[3]
		return Vector3.INF

	func crew_refind(_id: int, kind: String, owner: String, near: Vector3, r: float, _built: int = -1) -> int:
		for b in stores:
			if str(b[1]) == kind and str(b[2]) == owner and Vector2(b[3].x - near.x, b[3].z - near.z).length() <= r:
				return int(b[0])
		return -1

	func crew_harvest_tool(crop: String) -> String:
		return "sickle" if crop == "wheat" else "hand"

	func crew_harvest(id: int, cell: int, _tools: Array, owner: String) -> Array:
		var b: Array = _bed(id)
		if b.is_empty() or str(b[2]) != owner or int(b[4][cell][1]) < 3:
			return []
		var crop: String = str(b[4][cell][0])
		b[4][cell] = ["", 0, b[4][cell][2]]
		return [[crop, 10], [crop + "_seeds", 20]]

	func crew_crop_seeds(crop: String) -> Array:
		return [crop + "_seeds"]

	func crew_sow_count(_sow_id: String) -> int:
		return 15

	func crew_sowable_now(_sow_id: String, _at: Vector3) -> bool:
		return season_ok

	func crew_sow(id: int, cell: int, sow_id: String, owner: String) -> String:
		var b: Array = _bed(id)
		if b.is_empty() or str(b[2]) != owner:
			return "Not the town's field."
		b[4][cell] = [sow_id.trim_suffix("_seeds"), 0, b[4][cell][2]]
		sown.append([id, cell, sow_id])
		return ""

	func crew_item_kg(item_id: String) -> float:
		return 0.1 if item_id.ends_with("_seeds") else 0.2

	var water_at: Vector3 = Vector3.INF   # slice 3: crew_fresh_water_near's answer
	var moist: Dictionary = {}            # bed id -> moisture % (a bed in it has a crop); 1 L = 1 %

	func crew_fresh_water_near(_at: Vector3, _r: float) -> Vector3:
		return water_at

	func crew_bed_water(id: int, owner: String) -> Array:
		var b: Array = _bed(id)
		return [] if b.is_empty() or str(b[2]) != owner or not moist.has(id) else [float(moist[id]), 25.0]

	func crew_water_bed(id: int, ml: int, owner: String) -> int:
		var b: Array = _bed(id)
		if b.is_empty() or str(b[2]) != owner or not moist.has(id):
			return 0
		var poured: int = mini(ml, 8000)
		moist[id] = float(moist[id]) + float(poured) / 1000.0
		return poured

	func crew_container_ml(item_id: String) -> int:
		return 8000 if item_id == "bucket" else 0

	var vessel_rows: Dictionary = {}   # store id -> [[item id, inst, wear], ...]: containers with their own slot data

	func crew_store_take_one(id: int, item_id: String) -> Array:
		for row in vessel_rows.get(id, []):
			if str(row[0]) == item_id:
				vessel_rows[id].erase(row)
				return row
		return []

	func crew_store_put_one(id: int, row: Array) -> bool:
		for b in stores:
			if int(b[0]) == id and int(b[4]) > 0:
				if not vessel_rows.has(id):
					vessel_rows[id] = []
				vessel_rows[id].append(row)
				return true
		return false

	var dropped: Array = []
	var scatter: Array = []   # slice 4: the world's loose stones [id, pos, count]

	func crew_gather_find(at: Vector3, r: float, kind: String, skip: Array = []) -> Dictionary:
		var best: Array = []
		for row in scatter:
			if kind == "stone" and int(row[2]) > 0 and not skip.has(int(row[0])) and Vector2(row[1].x - at.x, row[1].z - at.z).length() <= r:
				if best.is_empty() or Vector2(row[1].x - at.x, row[1].z - at.z).length() < Vector2(best[1].x - at.x, best[1].z - at.z).length():
					best = row
		return {} if best.is_empty() else {"pos": best[1], "id": int(best[0])}

	func crew_gather_take(found: Dictionary, most: int) -> int:
		for row in scatter:
			if int(row[0]) == int(found.get("id", -1)):
				var n: int = mini(most, int(row[2]))
				row[2] = int(row[2]) - n
				return n
		return 0

	func crew_drop_one(row: Array, _at: Vector3, by: String) -> bool:
		dropped.append([row, by])
		return true

	func crew_store_add(id: int, item_id: String, count: int) -> int:
		for b in stores:
			if int(b[0]) == id:
				var put: int = mini(count, int(b[4]))
				b[4] = int(b[4]) - put
				b[5][item_id] = int(b[5].get(item_id, 0)) + put
				return put
		return 0

	func crew_pile_goods(_pile_id: int, at: Vector3, number: int, count: int, by: String) -> int:
		goods.append([goods.size() + 900, at, number, count, by])
		return goods.size() + 899

	# Slice 5 stand-ins: a kept pile in piles (logs) or goods, found by id, else by place and kind.
	func _pile_row(pile_id: int, at: Vector3, number: int, by: String) -> Array:
		for row in piles + goods:
			if str(row[4]) == by and int(row[2]) == number and int(row[3]) > 0 and (int(row[0]) == pile_id or Vector2(row[1].x - at.x, row[1].z - at.z).length() < 2.0):
				return row
		return []

	func crew_pile_find(pile_id: int, at: Vector3, number: int, by: String) -> int:
		var row: Array = _pile_row(pile_id, at, number, by)
		return -1 if row.is_empty() else int(row[0])

	func crew_pile_take(pile_id: int, by: String, most: int) -> Array:
		for row in piles + goods:
			if int(row[0]) == pile_id and str(row[4]) == by and int(row[3]) > 0:
				var n: int = mini(most, int(row[3]))
				row[3] = int(row[3]) - n
				return [int(row[2]), n]
		return [0, 0]

	func crew_pile_count(pile_id: int, by: String) -> int:
		for row in piles + goods:
			if int(row[0]) == pile_id and str(row[4]) == by:
				return int(row[3])
		return 0

	# Slice 6 stand-in: rocks [id, pos, stones left]; a blow on the nearest within reach of the strip line breaks one stone.
	var rocks: Array = []
	var stone_number: int = 0

	func crew_mine(seg: Dictionary, reach: float, tool_id: String) -> Dictionary:
		if tool_id == "":
			return {"no_tool": true}
		var a: Vector2 = Vector2(seg["a"].x, seg["a"].z)
		var b: Vector2 = Vector2(seg["b"].x, seg["b"].z)
		for row in rocks:
			var q: Vector2 = Vector2(row[1].x, row[1].z)
			var near: Vector2 = Geometry2D.get_closest_point_to_segment(q, a, b)
			if int(row[2]) > 0 and q.distance_to(near) <= reach:
				row[2] = int(row[2]) - 1
				return {"pos": row[1], "goods": [[stone_number, 1]], "ore": ""}
		return {}

	func crew_mine_find(seg: Dictionary, reach: float, tool_id: String) -> Dictionary:
		if tool_id == "":
			return {"no_tool": true}
		var a: Vector2 = Vector2(seg["a"].x, seg["a"].z)
		var b: Vector2 = Vector2(seg["b"].x, seg["b"].z)
		var best: Array = []
		var best_off: float = INF
		for row in rocks:
			var q: Vector2 = Vector2(row[1].x, row[1].z)
			var off: float = q.distance_to(Geometry2D.get_closest_point_to_segment(q, a, b))
			if int(row[2]) > 0 and off <= reach and off < best_off:
				best = row
				best_off = off
		return {} if best.is_empty() else {"pos": best[1], "id": int(best[0])}

	func crew_pile_release(id: int, at: Vector3, number: int, by: String) -> bool:
		released.append([id, by, at, number])
		return true


class Npcs:
	var npcs: Dictionary = {}


# The next morning, 10:00, on the same day of the week as day 100 (section 3 works then: a work day), after `c`.
func _work_morning(c: float) -> float:
	var k: int = ceili(float(floori(c / DAY) - 100 + 1) / 7.0)
	return (100.0 + 7.0 * float(k)) * DAY + 10.0 * 3600.0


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

	# 6. Slice 2, "Work my garden" (G14_S2_FARM_HIRE_PLAN.md): finn hires hw_1 by the day.
	clock[0] = _work_morning(clock[0])   # the garden steps need the town's shift (a work day, 10:00, as section 3)
	hc = town.cfg.get("hire", {})
	check(int(hc.get("garden_day_copper", 0)) == 20 and (hc.get("garden_days", []) as Array).map(func(n): return int(n)) == [1, 3], "the garden numbers load (20 a day, 1 or 3 days)")
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	items.coins[2] = 200
	check(town.hire.talk(2, "hw_1", "ask_garden").contains("20 copper a game day") and town.hire.talk(2, "hw_1", "ask_garden").contains("3 days for 60 copper"), "he says the day price and the orders")
	check(town.hire.talk(2, "hw_1", "gpay_2") == "I can't." and int(items.coins[2]) == 200, "a day count not on the list: refused")
	check(town.hire.talk(2, "hw_1", "gpay_3").begins_with("Done") and int(items.coins[2]) == 140 and str(town.staff["hw_1"]["hired"]["kind"]) == "garden", "finn pays 60 for 3 days")
	check(town.hire.talk(2, "hw_1", "pay_25").contains("garden") and int(items.coins[2]) == 140, "a log order on a garden contract: refused")
	check(town.hire.talk(2, "hw_1", "cut").contains("not trees"), "cut trees on a garden contract: refused")
	items._peer_pos[2] = Vector3(300.0, 10.0, 300.0)
	check(town.hire.talk(2, "hw_1", "garden") == "I see no beds of yours here.", "no bed of his near: refused")
	var cells: Array = []
	for k in 12:
		cells.append(["carrot" if k < 10 else "wheat", 3 if k != 9 else 2, Vector3(298.0 + float(k % 4), 10.0, 298.0 + float(floori(k / 4.0)))])
	var far_cells: Array = [["turnip", 3, Vector3(308.0, 10.0, 306.0)]]
	items.beds = [[70, "tilled_block", "finn", Vector3(300.0, 10.0, 300.0), cells], [71, "tilled_block", "ola", Vector3(302.0, 10.0, 302.0), [["carrot", 3, Vector3(302.0, 10.0, 302.0)]]], [72, "tilled_block", "town_3", Vector3(299.0, 10.0, 303.0), [["carrot", 3, Vector3(299.0, 10.0, 303.0)]]], [73, "small_garden_plot", "finn", Vector3(308.0, 10.0, 306.0), far_cells]]
	check(town.hire.talk(2, "hw_1", "garden").contains("Put a chest"), "no store of his near: refused")
	items.stores = [[80, "chest", "finn", Vector3(304.0, 10.0, 296.0), 140, {}]]
	items._peer_pos[2] = Vector3(2000.0, 10.0, 0.0)
	check(town.hire.talk(2, "hw_1", "garden").contains("too far from the town"), "outside the town's reserve: refused")
	items._peer_pos[2] = Vector3(300.0, 10.0, 300.0)
	check(town.hire.talk(2, "hw_1", "garden") == "I work your 2 beds here and put the crops in your chest.", "his 2 beds and chest: he works there (not ola's bed, not the town's)")
	items.said.clear()
	steps = 0
	while steps < 30:
		var gs: Vector2 = town.hire._spot(town.staff["hw_1"]["hired"])
		npcs.npcs["hw_1"]["pos"] = Vector3(gs.x, 10.0, gs.y)
		town.hire.work(1.0 / 30.0)
		steps += 1
	var f_cells: Array = items.beds[0][4]
	check(str(f_cells[10][0]) == "wheat" and int(f_cells[10][1]) == 3 and items.said.filter(func(x): return str(x[1]).contains("no sickle")).size() <= 1, "no sickle: the wheat stays")
	check(int(f_cells[9][1]) == 2 and str(items.beds[1][4][0][0]) == "carrot" and str(items.beds[2][4][0][0]) == "carrot", "an unripe square metre, ola's bed and the town's bed are left")
	check(items.sown.size() == 10 and str(f_cells[0][0]) == "carrot" and int(f_cells[0][1]) == 0, "each picked square metre is sown again from its own seed (%d)" % items.sown.size())
	check(str(far_cells[0][0]) == "turnip" and int(far_cells[0][1]) == 0, "the far plot (out of reach of the first spot) is walked to and picked too")
	var in_chest: int = (items.stores[0][5] as Dictionary).values().reduce(func(acc, n): return acc + int(n), 0)
	check(int(items.stores[0][5].get("carrot", 0)) == 90 and in_chest == 140 and items.said.filter(func(x): return str(x[1]).contains("chest is full")).size() == 1, "a full basket (9 square metres) goes to the chest; the chest fills at 140 and he says so once (%s)" % str(items.stores[0][5]))
	var carried: int = (town.staff["hw_1"]["hired"]["carry"] as Array).reduce(func(acc, r): return acc + int(r[1]), 0)
	check(carried > 0, "a full chest: he keeps the rest (%d)" % carried)
	items.stores[0][4] = 100
	clock[0] += 2.0 * DAY + 3600.0
	check(town.hire.talk(2, "hw_1", "home").contains("days I did not begin") and int(items.coins[2]) == 140 and not town.hire.hired(town.staff["hw_1"]), "'Go back' on day 3: no whole day left, nothing back")
	check(int(items.stores[0][5].get("turnip", 0)) == 10 and items.goods.is_empty(), "at the end his basket goes into the chest")
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	check(town.hire.talk(2, "hw_1", "gpay_3").begins_with("Done") and int(items.coins[2]) == 80, "finn hires him for 3 days again")
	check(town.hire.talk(2, "hw_1", "home").contains("days I did not begin") and int(items.coins[2]) == 120, "'Go back' on day 1: 2 whole days (40 copper) back")
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	town.hire.talk(2, "hw_1", "gpay_3")
	items._peer_key.erase(2)
	town.hire.work(0.01)
	clock[0] += float(hc.get("away_h", 2.0)) * 3600.0 + 60.0
	town.hire.work(0.01)
	check(not town.hire.hired(town.staff["hw_1"]) and int(t.get("hire_credit", {}).get("finn", 0)) == 40, "a garden hire following a hirer off line ends after 2 game hours: the 2 days not begun (40 copper) wait for him (review #3056)")
	items._peer_key[2] = "finn"
	town.hire.work(0.01)
	check(int(items.coins[2]) == 60 + 40, "back on line: he is paid the 40")
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	town.hire.talk(2, "hw_1", "gpay_1")
	town.hire.talk(2, "hw_1", "garden")
	town.staff["hw_1"]["hired"]["carry"] = [["carrot", 30]]
	items.stores[0][4] = 0
	clock[0] += DAY + 60.0
	town.hire.work(0.01)
	check(not town.hire.hired(town.staff["hw_1"]) and items.goods.size() == 1 and str(items.goods[0][4]) == "hire:finn" and int(items.goods[0][3]) == 30, "time up with a full chest: the rest goes on a pile by it, kept for him")
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	town.hire.talk(2, "hw_1", "gpay_1")
	check(JSON.parse_string(JSON.stringify(town.staff["hw_1"]["hired"])) != null and not str(town.staff["hw_1"]["hired"]).contains("Object"), "the garden contract is plain values")
	town.hire.end(town.staff["hw_1"], "")

	# 7. Slice 3 (G14_S3_GARDEN_WATER_PLAN.md): he waters her dry beds with her bucket from fresh water.
	clock[0] = _work_morning(clock[0])
	items.beds = [[74, "small_garden_plot", "finn", Vector3(300.0, 10.0, 300.0), [["carrot", 1, Vector3(300.0, 10.0, 300.0)]]], [75, "small_garden_plot", "finn", Vector3(303.0, 10.0, 300.0), [["carrot", 1, Vector3(303.0, 10.0, 300.0)]]], [76, "small_garden_plot", "ola", Vector3(301.0, 10.0, 302.0), [["carrot", 1, Vector3(301.0, 10.0, 302.0)]]]]
	items.moist = {74: 10.0, 75: 20.0, 76: 5.0}
	items.stores = [[80, "chest", "finn", Vector3(304.0, 10.0, 296.0), 50, {}]]
	items.goods.clear()
	items.said.clear()
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	town.hire.talk(2, "hw_1", "gpay_1")
	check(not town.hire.talk(2, "hw_1", "garden").contains("water"), "no fresh water near: he does not offer to water")
	for k in 4:
		var ws: Vector2 = town.hire._spot(town.staff["hw_1"]["hired"])
		npcs.npcs["hw_1"]["pos"] = Vector3(ws.x, 10.0, ws.y)
		town.hire.work(1.0 / 30.0)
	check(items.said.filter(func(x): return str(x[1]).contains("No fresh water")).size() == 1 and float(items.moist[74]) == 10.0, "no water: one line, no watering")
	items.water_at = Vector3(320.0, 10.0, 300.0)
	check(town.hire.talk(2, "hw_1", "garden").contains("I water them"), "fresh water near: he says he waters")
	for k in 6:
		var ws: Vector2 = town.hire._spot(town.staff["hw_1"]["hired"])
		npcs.npcs["hw_1"]["pos"] = Vector3(ws.x, 10.0, ws.y)
		town.hire.work(1.0 / 30.0)
	check(items.said.filter(func(x): return str(x[1]).contains("Put a bucket")).size() == 1 and float(items.moist[74]) == 10.0, "no bucket in his chest: one line, no watering")
	items.vessel_rows[80] = [["bucket", {"qual": 3, "maker": "Finn"}, 2000]]
	clock[0] += 3601.0
	for k in 3:
		var ws: Vector2 = town.hire._spot(town.staff["hw_1"]["hired"])
		npcs.npcs["hw_1"]["pos"] = Vector3(ws.x, 10.0, ws.y)
		town.hire.work(1.0 / 30.0)
	check(str(town.staff["hw_1"]["hired"].get("vessel", "")) == "bucket" and items.said.filter(func(x): return str(x[1]).contains("Put a bucket")).size() == 1, "a game hour later he looks in the chest again and takes the bucket, with no second line (review #3057 nit 1)")
	town.hire.end(town.staff["hw_1"], "")
	check((items.vessel_rows[80] as Array).size() == 1 and int(items.vessel_rows[80][0][1].get("qual", 0)) == 3, "the bucket goes back as it was")
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	items.moist = {74: 10.0, 75: 20.0, 76: 5.0}
	items.said.clear()
	town.hire.talk(2, "hw_1", "gpay_1")
	town.hire.talk(2, "hw_1", "garden")
	var went_water: bool = false
	for k in 30:
		var ws: Vector2 = town.hire._spot(town.staff["hw_1"]["hired"])
		went_water = went_water or ws.distance_to(Vector2(320.0, 300.0)) < 0.5
		npcs.npcs["hw_1"]["pos"] = Vector3(ws.x, 10.0, ws.y)
		town.hire.work(1.0 / 30.0)
		if k == 3:
			check((items.vessel_rows[80] as Array).is_empty() and str(town.staff["hw_1"]["hired"].get("vessel", "")) == "bucket" and int(town.staff["hw_1"]["hired"].get("ml", 0)) <= 8000, "he takes the bucket from the chest, with the water in it")
	check(went_water and float(items.moist[74]) >= 25.0 and float(items.moist[75]) >= 25.0 and float(items.moist[74]) < 33.0, "he fills at the water and pours until each dry bed is damp, driest first (%s)" % str(items.moist))
	check(float(items.moist[76]) == 5.0, "ola's dry bed beside his is left")
	town.hire.end(town.staff["hw_1"], "")
	check((items.vessel_rows[80] as Array).size() == 1 and int(items.vessel_rows[80][0][1].get("qual", 0)) == 3 and str(items.vessel_rows[80][0][1].get("maker", "")) == "Finn" and int(items.vessel_rows[80][0][2]) == 0, "at the end the same bucket (quality 3, made by Finn) goes back in the chest, empty (review #3057)")

	# 8. Slice 4 (G14_S4_SICKLE_GATHER_PLAN.md): grain with her sickle; "Bring stones here".
	clock[0] = _work_morning(clock[0])
	var wheat: Array = [["wheat", 3, Vector3(300.0, 10.0, 300.0)], ["wheat", 3, Vector3(301.0, 10.0, 300.0)], ["wheat", 3, Vector3(302.0, 10.0, 300.0)]]
	items.beds = [[77, "tilled_block", "finn", Vector3(300.0, 10.0, 300.0), wheat]]
	items.moist = {}
	items.stores = [[81, "chest", "finn", Vector3(304.0, 10.0, 296.0), 200, {}]]
	items.vessel_rows = {}
	items.said.clear()
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	items.coins[2] = 500
	town.hire.talk(2, "hw_1", "gpay_1")
	town.hire.talk(2, "hw_1", "garden")
	for k in 4:
		var ss: Vector2 = town.hire._spot(town.staff["hw_1"]["hired"])
		npcs.npcs["hw_1"]["pos"] = Vector3(ss.x, 10.0, ss.y)
		town.hire.work(1.0 / 30.0)
	check(items.said.filter(func(x): return str(x[1]).contains("I have no sickle. Put one in your chest")).size() == 1 and str(wheat[0][0]) == "wheat", "no sickle in his chest: one line, the wheat stays")
	items.vessel_rows[81] = [["iron_sickle", {"qual": 2}, 10]]
	clock[0] += 3601.0
	for k in 8:
		var ss: Vector2 = town.hire._spot(town.staff["hw_1"]["hired"])
		npcs.npcs["hw_1"]["pos"] = Vector3(ss.x, 10.0, ss.y)
		town.hire.work(1.0 / 30.0)
	check(int(wheat[0][1]) == 0 and int(wheat[2][1]) == 0 and items.said.filter(func(x): return str(x[1]).contains("no sickle")).size() == 1, "an hour later he takes her sickle from the chest and cuts the wheat (sown again)")
	var trow: Array = town.staff["hw_1"]["hired"].get("tool_row", [])
	check(trow.size() == 3 and int(trow[2]) == 11, "her sickle wore one use for the harvest step (%s)" % str(trow))
	trow[2] = 2500
	check(town.hire._held_class(town.staff["hw_1"]["hired"]) == "", "at its durability (2500) her sickle is broken: he stops using it")
	trow[2] = 11
	town.hire.end(town.staff["hw_1"], "")
	check((items.vessel_rows[81] as Array).size() == 1 and str(items.vessel_rows[81][0][0]) == "iron_sickle" and int(items.vessel_rows[81][0][1].get("qual", 0)) == 2 and int(items.vessel_rows[81][0][2]) == 11, "at the end her sickle goes back as it was, plus its wear")

	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	items.said.clear()
	var c20: int = town.hire._gather_cost("stone", 20)
	var c50: int = town.hire._gather_cost("stone", 50)
	var hour_c: float = town.hire._hour_copper()
	check(town.hire._gather_hours("stone", 20) == 3 and town.hire._gather_hours("stick", 20) == 2 and c20 <= 10 and c50 <= 20, "priced by his time: 20 stones about 3 hours (%d copper), 50 about 7 (%d copper)" % [c20, c50])
	check(town.hire.talk(2, "hw_1", "bask_stone").contains("20 take about 3 hours, %d copper" % c20) and town.hire.talk(2, "hw_1", "bask_stone").contains("20 copper a work day"), "he says his wage and the orders")
	check(town.hire.talk(2, "hw_1", "bpay_stone_30") == "I can't." and town.hire.talk(2, "hw_1", "bpay_gold_20") == "I can't.", "an order or item not on the list: refused")
	var c0: int = int(items.coins[2])
	check(town.hire.talk(2, "hw_1", "bpay_stone_20").begins_with("Done") and int(items.coins[2]) == c0 - c20, "finn pays %d for 20 stones" % c20)
	check(town.hire.talk(2, "hw_1", "garden").contains("another order") and town.hire.talk(2, "hw_1", "gpay_1").contains("another order"), "a gather order does not mix with garden work")
	items._peer_pos[2] = Vector3(400.0, 10.0, 400.0)
	items.built_near = true
	check(town.hire.talk(2, "hw_1", "bring").contains("Someone else has built"), "by another player's building: refused")
	items.built_near = false
	check(town.hire.talk(2, "hw_1", "bring").contains("pile them where you stand"), "bring them here")
	items.scatter = [[600, Vector3(410.0, 10.0, 400.0), 8], [601, Vector3(405.0, 10.0, 405.0), 8], [602, Vector3(470.0, 10.0, 400.0), 8], [603, Vector3(420.0, 10.0, 400.0), 8]]
	items.goods.clear()
	var gsteps: int = 0
	while town.hire.hired(town.staff["hw_1"]) and gsteps < 60:
		var gs2: Vector2 = town.hire._spot(town.staff["hw_1"]["hired"])
		npcs.npcs["hw_1"]["pos"] = Vector3(gs2.x, 10.0, gs2.y)
		town.hire.work(1.0 / 60.0)
		gsteps += 1
	var piled: int = items.goods.reduce(func(acc, g): return acc + int(g[3]), 0)
	check(not town.hire.hired(town.staff["hw_1"]) and piled == 20 and items.goods.all(func(g): return str(g[4]) == "hire:finn" and Vector2(g[1].x, g[1].z).distance_to(Vector2(400.0, 400.0)) < 0.5), "20 stones in armfuls of 4, each walked to her pile at the spot, kept for him (%d in %d steps)" % [piled, gsteps])
	check(int(items.scatter[2][2]) == 8 and items.said.any(func(x): return str(x[1]).contains("20 stones are brought")), "the far heap (70 m) is left; he says the order is done")
	check(int(items.coins[2]) == c0 - ceili(float(gsteps) / 60.0 * hour_c), "the order filled: the hours not worked are paid back (%d copper kept)" % (c0 - int(items.coins[2])))
	var c1: int = int(items.coins[2])
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	town.hire.talk(2, "hw_1", "bpay_stone_50")
	town.hire.talk(2, "hw_1", "bring")
	for k in 4:
		var gs3: Vector2 = town.hire._spot(town.staff["hw_1"]["hired"])
		npcs.npcs["hw_1"]["pos"] = Vector3(gs3.x, 10.0, gs3.y)
		town.hire.work(1.0 / 60.0)
	var got_now: int = int(town.staff["hw_1"]["hired"]["got"])
	check(town.hire.talk(2, "hw_1", "home").contains("hours I did not work") and int(items.coins[2]) == c1 - ceili(4.0 / 60.0 * hour_c), "'Go back' after %d stones: the hours not worked paid back" % got_now)
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	items.scatter = [[620, Vector3(410.0, 10.0, 400.0), 8]]
	town.hire.talk(2, "hw_1", "bpay_stick_20")
	check(town.hire.hired(town.staff["hw_1"]) and str(town.staff["hw_1"]["hired"]["item"]) == "stick" and int(town.staff["hw_1"]["hired"]["paid"]) == town.hire._gather_cost("stick", 20), "sticks can be ordered")
	town.hire.end(town.staff["hw_1"], "")
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	town.hire.talk(2, "hw_1", "bpay_stone_20")
	town.hire.talk(2, "hw_1", "bring")
	town.staff["hw_1"]["hired"]["got"] = 18
	town.staff["hw_1"]["hired"]["bad"] = [999.0]
	for k in 2:   # a find, then a take
		npcs.npcs["hw_1"]["pos"] = Vector3(town.hire._spot(town.staff["hw_1"]["hired"]).x, 10.0, town.hire._spot(town.staff["hw_1"]["hired"]).y)
		town.hire.work(1.0 / 30.0)
	check(int(items.scatter[0][2]) == 6 and town.staff["hw_1"]["hired"]["bad"][0] is int, "at 18 of 20 he takes an armful of 2, not 4; skipped ids are ints after a load (%s)" % str(items.scatter))
	items.said.clear()
	town.staff["hw_1"]["hired"]["work_h"] = float(town.staff["hw_1"]["hired"]["hours"])
	town.hire.work(1.0 / 60.0)
	check(not town.hire.hired(town.staff["hw_1"]) and items.said.any(func(x): return str(x[1]).contains("hours you paid are used")), "his paid hours used: he stops and goes back")
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	items.scatter = [[610, Vector3(420.0, 10.0, 400.0), 8]]
	town.hire.talk(2, "hw_1", "bpay_stone_20")
	town.hire.talk(2, "hw_1", "bring")
	npcs.npcs["hw_1"]["pos"] = Vector3(400.0, 10.0, 400.0)
	town.hire.work(1.0 / 60.0)
	npcs.npcs["hw_1"]["pos"] = Vector3(300.0, 10.0, 300.0)   # he cannot get there
	clock[0] += 3601.0
	town.hire.work(1.0 / 60.0)
	check((town.staff["hw_1"]["hired"]["bad"] as Array).has(610) and not town.staff["hw_1"]["hired"].has("trip"), "a heap he cannot reach in a game hour is skipped")
	npcs.npcs["hw_1"]["pos"] = Vector3(400.0, 10.0, 400.0)
	items.said.clear()
	town.hire.work(1.0 / 60.0)
	check(str(town.staff["hw_1"]["hired"]["mode"]) == "follow" and items.said.any(func(x): return str(x[1]).contains("No more loose stones")), "nothing left in reach: he says so and follows")
	town.hire.end(town.staff["hw_1"], "")

	# 9. Slice 5 (G14_S5_HAUL_PLAN.md): "Haul my piles".
	clock[0] = _work_morning(clock[0])
	var oak: int = int(items.table.number_of("log_oak"))
	var stone_n: int = int(items.table.number_of("stone"))
	var ft: Dictionary = town.town_of(str(town.staff["hw_1"]["town"]))
	items.piles = [[700, Vector3(420.0, 10.0, 400.0), oak, 5, "hire:finn"], [701, Vector3(440.0, 10.0, 400.0), oak, 3, "hire:other"]]
	items.goods = [[950, Vector3(400.0, 10.0, 430.0), stone_n, 6, "hire:finn"]]
	ft["hire_piles"] = [[700.0, "hire:finn", town._now(), 420.0, 10.0, 400.0, float(oak)], [701, "hire:other", town._now(), 440.0, 10.0, 400.0, oak], [950, "hire:finn", town._now(), 400.0, 10.0, 430.0, stone_n]]
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	items.coins[2] = 100
	items.said.clear()
	check(town.hire.talk(2, "hw_1", "hask").contains("3 hours for 6 copper") and town.hire.talk(2, "hw_1", "hask").contains("11 hours for 20 copper") and town.hire.talk(2, "hw_1", "hask").contains("2 logs a trip"), "haul price: his time, 2 shoulder logs a trip")
	check(town.hire.talk(2, "hw_1", "hpay_5") == "I can't." and int(items.coins[2]) == 100, "an hour count not on the list: refused")
	check(town.hire.talk(2, "hw_1", "hpay_3").begins_with("Done") and int(items.coins[2]) == 94, "finn pays 6 for 3 hours")
	check(town.hire.talk(2, "hw_1", "bring").contains("another order") and town.hire.talk(2, "hw_1", "cut").contains("not trees") and town.hire.talk(2, "hw_1", "pay_25").contains("haul"), "a haul does not mix with other orders")
	items._peer_pos[2] = Vector3(400.0, 10.0, 400.0)
	check(town.hire.talk(2, "hw_1", "haul").contains("to where you stand"), "haul them here")
	var hsteps: int = 0
	while town.hire.hired(town.staff["hw_1"]) and hsteps < 40:
		var hs: Vector2 = town.hire._spot(town.staff["hw_1"]["hired"])
		npcs.npcs["hw_1"]["pos"] = Vector3(hs.x, 10.0, hs.y)
		town.hire.work(1.0 / 60.0)
		hsteps += 1
	var at_spot: Array = (items.piles + items.goods).filter(func(r): return str(r[4]) == "hire:finn" and int(r[3]) > 0 and Vector2(r[1].x, r[1].z).distance_to(Vector2(400.0, 400.0)) < 3.0)
	var oak_n: int = at_spot.filter(func(r): return int(r[2]) == oak).reduce(func(a, r): return a + int(r[3]), 0)
	var stone_at: int = at_spot.filter(func(r): return int(r[2]) == stone_n).reduce(func(a, r): return a + int(r[3]), 0)
	check(oak_n == 5 and stone_at == 6 and int(items.piles[0][3]) == 0 and int(items.goods[0][3]) == 0, "her 5 oak logs and 6 stones are at her spot (%d, %d in %d steps)" % [oak_n, stone_at, hsteps])
	check(items.piles.filter(func(r): return str(r[4]) == "hire:finn" and int(r[2]) == oak and int(r[3]) > 0 and int(r[3]) <= 2).size() >= 1 and items.piles.filter(func(r): return int(r[3]) > 2 and str(r[4]) == "hire:finn" and Vector2(r[1].x, r[1].z).distance_to(Vector2(400.0, 400.0)) < 3.0).size() == 0, "logs come 2 a trip (the stand-in lays a pile a trip)")
	check(int(items.piles[1][3]) == 3, "another player's kept pile is not touched")
	check(not town.hire.hired(town.staff["hw_1"]) and items.said.any(func(x): return str(x[1]).contains("All your piles in reach are here")) and int(items.coins[2]) == 94 + 6 - ceili(float(hsteps) / 60.0 * town.hire._hour_copper()), "all hauled: he says so; the hours not worked paid back")
	check((ft["hire_piles"] as Array).all(func(p): return int(p[0]) != 700 and int(p[0]) != 950), "the emptied piles leave the kept list")

	items.piles = [[710, Vector3(430.0, 10.0, 400.0), oak, 6, "hire:finn"], [711, Vector3(400.0, 10.0, 470.0), oak, 4, "hire:finn"]]
	ft["hire_piles"] = [[710, "hire:finn", town._now(), 430.0, 10.0, 400.0, oak], [711, "hire:finn", town._now(), 400.0, 10.0, 470.0, oak]]
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	town.hire.talk(2, "hw_1", "hpay_3")
	town.hire.talk(2, "hw_1", "haul")
	town.staff["hw_1"]["hired"]["bad"] = [711.0]
	for k in 2:   # a trip out, then a load on his shoulder
		var hs2: Vector2 = town.hire._spot(town.staff["hw_1"]["hired"])
		npcs.npcs["hw_1"]["pos"] = Vector3(hs2.x, 10.0, hs2.y)
		town.hire.work(1.0 / 30.0)
	check((town.staff["hw_1"]["hired"].get("load", []) as Array).size() == 2 and int(town.staff["hw_1"]["hired"]["load"][1]) == 2 and town.staff["hw_1"]["hired"]["bad"][0] is int, "he carries 2 logs; skipped ids are ints after a load")
	var c2: int = int(items.coins[2])
	check(town.hire.talk(2, "hw_1", "home").contains("hours I did not work") and items.piles.any(func(r): return str(r[4]) == "hire:finn" and int(r[3]) == 2 and Vector2(r[1].x, r[1].z).distance_to(Vector2(400.0, 400.0)) < 3.0) and int(items.coins[2]) > c2, "'Go back': the 2 logs he carries go on her pile at the spot; the hours paid back")
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	town.hire.talk(2, "hw_1", "hpay_3")
	town.hire.talk(2, "hw_1", "haul")
	items.said.clear()
	town.staff["hw_1"]["hired"]["work_h"] = 3.0
	town.hire.work(1.0 / 60.0)
	check(not town.hire.hired(town.staff["hw_1"]) and items.said.any(func(x): return str(x[1]).contains("hours you paid are used")), "his paid haul hours used: he stops")
	ft["hire_piles"] = []
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	check(town.hire.talk(2, "hw_1", "hpay_3").begins_with("No piles are kept for you"), "no kept piles: nothing to pay for")
	var birch: int = int(items.table.number_of("log_birch"))
	var pine: int = int(items.table.number_of("log_spruce"))
	items.piles = [[720, Vector3(420.0, 10.0, 400.0), oak, 1, "hire:finn"], [721, Vector3(425.0, 10.0, 400.0), birch, 1, "hire:finn"], [722, Vector3(430.0, 10.0, 400.0), pine, 1, "hire:finn"]]
	ft["hire_piles"] = [[720, "hire:finn", town._now(), 420.0, 10.0, 400.0, oak], [721, "hire:finn", town._now(), 425.0, 10.0, 400.0, birch], [722, "hire:finn", town._now(), 430.0, 10.0, 400.0, pine]]
	town.staff["hw_1"]["paid_day"] = town._day(town._now())
	items.said.clear()
	town.hire.talk(2, "hw_1", "hpay_3")
	town.hire.talk(2, "hw_1", "haul")
	var h3: int = 0
	while town.hire.hired(town.staff["hw_1"]) and h3 < 30:
		var hs3: Vector2 = town.hire._spot(town.staff["hw_1"]["hired"])
		npcs.npcs["hw_1"]["pos"] = Vector3(hs3.x, 10.0, hs3.y)
		town.hire.work(1.0 / 60.0)
		h3 += 1
	check(birch > 0 and pine > 0 and not town.hire.hired(town.staff["hw_1"]) and h3 <= 12 and items.said.any(func(x): return str(x[1]).contains("All your piles in reach")), "3 log kinds: the third drop pile (4.5 m out) is not hauled again; done in %d steps" % h3)

	# 10. Slice 6 (G14_S6_MINE_HIRE_PLAN.md): hire a town miner.
	clock[0] = _work_morning(clock[0])
	for i in 3:
		var mid_id: String = "hm_%d" % i
		town.staff[mid_id] = {"id": mid_id, "town": "town_3", "name": "Brann%d" % i, "role": "miner", "paid_day": town._day(town._now()), "tools": [{"class": "pick", "id": "copper_pickaxe", "uses": 100.0}]}
		t["staff"].append(mid_id)
		npcs.npcs[mid_id] = {"pos": Vector3(5.0, 10.0, 5.0)}
	items.stone_number = int(items.table.number_of("stone"))
	items.coins[2] = 100
	items.goods = []
	items.said.clear()
	t["hire_piles"] = []
	if town.hire.hired(town.staff["hw_1"]):
		town.hire.end(town.staff["hw_1"], "")
	check(town.hire.talk(2, "hw_1", "mask") == "I have no pick. Ask a miner.", "a worker has no pick: he names a miner")
	check(town.hire.talk(2, "hm_0", "mask").contains("3 hours for 6 copper") and town.hire.talk(2, "hm_0", "mask").contains("11 hours for 20 copper"), "the miner's price: his time")
	check(town.hire.talk(2, "hm_0", "pay_25").contains("nothing else") and town.hire.talk(2, "hm_0", "mpay_5") == "I can't.", "a miner takes only the mine order, on the listed hours")
	check(town.hire.talk(2, "hm_0", "mpay_11").begins_with("Done") and int(items.coins[2]) == 80, "finn pays 20 for a work day")
	check(town.hire._may_hire("newkey", town.staff["hm_1"], t).contains("free hands are out"), "3 miners: only 1 may be lent (the miners are counted)")
	items._peer_pos[2] = Vector3(500.0, 10.0, 500.0)   # yaw 0: the strip runs to (500, 480)
	items.rocks = [[800, Vector3(500.0, 10.0, 490.0), 3], [801, Vector3(530.0, 10.0, 490.0), 5], [803, Vector3(502.0, 10.0, 485.0), 2]]
	check(town.hire.talk(2, "hm_0", "mine").contains("I break the rocks here"), "mine here")
	var first_at: Array = town.staff["hm_0"]["hired"]["at"]
	check(Vector2(float(first_at[0]), float(first_at[1])).distance_to(Vector2(500.0, 500.0)) < 0.2, "he walks to the strip's start first (%s)" % str(first_at))
	npcs.npcs["hm_0"]["pos"] = Vector3(5.0, 10.0, 5.0)
	town.hire.work(1.0 / 15.0)
	check(int(items.rocks[0][2]) == 3 and not town.staff["hm_0"]["hired"].has("rock"), "not at the strip: no look, no blow")
	npcs.npcs["hm_0"]["pos"] = Vector3(500.0, 10.0, 500.0)
	town.hire.work(1.0 / 15.0)
	var rock_at: Array = town.staff["hm_0"]["hired"].get("rock", [])
	check(rock_at.size() == 3 and absf(float(rock_at[2]) - 490.0) < 0.1 and int(items.rocks[0][2]) == 3, "at the strip's start he finds the nearest rock (10 m off) and strikes nothing yet")
	town.hire.work(1.0 / 15.0)
	check(int(items.rocks[0][2]) == 3, "the rock 10 m away: no blow from afar; he walks to it first")
	var far_hit_ok: bool = true
	for k in 40:
		if not town.staff["hm_0"]["hired"].has("strip"):
			break   # no rock left: he follows her now
		var ms: Vector2 = town.hire._spot(town.staff["hm_0"]["hired"])
		npcs.npcs["hm_0"]["pos"] = Vector3(ms.x, 10.0, ms.y)
		var far_was: int = int(items.rocks[2][2])
		town.hire.work(1.0 / 15.0)
		if int(items.rocks[2][2]) < far_was and ms.distance_to(Vector2(502.0, 485.0)) > 2.0:
			far_hit_ok = false
	var mined_n: int = items.goods.filter(func(g): return str(g[4]) == "hire:finn" and int(g[2]) == items.stone_number and Vector2(g[1].x, g[1].z).distance_to(Vector2(500.0, 490.0)) < 2.0).reduce(func(a, g): return a + int(g[3]), 0)
	check(mined_n == 3 and int(items.rocks[0][2]) == 0 and int(items.rocks[1][2]) == 5, "3 stones broken from the first rock, on her piles by it; the rock 30 m off the strip is left (%d)" % mined_n)
	check(int(items.rocks[2][2]) == 0 and far_hit_ok, "the rock 15 m along: struck only once he stands at it")
	check(float(town.staff["hm_0"]["tools"][0]["uses"]) == 95.0, "his pick wore a use a blow, none on a look (%s)" % str(town.staff["hm_0"]["tools"][0]["uses"]))
	check((t["hire_piles"] as Array).size() >= 1 and str(t["hire_piles"][0][1]) == "hire:finn", "her stone piles are kept for her (slice 5 can haul them)")
	check(str(town.staff["hm_0"]["hired"]["mode"]) == "follow" and items.said.any(func(x): return str(x[1]).contains("No rock left here")), "no rock left: he says so and follows")
	var c3: int = int(items.coins[2])
	check(town.hire.talk(2, "hm_0", "home").contains("hours I did not work") and int(items.coins[2]) > c3, "'Go back': the hours not worked paid back")
	town.hire.talk(2, "hm_0", "mpay_3")
	town.hire.talk(2, "hm_0", "mine")
	items.rocks = [[802, Vector3(500.0, 10.0, 492.0), 9]]
	items.said.clear()
	town.staff["hm_0"]["hired"]["work_h"] = 3.0
	town.hire.work(1.0 / 15.0)
	check(not town.hire.hired(town.staff["hm_0"]) and items.said.any(func(x): return str(x[1]).contains("hours you paid are used")), "his paid mining hours used: he stops")
	town.staff["hm_0"]["tools"][0]["uses"] = 0.0
	check(town.hire.talk(2, "hm_0", "mpay_3").contains("pick is broken"), "a miner with a broken pick is not hired")

	town.staff["hw_0"]["paid_day"] = town._day(town._now())   # the clock moved on in sections 6 to 10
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

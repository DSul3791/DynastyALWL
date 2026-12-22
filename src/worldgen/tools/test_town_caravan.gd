extends SceneTree

# Caravan guard (NEW_LOOPS idea 5; src/stream/town_caravan.gd) on a real town, with the bandit side stood in:
#   1. a trip near the town, or with no camp near its line, is not watched; a watched one posts a guard job and the carter waits;
#   2. a guard takes the job; the wagon waits for him, then leaves; only guards with the wagon count;
#   3. the ambush: a guard refuses and wins (full pay at the yard), pays (town purse, half pay), loses (cargo share to the stash);
#   4. no guard: the town pays the toll; funds short: the cargo share; a town guard NPC halves the toll;
#   5. a poor town posts no job; pay of a guard not on line is kept (paid at the board), and lost after pay_keep_days.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_caravan.gd

const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const TownScript := preload("res://src/stream/server_town.gd")
const TownCaravan := preload("res://src/stream/town_caravan.gd")

const DIR := "user://test_town_caravan"
const DAY := 86400.0
const HOUR := 3600.0

var failures: int = 0
var clock: Array = [100.0 * DAY + 9.0 * HOUR]
var at: Dictionary = {}       # peer -> Vector3
var paid: Array = []          # [peer, copper]
var stashed: Array = []       # [cell, pieces]
var tolls: Array = []         # [peer, cell, copper, done]
var marks: Array = []        # [peers, on]
var camp: Array = [{"cell": [3, 4], "fire": [600.0, 100.0], "level": 2, "copper": 10}]


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp", "items.json"]:
		DirAccess.remove_absolute(DIR + "/" + f)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return 10.0
	items.game_seconds = func(): return clock[0]
	items.setup(ItemTableScript.load_default(), DIR)

	var town = TownScript.new()
	town.game_seconds = func(): return clock[0]
	town.ground_height = func(_x, _z): return 10.0
	town.setup(DIR)
	town.items = items
	var cv = TownCaravan.new(town)
	var cc: Dictionary = cv.cfg()
	check(not cc.is_empty() and int(cc.get("wagon_mult", 0)) == 4, "the caravan numbers load")
	cv.watch = func(a: Vector2, b: Vector2, reach: float):
		for w in camp:
			var fire: Vector2 = Vector2(float(w["fire"][0]), float(w["fire"][1]))

			if fire.distance_to(Geometry2D.get_closest_point_to_segment(fire, a, b)) <= reach:
				return w

		return {}
	cv.toll = func(peer, cell, copper, done):
		tolls.append([peer, cell, copper, done])
		return true
	cv.stash = func(cell, pieces): stashed.append([cell, pieces])
	cv.pos_of = func(peer): return at.get(peer, Vector3.INF)
	cv.pay = func(peer, copper):
		paid.append([peer, copper])
		return true
	cv.tell = func(_p, _t): pass
	cv.mark = func(peers, on): marks.append([peers, on])

	var ore: String = str(items.town_item_number("copper_ore"))
	var t: Dictionary = {"id": "town_5", "x": 0.0, "z": 0.0, "radius_m": 300.0, "log": [], "staff": [], "works": [], "funds_copper": 2000, "hall": {"x": 0.0, "z": 0.0}}
	town.towns.append(t)
	var yard: Vector2 = Vector2(20.0, 0.0)
	var site: Vector2 = Vector2(1000.0, 0.0)
	var toll: int = 10 * int(cc["wagon_mult"])
	var pay: int = maxi(int(cc["pay_min"]), int(round(toll * float(cc["pay_mult"]))))
	var cart: Vector3 = Vector3(yard.x, 10.0, yard.y)

	# 1. Watched or not.
	check(not cv.hold(t, Vector2(200.0, 0.0), yard, cart) and not t.has("caravan"), "a drop-off site near the hall: no watch")
	check(not cv.hold(t, Vector2(0.0, 1000.0), yard, cart) and not t.has("caravan"), "no camp near the line: no watch")
	check(cv.hold(t, site, yard, cart) and str(t["caravan"]["state"]) == "posted", "a camp near the line: Pax posts a guard job; the carter waits")
	check(int(t["caravan"]["copper"]) == toll and int(t["caravan"]["pay"]) == pay, "toll = walker toll x wagon_mult (%d); pay = max(pay_min, toll x pay_mult) (%d)" % [toll, pay])
	check(cv.offer(t).get("pay", 0) == pay and int(cv.offer(t)["left"]) == int(cc["guards"]), "the board shows the job")

	# 2. Taking it; the wait.
	check(cv.take(t, 7, "mara", "Mara").begins_with("You take the job"), "a player takes the job")
	check(cv.take(t, 7, "mara", "Mara") == "You already guard the wagon.", "not twice")
	cv.take(t, 8, "finn", "Finn")
	check(cv.take(t, 9, "ola", "Ola").begins_with("Enough guards"), "at most %d guards" % int(cc["guards"]))
	at[7] = Vector3(500.0, 10.0, 500.0)
	clock[0] += 0.5 * HOUR
	check(cv.hold(t, site, yard, cart), "taken: the carter waits for his guard")
	at[7] = Vector3(yard.x + 5.0, 10.0, yard.y)
	check(not cv.hold(t, site, yard, cart) and str(t["caravan"]["state"]) == "out", "the guard at the wagon: it leaves")
	check(t["caravan"]["with"] == ["mara"], "only the guard at the wagon goes with it (Finn did not come)")
	check(marks.back() == [[7, 8], true], "the job's guards are asked no toll of their own (%s)" % str(marks))

	# 3a. The ambush, refused and won.
	var job: Dictionary = {"cargo": {ore: 40}}
	cart = Vector3(900.0, 10.0, 0.0)
	at[7] = cart
	check(not cv.step(t, job, cart) and tolls.is_empty(), "near the drop-off site: no ambush")
	cart = Vector3(600.0, 10.0, 0.0)
	at[7] = cart + Vector3(5.0, 0.0, 0.0)
	t["caravan"]["cell"] = [3.0, 4.0]   # as reloaded from JSON
	check(cv.step(t, job, cart) and tolls.size() == 1 and int(tolls[0][0]) == 7 and int(tolls[0][2]) == toll, "by the camp: its walkers stop the wagon and ask the guard")
	check(cv.step(t, job, cart), "the wagon stands while the toll is open")
	(tolls[0][3] as Callable).call("won")
	check(not cv.step(t, job, cart) and str(t["caravan"]["result"]) == "won", "driven off: the wagon goes on")
	check(not cv.step(t, job, Vector3(500.0, 10.0, 0.0)) and tolls.size() == 1, "one ambush a trip")
	var funds: int = int(t["funds_copper"])
	at[7] = Vector3(yard.x, 10.0, yard.y)
	cv.home(t, job)
	check(paid == [[7, pay]] and int(t["funds_copper"]) == funds - pay and not t.has("caravan"), "won: full pay at the yard, from the funds (%s)" % str(paid))
	check(marks.back()[1] == false and (marks.back()[0] as Array).has(7), "home: the guards' toll pass ends")

	# 3b. Paid from the town purse: half pay, the toll from the funds.
	_trip(cv, t, site, yard, 7)
	cart = Vector3(600.0, 10.0, 0.0)
	at[7] = cart
	cv.step(t, job, cart)
	funds = int(t["funds_copper"])
	(tolls.back()[3] as Callable).call("paid")
	cv.step(t, job, cart)
	paid.clear()
	at[7] = Vector3(yard.x, 10.0, yard.y)
	cv.home(t, job)
	var half: int = int(round(pay * float(cc["paid_share"])))
	check(paid == [[7, half]] and int(t["funds_copper"]) == funds - toll - half, "paid: the town pays the toll, the guard gets half pay (%s)" % str(paid))

	# 3c. Lost: the cargo share to the camp stash, a little pay, kept for Tom (he is away from the yard).
	_trip(cv, t, site, yard, 7)
	at[7] = cart
	cv.step(t, job, cart)
	(tolls.back()[3] as Callable).call("lost")
	check(int(job["cargo"][ore]) == 30 and stashed.size() == 1 and stashed[0][1] == [{"id": "copper_ore", "count": 10}], "lost: take_share of the cargo goes to the camp stash (%s)" % str(stashed))
	paid.clear()
	at.erase(7)
	cv.home(t, job)
	var little: int = int(round(pay * float(cc["lost_share"])))
	check(paid.is_empty() and t["caravan_book"]["mara"][0] == little, "not on line: Tom keeps his pay (%s)" % str(t.get("caravan_book", {})))
	check(cv.claim(t, 7, "mara") == little and paid == [[7, little]] and not t["caravan_book"].has("mara"), "paid at the job board later")

	# 4. No guard: the town pays; funds short: the cargo share; a town guard halves the toll.
	_trip(cv, t, site, yard, -1)
	funds = int(t["funds_copper"])
	cv.step(t, job, cart)
	check(int(t["funds_copper"]) == funds - toll and str(t["caravan"]["result"]) == "toll", "no guard: the carter pays the toll")
	cv.home(t, job)
	job["cargo"] = {ore: 3}
	_trip(cv, t, site, yard, -1)
	t["funds_copper"] = 5
	stashed.clear()
	cv.step(t, job, cart)
	check(int(job["cargo"][ore]) == 2 and stashed.size() == 1 and int(t["funds_copper"]) == 5, "funds short: the bandits take cargo (at least one piece)")
	cv.home(t, job)
	t["funds_copper"] = 2000
	town.staff["g1"] = {"role": "guard"}
	t["staff"] = ["g1"]
	_trip(cv, t, site, yard, -1)
	check(bool(t["caravan"]["npc"]), "nobody took the job: a town guard goes with the wagon")
	funds = int(t["funds_copper"])
	cv.step(t, job, cart)
	check(int(t["funds_copper"]) == funds - int(round(toll * float(cc["npc_share"]))), "the town guard talks the toll down")
	cv.home(t, job)
	t["staff"] = []

	# 5. A poor town: no job, the wagon goes alone. Kept pay is gone after pay_keep_days.
	t["funds_copper"] = 50
	check(not cv.hold(t, site, yard, Vector3(yard.x, 10.0, yard.y)) and str(t["caravan"]["state"]) == "out" and cv.offer(t).is_empty(), "a poor town posts no guard job")
	cv.home(t, job)
	t["caravan_book"] = {"finn": [20, town._day(clock[0])]}
	clock[0] += (float(cc["pay_keep_days"]) + 1.0) * DAY
	check(cv.claim(t, 8, "finn") == 0 and not t["caravan_book"].has("finn"), "kept pay is gone after pay_keep_days")

	# A guard who took the job and never came: no pay.
	t["funds_copper"] = 2000
	_trip(cv, t, site, yard, -1)
	cv.home(t, job)
	cv.hold(t, site, yard, Vector3(yard.x, 10.0, yard.y))
	cv.take(t, 9, "ola", "Ola")
	at.erase(9)
	clock[0] += 1.1 * HOUR
	cv.hold(t, site, yard, Vector3(yard.x, 10.0, yard.y))
	cv.step(t, job, cart)
	paid.clear()
	cv.home(t, job)
	check(paid.is_empty() and not t.get("caravan_book", {}).has("ola"), "a guard who never came is not paid")

	# A quiet trip (the camp cleared after the post): half pay only for a guard who came home with the wagon.
	_trip(cv, t, site, yard, 7)
	var kept_camp: Array = camp.duplicate()
	camp.clear()
	tolls.clear()
	at[7] = cart
	cv.step(t, job, cart)
	check(tolls.is_empty() and bool(t["caravan"]["met"]), "the camp gone since the post: no ambush")
	camp.assign(kept_camp)
	paid.clear()
	at[7] = Vector3(400.0, 10.0, 0.0)
	cv.home(t, job)
	check(paid.is_empty(), "no ambush and he left the wagon: no pay")
	_trip(cv, t, site, yard, 7)
	at[7] = Vector3(yard.x, 10.0, yard.y)
	cv.home(t, job)
	check(paid == [[7, half]], "no ambush, home with the wagon: half pay (%s)" % str(paid))

	# The log shows a guard's shown name, never his character key.
	home_clear(cv, t, job)
	cv.name_of = func(peer): return "Shown%d" % int(peer)
	cv.hold(t, site, yard, Vector3(yard.x, 10.0, yard.y))
	cv.take(t, 11, "secretkey")
	check(t["log"].any(func(l): return str(l).contains("Shown11")) and not t["log"].any(func(l): return str(l).contains("secretkey")), "the log names the guard by shown name, never the key")

	print("test_town_caravan: ", "PASS" if failures == 0 else "%d FAILURES" % failures)
	quit(1 if failures > 0 else 0)


# A new watched trip to the yard's door: posted, (a guard peer >= 0 takes it and stands at the wagon), it leaves.
func _trip(cv, t: Dictionary, site: Vector2, yard: Vector2, peer: int) -> void:
	var cart: Vector3 = Vector3(yard.x, 10.0, yard.y)
	cv.hold(t, site, yard, cart)

	if peer >= 0:
		cv.take(t, peer, "mara", "Mara")
		at[peer] = cart
	else:
		clock[0] += 1.1 * HOUR

	cv.hold(t, site, yard, cart)


func home_clear(cv, t: Dictionary, job: Dictionary) -> void:
	if t.has("caravan"):
		clock[0] += 1.1 * HOUR
		cv.hold(t, Vector2(1000.0, 0.0), Vector2(20.0, 0.0), Vector3(20.0, 10.0, 0.0))
		cv.home(t, job)

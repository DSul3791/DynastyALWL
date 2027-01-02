extends SceneTree

# The early sawyer (Dave 26 Dec 2026: "npcs with saws should be making planks and boards like crazy by day 3"; NPC_NEEDS_PLAN 3.13;
# src/stream/hand_saw.gd): hired once the yard holds softwood logs, before the sawmill; saws one softwood log at the yard bench in
# steps_a_log / saw_speed steps (Planks by hand: 6 lumber, one saw use); lays the lumber on the yard's goods end; no saw, no lumber;
# moves to the mill when it stands.
#   godot --headless --path . --script res://src/worldgen/tools/test_hand_saw.gd

const TownScript := preload("res://src/stream/server_town.gd")
const HandSaw := preload("res://src/stream/hand_saw.gd")
const DIR := "user://test_hand_saw"

var failures: int = 0


class FakeTable:
	func is_softwood_log(n: int) -> bool:
		return n == 112   # log_spruce

	func entry(id: String) -> Dictionary:
		return {"saw_speed": 0.5} if id == "copper_saw" else {"saw_speed": 1.0}


class FakeTrade:   # one vendor's saws: [vendor, item, price, durability]
	var stock: Dictionary = {"bronze_saw": 1, "copper_saw": 1}
	var bought: Array = []

	func town_tool_offers(cls: String) -> Array:
		var out: Array = []

		if cls == "saw":
			for id in stock:
				if int(stock[id]) > 0:
					out.append(["tinker", id, 58 if id == "bronze_saw" else 42, 1800 if id == "bronze_saw" else 1200])

		return out

	func town_buy(_npc: String, id: String, copper: int, _n: int = 1) -> bool:
		stock[id] = int(stock[id]) - 1
		bought.append([id, copper])
		return true


class FakeItems:
	var table: FakeTable = FakeTable.new()
	var piles: Dictionary = {11: 2, 12: 5}   # pile id -> logs: 11 spruce, 12 oak
	var goods: Dictionary = {}

	func crew_pile_count(id: int, _town: String) -> int:
		return int(piles.get(id, 0))

	func crew_pile_take(id: int, _town: String, n: int) -> Array:
		var got: int = mini(int(piles.get(id, 0)), n)
		piles[id] = int(piles.get(id, 0)) - got
		return [id, got]

	func town_item_number(_item: String) -> int:
		return 900

	func town_item_id(num: int) -> String:   # the yard's goods piles by kind (server_town _pile_count; sawyers by need read the yard's lumber)
		return "lumber" if num == 900 else ""

	func crew_pile_goods(id: int, _at: Vector3, num: int, count: int, _town: String) -> int:
		goods[num] = int(goods.get(num, 0)) + count
		return id if id >= 0 else 77


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var town = TownScript.new()
	town.game_seconds = func(): return 200.0 * 86400.0 + 9.0 * 3600.0
	town.ground_height = func(_x, _z): return 10.0
	town.setup(DIR)
	var fake: FakeItems = FakeItems.new()
	town.items = fake
	town.cfg["works"]["sawmill"]["by_hand"].merge({"logs_a_trip": 1, "mill_max_m": 1000.0, "sawyers": 1}, true)   # the one-log, one-sawyer path (test_town_lumber_rate.gd: two logs, more sawyers, a far mill)
	var t: Dictionary = {"id": "hs", "staff": [], "jobs": [], "works": [], "log": [],
		"yard": {"x": 0.0, "z": 60.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0, "pile_order": ["100"], "piles": {"100": 12}}}
	check(not HandSaw.tick(town, t), "only oak in the yard: no sawyer yet (Planks by hand takes a softwood log)")
	t["yard"]["pile_order"] = ["100", "112"]
	t["yard"]["piles"]["112"] = 11
	check(HandSaw.tick(town, t), "softwood logs in the yard: Tom may hire the sawyer before the sawmill")
	var trade: FakeTrade = FakeTrade.new()
	town.trade = trade
	t["funds_copper"] = 100 + town._buy_reserve(t)
	var rec: Dictionary = HandSaw.give_saw(town, t, {"id": "hs_npc1", "role": "sawyer"})
	check((rec.get("tools", []) as Array).is_empty() and trade.bought.is_empty() and int(t.get("buy_due", -1)) == town._day(town._now()),
		"away from the stalls: no saw yet; Tom's buy round is due today (in person, review #3121)")
	town._at_stalls = true   # Tom at the vendors' stalls on his round (_sell_round's buy leg)
	t["funds_copper"] = 20
	rec = HandSaw.give_saw(town, t, rec)
	check((rec.get("tools", []) as Array).is_empty() and trade.bought.is_empty() and int(t["funds_copper"]) == 20, "too few funds: no saw out of nothing (review #3121: NPC same rules)")
	t["funds_copper"] = 100 + town._buy_reserve(t)
	rec = HandSaw.give_saw(town, t, rec)
	check((rec.get("tools", []) as Array).size() == 1 and str(rec["tools"][0]["id"]) == "copper_saw" and trade.bought == [["copper_saw", 42]] and int(t["funds_copper"]) == 58 + town._buy_reserve(t),
		"Tom buys the copper saw from the vendor with the town funds (%s, %s)" % [str(rec.get("tools", [])), str(trade.bought)])
	HandSaw.give_saw(town, t, rec)
	check(trade.bought.size() == 1, "one saw: no second buy")
	town.staff[str(rec["id"])] = rec
	var job: Dictionary = HandSaw.saw_job(town, t)
	check(bool(job.get("by_hand", false)) and (job["at"] as Array).size() == 2, "the saw order stands at the yard bench (%s)" % str(job["at"]))
	job["workers"] = [str(rec["id"])]
	check(HandSaw.steps_a_log(town, "copper_saw") == 24 and HandSaw.steps_a_log(town, "hand_saw") == 12, "a copper saw takes twice the Iron saw's steps a log (12: a player's 24 s Planks by hand at 75 steps a game hour)")
	HandSaw.saw_step(town, t, job)
	check(str(job.get("go", {}).get("kind", "")) == "112", "he walks to the spruce pile, not the oak (%s)" % str(job.get("go", {})))
	HandSaw.saw_step(town, t, job)   # at the pile: one log
	check(int(job.get("log", 0)) == 1 and int(fake.piles[11]) == 1, "one log off the spruce pile")
	var steps: int = 0

	while int(job.get("log", 0)) > 0 and steps < 40:
		HandSaw.saw_step(town, t, job)
		steps += 1

	check(steps == 24 and int(job.get("lumber", 0)) == 6 and float(rec["tools"][0]["uses"]) == 1199.0, "24 cuts with the copper saw: 6 lumber, one saw use (%d steps)" % steps)
	check(str(job.get("go", {}).get("to", "")) == "goods", "with lumber in hand he walks to the goods end")
	HandSaw.saw_step(town, t, job)
	check(int(fake.goods.get(900, 0)) == 6 and int(job.get("lumber", 0)) == 0 and int(t.get("lumber_sawn", 0)) == 6, "the lumber goes on the yard's goods pile")
	rec["tools"][0]["uses"] = 0.0
	t["funds_copper"] = town._buy_reserve(t)
	job.erase("go")
	job["log"] = 1
	HandSaw.saw_step(town, t, job)
	check(int(job["log"]) == 1 and bool(job.get("no_saw", false)) and trade.bought.size() == 1, "a worn-out saw and no funds above the reserve: no cuts, he waits at the bench")
	t["funds_copper"] = 100 + town._buy_reserve(t)
	town._at_stalls = false
	t.erase("buy_due")
	HandSaw.saw_step(town, t, job)
	check(trade.bought.size() == 1 and not t.has("buy_due"), "Tom asks again only after by_hand.saw_try_h")
	job["saw_try_s"] = -1.0e9
	t["staff"] = [str(rec["id"])]
	town._at_stalls = true
	HandSaw.buy_round(town, t)   # at the stalls on his round
	town._at_stalls = false
	HandSaw.saw_step(town, t, job)
	check(trade.bought.size() == 2 and str(trade.bought[1][0]) == "bronze_saw" and (rec["tools"] as Array).size() == 1 and int(job.get("cuts", 0)) == 1,
		"no copper saw left: he gets what he can, a bronze saw, and cuts on (%s)" % str(rec["tools"]))
	t["works"] = ["sawmill"]
	t["sawmill"] = {"state": "built", "at": [300.0, 40.0]}
	t["jobs"] = [job]
	town.staff[str(rec["id"])]["role"] = "sawyer"
	t["staff"] = [str(rec["id"])]
	HandSaw.tick(town, t)
	check(not job.has("by_hand") and job["at"] == [300.0, 40.0], "the sawmill stands: the saw order moves there")
	var t2: Dictionary = {"id": "hn", "staff": ["hn_s1"], "jobs": [], "works": [], "log": [], "funds_copper": 5000,
		"yard": {"x": 0.0, "z": 60.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0, "goods": [], "pile_order": ["112"], "piles": {"112": 11}},
		"build_keep": {"day": town._day(town._now()), "goods": {"lumber": 600}}}
	town.staff["hn_s1"] = {"id": "hn_s1", "town": "hn", "role": "sawyer", "wage_copper": 60}
	var need: Dictionary = town.cfg["works"]["sawmill"]["by_hand"].get("need", {})
	fake.piles[11] = int(need.get("logs_a_sawyer", 10)) - 1
	check(not HandSaw.tick(town, t2), "past by_hand.sawyers: fewer than need.logs_a_sawyer softwood logs a sawyer on the yard: no more sawyers")
	fake.piles[11] = 30
	t2["build_keep"]["goods"]["lumber"] = 0
	check(not HandSaw.tick(town, t2), "logs pile up but the builds lack no lumber: no more sawyers")
	t2["build_keep"]["goods"]["lumber"] = 600
	t2["funds_copper"] = 100
	check(not HandSaw.tick(town, t2), "logs pile up and lumber is short, but the funds are under the spend floor and his wage: no hire")
	t2["funds_copper"] = 5000
	check(HandSaw.tick(town, t2) and str(t2["log"].back()).contains("another sawyer"), "logs pile up, lumber is short, funds above the floor: Tom hires another sawyer (HALL_FINISH_ESTIMATE.md: hall shell d25 with 3, d17 with 5) (%s)" % str(t2["log"]))
	check(not HandSaw.tick(town, t2), "one by-need hire a day")
	t2["staff"] = []
	for k in int(need.get("most", 0)):
		town.staff["hn_m%d" % k] = {"id": "hn_m%d" % k, "town": "hn", "role": "sawyer", "wage_copper": 60}
		t2["staff"].append("hn_m%d" % k)
	t2.erase("saw_need_day")
	check(int(need.get("most", 0)) >= 5 and town._rows_of("sawyer").size() >= int(need.get("most", 0)) and not HandSaw.tick(town, t2), "need.most sawyers (a staff row each): no more")
	print("test_hand_saw: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)

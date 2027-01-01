extends SceneTree

# Lumber rate (coordinator 28 Dec 2026: 2,306 lumber for the hall's pass line by d7; HALL_LUMBER_RATE.md in the project files;
# src/stream/hand_saw.gd): two softwood logs a trip, sawn at the bench before the lumber goes; by_hand.sawyers sawyers, each at his own
# bench; the first moves to the mill only within mill_max_m of the yard's goods end; the mill saws softwood only, two logs a trip.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_lumber_rate.gd

const TownScript := preload("res://src/stream/server_town.gd")
const HandSaw := preload("res://src/stream/hand_saw.gd")
const DIR := "user://test_town_lumber_rate"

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
	town.cfg["works"]["sawmill"]["by_hand"].merge({"logs_a_trip": 2, "mill_max_m": 100.0, "sawyers": 3}, true)
	var t: Dictionary = {"id": "hs", "staff": [], "jobs": [], "works": [], "log": [],
		"yard": {"x": 0.0, "z": 60.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0, "pile_order": ["100", "112"], "piles": {"100": 12, "112": 11}}}
	var rec: Dictionary = {"id": "hs_npc1", "role": "sawyer", "tools": [{"id": "copper_saw", "class": "saw", "uses": 1200.0}]}
	town.staff["hs_npc1"] = rec

	check(town._rows_of("sawyer").size() >= 3, "town.json has a staff row for each of the 3 sawyers (review #3143: no saw order without a hire)")

	# Two sawyers more, each at his own bench.
	check(HandSaw.tick(town, t), "no sawyer yet: Tom may hire one")
	var job: Dictionary = HandSaw.saw_job(town, t)
	t["jobs"].append(job)
	t["staff"].append("hs_npc1")
	check(HandSaw.tick(town, t), "1 of by_hand.sawyers 3: Tom may hire another")
	var job2: Dictionary = HandSaw.saw_job(town, t)
	t["jobs"].append(job2)
	check(str(job["id"]) == "hs_saw" and str(job2["id"]) == "hs_saw2" and bool(job2.get("by_hand", false)), "the second saw order: hs_saw2, by hand")
	check(absf(Vector2(float(job2["at"][0]), float(job2["at"][1])).distance_to(Vector2(float(job["at"][0]), float(job["at"][1]))) - 4.0) < 0.2, "his bench is bench_gap_m (4 m) from the first")
	town.staff["hs_npc2"] = {"id": "hs_npc2", "role": "sawyer"}
	town.staff["hs_npc3"] = {"id": "hs_npc3", "role": "sawyer"}
	t["staff"].append_array(["hs_npc2", "hs_npc3"])
	check(not HandSaw.tick(town, t), "3 sawyers: no more")

	# Two logs a trip, both sawn before the lumber goes.
	job["workers"] = ["hs_npc1"]
	HandSaw.saw_step(town, t, job)
	check(str(job.get("go", {}).get("kind", "")) == "112", "he walks to the spruce pile")
	HandSaw.saw_step(town, t, job)
	check(int(job.get("log", 0)) == 2 and int(fake.piles[11]) == 0, "two logs off the spruce pile (on the shoulder)")
	var steps: int = 0

	while int(job.get("log", 0)) > 0 and steps < 80:
		HandSaw.saw_step(town, t, job)
		steps += 1

	check(steps == 48 and int(job.get("lumber", 0)) == 12 and float(rec["tools"][0]["uses"]) == 1198.0, "48 cuts (a player's Planks by hand time): both logs sawn, 12 lumber, two saw uses (%d steps)" % steps)
	check(str(job.get("go", {}).get("to", "")) == "goods", "then the 12 lumber (36 kg) go to the goods end in one walk")

	# The mill: far, the sawyer stays by hand; near, only the first saw order moves.
	t["works"] = ["sawmill"]
	t["sawmill"] = {"state": "built", "at": [300.0, 40.0]}
	HandSaw.tick(town, t)
	check(bool(job.get("by_hand", false)) and not HandSaw.mill_near(town, t), "the mill 300 m from the yard: he keeps sawing by hand")
	var g: Vector3 = town._goods_spot(t["yard"], 0)
	t["sawmill"]["at"] = [g.x + 50.0, g.z]
	HandSaw.tick(town, t)
	check(not job.has("by_hand") and job["at"] == t["sawmill"]["at"] and bool(job2.get("by_hand", false)), "the mill 50 m off: the first sawyer moves there, the second stays at his bench")

	# At the mill: softwood only, two logs a trip.
	fake.piles[11] = 3
	job.erase("go")
	job["lumber"] = 0
	job["log"] = 0
	town._saw_step(t, job)
	check(str(job.get("go", {}).get("kind", "")) == "112", "the mill sawyer walks to the spruce pile, not the oak (%s)" % str(job.get("go", {})))
	town._saw_step(t, job)
	check(int(job.get("log", 0)) == 2 and int(fake.piles[11]) == 1, "two logs a trip to the mill")
	var sawn_was: int = int(t.get("lumber_sawn", 0))
	for _c in 6:   # works.sawmill.cuts_a_log 3 steps a log, 2 logs: a player's Lumber recipe time each
		town._saw_step(t, job)
	check(int(job.get("lumber", 0)) == 12 and int(t.get("lumber_sawn", 0)) == sawn_was + 12 and str(job.get("go", {}).get("to", "")) == "goods", "at the mill: 12 lumber, then to the goods end")
	fake.piles[11] = 0
	job.erase("go")
	job["lumber"] = 0
	town._saw_step(t, job)
	check(not job.has("go"), "only oak left: the mill sawyer takes no log (Plank needs a softwood log)")
	print("test_town_lumber_rate: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)

extends SceneTree

# The gatherer dries fruit for the reserve (winter savings W5; src/stream/town_berry_dry.gd): off by default; in summer with the rack standing
# and the reserve short he takes fresh berries (not a keeping food) out of the larder's kcal surplus, walks to the rack, dries a batch for
# craft_s x time_x a set and carries it to the yard; one look an hour; none in winter, with the reserve full, with no surplus; the rack gone:
# the fruit back. Real recipes.json and spoilage.json; a fake town and item server.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_berry_dry.gd

const D := preload("res://src/stream/town_berry_dry.gd")
const DAY := 86400.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeItems:
	const IDS := {1: "blueberries", 2: "raspberries", 3: "dried_berries", 4: "potato"}
	@warning_ignore("unused_private_class_variable")
	var _vitals_cfg: Dictionary = {"food": {"by_id": {"potato": 100, "dried_berries": 260}, "by_suffix": {"berries": 4}}}
	var season: String = "summer"

	func town_fills(group: String) -> Array:
		return ["blueberries", "raspberries"] if group == "berries" else [group]

	func town_item_number(id: String) -> int:
		for n in IDS:
			if IDS[n] == id:
				return n

		return 0

	func _season_of(_at: Vector3) -> String:
		return season


class FakeTown:
	var cfg: Dictionary = {}
	var items := FakeItems.new()
	var clock: float = 100.0 * DAY + 10.0 * 3600.0
	var yard: Dictionary = {}
	var logs: Array = []
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false

	func _now() -> float:
		return clock

	func _v3(p: Vector2) -> Vector3:
		return Vector3(p.x, 0.0, p.y)

	func _via_road(_rec: Dictionary, _npc: Dictionary, at: Vector3) -> Vector3:
		return at

	func _goods_spot(_y: Dictionary, _k: int) -> Vector3:
		return Vector3(40.0, 0.0, 0.0)

	func _larder_foods() -> Array:
		return ["blueberries", "raspberries", "dried_berries", "potato"]

	func _camp_has(_t: Dictionary, _id: String) -> int:
		return 0

	func _yard_count(_t: Dictionary, id: String) -> int:
		return int(yard.get(id, 0))

	func _yard_take(_t: Dictionary, id: String, n: int) -> int:
		var k: int = mini(n, int(yard.get(id, 0)))
		yard[id] = int(yard.get(id, 0)) - k
		return k

	func _yard_goods(_t: Dictionary, kind: String, n: int) -> void:
		var id: String = str(FakeItems.IDS.get(int(kind), kind))
		yard[id] = int(yard.get(id, 0)) + n

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)


func _init() -> void:
	var town := FakeTown.new()
	town.cfg = {"forage": {"meal_items": 4, "full_days": 10}, "reserve": {"days": 30, "min_days": 60}}
	town.yard = {"blueberries": 30, "raspberries": 2, "potato": 300}
	var t: Dictionary = {"id": "t1", "staff": ["a"], "works": ["warehouse"], "yard": {}, "drying_rack": {"state": "built", "spot": [20.0, 0.0]}}
	var rec: Dictionary = {"id": "g1", "name": "Kesska"}
	var npc: Dictionary = {"pos": Vector3(40.0, 0.0, 0.0)}

	# 1. Off by default.
	check(D.plan(town, t, rec, npc).is_empty() and not rec.has("dry"), "off by default: nothing")

	# 2. On, summer, the reserve short (0 of 72,000 kcal), surplus 30,128 - 24,000: 4 sets of 3 berries, the first member first.
	town.cfg["berry_dry"] = {"on": true, "keep": 40, "batch": 4, "time_x": 60.0, "look_h": 1.0}
	check(D.plan(town, t, rec, npc).is_empty() and not rec.has("dry") and int(town.yard["blueberries"]) == 30, "no recipes listed: none (the default list is empty)")
	rec.erase("dry_look_s")
	town.cfg["berry_dry"]["recipes"] = ["cook_dried_berries"]
	npc["pos"] = Vector3(0.0, 0.0, 0.0)
	check(D.plan(town, t, rec, npc).is_empty() and int(town.yard["blueberries"]) == 30 and not rec.has("dry_look_s"), "away from the yard's goods piles: no take, no look used")
	t["works"] = []
	npc["pos"] = Vector3(40.0, 0.0, 0.0)
	check(D.plan(town, t, rec, npc).is_empty() and int(town.yard["blueberries"]) == 30, "no warehouse: no reserve, no drying")
	t["works"] = ["warehouse"]
	rec.erase("dry_look_s")
	var p: Dictionary = D.plan(town, t, rec, npc)
	check(p.get("goal", Vector3.INF) == Vector3(20.0, 0.0, 0.0) and int(rec["dry"]["sets"]) == 4 and int(town.yard["blueberries"]) == 18 and int(town.yard["raspberries"]) == 2,
		"12 blueberries taken, off to the rack (%s)" % str(rec.get("dry", {})))
	npc["pos"] = Vector3(20.0, 0.0, 0.0)
	check(D.plan(town, t, rec, npc).get("work", false) and float(rec["dry"]["until"]) == town.clock + 2400.0, "at the rack: 4 sets x 10 s x 60 = 2,400 s")
	town.clock += 2400.0
	D.plan(town, t, rec, npc)
	check(str(rec["dry"]["state"]) == "home" and D.plan(town, t, rec, npc).get("goal", Vector3.INF) == Vector3(40.0, 0.0, 0.0), "done: back to the yard")
	npc["pos"] = Vector3(40.0, 0.0, 0.0)
	D.plan(town, t, rec, npc)
	check(int(town.yard.get("dried_berries", 0)) == 4 and not rec.has("dry") and str(town.logs).contains("dried 4 dried_berries"), "4 dried berries on the yard, logged")

	# 3. One look an hour; the next hour, another batch.
	check(D.plan(town, t, rec, npc).is_empty(), "the same hour: no new look")
	town.clock += 3600.0
	check(not D.plan(town, t, rec, npc).is_empty() and int(town.yard["blueberries"]) == 6, "an hour on: the next 12 berries")

	# 4. The rack gone mid-job: he carries the fruit back (he is at the yard: it goes down at once). A job past job_most_s: the same.
	t["drying_rack"]["state"] = "site"
	check(D.plan(town, t, rec, npc).get("work", false) and not rec.has("dry") and int(town.yard["blueberries"]) == 18 and int(town.yard["dried_berries"]) == 4, "the rack gone: the 12 berries back, no dried ones")
	t["drying_rack"]["state"] = "built"
	town.clock += 3600.0
	D.plan(town, t, rec, npc)
	npc["pos"] = Vector3(20.0, 0.0, 0.0)
	town.clock += 14400.0
	check(D.plan(town, t, rec, npc).get("goal", Vector3.INF) == Vector3(40.0, 0.0, 0.0) and str(rec["dry"]["state"]) == "home", "4 game hours on: the job given up, back to the yard")
	npc["pos"] = Vector3(40.0, 0.0, 0.0)
	D.plan(town, t, rec, npc)
	check(int(town.yard["blueberries"]) == 18 and int(town.yard["dried_berries"]) == 4, "the berries back, no dried ones")
	# A batch already drying is not given up (left over a night): the dried fruit comes home.
	town.clock += 3600.0
	D.plan(town, t, rec, npc)
	npc["pos"] = Vector3(20.0, 0.0, 0.0)
	D.plan(town, t, rec, npc)
	town.clock += 14400.0
	D.plan(town, t, rec, npc)
	npc["pos"] = Vector3(40.0, 0.0, 0.0)
	D.plan(town, t, rec, npc)
	check(int(town.yard["blueberries"]) == 6 and int(town.yard["dried_berries"]) == 8 and not rec.has("dry"), "a batch at the rack 4 hours on: 4 more dried berries home")
	town.yard["blueberries"] = 18

	# 5. None in winter; none with the reserve at its target (no staff: target 0); none with no kcal surplus.
	town.items.season = "winter"
	town.clock += 3600.0
	check(D.plan(town, t, rec, npc).is_empty(), "winter: no drying")
	town.items.season = "summer"
	town.clock += 3600.0
	t["staff"] = []
	check(D.plan(town, t, rec, npc).is_empty(), "the reserve at its target: no drying")
	t["staff"] = ["a", "b"]
	town.clock += 3600.0
	check(D.plan(town, t, rec, npc).is_empty() and int(town.yard["blueberries"]) == 18, "larder 30,000 + 80 + 2,080 under the keep 48,000: no drying")

	# 6. The product at its keep: no drying.
	t["staff"] = ["a"]
	town.yard["dried_berries"] = 40
	town.clock += 3600.0
	check(D.plan(town, t, rec, npc).is_empty(), "40 dried berries on the yard: at the keep")

	print("FAILURES: %d" % failures)
	print("test_town_berry_dry: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)

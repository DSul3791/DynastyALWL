extends SceneTree

# The gatherer dries forage for the reserve (winter savings W5; src/stream/town_berry_dry.gd; drying rack plan 31 Dec 2026: the rack is a
# store): off by default; in summer with the rack standing and the reserve short he takes fresh mushrooms (not a keeping food) out of the
# larder's kcal surplus in whole drying batches, walks to the rack, puts them on its store, takes the dried food off and carries it to the yard;
# one look an hour; a full rack: the food back; the rack gone or the job too long: the food back; in winter or with the reserve full only a
# trip to take dried food off. Real drying.json and spoilage.json; a fake town and item server.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_berry_dry.gd

const D := preload("res://src/stream/town_berry_dry.gd")
const DryingRack := preload("res://src/shared/drying_rack.gd")
const DAY := 86400.0
const RACK := 77

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeItems:
	const IDS := {1: "porcini", 2: "chanterelles", 3: "dried_mushrooms", 4: "potato", 5: "dried_apples"}
	@warning_ignore("unused_private_class_variable")
	var _vitals_cfg: Dictionary = {"food": {"by_id": {"potato": 100, "porcini": 30, "chanterelles": 20, "dried_mushrooms": 120, "dried_apples": 104}}}
	var season: String = "summer"
	var stores: Dictionary = {}   # store id -> {item: count}
	var dry_room: int = 100   # what the rack still takes, in items

	func town_fills(group: String) -> Array:
		return ["mushrooms", "porcini", "chanterelles", "dried_mushrooms", "dried_apples"] if group == "mushrooms" else [group]   # the group's own item first, as the server lists it; dried apples: a keeping food in the group (guard tests)

	func town_item_number(id: String) -> int:
		for n in IDS:
			if IDS[n] == id:
				return n

		return 0

	func _season_of(_at: Vector3) -> String:
		return season

	func crew_store_count(id: int, item: String) -> int:
		return int(stores[id].get(item, 0)) if stores.has(id) else -1

	func crew_store_take(id: int, item: String, count: int) -> int:
		var n: int = mini(count, int(stores.get(id, {}).get(item, 0)))

		if n > 0:
			stores[id][item] = int(stores[id][item]) - n

		return n

	func crew_dry_put(id: int, item: String, count: int) -> int:
		if not stores.has(id):
			return 0

		var n: int = clampi(count, 0, dry_room)
		dry_room -= n
		stores[id][item] = int(stores[id].get(item, 0)) + n
		return n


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
		return ["porcini", "chanterelles", "dried_mushrooms", "potato", "dried_apples"]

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


const AT_RACK := Vector3(20.0, 0.0, 0.0)
const AT_YARD := Vector3(40.0, 0.0, 0.0)


# One whole trip from the yard: the plan at the yard, at the rack, back at the yard. -> the job as it left the yard.
func trip(town: FakeTown, t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	npc["pos"] = AT_YARD
	D.plan(town, t, rec, npc)
	var job: Dictionary = (rec.get("dry", {}) as Dictionary).duplicate(true)
	npc["pos"] = AT_RACK
	D.plan(town, t, rec, npc)
	npc["pos"] = AT_YARD
	D.plan(town, t, rec, npc)
	return job


func _init() -> void:
	check(DryingRack.need_of("porcini") == 4 and DryingRack.need_of("chanterelles") == 12, "drying.json: a porcini batch is 4, a chanterelle batch 12 (the numbers below)")
	var town := FakeTown.new()
	town.cfg = {"forage": {"meal_items": 4, "full_days": 10}, "reserve": {"days": 30, "min_days": 60}}
	town.yard = {"porcini": 10, "chanterelles": 30, "potato": 300}
	town.items.stores = {RACK: {}}
	var t: Dictionary = {"id": "t1", "staff": ["a"], "works": ["warehouse"], "yard": {}, "drying_rack": {"state": "built", "spot": [20.0, 0.0], "id": RACK}}
	var rec: Dictionary = {"id": "g1", "name": "Kesska"}
	var npc: Dictionary = {"pos": AT_YARD}

	# 1. Off by default; on with no dries rows; away from the yard; no warehouse (no reserve) and nothing dried on the rack.
	check(D.plan(town, t, rec, npc).is_empty() and not rec.has("dry"), "off by default: nothing")
	town.cfg["berry_dry"] = {"on": true, "keep": 40, "carry": 24, "look_h": 1.0}
	check(D.plan(town, t, rec, npc).is_empty() and not rec.has("dry") and int(town.yard["porcini"]) == 10, "no dries rows: none")
	rec.erase("dry_look_s")
	town.cfg["berry_dry"]["dries"] = ["mushrooms"]
	npc["pos"] = Vector3(0.0, 0.0, 0.0)
	check(D.plan(town, t, rec, npc).is_empty() and not rec.has("dry_look_s"), "away from the yard's goods piles: no take, no look used")
	t["works"] = []
	npc["pos"] = AT_YARD
	check(D.plan(town, t, rec, npc).is_empty() and int(town.yard["porcini"]) == 10, "no warehouse and nothing on the rack: no trip")
	t["works"] = ["warehouse"]
	rec.erase("dry_look_s")

	# 2. Surplus 30,900 - 24,000 = 6,900 kcal. Porcini: 8 of 10 (whole batches of 4); chanterelles: 12 of the 16 he can still carry (a batch of 12).
	var p: Dictionary = D.plan(town, t, rec, npc)
	check(p.get("goal", Vector3.INF) == AT_RACK and rec["dry"]["took"] == {"porcini": 8, "chanterelles": 12} and int(town.yard["porcini"]) == 2 and int(town.yard["chanterelles"]) == 18,
		"8 porcini and 12 chanterelles taken, off to the rack (%s)" % str(rec.get("dry", {})))
	npc["pos"] = AT_RACK
	check(D.plan(town, t, rec, npc).get("work", false) and int(town.items.stores[RACK].get("porcini", 0)) == 8 and int(town.items.stores[RACK].get("chanterelles", 0)) == 12,
		"at the rack: all 20 on its store to dry (%s)" % str(town.items.stores[RACK]))
	check(str(town.logs).contains("put 20 fresh food on the drying rack"), "logged")
	check(D.plan(town, t, rec, npc).get("goal", Vector3.INF) == AT_YARD, "then back to the yard")
	npc["pos"] = AT_YARD
	D.plan(town, t, rec, npc)
	check(not rec.has("dry") and int(town.yard.get("dried_mushrooms", 0)) == 0, "at the yard: the job ends, nothing dried yet")

	# 3. One look an hour. A day later the rack holds dried mushrooms: they come off, and the next batch goes on.
	check(D.plan(town, t, rec, npc).is_empty(), "the same hour: no new look")
	town.items.stores[RACK] = {"dried_mushrooms": 5, "rotten_food": 3}
	town.clock += 3600.0
	var job: Dictionary = trip(town, t, rec, npc)
	check(job.get("took", {}) == {"chanterelles": 12} and int(town.yard["porcini"]) == 2, "the next hour: 12 chanterelles (2 porcini are under a batch) (%s)" % str(job))
	check(int(town.yard.get("dried_mushrooms", 0)) == 5 and int(town.items.stores[RACK].get("dried_mushrooms", 0)) == 0 and int(town.items.stores[RACK].get("chanterelles", 0)) == 12 and not rec.has("dry"),
		"the 5 dried mushrooms off the rack and on the yard, the 12 chanterelles on the rack")
	check(str(town.logs).contains("brought 5 dried food"), "logged")
	check(int(town.items.stores[RACK].get("rotten_food", 0)) == 0 and int(town.yard.get("rotten_food", 0)) == 0, "food that rotted on the rack is thrown out, not left to fill it, and not brought to the yard")

	# 4. A full rack: the food goes back to the yard.
	town.items.dry_room = 0
	town.yard["chanterelles"] = 12
	town.clock += 3600.0
	trip(town, t, rec, npc)
	check(int(town.yard["chanterelles"]) == 12 and not rec.has("dry"), "the rack is full: the 12 chanterelles back on the yard")
	town.items.dry_room = 100

	# 5. The rack gone mid-job, and a job past job_most_s: the food back.
	town.yard["chanterelles"] = 18
	town.clock += 3600.0
	D.plan(town, t, rec, npc)
	check(int(town.yard["chanterelles"]) == 6, "a new job takes 12")
	t["drying_rack"]["state"] = "site"
	check(D.plan(town, t, rec, npc).get("work", false) and not rec.has("dry") and int(town.yard["chanterelles"]) == 18, "the rack gone: the 12 back (he is at the yard: at once)")
	t["drying_rack"]["state"] = "built"
	town.clock += 3600.0
	D.plan(town, t, rec, npc)
	npc["pos"] = Vector3(0.0, 0.0, 0.0)
	town.clock += 14400.0
	check(D.plan(town, t, rec, npc).get("goal", Vector3.INF) == AT_YARD and str(rec["dry"]["state"]) == "home", "4 game hours on the way: the job given up, back to the yard")
	npc["pos"] = AT_YARD
	D.plan(town, t, rec, npc)
	check(int(town.yard["chanterelles"]) == 18 and int(town.items.stores[RACK].get("chanterelles", 0)) == 12, "the chanterelles back, the rack unchanged")

	# 6. Winter: no fresh food taken, but dried food still comes off.
	town.items.season = "winter"
	town.clock += 3600.0
	check(D.plan(town, t, rec, npc).is_empty(), "winter, nothing dried on the rack: no trip")
	town.items.stores[RACK]["dried_mushrooms"] = 3
	town.clock += 3600.0
	job = trip(town, t, rec, npc)
	check((job.get("took", {}) as Dictionary).is_empty() and int(town.yard["dried_mushrooms"]) == 8 and int(town.yard["chanterelles"]) == 18, "winter: a trip only to take the 3 dried off (%s)" % str(job))
	town.items.season = "summer"

	# 7. The reserve at its target (no staff: target 0); no kcal surplus; the dried item at its keep.
	town.clock += 3600.0
	t["staff"] = []
	check(D.plan(town, t, rec, npc).is_empty(), "the reserve at its target: no drying")
	t["staff"] = ["a", "b"]
	town.clock += 3600.0
	check(D.plan(town, t, rec, npc).is_empty() and int(town.yard["chanterelles"]) == 18, "larder under the 48,000 kcal keep: no drying")
	t["staff"] = ["a"]
	town.yard["dried_mushrooms"] = 40
	town.clock += 3600.0
	check(D.plan(town, t, rec, npc).is_empty(), "40 dried mushrooms on the yard: at the keep")

	# 8. Guards: switched off with rows set; a keeping food of the group stays on the yard; the dried item never goes back on; the rack gone on
	# the walk home does not bring back what is already on it; a job saved by the old recipe build still brings its product home.
	town.yard["dried_mushrooms"] = 5
	town.yard["dried_apples"] = 10
	town.yard["mushrooms"] = 30   # the shop's plain Mushrooms (the group's own item): the rack refuses them
	town.cfg["berry_dry"]["on"] = false
	town.clock += 3600.0
	check(D.plan(town, t, rec, npc).is_empty() and not rec.has("dry"), "switched off with dries rows set: nothing")
	town.cfg["berry_dry"]["on"] = true
	job = trip(town, t, rec, npc)
	check(job.get("took", {}) == {"chanterelles": 12} and int(town.yard["dried_apples"]) == 10 and int(town.yard["mushrooms"]) == 30 and int(town.yard["dried_mushrooms"]) == 5, "dried apples keep by themselves (a reserve food): they stay on the yard; so do plain Mushrooms, which do not dry (%s)" % str(job))
	town.yard.erase("mushrooms")
	town.cfg["reserve"]["min_days"] = 1000   # nothing counts as a reserve food now: only the dried-item rule keeps dried mushrooms off the rack
	town.yard["dried_apples"] = 0
	town.yard["chanterelles"] = 12
	town.clock += 3600.0
	job = trip(town, t, rec, npc)
	check(job.get("took", {}) == {"chanterelles": 12} and int(town.yard["dried_mushrooms"]) == 5, "dried mushrooms never go back on the rack (%s)" % str(job))
	town.cfg["reserve"]["min_days"] = 60
	town.yard["chanterelles"] = 12
	var on_rack: int = int(town.items.stores[RACK].get("chanterelles", 0))
	town.clock += 3600.0
	D.plan(town, t, rec, npc)
	npc["pos"] = AT_RACK
	D.plan(town, t, rec, npc)
	t["drying_rack"]["state"] = "site"
	D.plan(town, t, rec, npc)
	npc["pos"] = AT_YARD
	D.plan(town, t, rec, npc)
	check(int(town.yard["chanterelles"]) == 0 and int(town.items.stores[RACK].get("chanterelles", 0)) == on_rack + 12 and not rec.has("dry"), "the rack taken down on his walk home: the 12 put on stay counted once")
	t["drying_rack"]["state"] = "built"
	rec["dry"] = {"state": "home", "sets": 4, "gives": "dried_mushrooms", "n": 4, "took": {"porcini": 8}, "from": town.clock}
	D.plan(town, t, rec, npc)
	check(int(town.yard["dried_mushrooms"]) == 9 and not rec.has("dry"), "a job saved by the old build: its 4 dried mushrooms come home")

	print("FAILURES: %d" % failures)
	print("test_town_berry_dry: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)

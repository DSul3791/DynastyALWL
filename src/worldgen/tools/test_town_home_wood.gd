extends SceneTree

# Home firewood W2 (src/stream/town_home_wood.gd; plan /mnt/project-files/design/WINTER_SAVINGS_PLAN.md 3.3): the woodpile need, the log
# trip on a day off (yard log at R, split at home into 12 firewood), one trip a day, no axe no trip, winter trips only when empty, the
# winter evening fire from the woodpile, a cold house, the notice lines, Tom's log keep, home cooking burns the woodpile first.
# Real town.json (food, home_food) with a home_wood block set here; a fake town.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_home_wood.gd

const HW := preload("res://src/stream/town_home_wood.gd")
const H := preload("res://src/stream/town_home_food.gd")
const DAY := 86400.0

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


class FakeTable:
	const ROWS := {"log": {"value": 3, "sell_lot": 1}, "firewood": {"value": 6, "sell_lot": 3}, "turnip": {"value": 2, "sell_lot": 1}}

	func entry(id: String) -> Dictionary:
		return ROWS.get(id, {})


class FakeItems:
	var table := FakeTable.new()
	var season: String = "summer"
	var piles: Dictionary = {7: 5}   # pile id -> logs
	var fires: Dictionary = {}   # fire id -> fuel pieces
	var fire_at: Vector3 = Vector3.INF

	func _season_of(_pos: Vector3) -> String:
		return season

	func crew_pile_count(id: int, _town_id: String) -> int:
		return int(piles.get(id, -1))

	func crew_pile_take(id: int, _town_id: String, most: int) -> Array:
		var got: int = mini(int(piles.get(id, 0)), most)
		piles[id] = int(piles.get(id, 0)) - got
		return [id, got]

	func town_item_id(number: int) -> String:
		return "log" if number == 100 else ""

	func crew_fire_near(at: Vector3, r: float) -> int:
		return 1 if fire_at != Vector3.INF and at.distance_to(fire_at) <= r else -1

	func crew_fire_tend(id: int, _wood: String, count: int, _town_id: String) -> int:
		fires[id] = int(fires.get(id, 0)) + count
		return count


class FakeFamily:
	func plan_path(_t: Dictionary, _w: String) -> String:
		return "house"


class FakeTown:
	var cfg: Dictionary = {}
	var items := FakeItems.new()
	var family := FakeFamily.new()
	var staff: Dictionary = {}
	var clock: float = 100.0 * DAY + 10.0 * 3600.0
	var logs: Array = []
	var books: Array = []
	var work: bool = false
	var yard: Dictionary = {}
	var axes: int = 1
	@warning_ignore("unused_private_class_variable")
	var _dirty: bool = false

	func _now() -> float:
		return clock

	func _day(s: float) -> int:
		return int(floor(s / DAY))

	func _work_day(_s: float, _t: Dictionary = {}, _rec: Dictionary = {}) -> bool:
		return work

	func shift_hours(_t: Dictionary = {}) -> Array:
		return [7.0, 18.0]

	func tools_of(_rec: Dictionary, cls: String) -> int:
		return axes if cls == "axe" else 0

	func _yard_count(_t: Dictionary, item: String) -> int:
		return int(yard.get(item, 0))

	func _yard_take(_t: Dictionary, item: String, n: int) -> int:
		var got: int = mini(int(yard.get(item, 0)), n)
		yard[item] = int(yard.get(item, 0)) - got
		return got

	func _log(_t: Dictionary, text: String) -> void:
		logs.append(text)

	func _book(_t: Dictionary, kind: String, item: String, n: int, who: String, copper: int) -> void:
		books.append([kind, item, n, who, copper])

	func _v3(p: Vector2) -> Vector3:
		return Vector3(p.x, 0.0, p.y)

	func _via_road(_rec: Dictionary, _npc: Dictionary, goal: Vector3) -> Vector3:
		return goal

	func _plan_pieces(_path: String) -> Array:
		return [{"bp": 55, "dx": 0.0, "dz": 0.0}, {"bp": 23, "dx": -1.35, "dy": 0.3, "dz": -2.0, "yaw": 90.0}]

	func _spot_in(t: Dictionary, w: String, local: Array) -> Vector3:
		if str(t.get(w, {}).get("state", "")) != "built":
			return Vector3.INF
		return Vector3(float(t[w]["anchor"][0]) + float(local[0]), 0.0, float(t[w]["anchor"][2]) + float(local[1]))


# Steps the trip until it ends or `most` steps pass, moving the NPC to each goal. The plans returned, in order.
func run(town: FakeTown, t: Dictionary, rec: Dictionary, npc: Dictionary, most: int) -> Array:
	var out: Array = []

	for i in most:
		var p: Dictionary = HW.plan(town, t, rec, npc, "house_1")
		out.append(p)

		if p.is_empty():
			break

		if p.has("goal"):
			npc["pos"] = p["goal"]
		else:
			town.clock += 60.0

	return out


func _init() -> void:
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/town.json"))
	cfg.erase("home_wood")
	var town := FakeTown.new()
	town.cfg = cfg
	var rec: Dictionary = {"id": "w1", "name": "Bryn", "role": "worker", "purse": 50, "account_copper": 0}
	town.staff = {"w1": rec}
	var t: Dictionary = {"id": "tw", "staff": ["w1"], "funds_copper": 1000, "x": 0.0, "z": 0.0,
		"yard": {"x": 40.0, "z": 0.0, "pile_order": ["100"], "piles": {"100": 7}},
		"homes": {"house_1": {"ids": ["w1"], "owed": 0}}, "house_1": {"state": "built", "anchor": [0.0, 0.0, 0.0]}}
	var npc: Dictionary = {"pos": Vector3(0.0, 0.0, 0.0)}
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and HW.take(town, t, "house_1", 1) == 0 and HW.keep_logs(town, t) == 0, "off by default (no home_wood block): no step, no woodpile use, no log keep")

	cfg["home_wood"] = {"on": true, "burn_a_day": 1, "cook_a_day": 0.5, "gives": 12, "split_s": 600.0, "trip_hours": [9.0, 16.0], "fire_until_h": 22.0}
	var wd: int = int(cfg["food"]["winter_days"])
	var need: int = ceili(float(wd) * 1.5)
	check(HW.need(town, t) == need, "the woodpile need: %d winter days x 1.5 = %d firewood" % [wd, HW.need(town, t)])
	check(HW.keep_logs(town, t) == ceili(float(need) / 12.0), "Tom keeps %d logs for the house (%d)" % [ceili(float(need) / 12.0), HW.keep_logs(town, t)])

	# A work day: no trip. His day off at 10:00: the trip.
	town.work = true
	check(HW.plan(town, t, rec, npc, "house_1").is_empty(), "a work day: no log trip")
	town.work = false
	var price: int = maxi(1, ceili(3.0 * float(cfg["trades"]["markup"])))
	var steps: Array = run(town, t, rec, npc, 40)
	check(not steps.is_empty() and (steps[0] as Dictionary).get("goal", Vector3.INF) == Vector3(40.0, 0.0, 0.0), "day off: he walks to the yard (%s)" % str(steps[0] if not steps.is_empty() else {}))
	check(int(town.items.piles[7]) == 4 and int(rec["purse"]) == 50 - price and int(t["funds_copper"]) == 1000 + price, "at the yard: one log off the pile, %d copper (R) from his purse into the funds" % price)
	check(HW.wood(t, "house_1") == 12 and not rec.has("wood_trip") and (steps[-1] as Dictionary).is_empty(), "home and split: 12 firewood on the woodpile, the trip over (%d steps)" % steps.size())
	check(str(town.logs).contains("split a log into firewood"), "the log line")
	check(HW.plan(town, t, rec, npc, "house_1").is_empty(), "one trip a household a day")

	# No axe: no trip that day.
	town.clock += DAY
	town.axes = 0
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and int(town.items.piles[7]) == 4 and int(t["homes"]["house_1"]["wood_day"]) == town._day(town.clock), "no axe: no trip, the day's look used")
	town.axes = 1

	# Out of hours: none.
	town.clock += DAY - 6.0 * 3600.0   # 4:00
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and not rec.has("wood_trip"), "4:00: out of trip_hours, no trip")

	# The woodpile holds at most the need.
	check(HW.add(town, t, "house_1", 1000) == need - 12 and HW.wood(t, "house_1") == need, "add stops at the need (%d)" % HW.wood(t, "house_1"))
	check(HW.keep_logs(town, t) == 0, "a full woodpile: no logs kept for it")
	town.clock += 6.0 * 3600.0   # 10:00
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and not rec.has("wood_trip"), "a full woodpile: no trip")

	# Home cooking takes the woodpile first.
	t["homes"]["house_1"]["pantry"] = {"turnip": 3}
	town.yard = {"firewood": 5}
	var before: int = HW.wood(t, "house_1")
	check(H._roast(town, t, rec, "house_1") and HW.wood(t, "house_1") == before - 1 and int(town.yard["firewood"]) == 5, "a roast burns one woodpile firewood, not the yard's")
	t["homes"]["house_1"].erase("roast")
	t["homes"]["house_1"].erase("pantry")

	# Autumn: the notice line.
	town.items.season = "autumn"
	t["homes"]["house_1"]["wood"] = 30
	check(HW.lines(town, t) == ["Woodpiles ready for winter: 0 of 1 houses."], "autumn notice: %s" % str(HW.lines(town, t)))

	# Winter evening: the fire from the woodpile, once a day.
	town.items.season = "winter"
	town.items.fire_at = Vector3(-1.35, 0.0, -2.0)
	town.clock = 200.0 * DAY + 19.0 * 3600.0
	npc["pos"] = Vector3(30.0, 0.0, 0.0)
	var p1: Dictionary = HW.plan(town, t, rec, npc, "house_1")
	check(p1.has("goal"), "19:00 in winter: he walks home to the Fireplace")
	npc["pos"] = p1.get("goal", npc["pos"])
	var p2: Dictionary = HW.plan(town, t, rec, npc, "house_1")
	check(p2.get("work", false) and int(town.items.fires.get(1, 0)) == 1 and HW.wood(t, "house_1") == 29, "at the Fireplace: 1 firewood in and lit, the woodpile 29")
	check(HW.plan(town, t, rec, npc, "house_1").is_empty(), "once a winter evening")
	check(HW.lines(town, t).is_empty(), "winter, no cold house: no line")

	# A winter day trip only when the woodpile is empty.
	town.clock = 201.0 * DAY + 10.0 * 3600.0
	check(HW.plan(town, t, rec, npc, "house_1").is_empty(), "winter with firewood left: no trip (less than the need is fine)")
	t["homes"]["house_1"]["wood"] = 0
	town.clock = 202.0 * DAY + 10.0 * 3600.0
	var p3: Dictionary = HW.plan(town, t, rec, npc, "house_1")
	check(p3.has("goal") and rec.has("wood_trip"), "winter with an empty woodpile: the log trip")
	rec.erase("wood_trip")

	# No firewood on a winter evening: a cold house.
	t["homes"]["house_1"]["wood"] = 0
	town.clock = 202.0 * DAY + 19.0 * 3600.0
	check(HW.plan(town, t, rec, npc, "house_1").is_empty() and int(t["homes"]["house_1"]["cold_day"]) == 202, "no firewood: the house is cold tonight")
	check(str(town.logs).contains("is cold tonight") and HW.lines(town, t) == ["Cold houses tonight: 1."], "the log line and the notice: %s" % str(HW.lines(town, t)))

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)

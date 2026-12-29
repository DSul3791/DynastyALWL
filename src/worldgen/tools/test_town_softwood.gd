extends SceneTree

# The softwood crew (coordinator pick 28 Dec 2026; SOFTWOOD_ORDER_PLAN.md in the project files; src/stream/town_softwood.gd): after River
# Rd, while the builds lack lumber, Pax keeps softwood.open log orders open along spokes from the yard, the first away from the town; they
# skip the roads hold and fell only softwood; none once the yard's softwood covers the lumber; the rings end.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_softwood.gd

const TownScript := preload("res://src/stream/server_town.gd")
const TownSoftwood := preload("res://src/stream/town_softwood.gd")
const DIR := "user://test_town_softwood"

var failures: int = 0


class FakeTable:
	func is_softwood_log(n: int) -> bool:
		return n == 112 or n == 109 or n == 4   # spruce, scots pine, plain log


class FakeItems:
	var table: FakeTable = FakeTable.new()
	var piles: Dictionary = {11: 0, 12: 40}   # pile id -> logs: 11 spruce, 12 oak

	func crew_pile_count(id: int, _town: String) -> int:
		return int(piles.get(id, 0))


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _soft_jobs(t: Dictionary) -> Array:
	return (t["jobs"] as Array).filter(func(j): return bool(j.get("softwood", false)))


func s3_done(t: Dictionary) -> void:   # every spoke done: the next look finds no heading left
	for j in _soft_jobs(t):
		j["state"] = "done"


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var town = TownScript.new()
	town.game_seconds = func(): return 200.0 * 86400.0 + 7.0 * 3600.0
	town.ground_height = func(_x, _z): return 10.0
	town.setup(DIR)
	town.cfg["softwood"] = {"on": true, "open": 2, "prio": 45, "spoke_m": 150.0, "spokes": 8, "rings": 3}
	var fake: FakeItems = FakeItems.new()
	town.items = fake
	var today: int = town._day(town._now())
	var yard1: Dictionary = {"id": "sw_yard1", "kind": "yard", "state": "open", "workers": [], "after": [], "prio": 2}
	var mountain: Dictionary = {"id": "sw_mountain_1", "kind": "road", "lanes": [-1.0, 1.0], "a": [0.0, 300.0], "b": [0.0, 350.0], "state": "open", "workers": [], "after": [], "prio": 200}
	var t: Dictionary = {"id": "sw", "x": 0.0, "z": 0.0, "staff": [], "jobs": [yard1, mountain], "works": [], "log": [], "quota_mode": "work",
		"yard": {"x": 0.0, "z": 60.0, "dir": 0.0, "half_l": 20.0, "half_w": 15.0, "pile_order": ["112", "100"], "piles": {"112": 11, "100": 12}, "goods": []},
		"build_keep": {"day": today, "goods": {"lumber": 600}}}

	check(TownSoftwood.is_softwood("scots_pine") and TownSoftwood.is_softwood("spruce") and TownSoftwood.is_softwood("balsam_fir")
		and not TownSoftwood.is_softwood("oak") and not TownSoftwood.is_softwood("beech") and not TownSoftwood.is_softwood(""),
		"pine, spruce and fir are softwood; oak and beech are not (wood_species.json class)")
	check(TownSoftwood.log_ok({"kind": "log"}, "oak") and TownSoftwood.log_ok({"softwood": true}, "spruce") and not TownSoftwood.log_ok({"softwood": true}, "oak"),
		"a road log order fells any tree; a softwood spoke only softwood")

	t["yard"].erase("half_l")
	check(TownSoftwood.morning(town, t) == 0 and _soft_jobs(t).is_empty(), "the yard not laid out: no spoke")
	t["yard"]["half_l"] = 20.0   # laid out, not yet levelled (yard1 open): the spokes may start (Lane A 37bcd57a)
	check(town._road_stage(t) == "mountain" and TownSoftwood.short(town, t) == 600, "River Rd done, Mountain Rd open; the builds lack 600 lumber (%d)" % TownSoftwood.short(town, t))
	check(TownSoftwood.morning(town, t) == 2, "two spokes open")
	var soft: Array = _soft_jobs(t)
	var s1: Dictionary = soft[0] if soft.size() > 0 else {}
	var s2: Dictionary = soft[1] if soft.size() > 1 else {}
	check(str(s1.get("id", "")) == "sw_soft_log1" and str(s1.get("kind", "")) == "log" and int(s1.get("prio", 0)) == 45 and bool(s1.get("early", false))
		and (s1.get("after", []) as Array).is_empty() and str(s1.get("state", "")) == "open", "spoke 1: a log order at prio 45, early, waiting for nothing; the yard still being levelled (%s)" % str(s1))
	check(TownSoftwood.hourly(town, t) and not TownSoftwood.hourly(town, t), "the plan tick looks once a game hour")
	yard1["state"] = "done"
	check(is_equal_approx(float(s1["a"][0]), 0.0) and is_equal_approx(float(s1["a"][1]), 60.0) and is_equal_approx(float(s1["b"][0]), 0.0) and is_equal_approx(float(s1["b"][1]), 210.0),
		"spoke 1 runs 150 m from the yard, away from the town (%s to %s)" % [str(s1.get("a")), str(s1.get("b"))])
	check(not s2.is_empty() and absf(Vector2(float(s2["b"][0]), float(s2["b"][1])).distance_to(Vector2(0.0, 60.0)) - 150.0) < 0.5 and float(s2["b"][0]) < -1.0,
		"spoke 2 turns 45 degrees off the first (%s)" % str(s2.get("b")))
	check(not town._waits_for_roads(t, s1), "a spoke does not wait for Mountain Rd (early)")
	check(not town._quota_held(t, s1), "a work day: the spoke may be worked")
	check(TownSoftwood.morning(town, t) == 0 and _soft_jobs(t).size() == 2, "two open: no third")
	check(not (t["log"] as Array).is_empty() and str(t["log"].back()).contains("pine, spruce and fir only"), "Pax says why the crew goes (%s)" % str(t["log"].back() if not (t["log"] as Array).is_empty() else ""))

	s1["state"] = "done"
	fake.piles[11] = 99   # 99 spruce logs in the yard: 594 lumber, 6 short
	check(TownSoftwood.morning(town, t) == 1 and _soft_jobs(t).size() == 3, "spoke 1 done and still 6 short: spoke 3 opens")
	fake.piles[11] = 100
	s2["state"] = "done"
	check(TownSoftwood.short(town, t) == 0 and TownSoftwood.morning(town, t) == 0, "the yard's softwood covers the lumber: no new spoke")

	t["carting"] = true
	fake.piles[11] = 0
	(t["softwood"] as Dictionary)["next"] = 23
	check(TownSoftwood.morning(town, t) == 1 and (t["jobs"] as Array).any(func(j): return str(j.get("id", "")) == "sw_soft_cart4" and str(j.get("src", "")) == "sw_soft_log4"),
		"carting on: a new spoke gets its sleigh haul order")
	t["jobs"].append({"id": "sw_log1", "kind": "log", "name": "Mountain Rd logging 1", "a": [0.0, 0.0], "b": [0.0, 40.0], "n": 2, "prio": 500, "after": [], "felled": 0, "empty": 0, "piles": {}, "pile_order": []})
	town.plan_carting(t)   # review #3143: road logging laid after a spoke set carting still gets its haul
	var carts: Array = (t["jobs"] as Array).filter(func(j): return str(j.get("kind", "")) == "cart")
	check(carts.any(func(j): return str(j.get("src", "")) == "sw_log1") and carts.filter(func(j): return str(j.get("src", "")) == "sw_soft_log4").size() == 1,
		"a later road log order gets its haul; no second haul for a spoke (%d carts)" % carts.size())
	var soft_after: Array = carts.filter(func(j): return str(j.get("src", "")) == "sw_soft_log4")[0]["after"]
	var road_after: Array = carts.filter(func(j): return str(j.get("src", "")) == "sw_log1")[0]["after"]
	check(not soft_after.has("sw_soft_log4") and road_after.has("sw_log1"),
		"a spoke's haul starts while its loggers fell; a road's haul waits for its logging (Lane A d23e9ba4: 798 logs felled, 0 hauled till day 20) (%s / %s)" % [str(soft_after), str(road_after)])
	var last: Dictionary = (t["jobs"] as Array).filter(func(j): return str(j.get("id", "")) == "sw_soft_log4")[0]
	var soft_cart: Dictionary = carts.filter(func(j): return str(j.get("src", "")) == "sw_soft_log4")[0]
	soft_cart["workers"] = ["town_x_hauler"]
	check(not town._cart_step(t, soft_cart) and int(soft_cart.get("blocked_day", -1)) == today and str(soft_cart.get("state", "")) != "done",
		"the spoke fells, its piles are empty: the haul is put down till tomorrow, not done, and the sleigh is free (review 3153 #1)")
	last["phase"] = "clean"
	check(town._cart_step(t, soft_cart) and str(soft_cart.get("state", "")) == "done", "the spoke cleans its stumps: no more logs come, so the haul is done")
	last.erase("phase")
	check(absf(Vector2(float(last["a"][0]), float(last["a"][1])).distance_to(Vector2(0.0, 60.0)) - 300.0) < 0.5, "ring 3 starts 300 m out (%s)" % str(last["a"]))
	s3_done(t)
	var logs: int = (t["log"] as Array).size()
	check(TownSoftwood.morning(town, t) == 0 and TownSoftwood.morning(town, t) == 0, "no heading left after 3 rings")
	check((t["log"] as Array).size() == logs + 1 and str(t["log"].back()).contains("no softwood spoke left"), "Pax says so once")

	t["soft_logs"] = 42   # the felling rate line (coordinator 28 Dec 2026: Lane A logs softwood logs felled a day)
	t["log"] = []
	town.game_seconds = func(): return 201.0 * 86400.0 + 7.0 * 3600.0
	TownSoftwood.hourly(town, t)
	var day_line: String = ""

	for row in t["log"]:
		if str(row[2]).begins_with("softwood day"):
			day_line = str(row[2])

	check(day_line.begins_with("softwood day %d: 42 softwood logs felled (42 in all)" % today), "a new day: the felling rate line for Lane A (%s)" % day_line)

	print("test_town_softwood: %d failures" % failures)
	quit(1 if failures > 0 else 0)

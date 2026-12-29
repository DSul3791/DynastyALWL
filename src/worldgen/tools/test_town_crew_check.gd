extends SceneTree

# Tom checks the crew (town founding review S8; Dave 23 Dec 2026): once a game hour on shift, a worker whose order made no step and who came
# no nearer is called back; others may take it; three failed checks in a day hold it for today; three held days park it; a parked road piece
# no longer holds the land orders; the admin report lists the jobs not getting done. Only a step that changes the order counts; a parked
# order is tried again after crew_check.unpark_days days or when the crew changes.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_crew_check.gd

const TownScript := preload("res://src/stream/server_town.gd")
const DIR := "user://test_town_crew_check"
const DAY := 86400.0
const H := 3600.0

var failures: int = 0
var clock: float = 0.0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	for f in ["town.json", "town.json.prev", "town.json.tmp"]:
		DirAccess.remove_absolute(DIR.path_join(f))

	var town = TownScript.new()
	town.game_seconds = func(): return clock
	town.setup(DIR)
	town.cfg["days_off"] = []
	town.cfg["work_hours"] = [7, 18]
	town.cfg.erase("work_sun_margin_h")
	town.cfg["crew_check"] = {"every_s": H}
	clock = 200.0 * DAY + 8.0 * H
	var day0: int = town._day(clock)
	var inn: Dictionary = {"id": "cc_inn", "kind": "build", "name": "the inn", "state": "working", "workers": ["cc_w"], "after": [], "prio": 435, "at": [40.0, 50.0]}
	var road: Dictionary = {"id": "cc_road1", "kind": "road", "name": "Sea Lane", "state": "open", "workers": [], "after": [], "prio": 100, "a": [0.0, 0.0], "b": [40.0, 0.0], "i": 0, "n": 4}
	var t: Dictionary = {"id": "cc", "name": "Ashby", "staff": ["cc_w", "cc_v"], "funds_copper": 1000, "log": [], "hall": null, "x": 0.0, "z": 0.0, "jobs": [inn, road]}
	town.towns = [t]
	town.staff = {"cc_w": {"id": "cc_w", "town": "cc", "name": "Bran", "role": "worker", "wage_copper": 20},
		"cc_v": {"id": "cc_v", "town": "cc", "name": "Ivo", "role": "worker", "wage_copper": 20}}
	var w: Dictionary = town.staff["cc_w"]
	town._crew_check(t, clock)
	check(str(w.get("chk", {}).get("job", "")) == "cc_inn" and (inn["workers"] as Array).has("cc_w"), "the first check sets the baseline only")
	clock += 0.5 * H
	town._crew_check(t, clock)
	check((inn["workers"] as Array).has("cc_w"), "not an hour yet: no check")
	inn["step_s"] = clock
	w["at_s"] = clock   # he worked at the spot (set by _work when he counts as a hand)
	clock += 0.5 * H
	town._crew_check(t, clock)
	check((inn["workers"] as Array).has("cc_w") and not t.has("checks"), "a step of his order since the last check: no callback")
	clock += H
	town._crew_check(t, clock)
	check(not (inn["workers"] as Array).has("cc_w") and str(inn["state"]) == "stopped" and (t["checks"] as Array).size() == 1, "no step in an hour: Tom calls him back (%s)" % str(t.get("checks", [])))
	check(float(w["chk_hold"]["cc_inn"]) > clock and town._claimable(t, inn), "he keeps off it till the next check; others may take it")
	var other: Dictionary = town.take_order(w)
	check(str(other.get("id", "")) != "cc_inn", "his next order is another one (%s)" % str(other.get("id", "")))
	if not other.is_empty():
		town._put_down(t, other, "cc_w", "test")

	for n in 2:   # the inn fails twice more today, taken by Ivo
		(inn["workers"] as Array).append("cc_v")
		inn["state"] = "working"
		clock += H
		town._crew_check(t, clock)   # baseline for Ivo
		clock += H
		town._crew_check(t, clock)

	check(int(inn.get("day_hold", -1)) == day0 and not town._claimable(t, inn) and (inn["workers"] as Array).is_empty(), "three failed checks in a day: held for all till tomorrow (fails %d)" % int(inn.get("fails", 0)))
	check(town._checks_said(t).contains("Jobs not getting done") and town._checks_said(t).contains("the inn") and town._checks_said(t).contains("held today"), "the admin report lists it")
	road["day_hold"] = day0 - 1
	road["hold_run"] = 2
	road["state"] = "working"
	road["workers"] = ["cc_w"]
	road["fails"] = 2
	road["fails_day"] = day0
	w.erase("chk_hold")
	clock += H
	town._crew_check(t, clock)
	clock += H
	town._crew_check(t, clock)
	check(bool(road.get("parked", false)) and town._roads_done(t), "the third held day in a row parks it; a parked road piece no longer holds the land orders")
	clock = (float(day0) + 1.0) * DAY + 8.0 * H
	check(town._claimable(t, inn), "the next day the inn may be taken again")
	check(town._job_sig({"i": 1, "tries": 1, "acc": 0.5, "step_s": 1.0}) == town._job_sig({"i": 1, "tries": 4, "acc": 1.5, "step_s": 9.0}), "a step that only counts a try is no progress")
	check(town._job_sig({"i": 1, "sites": range(20)}) != town._job_sig({"i": 1, "sites": range(19)}), "a site that stands (the list shrinks) is progress")
	check(town._job_sig({"i": 1}) != town._job_sig({"i": 2}), "the next station is progress")
	clock = (float(day0) + 3.0) * DAY + 9.0 * H
	town._crew_check(t, clock)
	check(not road.has("parked") and int(road["hold_run"]) == 0 and town._claimable(t, road), "three days parked: Pax tries it again")
	inn["parked"] = true
	inn["parked_day"] = day0 + 3
	inn["parked_crew"] = 2
	t["staff"].append("cc_x")
	town.staff["cc_x"] = {"id": "cc_x", "town": "cc", "name": "Cal", "role": "worker", "wage_copper": 20}
	clock += H
	town._crew_check(t, clock)
	check(not inn.has("parked"), "a new hand on the crew: a parked order is tried again at once")
	var shed: Dictionary = {"id": "cc_shed", "kind": "build", "name": "the shed", "state": "working", "workers": ["cc_y", "cc_z"], "after": [], "prio": 400, "at": [60.0, 50.0]}
	t["jobs"].append(shed)
	t["staff"].append_array(["cc_y", "cc_z"])
	town.staff["cc_y"] = {"id": "cc_y", "town": "cc", "name": "Wat", "role": "worker", "wage_copper": 20}
	town.staff["cc_z"] = {"id": "cc_z", "town": "cc", "name": "Hal", "role": "worker", "wage_copper": 20}
	clock += H
	town._crew_check(t, clock)   # baseline for Wat and Hal
	shed["step_s"] = clock + 1.0
	shed["rock"] = [70.0, 0.0, 50.0]   # the rock the crew walks to
	town.staff["cc_z"]["at_s"] = clock + 1.0   # only Hal worked at the spot
	clock += H
	town._crew_check(t, clock)
	check((shed["workers"] as Array).has("cc_z") and not (shed["workers"] as Array).has("cc_y"), "a crewmate's step is not his work: Wat is called back, Hal stays (%s)" % str(shed["workers"]))
	check(not shed.has("rock"), "a call-back clears the rock: the next step looks for one again (the town thread, 28 Dec 2026)")
	print("test_town_crew_check: %d failures" % failures)
	quit(1 if failures > 0 else 0)

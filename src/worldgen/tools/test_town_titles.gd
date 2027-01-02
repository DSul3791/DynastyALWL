extends SceneTree

# Job titles with duties (town_titles.gd; design/TOWN_ROOT_CAUSES_PLAN.md slice 3, Dave 30 Dec 2026): Tom sets the workers' titles toward the
# shares, each title 1 first; a worker takes his own title's orders while it has work, then helps; the name plate shows the title.
#   godot --headless --path . --script res://src/worldgen/tools/test_town_titles.gd

const Titles := preload("res://src/stream/town_titles.gd")

var failures: int = 0


class FakeHire:
	extends RefCounted

	func hired(rec: Dictionary) -> bool:
		return bool(rec.get("player_hire", false))


class FakeNpcs:
	extends RefCounted
	var npcs: Dictionary = {}


class FakeTown:
	extends RefCounted
	var cfg: Dictionary = {"titles": {"on": true, "fill": ["builder", "road", "logger"], "shares": {"road": 0.5, "logger": 0.31, "builder": 0.19}, "shares_after": {"logger": 0.33, "builder": 0.67}}}
	var staff: Dictionary = {}
	var hire := FakeHire.new()
	var npcs := FakeNpcs.new()
	var roster_changed: Callable
	var stage: String = "fresh"
	var now_s: float = 100.0
	var _dirty: bool = false
	var put_down: Array = []

	func _now() -> float:
		return now_s

	func _day(s: float) -> int:
		return int(s / 86400.0)

	func _road_stage(_t: Dictionary) -> String:
		return stage

	func _claimable(_t: Dictionary, job: Dictionary) -> bool:
		return str(job.get("state", "open")) != "done"

	func _waits_for_roads(_t: Dictionary, _job: Dictionary) -> bool:
		return false

	func _log(_t: Dictionary, _text: String) -> void:
		pass

	func _put_down(_t: Dictionary, job: Dictionary, id: String, _why: String) -> void:
		(job["workers"] as Array).erase(id)
		put_down.append(id)


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _count(town: FakeTown, t: Dictionary) -> Dictionary:
	var out: Dictionary = {}

	for id in t["staff"]:
		var title: String = str(town.staff[id].get("title", ""))
		out[title] = int(out.get(title, 0)) + 1

	return out


func _init() -> void:
	var town := FakeTown.new()
	var t: Dictionary = {"id": "t1", "staff": [], "jobs": []}
	check(Titles.targets(town, t, 1) == {"builder": 1, "road": 0, "logger": 0}, "1 worker: the builder first (the core works)")
	check(Titles.targets(town, t, 3) == {"builder": 1, "road": 1, "logger": 1}, "3 workers: one of each title")
	check(Titles.targets(town, t, 8) == {"builder": 2, "road": 4, "logger": 2}, "8 workers with the roads open: road builders 4, loggers 2, builders 2")
	town.stage = "harvest"
	town.now_s += 1.0   # a new game moment: roads_open is kept once a moment
	check(Titles.targets(town, t, 6) == {"builder": 4, "logger": 2}, "6 workers after the main roads: builders 4, loggers 2, no road builders")
	t["jobs"] = [{"id": "t1_sea_1", "kind": "road", "state": "open", "workers": ["x"]}]
	town.now_s += 1.0
	check(Titles.roads_open(town, t) and int(Titles.targets(town, t, 8).get("road", 0)) == 4, "Sea Lane open (even while worked): the road builders keep their share (Lane A e06d849a)")
	t["jobs"][0]["state"] = "done"
	town.now_s += 1.0   # roads_open is kept once a game moment
	check(not Titles.roads_open(town, t), "every road piece done: the shares after the roads")
	t["jobs"] = [{"id": "t1_rk", "kind": "road", "state": "open", "rocks_only": true, "workers": []}, {"id": "t1_p", "kind": "road", "state": "open", "parked": true, "workers": []}]
	town.now_s += 1.0
	check(not Titles.roads_open(town, t), "a rocks or stone-haul order and a parked piece keep no road share (review 29a1e803 #8)")
	t["jobs"] = [{"id": "t1_sea_1_mend1", "kind": "road", "state": "open", "spur": true, "mend": true, "workers": []}]
	town.now_s += 1.0
	check(not Titles.roads_open(town, t), "L1b: an open mend order after the roads brings no road titles back")
	check(Titles.duty_of({"kind": "build", "bridge": true}) == "road", "a road's bridge is the road builders' (review 29a1e803 #7)")
	t["jobs"] = []
	check(Titles.duty_of({"kind": "build", "works": "sleigh"}) == "logger" and Titles.duty_of({"kind": "build", "works": "handcart"}) == "logger" and Titles.duty_of({"kind": "build", "works": "inn"}) == "builder",
		"the loggers build their own sleigh and handcart (Lane A e06d849a: the sleigh stood d7)")
	town.stage = "fresh"
	town.now_s += 1.0   # a new game moment: roads_open is kept once a moment

	for n in 6:
		var id: String = "town_w%d" % n
		town.staff[id] = {"id": id, "name": "W%d" % n, "role": "worker"}
		town.npcs.npcs[id] = {"role": "worker"}
		t["staff"].append(id)

	town.staff["town_m"] = {"id": "town_m", "role": "miner"}
	t["staff"].append("town_m")
	town.staff["town_h"] = {"id": "town_h", "role": "worker", "player_hire": true}
	t["staff"].append("town_h")
	Titles.tick(town, t)
	var c: Dictionary = _count(town, t)
	check(int(c.get("road", 0)) == 3 and int(c.get("logger", 0)) == 2 and int(c.get("builder", 0)) == 1, "6 workers, roads open: 3 road builders, 2 loggers, 1 builder (%s)" % str(c))
	check(not town.staff["town_m"].has("title") and not town.staff["town_h"].has("title"), "a miner and a player's hire hold no title")
	check(str(town.npcs.npcs["town_w0"]["role"]).begins_with("worker:"), "the name plate shows the title (worker:<title>)")
	check(town._dirty, "new titles mark the town to save")
	var before: Dictionary = {}

	for id in town.staff:
		before[id] = str(town.staff[id].get("title", ""))

	Titles.tick(town, t)
	check(before.keys().all(func(id): return str(town.staff[id].get("title", "")) == before[id]), "the same day, the same workers: no change")
	# The main roads built: the road builders become builders and loggers, the others keep theirs.
	var road_ids: Array = t["staff"].filter(func(id): return str(town.staff[id].get("title", "")) == "road")
	var log_job: Dictionary = {"id": "j_road", "kind": "road", "state": "working", "parked": true, "workers": [road_ids[0]]}   # parked: no road share kept for it
	t["jobs"].append(log_job)
	town.stage = "harvest"
	town.now_s += 1.0   # a new game moment: roads_open is kept once a moment
	Titles.tick(town, t)
	c = _count(town, t)
	check(int(c.get("builder", 0)) == 4 and int(c.get("logger", 0)) == 2 and not c.has("road"), "roads built: 4 builders, 2 loggers (%s)" % str(c))
	check(town.put_down.has(road_ids[0]), "a re-titled worker puts down his old title's order at once (R-NPC-JOB-SETS)")
	check(before.keys().filter(func(id): return before[id] == "logger").all(func(id): return str(town.staff[id]["title"]) == "logger"), "the loggers keep their title")
	# Duties: a logger leaves a build order while logs wait; with no log order he helps.
	var logger: Dictionary = town.staff[t["staff"].filter(func(id): return str(town.staff[id].get("title", "")) == "logger")[0]]
	var build: Dictionary = {"id": "j_build", "kind": "build", "state": "open", "workers": []}
	var logs: Dictionary = {"id": "j_log", "kind": "log", "state": "open", "workers": []}
	var tools: Dictionary = {"id": "j_tools", "kind": "tools", "state": "open", "workers": []}
	t["jobs"] = [build, logs, tools]
	town.now_s += 1.0
	check(Titles.skip(town, t, logger, build), "a logger leaves the build order while a log order waits")
	check(not Titles.skip(town, t, logger, logs), "a logger takes the log order")
	var stage_was: String = town.stage
	town.stage = "harvest"
	var mend: Dictionary = {"id": "j_road_mend1", "kind": "road", "state": "open", "spur": true, "mend": true, "workers": []}
	t["jobs"] = [build, logs, tools, mend]
	town.now_s += 1.0
	check(not Titles.skip(town, t, logger, mend), "L1b: after the roads a logger may take a mend order (no road title holds it)")
	t["jobs"] = [build, logs, tools]
	town.stage = stage_was
	town.now_s += 1.0
	var crew: Dictionary = {"id": "j_crew", "kind": "build", "state": "working", "crew_now": true, "crew_n": 2, "workers": ["town_b9", str(logger.get("id", ""))]}
	check(not Titles.skip(town, t, logger, crew), "a logger holding a building crew's last seat keeps it (interdiff review 0721b402)")
	crew["workers"] = ["town_b9", "town_b8"]
	check(Titles.skip(town, t, logger, crew), "a full crew without him: his own title first")
	crew["workers"] = ["town_b9", "town_b8", str(logger.get("id", ""))]
	check(Titles.skip(town, t, logger, crew), "a surplus helper on a full crew: his own title first (interdiff review e884b469)")
	check(not Titles.skip(town, t, logger, tools), "the morning tools are anyone's")
	logs["state"] = "done"
	town.now_s += 1.0
	check(not Titles.skip(town, t, logger, build), "no log order left: the logger helps the builders")
	check(not Titles.skip(town, t, town.staff["town_m"], build), "a miner is not held by titles")
	town.cfg["titles"]["on"] = false
	logs["state"] = "open"
	town.now_s += 1.0
	check(not Titles.skip(town, t, logger, build), "switched off: no title holds an order")
	# Loose goods before felling (Lane A f203b5eb: loggers felled all day d4-d7 with 59 road-log hauls open).
	town.cfg["titles"]["on"] = true
	var haul: Dictionary = {"id": "j_haul", "kind": "haul", "state": "open", "prio": 404, "workers": []}
	check(Titles.loose_prio(town, haul) == 40 and Titles.loose_prio(town, {"kind": "build", "works": "sleigh", "prio": 421}) == 40, "a road-log haul and the log sleigh build go at loose_prio 40 (below felling 45)")
	check(Titles.loose_prio(town, {"kind": "road", "prio": 400}) == -1 and Titles.loose_prio(town, {"kind": "haul", "stone_haul": true, "prio": 404}) == -1, "a road piece and the stone haul keep their own prio")
	logs["state"] = "open"
	logs["workers"] = [str(logger.get("id", ""))]
	t["jobs"] = [logs, haul]
	town.now_s += 1.0
	check(Titles.skip(town, t, logger, logs), "a logger puts his felling down while a road-log haul is free")
	check(not Titles.skip(town, t, logger, haul), "he takes the haul")
	haul["state"] = "done"
	town.now_s += 1.0
	check(not Titles.skip(town, t, logger, logs), "no loose logs left: he fells again")
	t["jobs"] = [logs, haul, {"id": "j_sleigh", "kind": "build", "works": "sleigh", "state": "open", "prio": 421, "workers": []}]
	town.now_s += 1.0
	check(not Titles.skip(town, t, logger, logs), "a log sleigh to build is no loose log: he fells (Lane A 28f70c68: 0 softwood felled in 7 days)")
	check(Titles.loose_prio(town, t["jobs"][2]) == 40, "the sleigh build keeps loose_prio 40 for whoever takes it")
	town.cfg["titles"]["on"] = false
	check(Titles.loose_prio(town, haul) == -1, "switched off: the haul keeps its own prio")
	var lt: Dictionary = {"jobs": [{"kind": "haul", "state": "open"}, {"kind": "haul", "state": "done"}, {"kind": "road", "state": "open"}], "stone_piles": {"a": {}, "b": {}}}
	check(Titles.loose(lt) == {"log_hauls": 1, "stone_heaps": 2}, "loose goods: open log hauls and roadside stone heaps (%s)" % str(Titles.loose(lt)))
	print("test_town_titles: %d failures" % failures)
	quit(1 if failures > 0 else 0)

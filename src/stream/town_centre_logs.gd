extends RefCounted

# Centre logs first (Dave 1 Jan 2027 16:37Z: "the loggers should prioritize picking up the logs and putting them into piles until they can
# establish the lumber yard. they can just pile them out of the way inside the town circle ... the npcs are getting stuck on the logs";
# plan design/CENTRE_LOGS_FIRST_PLAN.md, R-NPC-TOWN-CENTRE-LOGS).
# - After a clear or path step fells a tree, its crew picks up the loose logs round it before the next tree (pick_step).
# - Logs go to the yard's piles; before the yard exists they go on stacked log piles (a player's pile, R-RES-LOG-PILES) at the circle's edge,
#   clear of roads, paths, lots, the works spots, the drop-off, the store square, the hall site and the well (lay).
# - The centre sweep (the centre's haul order, centre_logs "sweep") may run before the yard and lays the same way; an old save whose centre was cleared gets one sweep.
# - Once the yard exists one haul order moves the centre piles there (centre_logs "piles", carry_step).
# - A town worker whose route stays blocked by a loose log moves that log onto a pile (moved).
# t["centre_logs"] = {"piles": [[world id, log number, spot k]], "swept": true}
# Static funcs on the town (server_town.gd is at its line cap).


static func _c(town) -> Dictionary:
	return town.cfg.get("centre_logs", {})


static func on(town) -> bool:
	return bool(_c(town).get("on", false))


# Before each clear or path step (server_town.gd row step): the pick-up step while one is due (true: the step is used); else the next world
# id, so that mark() finds the logs the step's tree gives.
static func before(town, t: Dictionary, job: Dictionary) -> bool:
	if job.has("pick") and pick_step(town, t, job):
		return true   # a pick-up step; a pick that just ended falls through: this step's id is kept for its tree

	if on(town) and str(job.get("kind", "")) in ["clear", "path"] and "_next_id" in town.items:
		job["id0"] = int(town.items._next_id)

	return false


# The step felled a tree: its crew picks up the loose logs it gave (the records made since before()), each where it lies; none found (an old
# step): round the row point `at`, pick_m. No place to lay them (no yard and no free centre spot): no pick.
static func mark(town, t: Dictionary, job: Dictionary, at: Vector3) -> void:
	if not on(town) or not str(job.get("kind", "")) in ["clear", "path"] or not can_lay(town, t):
		return

	var spots: Array = []

	if job.has("id0") and "_items" in town.items and "_next_id" in town.items:
		for id in range(int(job["id0"]), int(town.items._next_id)):
			var it: Dictionary = town.items._items.get(id, {})

			if not it.is_empty() and not it.has("by") and it.has("rot_y"):
				spots.append([it["pos"].x, it["pos"].y, it["pos"].z, float(_c(town).get("near_m", 3.0))])

	if spots.is_empty():
		spots.append([at.x, at.y, at.z, float(_c(town).get("pick_m", 20.0))])

	job["pick"] = spots


# One pick-up step: logs_a_step loose logs round the first spot left onto the piles; a spot with none left is dropped. False (and the pick
# ends) when no spot has any: the next tree.
static func pick_step(town, t: Dictionary, job: Dictionary) -> bool:
	var spots: Array = job["pick"]

	while not spots.is_empty() and can_lay(town, t):
		var p: Array = spots[0]
		var taken: Array = town.items.crew_take_logs(Vector3(float(p[0]), float(p[1]), float(p[2])), float(p[3]) if p.size() > 3 else float(_c(town).get("pick_m", 20.0)), int(_c(town).get("logs_a_step", 4)))

		if not taken.is_empty():
			for row in taken:
				lay(town, t, int(row[0]), int(row[1]))

			return true

		spots.pop_front()

	job.erase("pick")
	return false


# Whether logs taken now have a place: the yard, or (with a centre) an open centre pile or a free spot.
static func can_lay(town, t: Dictionary) -> bool:
	if t.has("yard"):
		return true

	if not on(town) or not t.has("centre"):
		return false

	return next_spot(town, t, t.get("centre_logs", {}).get("piles", [])) >= 0 or (t.get("centre_logs", {}).get("piles", []) as Array).any(func(r): return town.items.crew_pile_count(int(r[0]), str(t["id"])) < int(_c(town).get("pile_most", 50)))


# Lays `count` logs of `number`: the yard's pile of that kind when the yard exists, else the centre pile of that kind (a new one at the next
# free spot when it is full or gone).
static func lay(town, t: Dictionary, number: int, count: int) -> void:
	if t.has("yard"):
		town._yard_logs(t, number, count)
		return

	var cl: Dictionary = t.get("centre_logs", {})
	var piles: Array = cl.get("piles", [])
	var most: int = int(_c(town).get("pile_most", 50))
	var row: Array = []
	var k_free: int = -1

	for r in piles:
		if int(r[1]) == number and town.items.crew_pile_count(int(r[0]), str(t["id"])) + count <= most:
			row = r
			break

	if row.is_empty():   # no open pile of this kind
		k_free = next_spot(town, t, piles)

		if k_free < 0:   # no free spot either: the fullest-allowed way is its kind's pile past pile_most, else the last pile's spot (both were clear)
			var same: Array = piles.filter(func(r): return int(r[1]) == number)
			row = same.back() if not same.is_empty() else []
			k_free = int(piles.back()[2]) if not piles.is_empty() else 0

	var k: int = int(row[2]) if not row.is_empty() else k_free
	var s: Array = spot(town, t, k)
	var id: int = town.items.crew_pile_logs(int(row[0]) if not row.is_empty() else -1, town._v3(s[0]), number, count, float(s[1]), str(t["id"]))

	if row.is_empty():
		piles.append([id, number, k])
	else:
		row[0] = id

	cl["piles"] = piles
	t["centre_logs"] = cl
	t["logs_piled"] = int(t.get("logs_piled", 0)) + count


# Spot k: [ground point Vector2, pile yaw]. On a ring in_m inside the centre's half size, step_deg apart, from the side away from the mountain
# heading (0, +1, -1, +2, -2 steps); the pile's logs lie along the ring's tangent.
static func spot(town, t: Dictionary, k: int) -> Array:
	var c: Dictionary = t["centre"]
	var stone: Vector2 = Vector2(float(c["stone"][0]), float(c["stone"][1]))
	var half: float = float(c["half_m"]) * (2.0 / 3.0 if str(c.get("layout", "")) == "courtyard" else 1.0)   # a courtyard's sides are 2/3 of its half size (TownZones.plan_centre)
	var r: float = maxf(half - float(_c(town).get("courtyard_in_m" if str(c.get("layout", "")) == "courtyard" else "in_m", 5.0 if str(c.get("layout", "")) == "courtyard" else 8.0)), 3.0)   # a courtyard's ring 5 m in: 8 m is its works ring
	var turn: float = deg_to_rad(float(_c(town).get("step_deg", 15.0))) * floorf((k + 1) / 2.0) * (1.0 if k % 2 == 1 else -1.0)
	var out: Vector2 = Vector2.from_angle(float(c.get("dir", 0.0)) + PI + turn)
	var tangent: Vector2 = out.orthogonal()
	return [stone + out * r, atan2(tangent.x, tangent.y)]


# The first spot not holding a centre pile whose whole run (run_m along its yaw) is clear of the town's other places; -1 when none.
static func next_spot(town, t: Dictionary, piles: Array) -> int:
	var n: int = int(360.0 / maxf(float(_c(town).get("step_deg", 15.0)), 1.0))
	var used: Array = piles.map(func(r): return int(r[2]))

	for k in n:
		if used.has(k):
			continue

		var s: Array = spot(town, t, k)
		var along: Vector2 = Vector2(sin(float(s[1])), cos(float(s[1]))) * float(_c(town).get("run_m", 10.0))

		if clear(town, t, s[0]) and clear(town, t, s[0] + along * 0.5) and clear(town, t, s[0] + along):
			return k

	return -1


# Whether a pile at p stays out of the way: road_clear_m off every road and path, clear_m off the works spots, the drop-off, the store square,
# the hall site and the well, and clear_m outside the yard and every lot.
static func clear(town, t: Dictionary, p: Vector2) -> bool:
	if preload("res://src/stream/town_zones.gd").near_road(t, p, float(_c(town).get("road_clear_m", 4.0))):
		return false

	var m: float = float(_c(town).get("clear_m", 5.0))
	var z: Dictionary = t.get("zones", {})
	var pts: Array = (z.get("works", []) as Array).duplicate()

	for key in ["hall_site", "well"]:
		if t["centre"].has(key):
			pts.append(t["centre"][key])

	if z.has("dropoff"):
		pts.append([z["dropoff"]["x"], z["dropoff"]["z"]])

	for q in pts:
		if p.distance_to(Vector2(float(q[0]), float(q[1]))) < m:
			return false

	if z.has("store") and p.distance_to(Vector2(float(z["store"]["x"]), float(z["store"]["z"]))) < m + float(z["store"]["half_m"]) * 1.42:
		return false   # off the store square (its half size to a corner)

	return not preload("res://src/stream/town_lots.gd")._in_lots(town, t, p, m)


# Once a town tick: the centre sweep of an old save whose centre was cleared (once), and the order that moves the centre piles once the yard exists.
static func tick(town, t: Dictionary) -> void:
	if not on(town) or not t.has("centre") or not t.has("id"):
		return

	var cl: Dictionary = t.get("centre_logs", {})
	var jobs: Array = t.get("jobs", [])

	if not bool(cl.get("swept", false)):
		cl["swept"] = true
		t["centre_logs"] = cl
		var haul0: Array = jobs.filter(func(j): return str(j.get("id", "")) == "%s_haul0" % t["id"] and str(j.get("state", "")) != "done")

		if not haul0.is_empty():
			haul0[0]["centre_logs"] = "sweep"   # the centre's haul runs before the yard too
		elif jobs.any(func(j): return str(j.get("id", "")) == "%s_clear0" % t["id"] and str(j.get("state", "")) == "done") and not jobs.any(func(j): return str(j.get("id", "")) == "%s_centre_sweep" % t["id"]):   # an old save whose centre was cleared: its felled trees may lie there still (a town without the startup clearing felled none: Lane B 36ba70f6)
			jobs.append({"id": "%s_centre_sweep" % t["id"], "kind": "haul", "name": "the logs lying in the centre piled", "centre_logs": "sweep",
				"stops": sweep_stops(town, t), "i": 0, "prio": 2, "after": []})
			town._order_ready(jobs.back())
			t["jobs"] = jobs

	if t.has("yard") and not (cl.get("piles", []) as Array).is_empty() and not jobs.any(func(j): return str(j.get("id", "")) == "%s_centre_piles" % t["id"] and str(j.get("state", "")) != "done"):
		jobs = jobs.filter(func(j): return str(j.get("id", "")) != "%s_centre_piles" % t["id"])
		jobs.append({"id": "%s_centre_piles" % t["id"], "kind": "haul", "name": "the centre's log piles to the yard", "centre_logs": "piles",
			"stops": [[float(spot(town, t, int(cl["piles"][0][2]))[0].x), float(spot(town, t, int(cl["piles"][0][2]))[0].y)]], "i": 0,
			"prio": int(town.cfg.get("roads", {}).get("haul_prio", 404)), "after": []})
		town._order_ready(jobs.back())
		t["jobs"] = jobs


# The sweep's stops: the startup clearing's square in rows 10 m apart, back and forth (as the centre's haul).
static func sweep_stops(town, t: Dictionary) -> Array:
	var stone: Vector2 = Vector2(float(t["centre"]["stone"][0]), float(t["centre"]["stone"][1]))
	var r: float = float(town.cfg.get("startup", {}).get("clear_m", 40.0))
	var stops: Array = []
	var u: float = -r

	while u <= r:
		var v: float = -r

		while v <= r:
			stops.append([stone.x + u, stone.y + (v if int(round((u + r) / 10.0)) % 2 == 0 else -v)])
			v += 10.0

		u += 10.0

	return stops


# One step of the centre's sweep (the centre haul, or an old save's sweep): the loose logs near this stop onto the piles; the next stop when none.
static func sweep_step(town, t: Dictionary, job: Dictionary) -> bool:
	var stops: Array = job["stops"]

	if int(job["i"]) >= stops.size():
		return town._finish(t, job, "the centre's logs piled")

	if not can_lay(town, t):
		job["blocked_day"] = town._day(town._now())   # no place to lay them today: the sweep stays open (a spot or the yard may come)
		return false

	var stop: Array = stops[int(job["i"])]
	var taken: Array = town.items.crew_take_logs(town._v3(Vector2(float(stop[0]), float(stop[1]))), float(town.cfg.get("haul_reach_m", 8.0)), int(town.cfg.get("haul_logs_a_step", 4)))

	if taken.is_empty():
		job["i"] = int(job["i"]) + 1
		return false

	for row in taken:
		lay(town, t, int(row[0]), int(row[1]))

	return false


# A log for the camp's benches or an early works before the yard (ServerTown._build_take, Lane A #2738): a loose one in the centre clearing,
# else one off a centre pile. [[number, 1]], or [] when none.
static func take_one(town, t: Dictionary, at: Vector3) -> Array:
	var loose: Array = town.items.crew_take_logs(at, float(town.cfg.get("startup", {}).get("clear_m", 40.0)), 1)

	if not loose.is_empty():
		return loose

	for r in t.get("centre_logs", {}).get("piles", []):
		var got: Array = town.items.crew_pile_take(int(r[0]), str(t["id"]), 1)

		if int(got[1]) > 0:
			return [[int(got[0]), 1]]

	return []


# One step of the piles' move to the yard: logs_a_step logs off the first centre pile onto the yard's pile of that kind.
static func carry_step(town, t: Dictionary, job: Dictionary) -> bool:
	if str(job.get("centre_logs", "")) == "sweep":
		return sweep_step(town, t, job)

	var cl: Dictionary = t.get("centre_logs", {})
	var piles: Array = cl.get("piles", [])

	if (piles.is_empty() and not job.has("carry")) or not t.has("yard"):   # the last load laid first
		return town._finish(t, job, "the centre's log piles moved to the yard")

	var rows: Array = preload("res://src/stream/town_log_carry.gd").step(town, t, job, func(n): return _pile_rows(town, t, piles[0], n))   # by hand, a player's load each, walked to the yard (NPC same rules)

	if rows.is_empty():
		piles.pop_front()   # empty, or gone (a player took it)

		if not piles.is_empty():
			var next: Vector2 = spot(town, t, int(piles[0][2]))[0]
			job["stops"] = [[next.x, next.y]]   # the crew walks to the next pile

		return false

	for row in rows:
		if int(row[0]) >= 0:
			town._yard_logs(t, int(row[0]), int(row[1]))

	return false


# Up to n logs off centre pile row [world id, number, spot]: [[number, count]], or [] when it is empty or gone.
static func _pile_rows(town, t: Dictionary, row: Array, n: int) -> Array:
	var got: Array = town.items.crew_pile_take(int(row[0]), str(t["id"]), n)
	return [[int(got[0]), int(got[1])]] if int(got[1]) > 0 else []


# The town plan hook's first step for a walker (ServerTown.plan): a route that stayed blocked by loose log `move_log` (server_npcs._walk_note):
# the worker takes that log and lays it on a pile. Returns `out` unchanged.
static func moved(town, npc: Dictionary, out: Dictionary) -> Dictionary:
	if not npc.has("move_log"):
		return out

	var id: int = int(npc["move_log"])
	npc.erase("move_log")
	var rec: Dictionary = town.staff.get(str(npc.get("id", "")), {})
	var t: Dictionary = town.town_of(str(rec.get("town", "")))
	var it: Dictionary = town.items._items.get(id, {}) if town.items != null and "_items" in town.items else {}

	if not on(town) or t.is_empty() or it.is_empty() or not can_lay(town, t):
		return out

	var taken: Array = town.items.crew_take_logs(it["pos"], 0.6, int(it.get("count", 1)))   # only an ownerless loose log (not a player's, a trunk or a pile)

	for row in taken:
		lay(town, t, int(row[0]), int(row[1]))

	if not taken.is_empty():
		npc.erase("way_goal")   # routes again from here, not the old walk after its fails
		npc["way_fails"] = 0

	return out
